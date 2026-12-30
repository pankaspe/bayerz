//! A place's folders: the folders right inside one, each with its photos (in it and below)
//! and whether folders are inside it in turn. Those holding photos are known from the index,
//! so a place whose disk is not connected has its folders too; the others from the last
//! listing of the disk (`dirs`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Index = @import("Index.zig");

pub const Child = struct {
    /// A slice of an index photo's path, or of a listed folder's: valid while neither changes.
    name: []const u8,
    /// Its photos, in it and in the folders below.
    photos: u32,
    /// Folders are inside it.
    nested: bool,
};

/// The folders right inside `inside` ("" for the place's own folder; no slash at either end)
/// of the place `place`, by name, case aside (in `gpa`); `dirs` the place's folders as listed
/// (relative to it, as `inside`).
pub fn children(gpa: Allocator, x: *const Index, place: u16, inside: []const u8, dirs: []const []const u8) Allocator.Error![]Child {
    var found: std.StringArrayHashMapUnmanaged(Child) = .empty;
    defer found.deinit(gpa);
    for (x.photos.items, 0..) |p, i| {
        if (p.place != place or x.isFollower(i)) continue;
        const rest = below(inside, p.path) orelse continue;
        // A photo of the folder itself.
        const slash = std.mem.indexOfScalar(u8, rest, '/') orelse continue;
        if (slash == 0) continue;
        const gop = try found.getOrPut(gpa, rest[0..slash]);
        if (!gop.found_existing) gop.value_ptr.* = .{ .name = rest[0..slash], .photos = 0, .nested = false };
        gop.value_ptr.photos +|= 1;
        if (std.mem.indexOfScalarPos(u8, rest, slash + 1, '/') != null) gop.value_ptr.nested = true;
    }
    for (dirs) |d| {
        const rest = below(inside, d) orelse continue;
        if (rest.len == 0) continue;
        const slash = std.mem.indexOfScalar(u8, rest, '/');
        const name = rest[0 .. slash orelse rest.len];
        const gop = try found.getOrPut(gpa, name);
        if (!gop.found_existing) gop.value_ptr.* = .{ .name = name, .photos = 0, .nested = false };
        if (slash != null) gop.value_ptr.nested = true;
    }
    const out = try gpa.dupe(Child, found.values());
    std.mem.sort(Child, out, {}, byName);
    return out;
}

/// Folders are inside the place `place`'s own folder.
pub fn nested(x: *const Index, place: u16, dirs: []const []const u8) bool {
    for (dirs) |d| if (d.len > 0) return true;
    for (x.photos.items) |p| {
        if (p.place != place) continue;
        if (std.mem.indexOfScalar(u8, p.path, '/')) |s| if (s > 0) return true;
    }
    return false;
}

/// `path` (relative to its place) below the folder `inside`, relative to it; null when not
/// below it.
pub fn below(inside: []const u8, path: []const u8) ?[]const u8 {
    if (inside.len == 0) return path;
    if (path.len <= inside.len + 1 or !std.mem.startsWith(u8, path, inside) or path[inside.len] != '/') return null;
    return path[inside.len + 1 ..];
}

/// The folders holding `inside`, the place's own ("") first, `inside` left out: each a
/// prefix of it.
pub const Ancestors = struct {
    inside: []const u8,
    at: ?usize = 0,

    pub fn next(it: *Ancestors) ?[]const u8 {
        const at = it.at orelse return null;
        if (it.inside.len == 0) {
            it.at = null;
            return null;
        }
        it.at = if (std.mem.indexOfScalarPos(u8, it.inside, at, '/')) |s| s + 1 else null;
        return it.inside[0..if (at == 0) 0 else at - 1];
    }
};

pub fn ancestors(inside: []const u8) Ancestors {
    return .{ .inside = inside };
}

/// By name as the Library lists folders: case aside, then by bytes.
pub fn byName(_: void, x: Child, y: Child) bool {
    return lessName(x.name, y.name);
}

pub fn lessName(x: []const u8, y: []const u8) bool {
    const n = @min(x.len, y.len);
    for (x[0..n], y[0..n]) |p, q| {
        const lp = std.ascii.toLower(p);
        const lq = std.ascii.toLower(q);
        if (lp != lq) return lp < lq;
    }
    if (x.len != y.len) return x.len < y.len;
    return std.mem.order(u8, x, y) == .lt;
}

test {
    _ = @import("tests/folders_test.zig");
}
