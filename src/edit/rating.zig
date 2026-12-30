//! A photo's rating and tags kept in its sidecar: the sidecar read again, they changed and the
//! file replaced whole or not at all. A sidecar that cannot be read is never written over; one
//! left holding nothing is deleted, and none is made to hold nothing.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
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

/// What changes of a photo: the tags of `add` given and those of `remove` taken away (sets, as
/// `core.tags`), the rating when there is one.
pub const Change = struct {
    rating: ?Rating = null,
    add: []const u8 = "",
    remove: []const u8 = "",
};

/// Gives photo `photo` (a path in `dir`) the rating `rating` in its sidecar. Nothing is written
/// when it has it already.
pub fn write(gpa: Allocator, io: std.Io, dir: std.Io.Dir, photo: []const u8, rating: Rating) !void {
    return change(gpa, io, dir, photo, .{ .rating = rating });
}

/// Makes the change `c` in the sidecar of photo `photo` (a path in `dir`). Nothing is written
/// when it changes nothing; `error.TooManyTags` when they would be too many.
pub fn change(gpa: Allocator, io: std.Io, dir: std.Io.Dir, photo: []const u8, c: Change) !void {
    // A typo must not leave a sidecar of nothing behind.
    _ = try dir.statFile(io, photo, .{});
    const path = try std.mem.concat(gpa, u8, &.{ photo, extension });
    defer gpa.free(path);
    var s = blk: {
        const bytes = dir.readFileAlloc(io, path, gpa, .limited(Sidecar.max_bytes + 1)) catch |err| switch (err) {
            error.FileNotFound => {
                if ((c.rating orelse .none) == .none and c.add.len == 0) return;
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
    const tags = try core.tags.change(gpa, s.tags, c.add, c.remove);
    const rating = c.rating orelse s.rating;
    if (s.rating == rating and std.mem.eql(u8, s.tags, tags)) return gpa.free(tags);
    gpa.free(s.tags);
    s.tags = tags;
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
    const s = try said(gpa, io, dir, photo);
    gpa.free(s.tags);
    return s.rating;
}

/// The rating and the tags (the caller's) of photo `photo`: none without a sidecar.
pub fn said(gpa: Allocator, io: std.Io, dir: std.Io.Dir, photo: []const u8) !Sidecar.Said {
    const path = try std.mem.concat(gpa, u8, &.{ photo, extension });
    defer gpa.free(path);
    const bytes = dir.readFileAlloc(io, path, gpa, .limited(Sidecar.max_bytes + 1)) catch |err| switch (err) {
        error.FileNotFound => return .{},
        error.StreamTooLong => return error.TooLarge,
        else => |e| return e,
    };
    defer gpa.free(bytes);
    var s = Sidecar.parse(gpa, bytes, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.NewerSchema => return error.NewerSchema,
        error.TooLarge => return error.TooLarge,
        else => return error.InvalidSidecar,
    };
    defer s.deinit(gpa);
    defer s.tags = &.{};
    return .{ .rating = s.rating, .tags = s.tags };
}
