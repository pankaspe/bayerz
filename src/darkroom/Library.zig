//! The Library's list: one folder's RAW photos and folders, listed by name (folders first),
//! to go in and out of and to open photos from. Hidden entries are left out. A folder of a
//! place is listed from the disk with each folder's photos counted from the index; a folder
//! of a place whose disk is not connected is listed from the index alone.

const std = @import("std");
const Allocator = std.mem.Allocator;
const library = @import("bz_library");
const Index = library.Index;

const Library = @This();

gpa: Allocator,
io: std.Io,
/// Absolute, owned; empty until `open`.
folder: []const u8 = "",
entries: std.ArrayList(Entry) = .empty,
/// The entries' names.
names: std.heap.ArenaAllocator,
selected: ?usize = null,
/// Why the folder could not be listed.
failure: ?anyerror = null,
/// Listed from the index: the folder's disk is not connected.
offline: bool = false,
/// Grows at each listing: what follows the list knows it changed.
listing: u64 = 0,

/// Entries listed at most (the rest left out).
pub const max_entries = 10_000;

pub const Entry = struct {
    name: []const u8,
    folder: bool,
    /// A folder's photos, in it and below, as the index has them; null outside a place.
    count: ?u32 = null,
};

pub const Go = union(enum) {
    up,
    /// Into the folder at this index.
    into: usize,
    /// To this folder (absolute), a place's.
    to: []const u8,
};

pub const isRaw = library.scan.isRaw;

pub fn init(gpa: Allocator, io: std.Io) Library {
    return .{ .gpa = gpa, .io = io, .names = .init(gpa) };
}

pub fn deinit(lib: *Library) void {
    if (lib.folder.len > 0) lib.gpa.free(lib.folder);
    lib.entries.deinit(lib.gpa);
    lib.names.deinit();
    lib.* = undefined;
}

/// Lists `folder` (absolute; copied). A folder that cannot be read is shown empty, `failure`
/// saying why.
pub fn open(lib: *Library, folder: []const u8) Allocator.Error!void {
    std.debug.assert(std.fs.path.isAbsolute(folder));
    const owned = try lib.gpa.dupe(u8, folder);
    if (lib.folder.len > 0) lib.gpa.free(lib.folder);
    lib.folder = owned;
    lib.entries.clearRetainingCapacity();
    _ = lib.names.reset(.free_all);
    lib.selected = null;
    lib.failure = null;
    lib.offline = false;
    lib.listing +%= 1;
    lib.list() catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {
            lib.entries.clearRetainingCapacity();
            lib.failure = err;
        },
    };
}

fn list(lib: *Library) !void {
    var dir = try std.Io.Dir.openDirAbsolute(lib.io, lib.folder, .{ .iterate = true });
    defer dir.close(lib.io);
    var it = dir.iterate();
    const a = lib.names.allocator();
    while (try it.next(lib.io)) |e| {
        if (lib.entries.items.len >= max_entries) break;
        if (e.name.len == 0 or e.name[0] == '.') continue;
        const folder = switch (kindOf(e.kind)) {
            .folder => true,
            .file => false,
            .look => if (dir.openDir(lib.io, e.name, .{})) |d| blk: {
                d.close(lib.io);
                break :blk true;
            } else |_| false,
            .skip => continue,
        };
        if (!folder and !isRaw(e.name)) continue;
        try lib.entries.append(lib.gpa, .{ .name = try a.dupe(u8, e.name), .folder = folder });
    }
    std.mem.sort(Entry, lib.entries.items, {}, before);
}

/// What a listed entry is taken for: a link, or an entry whose kind the file system does not
/// say (some network and FUSE ones say none), is opened to see.
pub fn kindOf(kind: std.Io.File.Kind) enum { folder, file, look, skip } {
    return switch (kind) {
        .directory => .folder,
        .file => .file,
        .sym_link, .unknown => .look,
        else => .skip,
    };
}

fn before(_: void, x: Entry, y: Entry) bool {
    if (x.folder != y.folder) return x.folder;
    const n = @min(x.name.len, y.name.len);
    for (x.name[0..n], y.name[0..n]) |p, q| {
        const lp = std.ascii.toLower(p);
        const lq = std.ascii.toLower(q);
        if (lp != lq) return lp < lq;
    }
    if (x.name.len != y.name.len) return x.name.len < y.name.len;
    return std.mem.order(u8, x.name, y.name) == .lt;
}

/// Lists `folder` (absolute; copied), `inside` the place `place`, from the index `x` alone:
/// the place's disk is not connected.
pub fn openFromIndex(lib: *Library, folder: []const u8, x: *const Index, place: u16, inside: []const u8) Allocator.Error!void {
    const owned = try lib.gpa.dupe(u8, folder);
    if (lib.folder.len > 0) lib.gpa.free(lib.folder);
    lib.folder = owned;
    lib.entries.clearRetainingCapacity();
    _ = lib.names.reset(.free_all);
    lib.selected = null;
    lib.failure = null;
    lib.offline = true;
    lib.listing +%= 1;
    const a = lib.names.allocator();
    for (x.photos.items) |p| {
        if (p.place != place) continue;
        const rest = childOf(inside, p.path) orelse continue;
        const slash = std.mem.indexOfScalar(u8, rest, '/');
        const name = rest[0 .. slash orelse rest.len];
        if (name.len == 0 or name[0] == '.') continue;
        if (slash == null) {
            if (lib.entries.items.len >= max_entries) break;
            try lib.entries.append(lib.gpa, .{ .name = try a.dupe(u8, name), .folder = false });
        } else if (lib.indexOfFolder(name) == null) {
            if (lib.entries.items.len >= max_entries) break;
            try lib.entries.append(lib.gpa, .{ .name = try a.dupe(u8, name), .folder = true });
        }
    }
    std.mem.sort(Entry, lib.entries.items, {}, before);
    lib.countFolders(x, place, inside);
}

/// Each listed folder's photos counted from the index `x` (the folder is `inside` the place).
pub fn countFolders(lib: *Library, x: *const Index, place: u16, inside: []const u8) void {
    for (lib.entries.items) |*e| if (e.folder) {
        e.count = 0;
    };
    for (x.photos.items) |p| {
        if (p.place != place) continue;
        const rest = childOf(inside, p.path) orelse continue;
        const slash = std.mem.indexOfScalar(u8, rest, '/') orelse continue;
        if (lib.indexOfFolder(rest[0..slash])) |i| lib.entries.items[i].count.? += 1;
    }
}

fn indexOfFolder(lib: *const Library, name: []const u8) ?usize {
    // Folders come first once sorted; before, anywhere: a short list either way.
    for (lib.entries.items, 0..) |e, i| if (e.folder and std.mem.eql(u8, e.name, name)) return i;
    return null;
}

/// `path` (relative) below the folder `inside` (relative, "" for the place's own), without it.
fn childOf(inside: []const u8, path: []const u8) ?[]const u8 {
    if (inside.len == 0) return path;
    if (path.len <= inside.len + 1 or !std.mem.startsWith(u8, path, inside) or path[inside.len] != '/') return null;
    return path[inside.len + 1 ..];
}

/// How many of the entries are folders (they come first).
pub fn folders(lib: *const Library) usize {
    var n: usize = 0;
    while (n < lib.entries.items.len and lib.entries.items[n].folder) n += 1;
    return n;
}

/// The folder above, if any.
pub fn parent(lib: *const Library) ?[]const u8 {
    return std.fs.path.dirname(lib.folder);
}

/// Up a folder (the one left chosen in the list), or into one of the list's.
pub fn go(lib: *Library, g: Go) Allocator.Error!void {
    switch (g) {
        .up => {
            const above = lib.parent() orelse return;
            const left = try lib.gpa.dupe(u8, std.fs.path.basename(lib.folder));
            defer lib.gpa.free(left);
            const to = try lib.gpa.dupe(u8, above);
            defer lib.gpa.free(to);
            try lib.open(to);
            for (lib.entries.items, 0..) |e, i| if (e.folder and std.mem.eql(u8, e.name, left)) {
                lib.selected = i;
            };
        },
        .into => |i| {
            if (i >= lib.entries.items.len or !lib.entries.items[i].folder) return;
            const to = try std.fs.path.join(lib.gpa, &.{ lib.folder, lib.entries.items[i].name });
            defer lib.gpa.free(to);
            try lib.open(to);
        },
        .to => |folder| {
            const to = try lib.gpa.dupe(u8, folder);
            defer lib.gpa.free(to);
            try lib.open(to);
        },
    }
}
