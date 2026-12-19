//! The Library's filter bar, over the photos: plain words with their counts as small
//! superscripts (the one chosen bold, underlined in the accent), in groups headed by small
//! capitals: stars (five to click, exactly that many or with "and more"), rejected, edited; the camera's modes; cameras, lenses, days; ISO and focal
//! length ranges with two ends each; the filters saved under a name; and, in the header, a line
//! to type in (`search`). Each
//! count says how many photos a click would show, the other groups as they are.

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
const filter = library.filter;
const saved = library.saved;
const days = @import("days.zig");
const grid = @import("grid.zig");
const Rating = @import("bz_edit").Sidecar.Rating;

/// The bar's state, kept by the window.
pub const State = struct {
    gpa: Allocator,
    filter: filter.Filter = .{},
    /// What is typed, as the field holds it.
    search: w.Edit = .{ .limit = 255 },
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
            st.saved = try saved.load(gpa, io, d);
        }
        return st;
    }

    pub fn deinit(st: *State) void {
        st.filter.deinit(st.gpa);
        st.saved.deinit(st.gpa);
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
        saved.save(st.gpa, io, dir, &st.saved) catch |err| std.log.warn("library: saved filters not written ({t})", .{err});
    }
};

pub const Options = struct {
    io: std.Io,
    /// Today, to name days (`days.today`).
    today: i64,
};

/// Group headings' width.
const label_width = 74;
/// Cameras and lenses shown before the rest go into a menu.
const max_texts = 5;
/// Days shown before the rest go into a menu.
const max_days = 5;

/// The bar, under the Library's header. The filter changes in place; true when it did.
pub fn bar(ui: *Ui, st: *State, o: Options) !bool {
    const t = &ui.theme;
    const before = st.hash();
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .{ .left = 16, .right = 16, .bottom = 6 }, .gap = 0 });
    defer ui.close();
    if (!st.available) {
        try row(ui);
        try ui.text(.none, .{ .str = .filters_not_here }, .{ .size = t.text_size, .color = t.text_dim });
        ui.close();
        return false;
    }
    const f = &st.filter;
    const c = &st.counts;

    // Stars, rejected, edited; Save and Clear.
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
    try ui.leaf(.none, .{ .width = .fill });
    try saveButton(ui, st);
    const clear = ui.id(@src());
    if (try w.button(ui, clear, .{ .str = .filters_clear }, .{ .kind = .ghost, .enabled = !f.empty() })) st.clear();
    try w.tooltip(ui, clear, .{ .str = .filters_clear_tip });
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
    try texts(ui, ui.id(@src()), c.cameras, &f.cameras, st.gpa);
    try divider(ui);
    try heading(ui, .filters_lens);
    try texts(ui, ui.id(@src()), c.lenses, &f.lenses, st.gpa);
    ui.close();

    // Days; the ranges.
    try row(ui);
    try heading(ui, .filters_day);
    try dayChips(ui, ui.id(@src()), st, o);
    try ui.leaf(.none, .{ .width = .fill });
    try range(ui, ui.id(@src()), &f.iso, c.iso, .iso);
    try ui.leaf(.none, .{ .width = .px(14) });
    try range(ui, ui.id(@src()), &f.focal, c.focal, .focal);
    ui.close();

    // The filters saved.
    if (st.saved.items.items.len > 0) {
        try row(ui);
        try heading(ui, .filters_saved);
        try savedChips(ui, st, o.io);
        ui.close();
    }

    return st.hash() != before;
}

fn row(ui: *Ui) !void {
    try ui.open(.none, .{ .width = .fill, .height = .px(30), .direction = .row, .align_y = .center, .gap = 1, .clip = true });
}

fn heading(ui: *Ui, s: Str) !void {
    const t = &ui.theme;
    try ui.textIn(.none, .{ .str = s }, .{ .size = t.small_size - 1, .weight = .semibold, .color = t.text_dim }, .{ .width = .px(label_width) });
}

fn divider(ui: *Ui) !void {
    try ui.leaf(.none, .{ .width = .px(1), .height = .px(14), .fill = ui.theme.divider });
    try ui.leaf(.none, .{ .width = .px(8) });
}

/// A choice: its words, its count as a small superscript; when on, bold and underlined in the
/// accent (not by colour alone). True when clicked (or Enter/Space while focused).
pub fn chip(ui: *Ui, id: Id, label: Ui.Label, count: ?u32, on: bool) !bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const clicked = (in.clicks > 0 and in.button == .left) or w.activates(ui, id);
    const none = !on and count != null and count.? == 0;
    try ui.open(id, .{
        .direction = .column,
        .padding = .{ .left = 5, .right = 5, .top = 3 },
        .gap = 2,
        .radius = t.radius_sm,
        .fill = if (in.held) t.control_press else if (in.hovered) t.control_hover else 0,
        .hit = true,
        .focusable = true,
        .border = w.ring(in),
        .border_color = t.focus,
    });
    try ui.open(.none, .{ .direction = .row, .gap = 1 });
    try ui.text(.none, label, .{ .size = t.text_size, .weight = if (on) .semibold else .regular, .color = if (on) t.text else if (none) t.text_off else t.text_dim });
    if (count) |n| try ui.text(.none, .{ .data = try ui.print("{d}", .{n}) }, .{ .size = t.small_size - 2, .color = if (none) t.text_off else t.text_dim });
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
        try ui.text(.none, .{ .data = try ui.print("{d}", .{n}) }, .{ .size = t.small_size - 2, .color = if (n == 0) t.text_off else t.text_dim });
    }
    ui.close();
    try ui.leaf(.none, .{ .width = .px(2) });
}

/// Cameras or lenses: the most common first, the picked ones always, the rest in a menu.
fn texts(ui: *Ui, id: Id, values: []const filter.Value, picks: *filter.Picks, gpa: Allocator) !void {
    var shown: usize = 0;
    for (values, 0..) |v, k| {
        const on = picks.has(v.text);
        if (shown >= max_texts and !on) continue;
        shown += 1;
        const cid = Id.from(id, @src(), k);
        if (try chip(ui, cid, .{ .data = v.label }, v.count, on)) try picks.toggle(gpa, v.text);
        if (v.label.ptr != v.text.ptr) try w.tooltip(ui, cid, .{ .data = v.text });
    }
    // Picked, and none of the photos now: still shown, to be let go.
    for (picks.items.items, 0..) |p, k| {
        const there = for (values) |v| {
            if (std.ascii.eqlIgnoreCase(v.text, p)) break true;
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
    const t = &ui.theme;
    const id = ui.id(@src());
    try ui.open(.none, .{ .width = .px(width), .direction = .row, .align_y = .center, .gap = 4 });
    try w.iconMark(ui, paintSearch, t.text_dim, .{ .width = 18, .height = 24 });
    _ = try w.textField(ui, id, &st.search, .{ .accept = anyChar, .quiet = true, .height = 26 });
    ui.close();
    try w.tooltip(ui, id, .{ .str = .filters_search_tip });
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
    if (try w.button(ui, id, .{ .str = .filters_save }, .{ .kind = .ghost, .enabled = !st.filter.empty() and st.dir != null })) {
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
        try ui.text(.none, .{ .data = try st.line(ui.arena()) }, .{ .size = t.small_size, .color = t.text_dim });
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

// --- Two ends.

pub const RangeKind = enum { iso, focal };

const slider_width = 96;
const value_width = 66;

const RangeState = struct {
    /// The end being dragged: the low one, or the high.
    high: bool = false,
};

/// ISO speeds a third of a stop apart, as cameras write them.
const iso_stops = [_]u32{ 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25600, 32000, 40000, 51200, 64000, 80000, 102400 };

/// A range of the photos' ISO or focal lengths between the lowest and highest seen (`seen`),
/// on a scale of stops: each end dragged (the nearer one), Left/Right the low end and Shift
/// with them the high one, a double click lets the range go. An end at the edge is open.
fn range(ui: *Ui, id: Id, r: *filter.Range, seen: filter.Range, kind: RangeKind) !void {
    const t = &ui.theme;
    const small: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    try ui.text(.none, .{ .str = if (kind == .iso) .filters_iso else .filters_focal }, small);
    try ui.leaf(.none, .{ .width = .px(6) });
    const lo = seen.min;
    const hi = seen.max;
    if (lo == 0 or hi <= lo) {
        // Nothing to choose between: what there is.
        const v = if (lo == 0) "—" else try show(ui, lo, kind);
        try ui.textIn(.none, .{ .data = v }, small, .{ .width = .px(slider_width + 6 + value_width) });
        return;
    }
    const in = ui.interaction(id);
    const st = try ui.state(RangeState, id, .{});
    const span = @log(@as(f32, @floatFromInt(hi)) / @as(f32, @floatFromInt(lo)));
    const frac = struct {
        fn of(v: u32, a: u32, s: f32) f32 {
            return std.math.clamp(@log(@as(f32, @floatFromInt(@max(v, 1))) / @as(f32, @floatFromInt(a))) / s, 0, 1);
        }
    };
    var a_v = if (r.min != 0) std.math.clamp(r.min, lo, hi) else lo;
    var b_v = if (r.max != 0) std.math.clamp(r.max, lo, hi) else hi;
    const knob = 6.0;
    if (in.rect) |box| if (box.w > 2 * knob) {
        const width = box.w - 2 * knob;
        if (in.pressed and in.button == .left) {
            const x = (in.press.x - box.x - knob) / width;
            const da = @abs(x - frac.of(a_v, lo, span));
            const db = @abs(x - frac.of(b_v, lo, span));
            st.high = db < da or (db == da and x > frac.of(b_v, lo, span));
        }
        if (in.held and in.button == .left) if (ui.pointerPos()) |p| {
            const x = std.math.clamp((p.x - box.x - knob) / width, 0, 1);
            const v = snap(@as(f32, @floatFromInt(lo)) * @exp(x * span), lo, hi, kind);
            if (st.high) b_v = @max(v, a_v) else a_v = @min(v, b_v);
        };
    };
    if (in.clicks == 2 and in.button == .left) {
        a_v = lo;
        b_v = hi;
    }
    if (ui.keyFor(id)) |k| if (k.action != .release) switch (k.key) {
        .left, .right => {
            const up = k.key == .right;
            if (k.mods.shift) b_v = @max(step(b_v, up, lo, hi, kind), a_v) else a_v = @min(step(a_v, up, lo, hi, kind), b_v);
            ui.consumeKey();
        },
        else => {},
    };
    r.min = if (a_v <= lo) 0 else a_v;
    r.max = if (b_v >= hi) 0 else b_v;
    try ui.leaf(id, .{
        .width = .px(slider_width),
        .height = .px(20),
        .hit = true,
        .focusable = true,
        .border = w.ring(in),
        .border_color = t.focus,
        .radius = t.radius_sm,
        .cursor = if (in.held) .resize_ew else null,
        .paint = try ui.paintWith(RangePaint, .{
            .from = frac.of(a_v, lo, span),
            .to = frac.of(b_v, lo, span),
            .track = t.control_press,
            .fill = if (r.open()) t.text_off else t.accent,
            .knob = t.text,
            .big = in.hovered or in.held,
        }, paintRange),
    });
    try w.tooltip(ui, id, .{ .str = if (kind == .iso) .filters_iso_tip else .filters_focal_tip });
    try ui.leaf(.none, .{ .width = .px(6) });
    try ui.textIn(.none, .{ .data = try ui.print("{s}–{s}", .{ try show(ui, a_v, kind), try show(ui, b_v, kind) }) }, .{ .size = t.small_size, .color = if (r.open()) t.text_dim else t.text }, .{ .width = .px(value_width) });
}

fn show(ui: *Ui, v: u32, kind: RangeKind) ![]const u8 {
    return switch (kind) {
        .iso => ui.print("{d}", .{v}),
        .focal => ui.print("{d}", .{(v + 5) / 10}),
    };
}

/// The value nearest `v` a range takes: an ISO third of a stop, a whole millimetre; kept
/// within `lo` and `hi`.
pub fn snap(v: f32, lo: u32, hi: u32, kind: RangeKind) u32 {
    const out: u32 = switch (kind) {
        .iso => blk: {
            var best: u32 = lo;
            var err: f32 = std.math.inf(f32);
            for (iso_stops) |s| {
                const e = @abs(@log(@as(f32, @floatFromInt(s)) / v));
                if (e < err) {
                    err = e;
                    best = s;
                }
            }
            break :blk best;
        },
        .focal => @intFromFloat(@round(v / 10) * 10),
    };
    return std.math.clamp(out, lo, hi);
}

/// The next value up or down from `v`.
pub fn step(v: u32, up: bool, lo: u32, hi: u32, kind: RangeKind) u32 {
    const out: u32 = switch (kind) {
        .iso => blk: {
            if (up) {
                for (iso_stops) |s| if (s > v) break :blk s;
                break :blk hi;
            }
            var k = iso_stops.len;
            while (k > 0) {
                k -= 1;
                if (iso_stops[k] < v) break :blk iso_stops[k];
            }
            break :blk lo;
        },
        .focal => if (up) v + 10 else v -| 10,
    };
    return std.math.clamp(out, lo, hi);
}

const RangePaint = struct { from: f32, to: f32, track: u32, fill: u32, knob: u32, big: bool };

fn paintRange(v: *const RangePaint, p: *Painter, a: Rect) Allocator.Error!void {
    const knob = 6.0;
    const left = a.x + knob;
    const width = @max(a.w - 2 * knob, 1);
    const cy = @round(a.y + a.h / 2);
    try p.rect(.{ .x = left, .y = cy - 2, .w = width, .h = 4 }, v.track, 2, 0);
    const x0 = left + width * v.from;
    const x1 = left + width * v.to;
    if (x1 - x0 >= 0.5) try p.rect(.{ .x = x0, .y = cy - 2, .w = x1 - x0, .h = 4 }, v.fill, 2, 0);
    const r: f32 = if (v.big) knob + 1 else knob;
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
