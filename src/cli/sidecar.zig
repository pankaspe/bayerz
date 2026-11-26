//! Sidecars for the commands: where a picture's is, reading one with its problems reported, and
//! writing one so that it is replaced whole or not at all.

const std = @import("std");
const core = @import("bz_core");
const edit = @import("bz_edit");
const cli = @import("root.zig");
const Sidecar = edit.Sidecar;

/// The sidecar of picture `file`: `file` with `.bz` added. The caller frees it.
pub fn pathFor(gpa: std.mem.Allocator, file: []const u8) std.mem.Allocator.Error![]u8 {
    return std.mem.concat(gpa, u8, &.{ file, edit.extension });
}

pub const Loaded = union(enum) {
    /// No sidecar at that path (allowed only when not `required`).
    none,
    sidecar: Sidecar,
    /// Reported; the command ends with this code.
    failed: cli.ExitCode,
};

/// Reads the sidecar at `path`. A missing one is `.none` unless `required`.
pub fn load(ctx: *const cli.Context, path: []const u8, required: bool) cli.Error!Loaded {
    const bytes = std.Io.Dir.cwd().readFileAlloc(ctx.io, path, ctx.gpa, .limited(Sidecar.max_bytes + 1)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return if (required) .{ .failed = try ctx.fail(.failure, "{f}: no such file", .{cli.text(path)}) } else .none,
        error.StreamTooLong => return .{ .failed = try ctx.fail(.invalid_input, "{f}: sidecar over {d} bytes", .{ cli.text(path), Sidecar.max_bytes }) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot read ({t})", .{ cli.text(path), err }) },
    };
    defer ctx.gpa.free(bytes);
    var why: core.Diagnostic = .{ .reason = "invalid" };
    const s = Sidecar.parse(ctx.gpa, bytes, &why) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.NewerSchema => return .{ .failed = try ctx.fail(.unsupported, "{f}: written by a newer Bayerz (format {d}; this one reads up to {d})", .{ cli.text(path), why.value orelse 0, Sidecar.schema }) },
        else => {
            const at = edit.zon.position(bytes, why.offset orelse 0);
            return .{ .failed = try ctx.fail(.invalid_input, "{f}:{d}:{d}: {s}", .{ cli.text(path), at.line, at.column, why.reason }) };
        },
    };
    return .{ .sidecar = s };
}

/// Writes `s` to `path`, replacing what was there only once the new file is complete. Returns
/// null, or the code of a failure it reported.
pub fn save(ctx: *const cli.Context, path: []const u8, s: *const Sidecar) cli.Error!?cli.ExitCode {
    const bytes = s.serialize(ctx.gpa) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooLarge => return try ctx.fail(.failure, "{f}: the sidecar would be over {d} bytes", .{ cli.text(path), Sidecar.max_bytes }),
    };
    defer ctx.gpa.free(bytes);
    var atomic = std.Io.Dir.cwd().createFileAtomic(ctx.io, path, .{ .replace = true }) catch |err|
        return try ctx.fail(.failure, "{f}: cannot create ({t})", .{ cli.text(path), err });
    defer atomic.deinit(ctx.io);
    var fw = atomic.file.writer(ctx.io, &.{});
    fw.interface.writeAll(bytes) catch return try ctx.fail(.failure, "{f}: cannot write ({t})", .{ cli.text(path), fw.err orelse error.WriteFailed });
    atomic.replace(ctx.io) catch |err| return try ctx.fail(.failure, "{f}: cannot replace ({t})", .{ cli.text(path), err });
    return null;
}

/// A picture's sidecar, read for a command that may change it.
pub const Opened = struct {
    /// `FILE.bz`, owned.
    path: []u8,
    /// The one read, or a new one (one empty variant) when there was none.
    sidecar: Sidecar,
    exists: bool,

    pub fn deinit(o: *Opened, gpa: std.mem.Allocator) void {
        gpa.free(o.path);
        o.sidecar.deinit(gpa);
        o.* = undefined;
    }
};

pub const Opening = union(enum) {
    opened: Opened,
    /// Reported; the command ends with this code.
    failed: cli.ExitCode,
};

/// Reads the sidecar of picture `file`, which must exist: a typo must not leave a sidecar of
/// nothing behind.
pub fn open(ctx: *const cli.Context, file: []const u8) cli.Error!Opening {
    std.Io.Dir.cwd().access(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return .{ .failed = try ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(file), err }) },
    };
    const path = try pathFor(ctx.gpa, file);
    errdefer ctx.gpa.free(path);
    switch (try load(ctx, path, false)) {
        .none => return .{ .opened = .{ .path = path, .sidecar = try Sidecar.init(ctx.gpa), .exists = false } },
        .sidecar => |s| return .{ .opened = .{ .path = path, .sidecar = s, .exists = true } },
        .failed => |code| {
            ctx.gpa.free(path);
            return .{ .failed = code };
        },
    }
}

/// The index of variant `name` (the current one when null), or the code of the failure reported
/// when `s` has none of that name.
pub fn pick(ctx: *const cli.Context, comptime command: []const u8, s: *const Sidecar, name: ?[]const u8) cli.Error!union(enum) { index: usize, failed: cli.ExitCode } {
    const n = name orelse return .{ .index = s.current };
    if (s.find(n)) |i| return .{ .index = i };
    var buf: [Sidecar.max_variants * 34]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    for (s.variants.items, 0..) |v, i| w.print("{s}{s}", .{ if (i == 0) "" else ", ", v.name }) catch {};
    return .{ .failed = try ctx.fail(.usage, command ++ ": no variant '{f}' (there is {s})", .{ cli.text(n), w.buffered() }) };
}

/// Writes `v` as a JSON number, spelled as sidecars spell it.
pub fn jsonFloat(jw: *std.json.Stringify, v: f32) std.Io.Writer.Error!void {
    try jw.beginWriteRaw();
    try @import("bz_pipe").param.writeFloat(jw.writer, v);
    jw.endWriteRaw();
}

/// An edit ready to develop with, or the code of the failure reported.
pub const Chosen = union(enum) {
    edit: @import("bz_modules").Edit,
    failed: cli.ExitCode,
};

/// A copy of the edit of variant `name` (the current one when null) of `s`, or an empty edit
/// when there is no sidecar (`s` null; then `name` must be null too), with `sets` (`KEY=VALUE`)
/// applied over it.
pub fn chooseEdit(ctx: *const cli.Context, comptime command: []const u8, s: ?*const Sidecar, name: ?[]const u8, sets: []const []const u8) cli.Error!Chosen {
    const modules = @import("bz_modules");
    var e: modules.Edit = .{};
    errdefer e.deinit(ctx.gpa);
    if (s) |sc| {
        const i = switch (try pick(ctx, command, sc, name)) {
            .index => |i| i,
            .failed => |code| return .{ .failed = code },
        };
        e = try sc.variants.items[i].variant.edit.clone(ctx.gpa);
    } else if (name) |n| {
        return .{ .failed = try ctx.fail(.usage, command ++ ": no sidecar, so no variant '{f}'", .{cli.text(n)}) };
    }
    for (sets) |arg| {
        const eq = std.mem.indexOfScalar(u8, arg, '=') orelse {
            e.deinit(ctx.gpa);
            return .{ .failed = try ctx.fail(.usage, command ++ ": --set takes KEY=VALUE, not '{f}'", .{cli.text(arg)}) };
        };
        var why: core.Diagnostic = .{ .reason = "invalid" };
        e.set(ctx.gpa, arg[0..eq], arg[eq + 1 ..], &why) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                e.deinit(ctx.gpa);
                return .{ .failed = try ctx.fail(.usage, command ++ ": --set {f}: {s}", .{ cli.text(arg), why.reason }) };
            },
        };
    }
    return .{ .edit = e };
}

/// Refuses `e` for command `what`: one of its instances has a gradient or ellipse mask, which
/// cannot be developed yet. Names the instance.
pub fn refuseDrawn(ctx: *const cli.Context, what: []const u8, e: *const @import("bz_modules").Edit) cli.Error!cli.ExitCode {
    const modules = @import("bz_modules");
    var buf: [80]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    if (modules.plan.drawn(e)) |i| modules.Edit.writeKey(i, &w) catch {};
    return ctx.fail(.unsupported, "{s}: {s} has a gradient or ellipse in its mask: drawn masks are not supported yet (version 0.5.10); give it another mask with bayerz edit FILE mask", .{ what, w.buffered() });
}
