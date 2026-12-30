//! What the Library knows of the user's photos without opening them: the places (folders the
//! user added) and, for every RAW file under them, its size and modification time (to tell a
//! changed file), a fingerprint (to recognise a moved one) and the facts the helper read
//! (date, camera, lens, ISO, focal length, mode, series), with what its sidecar says (rating,
//! edited, tags). Files are never copied or moved: the index only points at them.
//!
//! Kept in one file of its own format (`encode`, `decode`): little-endian, a string table for
//! the texts many photos share (camera, lens), every count and length bounded, a CRC-32 at
//! the end. A file that fails any check is refused whole and the index rebuilt by a scan.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const core = @import("bz_core");
const raw = @import("bz_raw");
const modes = raw.modes;
const pairs = @import("pairs.zig");
const Index = @This();

gpa: Allocator,
/// Every text of the index: places' paths, photos' paths, the shared strings.
arena: std.heap.ArenaAllocator,
places: std.ArrayList(Place) = .empty,
photos: std.ArrayList(Photo) = .empty,
/// The shared texts, by number (0 is the empty text, "not known").
strings: std.ArrayList([]const u8) = .empty,
string_ids: std.StringHashMapUnmanaged(u32) = .empty,
/// A photo's index by place and path.
by_path: std.HashMapUnmanaged(Key, u32, KeyContext, 80) = .empty,
/// Grows with every change: views made from the index know when they are old.
generation: u64 = 0,
/// The photos that are the JPEG of a RAW (`pairUp`), not counted by themselves.
follower: std.bit_set.Dynamic = .{},
followers: usize = 0,
/// The generation `follower` was made for, plus one.
paired_of: u64 = 0,

pub const magic = "BZIX";
pub const version: u32 = 4;
/// The oldest version read: version 1 had no sidecar marks nor models, version 2 did not know
/// files of several frames (their photos read again by the next scan), version 3
/// no tags (its sidecars read again).
pub const oldest_version: u32 = 1;
/// `Photo.mtime` of a photo to read again whatever its file's time.
pub const stale_mtime: i64 = std.math.minInt(i64);

/// Bounds of the file: anything larger is refused.
pub const max_places = 256;
pub const max_photos = 4 << 20;
pub const max_strings = 1 << 20;
pub const max_string = 1024;
pub const max_path = 4096;
pub const max_uuid = 64;

pub const Place = struct {
    /// Absolute folder, as it was when added (and when its disk is not known).
    root: []const u8,
    /// The disk it lives on, when known: found again where it is mounted next.
    disk: ?Disk = null,
};

pub const Disk = struct {
    /// The filesystem's UUID (`/dev/disk/by-uuid`).
    uuid: []const u8,
    /// The place's folder inside the filesystem, from its mount point; empty for the top.
    inside: []const u8,
};

/// Seconds since 1970 by the camera's clock (what EXIF writes), `no_time` when not known.
pub const no_time: i64 = std.math.minInt(i64);

pub const Photo = struct {
    place: u16,
    /// Relative to the place's folder, '/' between names.
    path: []const u8,
    size: u64,
    /// Nanoseconds since 1970.
    mtime: i64,
    /// Hash of the file's first bytes (`head_bytes`).
    head: u64,
    /// The helper could not read the file: kept so it is not asked again until it changes.
    unreadable: bool = false,
    taken: i64 = no_time,
    /// Shared texts (`Index.string`); 0: not known.
    camera: u32 = 0,
    serial: u32 = 0,
    lens: u32 = 0,
    iso: u32 = 0,
    /// Tenths of a millimetre; 0: not known.
    focal: u32 = 0,
    /// Tenths of an f-number; 0: not known.
    aperture: u16 = 0,
    /// Seconds; 0: not known.
    exposure: f32 = 0,
    mode: modes.Mode = .{},
    /// Its sidecar's modification time (nanoseconds since 1970): `no_sidecar` when it has
    /// none, `sidecar_unread` when it was never looked at.
    sidecar: i64 = sidecar_unread,
    /// The sidecar's rating, as `bz_edit.Sidecar.Rating` numbers it: 0 none, 1-5 stars,
    /// `rejected`.
    rating: u8 = 0,
    /// The sidecar holds an edit (not only a rating).
    edited: bool = false,
    /// The camera's model alone (`camera` has the maker too); a shared text, 0: not known.
    model: u32 = 0,
    /// Its sidecar's tags (`core.tags`), a shared text; 0: none.
    tags: u32 = 0,

    pub fn stars(p: Photo) u8 {
        return if (p.rating <= 5) p.rating else 0;
    }

    pub fn rejected(p: Photo) bool {
        return p.rating == rating_rejected;
    }

    /// What stays of a file when it moves: its size, when it was taken, the camera's serial,
    /// its first bytes.
    pub fn sameFile(a: Photo, b: Photo) bool {
        return a.size == b.size and a.head == b.head and a.taken == b.taken and a.serial == b.serial;
    }
};

/// `Photo.sidecar` of a photo without a sidecar.
pub const no_sidecar: i64 = 0;
/// `Photo.sidecar` of a photo whose sidecar was never looked at.
pub const sidecar_unread: i64 = std.math.minInt(i64);
/// `Photo.sidecar` of a sidecar to read again whatever its time.
pub const sidecar_stale: i64 = std.math.minInt(i64) + 1;
/// `Photo.rating` of a rejected photo.
pub const rating_rejected: u8 = 6;

/// Bytes hashed into `Photo.head`.
pub const head_bytes = 64 << 10;

/// `Photo.head` of a file whose first bytes are `bytes` (at most `head_bytes` of them).
pub fn headHash(bytes: []const u8) u64 {
    return std.hash.Wyhash.hash(0x42617965727a, bytes[0..@min(bytes.len, head_bytes)]);
}

const Key = struct { place: u16, path: []const u8 };

const KeyContext = struct {
    pub fn hash(_: KeyContext, k: Key) u64 {
        return std.hash.Wyhash.hash(k.place, k.path);
    }
    pub fn eql(_: KeyContext, a: Key, b: Key) bool {
        return a.place == b.place and std.mem.eql(u8, a.path, b.path);
    }
};

pub fn init(gpa: Allocator) Allocator.Error!Index {
    var x: Index = .{ .gpa = gpa, .arena = .init(gpa) };
    errdefer x.deinit();
    try x.strings.append(gpa, "");
    try x.string_ids.put(gpa, "", 0);
    return x;
}

pub fn deinit(x: *Index) void {
    x.places.deinit(x.gpa);
    x.photos.deinit(x.gpa);
    x.strings.deinit(x.gpa);
    x.string_ids.deinit(x.gpa);
    x.by_path.deinit(x.gpa);
    x.arena.deinit();
    x.follower.deinit(x.gpa);
    x.* = undefined;
}

/// The shared text numbered `id` ("" for an unknown number).
pub fn string(x: *const Index, id: u32) []const u8 {
    return if (id < x.strings.items.len) x.strings.items[id] else "";
}

/// The number of the shared text `s` (cut to `max_string`), added when new.
pub fn intern(x: *Index, s: []const u8) Allocator.Error!u32 {
    const t = cutUtf8(s, max_string);
    if (x.string_ids.get(t)) |id| return id;
    if (x.strings.items.len >= max_strings) return 0;
    try x.strings.ensureUnusedCapacity(x.gpa, 1);
    try x.string_ids.ensureUnusedCapacity(x.gpa, 1);
    const owned = try x.arena.allocator().dupe(u8, t);
    const id: u32 = @intCast(x.strings.items.len);
    x.strings.appendAssumeCapacity(owned);
    x.string_ids.putAssumeCapacityNoClobber(owned, id);
    return id;
}

fn cutUtf8(s: []const u8, max: usize) []const u8 {
    if (s.len <= max) return s;
    var n = max;
    while (n > 0 and s[n] & 0xC0 == 0x80) n -= 1;
    return s[0..n];
}

pub const AddError = Allocator.Error || error{ InvalidPath, TooMany };

/// Adds the folder `root` (absolute, without a trailing '/') as a place, on `disk` when known;
/// returns its number. A folder already a place, or inside one, is that place.
pub fn addPlace(x: *Index, root: []const u8, disk: ?Disk) AddError!u16 {
    if (!validAbsolute(root)) return error.InvalidPath;
    if (disk) |d| if (!validUuid(d.uuid) or !validInside(d.inside)) return error.InvalidPath;
    if (x.placeOf(root)) |p| return p.place;
    if (x.places.items.len >= max_places) return error.TooMany;
    try x.places.ensureUnusedCapacity(x.gpa, 1);
    const a = x.arena.allocator();
    const place: Place = .{
        .root = try a.dupe(u8, root),
        .disk = if (disk) |d| .{ .uuid = try a.dupe(u8, d.uuid), .inside = try a.dupe(u8, d.inside) } else null,
    };
    x.places.appendAssumeCapacity(place);
    x.generation +%= 1;
    return @intCast(x.places.items.len - 1);
}

/// The place `place` is now the folder `root`, on `disk`: renamed, or in a folder that was.
pub fn setRoot(x: *Index, place: u16, root: []const u8, disk: ?Disk) AddError!void {
    if (place >= x.places.items.len or !validAbsolute(root)) return error.InvalidPath;
    if (disk) |d| if (!validUuid(d.uuid) or !validInside(d.inside)) return error.InvalidPath;
    const a = x.arena.allocator();
    x.places.items[place] = .{
        .root = try a.dupe(u8, root),
        .disk = if (disk) |d| .{ .uuid = try a.dupe(u8, d.uuid), .inside = try a.dupe(u8, d.inside) } else null,
    };
    x.generation +%= 1;
}

/// The place holding the absolute `path` (by its recorded folder) and the path inside it.
pub fn placeOf(x: *const Index, path: []const u8) ?struct { place: u16, inside: []const u8 } {
    for (x.places.items, 0..) |p, i| if (within(p.root, path)) |rest| return .{ .place = @intCast(i), .inside = rest };
    return null;
}

/// `path` inside `folder` (both absolute), relative; null when it is not inside.
pub fn within(folder: []const u8, path: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, folder, "/")) return path[1..];
    if (!std.mem.startsWith(u8, path, folder)) return null;
    if (path.len == folder.len) return "";
    if (path[folder.len] != '/') return null;
    return path[folder.len + 1 ..];
}

/// Takes the place numbered `place` out, with its photos; the places after it move down.
pub fn removePlace(x: *Index, place: u16) void {
    if (place >= x.places.items.len) return;
    _ = x.places.orderedRemove(place);
    var kept: usize = 0;
    for (x.photos.items) |p| {
        if (p.place == place) continue;
        var q = p;
        if (q.place > place) q.place -= 1;
        x.photos.items[kept] = q;
        kept += 1;
    }
    x.photos.shrinkRetainingCapacity(kept);
    x.rehash() catch {
        // The table keeps its old entries' capacity: rebuilding can only fail on growth,
        // which a smaller set of photos never needs.
        unreachable;
    };
    x.generation +%= 1;
}

/// The photo at `path` in `place`, if indexed.
pub fn find(x: *const Index, place: u16, path: []const u8) ?u32 {
    return x.by_path.get(.{ .place = place, .path = path });
}

/// Finds the JPEGs that go with a RAW again, when the index changed since.
pub fn pairUp(x: *Index) Allocator.Error!void {
    if (x.paired_of == x.generation +% 1) return;
    const n = x.photos.items.len;
    const files = try x.gpa.alloc(pairs.File, n);
    defer x.gpa.free(files);
    for (files, x.photos.items) |*f, p| f.* = .{ .path = p.path, .place = p.place, .taken = if (p.taken == no_time) null else p.taken };
    const jpeg = try x.gpa.alloc(?u32, n);
    defer x.gpa.free(jpeg);
    try pairs.find(x.gpa, files, jpeg);
    try x.follower.resize(x.gpa, n, false);
    x.follower.unsetAll();
    x.followers = 0;
    for (jpeg) |j| if (j) |k| {
        x.follower.set(k);
        x.followers += 1;
    };
    x.paired_of = x.generation +% 1;
}

/// Whether photo `i` is the JPEG of a RAW, as `pairUp` last found (none when the index changed
/// since).
pub fn isFollower(x: *const Index, i: usize) bool {
    return x.paired_of == x.generation +% 1 and x.follower.isSet(i);
}

/// The photos, a RAW and its JPEG one.
pub fn photoCount(x: *const Index) usize {
    return x.photos.items.len - if (x.paired_of == x.generation +% 1) x.followers else 0;
}

/// Records `photo` (its path copied), replacing the one at the same path.
pub fn put(x: *Index, photo: Photo) AddError!u32 {
    if (photo.place >= x.places.items.len or !validRelative(photo.path)) return error.InvalidPath;
    if (x.find(photo.place, photo.path)) |i| {
        var q = photo;
        q.path = x.photos.items[i].path;
        x.photos.items[i] = q;
        x.generation +%= 1;
        return i;
    }
    if (x.photos.items.len >= max_photos) return error.TooMany;
    try x.photos.ensureUnusedCapacity(x.gpa, 1);
    try x.by_path.ensureUnusedCapacity(x.gpa, 1);
    var q = photo;
    q.path = try x.arena.allocator().dupe(u8, photo.path);
    const i: u32 = @intCast(x.photos.items.len);
    x.photos.appendAssumeCapacity(q);
    x.by_path.putAssumeCapacityNoClobber(.{ .place = q.place, .path = q.path }, i);
    x.generation +%= 1;
    return i;
}

/// Takes out the photos `gone` says, one flag per photo from the first; photos past its end
/// stay.
pub fn removeMarked(x: *Index, gone: []const bool) void {
    std.debug.assert(gone.len <= x.photos.items.len);
    var kept: usize = 0;
    for (x.photos.items, 0..) |p, i| {
        if (i < gone.len and gone[i]) continue;
        x.photos.items[kept] = p;
        kept += 1;
    }
    if (kept == x.photos.items.len) return;
    x.photos.shrinkRetainingCapacity(kept);
    x.rehash() catch unreachable; // never grows: see `removePlace`
    x.generation +%= 1;
}

/// What photo `i`'s sidecar says now (`sidecar` its time, `Photo.sidecar`).
pub fn setMarks(x: *Index, i: u32, m: Marks) Allocator.Error!void {
    if (i >= x.photos.items.len) return;
    const p = &x.photos.items[i];
    const tags = try x.intern(m.tags);
    if (p.sidecar == m.sidecar and p.rating == m.rating and p.edited == m.edited and p.tags == tags) return;
    p.sidecar = m.sidecar;
    p.rating = @min(m.rating, rating_rejected);
    p.edited = m.edited;
    p.tags = tags;
    x.generation +%= 1;
}

/// What a photo's sidecar says.
pub const Marks = struct { sidecar: i64 = no_sidecar, rating: u8 = 0, edited: bool = false, tags: []const u8 = "" };

fn rehash(x: *Index) Allocator.Error!void {
    x.by_path.clearRetainingCapacity();
    for (x.photos.items, 0..) |p, i| try x.by_path.put(x.gpa, .{ .place = p.place, .path = p.path }, @intCast(i));
}

// --- Checks on texts read from the file.

fn validAbsolute(p: []const u8) bool {
    if (p.len == 0 or p.len > max_path or p[0] != '/') return false;
    if (std.mem.eql(u8, p, "/")) return true;
    return validRelative(p[1..]);
}

/// '/'-separated names: none empty, ".", ".." or with a NUL.
fn validRelative(p: []const u8) bool {
    if (p.len == 0 or p.len > max_path) return false;
    var it = std.mem.splitScalar(u8, p, '/');
    while (it.next()) |name| {
        if (name.len == 0 or std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) return false;
        if (std.mem.indexOfScalar(u8, name, 0) != null) return false;
    }
    return true;
}

fn validInside(p: []const u8) bool {
    return p.len == 0 or validRelative(p);
}

fn validUuid(u: []const u8) bool {
    if (u.len == 0 or u.len > max_uuid) return false;
    for (u) |c| if (!std.ascii.isAlphanumeric(c) and c != '-') return false;
    return true;
}

// --- The file.

pub fn encode(x: *const Index, w: *Writer) Writer.Error!void {
    return x.encodeAs(w, version);
}

/// `encode` as the version `v` wrote it (`oldest_version` up to `version`): what an older
/// Bayerz left, for tests.
pub fn encodeAs(x: *const Index, w: *Writer, v: u32) Writer.Error!void {
    std.debug.assert(v >= oldest_version and v <= version);
    var crc: Crc = .{ .w = w };
    const c = &crc;
    try c.bytes(magic);
    try c.int(u32, v);
    try c.int(u32, @intCast(x.strings.items.len - 1));
    for (x.strings.items[1..]) |s| try c.text(u16, s);
    try c.int(u32, @intCast(x.places.items.len));
    for (x.places.items) |p| {
        try c.text(u16, p.root);
        try c.int(u8, @intFromBool(p.disk != null));
        if (p.disk) |d| {
            try c.text(u8, d.uuid);
            try c.text(u16, d.inside);
        }
    }
    try c.int(u32, @intCast(x.photos.items.len));
    for (x.photos.items) |p| {
        try c.int(u16, p.place);
        try c.text(u16, p.path);
        try c.int(u64, p.size);
        try c.int(i64, p.mtime);
        try c.int(u64, p.head);
        try c.int(u8, @intFromBool(p.unreadable));
        try c.int(i64, p.taken);
        try c.int(u32, p.camera);
        try c.int(u32, p.serial);
        try c.int(u32, p.lens);
        try c.int(u32, p.iso);
        try c.int(u32, p.focal);
        try c.int(u16, p.aperture);
        try c.int(u32, @bitCast(p.exposure));
        try encodeMode(c, p.mode);
        if (v < 2) continue;
        try c.int(i64, p.sidecar);
        try c.int(u8, p.rating);
        try c.int(u8, @intFromBool(p.edited));
        try c.int(u32, p.model);
        if (v < 4) continue;
        try c.int(u32, p.tags);
    }
    const sum = c.hash.final();
    try w.writeInt(u32, sum, .little);
}

fn encodeMode(c: *Crc, m: modes.Mode) Writer.Error!void {
    if (m.stack) |s| {
        try c.int(u8, @backingInt(s.kind) + 1);
        try c.int(u8, s.stops orelse 0);
        try c.int(u32, s.frames orelse 0);
        try c.int(u8, s.variant orelse 0);
    } else {
        try c.int(u8, 0);
        try c.int(u8, 0);
        try c.int(u32, 0);
        try c.int(u8, 0);
    }
    if (m.series) |s| {
        try c.int(u8, @backingInt(s.kind) + 1);
        try c.int(u8, @intCast(s.varies.bits.mask));
        try c.int(u32, s.shot orelse 0);
        try c.int(u32, s.of orelse 0);
    } else {
        try c.int(u8, 0);
        try c.int(u8, 0);
        try c.int(u32, 0);
        try c.int(u32, 0);
    }
}

const Crc = struct {
    w: *Writer,
    hash: std.hash.Crc32 = .init(),

    fn bytes(c: *Crc, b: []const u8) Writer.Error!void {
        c.hash.update(b);
        try c.w.writeAll(b);
    }

    fn int(c: *Crc, comptime T: type, v: T) Writer.Error!void {
        var buf: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &buf, v, .little);
        try c.bytes(&buf);
    }

    fn text(c: *Crc, comptime Len: type, s: []const u8) Writer.Error!void {
        try c.int(Len, @intCast(s.len));
        try c.bytes(s);
    }
};

pub const DecodeError = Allocator.Error || error{InvalidIndex};

/// Reads an index written by `encode`. Every check failed is `error.InvalidIndex`.
pub fn decode(gpa: Allocator, bytes: []const u8) DecodeError!Index {
    if (bytes.len < magic.len + 8) return error.InvalidIndex;
    const body = bytes[0 .. bytes.len - 4];
    const sum = std.mem.readInt(u32, bytes[bytes.len - 4 ..][0..4], .little);
    if (std.hash.Crc32.hash(body) != sum) return error.InvalidIndex;
    var r: Reader = .{ .b = body };
    if (!std.mem.eql(u8, try r.take(magic.len), magic)) return error.InvalidIndex;
    const v = try r.int(u32);
    if (v < oldest_version or v > version) return error.InvalidIndex;

    var x: Index = try .init(gpa);
    errdefer x.deinit();
    const a = x.arena.allocator();

    const n_strings = try r.count(max_strings - 1);
    try x.strings.ensureTotalCapacity(gpa, n_strings + 1);
    try x.string_ids.ensureTotalCapacity(gpa, @intCast(n_strings + 1));
    for (0..n_strings) |_| {
        const s = try r.text(u16, max_string);
        if (s.len == 0 or !std.unicode.utf8ValidateSlice(s)) return error.InvalidIndex;
        const owned = try a.dupe(u8, s);
        const got = x.string_ids.getOrPutAssumeCapacity(owned);
        if (got.found_existing) return error.InvalidIndex;
        got.value_ptr.* = @intCast(x.strings.items.len);
        x.strings.appendAssumeCapacity(owned);
    }

    const n_places = try r.count(max_places);
    try x.places.ensureTotalCapacity(gpa, n_places);
    for (0..n_places) |_| {
        const root = try r.text(u16, max_path);
        if (!validAbsolute(root)) return error.InvalidIndex;
        var place: Place = .{ .root = try a.dupe(u8, root) };
        switch (try r.int(u8)) {
            0 => {},
            1 => {
                const uuid = try r.text(u8, max_uuid);
                const inside = try r.text(u16, max_path);
                if (!validUuid(uuid) or !validInside(inside)) return error.InvalidIndex;
                place.disk = .{ .uuid = try a.dupe(u8, uuid), .inside = try a.dupe(u8, inside) };
            },
            else => return error.InvalidIndex,
        }
        for (x.places.items) |p| if (within(p.root, place.root) != null or within(place.root, p.root) != null) return error.InvalidIndex;
        x.places.appendAssumeCapacity(place);
    }

    const n_photos = try r.count(max_photos);
    // Each photo takes at least `photo_min` bytes: a count beyond what is left is a lie.
    const photo_min: usize = 2 + 2 + 8 + 8 + 8 + 1 + 8 + 4 * 5 + 2 + 4 + mode_bytes + @as(usize, if (v >= 2) marks_bytes else 0) + @as(usize, if (v >= 4) 4 else 0);
    if (n_photos > r.left() / photo_min) return error.InvalidIndex;
    try x.photos.ensureTotalCapacity(gpa, n_photos);
    try x.by_path.ensureTotalCapacity(gpa, @intCast(n_photos));
    for (0..n_photos) |_| {
        var p: Photo = .{ .place = try r.int(u16), .path = undefined, .size = 0, .mtime = 0, .head = 0 };
        if (p.place >= x.places.items.len) return error.InvalidIndex;
        const path = try r.text(u16, max_path);
        if (!validRelative(path)) return error.InvalidIndex;
        p.path = try a.dupe(u8, path);
        p.size = try r.int(u64);
        p.mtime = try r.int(i64);
        p.head = try r.int(u64);
        p.unreadable = switch (try r.int(u8)) {
            0 => false,
            1 => true,
            else => return error.InvalidIndex,
        };
        p.taken = try r.int(i64);
        p.camera = try r.stringId(&x);
        p.serial = try r.stringId(&x);
        p.lens = try r.stringId(&x);
        p.iso = try r.int(u32);
        p.focal = try r.int(u32);
        p.aperture = try r.int(u16);
        p.exposure = @bitCast(try r.int(u32));
        if (!std.math.isFinite(p.exposure) or p.exposure < 0) return error.InvalidIndex;
        p.mode = try decodeMode(&r);
        if (v >= 2) {
            p.sidecar = try r.int(i64);
            p.rating = try r.int(u8);
            if (p.rating > rating_rejected) return error.InvalidIndex;
            p.edited = switch (try r.int(u8)) {
                0 => false,
                1 => true,
                else => return error.InvalidIndex,
            };
            if (p.sidecar == sidecar_unread and (p.rating != 0 or p.edited)) return error.InvalidIndex;
            p.model = try r.stringId(&x);
        }
        if (v >= 4) {
            p.tags = try r.stringId(&x);
            if (!core.tags.validSet(x.string(p.tags))) return error.InvalidIndex;
            if (p.sidecar == sidecar_unread and p.tags != 0) return error.InvalidIndex;
        } else if (p.sidecar != sidecar_unread and p.sidecar != no_sidecar) p.sidecar = sidecar_stale;
        if (v < 3) p.mtime = stale_mtime;
        const got = x.by_path.getOrPutAssumeCapacity(.{ .place = p.place, .path = p.path });
        if (got.found_existing) return error.InvalidIndex;
        got.value_ptr.* = @intCast(x.photos.items.len);
        x.photos.appendAssumeCapacity(p);
    }
    if (r.left() != 0) return error.InvalidIndex;
    return x;
}

const mode_bytes = 1 + 1 + 4 + 1 + 1 + 1 + 4 + 4;
/// Version 2's: the sidecar's marks, the model.
const marks_bytes = 8 + 1 + 1 + 4;

fn decodeMode(r: *Reader) DecodeError!modes.Mode {
    var m: modes.Mode = .{};
    const stack = try r.int(u8);
    const stops = try r.int(u8);
    const frames = try r.int(u32);
    const variant = try r.int(u8);
    if (stack == 0) {
        if (stops != 0 or frames != 0 or variant != 0) return error.InvalidIndex;
    } else {
        m.stack = .{
            .kind = std.enums.fromInt(modes.Stack.Kind, stack - 1) orelse return error.InvalidIndex,
            .stops = if (stops != 0) stops else null,
            .frames = if (frames != 0) frames else null,
            .variant = if (variant != 0) variant else null,
        };
    }
    const series = try r.int(u8);
    const varies = try r.int(u8);
    const shot = try r.int(u32);
    const of = try r.int(u32);
    const Set = std.EnumSet(modes.Setting);
    const all: u8 = (1 << @typeInfo(modes.Setting).@"enum".field_names.len) - 1;
    if (series == 0) {
        if (varies != 0 or shot != 0 or of != 0) return error.InvalidIndex;
    } else {
        if (varies & ~all != 0) return error.InvalidIndex;
        var set: Set = .empty;
        set.bits.mask = @intCast(varies);
        m.series = .{
            .kind = std.enums.fromInt(modes.Series.Kind, series - 1) orelse return error.InvalidIndex,
            .varies = set,
            .shot = if (shot != 0) shot else null,
            .of = if (of != 0) of else null,
        };
    }
    return m;
}

const Reader = struct {
    b: []const u8,
    at: usize = 0,

    fn left(r: *const Reader) usize {
        return r.b.len - r.at;
    }

    fn take(r: *Reader, n: usize) error{InvalidIndex}![]const u8 {
        if (n > r.left()) return error.InvalidIndex;
        defer r.at += n;
        return r.b[r.at..][0..n];
    }

    fn int(r: *Reader, comptime T: type) error{InvalidIndex}!T {
        const s = try r.take(@sizeOf(T));
        return std.mem.readInt(T, s[0..@sizeOf(T)], .little);
    }

    fn count(r: *Reader, max: usize) error{InvalidIndex}!usize {
        const n = try r.int(u32);
        return if (n > max) error.InvalidIndex else n;
    }

    fn text(r: *Reader, comptime Len: type, max: usize) error{InvalidIndex}![]const u8 {
        const n = try r.int(Len);
        if (n > max) return error.InvalidIndex;
        return r.take(n);
    }

    fn stringId(r: *Reader, x: *const Index) error{InvalidIndex}!u32 {
        const id = try r.int(u32);
        return if (id < x.strings.items.len) id else error.InvalidIndex;
    }
};

test {
    _ = @import("tests/index_test.zig");
}
