//! The index's file: `index.bzx` in Bayerz's data folder (`$XDG_DATA_HOME/bayerz`, else
//! `~/.local/share/bayerz`). Written in one step (a new file renamed over the old); a file
//! that cannot be read back is left for a fresh index, rebuilt by the next scans.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Index = @import("Index.zig");

pub const file_name = "index.bzx";
/// Largest index file read.
pub const max_bytes = 1 << 30;

/// Bayerz's data folder from the environment's `XDG_DATA_HOME` and `HOME` (either may be
/// null): absolute, in `arena`; null when neither gives one.
pub fn dataDir(arena: Allocator, xdg_data_home: ?[]const u8, home: ?[]const u8) Allocator.Error!?[]const u8 {
    if (xdg_data_home) |x| if (x.len > 0 and x[0] == '/') return try std.fs.path.join(arena, &.{ x, "bayerz" });
    if (home) |h| if (h.len > 0 and h[0] == '/') return try std.fs.path.join(arena, &.{ h, ".local", "share", "bayerz" });
    return null;
}

pub const Loaded = struct {
    index: Index,
    /// Why the file on disk was not used, when it was not; null when read or missing.
    refused: ?anyerror = null,
};

/// The index in `dir` (absolute), or an empty one when there is none or it is unreadable.
pub fn load(gpa: Allocator, io: std.Io, dir: []const u8) Allocator.Error!Loaded {
    const path = try std.fs.path.join(gpa, &.{ dir, file_name });
    defer gpa.free(path);
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_bytes)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return .{ .index = try .init(gpa) },
        else => return .{ .index = try .init(gpa), .refused = err },
    };
    defer gpa.free(bytes);
    const index = Index.decode(gpa, bytes) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidIndex => return .{ .index = try .init(gpa), .refused = err },
    };
    return .{ .index = index };
}

/// Writes `x` to `dir` (absolute, made when missing) in one step.
pub fn save(gpa: Allocator, io: std.Io, dir: []const u8, x: *const Index) !void {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    x.encode(&out.writer) catch return error.OutOfMemory;
    var folder = try std.Io.Dir.cwd().createDirPathOpen(io, dir, .{});
    defer folder.close(io);
    var atomic = try folder.createFileAtomic(io, file_name, .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(out.written()) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}
