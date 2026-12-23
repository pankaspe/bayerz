//! A photo's rating kept in its sidecar: the sidecar read again, the rating changed and the
//! file replaced whole or not at all. A sidecar that cannot be read is never written over; one
//! left holding nothing is deleted, and none is made to hold no rating.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Sidecar = @import("Sidecar.zig");
const extension = @import("root.zig").extension;
pub const Rating = Sidecar.Rating;

pub const Error = error{
    /// Written by a newer Bayerz: left as it is.
    NewerSchema,
    /// Not a sidecar this Bayerz reads: left as it is.
    InvalidSidecar,
    /// Over `Sidecar.max_bytes`.
    TooLarge,
};

/// Gives photo `photo` (a path in `dir`) the rating `rating` in its sidecar. Nothing is written
/// when it has it already.
pub fn write(gpa: Allocator, io: std.Io, dir: std.Io.Dir, photo: []const u8, rating: Rating) !void {
    // A typo must not leave a sidecar of nothing behind.
    _ = try dir.statFile(io, photo, .{});
    const path = try std.mem.concat(gpa, u8, &.{ photo, extension });
    defer gpa.free(path);
    var s = blk: {
        const bytes = dir.readFileAlloc(io, path, gpa, .limited(Sidecar.max_bytes + 1)) catch |err| switch (err) {
            error.FileNotFound => {
                if (rating == .none) return;
                break :blk try Sidecar.init(gpa);
            },
            error.StreamTooLong => return error.TooLarge,
            else => |e| return e,
        };
        defer gpa.free(bytes);
        break :blk Sidecar.parse(gpa, bytes, null) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.NewerSchema => return error.NewerSchema,
            error.TooLarge => return error.TooLarge,
            else => return error.InvalidSidecar,
        };
    };
    defer s.deinit(gpa);
    if (s.rating == rating) return;
    s.rating = rating;
    if (try s.bare(gpa)) {
        dir.deleteFile(io, path) catch |err| switch (err) {
            error.FileNotFound => {},
            else => |e| return e,
        };
        return;
    }
    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    var atomic = try dir.createFileAtomic(io, path, .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(bytes) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}

/// The rating of photo `photo` (a path in `dir`): `.none` without a sidecar.
pub fn read(gpa: Allocator, io: std.Io, dir: std.Io.Dir, photo: []const u8) !Rating {
    const path = try std.mem.concat(gpa, u8, &.{ photo, extension });
    defer gpa.free(path);
    const bytes = dir.readFileAlloc(io, path, gpa, .limited(Sidecar.max_bytes + 1)) catch |err| switch (err) {
        error.FileNotFound => return .none,
        error.StreamTooLong => return error.TooLarge,
        else => |e| return e,
    };
    defer gpa.free(bytes);
    const s = Sidecar.parse(gpa, bytes, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.NewerSchema => return error.NewerSchema,
        error.TooLarge => return error.TooLarge,
        else => return error.InvalidSidecar,
    };
    var owned = s;
    defer owned.deinit(gpa);
    return owned.rating;
}
