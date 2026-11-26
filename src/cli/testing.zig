//! Helpers for the CLI's tests: run `bayerz` in-process, files in a temporary directory.
//! Only referenced from tests.

const std = @import("std");
const testing = std.testing;
const raw = @import("bz_raw");
const cli = @import("root.zig");

/// The output of one `bayerz` run.
pub const Run = struct {
    code: cli.ExitCode,
    out: std.Io.Writer.Allocating,
    err: std.Io.Writer.Allocating,

    pub fn deinit(r: *Run) void {
        r.out.deinit();
        r.err.deinit();
    }
};

pub fn runCli(args: []const []const u8) !Run {
    return runWith(.{ .decoder = .in_process }, args);
}

/// As `runCli`, with the output taken for a terminal.
pub fn runCliOnTerminal(args: []const []const u8) !Run {
    return runWith(.{ .decoder = .in_process, .terminal = true }, args);
}

fn runWith(setup: cli.Setup, args: []const []const u8) !Run {
    var r: Run = .{ .code = .ok, .out = .init(testing.allocator), .err = .init(testing.allocator) };
    errdefer r.deinit();
    r.code = try cli.run(testing.allocator, testing.io, setup, args, &r.out.writer, &r.err.writer);
    return r;
}

/// A temporary directory with `name` holding `bytes`; `path` is relative to the cwd.
pub const Fixture = struct {
    tmp: testing.TmpDir,
    path_buf: [128]u8 = undefined,
    path: []const u8 = "",

    pub fn init(f: *Fixture, name: []const u8, bytes: []const u8) !void {
        f.tmp = testing.tmpDir(.{});
        errdefer f.tmp.cleanup();
        try f.tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = bytes });
        f.path = try std.fmt.bufPrint(&f.path_buf, ".zig-cache/tmp/{s}/{s}", .{ &f.tmp.sub_path, name });
    }

    pub fn deinit(f: *Fixture) void {
        f.tmp.cleanup();
    }
};

pub fn om1File(f: *Fixture) !void {
    const bytes = try raw.testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(bytes);
    try f.init("om1.orf", bytes);
}

pub fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.indexOf(u8, haystack, needle) == null) {
        std.debug.print("missing: \"{s}\"\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedSubstring;
    }
}
