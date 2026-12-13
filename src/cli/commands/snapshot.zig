//! `bayerz snapshot`: points of a variant's history pinned, to compare against or to start
//! another variant from: list them, pin one, name one, let one go, make a variant of one.

const std = @import("std");
const edit = @import("bz_edit");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const Sidecar = edit.Sidecar;
const Variant = edit.Variant;

/// The `snapshot` command.
pub const command: cli.commands.Command = .{
    .name = "snapshot",
    .summary = "list, pin, name or unpin snapshots of a picture's edit, or make a variant of one",
    .usage = "FILE [list | pin [STEP] | rename N [NAME] | unpin N | variant N NAME] [--variant VARIANT]",
    .description = "A snapshot is a point of a variant's history pinned: the edit as it was " ++
        "there, kept whatever the history becomes (undone and changed, or merged into its base, " ++
        "the point is gone but the edit stays). The darkroom shows one as \"before\". list (the " ++
        "default) shows the current variant's, or --variant VARIANT's, numbered from 1, each with " ++
        "the step of the history it was pinned at (the changes before it; 0: the start) and the " ++
        "change made there. pin pins the edit as it is now, or after STEP changes; rename N NAME " ++
        "names snapshot N (1 to 32 printable ASCII characters but \" and \\; quote it for spaces), " ++
        "rename N alone takes its name away; unpin N lets " ++
        "snapshot N go; variant N NAME makes a variant NAME of snapshot N (the history up to it " ++
        "when its point is still there) and makes it current. " ++
        "A sidecar holds 16 snapshots per variant at most.",
    .run = run,
};

const Action = enum { list, pin, rename, unpin, variant };

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var positional: [4][]const u8 = undefined;
    var count: usize = 0;
    var variant_name: ?[]const u8 = null;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "--variant")) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "snapshot: --variant needs a value", .{});
            variant_name = ctx.args[k];
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "snapshot: unknown option '{s}'", .{arg});
        } else {
            if (count == positional.len) return ctx.fail(.usage, "snapshot: too many arguments", .{});
            positional[count] = arg;
            count += 1;
        }
    }
    if (count == 0) return ctx.fail(.usage, "snapshot: missing FILE", .{});
    const file = positional[0];
    const action: Action = if (count < 2) .list else std.meta.stringToEnum(Action, positional[1]) orelse
        return ctx.fail(.usage, "snapshot: '{f}' is not list, pin, rename, unpin or variant", .{cli.text(positional[1])});
    const operands = positional[@min(count, 2)..count];
    const wanted: usize = switch (action) {
        .list => 0,
        .pin => @min(operands.len, 1),
        .unpin => 1,
        .rename => std.math.clamp(operands.len, 1, 2),
        .variant => 2,
    };
    if (operands.len < wanted) return ctx.fail(.usage, "snapshot {t}: missing {s}", .{ action, if (operands.len == 0) "N" else "NAME" });
    if (operands.len > wanted) return ctx.fail(.usage, "snapshot {t}: too many arguments", .{action});
    var number: usize = 0;
    if (operands.len > 0) {
        number = std.fmt.parseInt(usize, operands[0], 10) catch
            return ctx.fail(.usage, "snapshot {t}: '{f}' is not a whole number", .{ action, cli.text(operands[0]) });
    }

    std.Io.Dir.cwd().access(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}),
        else => return ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(file), err }),
    };
    const path = try sidecars.pathFor(ctx.gpa, file);
    defer ctx.gpa.free(path);
    var exists = true;
    var s = switch (try sidecars.load(ctx, path, false)) {
        .none => blk: {
            exists = false;
            break :blk try Sidecar.init(ctx.gpa);
        },
        .sidecar => |loaded| loaded,
        .failed => |code| return code,
    };
    defer s.deinit(ctx.gpa);
    const index = if (variant_name) |n| s.find(n) orelse
        return ctx.fail(.usage, "snapshot: no variant '{f}'", .{cli.text(n)}) else s.current;
    const name = s.variants.items[index].name;
    const v = &s.variants.items[index].variant;
    const now = std.Io.Clock.real.now(ctx.io).toSeconds();

    switch (action) {
        .list => return list(ctx, v, path, name, exists),
        .pin => {
            if (operands.len == 0) try v.track(ctx.gpa, now);
            const step = if (operands.len == 0) v.inEffect() else number;
            number = 1 + (v.pin(ctx.gpa, step, now) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.TooMany => return ctx.fail(.usage, "snapshot pin: {d} snapshots at most", .{Variant.max_snapshots}),
                error.NoSuchStep => return ctx.fail(.usage, "snapshot pin: {d} is past the history ({d} changes)", .{ step, v.history.items.len }),
            });
        },
        .unpin, .variant, .rename => {
            if (number == 0 or number > v.snapshots.items.len)
                return ctx.fail(.usage, "snapshot {t}: no snapshot {d} ({s} has {d})", .{ action, number, name, v.snapshots.items.len });
            if (action == .rename) {
                const label = if (operands.len > 1) operands[1] else "";
                v.nameSnapshot(ctx.gpa, number - 1, label) catch |err| return switch (err) {
                    error.OutOfMemory => error.OutOfMemory,
                    error.InvalidName => ctx.fail(.usage, "snapshot rename: '{f}' is not 1 to 32 printable ASCII characters but \" and \\, no space at either end", .{cli.text(label)}),
                };
            } else if (action == .unpin) {
                v.unpin(ctx.gpa, number - 1);
            } else {
                const to = operands[1];
                s.adopt(ctx.gpa, to, try v.branch(ctx.gpa, number - 1)) catch |err| return switch (err) {
                    error.OutOfMemory => error.OutOfMemory,
                    error.InvalidName => ctx.fail(.usage, "snapshot variant: '{f}' is not a name of 1 to 32 a-z 0-9 _ -, starting with a letter", .{cli.text(to)}),
                    error.Exists => ctx.fail(.usage, "snapshot variant: there is a variant {s} already", .{to}),
                    error.TooMany => ctx.fail(.usage, "snapshot variant: {d} variants at most", .{Sidecar.max_variants}),
                    error.NotFound, error.LastVariant => unreachable,
                };
            }
        },
    }
    if (try sidecars.save(ctx, path, &s)) |code| return code;
    if (ctx.json) {
        try std.json.Stringify.value(.{ .sidecar = cli.text(path), .action = @tagName(action), .snapshot = number, .current = cli.text(s.currentName()) }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else switch (action) {
        .pin => try ctx.out.print("{f} ({s}): pinned snapshot {d}\n", .{ cli.text(path), name, number }),
        .unpin => try ctx.out.print("{f} ({s}): let snapshot {d} go\n", .{ cli.text(path), name, number }),
        .rename => if (operands.len > 1)
            try ctx.out.print("{f} ({s}): snapshot {d} is \"{s}\"\n", .{ cli.text(path), name, number, operands[1] })
        else
            try ctx.out.print("{f} ({s}): snapshot {d} has no name\n", .{ cli.text(path), name, number }),
        .variant => try ctx.out.print("{f}: created {s} from snapshot {d} of {s}; current: {s}\n", .{ cli.text(path), operands[1], number, name, s.currentName() }),
        .list => unreachable,
    }
    return .ok;
}

fn list(ctx: *const cli.Context, v: *const Variant, path: []const u8, name: []const u8, exists: bool) cli.Error!cli.ExitCode {
    if (ctx.json) {
        try ctx.out.writeAll("{\"sidecar\":");
        try std.json.Stringify.value(if (exists) cli.text(path) else null, .{}, ctx.out);
        try ctx.out.writeAll(",\"variant\":");
        try std.json.Stringify.value(name, .{}, ctx.out);
        try ctx.out.writeAll(",\"snapshots\":[");
        for (v.snapshots.items, 0..) |sn, i| {
            if (i != 0) try ctx.out.writeByte(',');
            try std.json.Stringify.value(.{ .number = i + 1, .name = if (sn.name.len == 0) null else sn.name, .step = sn.step, .instances = sn.edit.instances.items.len }, .{}, ctx.out);
        }
        try ctx.out.writeAll("]}\n");
        return .ok;
    }
    if (v.snapshots.items.len == 0) {
        try ctx.out.print("{f} ({s}): no snapshots\n", .{ cli.text(path), name });
        return .ok;
    }
    for (v.snapshots.items, 0..) |sn, i| {
        try ctx.out.print("{d:>2}  ", .{i + 1});
        if (sn.name.len != 0) try ctx.out.print("\"{s}\", ", .{sn.name});
        if (sn.step) |step| {
            try ctx.out.print("step {d}", .{step});
            if (step > 0) try describe(ctx.out, v.history.items[step - 1].op);
        } else try ctx.out.writeAll("its point is gone");
        const n = sn.edit.instances.items.len;
        try ctx.out.print("  ({d} instance{s})\n", .{ n, if (n == 1) "" else "s" });
    }
    return .ok;
}

/// The change made at a snapshot's point, short.
fn describe(out: *std.Io.Writer, op: Variant.Op) std.Io.Writer.Error!void {
    switch (op) {
        .set => |t| try out.print(", after {f}", .{cli.text(t)}),
        .remove => |t| try out.print(", after removing {f}", .{cli.text(t)}),
        .reset => |t| try out.print(", after resetting {f}", .{cli.text(t)}),
        .mask => |m| try out.print(", after a mask on {f}", .{cli.text(m.instance)}),
        .named_mask => |m| try out.print(", after mask {f}", .{cli.text(m.name)}),
        .rename_mask => |m| try out.print(", after renaming mask {f} to {f}", .{ cli.text(m.name), cli.text(m.to) }),
        .delete_mask => |t| try out.print(", after deleting mask {f}", .{cli.text(t)}),
        .detach_mask => |m| try out.print(", after detaching mask {f} from {f}", .{ cli.text(m.name), cli.text(m.instance) }),
        .spot => |m| try out.print(", after {s} spot {d}", .{ if (m.spot == null) "removing" else "setting", m.index + 1 }),
        .preset => |p| try out.print(", after preset {f}", .{cli.text(p.name)}),
        .replace => try out.writeAll(", after a change made outside Bayerz"),
        .paste => |p| try out.print(", after pasting the edit of {f}", .{cli.text(p.from)}),
    }
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;

fn sidecarOf(f: *Fixture) !Sidecar {
    const bytes = try f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(bytes);
    return Sidecar.parse(testing.allocator, bytes, null);
}

fn expectRun(args: []const []const u8, says: []const u8) !void {
    var r = try runCli(args);
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), says);
}

test "snapshot: pin, list, a variant of one, unpin" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    try expectRun(&.{ "snapshot", f.path }, "shot.orf.bz (default): no snapshots\n");
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "shot.orf.bz", .{}));

    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = ".{ .schema = 3, .current = \"default\", .variants = .{ .{ .name = \"default\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } }, .history = .{ .{ .at = \"2026-11-24T10:00:00Z\", .set = \"exposure.ev=0.5\" }, .{ .at = \"2026-11-24T10:01:00Z\", .set = \"exposure.ev=1\" } } } } }" });
    try expectRun(&.{ "snapshot", f.path, "pin" }, "shot.orf.bz (default): pinned snapshot 1\n");
    try expectRun(&.{ "snapshot", f.path, "pin", "1" }, "pinned snapshot 2\n");
    try expectRun(&.{ "snapshot", f.path, "pin", "1" }, "pinned snapshot 2\n");
    try expectRun(&.{ "snapshot", f.path, "list" }, " 1  step 2, after exposure.ev=1  (1 instance)\n 2  step 1, after exposure.ev=0.5  (1 instance)\n");
    try expectRun(&.{ "--json", "snapshot", f.path }, "\"snapshots\":[{\"number\":1,\"name\":null,\"step\":2,\"instances\":1},{\"number\":2,\"name\":null,\"step\":1,\"instances\":1}]");
    try expectRun(&.{ "snapshot", f.path, "rename", "2", "Softer (first)" }, "(default): snapshot 2 is \"Softer (first)\"\n");
    try expectRun(&.{ "snapshot", f.path, "list" }, " 2  \"Softer (first)\", step 1, after exposure.ev=0.5  (1 instance)\n");
    try expectRun(&.{ "snapshot", f.path, "rename", "2" }, "(default): snapshot 2 has no name\n");
    try expectRun(&.{ "snapshot", f.path, "rename", "2", "Softer" }, "snapshot 2 is \"Softer\"\n");

    try expectRun(&.{ "snapshot", f.path, "variant", "2", "softer" }, "created softer from snapshot 2 of default; current: softer\n");
    {
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        try testing.expectEqualStrings("softer", s.currentName());
        try testing.expectEqual(@as(f32, 0.5), s.active().edit.find(.exposure, "").?.params.exposure.ev);
        try testing.expectEqual(1, s.active().history.items.len);
    }
    try expectRun(&.{ "snapshot", f.path, "unpin", "1", "--variant", "default" }, "(default): let snapshot 1 go\n");
    var s = try sidecarOf(&f);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(1, s.variants.items[0].variant.snapshots.items.len);
}

test "snapshot: what is refused" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    const cases = [_]struct { args: []const []const u8, says: []const u8 }{
        .{ .args = &.{"snapshot"}, .says = "missing FILE" },
        .{ .args = &.{ "snapshot", f.path, "take" }, .says = "is not list, pin, rename, unpin or variant" },
        .{ .args = &.{ "snapshot", f.path, "rename" }, .says = "snapshot rename: missing N" },
        .{ .args = &.{ "snapshot", f.path, "unpin" }, .says = "snapshot unpin: missing N" },
        .{ .args = &.{ "snapshot", f.path, "variant", "1" }, .says = "snapshot variant: missing NAME" },
        .{ .args = &.{ "snapshot", f.path, "list", "1" }, .says = "snapshot list: too many arguments" },
        .{ .args = &.{ "snapshot", f.path, "unpin", "x" }, .says = "'x' is not a whole number" },
        .{ .args = &.{ "snapshot", f.path, "unpin", "1" }, .says = "no snapshot 1 (default has 0)" },
        .{ .args = &.{ "snapshot", f.path, "pin", "3" }, .says = "3 is past the history (0 changes)" },
        .{ .args = &.{ "snapshot", f.path, "--variant", "x" }, .says = "no variant 'x'" },
        .{ .args = &.{ "snapshot", f.path, "--variant" }, .says = "--variant needs a value" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), c.says);
    }
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "shot.orf.bz", .{}));
    try expectRun(&.{ "snapshot", f.path, "pin" }, "pinned snapshot 1\n");
    const bad = [_]struct { args: []const []const u8, says: []const u8 }{
        .{ .args = &.{ "snapshot", f.path, "variant", "1", "default" }, .says = "there is a variant default already" },
        .{ .args = &.{ "snapshot", f.path, "variant", "1", "Bad" }, .says = "'Bad' is not a name" },
        .{ .args = &.{ "snapshot", f.path, "rename", "1", "a\"b" }, .says = "is not 1 to 32 printable ASCII characters" },
    };
    for (bad) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), c.says);
    }
}
