//! `bayerz edit`: changes a picture's edit in its sidecar: set parameters, remove instances, undo
//! and redo. Every change is one entry of the variant's history; one run saves once, all of its
//! changes or none.

const std = @import("std");
const core = @import("bz_core");
const edit = @import("bz_edit");
const modules = @import("bz_modules");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const Variant = edit.Variant;

/// The `edit` command.
pub const command: cli.commands.Command = .{
    .name = "edit",
    .summary = "change a picture's edit: set parameters, remove instances, undo, redo",
    .usage = "FILE [--variant NAME] (set KEY=VALUE... | remove INSTANCE... | undo [N] | redo [N])",
    .description = "Changes the edit kept in the picture's sidecar, FILE.bz (created when needed), " ++
        "in its current variant or --variant NAME. set KEY=VALUE sets a parameter (KEY = VALUE, " ++
        "three words, as get prints it, works too): KEY is module.field or module:instance.field, " ++
        "the instance added when the edit lacks it (bayerz modules --schema lists them). remove " ++
        "INSTANCE takes out module:instance (or a module's unnamed one: a module that runs once " ++
        "goes back to its defaults). Each change is one entry of the history; undo [N] takes back " ++
        "the last N (1 by default), redo [N] brings back what was undone, and a new change drops " ++
        "what is left to redo. A change made to the sidecar by hand is kept in the history and " ++
        "undone like any other. All the changes of one run are saved together or not at all.",
    .run = run,
};

const Action = enum { set, remove, undo, redo };

/// Most operands of one run.
const max_operands = 256;

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var positional: [max_operands + 2][]const u8 = undefined;
    var count: usize = 0;
    var variant_name: ?[]const u8 = null;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "--variant")) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "edit: --variant needs a value", .{});
            variant_name = ctx.args[k];
        } else if (std.mem.startsWith(u8, arg, "--") or (arg.len > 1 and arg[0] == '-' and !std.ascii.isDigit(arg[1]) and arg[1] != '.')) {
            return ctx.fail(.usage, "edit: unknown option '{f}'", .{cli.text(arg)});
        } else {
            if (count == positional.len) return ctx.fail(.usage, "edit: {d} changes at most in one run", .{max_operands});
            positional[count] = arg;
            count += 1;
        }
    }
    if (count == 0) return ctx.fail(.usage, "edit: missing FILE", .{});
    if (count == 1) return ctx.fail(.usage, "edit: missing set, remove, undo or redo", .{});
    const file = positional[0];
    const action = std.meta.stringToEnum(Action, positional[1]) orelse
        return ctx.fail(.usage, "edit: '{f}' is not set, remove, undo or redo", .{cli.text(positional[1])});
    const operands = positional[2..count];

    var steps: usize = 1;
    switch (action) {
        .set, .remove => if (operands.len == 0)
            return ctx.fail(.usage, "edit {t}: missing {s}", .{ action, if (action == .set) "KEY=VALUE" else "INSTANCE" }),
        .undo, .redo => {
            if (operands.len > 1) return ctx.fail(.usage, "edit {t}: takes one number at most", .{action});
            if (operands.len == 1) steps = std.fmt.parseInt(u16, operands[0], 10) catch 0;
            if (steps == 0 or steps > Variant.max_history)
                return ctx.fail(.usage, "edit {t}: '{f}' is not a count of 1 to {d}", .{ action, cli.text(operands[0]), Variant.max_history });
        },
    }

    var opened = switch (try sidecars.open(ctx, file)) {
        .opened => |o| o,
        .failed => |code| return code,
    };
    defer opened.deinit(ctx.gpa);
    const s = &opened.sidecar;
    const index = switch (try sidecars.pick(ctx, "edit", s, variant_name)) {
        .index => |i| i,
        .failed => |code| return code,
    };
    const name = s.variants.items[index].name;
    const v = &s.variants.items[index].variant;
    const now = std.Io.Clock.real.now(ctx.io).toSeconds();

    // What was changed, for the report: the `set` texts and the keys removed.
    var done: std.ArrayList([]u8) = .empty;
    defer {
        for (done.items) |d| ctx.gpa.free(d);
        done.deinit(ctx.gpa);
    }
    switch (action) {
        .set => {
            var n: usize = 0;
            while (n < operands.len) : (n += 1) {
                const arg = operands[n];
                var key: []const u8 = undefined;
                var value: []const u8 = undefined;
                if (n + 2 < operands.len and std.mem.eql(u8, operands[n + 1], "=") and std.mem.indexOfScalar(u8, arg, '=') == null) {
                    key = arg;
                    value = operands[n + 2];
                    n += 2;
                } else if (std.mem.indexOfScalar(u8, arg, '=')) |eq| {
                    key = arg[0..eq];
                    value = arg[eq + 1 ..];
                } else return ctx.fail(.usage, "edit set: '{f}' is not KEY=VALUE", .{cli.text(arg)});
                var why: core.Diagnostic = .{ .reason = "invalid" };
                const text = modules.Edit.normalize(ctx.gpa, key, value, &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return ctx.fail(.usage, "edit set {f}={f}: {s}", .{ cli.text(key), cli.text(value), why.reason }),
                };
                {
                    errdefer ctx.gpa.free(text);
                    v.apply(ctx.gpa, .{ .set = text }, now, &why) catch |err| switch (err) {
                        error.OutOfMemory => return error.OutOfMemory,
                        else => return ctx.fail(.usage, "edit set {f}={f}: {s}", .{ cli.text(key), cli.text(value), why.reason }),
                    };
                    try done.append(ctx.gpa, text);
                }
            }
        },
        .remove => for (operands) |key| {
            var why: core.Diagnostic = .{ .reason = "invalid" };
            v.apply(ctx.gpa, .{ .remove = key }, now, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return ctx.fail(.usage, "edit remove {f}: {s}", .{ cli.text(key), why.reason }),
            };
            const copy = try ctx.gpa.dupe(u8, key);
            errdefer ctx.gpa.free(copy);
            try done.append(ctx.gpa, copy);
        },
        .undo => {
            const can = try v.undoable(ctx.gpa);
            v.undo(ctx.gpa, steps, now) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return nothing(ctx, action, opened.path, name, can),
            };
        },
        .redo => {
            const can = try v.redoable(ctx.gpa);
            v.redo(ctx.gpa, steps) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return nothing(ctx, action, opened.path, name, can),
            };
        },
    }
    if (try sidecars.save(ctx, opened.path, s)) |code| return code;

    const undo_left = try v.undoable(ctx.gpa);
    const redo_left = try v.redoable(ctx.gpa);
    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = ctx.out };
        try jw.beginObject();
        try jw.objectField("sidecar");
        try jw.write(cli.text(opened.path));
        try jw.objectField("variant");
        try jw.write(name);
        try jw.objectField("action");
        try jw.write(@tagName(action));
        switch (action) {
            .set, .remove => {
                try jw.objectField("changes");
                try jw.beginArray();
                for (done.items) |d| try jw.write(cli.text(d));
                try jw.endArray();
            },
            .undo, .redo => {
                try jw.objectField("steps");
                try jw.write(steps);
            },
        }
        try jw.objectField("undo");
        try jw.write(undo_left);
        try jw.objectField("redo");
        try jw.write(redo_left);
        try jw.endObject();
        try ctx.out.writeByte('\n');
        return .ok;
    }
    for (done.items) |d| switch (action) {
        .set => {
            const eq = std.mem.indexOfScalar(u8, d, '=').?;
            try ctx.out.print("{s} = {s}\n", .{ d[0..eq], d[eq + 1 ..] });
        },
        .remove => try ctx.out.print("removed {f}\n", .{cli.text(d)}),
        .undo, .redo => unreachable,
    };
    try ctx.out.print("{f} ({s}): ", .{ cli.text(opened.path), name });
    switch (action) {
        .set, .remove => try ctx.out.writeAll("saved"),
        .undo => try ctx.out.print("undid {d} change{s}", .{ steps, plural(steps) }),
        .redo => try ctx.out.print("redid {d} change{s}", .{ steps, plural(steps) }),
    }
    try ctx.out.print("; {d} to undo, {d} to redo\n", .{ undo_left, redo_left });
    return .ok;
}

fn nothing(ctx: *const cli.Context, action: Action, path: []const u8, name: []const u8, can: usize) cli.Error!cli.ExitCode {
    if (can == 0) return ctx.fail(.failure, "edit {t}: nothing to {t} in {f} ({s})", .{ action, action, cli.text(path), name });
    return ctx.fail(.failure, "edit {t}: only {d} change{s} to {t} in {f} ({s})", .{ action, can, plural(can), action, cli.text(path), name });
}

fn plural(n: usize) []const u8 {
    return if (n == 1) "" else "s";
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;
const Sidecar = edit.Sidecar;

fn sidecarOf(f: *Fixture) !Sidecar {
    const bytes = try f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(bytes);
    return Sidecar.parse(testing.allocator, bytes, null);
}

fn runArgs(f: *Fixture, extra: []const []const u8) !cli_testing.Run {
    var args: std.ArrayList([]const u8) = .empty;
    defer args.deinit(testing.allocator);
    try args.appendSlice(testing.allocator, &.{ "edit", f.path });
    try args.appendSlice(testing.allocator, extra);
    return runCli(args.items);
}

test "edit: set, remove, undo, redo, each change one entry" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();

    {
        var r = try runArgs(&f, &.{ "set", "exposure.ev=+0.50", "exposure:sky.ev", "=", "-1" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try testing.expect(std.mem.startsWith(u8, r.out.written(), "exposure.ev = 0.5\nexposure:sky.ev = -1\n"));
        try expectContains(r.out.written(), "shot.orf.bz (default): saved; 2 to undo, 0 to redo\n");
    }
    {
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        const v = s.active();
        try testing.expectEqual(2, v.history.items.len);
        try testing.expectEqualStrings("exposure.ev=0.5", v.history.items[0].op.set);
        try testing.expectEqual(@as(f32, -1), v.edit.find(.exposure, "sky").?.params.exposure.ev);
    }
    {
        var r = try runArgs(&f, &.{ "remove", "exposure:sky" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "removed exposure:sky\n");
        try expectContains(r.out.written(), "saved; 3 to undo, 0 to redo\n");
    }
    {
        var r = try runArgs(&f, &.{ "undo", "2" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "(default): undid 2 changes; 1 to undo, 2 to redo\n");
        var l = try runCli(&.{ "variant", f.path });
        defer l.deinit();
        try testing.expectEqualStrings("* default  1 instance, 1 change, 2 undone\n", l.out.written());
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(null, s.active().edit.find(.exposure, "sky"));
        try testing.expectEqual(@as(f32, 0.5), s.active().edit.find(.exposure, "").?.params.exposure.ev);
    }
    {
        var r = try runArgs(&f, &.{"redo"});
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "redid 1 change; 2 to undo, 1 to redo\n");
    }
    {
        var r = try runCli(&.{ "--json", "edit", f.path, "set", "exposure.ev=1" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
        defer parsed.deinit();
        const o = parsed.value.object;
        try testing.expectEqualStrings("default", o.get("variant").?.string);
        try testing.expectEqualStrings("exposure.ev=1", o.get("changes").?.array.items[0].string);
        try testing.expectEqual(3, o.get("undo").?.integer);
        try testing.expectEqual(0, o.get("redo").?.integer); // the new change dropped it
    }
}

test "edit: --variant changes that one and leaves the current one current" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    {
        var r = try runCli(&.{ "variant", f.path, "create", "punchy" });
        defer r.deinit();
        var back = try runCli(&.{ "variant", f.path, "switch", "default" });
        defer back.deinit();
    }
    var r = try runArgs(&f, &.{ "--variant", "punchy", "set", "exposure.ev=2" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), "(punchy): saved");
    var s = try sidecarOf(&f);
    defer s.deinit(testing.allocator);
    try testing.expectEqualStrings("default", s.currentName());
    try testing.expectEqual(0, s.active().edit.instances.items.len);
    try testing.expectEqual(@as(f32, 2), s.variants.items[s.find("punchy").?].variant.edit.find(.exposure, "").?.params.exposure.ev);
}

test "edit: what is refused, and nothing is written then" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const missing = try std.fmt.bufPrint(&buf, "{s}x", .{f.path});
    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{"edit"}, .code = .usage, .says = "edit: missing FILE" },
        .{ .args = &.{ "edit", f.path }, .code = .usage, .says = "missing set, remove, undo or redo" },
        .{ .args = &.{ "edit", f.path, "put", "a=1" }, .code = .usage, .says = "is not set, remove, undo or redo" },
        .{ .args = &.{ "edit", f.path, "set" }, .code = .usage, .says = "edit set: missing KEY=VALUE" },
        .{ .args = &.{ "edit", f.path, "remove" }, .code = .usage, .says = "edit remove: missing INSTANCE" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev" }, .code = .usage, .says = "is not KEY=VALUE" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev", "=" }, .code = .usage, .says = "is not KEY=VALUE" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev=11" }, .code = .usage, .says = "edit set exposure.ev=11: out of range" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev=1", "agx:a.x=1" }, .code = .usage, .says = "module has one instance only" },
        .{ .args = &.{ "edit", f.path, "set", "vignette.amount=1" }, .code = .usage, .says = "unknown module" },
        .{ .args = &.{ "edit", f.path, "remove", "exposure:sky" }, .code = .usage, .says = "edit remove exposure:sky: the edit has no such instance" },
        .{ .args = &.{ "edit", f.path, "remove", "exposure.ev" }, .code = .usage, .says = "names a parameter, not an instance" },
        .{ .args = &.{ "edit", f.path, "undo" }, .code = .failure, .says = "edit undo: nothing to undo in" },
        .{ .args = &.{ "edit", f.path, "redo", "3" }, .code = .failure, .says = "edit redo: nothing to redo" },
        .{ .args = &.{ "edit", f.path, "undo", "0" }, .code = .usage, .says = "'0' is not a count of 1 to 1000" },
        .{ .args = &.{ "edit", f.path, "undo", "1", "2" }, .code = .usage, .says = "takes one number at most" },
        .{ .args = &.{ "edit", f.path, "--variant", "b", "set", "exposure.ev=1" }, .code = .usage, .says = "edit: no variant 'b' (there is default)" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev=1", "--variant" }, .code = .usage, .says = "--variant needs a value" },
        .{ .args = &.{ "edit", f.path, "--force", "set", "exposure.ev=1" }, .code = .usage, .says = "unknown option '--force'" },
        .{ .args = &.{ "edit", missing, "set", "exposure.ev=1" }, .code = .failure, .says = "no such file" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "shot.orf.bz", .{}));

    // A run with one bad change saves none of them; asking for more undo than there is changes
    // nothing either.
    {
        var r = try runArgs(&f, &.{ "set", "exposure.ev=1" });
        defer r.deinit();
    }
    const before = try f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(before);
    for ([_][]const []const u8{ &.{ "set", "exposure.ev=2", "exposure.ev=x" }, &.{ "undo", "2" }, &.{"redo"} }) |extra| {
        var r = try runArgs(&f, extra);
        defer r.deinit();
        try testing.expect(r.code != .ok);
        const after = try f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
        defer testing.allocator.free(after);
        try testing.expectEqualStrings(before, after);
    }
    var r = try runArgs(&f, &.{ "undo", "2" });
    defer r.deinit();
    try expectContains(r.err.written(), "only 1 change to undo");
}

test "edit: a negative value is a value, not an option" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var r = try runArgs(&f, &.{ "set", "exposure.ev", "=", "-0.5" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), "exposure.ev = -0.5\n");
}

test "edit and get: out of memory anywhere is reported as such, and the sidecar is whole" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    const runs = [_][]const []const u8{
        &.{ "edit", f.path, "set", "exposure.ev=1", "exposure:sky.ev=-1" },
        &.{ "edit", f.path, "remove", "exposure:sky" },
        &.{ "edit", f.path, "undo", "2" },
        &.{ "edit", f.path, "redo" },
        &.{ "get", f.path },
        &.{ "--json", "get", f.path, "exposure.ev" },
    };
    for (runs) |args| {
        // Every run starts from the sidecar the previous one left.
        const start = f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited) catch null;
        defer if (start) |b| testing.allocator.free(b);
        var fail_index: usize = 0;
        while (true) : (fail_index += 1) {
            if (start) |b| try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = b });
            var failing: std.testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = fail_index });
            var out: std.Io.Writer.Allocating = .init(testing.allocator);
            defer out.deinit();
            var err: std.Io.Writer.Allocating = .init(testing.allocator);
            defer err.deinit();
            const code = try cli.run(failing.allocator(), testing.io, .{ .decoder = .in_process }, args, &out.writer, &err.writer);
            if (!failing.has_induced_failure) {
                try testing.expectEqual(.ok, code);
                break;
            }
            try testing.expectEqual(.failure, code);
            // Whatever is on disk reads.
            const now = f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited) catch continue;
            defer testing.allocator.free(now);
            var s = try Sidecar.parse(testing.allocator, now, null);
            s.deinit(testing.allocator);
        }
    }
}
