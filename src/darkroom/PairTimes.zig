//! When the photos no place holds were taken: of a RAW and a JPEG of one name (`library.pairs`)
//! the times say whether they are one shot. The index knows those of the places' photos; here
//! the others are read, on a lane of their own, as soon as their folder is listed. What is not
//! read yet is not known: the two stay two photos, and nothing done to one is done to the other.

const std = @import("std");
const Allocator = std.mem.Allocator;
const library = @import("bz_library");
const Places = @import("Places.zig");
const Lane = @import("Lane.zig").Lane;
const PairTimes = @This();

gpa: Allocator,
io: std.Io,
/// Who reads the files; null until `start`.
reader: ?Places.Reader = null,
/// By absolute path (owned).
known: std.StringHashMapUnmanaged(Known) = .empty,
/// Files to look at, absolute (owned), the next one last.
queue: std.ArrayList([]u8) = .empty,
lane: Lane(Task),
/// Grows when all that was asked is read and something in it was new.
generation: u32 = 0,
/// Something new was read since `generation` grew.
fresh: bool = false,

/// A file as it was when read, and when it was taken (null: it does not say).
pub const Known = struct {
    size: u64,
    mtime: i64,
    taken: ?i64 = null,

    fn same(a: Known, b: Known) bool {
        return a.size == b.size and a.mtime == b.mtime;
    }
};

/// Files looked at per task.
const batch = 16;
/// Files remembered at most, before starting afresh.
const max_known = 1 << 16;

pub const Item = struct {
    /// Absolute, owned.
    path: []u8,
    was: ?Known,
    /// By the lane; null: the file cannot be looked at.
    now: ?Known = null,
};

pub const Task = struct {
    gpa: Allocator,
    io: std.Io,
    reader: Places.Reader,
    items: []Item,

    pub fn run(t: *Task) void {
        for (t.items) |*x| {
            var now = stamp(t.io, x.path) orelse continue;
            // Unchanged since it was read: not read again.
            now.taken = if (x.was != null and x.was.?.same(now)) x.was.?.taken else read(t.gpa, t.io, t.reader, x.path);
            x.now = now;
        }
    }

    fn deinit(t: *Task) void {
        for (t.items) |x| t.gpa.free(x.path);
        t.gpa.free(t.items);
    }
};

fn read(gpa: Allocator, io: std.Io, reader: Places.Reader, path: []const u8) ?i64 {
    var r = Places.readOne(gpa, io, reader, std.fs.path.dirname(path) orelse return null, std.fs.path.basename(path));
    const f = if (r.facts) |*x| x else return null;
    defer f.deinit();
    return library.scan.takenOf(f);
}

/// The file at `path` as it is now, its time taken not known.
fn stamp(io: std.Io, path: []const u8) ?Known {
    const st = std.Io.Dir.cwd().statFile(io, path, .{}) catch return null;
    if (st.kind != .file) return null;
    return .{ .size = st.size, .mtime = library.scan.nanoseconds(st.mtime) };
}

/// Whether the file at `path` is still the one of `size` and `mtime`.
pub fn unchanged(io: std.Io, path: []const u8, size: u64, mtime: i64) bool {
    const now = stamp(io, path) orelse return false;
    return now.same(.{ .size = size, .mtime = mtime });
}

pub fn init(gpa: Allocator, io: std.Io) PairTimes {
    return .{ .gpa = gpa, .io = io, .lane = .{ .io = io } };
}

pub fn start(pt: *PairTimes, reader: Places.Reader) !void {
    pt.reader = reader;
    try pt.lane.start();
}

/// Waits for the lane and ends it.
pub fn stop(pt: *PairTimes) void {
    if (pt.lane.stop()) |t| {
        var x = t;
        x.deinit();
    }
}

/// After `stop`.
pub fn deinit(pt: *PairTimes) void {
    pt.dropQueue();
    pt.queue.deinit(pt.gpa);
    pt.forget();
    pt.known.deinit(pt.gpa);
    pt.* = undefined;
}

fn dropQueue(pt: *PairTimes) void {
    for (pt.queue.items) |p| pt.gpa.free(p);
    pt.queue.clearRetainingCapacity();
}

fn forget(pt: *PairTimes) void {
    var it = pt.known.keyIterator();
    while (it.next()) |k| pt.gpa.free(k.*);
    pt.known.clearRetainingCapacity();
}

/// The files at `paths` (absolute; copied) looked at next, in place of those still waiting: what
/// is listed now matters, not what was before.
pub fn ask(pt: *PairTimes, paths: []const []const u8) Allocator.Error!void {
    pt.dropQueue();
    if (pt.known.count() + paths.len > max_known) pt.forget();
    try pt.queue.ensureTotalCapacity(pt.gpa, paths.len);
    var i = paths.len;
    while (i > 0) {
        i -= 1;
        pt.queue.appendAssumeCapacity(try pt.gpa.dupe(u8, paths[i]));
    }
}

/// When the file at `path` was taken, as last read.
pub fn taken(pt: *const PairTimes, path: []const u8) ?i64 {
    return (pt.known.get(path) orelse return null).taken;
}

/// The same, null when the file is not the one read any more.
pub fn takenNow(pt: *const PairTimes, path: []const u8) ?i64 {
    const k = pt.known.get(path) orelse return null;
    return if (unchanged(pt.io, path, k.size, k.mtime)) k.taken else null;
}

pub fn busy(pt: *PairTimes) bool {
    return pt.queue.items.len > 0 or pt.lane.busy();
}

/// Takes what the lane read and gives it more. True when `generation` grew.
pub fn step(pt: *PairTimes) Allocator.Error!bool {
    if (pt.lane.take()) |t| {
        var task = t;
        defer task.deinit();
        for (task.items) |*x| try pt.keep(x);
    }
    if (pt.reader != null and pt.queue.items.len > 0 and !pt.lane.busy()) try pt.giveNext();
    if (!pt.fresh or pt.busy()) return false;
    pt.fresh = false;
    pt.generation +%= 1;
    return true;
}

fn keep(pt: *PairTimes, x: *const Item) Allocator.Error!void {
    const now = x.now orelse {
        if (pt.known.fetchRemove(x.path)) |old| {
            pt.gpa.free(old.key);
            pt.fresh = true;
        }
        return;
    };
    if (pt.known.getPtr(x.path)) |k| {
        if (!std.meta.eql(k.*, now)) pt.fresh = true;
        k.* = now;
        return;
    }
    const key = try pt.gpa.dupe(u8, x.path);
    errdefer pt.gpa.free(key);
    try pt.known.put(pt.gpa, key, now);
    pt.fresh = true;
}

fn giveNext(pt: *PairTimes) Allocator.Error!void {
    const n = @min(pt.queue.items.len, batch);
    const items = try pt.gpa.alloc(Item, n);
    for (items) |*x| {
        const path = pt.queue.pop().?;
        x.* = .{ .path = path, .was = pt.known.get(path) };
    }
    pt.lane.give(.{ .gpa = pt.gpa, .io = pt.io, .reader = pt.reader.?, .items = items });
}

test {
    _ = @import("tests/pair_times_test.zig");
}
