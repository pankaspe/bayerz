//! The Library's exports, in the background on a lane of their own: the photos asked, one at a
//! time, each read by a helper, developed whole with the edit its sidecar holds and written as
//! its batch's recipe says, never over another file. Nothing new is begun while the darkroom
//! works, or while the person holds the queue; what is left is kept on disk
//! (`bz_export.queue`) so that a quit does not lose it. Everything here belongs to the window's
//! thread but the task, which touches only what it was given.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const raw = @import("bz_raw");
const gpu = @import("bz_gpu");
const isolate = @import("bz_isolate");
const bz_edit = @import("bz_edit");
const modules = @import("bz_modules");
const describe = @import("bz_describe");
const bz_export = @import("bz_export");
const Developer = @import("Developer.zig");
const Lane = @import("Lane.zig").Lane;
const exporting_ui = @import("exporting.zig");
const Queue = bz_export.queue.Queue;
const Recipe = bz_export.Recipe;
const Space = bz_export.Space;

const Exports = @This();

gpa: Allocator,
io: std.Io,
/// Bayerz's data folder (owned), where the queue is kept; null: kept only while running.
dir: ?[]const u8,
/// Which of the data folder's queues is this window's, and its lock, held while the window
/// lives: two windows never export the same photos nor write over each other's queue.
slot: u8 = 0,
lock: ?std.Io.File = null,
/// The person's home, for a recipe's `~/` (owned).
home: ?[]const u8,
reader: Reader = .in_process,
/// Develops the photos (owned); null until `start`.
developer: ?*Developer = null,
queue: Queue = .{},
/// The person stopped the queue for a while.
held: bool = false,
/// The darkroom is working: nothing new begun.
paused: bool = false,
/// Since the queue last emptied: photos asked, and those finished (written or failed).
asked: u32 = 0,
finished: u32 = 0,
/// Those of `finished` that could not be written, and the first `max_failures` of them with
/// why (owned).
failed: u32 = 0,
failures: std.ArrayList(Failure) = .empty,
/// The file last written (owned), for "Open the folder".
last_file: ?[]u8 = null,
/// The queue changed since it was last written to disk.
unsaved: bool = false,
/// The last photo finished, kept for `lastDone` until the next.
last: ?Task = null,
lane: Lane(Task),

pub const Reader = union(enum) {
    pool: *isolate.Pool,
    in_process,
};

/// Failures kept for the panel, at most (the count goes on).
pub const max_failures = 200;

/// A photo not exported.
pub const Failure = struct {
    /// Absolute (owned).
    path: []u8,
    why: Why,
};

/// Why a photo was not exported.
pub const Why = union(enum) {
    /// Its file cannot be opened (moved, deleted, its disk not connected).
    missing: anyerror,
    /// The helper could not read it.
    unreadable,
    /// Its name has a field that is not known.
    bad_name,
    /// Not developed (out of memory and the like).
    develop: anyerror,
    /// Not written: the step that failed, and the system's reason.
    write: bz_export.write.Failure,
};

/// One photo on the lane.
pub const Task = struct {
    gpa: Allocator,
    io: std.Io,
    reader: Reader,
    developer: *Developer,
    /// Owned.
    path: []u8,
    recipe: Recipe,
    space: Space,
    home: ?[]const u8,
    /// Where it went: the folder and the name written (owned), its size and bytes.
    folder: ?[]u8 = null,
    name: ?[]u8 = null,
    size: [2]u32 = .{ 0, 0 },
    bytes: u64 = 0,
    why: ?Why = null,
    /// The GPU stopped: the next photos go to the CPU.
    lost_device: bool = false,

    pub fn run(t: *Task) void {
        t.export1() catch |err| {
            if (t.why == null) t.why = .{ .develop = err };
        };
        t.developer.forget();
    }

    fn export1(t: *Task) !void {
        const gpa = t.gpa;
        const file = std.Io.Dir.openFileAbsolute(t.io, t.path, .{}) catch |err| {
            t.why = .{ .missing = err };
            return;
        };
        defer file.close(t.io);
        var report: isolate.Pool.Report = .{};
        var iso: isolate.Isolation = .init(.in_process);
        var decoded = (switch (t.reader) {
            .pool => |pool| pool.decode(gpa, file, &report),
            .in_process => iso.decode(gpa, t.io, file, &report),
        }) catch |err| {
            if (err == error.OutOfMemory) return err;
            std.log.info("export: {s}: not decoded ({t}{s}{s})", .{ t.path, err, if (report.diagnostic.reason.len > 0) ": " else "", report.diagnostic.reason });
            t.why = .unreadable;
            return;
        };
        defer decoded.deinit(gpa);
        // What the RAW says about itself: its date for the name, its metadata for the file.
        var doc = (switch (t.reader) {
            .pool => |pool| pool.describe(gpa, file, .{ .json = true }, null),
            .in_process => iso.describe(gpa, t.io, file, .{ .json = true }, null),
        }) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => null,
        };
        defer if (doc) |*d| d.deinit(gpa);
        var facts: ?describe.Facts = if (doc) |d| describe.Facts.read(gpa, d.bytes) catch null else null;
        defer if (facts) |*f| f.deinit();

        // The edit its sidecar holds, its variant shown; none: the photo as it starts.
        var edit: modules.Edit = .{};
        defer edit.deinit(gpa);
        var variant_buf: [64]u8 = undefined;
        var variant: []const u8 = "";
        if (try sidecarOf(gpa, t.io, t.path)) |bytes| {
            defer gpa.free(bytes);
            if (bz_edit.Sidecar.parse(gpa, bytes, null)) |s| {
                var sidecar = s;
                defer sidecar.deinit(gpa);
                edit = try sidecar.active().edit.clone(gpa);
                if (sidecar.current < sidecar.variants.items.len) {
                    const n = sidecar.variants.items[sidecar.current].name;
                    const k = @min(n.len, variant_buf.len);
                    @memcpy(variant_buf[0..k], n[0..k]);
                    variant = variant_buf[0..k];
                }
            } else |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                // One the darkroom cannot read opens unedited there too.
                else => {},
            }
        }
        const base = std.fs.path.basename(t.path);
        const ext = std.fs.path.extension(base);
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const photo: exporting_ui.Photo = .{
            .file = base,
            .fields = .{
                .name = base[0 .. base.len - ext.len],
                .variant = variant,
                .taken = if (facts) |*f| f.taken_exif else "",
            },
            .folder = std.fs.path.dirname(t.path) orelse "/",
            .home = t.home,
            .size = .{ 0, 0 },
            .settings_space = t.space,
        };
        var r = t.recipe;
        r.space = t.space;
        const where = switch (try exporting_ui.target(arena.allocator(), &r, photo, t.space)) {
            .path => |p| p,
            else => {
                t.why = .bad_name;
                return;
            },
        };
        const job = try gpa.create(exporting_ui.Job);
        job.* = .{
            .gpa = gpa,
            .io = t.io,
            .key = 0,
            .recipe = r,
            .space = t.space,
            .edit = edit,
            .folder = undefined,
            .name = undefined,
            .summary = null,
        };
        // The job owns the edit from here.
        edit = .{};
        job.folder = gpa.dupe(u8, where.folder) catch |err| {
            job.edit.deinit(gpa);
            gpa.destroy(job);
            return err;
        };
        job.name = gpa.dupe(u8, where.name) catch |err| {
            job.edit.deinit(gpa);
            gpa.free(job.folder);
            gpa.destroy(job);
            return err;
        };
        defer job.destroy();
        if (doc) |d| job.summary = try gpa.dupe(u8, d.bytes);
        job.run(t.developer, decoded.image);
        // Too large or too much for the graphics card: this photo on the CPU.
        if (job.result) |_| {} else |err| switch (err) {
            error.TooLarge, error.OutOfDeviceMemory, error.DeviceLost => if (t.developer.device != null) {
                if (err == error.DeviceLost) t.lost_device = true;
                std.log.info("export: {s}: on the CPU ({t})", .{ t.path, err });
                var cpu = try Developer.init(gpa, t.io, null);
                defer cpu.deinit();
                job.run(&cpu, decoded.image);
            },
            else => {},
        }
        if (job.result) |_| {
            t.folder = try gpa.dupe(u8, job.folder);
            t.name = try gpa.dupe(u8, job.name);
            t.size = job.size;
            t.bytes = job.bytes;
        } else |err| {
            t.why = if (err == error.Failed) .{ .write = job.why } else .{ .develop = err };
        }
    }

    fn deinit(t: *Task) void {
        t.gpa.free(t.path);
        if (t.folder) |f| t.gpa.free(f);
        if (t.name) |n| t.gpa.free(n);
    }
};

/// The bytes of `photo`'s sidecar (owned); null when it has none or it cannot be read.
fn sidecarOf(gpa: Allocator, io: std.Io, photo: []const u8) Allocator.Error!?[]u8 {
    const path = try std.mem.concat(gpa, u8, &.{ photo, bz_edit.extension });
    defer gpa.free(path);
    return std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(bz_edit.Sidecar.max_bytes)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => null,
    };
}

/// The queue kept in `dir` (Bayerz's data folder) read back: what a quit left goes on.
pub fn init(gpa: Allocator, io: std.Io, dir: ?[]const u8, home: ?[]const u8) Allocator.Error!Exports {
    const d = if (dir) |x| try gpa.dupe(u8, x) else null;
    errdefer if (d) |x| gpa.free(x);
    const h = if (home) |x| try gpa.dupe(u8, x) else null;
    errdefer if (h) |x| gpa.free(x);
    var e: Exports = .{ .gpa = gpa, .io = io, .dir = d, .home = h, .lane = .{ .io = io } };
    if (d) |x| {
        errdefer e.unlock();
        errdefer e.queue.deinit(gpa);
        try e.takeQueues(x);
        e.asked = @intCast(e.queue.count());
        if (e.asked > 0) std.log.info("export: {d} photos left from the last run", .{e.asked});
    }
    return e;
}

/// Windows that keep a queue of their own at most; one more keeps its own only while running.
const max_slots = 16;

fn slotName(buf: *[32]u8, slot: u8, comptime extension: []const u8) []const u8 {
    const stem = comptime std.fs.path.stem(bz_export.queue.file_name);
    if (slot == 0) return stem ++ extension;
    return std.fmt.bufPrint(buf, stem ++ "-{d}" ++ extension, .{slot + 1}) catch unreachable;
}

/// Takes the first queue in `dir` no other window holds, and what windows no longer there
/// left in theirs.
fn takeQueues(e: *Exports, dir: []const u8) Allocator.Error!void {
    var folder = std.Io.Dir.cwd().createDirPathOpen(e.io, dir, .{}) catch return;
    defer folder.close(e.io);
    var own = false;
    var slot: u8 = 0;
    while (slot < max_slots) : (slot += 1) {
        var buf: [32]u8 = undefined;
        var lock_buf: [32]u8 = undefined;
        const name = slotName(&buf, slot, ".txt");
        // Another's looked at only when it left something.
        if (own) folder.access(e.io, name, .{}) catch continue;
        const f = folder.createFile(e.io, slotName(&lock_buf, slot, ".lock"), .{ .truncate = false }) catch continue;
        if (!(f.tryLock(e.io, .exclusive) catch true)) {
            f.close(e.io);
            continue;
        }
        if (!own) {
            own = true;
            e.slot = slot;
            e.lock = f;
            e.queue = try bz_export.queue.load(e.gpa, e.io, dir, name);
            continue;
        }
        defer f.close(e.io);
        var left_there = try bz_export.queue.load(e.gpa, e.io, dir, name);
        defer left_there.deinit(e.gpa);
        for (left_there.batches.items) |*b| _ = try e.queue.add(e.gpa, b.recipe, b.space, b.left());
        // Kept as this window's before it goes from there.
        var own_buf: [32]u8 = undefined;
        bz_export.queue.save(e.gpa, e.io, dir, slotName(&own_buf, e.slot, ".txt"), &e.queue) catch continue;
        folder.deleteFile(e.io, name) catch {};
    }
}

fn unlock(e: *Exports) void {
    if (e.lock) |f| f.close(e.io);
    e.lock = null;
}

/// Starts the lane: files read by `reader`, photos developed on `context`'s device (the CPU
/// when null).
pub fn start(e: *Exports, reader: Reader, context: ?*gpu.Context) !void {
    e.reader = reader;
    const d = try e.gpa.create(Developer);
    errdefer e.gpa.destroy(d);
    d.* = Developer.init(e.gpa, e.io, context) catch try Developer.init(e.gpa, e.io, null);
    // One photo at a time: nothing kept for the next.
    if (d.device) |*v| v.pipeline.keep = 1;
    e.developer = d;
    try e.lane.start();
}

/// Waits for the photo being exported, if any, and ends the lane; what is left is kept.
pub fn stop(e: *Exports) void {
    // `apply` keeps the task, also when memory runs out.
    if (e.lane.stop()) |t| e.apply(t) catch {};
    e.save();
}

pub fn deinit(e: *Exports) void {
    e.queue.deinit(e.gpa);
    for (e.failures.items) |f| e.gpa.free(f.path);
    e.failures.deinit(e.gpa);
    if (e.last_file) |f| e.gpa.free(f);
    if (e.developer) |d| {
        d.deinit();
        e.gpa.destroy(d);
    }
    if (e.last) |*l| l.deinit();
    e.unlock();
    if (e.dir) |d| e.gpa.free(d);
    if (e.home) |h| e.gpa.free(h);
    e.* = undefined;
}

/// `paths` to export with `recipe` written in `space`, after what waits; returns how many.
pub fn add(e: *Exports, recipe: Recipe, space: Space, paths: []const []const u8) Allocator.Error!usize {
    if (e.idle()) e.forgetCounts();
    const n = try e.queue.add(e.gpa, recipe, space, paths);
    e.asked += @intCast(n);
    if (n > 0) e.unsaved = true;
    return n;
}

/// Photos asked and not finished, the one on the lane included.
pub fn left(e: *const Exports) u32 {
    return e.asked -| e.finished;
}

/// Nothing waits and nothing runs.
pub fn idle(e: *Exports) bool {
    return e.queue.count() == 0 and !e.lane.busy();
}

/// The photo being exported now (its path), if any.
pub fn running(e: *Exports) ?[]const u8 {
    const t = e.lane.current() orelse return null;
    return t.path;
}

/// What waits is dropped; the photo being exported finishes.
pub fn cancel(e: *Exports) void {
    const n = e.queue.count();
    e.queue.clear(e.gpa);
    e.asked -|= @intCast(n);
    e.held = false;
    e.unsaved = true;
    if (e.idle()) e.forgetCounts();
}

/// The counts and the failures since the queue last emptied, forgotten.
pub fn forgetCounts(e: *Exports) void {
    e.asked = @intCast(e.queue.count());
    e.finished = 0;
    e.failed = 0;
    for (e.failures.items) |f| e.gpa.free(f.path);
    e.failures.clearRetainingCapacity();
}

/// Whether `path` waits in the queue or is being exported.
pub fn has(e: *Exports, path: []const u8) bool {
    if (e.running()) |r| if (std.mem.eql(u8, r, path)) return true;
    for (e.queue.batches.items) |*b| for (b.left()) |p| if (std.mem.eql(u8, p, path)) return true;
    return false;
}

/// What a finished photo said, for the program.
pub const Done = struct {
    path: []const u8,
    folder: ?[]const u8,
    name: ?[]const u8,
    size: [2]u32,
    bytes: u64,
    why: ?Why,
};

/// Takes the photo the lane finished and gives it the next one; true when one finished
/// (`lastDone`).
pub fn step(e: *Exports) Allocator.Error!bool {
    var any = false;
    if (e.lane.take()) |t| {
        try e.apply(t);
        any = true;
    }
    if (e.unsaved and !e.lane.busy()) e.save();
    if (e.developer == null or e.lane.busy() or e.held or e.paused) return any;
    const n = e.queue.next() orelse return any;
    const path = try e.gpa.dupe(u8, n.path);
    e.lane.give(.{
        .gpa = e.gpa,
        .io = e.io,
        .reader = e.reader,
        .developer = e.developer.?,
        .path = path,
        .recipe = n.batch.recipe,
        .space = n.batch.space,
        .home = e.home,
    });
    // Off the queue on disk only once written: a quit meanwhile exports it again next time.
    e.queue.pop(e.gpa);
    return any;
}

fn apply(e: *Exports, t: Task) Allocator.Error!void {
    if (e.last) |*l| l.deinit();
    e.last = t;
    const task = &e.last.?;
    e.finished += 1;
    e.unsaved = true;
    if (task.lost_device) e.toCpu();
    if (task.why) |why| {
        e.failed += 1;
        std.log.warn("export of {s} failed ({s})", .{ task.path, @tagName(why) });
        if (e.failures.items.len < max_failures) {
            const p = try e.gpa.dupe(u8, task.path);
            errdefer e.gpa.free(p);
            try e.failures.append(e.gpa, .{ .path = p, .why = why });
        }
    } else if (task.folder) |f| {
        std.log.info("exported {s}/{s} ({d} × {d}, {d} bytes)", .{ f, task.name.?, task.size[0], task.size[1], task.bytes });
        const file = try core.path.join(e.gpa, &.{ f, task.name.? });
        if (e.last_file) |x| e.gpa.free(x);
        e.last_file = file;
    }
}

/// The photo `apply` took last, as the program reads it.
pub fn lastDone(e: *const Exports) ?Done {
    const t = &(e.last orelse return null);
    return .{ .path = t.path, .folder = t.folder, .name = t.name, .size = t.size, .bytes = t.bytes, .why = t.why };
}

/// The GPU stopped: the next photos are developed on the CPU.
fn toCpu(e: *Exports) void {
    const d = e.developer orelse return;
    if (d.device == null) return;
    d.deinit();
    d.* = Developer.init(e.gpa, e.io, null) catch unreachable;
    std.log.info("export: the GPU stopped, developed on the CPU from now on", .{});
}

/// What waits, written to the data folder (removed when nothing does).
pub fn save(e: *Exports) void {
    e.unsaved = false;
    const dir = e.dir orelse return;
    if (e.lock == null) return;
    var buf: [32]u8 = undefined;
    bz_export.queue.save(e.gpa, e.io, dir, slotName(&buf, e.slot, ".txt"), &e.queue) catch |err|
        std.log.warn("{s}: the export queue cannot be kept ({t})", .{ dir, err });
}

test {
    _ = @import("tests/exports_test.zig");
}
