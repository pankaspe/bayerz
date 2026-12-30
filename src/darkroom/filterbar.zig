//! The Library's filter bar, over the photos: values on a small background with their counts as
//! small superscripts (the ones chosen with a tick, bold, underlined in the accent; those that
//! would show nothing faded), in groups headed by small capitals: stars (five to click, exactly
//! that many or with "and more"), rejected, edited; the camera's modes; cameras, lenses, days;
//! ISO speeds (several at once); focal lengths as a histogram with two handles; tags; the filters
//! saved under a name with Save and Clear; and, in the header, a line to type in (`search`).
//! Each count says how many photos a click would show, the other groups as they are.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const w = bz_ui.widgets;
const tags = @import("bz_core").tags;
const library = @import("bz_library");
const filter = library.filter;
const saved = library.saved;
const days = @import("days.zig");
const grid = @import("grid.zig");
const shot = @import("shot.zig");
const Rating = @import("bz_edit").Sidecar.Rating;

/// The bar's state, kept by the window.
pub const State = struct {
    gpa: Allocator,
    filter: filter.Filter = .{},
    /// What is typed, as the field holds it.
    search: w.Edit = .{ .limit = 255 },
    /// The search line takes the keys at the next frame (Ctrl+F).
    focus_search: bool = false,
    saved: saved.List = .{},
    /// Bayerz's data folder, where saved filters are kept (owned); null: not kept.
    dir: ?[]const u8 = null,
    /// What each choice would show, made by the window (`made`), its lists in `arena`.
    counts: filter.Counts = .{},
    arena: std.heap.ArenaAllocator,
    /// What `counts` were made from (`made`); 0: never.
    key: u64 = 0,
    /// The photos shown can be filtered (a place's folder, or the timeline).
    available: bool = true,
    /// A name being typed to save the filter under.
    naming: ?Naming = null,

    /// The saved filters' file as last read or written here (owned).
    base: []u8 = &.{},
    /// The file is there and cannot be read: never written over.
    refused: bool = false,

    pub const Naming = struct {
        edit: w.Edit = .{ .limit = saved.max_name },
        focus: bool = true,
        problem: ?Str = null,
    };

    pub fn init(gpa: Allocator, io: std.Io, dir: ?[]const u8) Allocator.Error!State {
        var st: State = .{ .gpa = gpa, .arena = .init(gpa) };
        errdefer st.deinit();
        if (dir) |d| {
            st.dir = try gpa.dupe(u8, d);
            if (try saved.read(gpa, io, d)) |bytes| {
                st.base = bytes;
                st.saved = try saved.parse(gpa, bytes);
            } else st.refused = true;
        }
        return st;
    }

    pub fn deinit(st: *State) void {
        st.filter.deinit(st.gpa);
        st.saved.deinit(st.gpa);
        st.gpa.free(st.base);
        if (st.dir) |d| st.gpa.free(d);
        st.arena.deinit();
        st.* = undefined;
    }

    /// The filter as a line (in `a`).
    pub fn line(st: *const State, a: Allocator) Allocator.Error![]const u8 {
        var out: std.Io.Writer.Allocating = .init(a);
        filter.write(&st.filter, &out.writer) catch return error.OutOfMemory;
        return out.written();
    }

    /// A number that changes with the filter.
    pub fn hash(st: *const State) u64 {
        var buf: [16 << 10]u8 = undefined;
        var fw: std.Io.Writer = .fixed(&buf);
        filter.write(&st.filter, &fw) catch {};
        return std.hash.Wyhash.hash(1, fw.buffered());
    }

    /// Every choice let go, the typed line emptied.
    pub fn clear(st: *State) void {
        st.filter.clear(st.gpa);
        st.search.set("");
    }

    /// The saved filter `i` made the filter.
    pub fn use(st: *State, i: usize) Allocator.Error!void {
        if (i >= st.saved.items.items.len) return;
        const f = try filter.read(st.gpa, st.saved.items.items[i].line);
        st.filter.deinit(st.gpa);
        st.filter = f;
        st.search.set(f.text.items);
    }

    /// The saved filter `i` whose line is the filter's now.
    pub fn isUsed(st: *const State, a: Allocator, i: usize) Allocator.Error!bool {
        if (i >= st.saved.items.items.len) return false;
        var f = try filter.read(a, st.saved.items.items[i].line);
        defer f.deinit(a);
        return f.eql(&st.filter);
    }

    /// The filter kept as `name`; false (with why in `naming`) when it cannot be.
    pub fn saveAs(st: *State, io: std.Io, name: []const u8) Allocator.Error!bool {
        const trimmed = std.mem.trim(u8, name, " ");
        var arena: std.heap.ArenaAllocator = .init(st.gpa);
        defer arena.deinit();
        if (!saved.validName(trimmed)) return st.refuse(.filters_save_invalid);
        if (st.saved.find(trimmed) == null and st.saved.items.items.len >= saved.max_saved) return st.refuse(.filters_save_full);
        if (!try st.saved.put(st.gpa, trimmed, try st.line(arena.allocator()))) return st.refuse(.filters_save_invalid);
        st.store(io);
        return true;
    }

    pub fn remove(st: *State, io: std.Io, i: usize) void {
        st.saved.remove(st.gpa, i);
        st.store(io);
    }

    fn refuse(st: *State, why: Str) bool {
        if (st.naming) |*n| n.problem = why;
        return false;
    }

    fn store(st: *State, io: std.Io) void {
        const dir = st.dir orelse return;
        st.write(io, dir) catch |err| std.log.warn("library: saved filters not written ({t})", .{err});
    }

    fn write(st: *State, io: std.Io, dir: []const u8) !void {
        if (st.refused) return error.Unreadable;
        const there = try saved.read(st.gpa, io, dir) orelse return error.Unreadable;
        defer st.gpa.free(there);
        if (there.len > 0 and !std.mem.eql(u8, there, st.base)) {
            var was = try saved.parse(st.gpa, st.base);
            defer was.deinit(st.gpa);
            var now = try saved.parse(st.gpa, there);
            defer now.deinit(st.gpa);
            try saved.merge(&st.saved, st.gpa, &was, &now);
        }
        try saved.save(st.gpa, io, dir, &st.saved);
        const kept = try saved.read(st.gpa, io, dir) orelse return;
        st.gpa.free(st.base);
        st.base = kept;
    }
};

pub const Options = struct {
    io: std.Io,
    /// Today, to name days (`days.today`).
    today: i64,
};

/// Group headings' width.
const label_width = 88;
/// Cameras and lenses shown before the rest go into a menu.
const max_texts = 5;
/// Tags shown before the rest go into a menu.
const max_tags = 8;
/// Days shown before the rest go into a menu.
const max_days = 5;
/// ISO speeds shown before the rest go into a menu.
const max_isos = 10;

/// The bar, under the Library's header. The filter changes in place; true when it did.
/// Secondary words on the bar's panel: its dim grey where that reads, else the text's.
pub fn dim(t: *const Ui.Theme) u32 {
    return t.readable(t.text_dim, t.panel);
}

/// A value's words: plain text, dim when it would show nothing (its background `chipFill`
/// faded too); a chosen one has its tick, bold and the accent line besides.
pub fn chipInk(t: *const Ui.Theme, none: bool) u32 {
    return if (none) t.text_dim else t.text;
}

pub fn chipFill(t: *const Ui.Theme, none: bool) u32 {
    return if (none) (t.control & 0xffffff) | 0x80 << 24 else t.control;
}

pub fn bar(ui: *Ui, st: *State, o: Options) !bool {
    const t = &ui.theme;
    const before = st.hash();
    try ui.open(.none, .{ .width = .fill, .direction = .column, .fill = t.panel, .padding = .{ .left = 16, .right = 16, .top = 4, .bottom = 8 }, .gap = 4 });
    defer ui.close();
    if (!st.available) {
        try row(ui);
        try ui.text(.none, .{ .str = .filters_not_here }, .{ .size = t.text_size, .color = dim(t) });
        ui.close();
        return false;
    }
    const f = &st.filter;
    const c = &st.counts;

    // What the files are, when they are not all alike.
    if (c.given.count() > 1 or f.kinds.count() > 0) {
        try row(ui);
        try heading(ui, .filters_type);
        if (try chip(ui, ui.id(@src()), .{ .str = .filters_type_all }, c.any_kind, f.kinds.count() == 0)) f.kinds = .empty;
        try divider(ui);
        for ([_]Ui.Label{ .{ .data = "RAW" }, .{ .data = "JPG" }, .{ .str = .filters_type_other } }, std.enums.values(filter.Kind), 0..) |label, k, i| {
            const on = f.kinds.contains(k);
            if (!c.given.contains(k) and !on) continue;
            if (try chip(ui, Id.from(ui.id(@src()), @src(), i), label, c.kinds.get(k), on)) f.kinds.toggle(k);
        }
        ui.close();
    }

    // Stars, rejected, edited.
    try row(ui);
    try heading(ui, .filters_stars);
    if (try chip(ui, ui.id(@src()), .{ .str = .filters_any }, c.stars[0], f.stars == 0)) f.stars = 0;
    try starPicks(ui, ui.id(@src()), f, c);
    const more = ui.id(@src());
    if (try chip(ui, more, .{ .str = .filters_stars_more }, null, f.stars_more)) f.stars_more = !f.stars_more;
    try w.tooltip(ui, more, .{ .str = .filters_stars_more_tip });
    try divider(ui);
    if (try chip(ui, ui.id(@src()), .{ .str = .filters_not_rejected }, c.not_rejected, f.rejected == .no)) f.rejected = if (f.rejected == .no) .any else .no;
    if (try chip(ui, ui.id(@src()), .{ .str = .filters_rejected }, c.rejected, f.rejected == .yes)) f.rejected = if (f.rejected == .yes) .any else .yes;
    try divider(ui);
    if (try chip(ui, ui.id(@src()), .{ .str = .filters_edited }, c.edited, f.edited == .yes)) f.edited = if (f.edited == .yes) .any else .yes;
    if (try chip(ui, ui.id(@src()), .{ .str = .filters_not_edited }, c.not_edited, f.edited == .no)) f.edited = if (f.edited == .no) .any else .no;
    ui.close();

    // The camera's modes.
    try row(ui);
    try heading(ui, .filters_mode);
    const mode_words = [_]struct { filter.Mode, Str }{
        .{ .single, .filters_mode_single }, .{ .high_res, .filters_mode_high_res },       .{ .live_nd, .filters_mode_live_nd },
        .{ .hdr, .filters_mode_hdr },       .{ .focus_stack, .filters_mode_focus_stack }, .{ .bracket, .filters_mode_bracket },
        .{ .burst, .filters_mode_burst },   .{ .other, .filters_mode_other },
    };
    for (mode_words, 0..) |m, k| {
        const n = c.modes.get(m[0]);
        const on = f.modes.contains(m[0]);
        // The rare ones only when there are some.
        if (m[0] == .other and n == 0 and !on) continue;
        if (try chip(ui, Id.from(ui.id(@src()), @src(), k), .{ .str = m[1] }, n, on)) {
            if (on) f.modes.remove(m[0]) else f.modes.insert(m[0]);
        }
    }
    ui.close();

    // Cameras and lenses.
    try row(ui);
    try heading(ui, .filters_camera);
    try texts(ui, ui.id(@src()), c.cameras, &f.cameras, st.gpa, max_texts);
    try ui.leaf(.none, .{ .width = .px(12) });
    try heading(ui, .filters_lens);
    try texts(ui, ui.id(@src()), c.lenses, &f.lenses, st.gpa, max_texts);
    ui.close();

    // Days.
    try row(ui);
    try heading(ui, .filters_day);
    try dayChips(ui, ui.id(@src()), st, o);
    ui.close();

    // ISO speeds.
    try row(ui);
    try heading(ui, .filters_iso);
    try isoChips(ui, ui.id(@src()), st);
    ui.close();

    // Focal lengths.
    try ui.open(.none, .{ .width = .fill, .direction = .row, .gap = 4 });
    try ui.open(.none, .{ .height = .px(28), .align_y = .center });
    try heading(ui, .filters_focal);
    ui.close();
    try focalBars(ui, ui.id(@src()), &f.focal, c.focals, c.shown);
    ui.close();

    // Tags, once a photo has one.
    if (c.given_tags or f.narrows(.tag)) {
        try row(ui);
        try heading(ui, .filters_tags);
        const was = f.tags.items.items.len;
        try texts(ui, ui.id(@src()), c.tags, &f.tags, st.gpa, max_tags);
        // Photos with a tag picked, or those without any: not both.
        if (f.tags.items.items.len > was) f.tagged = .any;
        try divider(ui);
        if (try chip(ui, ui.id(@src()), .{ .str = .filters_untagged }, c.untagged, f.tagged == .no)) {
            f.tagged = if (f.tagged == .no) .any else .no;
            if (f.tagged == .no) f.tags.clear(st.gpa);
        }
        ui.close();
    }

    // The filters saved; Save and Clear.
    try row(ui);
    try heading(ui, .filters_saved);
    try savedChips(ui, st, o.io);
    try ui.leaf(.none, .{ .width = .fill });
    try saveButton(ui, st);
    const clear = ui.id(@src());
    if (try w.button(ui, clear, .{ .str = .filters_clear }, .{ .enabled = !f.empty() })) st.clear();
    try w.tooltip(ui, clear, .{ .str = .filters_clear_tip });
    ui.close();

    return st.hash() != before;
}

fn row(ui: *Ui) !void {
    try ui.open(.none, .{ .width = .fill, .height = .px(30), .direction = .row, .align_y = .center, .gap = 6, .clip = true });
}

fn heading(ui: *Ui, s: Str) !void {
    const t = &ui.theme;
    try ui.textIn(.none, .{ .str = s }, .{ .size = t.small_size - 1, .weight = .semibold, .color = dim(t) }, .{ .width = .px(label_width) });
}

fn divider(ui: *Ui) !void {
    try ui.leaf(.none, .{ .width = .px(1), .height = .px(14), .fill = ui.theme.divider });
}

/// A choice on a small background: its words, its count as a small superscript; when on, a
/// tick, bold and underlined in the accent (never by colour alone); faded when it would show
/// nothing. True when clicked (or Enter/Space while focused).
pub fn chip(ui: *Ui, id: Id, label: Ui.Label, count: ?u32, on: bool) !bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const clicked = (in.clicks > 0 and in.button == .left) or w.activates(ui, id);
    const none = !on and count != null and count.? == 0;
    const ink = chipInk(t, none);
    try ui.open(id, .{
        .direction = .column,
        .padding = .{ .left = 7, .right = 7, .top = 3 },
        .gap = 1,
        .radius = t.radius_sm,
        .fill = if (in.held) t.control_press else if (in.hovered) t.control_hover else chipFill(t, none),
        .hit = true,
        .focusable = true,
        .border = w.ring(in),
        .border_color = t.focus,
    });
    try ui.open(.none, .{ .direction = .row, .gap = 2, .align_y = .center });
    if (on) try w.icon(ui, .check, t.accent, 12);
    try ui.text(.none, label, .{ .size = t.text_size, .weight = if (on) .semibold else .regular, .color = ink });
    if (count) |n| try ui.text(.none, .{ .data = try ui.print("{d}", .{n}) }, .{ .size = t.small_size - 2, .color = chipInk(t, none) });
    ui.close();
    try ui.leaf(.none, .{ .width = .fill, .height = .px(2), .radius = 1, .fill = if (on) t.accent else 0 });
    ui.close();
    return clicked;
}

/// Five stars: a click asks that many (again: any), lit up to the one pointed at; the count of
/// the one pointed at (else asked) as a superscript after them.
fn starPicks(ui: *Ui, id: Id, f: *filter.Filter, c: *const filter.Counts) !void {
    const t = &ui.theme;
    var pointed: u8 = 0;
    for (1..6) |n| {
        const in = ui.interaction(Id.from(id, @src(), n));
        if (in.hovered or in.focus_visible) pointed = @intCast(n);
    }
    const shown = if (pointed > 0) pointed else f.stars;
    try ui.open(.none, .{ .direction = .row, .align_y = .center, .padding = .{ .left = 4, .right = 2 } });
    for (1..6) |n| {
        const sid = Id.from(id, @src(), n);
        const in = ui.interaction(sid);
        const lit = n <= shown;
        const color = if (pointed > 0 and lit) t.accent_hover else if (lit) t.accent else t.text_dim;
        try ui.open(sid, .{ .padding = .{ .left = 2, .right = 2, .top = 4, .bottom = 4 }, .radius = t.radius_sm, .hit = true, .focusable = true, .border = w.ring(in), .border_color = t.focus });
        try ui.leaf(.none, .{ .width = .px(grid.Stars.side), .height = .px(grid.Stars.side), .paint = try ui.paintWith(grid.OneStar, .{ .filled = lit, .color = color }, grid.paintOneStar) });
        ui.close();
        const words = try grid.ratingWords(ui, Rating.ofStars(@intCast(n)).?);
        try w.tooltip(ui, sid, try ui.format(if (f.stars_more) .filters_stars_more_n_tip else .filters_stars_n_tip, &.{words}));
        if ((in.clicks > 0 and in.button == .left) or w.activates(ui, sid)) f.stars = if (f.stars == n) 0 else @intCast(n);
    }
    if (shown > 0) {
        const n = if (f.stars_more) c.stars[shown] else c.stars_exact[shown];
        try ui.text(.none, .{ .data = try ui.print("{d}", .{n}) }, .{ .size = t.small_size - 2, .color = if (n == 0) t.text_dim else dim(t) });
    }
    ui.close();
    try ui.leaf(.none, .{ .width = .px(2) });
}

/// Cameras, lenses or tags: the `most` most common first, the picked ones always, the rest in
/// a menu.
fn texts(ui: *Ui, id: Id, values: []const filter.Value, picks: *filter.Picks, gpa: Allocator, most: usize) !void {
    var shown: usize = 0;
    for (values, 0..) |v, k| {
        const on = picks.has(v.text);
        if (shown >= most and !on) continue;
        shown += 1;
        const cid = Id.from(id, @src(), k);
        if (try chip(ui, cid, .{ .data = v.label }, v.count, on)) try picks.toggle(gpa, v.text);
        if (v.label.ptr != v.text.ptr) try w.tooltip(ui, cid, .{ .data = v.text });
    }
    // Picked, and none of the photos now: still shown, to be let go.
    for (picks.items.items, 0..) |p, k| {
        const there = for (values) |v| {
            if (tags.eql(v.text, p)) break true;
        } else false;
        if (there) continue;
        if (try chip(ui, Id.from(id, @src(), k), .{ .data = p }, 0, true)) {
            try picks.toggle(gpa, p);
            return;
        }
    }
    if (values.len <= shown) return;
    const more = Id.from(id, @src(), 0);
    const r = ui.interaction(more).rect;
    if (try chip(ui, more, .{ .data = try ui.print("+{d}", .{values.len - shown}) }, null, false)) try w.openMenu(ui, more);
    try w.tooltip(ui, more, .{ .str = .filters_more_tip });
    if (try w.menu(ui, more, .{ .anchor = if (r) |x| .{ .rect = x } else .parent })) |m0| {
        var m = m0;
        for (values) |v| {
            if (try m.item(.{ .data = try ui.print("{s}  ({d})", .{ v.label, v.count }) }, .{ .checked = picks.has(v.text) })) try picks.toggle(gpa, v.text);
        }
        m.end();
    }
}

fn dayChips(ui: *Ui, id: Id, st: *State, o: Options) !void {
    const f = &st.filter;
    const list = st.counts.days;
    var shown: usize = 0;
    for (list, 0..) |d, k| {
        const on = f.hasDay(d.day);
        if (shown >= max_days and !on) continue;
        shown += 1;
        if (try chip(ui, Id.from(id, @src(), k), try dayLabel(ui, d.day, o.today), d.count, on)) try f.toggleDay(st.gpa, d.day);
    }
    for (f.days.items, 0..) |day, k| {
        const there = for (list) |d| {
            if (d.day == day) break true;
        } else false;
        if (there) continue;
        if (try chip(ui, Id.from(id, @src(), k), try dayLabel(ui, day, o.today), 0, true)) {
            try f.toggleDay(st.gpa, day);
            return;
        }
    }
    if (list.len <= shown) return;
    const more = Id.from(id, @src(), 0);
    const r = ui.interaction(more).rect;
    if (try chip(ui, more, .{ .data = try ui.print("+{d}", .{list.len - shown}) }, null, false)) try w.openMenu(ui, more);
    try w.tooltip(ui, more, .{ .str = .filters_more_days_tip });
    if (try w.menu(ui, more, .{ .anchor = if (r) |x| .{ .rect = x } else .parent })) |m0| {
        var m = m0;
        for (list) |d| {
            const name = try ui.resolve(try days.date(ui, d.day, true));
            if (try m.item(.{ .data = try ui.print("{s}  ({d})", .{ name, d.count }) }, .{ .checked = f.hasDay(d.day) })) try f.toggleDay(st.gpa, d.day);
        }
        m.end();
    }
}

/// A day as the timeline names it, short: Today, Yesterday, else its date.
fn dayLabel(ui: *Ui, day: i64, today: i64) !Ui.Label {
    return switch (library.timeline.title(day, today)) {
        .today => .{ .str = .timeline_today },
        .yesterday => .{ .str = .timeline_yesterday },
        .weekday, .date => .{ .data = try ui.print("{d} {s}", .{ library.timeline.civil(day).day, try monthShort(ui, library.timeline.civil(day).month) }) },
        .date_year => .{ .data = try ui.print("{d} {s} {d}", .{ library.timeline.civil(day).day, try monthShort(ui, library.timeline.civil(day).month), library.timeline.civil(day).year }) },
    };
}

/// The month's first three letters.
fn monthShort(ui: *Ui, m: u8) ![]const u8 {
    const name = ui.say(days.month(m));
    var n: usize = 0;
    var chars: usize = 0;
    while (n < name.len and chars < 3) : (chars += 1) n += std.unicode.utf8ByteSequenceLength(name[n]) catch 1;
    return name[0..@min(n, name.len)];
}

fn savedChips(ui: *Ui, st: *State, io: std.Io) !void {
    var remove: ?usize = null;
    var use: ?usize = null;
    for (st.saved.items.items, 0..) |s, k| {
        const id = Id.from(ui.id(@src()), @src(), k);
        if (try chip(ui, id, .{ .data = s.name }, null, try st.isUsed(ui.arena(), k))) use = k;
        try w.tooltip(ui, id, try ui.format(.filters_saved_tip, &.{s.line}));
        if (try w.contextMenu(ui, id)) |m0| {
            var m = m0;
            if (try m.item(.{ .str = .filters_saved_remove }, .{})) remove = k;
            m.end();
        }
    }
    if (use) |k| try st.use(k);
    if (remove) |k| st.remove(io, k);
}

/// The line to type words in (the header's): what is typed narrows at once.
pub fn search(ui: *Ui, st: *State, width: f32) !void {
    const id = ui.id(@src());
    if (st.focus_search) {
        st.focus_search = false;
        st.search.all = true;
        ui.setFocus(id);
    }
    const typing = ui.focus == id;
    const done = try w.textField(ui, id, &st.search, .{ .accept = anyChar, .quiet = true, .height = ui.theme.control_height, .width = .px(width), .icon = paintSearch, .hint = .{ .str = .filters_search_hint }, .clear_tip = .{ .str = .filters_search_clear } });
    // Enter goes on to the photos; Escape empties the line, then leaves it.
    if (typing) if (done) |entered| {
        if (entered or st.search.len == 0) ui.setFocus(.none) else st.search.set("");
        ui.requestFrame();
    };
    try w.tooltip(ui, id, try w.withKey(ui, .{ .str = .filters_search_tip }, try ui.format(.shortcut_ctrl, &.{"F"})));
    if (!std.mem.eql(u8, st.search.slice(), st.filter.text.items)) {
        try st.filter.setText(st.gpa, st.search.slice());
        ui.requestFrame();
    }
}

fn anyChar(c: u21) ?u21 {
    return if (c < 0x20 or c == 0x7f) null else c;
}

fn saveButton(ui: *Ui, st: *State) !void {
    const id = ui.id(@src());
    if (try w.button(ui, id, .{ .str = .filters_save }, .{ .enabled = !st.filter.empty() and st.dir != null })) {
        st.naming = .{};
    }
    try w.tooltip(ui, id, .{ .str = .filters_save_tip });
}

/// The sheet naming the filter to save, over `area`, while `st.naming`.
pub fn saveSheet(ui: *Ui, st: *State, io: std.Io, area: Rect) !void {
    const n = if (st.naming) |*x| x else return;
    const t = &ui.theme;
    var shown = true;
    const id = ui.id(@src());
    if (try w.sheet(ui, id, &shown, .{ .str = .filters_save_title }, .{ .area = area, .width = 440 })) |sh| {
        const escape = if (ui.peekKey()) |k| k.key == .escape and k.action == .press else false;
        const fid = Id.from(id, @src(), 0);
        if (n.focus) {
            ui.setFocus(fid);
            n.focus = false;
        }
        const done = try w.textField(ui, fid, &n.edit, .{ .accept = anyChar });
        try ui.text(.none, .{ .data = try st.line(ui.arena()) }, .{ .size = t.small_size, .color = dim(t) });
        if (n.problem) |p| try ui.text(.none, .{ .str = p }, .{ .size = t.text_size, .color = t.text });
        try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
        try ui.leaf(.none, .{ .width = .fill });
        const cancel = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .filters_save_cancel }, .{});
        const go = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .filters_save_do }, .{ .kind = .primary });
        ui.close();
        sh.end();
        if (go or (done orelse false)) {
            if (try st.saveAs(io, n.edit.slice())) shown = false else n.focus = true;
        } else if (cancel or escape) {
            shown = false;
        } else if (done != null) n.focus = true;
    }
    if (!shown) st.naming = null;
}

// --- ISO speeds.

/// Every ISO speed of the photos, lowest first, a click adding it or taking it away (several:
/// any of them); the most common shown, the rest in a menu. A range typed or saved shows as
/// one more choice, to be let go.
fn isoChips(ui: *Ui, id: Id, st: *State) !void {
    const t = &ui.theme;
    const f = &st.filter;
    const list = st.counts.isos;
    if (list.len == 0 and f.isos.items.len == 0 and f.iso.open()) {
        try ui.text(.none, .{ .data = "—" }, .{ .size = t.text_size, .color = dim(t) });
        return;
    }
    // The most common, by their count.
    const shown = try ui.arena().alloc(bool, list.len);
    @memset(shown, list.len <= max_isos);
    if (list.len > max_isos) {
        const order = try ui.arena().alloc(usize, list.len);
        for (order, 0..) |*x, k| x.* = k;
        std.mem.sort(usize, order, list, struct {
            fn more(l: []const filter.NumberCount, a: usize, b: usize) bool {
                return if (l[a].count != l[b].count) l[a].count > l[b].count else a < b;
            }
        }.more);
        for (order[0..max_isos]) |k| shown[k] = true;
        for (list, shown) |v, *x| if (f.hasIso(v.value)) {
            x.* = true;
        };
    }
    var hidden: usize = 0;
    for (list, shown, 0..) |v, on_list, k| {
        if (!on_list) {
            hidden += 1;
            continue;
        }
        const cid = Id.from(id, @src(), k);
        if (try chip(ui, cid, .{ .data = try ui.print("{d}", .{v.value}) }, v.count, f.hasIso(v.value))) try f.toggleIso(st.gpa, v.value);
        try w.tooltip(ui, cid, .{ .str = .filters_iso_tip });
    }
    // Picked, and none of the photos now: still shown, to be let go.
    for (f.isos.items, 0..) |v, k| {
        const there = for (list) |x| {
            if (x.value == v) break true;
        } else false;
        if (there) continue;
        if (try chip(ui, Id.from(id, @src(), k), .{ .data = try ui.print("{d}", .{v}) }, 0, true)) {
            try f.toggleIso(st.gpa, v);
            return;
        }
    }
    if (!f.iso.open()) {
        const rid = Id.from(id, @src(), 0);
        const lo = if (f.iso.min > 0) try ui.print("{d}", .{f.iso.min}) else "";
        const hi = if (f.iso.max > 0) try ui.print("{d}", .{f.iso.max}) else "";
        if (try chip(ui, rid, .{ .data = try ui.print("{s}–{s}", .{ lo, hi }) }, null, true)) f.iso = .{};
        try w.tooltip(ui, rid, .{ .str = .filters_iso_range_tip });
    }
    if (hidden == 0) return;
    const more = Id.from(id, @src(), 0);
    const r = ui.interaction(more).rect;
    if (try chip(ui, more, .{ .data = try ui.print("+{d}", .{hidden}) }, null, false)) try w.openMenu(ui, more);
    try w.tooltip(ui, more, .{ .str = .filters_more_tip });
    if (try w.menu(ui, more, .{ .anchor = if (r) |x| .{ .rect = x } else .parent })) |m0| {
        var m = m0;
        for (list) |v| {
            if (try m.item(.{ .data = try ui.print("ISO {d}  ({d})", .{ v.value, v.count }) }, .{ .checked = f.hasIso(v.value) })) try f.toggleIso(st.gpa, v.value);
        }
        m.end();
    }
}

// --- Focal lengths.

/// Bars of the focal histogram at most; more lengths share bars by a logarithmic scale.
pub const max_bars = 16;

/// A bar: the lengths from `lo` to `hi` (tenths of a millimetre, both held by photos), and how
/// many photos they show.
pub const Bar = struct { lo: u32, hi: u32, count: u32 };

/// The bars of `values` (lowest first) in `out` (`max_bars` long): one a length when they are
/// few, else lengths sharing a step of a logarithmic scale, the steps holding none left out.
pub fn bars(out: []Bar, values: []const filter.NumberCount) []Bar {
    std.debug.assert(out.len >= max_bars);
    if (values.len == 0) return out[0..0];
    if (values.len <= max_bars) {
        for (values, out[0..values.len]) |v, *b| b.* = .{ .lo = v.value, .hi = v.value, .count = v.count };
        return out[0..values.len];
    }
    const lo: f32 = @floatFromInt(@max(values[0].value, 1));
    const span = @log(@as(f32, @floatFromInt(values[values.len - 1].value)) / lo);
    var n: usize = 0;
    var last: usize = std.math.maxInt(usize);
    for (values) |v| {
        const at: usize = if (span <= 0) 0 else @min(@as(usize, @intFromFloat(@log(@as(f32, @floatFromInt(v.value)) / lo) / span * max_bars)), max_bars - 1);
        if (at != last) {
            out[n] = .{ .lo = v.value, .hi = v.value, .count = 0 };
            n += 1;
            last = at;
        }
        out[n - 1].hi = v.value;
        out[n - 1].count += v.count;
    }
    return out[0..n];
}

/// The first and last bar a range holds (all of them when it is open).
pub fn barsOf(bs: []const Bar, r: filter.Range) struct { usize, usize } {
    if (bs.len == 0) return .{ 0, 0 };
    var a: usize = 0;
    if (r.min != 0) while (a + 1 < bs.len and bs[a].hi < r.min) {
        a += 1;
    };
    var b: usize = bs.len - 1;
    if (r.max != 0) while (b > 0 and bs[b].lo > r.max) {
        b -= 1;
    };
    return .{ a, @max(a, b) };
}

/// The range from bar `a` to bar `b`, an end at the edge left open.
pub fn rangeOf(bs: []const Bar, a: usize, b: usize) filter.Range {
    return .{
        .min = if (a == 0) 0 else bs[a].lo,
        .max = if (b + 1 >= bs.len) 0 else bs[b].hi,
    };
}

const FocalState = struct {
    /// The handle being dragged: the high one, or the low.
    high: bool = false,
};

const bars_width = 420;
const bars_height = 44;
const track_height = 18;

/// The focal lengths as a histogram, a range of them chosen with two handles under it that
/// stop at the bars' edges (drag the nearer one; Left/Right move the low one, with Shift the
/// high one; a double click takes them all); a click on a bar takes only it (again: all).
/// `shown`: the photos let through now, for the line over it.
fn focalBars(ui: *Ui, id: Id, r: *filter.Range, values: []const filter.NumberCount, shown: u32) !void {
    const t = &ui.theme;
    var buf: [max_bars]Bar = undefined;
    const bs = bars(&buf, values);
    if (bs.len == 0) {
        try ui.open(.none, .{ .height = .px(28), .align_y = .center });
        try ui.text(.none, .{ .data = "—" }, .{ .size = t.text_size, .color = dim(t) });
        ui.close();
        return;
    }
    const n = bs.len;
    const bar_id = Id.from(id, @src(), 0);
    const track_id = Id.from(id, @src(), 0);
    const st = try ui.state(FocalState, id, .{});
    var a, var b = barsOf(bs, r.*);
    const bw: f32 = bars_width / @as(f32, @floatFromInt(n));
    // The bars: a click takes one.
    const bin = ui.interaction(bar_id);
    var pointed: ?usize = null;
    if (bin.rect) |box| if (bin.hovered) if (ui.pointerPos()) |p| {
        pointed = @min(@as(usize, @intFromFloat(@max(p.x - box.x, 0) / bw)), n - 1);
    };
    if (bin.clicks == 1 and bin.button == .left) if (bin.rect) |box| {
        const k = @min(@as(usize, @intFromFloat(@max(bin.press.x - box.x, 0) / bw)), n - 1);
        if (a == k and b == k) {
            a = 0;
            b = n - 1;
        } else {
            a = k;
            b = k;
        }
    };
    // The handles.
    const tin = ui.interaction(track_id);
    if (tin.rect) |box| {
        if (tin.pressed and tin.button == .left) {
            const x = tin.press.x - box.x;
            const da = @abs(x - @as(f32, @floatFromInt(a)) * bw);
            const db = @abs(x - @as(f32, @floatFromInt(b + 1)) * bw);
            st.high = db < da or (db == da and x > @as(f32, @floatFromInt(b + 1)) * bw);
        }
        if (tin.held and tin.button == .left) if (ui.pointerPos()) |p| {
            const k: usize = @intFromFloat(std.math.clamp(@round((p.x - box.x) / bw), 0, @as(f32, @floatFromInt(n))));
            if (st.high) b = @max(k, a + 1) - 1 else a = @min(k, b);
        };
    }
    if (tin.clicks == 2 and tin.button == .left) {
        a = 0;
        b = n - 1;
    }
    if (ui.keyFor(track_id)) |k| if (k.action != .release) switch (k.key) {
        .left, .right => {
            const up = k.key == .right;
            if (k.mods.shift) {
                b = if (up) @min(b + 1, n - 1) else @max(b, a + 1) - 1;
            } else {
                a = if (up) @min(a + 1, b) else a -| 1;
            }
            ui.consumeKey();
        },
        else => {},
    };
    // Kept as the photos' lengths only when the bars moved: a range typed stays as typed.
    const was = barsOf(bs, r.*);
    if (a != was[0] or b != was[1]) r.* = rangeOf(bs, a, b);

    const counts = try ui.arena().alloc(u32, n);
    var most: u32 = 1;
    var sum: u32 = 0;
    for (bs, counts, 0..) |x, *cn, k| {
        cn.* = x.count;
        most = @max(most, x.count);
        if (k >= a and k <= b) sum += x.count;
    }
    const all = a == 0 and b + 1 == n;
    const dec = ui.options.language.decimal();
    try ui.open(.none, .{ .direction = .row, .gap = 20 });
    try ui.open(.none, .{ .direction = .column, .gap = 2, .padding = .{ .top = 6 } });
    try ui.leaf(bar_id, .{
        .width = .px(bars_width),
        .height = .px(bars_height),
        .hit = true,
        // All of them (nothing chosen): every bar in the same quiet colour.
        .paint = try ui.paintWith(BarsPaint, .{ .counts = counts, .most = most, .a = a, .b = b, .pointed = pointed, .on = if (all) (t.text_dim & 0xffffff) | 0x90 << 24 else t.accent, .hover = t.accent_hover, .off = (t.text_dim & 0xffffff) | 0x48 << 24, .none = t.text_off }, paintBars),
    });
    if (pointed) |k| try w.tooltip(ui, bar_id, try ui.format(.filters_focal_bar_tip, &.{ try mmOf(ui, bs[k].lo, bs[k].hi, dec), try ui.print("{d}", .{bs[k].count}) }));
    try ui.leaf(track_id, .{
        .width = .px(bars_width),
        .height = .px(track_height),
        .hit = true,
        .focusable = true,
        .border = w.ring(tin),
        .border_color = t.focus,
        .radius = t.radius_sm,
        .cursor = if (tin.held) .resize_ew else null,
        .paint = try ui.paintWith(TrackPaint, .{
            .from = @as(f32, @floatFromInt(a)) / @as(f32, @floatFromInt(n)),
            .to = @as(f32, @floatFromInt(b + 1)) / @as(f32, @floatFromInt(n)),
            .track = t.control_press,
            .fill = if (all) t.text_off else t.accent,
            .knob = t.text,
            .big = tin.hovered or tin.held,
        }, paintTrack),
    });
    try w.tooltip(ui, track_id, .{ .str = .filters_focal_tip });
    // Lengths under some bars: the first, the last, a few between.
    try ui.open(.none, .{ .width = .px(bars_width), .direction = .row });
    const marks = [_]usize{ 0, n / 4, n / 2, (3 * n) / 4, n - 1 };
    for (0..n) |k| {
        const named = std.mem.indexOfScalar(usize, &marks, k) != null and (k == 0 or k == n - 1 or (k != 1 and k + 2 != n));
        const label = if (named) try mmOf(ui, bs[k].lo, bs[k].lo, dec) else "";
        try ui.textIn(.none, .{ .data = label }, .{ .size = t.small_size - 1, .color = dim(t) }, .{ .width = .px(bw), .align_x = .center });
    }
    ui.close();
    ui.close();
    // What is chosen, and how.
    try ui.open(.none, .{ .width = .px(280), .direction = .column, .gap = 6, .padding = .{ .top = 6 } });
    const lo = bs[a].lo;
    const hi = bs[b].hi;
    try ui.text(.none, try ui.format(.filters_focal_shown, &.{ try mmOf(ui, lo, hi, dec), try ui.print("{d}", .{if (all) shown else sum}) }), .{ .size = t.text_size, .weight = .semibold, .color = if (all) dim(t) else t.text });
    try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .filters_focal_hint }, .{ .size = t.small_size, .color = dim(t) }, .{});
    ui.close();
    ui.close();
}

/// "12–100" or "35" (millimetres from tenths).
fn mmOf(ui: *Ui, lo: u32, hi: u32, decimal: u8) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(ui.arena());
    shot.tenths(&out.writer, lo, decimal) catch return error.OutOfMemory;
    if (hi != lo) {
        out.writer.writeAll("–") catch return error.OutOfMemory;
        shot.tenths(&out.writer, hi, decimal) catch return error.OutOfMemory;
    }
    return out.written();
}

const BarsPaint = struct { counts: []const u32, most: u32, a: usize, b: usize, pointed: ?usize, on: u32, hover: u32, off: u32, none: u32 };

fn paintBars(v: *const BarsPaint, p: *Painter, area: Rect) Allocator.Error!void {
    const n: f32 = @floatFromInt(v.counts.len);
    const bw = area.w / n;
    for (v.counts, 0..) |c, k| {
        const x = area.x + @as(f32, @floatFromInt(k)) * bw;
        const h = if (c == 0) 2 else @max(3, @round(area.h * @as(f32, @floatFromInt(c)) / @as(f32, @floatFromInt(v.most))));
        const chosen = k >= v.a and k <= v.b;
        const color = if (c == 0) v.none else if (v.pointed != null and v.pointed.? == k) v.hover else if (chosen) v.on else v.off;
        try p.rect(.{ .x = @round(x + 1), .y = area.y + area.h - h, .w = @max(@round(bw - 2), 1), .h = h }, color, 1, 0);
    }
}

const TrackPaint = struct { from: f32, to: f32, track: u32, fill: u32, knob: u32, big: bool };

fn paintTrack(v: *const TrackPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const cy = @round(a.y + a.h / 2);
    try p.rect(.{ .x = a.x, .y = cy - 1.5, .w = a.w, .h = 3 }, v.track, 1.5, 0);
    const x0 = a.x + a.w * v.from;
    const x1 = a.x + a.w * v.to;
    if (x1 - x0 >= 0.5) try p.rect(.{ .x = x0, .y = cy - 1.5, .w = x1 - x0, .h = 3 }, v.fill, 1.5, 0);
    const r: f32 = if (v.big) 7 else 6;
    for ([2]f32{ x0, x1 }) |x| {
        try p.rect(.{ .x = x - r - 1, .y = cy - r - 1, .w = 2 * r + 2, .h = 2 * r + 2 }, 0x80000000, r + 1, 0);
        try p.rect(.{ .x = x - r, .y = cy - r, .w = 2 * r, .h = 2 * r }, v.knob, r, 0);
    }
}

/// A magnifying glass.
pub fn paintSearch(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 13) / 2);
    const y = @round(area.y + (area.h - 13) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 9, .h = 9 }, color, 4.5, 1.4);
    try p.line(.{ .x = x + 8, .y = y + 8 }, .{ .x = x + 12.5, .y = y + 12.5 }, 1.6, color);
}

/// A funnel: the filters.
pub fn paintFunnel(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    try p.line(.{ .x = x, .y = y }, .{ .x = x + 14, .y = y }, 1.4, color);
    try p.line(.{ .x = x, .y = y }, .{ .x = x + 5.5, .y = y + 6 }, 1.4, color);
    try p.line(.{ .x = x + 14, .y = y }, .{ .x = x + 8.5, .y = y + 6 }, 1.4, color);
    try p.line(.{ .x = x + 5.5, .y = y + 6 }, .{ .x = x + 5.5, .y = y + 11 }, 1.4, color);
    try p.line(.{ .x = x + 8.5, .y = y + 6 }, .{ .x = x + 8.5, .y = y + 12 }, 1.4, color);
    try p.line(.{ .x = x + 5.5, .y = y + 11 }, .{ .x = x + 8.5, .y = y + 12 }, 1.4, color);
}

test {
    _ = @import("tests/filterbar_test.zig");
}
