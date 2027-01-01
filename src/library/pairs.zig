//! A RAW and the JPEG of the same shot: in one folder, the same name but for the extension, taken
//! at the same time. They are one photo, the RAW, and the JPEG goes where it goes, to the trash
//! too: so a name alone is not enough (a camera's counter comes round again), and where either
//! time is not known they stay two photos. Two of either kind under one name pair with nothing
//! (which goes with which is not known).

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Index = @import("Index.zig");
const scan = @import("scan.zig");

pub const File = struct {
    /// Its folder and name; those of a folder are compared as given.
    path: []const u8 = "",
    /// Tells apart equal paths of different places.
    place: u16 = 0,
    /// Seconds by the camera's clock; null: not known, or not read yet.
    taken: ?i64 = null,
};

/// Seconds the two files' times may differ by.
pub const slack = 2;

pub fn isJpeg(name: []const u8) bool {
    const ext = std.fs.path.extension(name);
    return std.ascii.eqlIgnoreCase(ext, ".jpg") or std.ascii.eqlIgnoreCase(ext, ".jpeg");
}

const Stem = struct { place: u16, path: []const u8 };

const StemContext = struct {
    pub fn hash(_: StemContext, s: Stem) u64 {
        return std.hash.Wyhash.hash(s.place, s.path);
    }
    pub fn eql(_: StemContext, a: Stem, b: Stem) bool {
        return a.place == b.place and std.mem.eql(u8, a.path, b.path);
    }
};

const Found = struct { jpeg: u32, jpegs: u32 = 1, raw: u32 = 0, raws: u32 = 0 };

fn stemOf(f: File) Stem {
    return .{ .place = f.place, .path = f.path[0 .. f.path.len - std.fs.path.extension(f.path).len] };
}

/// `jpeg[i]`: the number of the JPEG of the RAW `files[i]`, null when it has none (and for every
/// file that is not a RAW).
pub fn find(gpa: Allocator, files: []const File, jpeg: []?u32) Allocator.Error!void {
    try byName(gpa, files, jpeg);
    for (files, jpeg) |f, *j| if (j.*) |k| {
        if (!together(f.taken, files[k].taken)) j.* = null;
    };
}

/// Whether both times are known and one shot's.
fn together(a: ?i64, b: ?i64) bool {
    const x = a orelse return false;
    const y = b orelse return false;
    return (std.math.sub(i64, @max(x, y), @min(x, y)) catch return false) <= slack;
}

/// `find` by the names alone: the files whose times are worth reading. Never enough to do
/// anything to a JPEG.
pub fn byName(gpa: Allocator, files: []const File, jpeg: []?u32) Allocator.Error!void {
    std.debug.assert(jpeg.len == files.len);
    @memset(jpeg, null);
    var stems: std.HashMapUnmanaged(Stem, Found, StemContext, 80) = .empty;
    defer stems.deinit(gpa);
    for (files, 0..) |f, i| {
        if (!isJpeg(f.path)) continue;
        const gop = try stems.getOrPut(gpa, stemOf(f));
        if (gop.found_existing) gop.value_ptr.jpegs += 1 else gop.value_ptr.* = .{ .jpeg = @intCast(i) };
    }
    if (stems.count() == 0) return;
    for (files, 0..) |f, i| {
        if (!scan.isRaw(f.path)) continue;
        const s = stems.getPtr(stemOf(f)) orelse continue;
        s.raw = @intCast(i);
        s.raws += 1;
    }
    var it = stems.valueIterator();
    while (it.next()) |s| {
        if (s.jpegs != 1 or s.raws != 1) continue;
        jpeg[s.raw] = s.jpeg;
    }
}

/// The JPEG of each photo of `paths` (absolute) as their folders are now on the disk, by its
/// name, null for those without one; none for a RAW whose JPEG is in `paths` itself. Texts in
/// `arena`. `times.taken(path)` says when a file, as it is now, was taken; null when not known.
pub fn onDisk(arena: Allocator, io: std.Io, paths: []const []const u8, times: anytype) Allocator.Error![]?[]const u8 {
    const out = try arena.alloc(?[]const u8, paths.len);
    @memset(out, null);
    var given: std.StringHashMapUnmanaged(void) = .empty;
    var folders: std.StringArrayHashMapUnmanaged(std.StringHashMapUnmanaged([]const u8)) = .empty;
    for (paths) |p| {
        try given.put(arena, p, {});
        if (!scan.isRaw(p)) continue;
        const folder = std.fs.path.dirname(p) orelse continue;
        const gop = try folders.getOrPut(arena, folder);
        if (!gop.found_existing) gop.value_ptr.* = .empty;
    }
    for (folders.keys(), folders.values()) |folder, *of| {
        var files: std.ArrayList(File) = .empty;
        list(arena, io, folder, &files) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            // Not read: its photos go without; what is done to them fails for itself.
            else => {
                std.log.info("{s}: not listed ({t})", .{ folder, err });
                continue;
            },
        };
        const jpeg = try arena.alloc(?u32, files.items.len);
        try byName(arena, files.items, jpeg);
        // The times asked only of the files that pair by name.
        for (files.items, jpeg) |*f, j| if (j) |k| {
            f.taken = times.taken(try core.path.join(arena, &.{ folder, f.path }));
            files.items[k].taken = times.taken(try core.path.join(arena, &.{ folder, files.items[k].path }));
        };
        try find(arena, files.items, jpeg);
        for (files.items, jpeg) |f, j| if (j) |k| try of.put(arena, f.path, files.items[k].path);
    }
    for (paths, out) |p, *o| {
        const of = folders.getPtr(std.fs.path.dirname(p) orelse continue) orelse continue;
        const name = of.get(std.fs.path.basename(p)) orelse continue;
        if (!given.contains(try core.path.join(arena, &.{ std.fs.path.dirname(p).?, name }))) o.* = name;
    }
    return out;
}

fn list(arena: Allocator, io: std.Io, folder: []const u8, files: *std.ArrayList(File)) !void {
    var dir = try std.Io.Dir.openDirAbsolute(io, folder, .{ .iterate = true });
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |e| {
        if (e.kind == .directory or !(scan.isRaw(e.name) or isJpeg(e.name))) continue;
        try files.append(arena, .{ .path = try arena.dupe(u8, e.name) });
    }
}

test {
    _ = @import("tests/pairs_test.zig");
}
