//! The Library's sidebar, where photos come from: all photos and the marked ones always in
//! sight, then tabs FOLDERS (the folders added, pinned, and the folders inside them as a tree
//! opened by a chevron or the arrows), BY DATE (years and their months),
//! GALLERIES (made by hand, and the saved filters). Each row an icon, a name and a count; the
//! one shown lit by an accent bar. Photos dragged from the grid drop on a gallery's row (the
//! galleries shown while they are dragged).
//!
//! Also the galleries themselves (`State`): kept in Bayerz's data folder, named in a sheet.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const w = bz_ui.widgets;
const library = @import("bz_library");
const galleries = library.galleries;
const folders = library.folders;
const platform = @import("bz_platform");
const timeline = library.timeline;
const Index = library.Index;
const days = @import("days.zig");
const filterbar = @import("filterbar.zig");

/// The sidebar's tabs under all photos and the marked ones.
pub const Tab = enum { folders, dates, galleries };

/// The galleries, and what the list remembers between frames.
pub const State = struct {
    gpa: Allocator,
    set: galleries.Set,
    /// Bayerz's data folder (owned); null: galleries not kept.
    dir: ?[]const u8 = null,
    /// Changed since written.
    unsaved: bool = false,
    /// The gallery `B` adds to: the last one photos were put in, or made.
    last: ?usize = null,
    naming: ?Naming = null,
    tab: Tab = .folders,
    /// The years unfolded (all folded at first).
    years_toggled: std.AutoHashMapUnmanaged(i32, void) = .empty,
    /// The dates and places counted from the index, for its generation.
    counted: u64 = 0,
    arena: std.heap.ArenaAllocator,
    years: []Year = &.{},
    undated: usize = 0,
    place_counts: []usize = &.{},
    /// The marked photos' paths (copied), for the galleries' generation `marked_of`.
    marked_paths: std.StringHashMapUnmanaged(void) = .empty,
    marked_arena: std.heap.ArenaAllocator,
    marked_of: u64 = 0,
    /// The folders of the tree opened, by `treeKey` (owned).
    opened: std.StringHashMapUnmanaged(void) = .empty,
    /// The tree's rows, for the index's generation `tree_of` (in `tree_arena`).
    tree_arena: std.heap.ArenaAllocator,
    rows: []TreeRow = &.{},
    tree_of: u64 = 0,
    /// The folders listed the rows were made with (`Listed.generation`).
    tree_dirs: u32 = 0,
    /// A folder opened or closed since the rows were made.
    tree_dirty: bool = true,
    /// Only the pinned folders, none inside them.
    pinned_only: bool = false,
    /// The row the keys moved to, to scroll into view.
    reveal_row: ?usize = null,
    /// The tab shown while photos are dragged, once the pointer rested on another's word.
    drag_tab: ?Tab = null,
    /// What the pointer rests on with photos dragged, and since when: a tab or a closed folder
    /// opens after `spring_ns`.
    spring: ?struct { id: Id, since: u64 } = null,
    /// When the tree last moved under photos dragged to its edge.
    edge_moved: u64 = 0,

    /// The galleries' file as last read or written here (owned): what another window did to it
    /// since is told from it.
    base: []u8 = &.{},
    /// The file is there and cannot be read: never written over.
    refused: bool = false,
    /// The change that could not be written: not tried again until the next, or the end.
    not_written: ?u64 = null,

    pub fn init(gpa: Allocator, io: std.Io, data_dir: ?[]const u8) Allocator.Error!State {
        var st: State = .{ .gpa = gpa, .set = undefined, .arena = .init(gpa), .marked_arena = .init(gpa), .tree_arena = .init(gpa) };
        errdefer st.arena.deinit();
        errdefer st.marked_arena.deinit();
        errdefer st.tree_arena.deinit();
        if (data_dir) |d| {
            const f = try galleries.read(gpa, io, d);
            errdefer gpa.free(f.bytes);
            st.set = try galleries.parse(gpa, f.bytes);
            errdefer st.set.deinit(gpa);
            st.dir = try gpa.dupe(u8, d);
            st.base = f.bytes;
            st.refused = f.refused;
            if (f.refused) std.log.warn("library: {s} cannot be read here: left as it is, changes to the galleries are not kept", .{galleries.file_name});
        } else st.set = try .init(gpa);
        return st;
    }

    pub fn deinit(st: *State) void {
        st.set.deinit(st.gpa);
        st.gpa.free(st.base);
        if (st.dir) |d| st.gpa.free(d);
        st.years_toggled.deinit(st.gpa);
        st.arena.deinit();
        st.marked_paths.deinit(st.gpa);
        st.marked_arena.deinit();
        var keys = st.opened.keyIterator();
        while (keys.next()) |k| st.gpa.free(k.*);
        st.opened.deinit(st.gpa);
        st.tree_arena.deinit();
        st.* = undefined;
    }

    /// Written when changed, with what another window changed meanwhile. False when the change
    /// is not kept: the file cannot be read here.
    pub fn store(st: *State, io: std.Io) bool {
        if (!st.unsaved or st.not_written == st.set.generation) return true;
        const dir = st.dir orelse {
            st.unsaved = false;
            return true;
        };
        st.write(io, dir) catch |err| {
            st.not_written = st.set.generation;
            std.log.warn("library: galleries not written ({t})", .{err});
            return true;
        };
        st.unsaved = false;
        return !st.refused;
    }

    /// `store`, one that failed tried again: at the end.
    pub fn storeLast(st: *State, io: std.Io) void {
        st.not_written = null;
        _ = st.store(io);
    }

    fn write(st: *State, io: std.Io, dir: []const u8) !void {
        if (st.refused) return;
        const f = try galleries.read(st.gpa, io, dir);
        defer st.gpa.free(f.bytes);
        if (f.refused) {
            st.refused = true;
            return;
        }
        if (f.bytes.len > 0 and !std.mem.eql(u8, f.bytes, st.base)) {
            var was = try galleries.parse(st.gpa, st.base);
            defer was.deinit(st.gpa);
            var now = try galleries.parse(st.gpa, f.bytes);
            defer now.deinit(st.gpa);
            try st.set.merge(st.gpa, &was, &now);
            // Taken in: not again if the writing fails.
            const taken = try st.gpa.dupe(u8, f.bytes);
            st.gpa.free(st.base);
            st.base = taken;
        }
        const bytes = try galleries.serialize(st.gpa, &st.set);
        errdefer st.gpa.free(bytes);
        try galleries.put(io, dir, bytes);
        st.gpa.free(st.base);
        st.base = bytes;
    }

    /// The marked photos' paths, as they are now.
    pub fn markedPaths(st: *State) Allocator.Error!*const std.StringHashMapUnmanaged(void) {
        if (st.marked_of == st.set.generation) return &st.marked_paths;
        st.marked_paths.clearRetainingCapacity();
        _ = st.marked_arena.reset(.retain_capacity);
        const refs = st.set.list.items[0].refs.items;
        try st.marked_paths.ensureTotalCapacity(st.gpa, @intCast(refs.len));
        for (refs) |r| st.marked_paths.putAssumeCapacity(try st.marked_arena.allocator().dupe(u8, r.path), {});
        st.marked_of = st.set.generation;
        return &st.marked_paths;
    }

    /// A gallery let go of: the numbers after it move down.
    pub fn removed(st: *State, i: usize) void {
        st.set.remove(st.gpa, i);
        st.unsaved = true;
        if (st.last) |l| st.last = if (l == i) null else if (l > i) l - 1 else l;
    }

    /// The years and months, the photos with no date and each place's photos, counted again
    /// when the index changed.
    pub fn count(st: *State, x: *const Index) Allocator.Error!void {
        if (st.counted == x.generation +% 1) return;
        st.counted = x.generation +% 1;
        _ = st.arena.reset(.retain_capacity);
        const a = st.arena.allocator();
        st.place_counts = try a.alloc(usize, x.places.items.len);
        @memset(st.place_counts, 0);
        var months: std.AutoArrayHashMapUnmanaged(i64, usize) = .empty;
        st.undated = 0;
        for (x.photos.items, 0..) |p, i| {
            if (x.isFollower(i)) continue;
            if (p.place < st.place_counts.len) st.place_counts[p.place] += 1;
            if (p.taken == Index.no_time) {
                st.undated += 1;
                continue;
            }
            const gop = try months.getOrPut(a, monthKey(p.taken));
            if (!gop.found_existing) gop.value_ptr.* = 0;
            gop.value_ptr.* += 1;
        }
        const keys = months.keys();
        const Desc = struct {
            ks: []const i64,
            pub fn lessThan(c: @This(), l: usize, r: usize) bool {
                return c.ks[l] > c.ks[r];
            }
        };
        months.sort(Desc{ .ks = keys });
        var years: std.ArrayList(Year) = .empty;
        var k: usize = 0;
        while (k < keys.len) {
            const y = yearOf(keys[k]);
            var end = k;
            var n: usize = 0;
            while (end < keys.len and yearOf(keys[end]) == y) : (end += 1) n += months.values()[end];
            const ms = try a.alloc(Month, end - k);
            for (ms, keys[k..end], months.values()[k..end]) |*m, key, c| m.* = .{ .key = key, .count = c };
            try years.append(a, .{ .year = y, .count = n, .months = ms });
            k = end;
        }
        st.years = years.items;
    }

    /// The tree's rows made again when the index or what is opened changed: each place, the
    /// folders opened below it.
    pub fn tree(st: *State, x: *const Index, listed: Listed) Allocator.Error!void {
        if (!st.tree_dirty and st.tree_of == x.generation +% 1 and st.tree_dirs == listed.generation) return;
        st.tree_of = x.generation +% 1;
        st.tree_dirs = listed.generation;
        st.tree_dirty = false;
        _ = st.tree_arena.reset(.retain_capacity);
        const a = st.tree_arena.allocator();
        var rows: std.ArrayList(TreeRow) = .empty;
        for (x.places.items, 0..) |p, i| {
            const k: u16 = @intCast(i);
            const key = try treeKey(a, p.root, "");
            const nested = !st.pinned_only and folders.nested(x, k, listed.of(k));
            const open = nested and st.opened.contains(key);
            try rows.append(a, .{ .place = k, .inside = "", .key = key, .depth = 0, .photos = 0, .nested = nested, .open = open });
            if (open) try st.branch(a, x, listed.of(k), &rows, k, p.root, "", 1);
        }
        st.rows = rows.items;
    }

    fn branch(st: *State, a: Allocator, x: *const Index, dirs: []const []const u8, rows: *std.ArrayList(TreeRow), k: u16, root: []const u8, inside: []const u8, depth: u16) Allocator.Error!void {
        const kids = try folders.children(a, x, k, inside, dirs);
        for (kids) |c| {
            const path = if (inside.len == 0) try a.dupe(u8, c.name) else try std.fs.path.join(a, &.{ inside, c.name });
            const key = try treeKey(a, root, path);
            const open = c.nested and depth < max_depth and st.opened.contains(key);
            try rows.append(a, .{ .place = k, .inside = path, .key = key, .depth = depth, .photos = c.photos, .nested = c.nested and depth < max_depth, .open = open });
            if (open) try st.branch(a, x, dirs, rows, k, root, path, depth + 1);
        }
    }

    /// A folder of the tree opened or closed (by its row's `key`).
    pub fn fold(st: *State, key: []const u8, open: bool) Allocator.Error!void {
        if (open) {
            if (st.opened.contains(key)) return;
            const owned = try st.gpa.dupe(u8, key);
            errdefer st.gpa.free(owned);
            try st.opened.put(st.gpa, owned, {});
        } else {
            const kv = st.opened.fetchRemove(key) orelse return;
            st.gpa.free(kv.key);
        }
        st.tree_dirty = true;
    }

    /// The folders holding `inside` of the place `place` opened, so the folder shown is in
    /// sight in the tree.
    pub fn reveal(st: *State, x: *const Index, place: u16, inside: []const u8) Allocator.Error!void {
        if (place >= x.places.items.len) return;
        var buf: [Index.max_path + Index.max_string + 1]u8 = undefined;
        var it = folders.ancestors(inside);
        while (it.next()) |up| {
            var fba = std.heap.FixedBufferAllocator.init(&buf);
            const key = treeKey(fba.allocator(), x.places.items[place].root, up) catch return;
            try st.fold(key, true);
        }
    }

    /// The folder `inside` of the place at `root` is now `to_inside` of the one at `to_root`:
    /// what was open in it stays open.
    pub fn folderRenamed(st: *State, root: []const u8, inside: []const u8, to_root: []const u8, to_inside: []const u8) Allocator.Error!void {
        var arena: std.heap.ArenaAllocator = .init(st.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const was = try treeKey(a, root, inside);
        const now = try treeKey(a, to_root, to_inside);
        var moved: std.ArrayList([]const u8) = .empty;
        var it = st.opened.keyIterator();
        while (it.next()) |k| if (std.mem.startsWith(u8, k.*, was)) {
            const rest = k.*[was.len..];
            // The folder itself, one inside it; not one whose name only begins the same.
            if (rest.len == 0 or inside.len == 0 or rest[0] == '/') try moved.append(a, try a.dupe(u8, rest));
        };
        for (moved.items) |rest| {
            try st.fold(try std.mem.concat(a, u8, &.{ was, rest }), false);
            try st.fold(try std.mem.concat(a, u8, &.{ now, rest }), true);
        }
    }

    /// Whether the pointer, photos dragged with it, has rested on `id` long enough to open it.
    fn sprung(st: *State, ui: *Ui, id: Id) bool {
        if (st.spring == null or st.spring.?.id != id) st.spring = .{ .id = id, .since = ui.now };
        const since = st.spring.?.since;
        if (ui.now -| since >= spring_ns) {
            st.spring = null;
            return true;
        }
        ui.wakeAt(since + spring_ns);
        return false;
    }

    /// The pinned folders alone, or the tree.
    pub fn setPinnedOnly(st: *State, on: bool) void {
        if (st.pinned_only == on) return;
        st.pinned_only = on;
        st.tree_dirty = true;
    }
};

/// Photos dragged and held this long on a closed folder or a tab open it.
const spring_ns = 500 * std.time.ns_per_ms;

/// Each place's folders as the disk was last listed, those with no photo too.
pub const Listed = struct {
    dirs: []const []const []const u8 = &.{},
    /// Another when they change.
    generation: u32 = 0,

    fn of(l: Listed, place: u16) []const []const u8 {
        return if (place < l.dirs.len) l.dirs[place] else &.{};
    }
};

/// A folder of the tree: `inside` the place, relative to it ("" for the place's own).
pub const At = struct { place: u16, inside: []const u8 };

/// Where photos dragged would go.
pub const Drop = union(enum) {
    /// A gallery, 0 the marked photos.
    gallery: usize,
    /// `inside` in the tree's rows: used at once.
    folder: At,
};

/// Folders deeper than this in a place are shown without the ones inside them.
pub const max_depth = 64;

/// A row of the Folders tree: a place (`inside` "") or a folder inside one.
pub const TreeRow = struct {
    place: u16,
    /// Relative to the place's folder.
    inside: []const u8,
    /// Its place's folder as the index records it and `inside`: what `opened` holds.
    key: []const u8,
    depth: u16,
    /// A folder's photos, in it and below (a place's: `Place.count`).
    photos: usize,
    /// Folders are inside it: a chevron opens it.
    nested: bool,
    open: bool,

    pub fn name(r: TreeRow) []const u8 {
        return std.fs.path.basename(r.inside);
    }
};

/// `root` and `inside` as one key (a zero byte between: never in a path).
pub fn treeKey(a: Allocator, root: []const u8, inside: []const u8) Allocator.Error![]const u8 {
    return std.mem.concat(a, u8, &.{ root, "\x00", inside });
}

/// The row of `rows` lit for the folder shown, `inside` the place `place`: that folder's, else
/// the deepest row holding it in sight.
pub fn litRow(rows: []const TreeRow, place: u16, inside: []const u8) ?usize {
    var best: ?usize = null;
    for (rows, 0..) |r, i| {
        if (r.place != place) continue;
        const holds = std.mem.eql(u8, r.inside, inside) or folders.below(r.inside, inside) != null;
        if (!holds) continue;
        if (best == null or r.depth > rows[best.?].depth) best = i;
    }
    return best;
}

/// Where the keys take the focus from the row `at` of `rows`: ↑ ↓ the row before and after,
/// Home and End the first and last; ← closes an open folder, else goes to the one holding it;
/// → opens a closed folder with folders inside, else goes to its first. `fold` set when a
/// folder is to open or close instead.
pub const Step = struct { to: ?usize = null, fold: ?bool = null };

pub fn treeStep(rows: []const TreeRow, at: usize, key: platform.Key) ?Step {
    if (at >= rows.len) return null;
    const r = rows[at];
    return switch (key) {
        .up => .{ .to = if (at > 0) at - 1 else at },
        .down => .{ .to = if (at + 1 < rows.len) at + 1 else at },
        .home => .{ .to = 0 },
        .end => .{ .to = rows.len - 1 },
        .left => if (r.open) .{ .fold = false } else blk: {
            if (r.depth == 0) break :blk .{ .to = at };
            var k = at;
            while (k > 0) {
                k -= 1;
                if (rows[k].depth < r.depth) break :blk .{ .to = k };
            }
            break :blk .{ .to = at };
        },
        .right => if (r.nested and !r.open) .{ .fold = true } else if (r.open and at + 1 < rows.len) .{ .to = at + 1 } else .{ .to = at },
        else => null,
    };
}

pub const Naming = struct {
    edit: w.Edit = .{ .limit = galleries.max_name },
    focus: bool = true,
    problem: ?Str = null,
    /// The gallery renamed; null: a new one.
    rename: ?usize = null,
    /// The photos picked go into the new gallery.
    add_picked: bool = false,
};

pub const Year = struct { year: i32, count: usize, months: []const Month };
/// `key`: year × 12 + month − 1.
pub const Month = struct { key: i64, count: usize };

/// The month of a time taken (seconds by the camera's clock), as `Month.key`.
pub fn monthKey(taken: i64) i64 {
    const c = timeline.civil(timeline.dayOf(taken));
    return @as(i64, c.year) * 12 + c.month - 1;
}

fn yearOf(key: i64) i32 {
    return @intCast(@divFloor(key, 12));
}

pub const Place = struct {
    name: []const u8,
    root: []const u8,
    count: usize,
    connected: bool,
    /// Its scan's photos read and to read, while it runs.
    reading: ?[2]usize = null,
};

/// What the grid shows, lit in the list.
pub const On = union(enum) {
    other,
    all,
    marked,
    place: u16,
    gallery: usize,
    smart: usize,
};

pub const Model = struct {
    on: On,
    /// The month of the timeline in view (`Month.key`).
    month: ?i64 = null,
    /// With `on` a place: the folder shown inside it ("" its own).
    inside: []const u8 = "",
    all: usize,
    places: []const Place,
    /// The saved filters' names.
    smart: []const []const u8,
    /// Photos are being dragged: the rows they can go in show where they would.
    dragging: bool = false,
};

pub const Action = union(enum) {
    none,
    all,
    marked,
    month: i64,
    undated,
    place: u16,
    /// A folder inside a place (`inside` in the tree's rows: used at once).
    folder: At,
    /// A folder to make inside this one; one to rename; one to put in the trash.
    folder_new: At,
    folder_rename: At,
    folder_trash: At,
    pinned_only: bool,
    place_add,
    place_remove: u16,
    gallery: usize,
    gallery_new,
    gallery_rename: usize,
    gallery_remove: usize,
    smart: usize,
    smart_remove: usize,
};

/// The tab shown: the one chosen; while photos are dragged the one they were taken over, the
/// galleries in place of the dates (nothing drops there).
pub fn shownTab(st: *const State, dragging: bool) Tab {
    if (!dragging) return st.tab;
    return st.drag_tab orelse if (st.tab == .dates) .galleries else st.tab;
}

/// The list; `drop` set to the gallery or folder under the pointer while photos are dragged.
pub fn list(ui: *Ui, id: Id, st: *State, m: Model, drop: *?Drop) Ui.Error!Action {
    const t = &ui.theme;
    var action: Action = .none;
    drop.* = null;
    if (!m.dragging) {
        st.drag_tab = null;
        st.spring = null;
    }
    const set = &st.set;

    // All photos and the marked ones, always in sight.
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .{ .top = 6 } });
    if (try row(ui, Id.from(id, @src(), 0), .{ .icon = paintPhotos, .label = .{ .str = .timeline_all }, .count = m.all, .on = m.on == .all, .tip = .{ .str = .sources_all_tip } })) action = .all;
    const mid = Id.from(id, @src(), 0);
    if (try row(ui, mid, .{ .icon = paintBookmark, .label = .{ .str = .sources_marked }, .count = set.list.items[0].refs.items.len, .on = m.on == .marked, .target = m.dragging, .tip = .{ .str = .sources_marked_tip } })) action = .marked;
    if (m.dragging and over(ui, mid)) drop.* = .{ .gallery = 0 };
    ui.close();

    const shown = shownTab(st, m.dragging);
    try ui.open(.none, .{ .width = .fill, .padding = .{ .left = 10, .right = 10, .top = 6, .bottom = 4 } });
    var sel: usize = @backingInt(shown);
    const labels = [_]Ui.Label{ .{ .str = .places_title }, .{ .str = .timeline_title }, .{ .str = .sources_galleries } };
    const tabs_id = Id.from(id, @src(), 0);
    if (try w.segmented(ui, tabs_id, &labels, &sel, .{})) st.tab = @fromBackingInt(@intCast(sel));
    if (m.dragging) for ([_]Tab{ .folders, .galleries }) |x| {
        const sid = w.segmentId(tabs_id, @backingInt(x));
        if (x != shown and over(ui, sid) and st.sprung(ui, sid)) {
            st.drag_tab = x;
            ui.requestFrame();
        }
    };
    ui.close();

    const sc = try w.scroll(ui, id, .{ .padding = .{ .top = 4, .bottom = 12 } });
    // A row cut by the list's edge is under the pointer only where it shows.
    const in_list = m.dragging and over(ui, id);
    switch (shown) {
        .folders => {
            if (m.places.len == 0) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .places_none }, .{ .size = t.text_size - 1, .color = t.text_dim }, .{ .left = 14, .right = 12, .bottom = 6 });
            const lit: ?usize = if (m.on == .place) litRow(st.rows, m.on.place, m.inside) else null;
            var moved: ?usize = null;
            for (st.rows, 0..) |r, i| {
                if (r.place >= m.places.len) continue;
                const p = m.places[r.place];
                const rid = treeRowId(id, r.key);
                if (ui.keyFor(rid)) |k| if (k.action != .release and !k.mods.ctrl and !k.mods.alt and !k.mods.shift) {
                    if (treeStep(st.rows, i, k.key)) |step| {
                        ui.consumeKey();
                        if (step.fold) |open| try st.fold(r.key, open);
                        if (step.to) |to| moved = to;
                    }
                };
                const target = m.dragging and p.connected and in_list and over(ui, rid);
                if (target) {
                    drop.* = .{ .folder = .{ .place = r.place, .inside = r.inside } };
                    if (r.nested and !r.open and st.sprung(ui, rid)) {
                        try st.fold(r.key, true);
                        ui.requestFrame();
                    }
                    // At the list's edge, the rows past it come into view one by one.
                    if (ui.now -| st.edge_moved >= edge_step_ns) {
                        st.edge_moved = ui.now;
                        const top = 4 + @as(f32, @floatFromInt(i)) * tree_row_height;
                        try w.scrollReveal(ui, id, @max(top - tree_row_height, 0), top + 2 * tree_row_height);
                    }
                }
                const tree_row: TreeOptions = .{
                    .row = r,
                    .name = if (r.depth == 0) p.name else r.name(),
                    .count = if (r.depth == 0) p.count else r.photos,
                    .connected = p.connected,
                    .reading = if (r.depth == 0) p.reading else null,
                    .on = lit == i,
                    .target = target,
                    .tip = if (r.depth == 0) .{ .data = p.root } else .{ .str = .folders_row_tip },
                };
                const got = try treeRow(ui, rid, tree_row);
                if (got.fold) try st.fold(r.key, !r.open);
                if (got.clicked) action = if (r.depth == 0) .{ .place = r.place } else .{ .folder = .{ .place = r.place, .inside = r.inside } };
                if (try w.contextMenu(ui, rid)) |cm| {
                    var menu = cm;
                    const it: At = .{ .place = r.place, .inside = r.inside };
                    if (try menu.item(.{ .str = .folder_new }, .{ .enabled = p.connected })) action = .{ .folder_new = it };
                    if (try menu.item(.{ .str = .file_rename }, .{ .enabled = p.connected })) action = .{ .folder_rename = it };
                    try menu.separator();
                    if (r.depth == 0) {
                        if (try menu.item(.{ .str = .places_remove }, .{ .tip = .{ .str = .places_remove_tip } })) action = .{ .place_remove = r.place };
                    } else if (try menu.item(.{ .str = .file_trash }, .{ .enabled = p.connected })) action = .{ .folder_trash = it };
                    menu.end();
                }
            }
            if (moved) |to| if (to < st.rows.len) {
                ui.setFocus(treeRowId(id, st.rows[to].key));
                st.reveal_row = to;
            };
            if (try row(ui, Id.from(id, @src(), 0), .{ .icon = paintPlus, .label = .{ .str = .sources_place_add }, .dim = true, .tip = .{ .str = .places_tip } })) action = .place_add;
            if (m.places.len > 0) {
                try ui.open(.none, .{ .width = .fill, .padding = .{ .left = 14, .right = 12, .top = 8 } });
                var only = st.pinned_only;
                const tid = Id.from(id, @src(), 0);
                if (try w.toggle(ui, tid, &only, .{ .str = .folders_pinned_only })) action = .{ .pinned_only = only };
                ui.close();
                try w.tooltip(ui, tid, .{ .str = .folders_pinned_only_tip });
            }
        },
        .dates => {
            if (st.years.len == 0 and st.undated == 0) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .timeline_empty }, .{ .size = t.text_size - 1, .color = t.text_dim }, .{ .left = 14, .right = 12, .bottom = 6 });
            const lit = m.month;
            for (st.years) |y| {
                const open = st.years_toggled.contains(y.year);
                const yid = Id.from(id, @src(), @as(u64, @bitCast(@as(i64, y.year))));
                const r = try w.listRow(ui, yid, .{ .height = 28, .padding = .{ .left = 14, .right = 12 } });
                if (r.clicked) {
                    if (st.years_toggled.contains(y.year)) _ = st.years_toggled.remove(y.year) else try st.years_toggled.put(st.gpa, y.year, {});
                }
                try ui.leaf(.none, .{ .width = .px(14), .height = .fill, .paint = try ui.paintWith(Fold, .{ .open = open, .color = t.text_dim }, paintFold) });
                try ui.text(.none, .{ .data = try ui.print("{d}", .{y.year}) }, .{ .size = t.text_size, .color = t.text });
                try ui.leaf(.none, .{ .width = .fill });
                try ui.text(.none, .{ .data = try number(ui, y.count) }, .{ .size = t.text_size - 1, .color = t.text_dim });
                r.end();
                try w.tooltip(ui, yid, try ui.format(.timeline_year_tip, &.{try ui.print("{d}", .{y.year})}));
                if (!open) continue;
                for (y.months) |mo| {
                    const name = try capitalised(ui, ui.say(days.month(@intCast(@mod(mo.key, 12) + 1))));
                    const moid = Id.from(id, @src(), @as(u64, @bitCast(mo.key)));
                    if (try row(ui, moid, .{ .label = .{ .data = name }, .count = mo.count, .on = lit == mo.key, .indent = 38, .tip = try ui.format(.timeline_month_tip, &.{try ui.print("{s} {d}", .{ name, y.year })}) })) action = .{ .month = mo.key };
                }
            }
            if (st.undated > 0) {
                if (try row(ui, Id.from(id, @src(), 0), .{ .label = .{ .str = .timeline_undated }, .count = st.undated, .indent = 38 })) action = .undated;
            }
        },
        .galleries => {
            for (set.list.items[1..], 1..) |g, i| {
                const gid = Id.from(id, @src(), std.hash.Wyhash.hash(i, g.name));
                if (try row(ui, gid, .{ .icon = paintGallery, .label = .{ .data = g.name }, .count = g.refs.items.len, .on = m.on == .gallery and m.on.gallery == i, .target = m.dragging, .tip = .{ .str = .sources_gallery_tip } })) action = .{ .gallery = i };
                if (in_list and over(ui, gid)) drop.* = .{ .gallery = i };
                if (try w.contextMenu(ui, gid)) |cm| {
                    var menu = cm;
                    if (try menu.item(.{ .str = .sources_gallery_rename }, .{})) action = .{ .gallery_rename = i };
                    if (try menu.item(.{ .str = .sources_gallery_remove }, .{ .tip = .{ .str = .sources_gallery_remove_tip } })) action = .{ .gallery_remove = i };
                    menu.end();
                }
            }
            for (m.smart, 0..) |name, i| {
                const sid = Id.from(id, @src(), std.hash.Wyhash.hash(i, name));
                if (try row(ui, sid, .{ .icon = filterbar.paintFunnel, .label = .{ .data = name }, .on = m.on == .smart and m.on.smart == i, .tip = .{ .str = .sources_smart_tip } })) action = .{ .smart = i };
                if (try w.contextMenu(ui, sid)) |cm| {
                    var menu = cm;
                    if (try menu.item(.{ .str = .sources_smart_remove }, .{})) action = .{ .smart_remove = i };
                    menu.end();
                }
            }
            if (try row(ui, Id.from(id, @src(), 0), .{ .icon = paintPlus, .label = .{ .str = .sources_gallery_new }, .dim = true })) action = .gallery_new;
            try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = if (set.list.items.len > 1) .sources_drag_hint else .sources_none }, .{ .size = t.text_size - 1, .color = t.text_dim }, .{ .left = 14, .right = 12, .top = 6 });
        },
    }
    try sc.end();
    if (shown == .folders) if (st.reveal_row) |at| {
        st.reveal_row = null;
        const top = 4 + @as(f32, @floatFromInt(at)) * tree_row_height;
        try w.scrollReveal(ui, id, top, top + tree_row_height);
    };
    return action;
}

const tree_row_height = 28;
const edge_step_ns = 120 * std.time.ns_per_ms;

fn treeRowId(id: Id, key: []const u8) Id {
    return Id.from(id, @src(), std.hash.Wyhash.hash(0, key));
}

const TreeOptions = struct {
    row: TreeRow,
    name: []const u8,
    count: usize,
    connected: bool,
    reading: ?[2]usize,
    on: bool,
    /// Photos dragged would go in it.
    target: bool = false,
    tip: Ui.Label,
};

/// A row of the Folders tree: a chevron when folders are inside it (a click on it opens or
/// closes, the rest of the row shows the folder), the icon (a disk for a place, its pin
/// after the name), the name, the count.
fn treeRow(ui: *Ui, id: Id, o: TreeOptions) Ui.Error!struct { clicked: bool, fold: bool } {
    const t = &ui.theme;
    const r = o.row;
    const cid = Id.from(id, @src(), 0);
    const fold = r.nested and ui.interaction(cid).clicks > 0;
    const indent = 6 + @as(f32, @floatFromInt(r.depth)) * 16;
    const lr = try w.listRow(ui, id, .{ .selected = o.on or o.target, .height = tree_row_height, .padding = .{ .left = indent, .right = 12 } });
    if (o.on or o.target) try ui.leaf(.none, .{ .width = .px(3), .height = .px(tree_row_height), .fill = t.accent, .float = .{ .within = true, .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start } } });
    const ink = if (o.connected) t.text else t.text_dim;
    if (r.nested) {
        const live = ui.interaction(cid).hovered;
        try ui.leaf(cid, .{ .width = .px(16), .height = .px(20), .hit = true, .radius = t.radius_sm, .fill = if (live) t.control_hover else 0, .paint = try ui.paintWith(Fold, .{ .open = r.open, .color = if (live) t.text else t.text_dim }, paintFold) });
    } else try ui.leaf(.none, .{ .width = .px(16), .height = .px(20) });
    const icon: w.IconPaintFn = if (r.depth > 0) paintFolder else if (o.connected) paintDisk else paintDiskOff;
    try ui.leaf(.none, .{ .width = .px(18), .height = .px(18), .paint = try ui.paintWith(Icon, .{ .paint = icon, .color = if (o.on) t.accent else t.text_dim }, paintIcon) });
    try ui.textIn(.none, .{ .data = o.name }, .{ .size = t.text_size, .weight = if (o.on) .semibold else .regular, .color = ink }, .{ .clip = true });
    if (r.depth == 0) try w.iconMark(ui, w.paintPin, t.text_dim, .{ .width = 14, .height = 18 });
    if (r.depth == 0) {
        if (!o.connected) {
            try ui.text(.none, .{ .str = .places_not_connected }, .{ .size = t.small_size, .color = t.text_dim });
        } else if (o.reading) |rd| {
            try ui.text(.none, try ui.format(.places_reading, &.{ try ui.print("{d}", .{rd[0]}), try ui.print("{d}", .{rd[1]}) }), .{ .size = t.small_size, .color = t.text_dim });
        }
    }
    try ui.leaf(.none, .{ .width = .fill });
    if (o.count > 0) try ui.text(.none, .{ .data = try number(ui, o.count) }, .{ .size = t.text_size - 1, .color = t.text_dim });
    lr.end();
    if (r.nested) try w.tooltip(ui, cid, .{ .str = if (r.open) .folders_close_tip else .folders_open_tip });
    try w.tooltip(ui, id, o.tip);
    return .{ .clicked = lr.clicked and !fold, .fold = fold };
}

/// The pointer is over `id`'s box (held elsewhere: a drag).
fn over(ui: *Ui, id: Id) bool {
    const r = ui.interaction(id).rect orelse return false;
    const p = ui.pointerPos() orelse return false;
    return r.contains(p);
}

const Row = struct {
    icon: ?w.IconPaintFn = null,
    label: Ui.Label,
    note: ?Ui.Label = null,
    count: ?usize = null,
    on: bool = false,
    dim: bool = false,
    indent: f32 = 14,
    /// Photos dragged may drop here: outlined while the pointer is over it.
    target: bool = false,
    tip: ?Ui.Label = null,
};

/// One row: the icon, the name (and a note after it), the count at the right; lit when `on`.
fn row(ui: *Ui, id: Id, o: Row) Ui.Error!bool {
    const t = &ui.theme;
    const lit = o.target and over(ui, id);
    const r = try w.listRow(ui, id, .{ .selected = o.on or lit, .height = 28, .padding = .{ .left = o.indent, .right = 12 } });
    // The accent bar at the left of the one shown.
    if (o.on or lit) try ui.leaf(.none, .{ .width = .px(3), .height = .px(28), .fill = t.accent, .float = .{ .within = true, .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start } } });
    const ink = if (o.dim) t.text_dim else t.text;
    if (o.icon) |paint| try ui.leaf(.none, .{ .width = .px(18), .height = .px(18), .paint = try ui.paintWith(Icon, .{ .paint = paint, .color = if (o.on) t.accent else t.text_dim }, paintIcon) });
    try ui.textIn(.none, o.label, .{ .size = t.text_size, .weight = if (o.on) .semibold else .regular, .color = ink }, .{ .clip = true });
    if (o.note) |n| try ui.text(.none, n, .{ .size = t.small_size, .color = t.text_dim });
    try ui.leaf(.none, .{ .width = .fill });
    if (o.count) |c| try ui.text(.none, .{ .data = try number(ui, c) }, .{ .size = t.text_size - 1, .color = t.text_dim });
    r.end();
    if (o.tip) |tip| try w.tooltip(ui, id, tip);
    return r.clicked;
}

fn number(ui: *Ui, n: usize) Ui.Error![]const u8 {
    return ui.print("{d}", .{n});
}

fn capitalised(ui: *Ui, s: []const u8) Ui.Error![]const u8 {
    if (s.len == 0) return s;
    const out = try ui.arena().dupe(u8, s);
    out[0] = std.ascii.toUpper(out[0]);
    return out;
}

/// The sheet naming a new gallery or one renamed: the name typed when accepted.
pub fn nameSheet(ui: *Ui, st: *State, area: Rect) Ui.Error!?[]const u8 {
    const n = if (st.naming) |*x| x else return null;
    var shown = true;
    var named: ?[]const u8 = null;
    const id = ui.id(@src());
    const title: Str = if (n.rename != null) .sources_rename_title else .sources_new_title;
    if (try w.sheet(ui, id, &shown, .{ .str = title }, .{ .area = area, .width = 440 })) |sh| {
        const t = &ui.theme;
        const escape = if (ui.peekKey()) |k| k.key == .escape and k.action == .press else false;
        const fid = Id.from(id, @src(), 0);
        if (n.focus) {
            ui.setFocus(fid);
            n.focus = false;
        }
        const done = try w.textField(ui, fid, &n.edit, .{ .accept = anyChar });
        if (n.problem) |p| try ui.text(.none, .{ .str = p }, .{ .size = t.text_size, .color = t.text });
        try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
        try ui.leaf(.none, .{ .width = .fill });
        const cancel = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .filters_save_cancel }, .{});
        const go = try w.button(ui, Id.from(id, @src(), 0), .{ .str = if (n.rename != null) .sources_rename_do else .sources_new_do }, .{ .kind = .primary });
        ui.close();
        sh.end();
        if (go or (done orelse false)) {
            named = try ui.arena().dupe(u8, n.edit.slice());
        } else if (cancel or escape) {
            shown = false;
        } else if (done != null) n.focus = true;
    }
    if (!shown) st.naming = null;
    return named;
}

fn anyChar(c: u21) ?u21 {
    return if (c < 0x20 or c == 0x7f) null else c;
}

// --- Icons, 16 px.

const Icon = struct { paint: w.IconPaintFn, color: u32 };

fn paintIcon(v: *const Icon, p: *Painter, a: Rect) Allocator.Error!void {
    try v.paint(p, a, v.color);
}

const Fold = struct { open: bool, color: u32 };

fn paintFold(v: *const Fold, p: *Painter, a: Rect) Allocator.Error!void {
    if (v.open) try w.paintChevronDown(p, a, v.color) else try w.paintChevronRight(p, a, v.color);
}

fn origin(a: Rect) [2]f32 {
    return .{ @round(a.x + (a.w - 16) / 2), @round(a.y + (a.h - 16) / 2) };
}

/// Two frames, a hill in the front one: all photos.
pub fn paintPhotos(p: *Painter, a: Rect, c: u32) Allocator.Error!void {
    const o = origin(a);
    const x = o[0];
    const y = o[1];
    try p.rect(.{ .x = x + 1.5, .y = y + 4, .w = 11, .h = 9.5 }, c, 1.2, 1.2);
    try p.line(.{ .x = x + 4.5, .y = y + 1.8 }, .{ .x = x + 14.5, .y = y + 1.8 }, 1.2, c);
    try p.line(.{ .x = x + 14.5, .y = y + 1.8 }, .{ .x = x + 14.5, .y = y + 10.5 }, 1.2, c);
    try p.line(.{ .x = x + 2.5, .y = y + 12 }, .{ .x = x + 6, .y = y + 8.5 }, 1.2, c);
    try p.line(.{ .x = x + 6, .y = y + 8.5 }, .{ .x = x + 8.5, .y = y + 11 }, 1.2, c);
    try p.line(.{ .x = x + 8.5, .y = y + 11 }, .{ .x = x + 10, .y = y + 9.5 }, 1.2, c);
    try p.line(.{ .x = x + 10, .y = y + 9.5 }, .{ .x = x + 12, .y = y + 11.5 }, 1.2, c);
}

/// A ribbon: the marked photos (outlined).
pub fn paintBookmark(p: *Painter, a: Rect, c: u32) Allocator.Error!void {
    try ribbon(p, a, c, false);
}

/// A ribbon filled: a photo marked.
pub fn paintBookmarked(p: *Painter, a: Rect, c: u32) Allocator.Error!void {
    try ribbon(p, a, c, true);
}

fn ribbon(p: *Painter, a: Rect, c: u32, filled: bool) Allocator.Error!void {
    const o = origin(a);
    const x = o[0];
    const y = o[1];
    if (filled) {
        try p.rect(.{ .x = x + 4, .y = y + 1.5, .w = 8, .h = 9.5 }, c, 0.5, 0);
        // The notch: two halves narrowing to the middle.
        var k: f32 = 0;
        while (k < 3.2) : (k += 0.5) {
            try p.line(.{ .x = x + 4 + k * 1.25, .y = y + 11 + k }, .{ .x = x + 12 - k * 1.25, .y = y + 11 + k }, 0.7, c);
        }
        try p.line(.{ .x = x + 4.3, .y = y + 11 }, .{ .x = x + 4.3, .y = y + 14.5 }, 0.8, c);
        try p.line(.{ .x = x + 11.7, .y = y + 11 }, .{ .x = x + 11.7, .y = y + 14.5 }, 0.8, c);
    }
    try p.line(.{ .x = x + 4, .y = y + 1.5 }, .{ .x = x + 12, .y = y + 1.5 }, 1.3, c);
    try p.line(.{ .x = x + 4, .y = y + 1.5 }, .{ .x = x + 4, .y = y + 14.5 }, 1.3, c);
    try p.line(.{ .x = x + 12, .y = y + 1.5 }, .{ .x = x + 12, .y = y + 14.5 }, 1.3, c);
    try p.line(.{ .x = x + 4, .y = y + 14.5 }, .{ .x = x + 8, .y = y + 11.3 }, 1.3, c);
    try p.line(.{ .x = x + 12, .y = y + 14.5 }, .{ .x = x + 8, .y = y + 11.3 }, 1.3, c);
}

/// A framed picture with a sun and a hill: a gallery.
pub fn paintGallery(p: *Painter, a: Rect, c: u32) Allocator.Error!void {
    const o = origin(a);
    const x = o[0];
    const y = o[1];
    try p.rect(.{ .x = x + 1.5, .y = y + 2.5, .w = 13, .h = 11 }, c, 1.5, 1.2);
    try p.rect(.{ .x = x + 4.2, .y = y + 4.7, .w = 2.6, .h = 2.6 }, c, 1.3, 1.1);
    try p.line(.{ .x = x + 2, .y = y + 12 }, .{ .x = x + 6, .y = y + 8.5 }, 1.2, c);
    try p.line(.{ .x = x + 6, .y = y + 8.5 }, .{ .x = x + 9, .y = y + 11 }, 1.2, c);
    try p.line(.{ .x = x + 9, .y = y + 11 }, .{ .x = x + 11, .y = y + 9.3 }, 1.2, c);
    try p.line(.{ .x = x + 11, .y = y + 9.3 }, .{ .x = x + 14, .y = y + 12 }, 1.2, c);
}

/// A folder: one inside a place.
pub fn paintFolder(p: *Painter, a: Rect, c: u32) Allocator.Error!void {
    const o = origin(a);
    const x = o[0];
    const y = o[1];
    try p.line(.{ .x = x + 1.5, .y = y + 3 }, .{ .x = x + 6, .y = y + 3 }, 1.2, c);
    try p.line(.{ .x = x + 6, .y = y + 3 }, .{ .x = x + 7.5, .y = y + 4.8 }, 1.2, c);
    try p.rect(.{ .x = x + 1.5, .y = y + 4.8, .w = 13, .h = 8.7 }, c, 1.5, 1.2);
}

/// A drive: a place on a disk connected.
pub fn paintDisk(p: *Painter, a: Rect, c: u32) Allocator.Error!void {
    const o = origin(a);
    try p.rect(.{ .x = o[0] + 1.5, .y = o[1] + 4, .w = 13, .h = 8 }, c, 1.5, 1.2);
    try p.line(.{ .x = o[0] + 4, .y = o[1] + 8 }, .{ .x = o[0] + 8, .y = o[1] + 8 }, 1.2, c);
    try p.rect(.{ .x = o[0] + 10.7, .y = o[1] + 7.2, .w = 1.6, .h = 1.6 }, c, 0.8, 0);
}

/// A drive drawn in dashes: a place whose disk is not connected.
pub fn paintDiskOff(p: *Painter, a: Rect, c: u32) Allocator.Error!void {
    const o = origin(a);
    const x = o[0] + 1.5;
    const y = o[1] + 4;
    var k: f32 = 0;
    while (k < 13) : (k += 3.4) {
        const e = @min(k + 2, 13);
        try p.line(.{ .x = x + k, .y = y }, .{ .x = x + e, .y = y }, 1.2, c);
        try p.line(.{ .x = x + k, .y = y + 8 }, .{ .x = x + e, .y = y + 8 }, 1.2, c);
    }
    try p.line(.{ .x = x, .y = y + 2 }, .{ .x = x, .y = y + 6 }, 1.2, c);
    try p.line(.{ .x = x + 13, .y = y + 2 }, .{ .x = x + 13, .y = y + 6 }, 1.2, c);
    try p.line(.{ .x = x + 2.5, .y = y + 4 }, .{ .x = x + 6.5, .y = y + 4 }, 1.2, c);
}

pub fn paintPlus(p: *Painter, a: Rect, c: u32) Allocator.Error!void {
    const cx = @round(a.x + a.w / 2);
    const cy = @round(a.y + a.h / 2);
    try p.line(.{ .x = cx - 5, .y = cy }, .{ .x = cx + 5, .y = cy }, 1.4, c);
    try p.line(.{ .x = cx, .y = cy - 5 }, .{ .x = cx, .y = cy + 5 }, 1.4, c);
}

test {
    _ = @import("tests/sources_test.zig");
}
