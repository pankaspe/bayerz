//! The Library's sidebar as one list of where photos come from, its control centre: LIBRARY
//! (all photos, the marked ones), BY DATE (years and their months), PLACES, GALLERIES (made by
//! hand, and the saved filters). Each row an icon, a name and a count; the one shown lit by an
//! accent bar. Every section folds. Photos dragged from the grid drop on a gallery's row.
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
const timeline = library.timeline;
const Index = library.Index;
const days = @import("days.zig");
const filterbar = @import("filterbar.zig");

pub const Section = enum { library, dates, places, galleries };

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
    folded: std.EnumSet(Section) = .empty,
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

    pub fn init(gpa: Allocator, io: std.Io, data_dir: ?[]const u8) Allocator.Error!State {
        var st: State = .{ .gpa = gpa, .set = undefined, .arena = .init(gpa), .marked_arena = .init(gpa) };
        errdefer st.arena.deinit();
        errdefer st.marked_arena.deinit();
        if (data_dir) |d| {
            st.set = try galleries.load(gpa, io, d);
            errdefer st.set.deinit(gpa);
            st.dir = try gpa.dupe(u8, d);
        } else st.set = try .init(gpa);
        return st;
    }

    pub fn deinit(st: *State) void {
        st.set.deinit(st.gpa);
        if (st.dir) |d| st.gpa.free(d);
        st.years_toggled.deinit(st.gpa);
        st.arena.deinit();
        st.marked_paths.deinit(st.gpa);
        st.marked_arena.deinit();
        st.* = undefined;
    }

    /// Written when changed.
    pub fn store(st: *State, io: std.Io) void {
        if (!st.unsaved) return;
        st.unsaved = false;
        const dir = st.dir orelse return;
        galleries.save(st.gpa, io, dir, &st.set) catch |err| std.log.warn("library: galleries not written ({t})", .{err});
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
        for (x.photos.items) |p| {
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
};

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
    place_add,
    place_remove: u16,
    gallery: usize,
    gallery_new,
    gallery_rename: usize,
    gallery_remove: usize,
    smart: usize,
    smart_remove: usize,
};

/// The list; `drop` set to the gallery (0: the marked photos) under the pointer while photos
/// are dragged.
pub fn list(ui: *Ui, id: Id, st: *State, m: Model, drop: *?usize) Ui.Error!Action {
    const t = &ui.theme;
    var action: Action = .none;
    drop.* = null;
    const sc = try w.scroll(ui, id, .{ .padding = .{ .top = 6, .bottom = 12 } });
    const set = &st.set;

    if (try heading(ui, Id.from(id, @src(), 0), st, .library, .{ .str = .sources_library }, null)) {}
    if (!st.folded.contains(.library)) {
        if (try row(ui, Id.from(id, @src(), 0), .{ .icon = paintPhotos, .label = .{ .str = .timeline_all }, .count = m.all, .on = m.on == .all, .tip = .{ .str = .sources_all_tip } })) action = .all;
        const mid = Id.from(id, @src(), 0);
        if (try row(ui, mid, .{ .icon = paintBookmark, .label = .{ .str = .sources_marked }, .count = set.list.items[0].refs.items.len, .on = m.on == .marked, .target = m.dragging, .tip = .{ .str = .sources_marked_tip } })) action = .marked;
        if (m.dragging and over(ui, mid)) drop.* = 0;
    }

    if (st.years.len > 0 or st.undated > 0) {
        _ = try heading(ui, Id.from(id, @src(), 0), st, .dates, .{ .str = .timeline_title }, null);
        if (!st.folded.contains(.dates)) {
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
                    const mid = Id.from(id, @src(), @as(u64, @bitCast(mo.key)));
                    if (try row(ui, mid, .{ .label = .{ .data = name }, .count = mo.count, .on = lit == mo.key, .indent = 38, .tip = try ui.format(.timeline_month_tip, &.{try ui.print("{s} {d}", .{ name, y.year })}) })) action = .{ .month = mo.key };
                }
            }
            if (st.undated > 0) {
                if (try row(ui, Id.from(id, @src(), 0), .{ .label = .{ .str = .timeline_undated }, .count = st.undated, .indent = 38 })) action = .undated;
            }
        }
    }

    if (try heading(ui, Id.from(id, @src(), 0), st, .places, .{ .str = .places_title }, .{ .str = .sources_place_add })) action = .place_add;
    if (!st.folded.contains(.places)) {
        if (m.places.len == 0) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .places_none }, .{ .size = t.text_size - 1, .color = t.text_dim }, .{ .left = 14, .right = 12, .bottom = 6 });
        for (m.places, 0..) |p, i| {
            const k: u16 = @intCast(i);
            const pid = Id.from(id, @src(), std.hash.Wyhash.hash(k, p.root));
            const note: ?Ui.Label = if (!p.connected)
                .{ .str = .places_not_connected }
            else if (p.reading) |rd|
                try ui.format(.places_reading, &.{ try ui.print("{d}", .{rd[0]}), try ui.print("{d}", .{rd[1]}) })
            else
                null;
            if (try row(ui, pid, .{ .icon = if (p.connected) paintDisk else paintDiskOff, .label = .{ .data = p.name }, .note = note, .count = p.count, .on = m.on == .place and m.on.place == k, .dim = !p.connected, .tip = .{ .data = p.root } })) action = .{ .place = k };
            if (try w.contextMenu(ui, pid)) |cm| {
                var menu = cm;
                if (try menu.item(.{ .str = .places_remove }, .{})) action = .{ .place_remove = k };
                menu.end();
            }
        }
    }

    if (try heading(ui, Id.from(id, @src(), 0), st, .galleries, .{ .str = .sources_galleries }, .{ .str = .sources_gallery_new })) action = .gallery_new;
    if (!st.folded.contains(.galleries)) {
        for (set.list.items[1..], 1..) |g, i| {
            const gid = Id.from(id, @src(), std.hash.Wyhash.hash(i, g.name));
            if (try row(ui, gid, .{ .icon = paintGallery, .label = .{ .data = g.name }, .count = g.refs.items.len, .on = m.on == .gallery and m.on.gallery == i, .target = m.dragging, .tip = .{ .str = .sources_gallery_tip } })) action = .{ .gallery = i };
            if (m.dragging and over(ui, gid)) drop.* = i;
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
        try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = if (set.list.items.len > 1) .sources_drag_hint else .sources_none }, .{ .size = t.text_size - 1, .color = t.text_dim }, .{ .left = 14, .right = 12, .top = 6 });
    }
    try sc.end();
    return action;
}

/// The pointer is over `id`'s box (held elsewhere: a drag).
fn over(ui: *Ui, id: Id) bool {
    const r = ui.interaction(id).rect orelse return false;
    const p = ui.pointerPos() orelse return false;
    return r.contains(p);
}

/// A section's heading: a fold, its name in small capitals, and a + at the right when it adds
/// something (true when clicked).
fn heading(ui: *Ui, id: Id, st: *State, s: Section, label: Ui.Label, add: ?Ui.Label) Ui.Error!bool {
    const t = &ui.theme;
    const open = !st.folded.contains(s);
    try ui.open(.none, .{ .width = .fill, .direction = .row, .align_y = .center, .padding = .{ .top = 8, .right = 8 } });
    defer ui.close();
    const r = try w.listRow(ui, id, .{ .height = 26, .padding = .{ .left = 10, .right = 6 } });
    if (r.clicked) st.folded.toggle(s);
    try ui.leaf(.none, .{ .width = .px(14), .height = .fill, .paint = try ui.paintWith(Fold, .{ .open = open, .color = t.text_dim }, paintFold) });
    try ui.text(.none, .{ .data = try upper(ui, try ui.resolve(label)) }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim });
    r.end();
    try w.tooltip(ui, id, .{ .str = if (open) .sources_fold else .sources_unfold });
    const a = add orelse return false;
    return w.iconButton(ui, Id.from(id, @src(), 0), paintPlus, .{ .tip = a });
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
    if (o.on or lit) try ui.leaf(.none, .{ .width = .px(3), .height = .px(28), .fill = t.accent, .float = .{ .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start } } });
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

fn upper(ui: *Ui, s: []const u8) Ui.Error![]const u8 {
    // Letters of the basic alphabet raised; others (accented) left as they are.
    const out = try ui.arena().dupe(u8, s);
    for (out) |*c| c.* = std.ascii.toUpper(c.*);
    return out;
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
