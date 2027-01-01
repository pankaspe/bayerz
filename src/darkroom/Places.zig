//! The Library's index kept up to date while the window is open: places scanned one at a time
//! on a lane of their own (listed, then their new and changed files read by the helper in
//! batches), their folders watched, the index saved after each place. `step` runs between
//! frames: it takes what the lanes finished and gives them the next piece of work. Everything
//! here belongs to the window's thread but the tasks, which touch only what they were given.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const isolate = @import("bz_isolate");
const describe = @import("bz_describe");
const library = @import("bz_library");
const bz_edit = @import("bz_edit");
const Lane = @import("Lane.zig").Lane;
const Index = library.Index;
const scan = library.scan;
const disks = library.disks;
const Places = @This();

gpa: Allocator,
io: std.Io,
index: Index,
/// Bayerz's data folder (owned); null: the index is not kept between runs.
dir: ?[]const u8,
/// Why the index on disk was not used, when it was not.
refused: ?anyerror = null,
/// The system's mounts and UUID links, read at each round of scans.
system: disks.System = .{},
system_arena: std.heap.ArenaAllocator,
/// Where each place's folder is now (in `system_arena`); null: its disk is not connected.
where: std.ArrayList(?[]const u8) = .empty,
/// Each place's folders as last listed, with photos or none; empty until then.
dirs: std.ArrayList(Dirs) = .empty,
/// Grows when `dirs` changes.
dirs_generation: u32 = 0,
/// Places waiting for a scan, in order.
queue: std.ArrayList(u16) = .empty,
current: ?Current = null,
/// Grows when places are added or removed: a task given before is stale.
epoch: u32 = 0,
lane: Lane(Task),
watch: ?library.Watch = null,
watching: Lane(WatchTask),
/// The index changed since it was saved.
unsaved: bool = false,
/// Reads the files; null until `start`.
reader: ?Reader = null,
/// What the last finished scan did, for the log.
last: ?struct { place: u16, outcome: scan.Outcome } = null,
/// Scans finished since the start.
scans: u32 = 0,

/// A place's folders, relative to it, its own ("") among them.
pub const Dirs = struct {
    list: []const []const u8 = &.{},
    /// What `list`'s names are in.
    block: []const u8 = &.{},

    fn of(gpa: Allocator, names: []const []const u8) Allocator.Error!Dirs {
        const block = try std.mem.concat(gpa, u8, names);
        errdefer gpa.free(block);
        const list = try gpa.alloc([]const u8, names.len);
        var at: usize = 0;
        for (names, list) |n, *out| {
            out.* = block[at..][0..n.len];
            at += n.len;
        }
        return .{ .list = list, .block = block };
    }

    fn deinit(d: Dirs, gpa: Allocator) void {
        gpa.free(d.list);
        gpa.free(d.block);
    }

    fn same(d: Dirs, names: []const []const u8) bool {
        if (d.list.len != names.len) return false;
        for (d.list, names) |x, y| if (!std.mem.eql(u8, x, y)) return false;
        return true;
    }
};

/// Who reads the files: the helpers, or (tests) this process.
pub const Reader = union(enum) {
    pool: *isolate.Pool,
    in_process,
};

/// Files read per task: a batch between two looks at the window.
pub const batch = 32;

const Current = struct {
    place: u16,
    root: []const u8,
    listing: scan.Listing,
    plan: scan.Plan,
    /// Files of `plan.read` given so far.
    next: usize = 0,
    /// Files of `plan.marks` given so far.
    next_marks: usize = 0,
    outcome: scan.Outcome = .{},

    fn deinit(c: *Current, gpa: Allocator) void {
        c.plan.deinit(gpa);
        c.listing.deinit();
        gpa.free(c.root);
    }
};

/// A piece of a scan, on the lane.
pub const Task = struct {
    gpa: Allocator,
    io: std.Io,
    reader: Reader,
    epoch: u32,
    place: u16,
    /// Absolute, owned.
    root: []const u8,
    work: union(enum) {
        list: ?scan.Listing,
        /// Files of the current plan, and one result each; all owned (`files` and their paths
        /// in one block: the plan may go while the task runs).
        read: struct { files: []scan.Found, block: []u8, results: []Result },
        /// Files whose sidecar alone is to be read, and what each says; owned as `read`'s.
        marks: struct { files: []scan.Found, block: []u8, results: []Index.Marks },
    },

    pub const Result = struct { head: u64 = 0, marks: Index.Marks = .{}, facts: ?describe.Facts = null };

    pub fn run(t: *Task) void {
        switch (t.work) {
            .list => |*l| l.* = scan.list(t.gpa, t.io, t.root) catch null,
            .read => |r| for (r.files, r.results) |f, *out| {
                out.* = readOne(t.gpa, t.io, t.reader, t.root, f.path);
                out.marks = marksOf(t.gpa, t.io, t.root, f);
            },
            .marks => |r| for (r.files, r.results) |f, *out| {
                out.* = marksOf(t.gpa, t.io, t.root, f);
            },
        }
    }

    fn deinit(t: *Task) void {
        switch (t.work) {
            .list => |*l| if (l.*) |*x| x.deinit(),
            .read => |r| {
                for (r.results) |*x| {
                    if (x.facts) |*f| f.deinit();
                    t.gpa.free(x.marks.tags);
                }
                t.gpa.free(r.results);
                t.gpa.free(r.files);
                t.gpa.free(r.block);
            },
            .marks => |r| {
                for (r.results) |m| t.gpa.free(m.tags);
                t.gpa.free(r.results);
                t.gpa.free(r.files);
                t.gpa.free(r.block);
            },
        }
        t.gpa.free(t.root);
    }
};

/// What the sidecar of `root/found` says: its rating, its tags (owned by the caller), and
/// whether it holds an edit. A sidecar
/// that cannot be read says nothing (its photo shows no rating, as in the grid).
pub fn marksOf(gpa: Allocator, io: std.Io, root: []const u8, found: scan.Found) Index.Marks {
    if (found.sidecar == Index.no_sidecar) return .{};
    var m: Index.Marks = .{ .sidecar = found.sidecar };
    const path = std.mem.concat(gpa, u8, &.{ root, "/", found.path, bz_edit.extension }) catch return m;
    defer gpa.free(path);
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(bz_edit.Sidecar.max_bytes)) catch return m;
    defer gpa.free(bytes);
    const said = bz_edit.Sidecar.saidOf(gpa, bytes) catch return m;
    m.rating = @backingInt(said.rating);
    m.tags = said.tags;
    m.edited = bz_edit.Sidecar.editPart(bytes) != null;
    return m;
}

/// What the helper reads of `root/path`: the hash of its first bytes and its facts; no facts
/// when it cannot be read.
pub fn readOne(gpa: Allocator, io: std.Io, reader: Reader, root: []const u8, path: []const u8) Task.Result {
    var r: Task.Result = .{};
    const abs = core.path.join(gpa, &.{ root, path }) catch return r;
    defer gpa.free(abs);
    const file = std.Io.Dir.openFileAbsolute(io, abs, .{}) catch return r;
    defer file.close(io);
    var head: [Index.head_bytes]u8 = undefined;
    const n = file.readPositionalAll(io, &head, 0) catch return r;
    r.head = Index.headHash(head[0..n]);
    var report: isolate.Pool.Report = .{};
    var doc = (switch (reader) {
        .pool => |pool| pool.describe(gpa, file, .{ .json = true }, &report),
        .in_process => blk: {
            var iso: isolate.Isolation = .init(.in_process);
            break :blk iso.describe(gpa, io, file, .{ .json = true }, &report);
        },
    }) catch |err| {
        std.log.info("library: {s}: {t} ({s})", .{ path, err, report.diagnostic.reason });
        return r;
    };
    defer doc.deinit(gpa);
    r.facts = describe.Facts.read(gpa, doc.bytes) catch null;
    return r;
}

/// Waits for changes in the watched folders.
pub const WatchTask = struct {
    watch: *library.Watch,
    changed: std.StaticBitSet(256) = .empty,

    pub fn run(t: *WatchTask) void {
        _ = t.watch.changed(&t.changed, 500);
    }
};

/// The index kept in `dir` (absolute; null: none kept), loaded now.
pub fn init(gpa: Allocator, io: std.Io, dir: ?[]const u8) Allocator.Error!Places {
    const owned = if (dir) |d| try gpa.dupe(u8, d) else null;
    errdefer if (owned) |d| gpa.free(d);
    const loaded: library.store.Loaded = if (owned) |d| try library.store.load(gpa, io, d) else .{ .index = try .init(gpa) };
    if (loaded.refused) |err| std.log.info("library: index not read ({t}): rebuilt by the next scans", .{err});
    return .{
        .gpa = gpa,
        .io = io,
        .index = loaded.index,
        .dir = owned,
        .refused = loaded.refused,
        .system_arena = .init(gpa),
        .lane = .{ .io = io },
        .watching = .{ .io = io },
    };
}

/// Starts the lanes and the watch, and queues every place.
pub fn start(ps: *Places, reader: Reader) !void {
    ps.reader = reader;
    try ps.lane.start();
    if (library.Watch.init(ps.gpa, ps.io)) |wt| {
        ps.watch = wt;
        try ps.watching.start();
        ps.watching.give(.{ .watch = &ps.watch.? });
    } else |_| std.log.info("library: folders not watched (the system offers no way)", .{});
    try ps.refreshSystem();
    for (0..ps.index.places.items.len) |i| try ps.enqueue(@intCast(i));
}

/// Waits for the lanes and ends them; saves the index.
pub fn stop(ps: *Places) void {
    if (ps.lane.stop()) |t| {
        var x = t;
        x.deinit();
    }
    if (ps.watch) |*wt| {
        _ = ps.watching.stop();
        wt.deinit();
        ps.watch = null;
    }
    ps.save();
}

pub fn deinit(ps: *Places) void {
    if (ps.current) |*c| c.deinit(ps.gpa);
    ps.queue.deinit(ps.gpa);
    for (ps.dirs.items) |d| d.deinit(ps.gpa);
    ps.dirs.deinit(ps.gpa);
    ps.where.deinit(ps.gpa);
    ps.system_arena.deinit();
    ps.index.deinit();
    if (ps.dir) |d| ps.gpa.free(d);
    ps.* = undefined;
}

/// Reads the mounts again and where each place is now.
fn refreshSystem(ps: *Places) Allocator.Error!void {
    _ = ps.system_arena.reset(.free_all);
    const a = ps.system_arena.allocator();
    ps.system = try disks.System.read(a, ps.io);
    ps.where.clearRetainingCapacity();
    for (ps.index.places.items) |p| try ps.where.append(ps.gpa, try disks.whereNow(a, ps.system.mounts, ps.system.links, p));
}

/// Whether the place's disk is connected now.
pub fn connected(ps: *const Places, place: u16) bool {
    return place < ps.where.items.len and ps.where.items[place] != null;
}

fn enqueue(ps: *Places, place: u16) Allocator.Error!void {
    if (std.mem.indexOfScalar(u16, ps.queue.items, place) != null) return;
    if (ps.current) |c| if (c.place == place and c.next == 0) return;
    try ps.queue.append(ps.gpa, place);
}

pub const AddOutcome = union(enum) { added: u16, already: u16, refused: anyerror };

/// Adds the folder `root` (absolute) as a place, its disk found now, and scans it.
pub fn add(ps: *Places, root: []const u8) Allocator.Error!AddOutcome {
    const trimmed = core.path.trimEnd(core.path.here, root);
    if (ps.index.placeOf(trimmed)) |p| return .{ .already = p.place };
    // A place inside the folder: the new place takes it in.
    for (ps.index.places.items) |p| if (Index.within(trimmed, p.root) != null) return .{ .refused = error.HoldsAPlace };
    try ps.refreshSystem();
    const disk = disks.diskOf(ps.system.mounts, ps.system.links, trimmed);
    const place = ps.index.addPlace(trimmed, disk) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return .{ .refused = err },
    };
    ps.unsaved = true;
    ps.save();
    try ps.refreshSystem();
    try ps.enqueue(place);
    return .{ .added = place };
}

/// Takes the place out of the index (its files stay where they are).
pub fn remove(ps: *Places, place: u16) Allocator.Error!void {
    if (place >= ps.index.places.items.len) return;
    // Every piece of work under way is stale: numbers move.
    ps.epoch +%= 1;
    if (ps.current) |*c| c.deinit(ps.gpa);
    ps.current = null;
    ps.queue.clearRetainingCapacity();
    if (ps.watch) |*wt| wt.drop(null);
    ps.index.removePlace(place);
    if (place < ps.dirs.items.len) ps.dirs.orderedRemove(place).deinit(ps.gpa);
    ps.dirs_generation +%= 1;
    ps.unsaved = true;
    ps.save();
    try ps.refreshSystem();
    for (0..ps.index.places.items.len) |i| try ps.enqueue(@intCast(i));
}

/// The place `place` scanned again: something in it was made, renamed or taken away here.
pub fn rescan(ps: *Places, place: u16) Allocator.Error!void {
    if (place < ps.index.places.items.len) try ps.enqueue(place);
}

/// The folder `old` (absolute) is now `new`: the places that are it, or in it, follow; the one
/// holding it is scanned again.
pub fn folderRenamed(ps: *Places, old: []const u8, new: []const u8) Allocator.Error!void {
    var any = false;
    for (0..ps.index.places.items.len) |i| {
        const k: u16 = @intCast(i);
        const root = (if (i < ps.where.items.len) ps.where.items[i] else null) orelse ps.index.places.items[i].root;
        if (Index.within(root, old)) |inside| if (inside.len > 0) {
            try ps.enqueue(k);
            continue;
        };
        const rest = Index.within(old, root) orelse continue;
        const to = if (rest.len == 0) try ps.gpa.dupe(u8, new) else try core.path.join(ps.gpa, &.{ new, rest });
        defer ps.gpa.free(to);
        ps.index.setRoot(k, to, disks.diskOf(ps.system.mounts, ps.system.links, to)) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                std.log.warn("library: {s}: not followed to its new name ({t})", .{ root, err });
                continue;
            },
        };
        any = true;
    }
    if (!any) return;
    // The scan under way reads where the place no longer is.
    ps.epoch +%= 1;
    if (ps.current) |*c| c.deinit(ps.gpa);
    ps.current = null;
    ps.unsaved = true;
    ps.save();
    try ps.refreshSystem();
    for (0..ps.index.places.items.len) |i| try ps.enqueue(@intCast(i));
}

/// Keeps the folders listed of `place`; true when they are not those kept.
fn keepDirs(ps: *Places, place: u16, names: []const []const u8) Allocator.Error!bool {
    while (ps.dirs.items.len <= place) try ps.dirs.append(ps.gpa, .{});
    const d = &ps.dirs.items[place];
    if (d.same(names)) return false;
    const now: Dirs = try .of(ps.gpa, names);
    d.deinit(ps.gpa);
    d.* = now;
    ps.dirs_generation +%= 1;
    return true;
}

/// Writes the index when it changed; a failure is said in the log and tried again later.
pub fn save(ps: *Places) void {
    if (!ps.unsaved) return;
    const dir = ps.dir orelse return;
    library.store.save(ps.gpa, ps.io, dir, &ps.index) catch |err| {
        std.log.warn("library: index not saved ({t})", .{err});
        return;
    };
    ps.unsaved = false;
}

/// Takes what the lanes finished and gives them more. True when the index changed.
pub fn step(ps: *Places) !bool {
    var changed = false;
    if (ps.watching.take()) |t| {
        var it = t.changed.iterator(.{});
        while (it.next()) |i| if (i < ps.index.places.items.len) try ps.enqueue(@intCast(i));
        if (ps.watch) |*wt| ps.watching.give(.{ .watch = wt });
    }
    if (ps.lane.take()) |t| {
        var task = t;
        defer task.deinit();
        if (task.epoch == ps.epoch) changed = try ps.landed(&task);
    }
    if (!ps.lane.busy()) try ps.giveNext();
    return changed;
}

fn landed(ps: *Places, t: *Task) !bool {
    switch (t.work) {
        .list => |*l| {
            const listing = l.* orelse return false;
            l.* = null;
            var keep = listing;
            errdefer keep.deinit();
            var plan = try scan.plan(ps.gpa, &ps.index, t.place, &keep);
            errdefer plan.deinit(ps.gpa);
            // A disk gone away while it was listed: the folders known stay.
            const listed = !keep.incomplete or keep.folders.items.len > 1;
            const folders_changed = listed and try ps.keepDirs(t.place, keep.folders.items);
            if (ps.watch) |*wt| {
                wt.drop(t.place);
                for (keep.folders.items) |f| {
                    const abs = if (f.len == 0) t.root else try core.path.join(ps.system_arena.allocator(), &.{ t.root, f });
                    if (!try wt.add(abs, t.place)) break;
                }
            }
            ps.current = .{ .place = t.place, .root = try ps.gpa.dupe(u8, t.root), .listing = keep, .plan = plan };
            return folders_changed;
        },
        .read => |r| {
            const c = &(ps.current orelse return false);
            var photos: std.ArrayList(Index.Photo) = .empty;
            defer photos.deinit(ps.gpa);
            for (r.files, r.results) |f, *res| {
                const facts: ?*const describe.Facts = if (res.facts) |*x| x else null;
                try photos.append(ps.gpa, try scan.photoOf(&ps.index, c.place, f, res.head, res.marks, facts));
            }
            scan.record(&ps.index, photos.items, c.plan.gone, &c.outcome) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                // A path the index refuses, or the index full: those files stay out.
                else => {},
            };
            ps.unsaved = true;
            return photos.items.len > 0;
        },
        .marks => |r| {
            const c = &(ps.current orelse return false);
            const was = ps.index.generation;
            try scan.recordMarks(&ps.index, c.place, r.files, r.results);
            if (ps.index.generation == was) return false;
            ps.unsaved = true;
            return true;
        },
    }
}

/// The files `some` copied for a task, their paths in one block (both owned).
fn copyFound(gpa: Allocator, some: []const scan.Found) Allocator.Error!struct { files: []scan.Found, block: []u8 } {
    var bytes: usize = 0;
    for (some) |f| bytes += f.path.len;
    const block = try gpa.alloc(u8, bytes);
    errdefer gpa.free(block);
    const files = try gpa.alloc(scan.Found, some.len);
    var at: usize = 0;
    for (some, files) |f, *out| {
        @memcpy(block[at..][0..f.path.len], f.path);
        out.* = f;
        out.path = block[at..][0..f.path.len];
        at += f.path.len;
    }
    return .{ .files = files, .block = block };
}

/// Sidecars read per task: cheap, many at once.
const marks_batch = 256;

fn giveNext(ps: *Places) !void {
    const reader = ps.reader orelse return;
    if (ps.current) |*c| {
        if (c.next < c.plan.read.len) {
            const gpa = ps.gpa;
            const some = c.plan.read[c.next..@min(c.plan.read.len, c.next + batch)];
            const copy = try copyFound(gpa, some);
            errdefer gpa.free(copy.block);
            errdefer gpa.free(copy.files);
            const results = try gpa.alloc(Task.Result, some.len);
            errdefer gpa.free(results);
            @memset(results, .{});
            const root = try gpa.dupe(u8, c.root);
            c.next += some.len;
            ps.lane.give(.{ .gpa = gpa, .io = ps.io, .reader = reader, .epoch = ps.epoch, .place = c.place, .root = root, .work = .{ .read = .{ .files = copy.files, .block = copy.block, .results = results } } });
            return;
        }
        if (c.next_marks < c.plan.marks.len) {
            const gpa = ps.gpa;
            const some = c.plan.marks[c.next_marks..@min(c.plan.marks.len, c.next_marks + marks_batch)];
            const copy = try copyFound(gpa, some);
            errdefer gpa.free(copy.block);
            errdefer gpa.free(copy.files);
            const results = try gpa.alloc(Index.Marks, some.len);
            errdefer gpa.free(results);
            @memset(results, .{});
            const root = try gpa.dupe(u8, c.root);
            c.next_marks += some.len;
            ps.lane.give(.{ .gpa = gpa, .io = ps.io, .reader = reader, .epoch = ps.epoch, .place = c.place, .root = root, .work = .{ .marks = .{ .files = copy.files, .block = copy.block, .results = results } } });
            return;
        }
        scan.finish(&ps.index, c.plan.gone, &c.outcome);
        const o = c.outcome;
        if (o.added + o.changed + o.removed + c.plan.marks.len > 0) ps.unsaved = true;
        ps.last = .{ .place = c.place, .outcome = o };
        ps.scans += 1;
        if (o.added + o.changed + o.removed + o.moved > 0) std.log.info("library: {s}: {d} added, {d} changed, {d} removed, {d} moved", .{ c.root, o.added, o.changed, o.removed, o.moved });
        c.deinit(ps.gpa);
        ps.current = null;
        ps.save();
    }
    while (ps.queue.items.len > 0) {
        const place = ps.queue.orderedRemove(0);
        if (place >= ps.index.places.items.len) continue;
        try ps.refreshSystem();
        const root = ps.where.items[place] orelse continue;
        const owned = try ps.gpa.dupe(u8, root);
        ps.lane.give(.{ .gpa = ps.gpa, .io = ps.io, .reader = reader, .epoch = ps.epoch, .place = place, .root = owned, .work = .{ .list = null } });
        return;
    }
}

/// How far the scan under way is: files read of those to read; null when none is.
pub fn progress(ps: *const Places) ?struct { place: u16, done: usize, of: usize } {
    if (ps.current) |c| return .{ .place = c.place, .done = c.next, .of = c.plan.read.len };
    return null;
}

/// Scanning or about to.
pub fn busy(ps: *Places) bool {
    return ps.current != null or ps.queue.items.len > 0 or ps.lane.current() != null;
}
