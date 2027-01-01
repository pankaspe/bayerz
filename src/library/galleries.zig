//! Galleries: photos the user put together under a name, in their own order, a photo in as
//! many as wanted. A gallery points at files (their absolute path and what stays of a file
//! when it moves: size, first bytes, time taken, camera serial), never copies them. The first
//! gallery is always the marked photos (no name of its own).
//!
//! Kept in `galleries.txt` in Bayerz's data folder:
//!
//!     bayerz-galleries 1
//!     marked
//!     photo<TAB>size<TAB>head (hex)<TAB>taken (or -)<TAB>serial<TAB>absolute path
//!     gallery<TAB>name
//!     photo<TAB>…
//!
//! A line that does not read is left out, the rest kept.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Index = @import("Index.zig");

pub const file_name = "galleries.txt";
const first_line = "bayerz-galleries 1";
/// Galleries at most, the marked photos included.
pub const max_galleries = 256;
/// Photos of one gallery at most.
pub const max_photos = 100_000;
/// Bytes of a name, at most.
pub const max_name = 64;
pub const max_bytes = 256 << 20;

/// A photo in a gallery.
pub const Ref = struct {
    /// Absolute.
    path: []const u8,
    size: u64 = 0,
    head: u64 = 0,
    taken: i64 = Index.no_time,
    /// The camera's serial; empty: not known.
    serial: []const u8 = "",

    /// What stays of a file when it moves, as the index has it: the same file.
    pub fn same(r: Ref, x: *const Index, p: Index.Photo) bool {
        return r.size == p.size and r.head == p.head and r.taken == p.taken and std.mem.eql(u8, r.serial, x.string(p.serial));
    }

    fn dupe(r: Ref, gpa: Allocator) Allocator.Error!Ref {
        const path = try gpa.dupe(u8, r.path);
        errdefer gpa.free(path);
        return .{ .path = path, .size = r.size, .head = r.head, .taken = r.taken, .serial = try gpa.dupe(u8, r.serial) };
    }

    fn free(r: Ref, gpa: Allocator) void {
        gpa.free(r.path);
        gpa.free(r.serial);
    }
};

pub const Gallery = struct {
    /// Empty for the marked photos.
    name: []const u8,
    refs: std.ArrayList(Ref) = .empty,

    pub fn find(g: *const Gallery, path: []const u8) ?usize {
        for (g.refs.items, 0..) |r, i| if (std.mem.eql(u8, r.path, path)) return i;
        return null;
    }

    fn deinit(g: *Gallery, gpa: Allocator) void {
        for (g.refs.items) |r| r.free(gpa);
        g.refs.deinit(gpa);
        gpa.free(g.name);
    }
};

/// Every gallery, the marked photos first.
pub const Set = struct {
    list: std.ArrayList(Gallery) = .empty,
    /// Grows with every change: what is shown from a gallery knows when it is old.
    generation: u64 = 1,

    /// Only the marked photos, none of them.
    pub fn init(gpa: Allocator) Allocator.Error!Set {
        var s: Set = .{};
        try s.list.append(gpa, .{ .name = try gpa.dupe(u8, "") });
        return s;
    }

    pub fn deinit(s: *Set, gpa: Allocator) void {
        for (s.list.items) |*g| g.deinit(gpa);
        s.list.deinit(gpa);
        s.* = undefined;
    }

    pub fn marked(s: *Set) *Gallery {
        return &s.list.items[0];
    }

    pub fn isMarked(s: *const Set, path: []const u8) bool {
        return s.list.items[0].find(path) != null;
    }

    /// The gallery named `name` (any case), if there is one.
    pub fn named(s: *const Set, name: []const u8) ?usize {
        for (s.list.items[1..], 1..) |g, i| if (std.ascii.eqlIgnoreCase(g.name, name)) return i;
        return null;
    }

    pub const NameError = error{ InvalidName, NameTaken, Full };

    /// A new empty gallery named `name` (copied, trimmed): its number.
    pub fn create(s: *Set, gpa: Allocator, name: []const u8) (Allocator.Error || NameError)!usize {
        const n = std.mem.trim(u8, name, " ");
        if (!validName(n)) return error.InvalidName;
        if (s.named(n) != null) return error.NameTaken;
        if (s.list.items.len >= max_galleries) return error.Full;
        const owned = try gpa.dupe(u8, n);
        errdefer gpa.free(owned);
        try s.list.append(gpa, .{ .name = owned });
        s.generation +%= 1;
        return s.list.items.len - 1;
    }

    /// Gallery `i` (not the marked photos) named `name` (copied, trimmed).
    pub fn rename(s: *Set, gpa: Allocator, i: usize, name: []const u8) (Allocator.Error || NameError)!void {
        std.debug.assert(i > 0 and i < s.list.items.len);
        const n = std.mem.trim(u8, name, " ");
        if (!validName(n)) return error.InvalidName;
        if (s.named(n)) |k| if (k != i) return error.NameTaken;
        const owned = try gpa.dupe(u8, n);
        gpa.free(s.list.items[i].name);
        s.list.items[i].name = owned;
        s.generation +%= 1;
    }

    /// Gallery `i` let go of (not the marked photos); its photos stay where they are.
    pub fn remove(s: *Set, gpa: Allocator, i: usize) void {
        if (i == 0 or i >= s.list.items.len) return;
        var g = s.list.orderedRemove(i);
        g.deinit(gpa);
        s.generation +%= 1;
    }

    /// The photos `refs` (copied) put at the end of gallery `i`, those already in it left as
    /// they are: how many were put in (fewer when the gallery is full).
    pub fn add(s: *Set, gpa: Allocator, i: usize, refs: []const Ref) Allocator.Error!usize {
        const g = &s.list.items[i];
        var have: std.StringHashMapUnmanaged(void) = .empty;
        defer have.deinit(gpa);
        try have.ensureTotalCapacity(gpa, @intCast(g.refs.items.len + refs.len));
        for (g.refs.items) |r| have.putAssumeCapacity(r.path, {});
        var n: usize = 0;
        for (refs) |r| {
            if (g.refs.items.len >= max_photos) break;
            if (!validPath(r.path) or !validSerial(r.serial)) continue;
            if (have.contains(r.path)) continue;
            const copy = try r.dupe(gpa);
            g.refs.append(gpa, copy) catch |err| {
                copy.free(gpa);
                return err;
            };
            have.putAssumeCapacity(copy.path, {});
            n += 1;
        }
        if (n > 0) s.generation +%= 1;
        return n;
    }

    /// The photos at `paths` taken out of gallery `i`: how many were in it.
    pub fn take(s: *Set, gpa: Allocator, i: usize, paths: []const []const u8) usize {
        const g = &s.list.items[i];
        var n: usize = 0;
        for (paths) |p| if (g.find(p)) |k| {
            g.refs.orderedRemove(k).free(gpa);
            n += 1;
        };
        if (n > 0) s.generation +%= 1;
        return n;
    }

    /// The photos at `paths` moved together, in the gallery's order, to just before the photo
    /// at `before` (one of them: just before the first after it not moved; null: the end).
    pub fn move(s: *Set, gpa: Allocator, i: usize, paths: []const []const u8, before: ?[]const u8) Allocator.Error!void {
        const g = &s.list.items[i];
        var moving: std.StringHashMapUnmanaged(void) = .empty;
        defer moving.deinit(gpa);
        for (paths) |p| try moving.put(gpa, p, {});
        var moved: std.ArrayList(Ref) = .empty;
        defer moved.deinit(gpa);
        var rest: std.ArrayList(Ref) = .empty;
        defer rest.deinit(gpa);
        try moved.ensureTotalCapacity(gpa, g.refs.items.len);
        try rest.ensureTotalCapacity(gpa, g.refs.items.len);
        // Where in the rest the moved photos go.
        var at: ?usize = null;
        var seen = false;
        for (g.refs.items) |r| {
            if (!seen) if (before) |b| if (std.mem.eql(u8, r.path, b)) {
                seen = true;
            };
            if (moving.contains(r.path)) {
                moved.appendAssumeCapacity(r);
            } else {
                if (seen and at == null) at = rest.items.len;
                rest.appendAssumeCapacity(r);
            }
        }
        if (moved.items.len == 0) return;
        const k = at orelse rest.items.len;
        g.refs.clearRetainingCapacity();
        g.refs.appendSliceAssumeCapacity(rest.items[0..k]);
        g.refs.appendSliceAssumeCapacity(moved.items);
        g.refs.appendSliceAssumeCapacity(rest.items[k..]);
        s.generation +%= 1;
    }

    /// Photo `k` of gallery `i` found at `path` (copied) now. False, and nothing changed, when
    /// the gallery has a photo there already: a photo is in a gallery once.
    pub fn repath(s: *Set, gpa: Allocator, i: usize, k: usize, path: []const u8) Allocator.Error!bool {
        if (s.list.items[i].find(path) != null) return false;
        const r = &s.list.items[i].refs.items[k];
        const owned = try gpa.dupe(u8, path);
        gpa.free(r.path);
        r.path = owned;
        s.generation +%= 1;
        return true;
    }

    /// Photo `k` of gallery `i` taken out.
    pub fn drop(s: *Set, gpa: Allocator, i: usize, k: usize) void {
        s.list.items[i].refs.orderedRemove(k).free(gpa);
        s.generation +%= 1;
    }

    /// What another window did to the galleries kept on disk, from `was` (what this one last
    /// read or wrote there) to `now`, done to `s` too: photos put in and taken out, galleries
    /// made. A gallery let go of elsewhere loses its photos here and keeps its place.
    pub fn merge(s: *Set, gpa: Allocator, was: *const Set, now: *const Set) Allocator.Error!void {
        for (now.list.items, 0..) |*g, k| {
            const old = was.same(k, g.name);
            var before: std.StringHashMapUnmanaged(void) = .empty;
            defer before.deinit(gpa);
            if (old) |o| {
                try before.ensureTotalCapacity(gpa, @intCast(o.refs.items.len));
                for (o.refs.items) |r| before.putAssumeCapacity(r.path, {});
            }
            var new: std.ArrayList(Ref) = .empty;
            defer new.deinit(gpa);
            for (g.refs.items) |r| if (!before.contains(r.path)) try new.append(gpa, r);
            const at = if (k == 0) 0 else s.named(g.name) orelse made: {
                // Let go of here, unchanged there.
                if (old != null and new.items.len == 0) continue;
                break :made s.create(gpa, g.name) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => continue,
                };
            };
            if (new.items.len > 0) _ = try s.add(gpa, at, new.items);
        }
        for (was.list.items, 0..) |*g, k| {
            const at = if (k == 0) 0 else s.named(g.name) orelse continue;
            var after: std.StringHashMapUnmanaged(void) = .empty;
            defer after.deinit(gpa);
            if (now.same(k, g.name)) |n| {
                try after.ensureTotalCapacity(gpa, @intCast(n.refs.items.len));
                for (n.refs.items) |r| after.putAssumeCapacity(r.path, {});
            }
            var out: std.StringHashMapUnmanaged(void) = .empty;
            defer out.deinit(gpa);
            for (g.refs.items) |r| if (!after.contains(r.path)) try out.put(gpa, r.path, {});
            if (out.count() == 0) continue;
            const refs = &s.list.items[at].refs;
            var kept: usize = 0;
            for (refs.items) |r| {
                if (out.contains(r.path)) {
                    r.free(gpa);
                } else {
                    refs.items[kept] = r;
                    kept += 1;
                }
            }
            if (kept != refs.items.len) s.generation +%= 1;
            refs.shrinkRetainingCapacity(kept);
        }
    }

    /// The marked photos (`k` 0), else the gallery named `name`.
    fn same(s: *const Set, k: usize, name: []const u8) ?*const Gallery {
        if (k == 0) return &s.list.items[0];
        return &s.list.items[s.named(name) orelse return null];
    }

    /// The galleries other than `but` holding `path`, by number (the marked photos left out),
    /// in `a`'s memory.
    pub fn holding(s: *const Set, a: Allocator, path: []const u8, but: ?usize) Allocator.Error![]usize {
        var out: std.ArrayList(usize) = .empty;
        for (s.list.items[1..], 1..) |*g, i| if (i != but and g.find(path) != null) try out.append(a, i);
        return out.toOwnedSlice(a);
    }
};

/// A name: 1 to `max_name` bytes of UTF-8, no control character, not only spaces.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or name.len > max_name or !std.unicode.utf8ValidateSlice(name)) return false;
    for (name) |c| if (c < 0x20 or c == 0x7f) return false;
    return std.mem.trim(u8, name, " ").len > 0;
}

fn validPath(path: []const u8) bool {
    if (path.len < 2 or path.len > Index.max_path or !core.path.isAbsolute(path)) return false;
    return std.mem.indexOfAny(u8, path, "\n\r\x00") == null;
}

fn validSerial(serial: []const u8) bool {
    return serial.len <= Index.max_string and std.mem.indexOfAny(u8, serial, "\t\n\r") == null;
}

/// The galleries in a file of these bytes; lines that do not read left out (photos before
/// any gallery line belong to the marked photos).
pub fn parse(gpa: Allocator, bytes: []const u8) Allocator.Error!Set {
    var s: Set = try .init(gpa);
    errdefer s.deinit(gpa);
    var lines = std.mem.splitScalar(u8, bytes[0..@min(bytes.len, max_bytes)], '\n');
    const head = lines.next() orelse return s;
    if (!std.mem.eql(u8, std.mem.trimEnd(u8, head, "\r"), first_line)) return s;
    // Lines of a gallery whose name is refused go nowhere.
    var into: ?usize = 0;
    // One gallery's photos, put in together.
    var refs: std.ArrayList(Ref) = .empty;
    defer refs.deinit(gpa);
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (std.mem.eql(u8, line, "marked")) {
            try flush(&s, gpa, into, &refs);
            into = 0;
        } else if (std.mem.startsWith(u8, line, "gallery\t")) {
            try flush(&s, gpa, into, &refs);
            into = s.create(gpa, line["gallery\t".len..]) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => null,
            };
        } else if (std.mem.startsWith(u8, line, "photo\t")) {
            if (into == null) continue;
            try refs.append(gpa, readRef(line["photo\t".len..]) orelse continue);
        }
    }
    try flush(&s, gpa, into, &refs);
    s.generation = 1;
    return s;
}

fn flush(s: *Set, gpa: Allocator, into: ?usize, refs: *std.ArrayList(Ref)) Allocator.Error!void {
    if (into) |i| if (refs.items.len > 0) {
        _ = try s.add(gpa, i, refs.items);
    };
    refs.clearRetainingCapacity();
}

fn readRef(line: []const u8) ?Ref {
    var it = std.mem.splitScalar(u8, line, '\t');
    const size = std.fmt.parseInt(u64, it.next() orelse return null, 10) catch return null;
    const head = std.fmt.parseInt(u64, it.next() orelse return null, 16) catch return null;
    const t = it.next() orelse return null;
    const taken = if (std.mem.eql(u8, t, "-")) Index.no_time else std.fmt.parseInt(i64, t, 10) catch return null;
    if (taken == Index.no_time and !std.mem.eql(u8, t, "-")) return null;
    const serial = it.next() orelse return null;
    // The path is the rest (tabs inside it kept).
    const path = it.rest();
    if (!validPath(path)) return null;
    return .{ .path = path, .size = size, .head = head, .taken = taken, .serial = serial };
}

pub fn write(s: *const Set, w: *Writer) Writer.Error!void {
    try w.print("{s}\n", .{first_line});
    for (s.list.items, 0..) |g, i| {
        if (i == 0) try w.writeAll("marked\n") else try w.print("gallery\t{s}\n", .{g.name});
        for (g.refs.items) |r| {
            try w.print("photo\t{d}\t{x}\t", .{ r.size, r.head });
            if (r.taken == Index.no_time) try w.writeAll("-") else try w.print("{d}", .{r.taken});
            try w.print("\t{s}\t{s}\n", .{ r.serial, r.path });
        }
    }
}

/// The galleries' file as it is on disk.
pub const File = struct {
    /// Its bytes (owned); empty when there is none.
    bytes: []u8,
    /// It is there and this Bayerz cannot read it (a newer one's, a disk that fails): never to
    /// be written over.
    refused: bool = false,
};

/// The file in `dir` (absolute).
pub fn read(gpa: Allocator, io: std.Io, dir: []const u8) Allocator.Error!File {
    const path = try std.fs.path.join(gpa, &.{ dir, file_name });
    defer gpa.free(path);
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_bytes)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return .{ .bytes = &.{} },
        else => return .{ .bytes = &.{}, .refused = true },
    };
    if (bytes.len == 0 or std.mem.eql(u8, std.mem.trimEnd(u8, bytes[0 .. std.mem.indexOfScalar(u8, bytes, '\n') orelse bytes.len], "\r"), first_line)) return .{ .bytes = bytes };
    gpa.free(bytes);
    return .{ .bytes = &.{}, .refused = true };
}

/// The galleries kept in `dir` (absolute); only the marked photos, none of them, when the file
/// is missing or unreadable.
pub fn load(gpa: Allocator, io: std.Io, dir: []const u8) Allocator.Error!Set {
    const f = try read(gpa, io, dir);
    defer gpa.free(f.bytes);
    return parse(gpa, f.bytes);
}

/// The bytes of `s`'s file (owned).
pub fn serialize(gpa: Allocator, s: *const Set) Allocator.Error![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    write(s, &out.writer) catch return error.OutOfMemory;
    return out.toOwnedSlice();
}

/// Writes `s` to `dir` (absolute, made when missing) in one step.
pub fn save(gpa: Allocator, io: std.Io, dir: []const u8, s: *const Set) !void {
    const bytes = try serialize(gpa, s);
    defer gpa.free(bytes);
    try put(io, dir, bytes);
}

/// Writes the file `bytes` to `dir` (absolute, made when missing) in one step.
pub fn put(io: std.Io, dir: []const u8, bytes: []const u8) !void {
    var folder = try std.Io.Dir.cwd().createDirPathOpen(io, dir, .{});
    defer folder.close(io);
    var atomic = try folder.createFileAtomic(io, file_name, .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(bytes) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}

test {
    _ = @import("tests/galleries_test.zig");
}
