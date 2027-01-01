//! Bringing a place's photos in the index up to date: list its photos (`list`), see which
//! are new or changed by size and modification time (`plan`: only those are read again; a
//! photo whose sidecar alone changed has only that read again), and record what was read
//! (`apply`). A file gone from one path and found at another with the
//! same fingerprint counts as moved.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const describe = @import("bz_describe");
const raw = @import("bz_raw");
const Index = @import("Index.zig");

/// The extensions read today, any case.
const raw_extensions = [_][]const u8{ ".orf", ".ori", ".rw2", ".arw", ".sr2", ".cr2", ".cr3", ".nef", ".nrw", ".pef", ".srw", ".rwl", ".raf", ".raw", ".dng" };

pub fn isRaw(name: []const u8) bool {
    const ext = std.fs.path.extension(name);
    for (raw_extensions) |e| if (std.ascii.eqlIgnoreCase(ext, e)) return true;
    return false;
}

/// The extensions of pictures that are not RAW, looked at and not developed, any case.
const picture_extensions = [_][]const u8{ ".jpg", ".jpeg", ".png", ".webp", ".tif", ".tiff" };

pub fn isPicture(name: []const u8) bool {
    const ext = std.fs.path.extension(name);
    for (picture_extensions) |e| if (std.ascii.eqlIgnoreCase(ext, e)) return true;
    return false;
}

/// A file the Library lists: a RAW it develops, or a picture it only shows.
pub fn isPhoto(name: []const u8) bool {
    return isRaw(name) or isPicture(name);
}

/// Folders gone into at most, from the place's own.
pub const max_depth = 32;
/// Folders listed at most in a place.
pub const max_folders = 1 << 16;

pub const Found = struct {
    /// Relative to the place's folder.
    path: []const u8,
    size: u64,
    mtime: i64,
    /// Its sidecar's modification time; `Index.no_sidecar` when it has none.
    sidecar: i64 = Index.no_sidecar,
};

/// The extension of a photo's sidecar.
pub const sidecar_extension = ".bz";

/// A place's photos and folders, texts in `arena`.
pub const Listing = struct {
    arena: std.heap.ArenaAllocator,
    files: std.ArrayList(Found) = .empty,
    /// Relative folders, the place's own ("") first.
    folders: std.ArrayList([]const u8) = .empty,
    /// Folders that could not be read to their end (relative): what the index has in them stays.
    unread: std.ArrayList([]const u8) = .empty,
    /// Something was left out: too deep, too many, or the place itself could not be read.
    incomplete: bool = false,

    /// Whether `path` (relative) lies in a folder that could not be read.
    fn hidden(l: *const Listing, path: []const u8) bool {
        for (l.unread.items) |f| if (Index.within(f, path) != null) return true;
        return false;
    }

    pub fn deinit(l: *Listing) void {
        const gpa = l.arena.child_allocator;
        l.files.deinit(gpa);
        l.folders.deinit(gpa);
        l.unread.deinit(gpa);
        l.arena.deinit();
        l.* = undefined;
    }
};

/// Lists the photos under `root` (absolute), hidden entries left out. Folders linked to are
/// not gone into (a link can make a loop); files linked to are listed.
pub fn list(gpa: Allocator, io: std.Io, root: []const u8) Allocator.Error!Listing {
    var l: Listing = .{ .arena = .init(gpa) };
    errdefer l.deinit();
    const a = l.arena.allocator();
    try l.folders.append(gpa, "");
    var next: usize = 0;
    var depths: std.ArrayList(u8) = .empty;
    defer depths.deinit(gpa);
    try depths.append(gpa, 0);
    while (next < l.folders.items.len) : (next += 1) {
        const rel = l.folders.items[next];
        const depth = depths.items[next];
        const abs = if (rel.len == 0) root else try core.path.join(a, &.{ root, rel });
        var dir = std.Io.Dir.openDirAbsolute(io, abs, .{ .iterate = true }) catch {
            if (rel.len == 0) l.incomplete = true else try l.unread.append(gpa, rel);
            continue;
        };
        defer dir.close(io);
        var it = dir.iterate();
        while (true) {
            const e = (it.next(io) catch {
                if (rel.len == 0) l.incomplete = true else try l.unread.append(gpa, rel);
                break;
            }) orelse break;
            if (e.name.len == 0 or e.name[0] == '.') continue;
            const sub = if (rel.len == 0) try a.dupe(u8, e.name) else try std.fmt.allocPrint(a, "{s}/{s}", .{ rel, e.name });
            // A file system that does not say what an entry is: looked at.
            const kind = if (e.kind != .unknown) e.kind else (dir.statFile(io, e.name, .{ .follow_symlinks = false }) catch {
                try l.unread.append(gpa, sub);
                continue;
            }).kind;
            switch (kind) {
                .directory => {
                    if (depth + 1 > max_depth or l.folders.items.len >= max_folders) {
                        l.incomplete = true;
                        continue;
                    }
                    try l.folders.append(gpa, sub);
                    try depths.append(gpa, depth + 1);
                },
                .file, .sym_link => {
                    if (!isPhoto(e.name)) continue;
                    if (l.files.items.len >= Index.max_photos) {
                        l.incomplete = true;
                        continue;
                    }
                    const st = dir.statFile(io, e.name, .{}) catch |err| {
                        // There, but not to be looked at now (a disk going away).
                        if (err != error.FileNotFound) try l.unread.append(gpa, sub);
                        continue;
                    };
                    if (st.kind != .file) continue;
                    try l.files.append(gpa, .{ .path = sub, .size = st.size, .mtime = nanoseconds(st.mtime), .sidecar = sidecarTime(io, dir, e.name) });
                },
                else => {},
            }
        }
    }
    return l;
}

/// The modification time of the sidecar of the photo `name` in `dir`; `Index.no_sidecar` when
/// it has none (or it is not a file).
pub fn sidecarTime(io: std.Io, dir: std.Io.Dir, name: []const u8) i64 {
    var buf: [std.Io.Dir.max_name_bytes]u8 = undefined;
    if (name.len + sidecar_extension.len > buf.len) return Index.no_sidecar;
    @memcpy(buf[0..name.len], name);
    @memcpy(buf[name.len..][0..sidecar_extension.len], sidecar_extension);
    const st = dir.statFile(io, buf[0 .. name.len + sidecar_extension.len], .{}) catch return Index.no_sidecar;
    if (st.kind != .file) return Index.no_sidecar;
    const t = nanoseconds(st.mtime);
    // Never taken for "none" or "not looked at".
    return if (t == Index.no_sidecar or t == Index.sidecar_unread) 1 else t;
}

pub fn nanoseconds(t: std.Io.Timestamp) i64 {
    return std.math.lossyCast(i64, t.toNanoseconds());
}

/// What a scan of a place must do.
pub const Plan = struct {
    /// Files new or changed: to be read.
    read: []const Found,
    /// Files unchanged whose sidecar changed (or was never looked at): only it to be read.
    marks: []const Found,
    /// One flag per photo of the index: gone from the place.
    gone: []bool,

    pub fn deinit(p: *Plan, gpa: Allocator) void {
        gpa.free(p.read);
        gpa.free(p.marks);
        gpa.free(p.gone);
        p.* = undefined;
    }
};

/// Compares `listing` with what the index holds of `place`. An incomplete listing removes
/// nothing, and nothing goes from a folder that could not be read (it is not a folder emptied).
pub fn plan(gpa: Allocator, x: *const Index, place: u16, listing: *const Listing) Allocator.Error!Plan {
    const gone = try gpa.alloc(bool, x.photos.items.len);
    errdefer gpa.free(gone);
    for (gone, x.photos.items) |*g, p| g.* = p.place == place and !listing.incomplete and !listing.hidden(p.path);
    var read: std.ArrayList(Found) = .empty;
    errdefer read.deinit(gpa);
    var marks: std.ArrayList(Found) = .empty;
    errdefer marks.deinit(gpa);
    for (listing.files.items) |f| {
        if (x.find(place, f.path)) |i| {
            gone[i] = false;
            const p = x.photos.items[i];
            if (p.size == f.size and p.mtime == f.mtime) {
                if (p.sidecar != f.sidecar) try marks.append(gpa, f);
                continue;
            }
        }
        try read.append(gpa, f);
    }
    const r = try read.toOwnedSlice(gpa);
    errdefer gpa.free(r);
    return .{ .read = r, .marks = try marks.toOwnedSlice(gpa), .gone = gone };
}

/// A photo record for `found` in `place`: its first bytes' hash `head`, what its sidecar says
/// (`marks`), and `facts` when the helper read them (null: unreadable).
pub fn photoOf(x: *Index, place: u16, found: Found, head: u64, marks: Index.Marks, facts: ?*const describe.Facts) Allocator.Error!Index.Photo {
    var p: Index.Photo = .{ .place = place, .path = found.path, .size = found.size, .mtime = found.mtime, .head = head, .sidecar = marks.sidecar, .rating = @min(marks.rating, Index.rating_rejected), .edited = marks.edited, .tags = try x.intern(marks.tags) };
    const f = facts orelse {
        p.unreadable = true;
        return p;
    };
    p.taken = takenOf(f) orelse Index.no_time;
    p.camera = try x.intern(f.get(.camera) orelse "");
    p.model = try x.intern(f.model orelse "");
    p.serial = try x.intern(f.get(.camera_serial) orelse "");
    p.lens = try x.intern(f.get(.lens) orelse "");
    p.iso = f.iso orelse 0;
    p.focal = if (f.focal_mm) |v| tenths(u32, v) else 0;
    p.aperture = if (f.f_number) |v| tenths(u16, v) else 0;
    p.exposure = if (f.exposure_s) |v| @floatCast(v) else 0;
    p.mode = f.shooting;
    return p;
}

/// When the photo was taken, seconds by the camera's clock; null when it does not say.
pub fn takenOf(f: *const describe.Facts) ?i64 {
    return if (f.taken_exif.len > 0) raw.modes.secondsOf(f.taken_exif) else null;
}

fn tenths(comptime T: type, v: f64) T {
    return std.math.lossyCast(T, @round(v * 10));
}

pub const Outcome = struct {
    added: u32 = 0,
    changed: u32 = 0,
    removed: u32 = 0,
    /// Of those added, found at another path with the same fingerprint.
    moved: u32 = 0,
};

/// Records the photos read (`read`, some of the plan's files), counting them in `o`. `gone` is
/// the plan's: the photos it marks stay until `finish`.
pub fn record(x: *Index, read: []const Index.Photo, gone: []const bool, o: *Outcome) Index.AddError!void {
    for (read) |p| {
        if (x.find(p.place, p.path) != null) {
            o.changed += 1;
        } else {
            o.added += 1;
            for (x.photos.items[0..@min(gone.len, x.photos.items.len)], gone[0..@min(gone.len, x.photos.items.len)]) |q, g| if (g and !q.unreadable and q.sameFile(p)) {
                o.moved += 1;
                break;
            };
        }
        _ = try x.put(p);
    }
}

/// Takes out the photos the plan's `gone` marks (photos recorded since keep their places: a
/// put replaces in place or adds at the end).
pub fn finish(x: *Index, gone: []const bool, o: *Outcome) void {
    for (gone) |g| o.removed += @intFromBool(g);
    x.removeMarked(gone);
}

/// Records what the sidecars of photos already indexed say (`found` from the plan's `marks`,
/// `marks` one each).
pub fn recordMarks(x: *Index, place: u16, found: []const Found, marks: []const Index.Marks) Allocator.Error!void {
    for (found, marks) |f, m| if (x.find(place, f.path)) |i| try x.setMarks(i, m);
}

/// `record` and `finish` in one.
pub fn apply(x: *Index, read: []const Index.Photo, gone: []const bool) Index.AddError!Outcome {
    var o: Outcome = .{};
    try record(x, read, gone, &o);
    finish(x, gone, &o);
    return o;
}

test {
    _ = @import("tests/scan_test.zig");
}
