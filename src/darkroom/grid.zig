//! The Library's grid: the folder's folders, then its photos, as cells in rows as wide as the
//! view allows; only the rows in view are written. A photo's cell shows its thumbnail fitted
//! in a box, with marks that are shapes (never a colour alone): an edited photo a mark of two
//! sliders, a camera's preview standing in a mark of a camera; a photo whose disk is not
//! connected is dimmed; a file that cannot be read shows a crossed-out frame. A click picks,
//! as in a file manager; a double click opens a photo or goes into a folder; a right click
//! asks for its menu; the keys are the Library's (`moved`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const w = bz_ui.widgets;
const platform = @import("bz_platform");
const Library = @import("Library.zig");
const Thumbnails = @import("Thumbnails.zig");
const icons = bz_ui.icons;
const Rating = @import("bz_edit").Sidecar.Rating;
const days = @import("days.zig");
const timeline = @import("bz_library").timeline;

/// A cell's sizes, logical pixels, for thumbnails `box` wide: the box the thumbnail is fitted
/// in (5:4), the name under it.
pub const Cell = struct {
    box: f32,

    pub fn boxHeight(c: Cell) f32 {
        return @round(c.box * 0.8);
    }
    pub fn width(c: Cell) f32 {
        return c.box + 2 * pad;
    }
    pub fn height(c: Cell) f32 {
        return pad + c.boxHeight() + 4 + name_height + pad;
    }
};

/// Thumbnail widths the bottom bar's slider gives, logical pixels.
pub const min_box = bz_ui.shell.thumb_min;
pub const max_box = bz_ui.shell.thumb_max;
pub const default_box = bz_ui.shell.thumb_default;
const pad = 6;
const name_height = 18;
pub const gap = 8;

pub const Action = union(enum) {
    none,
    /// The photo at this index of the list opened.
    open: usize,
    /// Into the folder at this index of the list.
    into: usize,
    /// The entry at this index pressed with the right button (picked first if it was not):
    /// its menu.
    menu: usize,
    /// The folder of the timeline's outing at this index asked for.
    folder: usize,
};

/// How many cells `cell_width` wide fit across `width`.
pub fn columns(width: f32, cell_width: f32) usize {
    const n = @floor((width + gap) / (cell_width + gap));
    return if (n >= 1) @intFromFloat(n) else 1;
}

/// A cell's id in the grid `id`.
pub fn cellId(id: Id, name: []const u8) Id {
    return Id.from(id, @src(), std.hash.Wyhash.hash(0, name));
}

/// Where a key moves the choice among `count` cells `cols` a row, `page` rows a screen; null:
/// not a key that moves it. Nothing chosen: the first.
pub fn moved(chosen: ?usize, key: platform.Key, count: usize, cols: usize, page: usize) ?usize {
    const l: Layout = .{ .count = count, .cols = cols, .cell = .{ .box = default_box } };
    return l.moved(chosen, key, page);
}

/// A run of cells beginning a row of its own: an outing of the timeline.
pub const Span = struct { first: usize, count: usize };

/// Height of an outing's header above its cells.
pub const header_height = 44;

/// Where the cells lie: in rows `cols` wide; on the timeline each outing begins a row of its
/// own under its header. In the content's logical pixels.
pub const Layout = struct {
    /// The timeline's outings; none: the entries are one run.
    sections: []const Library.Section = &.{},
    count: usize,
    cols: usize,
    cell: Cell,
    header: f32 = 0,

    pub fn of(lib: *const Library, cols: usize, c: Cell) Layout {
        if (lib.timeline and lib.sections.items.len > 0) return .{ .sections = lib.sections.items, .count = lib.entries.items.len, .cols = cols, .cell = c, .header = header_height };
        return .{ .count = lib.entries.items.len, .cols = cols, .cell = c };
    }

    pub fn spans(l: Layout) usize {
        return if (l.sections.len > 0) l.sections.len else 1;
    }

    pub fn span(l: Layout, k: usize) Span {
        if (l.sections.len == 0) return .{ .first = 0, .count = l.count };
        const s = l.sections[k];
        return .{ .first = s.first, .count = s.count };
    }

    pub fn rowHeight(l: Layout) f32 {
        return l.cell.height() + gap;
    }

    fn colsNow(l: Layout) usize {
        return @max(l.cols, 1);
    }

    pub fn rowsIn(l: Layout, k: usize) usize {
        return (l.span(k).count + l.colsNow() - 1) / l.colsNow();
    }

    pub fn spanHeight(l: Layout, k: usize) f32 {
        return l.header + @as(f32, @floatFromInt(l.rowsIn(k))) * l.rowHeight();
    }

    /// The top of the span `k` (its header's).
    pub fn spanTop(l: Layout, k: usize) f32 {
        var y: f32 = 0;
        for (0..@min(k, l.spans())) |j| y += l.spanHeight(j);
        return y;
    }

    pub fn total(l: Layout) f32 {
        return l.spanTop(l.spans());
    }

    /// The span holding the cell `i`.
    pub fn spanOf(l: Layout, i: usize) usize {
        var lo: usize = 0;
        var hi: usize = l.spans();
        while (lo + 1 < hi) {
            const mid = (lo + hi) / 2;
            if (l.span(mid).first <= i) lo = mid else hi = mid;
        }
        return lo;
    }

    /// The span at `y`, the last one past the end.
    pub fn spanAtY(l: Layout, y: f32) usize {
        var top: f32 = 0;
        for (0..l.spans()) |k| {
            top += l.spanHeight(k);
            if (y < top) return k;
        }
        return l.spans() - 1;
    }

    /// The cell `i`'s rectangle.
    pub fn cellRect(l: Layout, i: usize) Rect {
        const k = l.spanOf(i);
        const at = i -| l.span(k).first;
        const col: f32 = @floatFromInt(at % l.colsNow());
        const row: f32 = @floatFromInt(at / l.colsNow());
        return .{ .x = col * (l.cell.width() + gap), .y = l.spanTop(k) + l.header + row * l.rowHeight(), .w = l.cell.width(), .h = l.cell.height() };
    }

    /// The rows in all, counted from the first.
    pub fn rowCount(l: Layout) usize {
        var n: usize = 0;
        for (0..l.spans()) |k| n += l.rowsIn(k);
        return n;
    }

    /// The cells of the row `row`, counted from the first.
    pub fn rowBounds(l: Layout, row: usize) Span {
        var r = row;
        for (0..l.spans()) |k| {
            const n = l.rowsIn(k);
            if (r < n) {
                const s = l.span(k);
                const first = s.first + r * l.colsNow();
                return .{ .first = first, .count = @min(l.colsNow(), s.first + s.count - first) };
            }
            r -= n;
        }
        return .{ .first = l.count, .count = 0 };
    }

    /// The row holding the cell `i`, counted from the first.
    pub fn rowOf(l: Layout, i: usize) usize {
        const k = l.spanOf(i);
        var n: usize = 0;
        for (0..k) |j| n += l.rowsIn(j);
        return n + (i -| l.span(k).first) / l.colsNow();
    }

    /// The cell under `p`, and how far down its row `p` is (0-1); a header is its outing's
    /// first row's, at its top. Past the end, the last cell.
    pub fn cellAt(l: Layout, p: Ui.Point) ?struct { i: usize, frac: f32 } {
        if (l.count == 0) return null;
        const k = l.spanAtY(@max(p.y, 0));
        const s = l.span(k);
        if (s.count == 0) return .{ .i = @min(s.first, l.count - 1), .frac = 0 };
        const in_span = @max(p.y, 0) - l.spanTop(k) - l.header;
        if (in_span < 0) return .{ .i = s.first, .frac = 0 };
        const rh = l.rowHeight();
        const row_f = @floor(in_span / rh);
        const frac = std.math.clamp((in_span - row_f * rh) / rh, 0, 1);
        const row: usize = @min(@as(usize, @intFromFloat(@min(row_f, 1e9))), l.rowsIn(k) - 1);
        const col_f = @max(@floor(p.x / (l.cell.width() + gap)), 0);
        const col: usize = @min(@as(usize, @intFromFloat(@min(col_f, 1e9))), l.colsNow() - 1);
        return .{ .i = @min(s.first + row * l.colsNow() + col, s.first + s.count - 1), .frac = frac };
    }

    /// Where a key moves the choice, `page` rows a screen; null: not a key that moves it.
    /// Nothing chosen: the first. Up and down keep the column, to a shorter row's last cell.
    pub fn moved(l: Layout, chosen: ?usize, key: platform.Key, page: usize) ?usize {
        if (l.count == 0) return null;
        const last = l.count - 1;
        const at = chosen orelse return switch (key) {
            .left, .right, .up, .down, .home, .page_up, .page_down => 0,
            .end => last,
            else => null,
        };
        const c = @min(at, last);
        const row = l.rowOf(c);
        const col = c - l.rowBounds(row).first;
        const rows = l.rowCount();
        const step = @max(page, 1);
        return switch (key) {
            .left => c -| 1,
            .right => @min(c + 1, last),
            .up => if (row > 0) l.inRow(row - 1, col) else c,
            .down => if (row + 1 < rows) l.inRow(row + 1, col) else c,
            .home => 0,
            .end => last,
            .page_up => l.inRow(row -| step, col),
            .page_down => blk: {
                // Past the end: the last row; when it lacks the column, the row above if
                // that one holds it.
                var to = @min(row + step, rows - 1);
                if (to == rows - 1 and to > row + 1 and col >= l.rowBounds(to).count and col < l.rowBounds(to - 1).count) to -= 1;
                break :blk l.inRow(to, col);
            },
            else => null,
        };
    }

    /// The cell at column `col` of the row `row`, else that row's last.
    fn inRow(l: Layout, row: usize, col: usize) usize {
        const b = l.rowBounds(row);
        return b.first + @min(col, b.count -| 1);
    }
};

/// A thumbnail width after Ctrl and the wheel: a notch (`steps`) 16 px, a touchpad's scroll
/// (`delta`, logical pixels) half of it; up enlarges.
pub fn sized(box: f32, steps: f32, delta: f32) f32 {
    const to = if (steps != 0) box - steps * 16 else box - delta * 0.5;
    return std.math.clamp(@round(to), min_box, max_box);
}

/// The scroll offset that keeps the cell under the pointer under it when the cells go from
/// `old` (`cols_old` a row) to `new` (`cols_new`): `p` is the pointer in the content, `at` how
/// far it is from the view's top; `count` cells.
pub fn keptOffset(p: Ui.Point, at: f32, old: Cell, cols_old: usize, new: Cell, cols_new: usize, count: usize) f32 {
    return keptOffsetIn(p, at, .{ .count = count, .cols = cols_old, .cell = old }, .{ .count = count, .cols = cols_new, .cell = new });
}

/// `keptOffset` between two layouts of the same cells.
pub fn keptOffsetIn(p: Ui.Point, at: f32, old: Layout, new: Layout) f32 {
    const under = old.cellAt(p) orelse return 0;
    const top = new.cellRect(under.i).y;
    return @max(top + under.frac * new.rowHeight() - at, 0);
}

/// Whether the cell `i` (`cols` a row) meets the rectangle `band`, both in the content's
/// logical pixels.
pub fn covered(band: Rect, i: usize, cols: usize, c: Cell) bool {
    return meets(band, (Layout{ .count = i + 1, .cols = cols, .cell = c }).cellRect(i));
}

fn meets(band: Rect, r: Rect) bool {
    return band.x < r.x + r.w and band.x + band.w > r.x and band.y < r.y + r.h and band.y + band.h > r.y;
}

/// The rectangle between two points.
pub fn spanned(a: Ui.Point, b: Ui.Point) Rect {
    return .{ .x = @min(a.x, b.x), .y = @min(a.y, b.y), .w = @abs(a.x - b.x), .h = @abs(a.y - b.y) };
}

/// A rectangle being dragged on the grid's empty space: where it began and where it is, in
/// the content's logical pixels.
const Band = struct { on: bool = false, from: Ui.Point = .{}, to: Ui.Point = .{} };

pub const Options = struct {
    /// The day the timeline's days are named from (`timeline.dayOf`).
    today: i64 = 0,
    /// An outing brought to the view's top (then cleared).
    scroll_to: ?*?usize = null,
    /// Set to the outing at the view's top.
    top: ?*?usize = null,
};

/// The folder's cells in a scrolled view, or the timeline's under their outings' headers;
/// `th`'s folder holds the list's photos in order (they follow its folders). A click picks a
/// cell, with Ctrl one more, with Shift a range; a rectangle dragged on the empty space picks
/// what it meets; Ctrl and the wheel, or a pinch, change `box` (the thumbnails' width). The
/// chosen cell is brought into view when `reveal` is set (then cleared).
pub fn grid(ui: *Ui, id: Id, lib: *Library, th: *Thumbnails, box: *f32, reveal: *bool, o: Options) Ui.Error!Action {
    var action: Action = .none;
    const entries = lib.entries.items;
    var folders: usize = 0;
    while (folders < entries.len and entries[folders].folder) folders += 1;
    const view = ui.interaction(id);
    var c: Cell = .{ .box = std.math.clamp(box.*, min_box, max_box) };
    var l: Layout = .of(lib, columns((if (view.rect) |r| r.w else c.width()) - 4, c.width()), c);

    // Ctrl and the wheel, or a pinch, size the cells; the one under the pointer stays there.
    if (view.rect) |r| {
        var to = c.box;
        if (view.mods.ctrl and (view.scroll.y != 0 or view.steps.y != 0)) to = sized(to, view.steps.y, view.scroll.y);
        if (ui.zoom()) |z| if (r.contains(.{ .x = z.pos.x, .y = z.pos.y })) {
            to = std.math.clamp(@round(to * z.factor), min_box, max_box);
        };
        if (to != c.box) {
            const n: Cell = .{ .box = to };
            const nl: Layout = .of(lib, columns(r.w - 4, n.width()), n);
            const p = ui.pointerPos() orelse Ui.Point{ .x = r.x, .y = r.y };
            const off = try w.scrollOffset(ui, id);
            const at = std.math.clamp(p.y - r.y, 0, r.h);
            const in_content: Ui.Point = .{ .x = std.math.clamp(p.x - r.x, 0, r.w), .y = at + off };
            try w.scrollSet(ui, id, keptOffsetIn(in_content, at, l, nl));
            box.* = to;
            c = n;
            l = nl;
            ui.requestFrame();
        }
    }
    const row_h = l.rowHeight();
    if (reveal.*) if (lib.selected) |i| if (i < entries.len) {
        reveal.* = false;
        const cr = l.cellRect(i);
        // The first row of an outing shows its header too.
        const k = l.spanOf(i);
        const top = if (i - l.span(k).first < l.cols) cr.y - l.header else cr.y;
        try w.scrollReveal(ui, id, top, cr.y + row_h);
    };
    if (o.scroll_to) |want| if (want.*) |k| {
        want.* = null;
        if (k < l.spans()) try w.scrollSet(ui, id, l.spanTop(k));
    };

    // A rectangle on the empty space (the cells take their own presses).
    const band_id = Id.from(id, @src(), 0);
    const bin = ui.interaction(band_id);
    const band = try ui.state(Band, band_id, .{});
    if (view.rect) |r| {
        var off = try w.scrollOffset(ui, id);
        if (bin.pressed and bin.button == .left) {
            const from: Ui.Point = .{ .x = bin.press.x - r.x, .y = bin.press.y - r.y + off };
            band.* = .{ .on = true, .from = from, .to = from };
            // Alone, it starts a new selection (a click there picks nothing).
            lib.bandBegin(bin.mods.ctrl or bin.mods.shift);
        }
        if (band.on and bin.held) if (ui.pointerPos()) |p| {
            // Past the top or the bottom, the view goes on.
            const edge = 16;
            var move: f32 = 0;
            if (p.y < r.y + edge) move = -std.math.clamp((r.y + edge - p.y) * 0.5, 2, 40);
            if (p.y > r.y + r.h - edge) move = std.math.clamp((p.y - (r.y + r.h - edge)) * 0.5, 2, 40);
            const dragged = @abs(p.x - bin.press.x) + @abs(p.y - bin.press.y) >= 4;
            if (move != 0 and dragged) {
                const most = @max(l.total() + 12 - r.h, 0);
                const to_off = std.math.clamp(off + move, 0, most);
                if (to_off != off) {
                    try w.scrollSet(ui, id, to_off);
                    off = to_off;
                }
            }
            band.to = .{ .x = std.math.clamp(p.x - r.x, 0, r.w), .y = std.math.clamp(p.y - r.y, 0, r.h) + off };
            const span = spanned(band.from, band.to);
            lib.bandReset();
            var top: f32 = 0;
            for (0..l.spans()) |k| {
                const sh = l.spanHeight(k);
                defer top += sh;
                if (top > span.y + span.h) break;
                if (top + sh < span.y) continue;
                const s = l.span(k);
                const y0 = top + l.header;
                const first_row: usize = @intFromFloat(@max(@floor((span.y - y0) / row_h), 0));
                const last_row: usize = @intFromFloat(@max(@floor((span.y + span.h - y0) / row_h), 0));
                for (first_row..@min(last_row + 1, l.rowsIn(k))) |row| {
                    const a = s.first + row * l.cols;
                    for (a..@min(s.first + s.count, a + l.cols)) |i| if (meets(span, l.cellRect(i))) lib.bandPick(i);
                }
            }
        };
        if (!bin.held) band.on = false;
    }

    th.nextRound();
    try ui.open(band_id, .{ .width = .fill, .height = .fill, .hit = true });
    const sc = try w.scroll(ui, id, .{ .padding = .{ .bottom = 12 }, .ctrl_passes = true });
    if (o.top) |out| out.* = if (lib.timeline and lib.sections.items.len > 0) l.spanAtY(sc.offset + 1) else null;
    // Only the lines in view are written, between two spacers.
    const from_y = sc.offset - row_h;
    const to_y = sc.offset + @max(sc.view, row_h) + row_h;
    const scale = ui.geometry.scale.factor();
    var y: f32 = 0;
    var written: f32 = 0;
    for (0..l.spans()) |k| {
        const sh = l.spanHeight(k);
        defer y += sh;
        if (y + sh < from_y or y > to_y) continue;
        if (l.header > 0 and y + l.header >= from_y and y <= to_y) {
            if (y > written) try ui.leaf(.none, .{ .width = .fill, .height = .px(y - written) });
            if (try header(ui, Id.from(id, @src(), k), lib, k, o.today)) action = .{ .folder = k };
            written = y + l.header;
        }
        const s = l.span(k);
        for (0..l.rowsIn(k)) |row| {
            const ry = y + l.header + @as(f32, @floatFromInt(row)) * row_h;
            if (ry + row_h < from_y) continue;
            if (ry > to_y) break;
            if (ry > written) try ui.leaf(.none, .{ .width = .fill, .height = .px(ry - written) });
            written = ry + row_h;
            try ui.open(.none, .{ .direction = .row, .gap = gap, .padding = .{ .bottom = gap } });
            defer ui.close();
            const a = s.first + row * l.cols;
            for (a..@min(s.first + s.count, a + l.cols)) |i| {
                const e = entries[i];
                const entry = if (e.folder) null else th.drawn(i - folders);
                const cid = cellId(id, e.name);
                switch (try cell(ui, cid, th.gpa, lib, i, entry, th.camera_only, scale, c)) {
                    .none => {},
                    .clicked => {
                        const m = ui.interaction(cid).mods;
                        if (m.shift) lib.extend(i, m.ctrl) else if (m.ctrl) lib.toggle(i) else lib.choose(i);
                    },
                    .opened => {
                        lib.choose(i);
                        action = if (e.folder) .{ .into = i } else .{ .open = i };
                    },
                    .menu => {
                        if (!lib.isPicked(i)) lib.choose(i) else lib.moveTo(i);
                        action = .{ .menu = i };
                    },
                }
            }
        }
    }
    const total = l.total();
    if (total > written) try ui.leaf(.none, .{ .width = .fill, .height = .px(total - written) });
    try sc.end();
    if (band.on and bin.held) {
        const span = spanned(band.from, band.to);
        const t = &ui.theme;
        const top = @max(span.y - sc.offset, 0);
        const bottom = @min(span.y - sc.offset + span.h, sc.view);
        if (span.w >= 1 and bottom > top) try ui.leaf(.none, .{
            .width = .px(span.w),
            .height = .px(bottom - top),
            .fill = (t.accent & 0x00ffffff) | 0x33000000,
            .border = 1,
            .border_color = t.accent,
            .float = .{ .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start }, .offset = .{ .x = span.x, .y = top } },
        });
    }
    ui.close();
    return action;
}

/// An outing's header: its day, its photos counted, the date in full when the day is named
/// otherwise, and the folder most of it is in (a click goes there). True when that was clicked.
fn header(ui: *Ui, id: Id, lib: *const Library, k: usize, today: i64) Ui.Error!bool {
    const t = &ui.theme;
    const s = lib.sections.items[k];
    try ui.open(.none, .{ .width = .fill, .height = .px(header_height), .direction = .row, .gap = 10, .align_y = .end, .padding = .{ .bottom = 10, .left = 2 }, .clip = true });
    defer ui.close();
    const color = if (s.connected) t.text else t.text_dim;
    try ui.open(.none, .{ .direction = .row, .gap = 2 });
    try ui.text(.none, if (s.dated()) try days.title(ui, timeline.dayOf(s.start), today) else .{ .str = .timeline_undated }, .{ .size = t.text_size + 3, .weight = .semibold, .color = color });
    try ui.textIn(.none, .{ .data = try ui.print("{d}", .{s.count}) }, .{ .size = t.text_size - 3, .color = t.text_dim }, .{ .padding = .{ .bottom = 8 } });
    ui.close();
    if (s.dated()) if (try days.full(ui, timeline.dayOf(s.start), today)) |full| {
        try ui.text(.none, full, .{ .size = t.text_size, .color = t.text_dim });
    };
    // A day of more than one outing: when each was.
    if (s.dated() and sharesDay(lib.sections.items, k)) try ui.text(.none, .{ .data = try days.hours(ui, s.start, s.end) }, .{ .size = t.text_size, .color = t.text_dim });
    if (s.folder.len == 0) return false;
    const in = ui.interaction(id);
    const name = std.fs.path.basename(s.folder);
    try ui.text(.none, .{ .data = "·" }, .{ .size = t.text_size, .color = t.text_dim });
    try ui.textIn(id, .{ .data = if (name.len > 0) name else s.folder }, .{
        .size = t.text_size,
        .color = if (in.hovered) t.text else t.text_dim,
    }, .{ .hit = true, .focusable = true, .border = w.ring(in), .border_color = t.focus, .radius = 3, .paint = try ui.paintWith(u32, if (in.hovered) t.text else t.text_dim, paintUnderline) });
    try w.tooltip(ui, id, try ui.format(.timeline_folder_tip, &.{s.folder}));
    return (in.clicks == 1 and in.button == .left) or w.activates(ui, id);
}

/// Whether the outing `k` began on the day another one next to it began on.
pub fn sharesDay(sections: []const Library.Section, k: usize) bool {
    const day = timeline.dayOf(sections[k].start);
    if (k > 0 and sections[k - 1].dated() and timeline.dayOf(sections[k - 1].start) == day) return true;
    return k + 1 < sections.len and sections[k + 1].dated() and timeline.dayOf(sections[k + 1].start) == day;
}

/// A link's line under its words.
fn paintUnderline(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x, .y = a.y + a.h - 2, .w = a.w, .h = 1 }, (color.* & 0x00ffffff) | 0x99000000, 0, 0);
}

/// The grid's columns and rows a screen as last laid out, for the keys.
pub fn layout(ui: *const Ui, id: Id, lib: *const Library, c: Cell) struct { layout: Layout, page: usize } {
    const r = ui.interaction(id).rect orelse return .{ .layout = .of(lib, 1, c), .page = 1 };
    const rows: usize = @intFromFloat(@max(@floor(r.h / (c.height() + gap)), 1));
    return .{ .layout = .of(lib, columns(r.w - 4, c.width()), c), .page = rows };
}

const Pressed = enum { none, clicked, opened, menu };

fn cell(ui: *Ui, id: Id, gpa: Allocator, lib: *const Library, i: usize, entry: ?*Thumbnails.Entry, camera_only: bool, scale: f32, c: Cell) Ui.Error!Pressed {
    const t = &ui.theme;
    const e = lib.entries.items[i];
    const name = lib.shownName(e);
    const in = ui.interaction(id);
    const over = if (in.rect) |r| (if (ui.pointerPos()) |p| r.contains(p) else false) else false;
    // Enter and Space are the Library's keys (open, view), not the focused cell's.
    const clicked = in.clicks == 1 and in.button == .left;
    const opened = in.clicks == 2 and in.button == .left;
    const menu = in.pressed and in.button == .right;
    try ui.open(id, .{
        .width = .px(c.width()),
        .height = .px(c.height()),
        .direction = .column,
        .padding = .{ .left = pad, .right = pad, .top = pad, .bottom = pad },
        .gap = 4,
        .hit = true,
        .focusable = true,
        .clip = true,
        .radius = 4,
        .fill = if (lib.isPicked(i)) t.selection else if (in.held) t.control_press else if (over) t.control_hover else 0,
        .border = w.ring(in),
        .border_color = t.focus,
    });
    const dim = lib.offline or (if (entry) |x| x.offline else false);
    var thumb: ThumbPaint = .{ .back = t.panel, .mark_back = 0xc0101010, .mark = 0xffeeeeee, .dim = dim, .folder = e.folder, .folder_color = t.text_dim };
    if (entry) |x| if (x.have) |h| {
        // Fitted in the box, at the screen's own pixels.
        const box_w = c.box;
        const box_height = c.boxHeight();
        const f = @min(box_w / @as(f32, @floatFromInt(h.width)), box_height / @as(f32, @floatFromInt(h.height)));
        const lw = @max(1, @round(@as(f32, @floatFromInt(h.width)) * f));
        const lh = @max(1, @round(@as(f32, @floatFromInt(h.height)) * f));
        const pw: u32 = @intFromFloat(@max(1, @round(lw * scale)));
        const ph: u32 = @intFromFloat(@max(1, @round(lh * scale)));
        if (try x.at(gpa, pw, ph)) |words| {
            thumb.words = words;
            thumb.width = pw;
            thumb.height = ph;
            thumb.fit = .{ .x = (box_w - lw) / 2, .y = (box_height - lh) / 2, .w = lw, .h = lh };
        }
    };
    if (entry) |x| {
        thumb.edited = x.edited();
        thumb.provisional = x.provisional(camera_only);
        thumb.unreadable = x.unreadable(camera_only);
        thumb.rating = x.shownRating();
    }
    try ui.leaf(.none, .{ .width = .fill, .height = .px(c.boxHeight()), .paint = try ui.paintWith(ThumbPaint, thumb, paintThumb) });
    const color = if (dim) t.text_dim else t.text;
    try ui.open(.none, .{ .width = .fill, .height = .px(name_height), .direction = .row, .gap = 2, .align_y = .center, .clip = true });
    try ui.text(.none, .{ .data = name }, .{ .size = t.text_size, .weight = if (e.folder) .semibold else .regular, .color = color });
    // A folder's photos as a small superscript count.
    if (e.count) |n| try ui.textIn(.none, .{ .data = try ui.print("{d}", .{n}) }, .{ .size = t.text_size - 3, .color = t.text_dim }, .{ .padding = .{ .bottom = 6 } });
    ui.close();
    ui.close();
    const tip: Ui.Label = if (entry) |x| blk: {
        if (x.unreadable(camera_only)) break :blk try ui.format(.thumb_tip_unreadable, &.{name});
        const prov = x.provisional(camera_only);
        // The rating after the name, in words.
        const who = switch (x.shownRating()) {
            .none => name,
            else => |r| try ui.print("{s} ({s})", .{ name, try ratingWords(ui, r) }),
        };
        if (x.edited() and prov) break :blk try ui.format(.thumb_tip_both, &.{who});
        if (x.edited()) break :blk try ui.format(.thumb_tip_edited, &.{who});
        if (prov) break :blk try ui.format(.thumb_tip_camera, &.{who});
        break :blk .{ .data = who };
    } else .{ .data = name };
    try w.tooltip(ui, id, tip);
    if (opened) return .opened;
    if (menu) return .menu;
    return if (clicked) .clicked else .none;
}

/// A rating in words: "3 stars", "Rejected".
pub fn ratingWords(ui: *Ui, r: Rating) Ui.Error![]const u8 {
    return switch (r) {
        .none => ui.say(.rating_none),
        .rejected => ui.say(.rating_rejected),
        .one => ui.say(.rating_one),
        else => (try ui.format(.rating_n, &.{try ui.print("{d}", .{r.stars()})})).formatted,
    };
}

const ThumbPaint = struct {
    words: ?[]const u32 = null,
    width: u32 = 0,
    height: u32 = 0,
    /// Where the picture lies in the box.
    fit: Rect = .{},
    back: u32,
    mark_back: u32,
    mark: u32,
    dim: bool,
    folder: bool,
    folder_color: u32,
    edited: bool = false,
    provisional: bool = false,
    unreadable: bool = false,
    rating: Rating = .none,
};

fn paintThumb(v: *const ThumbPaint, p: *Painter, a: Rect) Allocator.Error!void {
    if (v.folder) return paintFolder(p, a, v.folder_color);
    const words = v.words orelse {
        // Not made yet: a quiet frame where it will be.
        const r: Rect = .{ .x = a.x + a.w * 0.08, .y = a.y + a.h * 0.08, .w = a.w * 0.84, .h = a.h * 0.84 };
        try p.rect(r, v.back, 3, 0);
        if (v.unreadable) try paintUnreadable(p, r, v.folder_color);
        return;
    };
    const r: Rect = .{ .x = a.x + v.fit.x, .y = a.y + v.fit.y, .w = v.fit.w, .h = v.fit.h };
    try p.image(r, v.width, v.height, words);
    if (v.dim) try p.rect(r, 0x99000000, 0, 0);
    // A rejected photo is dimmed too, and marked.
    if (v.rating == .rejected and !v.dim) try p.rect(r, 0x80000000, 0, 0);
    try paintRating(p, r, v.rating, v.mark_back, v.mark);
    if (v.edited) try paintEdited(p, .{ .x = r.x + r.w - 22, .y = r.y + 4, .w = 18, .h = 14 }, v.mark_back, v.mark);
    if (v.provisional) try paintCamera(p, .{ .x = r.x + 4, .y = r.y + r.h - 18, .w = 18, .h = 14 }, v.mark_back, v.mark);
}

/// A rating at the picture's lower right: its stars, or a crossed circle when rejected.
fn paintRating(p: *Painter, r: Rect, rating: Rating, back: u32, color: u32) Allocator.Error!void {
    switch (rating) {
        .none => {},
        .rejected => {
            const m: Rect = .{ .x = r.x + r.w - 22, .y = r.y + r.h - 18, .w = 18, .h = 14 };
            try p.rect(m, back, 3, 0);
            try paintRejected(p, .{ .x = m.x + 4, .y = m.y + 2, .w = 10, .h = 10 }, color);
        },
        else => {
            const n: f32 = @floatFromInt(rating.stars());
            const side = 10;
            const m: Rect = .{ .x = r.x + r.w - 4 - (n * side + 6), .y = r.y + r.h - 18, .w = n * side + 6, .h = 14 };
            try p.rect(m, back, 3, 0);
            for (0..rating.stars()) |i| try p.shape(&icons.star, m.x + 3 + @as(f32, @floatFromInt(i)) * side, m.y + 2, side, color);
        },
    }
}

/// A rating as five stars, those given filled and the rest outlined, or a crossed circle when
/// rejected; `side` a star.
pub const Stars = struct {
    rating: Rating,
    color: u32,
    /// The stars not given.
    faint: u32,
    pub const side = 14;
    pub const spacing = 3;
    pub const width = 5 * side + 4 * spacing;
};

pub fn paintStars(v: *const Stars, p: *Painter, a: Rect) Allocator.Error!void {
    const y = a.y + (a.h - Stars.side) / 2;
    if (v.rating == .rejected) return paintRejected(p, .{ .x = a.x + 1, .y = y + 1, .w = Stars.side - 2, .h = Stars.side - 2 }, v.color);
    for (0..5) |i| {
        const x = a.x + @as(f32, @floatFromInt(i)) * (Stars.side + Stars.spacing);
        if (i < v.rating.stars()) try p.shape(&icons.star, x, y, Stars.side, v.color) else try p.shape(&icons.star_outline, x, y, Stars.side, v.faint);
    }
}

/// A circle crossed: set aside.
pub fn paintRejected(p: *Painter, r: Rect, color: u32) Allocator.Error!void {
    try p.rect(r, color, r.w / 2, 1.5);
    const k = r.w * 0.5 * (1 - std.math.sqrt1_2);
    try p.line(.{ .x = r.x + k, .y = r.y + k }, .{ .x = r.x + r.w - k, .y = r.y + r.h - k }, 1.5, color);
}

/// Two sliders, their knobs at different places: the photo has an edit.
fn paintEdited(p: *Painter, r: Rect, back: u32, color: u32) Allocator.Error!void {
    try p.rect(r, back, 3, 0);
    const x0 = r.x + 4;
    const x1 = r.x + r.w - 4;
    for ([_]f32{ 0.35, 0.68 }, [_]f32{ 0.65, 0.3 }) |at, knob| {
        const y = r.y + r.h * at;
        try p.line(.{ .x = x0, .y = y }, .{ .x = x1, .y = y }, 1, color);
        const kx = x0 + (x1 - x0) * knob;
        try p.rect(.{ .x = kx - 1.5, .y = y - 2, .w = 3, .h = 4 }, color, 1, 0);
    }
}

/// A picture's frame crossed out: the file cannot be read.
fn paintUnreadable(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const s = @min(a.w, a.h) * 0.3;
    const r: Rect = .{ .x = a.x + (a.w - s) / 2, .y = a.y + (a.h - s) / 2, .w = s, .h = s };
    try p.rect(r, color, 3, 1.5);
    try p.line(.{ .x = r.x, .y = r.y + r.h }, .{ .x = r.x + r.w, .y = r.y }, 1.5, color);
}

/// A camera's outline: the camera's own preview stands in.
fn paintCamera(p: *Painter, r: Rect, back: u32, color: u32) Allocator.Error!void {
    try p.rect(r, back, 3, 0);
    const body: Rect = .{ .x = r.x + 3, .y = r.y + 4, .w = r.w - 6, .h = r.h - 7 };
    try p.rect(body, color, 1.5, 1);
    try p.rect(.{ .x = body.x + body.w * 0.3, .y = body.y - 2, .w = body.w * 0.35, .h = 2 }, color, 0.5, 0);
    const d = body.h * 0.6;
    try p.rect(.{ .x = body.x + (body.w - d) / 2, .y = body.y + (body.h - d) / 2, .w = d, .h = d }, color, d / 2, 1);
}

/// A folder: its tab and its body, outlined.
fn paintFolder(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const fw = @min(a.w * 0.5, 92);
    const fh = fw * 0.72;
    const x = a.x + (a.w - fw) / 2;
    const y = a.y + (a.h - fh) / 2;
    try p.rect(.{ .x = x, .y = y, .w = fw * 0.42, .h = fh * 0.22 }, color, 3, 1.5);
    try p.rect(.{ .x = x, .y = y + fh * 0.14, .w = fw, .h = fh * 0.86 }, color, 4, 1.5);
}

test {
    _ = @import("tests/grid_test.zig");
}
