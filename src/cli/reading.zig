//! How commands read RAW files: never in this process when a helper is configured. Each
//! request goes to a sandboxed `bayerz-decode` (or, in tests, the same code in process), and
//! what comes back is checked before a command uses it.

const std = @import("std");
const core = @import("bz_core");
const isolate = @import("bz_isolate");
const cli = @import("root.zig");

pub const Report = isolate.Pool.Report;
pub const Error = isolate.Pool.Error;
pub const Decoded = isolate.Isolation.Decoded;
pub const Document = isolate.Isolation.Document;
pub const Preview = isolate.Isolation.Preview;
pub const Describe = isolate.Isolation.Describe;

/// The sensor data of `file`.
pub fn decode(ctx: *const cli.Context, file: std.Io.File, report: *Report) Error!Decoded {
    return switch (ctx.decoder) {
        .in_process => {
            var iso: isolate.Isolation = .init(.in_process);
            return iso.decode(ctx.gpa, ctx.io, file, report);
        },
        .helper => |path| {
            var pool = try startPool(ctx, path);
            defer finish(ctx, &pool);
            return pool.decode(ctx.gpa, file, report);
        },
    };
}

/// The sensor data of `file` and, in `summary`, what it says about itself as JSON (owned by
/// the caller; null when it could not be read: the picture does not need it), both by one
/// helper.
pub fn decodeDescribed(ctx: *const cli.Context, file: std.Io.File, report: *Report, summary: *?[]u8) Error!Decoded {
    switch (ctx.decoder) {
        .in_process => {
            var decoded = try decodeWith(ctx, null, file, report);
            errdefer decoded.deinit(ctx.gpa);
            summary.* = try summaryWith(ctx, null, file);
            return decoded;
        },
        .helper => |path| {
            var pool = try startPool(ctx, path);
            defer finish(ctx, &pool);
            var decoded = try pool.decode(ctx.gpa, file, report);
            errdefer decoded.deinit(ctx.gpa);
            summary.* = try summaryWith(ctx, &pool, file);
            return decoded;
        },
    }
}

/// What `file` says about itself as JSON, read by a helper of `helpers` (or in this process
/// without one), owned by the caller; null when it cannot be read.
pub fn summaryWith(ctx: *const cli.Context, helpers: ?*isolate.Pool, file: std.Io.File) error{OutOfMemory}!?[]u8 {
    var doc = (if (helpers) |p| p.describe(ctx.gpa, file, .{ .json = true }, null) else blk: {
        var iso: isolate.Isolation = .init(.in_process);
        break :blk iso.describe(ctx.gpa, ctx.io, file, .{ .json = true }, null);
    }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
    defer doc.deinit(ctx.gpa);
    return try ctx.gpa.dupe(u8, doc.bytes);
}

/// The sensor data of `file`, read by a helper of `pool` (shared by the files of a batch) or,
/// without one, in this process (tests).
pub fn decodeWith(ctx: *const cli.Context, helpers: ?*isolate.Pool, file: std.Io.File, report: *Report) Error!Decoded {
    if (helpers) |p| return p.decode(ctx.gpa, file, report);
    var iso: isolate.Isolation = .init(.in_process);
    return iso.decode(ctx.gpa, ctx.io, file, report);
}

/// Helpers for a batch: `size` at most alive at once; null when files are read in this process.
pub fn batchPool(ctx: *const cli.Context, size: u16) error{OutOfMemory}!?isolate.Pool {
    return switch (ctx.decoder) {
        .in_process => null,
        .helper => |path| try isolate.Pool.init(ctx.gpa, ctx.io, .{ .argv = &.{ path, "--serve" }, .size = size }),
    };
}

/// Stops a batch's helpers.
pub fn finishPool(ctx: *const cli.Context, p: *isolate.Pool) void {
    finish(ctx, p);
}

/// What `file` says about itself, written as `options` asks.
pub fn describe(ctx: *const cli.Context, file: std.Io.File, options: Describe, report: *Report) Error!Document {
    return switch (ctx.decoder) {
        .in_process => {
            var iso: isolate.Isolation = .init(.in_process);
            return iso.describe(ctx.gpa, ctx.io, file, options, report);
        },
        .helper => |path| {
            var pool = try startPool(ctx, path);
            defer finish(ctx, &pool);
            return pool.describe(ctx.gpa, file, options, report);
        },
    };
}

/// Where the largest JPEG embedded in `file` lies, if anywhere.
pub fn preview(ctx: *const cli.Context, file: std.Io.File, report: *Report) Error!?Preview {
    return switch (ctx.decoder) {
        .in_process => {
            var iso: isolate.Isolation = .init(.in_process);
            return iso.preview(ctx.gpa, ctx.io, file, report);
        },
        .helper => |path| {
            var pool = try startPool(ctx, path);
            defer finish(ctx, &pool);
            return pool.preview(ctx.gpa, file, report);
        },
    };
}

/// One helper: a command reads one file.
/// Stops the helper; one that leaked or had to be killed is worth a line.
fn finish(ctx: *const cli.Context, pool: *isolate.Pool) void {
    if (!pool.stop() and !ctx.json) ctx.err.print("bayerz: warning: the decoder did not exit cleanly\n", .{}) catch {};
    pool.deinit();
}

fn startPool(ctx: *const cli.Context, path: []const u8) error{OutOfMemory}!isolate.Pool {
    return isolate.Pool.init(ctx.gpa, ctx.io, .{ .argv = &.{ path, "--serve" }, .size = 1 });
}

/// Reports why `file` could not be read: what the reader said, or what happened to the
/// helper. Returns the exit code.
pub fn fail(ctx: *const cli.Context, file: []const u8, err: Error, d: core.Diagnostic) cli.Error!cli.ExitCode {
    return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.Unsupported => ctx.fail(.unsupported, "{s}: not supported yet: {f}", .{ file, d }),
        error.FileTooLarge => ctx.fail(.unsupported, "{s}: larger than {d} MiB", .{ file, core.limits.max_file_size >> 20 }),
        error.InvalidData => ctx.fail(.invalid_input, "{s}: damaged: {f}", .{ file, d }),
        error.ReadFailed => ctx.fail(.failure, "{s}: read error", .{file}),
        // The file made the decoder die: damaged, or built to attack it.
        error.HelperCrashed => ctx.fail(.invalid_input, "{s}: the decoder died reading it ({s})", .{ file, d.reason }),
        error.TimedOut => ctx.fail(.failure, "{s}: the decoder took too long", .{file}),
        error.HelperUnavailable, error.HelperGone, error.HelperFailed => ctx.fail(.failure, "{s}: decoder failure: {s}", .{ file, d.reason }),
    };
}
