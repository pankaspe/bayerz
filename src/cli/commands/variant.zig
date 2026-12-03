//! `bayerz variant`: the named variants of a picture's edit, kept in its sidecar: list them,
//! create one (a copy of another, history included), switch to one, rename or delete one.

const std = @import("std");
const edit = @import("bz_edit");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const Sidecar = edit.Sidecar;

/// The `variant` command.
pub const command: cli.commands.Command = .{
    .name = "variant",
    .summary = "list, create, switch to, rename or delete the variants of a picture's edit",
    .usage = "FILE [list | create NAME [--from VARIANT] | switch NAME | rename NAME NEW | delete NAME]",
    .description = "A picture's edit lives in its sidecar, FILE.bz, as one or more named variants " ++
        "(\"natural\", \"punchy\"); one is current, the one render uses. A picture without a " ++
        "sidecar has one empty variant, default. list (the default) shows them, the current one " ++
        "marked *. create NAME adds a copy of the current variant, or of --from VARIANT, with its " ++
        "history, and makes it current; switch NAME makes NAME current; rename NAME NEW gives it " ++
        "another name; delete NAME removes it " ++
        "(the only one cannot be). Names are 1 to 32 of a-z 0-9 _ -, starting with a letter. " ++
        "The sidecar is created when needed and replaced only once the new one is complete.",
    .run = run,
};

const Action = enum { list, create, @"switch", rename, delete };

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var positional: [4][]const u8 = undefined;
    var count: usize = 0;
    var from: ?[]const u8 = null;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "--from")) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "variant: --from needs a value", .{});
            from = ctx.args[k];
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "variant: unknown option '{s}'", .{arg});
        } else {
            if (count == positional.len) return ctx.fail(.usage, "variant: too many arguments", .{});
            positional[count] = arg;
            count += 1;
        }
    }
    if (count == 0) return ctx.fail(.usage, "variant: missing FILE", .{});
    const file = positional[0];
    const action: Action = if (count < 2) .list else std.meta.stringToEnum(Action, positional[1]) orelse
        return ctx.fail(.usage, "variant: '{f}' is not list, create, switch, rename or delete", .{cli.text(positional[1])});
    const wants_name = action != .list;
    if (wants_name and count < 3) return ctx.fail(.usage, "variant {t}: missing NAME", .{action});
    if (!wants_name and count > 2) return ctx.fail(.usage, "variant list takes no NAME", .{});
    if (action == .rename and count < 4) return ctx.fail(.usage, "variant rename: missing NEW", .{});
    if (action != .rename and count > 3) return ctx.fail(.usage, "variant: too many arguments", .{});
    const new_name = if (action == .rename) positional[3] else "";
    if (from != null and action != .create) return ctx.fail(.usage, "variant: --from goes with create", .{});
    const name = if (wants_name) positional[2] else "";

    // The picture must exist: a typo must not leave a sidecar of nothing behind.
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

    var source: []const u8 = "";
    switch (action) {
        .list => return list(ctx, &s, path, exists),
        .create => {
            source = from orelse s.currentName();
            s.create(ctx.gpa, name, source) catch |err| return refuse(ctx, &s, err, if (err == error.NotFound) source else name);
        },
        .@"switch" => s.select(name) catch |err| return refuse(ctx, &s, err, name),
        .rename => s.rename(ctx.gpa, name, new_name) catch |err| return refuse(ctx, &s, err, if (err == error.NotFound) name else new_name),
        .delete => s.delete(ctx.gpa, name) catch |err| return refuse(ctx, &s, err, name),
    }
    if (try sidecars.save(ctx, path, &s)) |code| return code;
    if (ctx.json) {
        try std.json.Stringify.value(.{ .sidecar = cli.text(path), .action = @tagName(action), .variant = cli.text(name), .current = cli.text(s.currentName()) }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else {
        switch (action) {
            .create => try ctx.out.print("{f}: created {s} from {f}; current: {s}\n", .{ cli.text(path), name, cli.text(source), s.currentName() }),
            .@"switch" => try ctx.out.print("{f}: current: {s}\n", .{ cli.text(path), s.currentName() }),
            .rename => try ctx.out.print("{f}: renamed {s} to {s}; current: {s}\n", .{ cli.text(path), name, new_name, s.currentName() }),
            .delete => try ctx.out.print("{f}: deleted {s}; current: {s}\n", .{ cli.text(path), name, s.currentName() }),
            .list => unreachable,
        }
    }
    return .ok;
}

fn refuse(ctx: *const cli.Context, s: *const Sidecar, err: Sidecar.ChangeError, name: []const u8) cli.Error!cli.ExitCode {
    return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.InvalidName => ctx.fail(.usage, "variant: '{f}' is not a name of 1 to 32 a-z 0-9 _ -, starting with a letter", .{cli.text(name)}),
        error.Exists => ctx.fail(.usage, "variant: there is a variant {s} already", .{name}),
        error.NotFound => blk: {
            var buf: [Sidecar.max_variants * 34]u8 = undefined;
            var w: std.Io.Writer = .fixed(&buf);
            for (s.variants.items, 0..) |n, i| w.print("{s}{s}", .{ if (i == 0) "" else ", ", n.name }) catch {};
            break :blk ctx.fail(.usage, "variant: no variant '{f}' (there is {s})", .{ cli.text(name), w.buffered() });
        },
        error.TooMany => ctx.fail(.usage, "variant: {d} variants at most", .{Sidecar.max_variants}),
        error.LastVariant => ctx.fail(.usage, "variant: {s} is the only variant", .{name}),
    };
}

fn list(ctx: *const cli.Context, s: *const Sidecar, path: []const u8, exists: bool) cli.Error!cli.ExitCode {
    if (ctx.json) {
        try ctx.out.writeAll("{\"sidecar\":");
        try std.json.Stringify.value(if (exists) cli.text(path) else null, .{}, ctx.out);
        try ctx.out.writeAll(",\"variants\":[");
        for (s.variants.items, 0..) |n, i| {
            if (i != 0) try ctx.out.writeByte(',');
            try std.json.Stringify.value(.{
                .name = n.name,
                .current = i == s.current,
                .instances = n.variant.edit.instances.items.len,
                .masks = n.variant.edit.masks.items.len,
                .changes = n.variant.inEffect(),
                .undone = n.variant.undone,
            }, .{}, ctx.out);
        }
        try ctx.out.writeAll("]}\n");
        return .ok;
    }
    if (!exists) try ctx.out.print("{f}: no sidecar yet\n", .{cli.text(path)});
    var width: usize = 0;
    for (s.variants.items) |n| width = @max(width, n.name.len);
    for (s.variants.items, 0..) |n, i| {
        const v = &n.variant;
        const instances = v.edit.instances.items.len;
        const changes = v.inEffect();
        try ctx.out.print("{s} {s}", .{ if (i == s.current) "*" else " ", n.name });
        try ctx.out.splatByteAll(' ', width - n.name.len + 2);
        try ctx.out.print("{d} instance{s}, {d} change{s}", .{
            instances,
            if (instances == 1) "" else "s",
            changes,
            if (changes == 1) "" else "s",
        });
        if (v.undone != 0) try ctx.out.print(", {d} undone", .{v.undone});
        try ctx.out.writeByte('\n');
    }
    return .ok;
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

test "variant: create, switch, delete, list" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();

    {
        var r = try runCli(&.{ "variant", f.path });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "shot.orf.bz: no sidecar yet\n* default  0 instances, 0 changes\n");
    }
    // Nothing was written by looking.
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "shot.orf.bz", .{}));

    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 0.5 } } } }, .history = .{ .{ .at = \"2026-11-24T10:00:00Z\", .set = \"exposure.ev=0.5\" } } }" });
    const steps = [_]struct { args: []const []const u8, says: []const u8, current: []const u8, count: usize }{
        .{ .args = &.{ "create", "punchy" }, .says = "created punchy from default; current: punchy\n", .current = "punchy", .count = 2 },
        .{ .args = &.{ "create", "natural", "--from", "default" }, .says = "current: natural\n", .current = "natural", .count = 3 },
        .{ .args = &.{ "switch", "punchy" }, .says = "current: punchy\n", .current = "punchy", .count = 3 },
        .{ .args = &.{ "rename", "punchy", "bold" }, .says = "renamed punchy to bold; current: bold\n", .current = "bold", .count = 3 },
        .{ .args = &.{ "rename", "bold", "punchy" }, .says = "renamed bold to punchy; current: punchy\n", .current = "punchy", .count = 3 },
        .{ .args = &.{ "delete", "punchy" }, .says = "deleted punchy; current: default\n", .current = "default", .count = 2 },
    };
    for (steps) |c| {
        var args: std.ArrayList([]const u8) = .empty;
        defer args.deinit(testing.allocator);
        try args.appendSlice(testing.allocator, &.{ "variant", f.path });
        try args.appendSlice(testing.allocator, c.args);
        var r = try runCli(args.items);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), c.says);
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        try testing.expectEqualStrings(c.current, s.currentName());
        try testing.expectEqual(c.count, s.variants.items.len);
    }
    // A copy carries the edit and the history.
    var s = try sidecarOf(&f);
    defer s.deinit(testing.allocator);
    const natural = &s.variants.items[s.find("natural").?].variant;
    try testing.expectEqual(@as(f32, 0.5), natural.edit.find(.exposure, "").?.params.exposure.ev);
    try testing.expectEqual(1, natural.history.items.len);

    var r = try runCli(&.{ "variant", f.path, "list" });
    defer r.deinit();
    try testing.expectEqualStrings(
        "* default  1 instance, 1 change\n" ++
            "  natural  1 instance, 1 change\n",
        r.out.written(),
    );
    var j = try runCli(&.{ "--json", "variant", f.path });
    defer j.deinit();
    try expectContains(j.out.written(), "\"variants\":[{\"name\":\"default\",\"current\":true,\"instances\":1,\"masks\":0,\"changes\":1,\"undone\":0},");
}

test "variant: what is refused" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const missing = try std.fmt.bufPrint(&buf, "{s}x", .{f.path});
    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{"variant"}, .code = .usage, .says = "missing FILE" },
        .{ .args = &.{ "variant", f.path, "rename" }, .code = .usage, .says = "variant rename: missing NAME" },
        .{ .args = &.{ "variant", f.path, "copy" }, .code = .usage, .says = "is not list, create, switch, rename or delete" },
        .{ .args = &.{ "variant", f.path, "rename", "default" }, .code = .usage, .says = "variant rename: missing NEW" },
        .{ .args = &.{ "variant", f.path, "rename", "x", "y" }, .code = .usage, .says = "no variant 'x'" },
        .{ .args = &.{ "variant", f.path, "rename", "default", "No" }, .code = .usage, .says = "'No' is not a name" },
        .{ .args = &.{ "variant", f.path, "switch", "a", "b" }, .code = .usage, .says = "too many arguments" },
        .{ .args = &.{ "variant", f.path, "create" }, .code = .usage, .says = "variant create: missing NAME" },
        .{ .args = &.{ "variant", f.path, "list", "x" }, .code = .usage, .says = "takes no NAME" },
        .{ .args = &.{ "variant", f.path, "switch", "a", "--from", "b" }, .code = .usage, .says = "--from goes with create" },
        .{ .args = &.{ "variant", f.path, "create", "a", "--from" }, .code = .usage, .says = "--from needs a value" },
        .{ .args = &.{ "variant", f.path, "create", "Punchy" }, .code = .usage, .says = "is not a name" },
        .{ .args = &.{ "variant", f.path, "create", "default" }, .code = .usage, .says = "there is a variant default already" },
        .{ .args = &.{ "variant", f.path, "create", "a", "--from", "b" }, .code = .usage, .says = "no variant 'b' (there is default)" },
        .{ .args = &.{ "variant", f.path, "switch", "b" }, .code = .usage, .says = "no variant 'b'" },
        .{ .args = &.{ "variant", f.path, "delete", "default" }, .code = .usage, .says = "default is the only variant" },
        .{ .args = &.{ "variant", missing, "create", "a" }, .code = .failure, .says = "no such file" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
    // None of them wrote a sidecar.
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "shot.orf.bz", .{}));

    // A sidecar that cannot be read is not replaced.
    const broken = ".{ .schema = 2, .current = \"a\" }";
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = broken });
    var r = try runCli(&.{ "variant", f.path, "create", "b" });
    defer r.deinit();
    try testing.expectEqual(.invalid_input, r.code);
    try expectContains(r.err.written(), "shot.orf.bz:1:1: missing field .variants");
    const after = try f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(after);
    try testing.expectEqualStrings(broken, after);
}
