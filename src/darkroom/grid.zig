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
const sources = @import("sources.zig");
const timeline = @import("bz_library").timeline;

/// How the Library lays its photos out (the bottom bar's buttons).
pub const View = bz_ui.shell.LibraryView;

/// A cell's sizes, logical pixels, for thumbnails `box` wide: the box the thumbnail is fitted
/// in (5:4), the name under it when `names`.
pub const Cell = struct {
    box: f32,
    names: bool = true,

    pub fn boxHeight(c: Cell) f32 {
        return @round(c.box * 0.8);
    }
    pub fn width(c: Cell) f32 {
        return c.box + 2 * pad;
    }
    /// Under the picture: the name and the space above it.
    pub fn label(c: Cell) f32 {
        return if (c.names) 4 + name_height else 0;
    }
    pub fn height(c: Cell) f32 {
        return pad + c.boxHeight() + c.label() + pad;
    }
};

/// Thumbnail widths the bottom bar's slider gives, logical pixels.
pub const min_box = bz_ui.shell.thumb_min;
pub const max_box = bz_ui.shell.thumb_max;
pub const default_box = bz_ui.shell.thumb_default;
pub const pad = 6;
const name_height = 16;
pub const gap = 8;
/// The shape a photo is given until its thumbnail says (width over height).
pub const default_aspect: f32 = 4.0 / 3.0;
/// The narrowest and widest shapes laid out as they are; past them a photo is fitted in.
const min_aspect: f32 = 0.33;
const max_aspect: f32 = 4;

pub const Action = union(enum) {
    none,
    /// The photo at this index of the list opened.
    open: usize,
    /// Into the folder at this index of the list.
    into: usize,
    /// The entry at this index pressed with the right button (picked first if it was not):
    /// its menu.
    menu: usize,
    /// The empty space pressed with the right button: the folder's own menu.
    space_menu,
    /// The folder of the timeline's outing at this index asked for.
    folder: usize,
    /// The photo at this index given this rating, by its stars under the pointer.
    rate: struct { i: usize, rating: Rating },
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

/// Every cell's rectangle when the cells are not all of one size: rows of one height each,
/// as wide as the view, the photos side by side in their own shapes (`rows`); or columns of
/// one width, each photo going to the shortest (`columns`). In the content's logical pixels.
pub const Placed = struct {
    view: View,
    rects: []Rect,
    /// Each span's top (its header's), then the bottom of the last.
    tops: []f32,
    /// Rows: each row's cells, in order, and each span's first row (then the rows in all).
    rows: []Span = &.{},
    first_row: []usize = &.{},
    /// Columns: each cell's column.
    col: []u16 = &.{},
    cols: usize = 1,
};

/// The rectangles of `count` cells (`shapes` their shapes, width over height) in `sections`
/// (none: one run), laid out `view` (rows or columns) across `width`, `c` the cells' size.
pub fn place(a: Allocator, view: View, sections: []const Library.Section, count: usize, width: f32, c: Cell, head: f32, shapes: []const f32) Allocator.Error!*Placed {
    std.debug.assert(view != .grid);
    std.debug.assert(shapes.len >= count);
    const spans = if (sections.len > 0) sections.len else 1;
    const out = try a.create(Placed);
    out.* = .{ .view = view, .rects = try a.alloc(Rect, count), .tops = try a.alloc(f32, spans + 1) };
    var rows: std.ArrayList(Span) = .empty;
    if (view == .rows) out.first_row = try a.alloc(usize, spans + 1);
    if (view == .columns) {
        out.col = try a.alloc(u16, count);
        out.cols = @min(columns(width, c.width()), 64);
    }
    const extra = 2 * pad + c.label();
    const room = @max(width, c.width());
    var heights: [64]f32 = undefined;
    var y: f32 = 0;
    for (0..spans) |k| {
        const s: Span = if (sections.len > 0) .{ .first = sections[k].first, .count = sections[k].count } else .{ .first = 0, .count = count };
        const end = @min(s.first + s.count, count);
        out.tops[k] = y;
        y += head;
        switch (view) {
            .grid => unreachable,
            .rows => {
                out.first_row[k] = rows.items.len;
                const target = c.boxHeight();
                var i = s.first;
                while (i < end) {
                    var j = i;
                    var sum: f32 = 0;
                    var full = false;
                    while (j < end) {
                        sum += shapeOf(shapes[j]);
                        j += 1;
                        if (sum * target + rowFixed(j - i) >= room) {
                            full = true;
                            break;
                        }
                    }
                    // A full row is brought to the view's width; the last one keeps the height.
                    const h = if (full) @max(@floor((room - rowFixed(j - i)) / sum), 8) else target;
                    var x: f32 = 0;
                    for (i..j) |n| {
                        var cw = @floor(shapeOf(shapes[n]) * h) + 2 * pad;
                        if (full and n + 1 == j) cw = @max(room - x, 2 * pad + 1);
                        out.rects[n] = .{ .x = x, .y = y, .w = cw, .h = h + extra };
                        x += cw + gap;
                    }
                    try rows.append(a, .{ .first = i, .count = j - i });
                    y += h + extra + gap;
                    i = j;
                }
            },
            .columns => {
                const n = out.cols;
                const cw = @floor((room - @as(f32, @floatFromInt(n - 1)) * gap) / @as(f32, @floatFromInt(n)));
                for (heights[0..n]) |*v| v.* = y;
                for (s.first..end) |i| {
                    var col: usize = 0;
                    for (heights[0..n], 0..) |v, m| if (v < heights[col]) {
                        col = m;
                    };
                    const h = @round((cw - 2 * pad) / shapeOf(shapes[i]));
                    out.rects[i] = .{ .x = @as(f32, @floatFromInt(col)) * (cw + gap), .y = heights[col], .w = cw, .h = h + extra };
                    out.col[i] = @intCast(col);
                    heights[col] += h + extra + gap;
                }
                for (heights[0..n]) |v| y = @max(y, v);
            },
        }
    }
    out.tops[spans] = y;
    if (view == .rows) {
        out.first_row[spans] = rows.items.len;
        out.rows = rows.items;
    }
    return out;
}

/// Room a row of `n` cells takes besides their pictures.
fn rowFixed(n: usize) f32 {
    const f: f32 = @floatFromInt(n);
    return f * 2 * pad + (f - 1) * gap;
}

/// A shape within the bounds laid out.
fn shapeOf(aspect: f32) f32 {
    return if (std.math.isFinite(aspect)) std.math.clamp(aspect, min_aspect, max_aspect) else default_aspect;
}

/// Where the cells lie: in rows `cols` wide (or as `placed` says); on the timeline each outing
/// begins a row of its own under its header. In the content's logical pixels.
pub const Layout = struct {
    /// The timeline's outings; none: the entries are one run.
    sections: []const Library.Section = &.{},
    count: usize,
    cols: usize,
    cell: Cell,
    header: f32 = 0,
    /// Rows of one height or columns: every cell's rectangle; null: cells of one size.
    placed: ?*const Placed = null,

    pub fn of(lib: *const Library, cols: usize, c: Cell) Layout {
        if (lib.timeline and lib.sections.items.len > 0) return .{ .sections = lib.sections.items, .count = lib.entries.items.len, .cols = cols, .cell = c, .header = header_height };
        return .{ .count = lib.entries.items.len, .cols = cols, .cell = c };
    }

    /// The layout of `lib`'s cells `view` across `width`, `shapes` their shapes.
    pub fn build(a: Allocator, lib: *const Library, view: View, width: f32, c: Cell, shapes: []const f32) Allocator.Error!Layout {
        var l: Layout = .of(lib, columns(width, c.width()), c);
        if (view != .grid) l.placed = try place(a, view, l.sections, l.count, width, c, l.header, shapes);
        return l;
    }

    pub fn spans(l: Layout) usize {
        return if (l.sections.len > 0) l.sections.len else 1;
    }

    pub fn span(l: Layout, k: usize) Span {
        if (l.sections.len == 0) return .{ .first = 0, .count = l.count };
        const s = l.sections[k];
        return .{ .first = s.first, .count = s.count };
    }

    /// A row's height in the cells of one size.
    pub fn rowHeight(l: Layout) f32 {
        return l.cell.height() + gap;
    }

    fn colsNow(l: Layout) usize {
        return @max(l.cols, 1);
    }

    fn columnsView(l: Layout) bool {
        return if (l.placed) |p| p.view == .columns else false;
    }

    pub fn rowsIn(l: Layout, k: usize) usize {
        if (l.placed) |p| return if (p.view == .rows) p.first_row[k + 1] - p.first_row[k] else 0;
        return (l.span(k).count + l.colsNow() - 1) / l.colsNow();
    }

    pub fn spanHeight(l: Layout, k: usize) f32 {
        if (l.placed) |p| return p.tops[k + 1] - p.tops[k];
        return l.header + @as(f32, @floatFromInt(l.rowsIn(k))) * l.rowHeight();
    }

    /// The top of the span `k` (its header's).
    pub fn spanTop(l: Layout, k: usize) f32 {
        if (l.placed) |p| return p.tops[@min(k, l.spans())];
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
        if (l.placed) |p| {
            var lo: usize = 0;
            var hi: usize = l.spans();
            while (lo + 1 < hi) {
                const mid = (lo + hi) / 2;
                if (p.tops[mid] <= y) lo = mid else hi = mid;
            }
            return lo;
        }
        var top: f32 = 0;
        for (0..l.spans()) |k| {
            top += l.spanHeight(k);
            if (y < top) return k;
        }
        return l.spans() - 1;
    }

    /// The cell `i`'s rectangle.
    pub fn cellRect(l: Layout, i: usize) Rect {
        if (l.placed) |p| return p.rects[i];
        const k = l.spanOf(i);
        const at = i -| l.span(k).first;
        const col: f32 = @floatFromInt(at % l.colsNow());
        const row: f32 = @floatFromInt(at / l.colsNow());
        return .{ .x = col * (l.cell.width() + gap), .y = l.spanTop(k) + l.header + row * l.rowHeight(), .w = l.cell.width(), .h = l.cell.height() };
    }

    /// The rows in all, counted from the first (none in columns).
    pub fn rowCount(l: Layout) usize {
        if (l.placed) |p| return p.rows.len;
        var n: usize = 0;
        for (0..l.spans()) |k| n += l.rowsIn(k);
        return n;
    }

    /// The first row of the span `k`, counted from the first.
    pub fn firstRow(l: Layout, k: usize) usize {
        if (l.placed) |p| return if (p.view == .rows) p.first_row[k] else 0;
        var n: usize = 0;
        for (0..k) |j| n += l.rowsIn(j);
        return n;
    }

    /// The cells of the row `row`, counted from the first.
    pub fn rowBounds(l: Layout, row: usize) Span {
        if (l.placed) |p| return if (row < p.rows.len) p.rows[row] else .{ .first = l.count, .count = 0 };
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
        if (l.placed) |p| {
            var lo: usize = 0;
            var hi: usize = p.rows.len;
            while (lo + 1 < hi) {
                const mid = (lo + hi) / 2;
                if (p.rows[mid].first <= i) lo = mid else hi = mid;
            }
            return lo;
        }
        const k = l.spanOf(i);
        return l.firstRow(k) + (i -| l.span(k).first) / l.colsNow();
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
        if (l.placed) |pl| {
            const end = @min(s.first + s.count, l.count);
            // The cell holding the point, else the nearest.
            var best = s.first;
            var far = std.math.inf(f32);
            for (s.first..end) |i| {
                const r = pl.rects[i];
                const dx = @max(r.x - p.x, 0, p.x - (r.x + r.w));
                const dy = @max(r.y - p.y, 0, p.y - (r.y + r.h + gap));
                const d = dx * dx + dy * dy;
                if (d < far) {
                    far = d;
                    best = i;
                    if (d == 0) break;
                }
            }
            const r = pl.rects[best];
            return .{ .i = best, .frac = std.math.clamp((p.y - r.y) / (r.h + gap), 0, 1) };
        }
        const rh = l.rowHeight();
        const row_f = @floor(in_span / rh);
        const frac = std.math.clamp((in_span - row_f * rh) / rh, 0, 1);
        const row: usize = @min(@as(usize, @intFromFloat(@min(row_f, 1e9))), l.rowsIn(k) - 1);
        const col_f = @max(@floor(p.x / (l.cell.width() + gap)), 0);
        const col: usize = @min(@as(usize, @intFromFloat(@min(col_f, 1e9))), l.colsNow() - 1);
        return .{ .i = @min(s.first + row * l.colsNow() + col, s.first + s.count - 1), .frac = frac };
    }

    /// Where a key moves the choice, `page` rows a screen; null: not a key that moves it.
    /// Nothing chosen: the first. Up and down keep the column (in rows of one height, the
    /// place across), to a shorter row's last cell.
    pub fn moved(l: Layout, chosen: ?usize, key: platform.Key, page: usize) ?usize {
        if (l.count == 0) return null;
        const last = l.count - 1;
        const at = chosen orelse return switch (key) {
            .left, .right, .up, .down, .home, .page_up, .page_down => 0,
            .end => last,
            else => null,
        };
        const c = @min(at, last);
        const step = @max(page, 1);
        if (l.columnsView()) return switch (key) {
            .left => c -| 1,
            .right => @min(c + 1, last),
            .up => l.vertical(c, false),
            .down => l.vertical(c, true),
            .home => 0,
            .end => last,
            .page_up, .page_down => blk: {
                var to = c;
                for (0..step) |_| to = l.vertical(to, key == .page_down);
                break :blk to;
            },
            else => null,
        };
        const row = l.rowOf(c);
        const rows = l.rowCount();
        return switch (key) {
            .left => c -| 1,
            .right => @min(c + 1, last),
            .up => if (row > 0) l.inRow(row - 1, c) else c,
            .down => if (row + 1 < rows) l.inRow(row + 1, c) else c,
            .home => 0,
            .end => last,
            .page_up => l.inRow(row -| step, c),
            .page_down => blk: {
                // Past the end: the last row; when it lacks the column, the row above if
                // that one holds it.
                var to = @min(row + step, rows - 1);
                if (l.placed == null) {
                    const col = c - l.rowBounds(row).first;
                    if (to == rows - 1 and to > row + 1 and col >= l.rowBounds(to).count and col < l.rowBounds(to - 1).count) to -= 1;
                }
                break :blk l.inRow(to, c);
            },
            else => null,
        };
    }

    /// The cell of the row `row` under the cell `from`: at its column, else that row's last;
    /// in rows of one height, the one nearest across.
    fn inRow(l: Layout, row: usize, from: usize) usize {
        const b = l.rowBounds(row);
        if (b.count == 0) return from;
        if (l.placed) |p| {
            const r = p.rects[from];
            const centre = r.x + r.w / 2;
            var best = b.first;
            var far = std.math.inf(f32);
            for (b.first..b.first + b.count) |i| {
                const q = p.rects[i];
                const d = @abs(q.x + q.w / 2 - centre);
                if (d < far) {
                    far = d;
                    best = i;
                }
            }
            return best;
        }
        const col = from - l.rowBounds(l.rowOf(from)).first;
        return b.first + @min(col, b.count -| 1);
    }

    /// In columns: the cell above (or below) `i` in its column; past its outing's end, the
    /// next outing's in that column, else its nearest end.
    fn vertical(l: Layout, i: usize, down: bool) usize {
        const p = l.placed.?;
        const k = l.spanOf(i);
        const s = l.span(k);
        const col = p.col[i];
        if (down) {
            for (i + 1..s.first + s.count) |j| if (p.col[j] == col) return j;
            if (k + 1 >= l.spans()) return i;
            const n = l.span(k + 1);
            for (n.first..n.first + n.count) |j| if (p.col[j] == col) return j;
            return if (n.count > 0) n.first else i;
        }
        var j = i;
        while (j > s.first) {
            j -= 1;
            if (p.col[j] == col) return j;
        }
        if (k == 0) return i;
        const n = l.span(k - 1);
        j = n.first + n.count;
        while (j > n.first) {
            j -= 1;
            if (p.col[j] == col) return j;
        }
        return if (n.count > 0) n.first + n.count - 1 else i;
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
    const r = new.cellRect(under.i);
    return @max(r.y + under.frac * (r.h + gap) - at, 0);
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
    view: View = .grid,
    /// Each photo's name under it.
    names: bool = true,
    /// Behind the cells (the darkroom's backdrop): the names are light or dark to be read on it.
    backdrop: u32 = 0xff767676,
    /// Set to the entry under the pointer, if any.
    hovered: ?*?usize = null,
    /// Photos dragged from a cell: followed here.
    drag: ?*Drag = null,
    /// The photos marked (by absolute path): a ribbon on each.
    marked: ?*const std.StringHashMapUnmanaged(void) = null,
    /// The photos waiting to be exported (by absolute path): an arrow out of a tray on each.
    waiting: ?*const std.StringHashMapUnmanaged(void) = null,
    /// Photos dragged over a cell show where they would go (a gallery's own order).
    reorder: bool = false,
};

/// Photos dragged out of the grid: a cell held and moved.
pub const Drag = struct {
    /// The cell the drag began on, while held.
    from: ?usize = null,
    /// That cell's element: held all along, drawn or scrolled out of view.
    cell: Id = .none,
    /// The cell under the pointer, and whether the pointer is past its middle.
    over: ?usize = null,
    after: bool = false,
    /// The folder's cell under the pointer: they would go in it.
    into: ?usize = null,
    /// Given up (Esc) with the button still held: nothing until it is let go of.
    off: bool = false,
    /// Let go of in this frame (at `over`, if any).
    dropped: bool = false,

    pub fn on(d: Drag) bool {
        return d.from != null and !d.off;
    }
};

/// Moved this far from where it was pressed, a held cell is dragged.
const drag_start = 8;

/// Each entry's shape, width over height, as its thumbnail has it: a folder the box's, a photo
/// not known yet the shape most of the known ones have (else `default_aspect`).
pub fn aspects(a: Allocator, lib: *const Library, th: *const Thumbnails) Allocator.Error![]f32 {
    const entries = lib.entries.items;
    const out = try a.alloc(f32, entries.len);
    var folders: usize = 0;
    while (folders < entries.len and entries[folders].folder) folders += 1;
    for (entries, 0..) |e, i| {
        out[i] = std.math.nan(f32);
        if (e.folder) {
            out[i] = 1.25;
            continue;
        }
        const x = th.peek(i - folders) orelse continue;
        const h = x.have orelse continue;
        if (h.width == 0 or h.height == 0) continue;
        out[i] = @as(f32, @floatFromInt(h.width)) / @as(f32, @floatFromInt(h.height));
    }
    fillUnknown(out);
    return out;
}

/// The shapes not known (NaN) given the usual one: of the known shapes, the last of the
/// orientation most of them have; none known, `default_aspect`.
pub fn fillUnknown(shapes: []f32) void {
    var wide: usize = 0;
    var tall: usize = 0;
    var last_wide = default_aspect;
    var last_tall = 1 / default_aspect;
    for (shapes) |v| {
        if (std.math.isNan(v)) continue;
        if (v >= 1) {
            wide += 1;
            last_wide = v;
        } else {
            tall += 1;
            last_tall = v;
        }
    }
    const usual = if (tall > wide) last_tall else last_wide;
    for (shapes) |*v| if (std.math.isNan(v.*)) {
        v.* = usual;
    };
}

/// The folder's cells in a scrolled view, or the timeline's under their outings' headers;
/// `th`'s folder holds the list's photos in order (they follow its folders). A click picks a
/// cell, with Ctrl one more, with Shift a range; a rectangle dragged on the empty space picks
/// what it meets; Ctrl and the wheel, or a pinch, change `box` (the thumbnails' width). The
/// chosen cell is brought into view when `reveal` is set (then cleared). The outing at the
/// top keeps its header there.
pub fn grid(ui: *Ui, id: Id, lib: *Library, th: *Thumbnails, box: *f32, reveal: *bool, o: Options) Ui.Error!Action {
    var action: Action = .none;
    const a = ui.arena();
    const entries = lib.entries.items;
    var folders: usize = 0;
    while (folders < entries.len and entries[folders].folder) folders += 1;
    const view = ui.interaction(id);
    const shapes = try aspects(a, lib, th);
    if (o.drag) |dg| {
        if (dg.dropped) dg.* = .{};
        dg.over = null;
        dg.into = null;
        if (dg.from != null) {
            const held = ui.interaction(dg.cell);
            if (held.released and !dg.off) dg.dropped = true else if (!held.held) dg.* = .{};
        }
    }
    var c: Cell = .{ .box = std.math.clamp(box.*, min_box, max_box), .names = o.names };
    const across = (if (view.rect) |r| r.w else c.width()) - 4;
    var l: Layout = try .build(a, lib, o.view, across, c, shapes);

    // Ctrl and the wheel, or a pinch, size the cells; the one under the pointer stays there.
    if (view.rect) |r| {
        var to = c.box;
        if (view.mods.ctrl and (view.scroll.y != 0 or view.steps.y != 0)) to = sized(to, view.pushed_steps.y, view.pushed.y);
        if (ui.zoom()) |z| if (r.contains(.{ .x = z.pos.x, .y = z.pos.y })) {
            to = std.math.clamp(@round(to * z.factor), min_box, max_box);
        };
        if (to != c.box) {
            const n: Cell = .{ .box = to, .names = o.names };
            const nl: Layout = try .build(a, lib, o.view, across, n, shapes);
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
    if (reveal.*) if (lib.selected) |i| if (i < entries.len) {
        reveal.* = false;
        const cr = l.cellRect(i);
        // The first row of an outing shows its header too.
        const k = l.spanOf(i);
        const top = if (cr.y <= l.spanTop(k) + l.header + 0.5) cr.y - l.header else cr.y;
        try w.scrollReveal(ui, id, top, cr.y + cr.h + gap);
    };
    if (o.scroll_to) |want| if (want.*) |k| {
        want.* = null;
        if (k < l.spans()) try w.scrollSet(ui, id, l.spanTop(k));
    };

    // A rectangle on the empty space (the cells take their own presses).
    const band_id = Id.from(id, @src(), 0);
    const bin = ui.interaction(band_id);
    const band = try ui.state(Band, band_id, .{});
    if (bin.pressed and bin.button == .right) action = .space_menu;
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
            for (0..l.spans()) |k| {
                const top = l.spanTop(k);
                if (top > span.y + span.h) break;
                if (top + l.spanHeight(k) < span.y) continue;
                const s = l.span(k);
                for (s.first..@min(s.first + s.count, l.count)) |i| if (meets(span, l.cellRect(i))) lib.bandPick(i);
            }
        };
        if (!bin.held) band.on = false;
    }

    th.nextRound();
    try ui.open(band_id, .{ .width = .fill, .height = .fill, .hit = true, .clip = true });
    const sc = try w.scroll(ui, id, .{ .padding = .{ .bottom = 12 }, .ctrl_passes = true });
    const top_span: ?usize = if (l.header > 0) l.spanAtY(sc.offset + 1) else null;
    if (o.top) |out| out.* = top_span;
    if (o.hovered) |out| out.* = null;
    var draw: Draw = .{ .ui = ui, .id = id, .lib = lib, .th = th, .l = l, .folders = folders, .o = o, .action = &action };
    // Only what is in view is written, between spacers.
    const from_y = sc.offset - 64;
    const to_y = sc.offset + @max(sc.view, 64) + 64;
    var written: f32 = 0;
    for (0..l.spans()) |k| {
        const y = l.spanTop(k);
        const sh = l.spanHeight(k);
        if (y + sh < from_y or y > to_y) continue;
        if (l.header > 0 and y + l.header >= from_y and y <= to_y) {
            if (y > written) try ui.leaf(.none, .{ .width = .fill, .height = .px(y - written) });
            if (try header(ui, Id.from(id, @src(), k), lib, k, o.today, o.backdrop)) action = .{ .folder = k };
            written = y + l.header;
        }
        if (l.columnsView()) {
            try draw.columnsOf(k, &written, from_y, to_y);
            continue;
        }
        const first = l.firstRow(k);
        for (first..first + l.rowsIn(k)) |row| {
            const b = l.rowBounds(row);
            const rr = l.cellRect(b.first);
            if (rr.y + rr.h + gap < from_y) continue;
            if (rr.y > to_y) break;
            if (rr.y > written) try ui.leaf(.none, .{ .width = .fill, .height = .px(rr.y - written) });
            written = rr.y + rr.h + gap;
            try ui.open(.none, .{ .direction = .row, .gap = gap, .padding = .{ .bottom = gap } });
            defer ui.close();
            for (b.first..b.first + b.count) |i| try draw.one(i);
            try seriesLines(ui, lib, l, b);
        }
    }
    // What is dragged is held by its cell: out of view, something stands for it.
    if (o.drag) |dg| if (dg.from != null and !draw.source_drawn) try ui.leaf(dg.cell, .{ .hit = true });
    const total = l.total();
    if (total > written) try ui.leaf(.none, .{ .width = .fill, .height = .px(total - written) });
    try sc.end();
    // The outing at the top keeps its header in view, pushed up by the next one's.
    if (top_span) |k| if (sc.offset > l.spanTop(k) + 0.5) {
        const next = if (k + 1 < l.spans()) l.spanTop(k + 1) - sc.offset else std.math.inf(f32);
        const at = @min(0, next - l.header);
        try ui.open(.none, .{
            .width = .px(@max(across, 1)),
            .height = .px(l.header),
            .fill = o.backdrop,
            .clip = true,
            .float = .{ .within = true, .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start }, .offset = .{ .x = 0, .y = at } },
        });
        if (try header(ui, Id.from(id, @src(), k), lib, k, o.today, o.backdrop)) action = .{ .folder = k };
        ui.close();
    };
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
            .float = .{ .within = true, .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start }, .offset = .{ .x = span.x, .y = top } },
        });
    }
    ui.close();
    return action;
}

/// What writing the cells needs.
const Draw = struct {
    ui: *Ui,
    id: Id,
    lib: *Library,
    th: *Thumbnails,
    l: Layout,
    folders: usize,
    o: Options,
    action: *Action,
    /// The cell a drag began on was written this frame.
    source_drawn: bool = false,

    /// The cell `i`, and what was done to it.
    fn one(d: *Draw, i: usize) Ui.Error!void {
        const ui = d.ui;
        const lib = d.lib;
        const e = lib.entries.items[i];
        const entry = if (e.folder) null else d.th.drawn(i - d.folders);
        const cid = cellId(d.id, e.name);
        const r = d.l.cellRect(i);
        const pic: [2]f32 = if (d.l.placed == null) .{ d.l.cell.box, d.l.cell.boxHeight() } else .{ r.w - 2 * pad, r.h - 2 * pad - d.l.cell.label() };
        const scale = ui.geometry.scale.factor();
        const marked = if (d.o.marked) |m| (!e.folder and m.contains(try lib.pathOf(ui.arena(), i))) else false;
        const waiting = if (d.o.waiting) |m| (!e.folder and m.count() > 0 and m.contains(try lib.pathOf(ui.arena(), i))) else false;
        switch (try cell(ui, cid, d.th.gpa, lib, i, entry, d.th.camera_only, scale, .{ .w = r.w, .h = r.h, .pic = pic, .names = d.o.names, .backdrop = d.o.backdrop, .marked = marked, .waiting = waiting, .target = e.folder and d.dropsIn(cid) })) {
            .none => {},
            .clicked => {
                const m = ui.interaction(cid).mods;
                if (m.shift) lib.extend(i, m.ctrl) else if (m.ctrl) lib.toggle(i) else lib.choose(i);
            },
            .opened => {
                lib.choose(i);
                d.action.* = if (e.folder) .{ .into = i } else .{ .open = i };
            },
            .menu => {
                if (!lib.isPicked(i)) lib.choose(i) else lib.moveTo(i);
                d.action.* = .{ .menu = i };
            },
            .rate => |given| d.action.* = .{ .rate = .{ .i = i, .rating = given } },
            .series => {
                lib.choose(i);
                _ = try lib.toggleSeries(i);
                ui.requestFrame();
            },
        }
        if (d.o.hovered) |out| if (ui.interaction(cid).hovered) {
            out.* = i;
        };
        if (d.o.drag) |dg| try d.dragging(dg, cid, i);
    }

    /// A photo's cell held and moved begins a drag (the photos picked, or this one); the cell
    /// under the pointer followed; where it was let go of told.
    fn dragging(d: *Draw, dg: *Drag, cid: Id, i: usize) Ui.Error!void {
        const ui = d.ui;
        const in = ui.interaction(cid);
        if (dg.from != null and dg.cell == cid) d.source_drawn = true;
        const p = ui.pointerPos() orelse return;
        if (dg.off) return;
        if (in.held and in.button == .left and !d.lib.entries.items[i].folder and dg.from == null) {
            if (@abs(p.x - in.press.x) + @abs(p.y - in.press.y) >= drag_start) {
                dg.from = i;
                dg.cell = cid;
                d.source_drawn = true;
                if (!d.lib.isPicked(i)) d.lib.choose(i);
            }
        }
        if (dg.from == null or !d.inView(p)) return;
        const r = in.rect orelse return;
        if (!r.contains(p)) return;
        if (d.lib.entries.items[i].folder) {
            // They would go in it.
            dg.into = i;
            return;
        }
        dg.over = i;
        dg.after = p.x > r.x + r.w / 2;
        if (!d.o.reorder) return;
        // Where the photos would go: a line at the cell's side.
        const t = &ui.theme;
        const x = if (dg.after) r.x + r.w + gap / 2 - 1.5 else r.x - gap / 2 - 1.5;
        try ui.leaf(.none, .{ .width = .px(3), .height = .px(r.h), .fill = t.accent, .radius = 1.5, .float = .{ .within = true, .anchor = .{ .rect = .{ .x = x, .y = r.y, .w = 3, .h = r.h } }, .at = .{ .start, .start }, .pivot = .{ .start, .start } } });
    }

    /// Photos dragged are over the folder's cell `cid`.
    fn dropsIn(d: *Draw, cid: Id) bool {
        const dg = d.o.drag orelse return false;
        if (!dg.on()) return false;
        const r = d.ui.interaction(cid).rect orelse return false;
        const p = d.ui.pointerPos() orelse return false;
        return r.contains(p) and d.inView(p);
    }

    /// `p` is on the grid: a cell cut by its edge goes on under what is above or below it.
    fn inView(d: *Draw, p: Ui.Point) bool {
        const r = d.ui.interaction(d.id).rect orelse return false;
        return r.contains(p);
    }

    /// The span `k`'s cells in columns, those in view.
    fn columnsOf(d: *Draw, k: usize, written: *f32, from_y: f32, to_y: f32) Ui.Error!void {
        const ui = d.ui;
        const l = d.l;
        const p = l.placed.?;
        const s = l.span(k);
        const body = l.spanTop(k) + l.header;
        const end = l.spanTop(k + 1);
        if (end <= body) return;
        if (body > written.*) try ui.leaf(.none, .{ .width = .fill, .height = .px(body - written.*) });
        written.* = end;
        try ui.open(.none, .{ .direction = .row, .gap = gap, .height = .px(end - body) });
        defer ui.close();
        const last = @min(s.first + s.count, l.count);
        for (0..p.cols) |col| {
            var cw: f32 = 0;
            for (s.first..last) |i| if (p.col[i] == col) {
                cw = p.rects[i].w;
                break;
            };
            if (cw == 0) continue;
            try ui.open(.none, .{ .direction = .column, .width = .px(cw) });
            defer ui.close();
            var y = body;
            for (s.first..last) |i| {
                if (p.col[i] != col) continue;
                const r = p.rects[i];
                if (r.y + r.h < from_y) continue;
                if (r.y > to_y) break;
                if (r.y > y) try ui.leaf(.none, .{ .width = .fill, .height = .px(r.y - y) });
                try d.one(i);
                y = r.y + r.h;
            }
        }
    }
};

/// An outing's header: its day, its photos counted, the date in full when the day is named
/// otherwise, and the folder most of it is in (a click goes there). True when that was clicked.
fn header(ui: *Ui, id: Id, lib: *const Library, k: usize, today: i64, backdrop: u32) Ui.Error!bool {
    const t = &ui.theme;
    const s = lib.sections.items[k];
    const ink = inkOn(backdrop);
    try ui.open(.none, .{ .width = .fill, .height = .px(header_height), .direction = .row, .gap = 10, .align_y = .end, .padding = .{ .bottom = 10, .left = 2 }, .clip = true });
    defer ui.close();
    const color = if (s.connected) ink.text else ink.dim;
    try ui.open(.none, .{ .direction = .row, .gap = 2 });
    try ui.text(.none, if (s.dated()) try days.title(ui, timeline.dayOf(s.start), today) else .{ .str = .timeline_undated }, .{ .size = t.text_size + 3, .weight = .semibold, .color = color });
    try ui.textIn(.none, .{ .data = try ui.print("{d}", .{s.photos}) }, .{ .size = t.text_size - 3, .color = ink.dim }, .{ .padding = .{ .bottom = 8 } });
    ui.close();
    if (s.dated()) if (try days.full(ui, timeline.dayOf(s.start), today)) |full| {
        try ui.text(.none, full, .{ .size = t.text_size, .color = ink.dim });
    };
    // A day of more than one outing: when each was.
    if (s.dated() and sharesDay(lib.sections.items, k)) try ui.text(.none, .{ .data = try days.hours(ui, s.start, s.end) }, .{ .size = t.text_size, .color = ink.dim });
    if (s.folder.len == 0) return false;
    const in = ui.interaction(id);
    const name = std.fs.path.basename(s.folder);
    try ui.text(.none, .{ .data = "·" }, .{ .size = t.text_size, .color = ink.dim });
    try ui.textIn(id, .{ .data = if (name.len > 0) name else s.folder }, .{
        .size = t.text_size,
        .color = if (in.hovered) ink.text else ink.dim,
    }, .{ .hit = true, .focusable = true, .border = w.ring(in), .border_color = t.focus, .radius = 3, .paint = try ui.paintWith(u32, if (in.hovered) ink.text else ink.dim, paintUnderline) });
    try w.tooltip(ui, id, try ui.format(.timeline_folder_tip, &.{s.folder}));
    return (in.clicks == 1 and in.button == .left) or w.activates(ui, id);
}

/// Whether the outing `k` began on the day another one next to it began on.
pub fn sharesDay(sections: []const Library.Section, k: usize) bool {
    const day = timeline.dayOf(sections[k].start);
    if (k > 0 and sections[k - 1].dated() and timeline.dayOf(sections[k - 1].start) == day) return true;
    return k + 1 < sections.len and sections[k + 1].dated() and timeline.dayOf(sections[k + 1].start) == day;
}

/// Text colours that read on `back`: light on a dark or middle grey, dark on a light one.
pub const Ink = struct { text: u32, dim: u32 };

pub fn inkOn(back: u32) Ink {
    const r: f32 = @floatFromInt((back >> 16) & 0xff);
    const g: f32 = @floatFromInt((back >> 8) & 0xff);
    const b: f32 = @floatFromInt(back & 0xff);
    const luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return if (luma > 150) .{ .text = 0xff1a1a1a, .dim = 0xff3a3a3a } else .{ .text = 0xfff2f2f2, .dim = 0xffd0d0d0 };
}

/// A link's line under its words.
fn paintUnderline(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x, .y = a.y + a.h - 2, .w = a.w, .h = 1 }, (color.* & 0x00ffffff) | 0x99000000, 0, 0);
}

/// The grid's columns and rows a screen as last laid out, for the keys.
pub fn layout(ui: *Ui, id: Id, lib: *const Library, th: *const Thumbnails, c: Cell, view: View) Allocator.Error!struct { layout: Layout, page: usize } {
    const r = ui.interaction(id).rect orelse return .{ .layout = .of(lib, 1, c), .page = 1 };
    const rows: usize = @intFromFloat(@max(@floor(r.h / (c.height() + gap)), 1));
    const a = ui.arena();
    return .{ .layout = try .build(a, lib, view, r.w - 4, c, try aspects(a, lib, th)), .page = rows };
}

const Pressed = union(enum) { none, clicked, opened, menu, rate: Rating, series };

/// Over each open series' frames in the row `b`, one accent line from its first to its last.
fn seriesLines(ui: *Ui, lib: *const Library, l: Layout, b: Span) Ui.Error!void {
    const entries = lib.entries.items;
    const x0 = l.cellRect(b.first).x;
    var i = b.first;
    const end = b.first + b.count;
    while (i < end) {
        const st = entries[i].stack;
        if (!st.opened()) {
            i += 1;
            continue;
        }
        var j = i + 1;
        while (j < end and entries[j].stack.opened() and entries[j].series == entries[i].series) j += 1;
        const from = l.cellRect(i);
        const to = l.cellRect(j - 1);
        try ui.leaf(.none, .{
            .width = .px(to.x + to.w - from.x - 2 * pad),
            .height = .px(3),
            .radius = 1.5,
            .fill = ui.theme.accent,
            .float = .{ .within = true, .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start }, .offset = .{ .x = from.x - x0 + pad, .y = 1 } },
        });
        i = j;
    }
}

/// A series' kind in words: "Bracket", "Burst".
fn seriesName(kind: @import("bz_raw").modes.Series.Kind) bz_ui.Str {
    return switch (kind) {
        .bracket => .filters_mode_bracket,
        .burst => .filters_mode_burst,
        .pro_capture => .series_pro_capture,
    };
}

/// A cell's size: all of it, and its picture's box.
const Size = struct { w: f32, h: f32, pic: [2]f32, names: bool, backdrop: u32, marked: bool = false, waiting: bool = false, target: bool = false };

fn cell(ui: *Ui, id: Id, gpa: Allocator, lib: *const Library, i: usize, entry: ?*Thumbnails.Entry, camera_only: bool, scale: f32, z: Size) Ui.Error!Pressed {
    const t = &ui.theme;
    const e = lib.entries.items[i];
    const name = lib.shownName(e);
    const in = ui.interaction(id);
    const over = ui.pointerOver(id);
    // Enter and Space are the Library's keys (open, view), not the focused cell's.
    const clicked = in.clicks == 1 and in.button == .left;
    const opened = in.clicks == 2 and in.button == .left;
    const menu = in.pressed and in.button == .right;
    const picked = lib.isPicked(i);
    const ink = inkOn(z.backdrop);
    // On the backdrop: picked a lighter shade with the accent round it, hovered a little.
    const lift: u32 = if (ink.text == 0xff1a1a1a) 0 else 0x00ffffff;
    const focus = w.ring(in);
    try ui.open(id, .{
        .width = .px(z.w),
        .height = .px(z.h),
        .direction = .column,
        .padding = .{ .left = pad, .right = pad, .top = pad, .bottom = pad },
        .gap = 4,
        .hit = true,
        .focusable = true,
        .clip = true,
        .radius = 4,
        .fill = if (picked or z.target) lift | 0x30000000 else if (in.held) lift | 0x24000000 else if (over) lift | 0x18000000 else 0,
        .border = if (z.target) 2 else if (focus > 0) focus else if (picked) 2 else 0,
        .border_color = if (focus > 0 and !z.target) t.focus else t.accent,
    });
    const dim = lib.offline or (if (entry) |x| x.offline else false);
    var thumb: ThumbPaint = .{ .back = 0x33000000, .mark_back = 0xc0101010, .mark = 0xffeeeeee, .stars = t.accent, .dim = dim, .folder = e.folder, .folder_color = ink.dim, .stacked = e.stack.closed() };
    if (entry) |x| if (x.have) |h| {
        // Fitted in the box, at the screen's own pixels.
        const box_w = z.pic[0];
        const box_height = z.pic[1];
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
    thumb.marked = z.marked;
    thumb.waiting = z.waiting;
    if (entry) |x| {
        thumb.edited = x.edited();
        thumb.provisional = x.provisional(camera_only);
        thumb.unreadable = x.unreadable(camera_only);
        thumb.rating = x.shownRating();
    }
    // Under the pointer: five stars to click over the picture, in place of its rating's tag.
    const stars_shown = over and !e.folder and !dim and entry != null and thumb.words != null and !thumb.unreadable;
    thumb.hide_rating = stars_shown;
    const unread = !e.folder and !e.shows();
    const format = if (!e.folder and thumb.words != null) pictureFormat(e.name) else null;
    thumb.strip = format != null;
    if (unread) try unreadCard(ui, name, ink.dim, z) else try ui.leaf(.none, .{ .width = .fill, .height = .px(z.pic[1]), .paint = try ui.paintWith(ThumbPaint, thumb, paintThumb) });
    if (format) |f| {
        try ui.open(.none, .{ .float = .{ .within = true, .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start }, .offset = .{ .x = pad + thumb.fit.x + 4, .y = pad + thumb.fit.y + 4 } } });
        try formatTag(ui, f);
        ui.close();
    }
    // At the lower right, beside the crossed circle; the stars to click take its place when the
    // picture is narrow.
    if (e.jpeg != null and thumb.words != null and !(stars_shown and thumb.fit.w < Stars.width + 70)) {
        const beside: f32 = if (thumb.rating == .rejected and !stars_shown) 22 else 0;
        const below = pad + thumb.fit.y + thumb.fit.h - jpeg_height - 4;
        try ui.open(.none, .{ .float = .{ .within = true, .anchor = .parent, .at = .{ .end, .start }, .pivot = .{ .end, .start }, .offset = .{ .x = -(z.w - (pad + thumb.fit.x + thumb.fit.w) + 4 + beside), .y = below } } });
        try jpegTag(ui, Id.from(id, @src(), 0));
        ui.close();
    }
    var rated: ?Rating = null;
    if (stars_shown) rated = try hoverStars(ui, id, thumb, entry.?.shownRating());
    const series = if (e.stack.count > 1) try seriesMark(ui, id, e, thumb, z) else false;
    if (z.names) {
        const color = if (dim or unread) ink.dim else ink.text;
        try ui.open(.none, .{ .width = .fill, .height = .px(name_height), .direction = .row, .gap = 2, .align_x = .center, .align_y = .center, .clip = true });
        try ui.text(.none, .{ .data = name }, .{ .size = t.small_size, .weight = if (e.folder or picked) .semibold else .regular, .color = color });
        // A folder's photos as a small superscript count.
        if (e.count) |n| try ui.textIn(.none, .{ .data = try ui.print("{d}", .{n}) }, .{ .size = t.small_size - 2, .color = ink.dim }, .{ .padding = .{ .bottom = 6 } });
        ui.close();
    }
    ui.close();
    const tip: Ui.Label = if (unread) try ui.format(.thumb_tip_unread, &.{ name, try extensionOf(ui, name) }) else if (entry) |x| blk: {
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
    try w.tooltip(ui, id, if (z.waiting) .{ .data = try ui.print("{s} · {s}", .{ try ui.resolve(tip), ui.say(.export_mark) }) } else tip);
    if (rated) |r| return .{ .rate = r };
    if (series) return .series;
    if (opened) return .opened;
    if (menu) return .menu;
    return if (clicked) .clicked else .none;
}

/// The colour of what is not a RAW: a strip beside the picture, and its tag.
pub const format_color = 0xff8fe0f5;
const format_ink = 0xff101010;

/// The format of a picture that is not a RAW, as its tag says it; null for a RAW.
pub fn pictureFormat(name: []const u8) ?[]const u8 {
    if (!Library.isPicture(name)) return null;
    const ext = std.fs.path.extension(name);
    for ([_]struct { []const u8, []const u8 }{ .{ ".png", "PNG" }, .{ ".webp", "WEBP" }, .{ ".tif", "TIF" }, .{ ".tiff", "TIF" } }) |f| {
        if (std.ascii.eqlIgnoreCase(ext, f[0])) return f[1];
    }
    return "JPG";
}

/// The tag naming a picture's format: words, so that the colour is never alone.
pub fn formatTag(ui: *Ui, format: []const u8) Ui.Error!void {
    try ui.open(.none, .{ .padding = .{ .left = 5, .right = 5, .top = 1, .bottom = 1 }, .radius = 3, .fill = format_color });
    try ui.text(.none, .{ .data = format }, .{ .size = ui.theme.small_size, .weight = .semibold, .color = format_ink });
    ui.close();
}

const jpeg_height = 16;

/// The tag of a RAW with the JPEG of its shot.
pub fn jpegTag(ui: *Ui, id: Id) Ui.Error!void {
    try ui.open(id, .{ .height = .px(jpeg_height), .align_y = .center, .padding = .{ .left = 4, .right = 5 }, .radius = 3, .fill = 0xc0101010 });
    try ui.text(.none, .{ .data = "+JPG" }, .{ .size = ui.theme.small_size, .weight = .semibold, .color = 0xffeeeeee });
    ui.close();
    try w.tooltip(ui, id, .{ .str = .thumb_jpeg_tip });
}

const hover_gap = 2;

/// A file name's extension in capitals: "RAF".
fn extensionOf(ui: *Ui, name: []const u8) Ui.Error![]const u8 {
    return std.ascii.allocUpperString(ui.arena(), std.mem.trimStart(u8, std.fs.path.extension(name), "."));
}

/// In place of the picture of a RAW Bayerz does not read yet: its kind, and that in words.
fn unreadCard(ui: *Ui, name: []const u8, color: u32, z: Size) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .height = .px(z.pic[1]), .align_x = .center, .align_y = .center });
    defer ui.close();
    try ui.open(.none, .{ .width = .px(@round(z.pic[0] * 0.84)), .height = .px(@round(z.pic[1] * 0.84)), .direction = .column, .gap = 4, .align_x = .center, .align_y = .center, .clip = true, .radius = 3, .fill = 0x33000000 });
    defer ui.close();
    try ui.leaf(.none, .{ .width = .px(48), .height = .px(18), .paint = try ui.paintWith(u32, color, paintNotRead) });
    try ui.text(.none, .{ .data = try extensionOf(ui, name) }, .{ .size = t.text_size, .weight = .semibold, .color = color });
    if (z.pic[0] >= 120 and z.pic[1] >= 80) try ui.text(.none, .{ .str = .thumb_unread }, .{ .size = t.small_size, .color = color });
}

fn paintNotRead(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    const s = a.h - 2;
    const r: Rect = .{ .x = @round(a.x + (a.w - s) / 2), .y = a.y + 1, .w = s, .h = s };
    try p.rect(r, color.*, 3, 1.5);
    try p.line(.{ .x = r.x, .y = r.y + r.h }, .{ .x = r.x + r.w, .y = r.y }, 1.5, color.*);
}

/// A series' mark on its picture: on a closed one's cover, at the upper right, its kind and
/// frames counted; on an open one's frames, at the upper left, the frame's place, the first
/// naming the series. A click on the cover's or the first frame's opens or closes it (true).
fn seriesMark(ui: *Ui, cell_id: Id, e: Library.Entry, thumb: ThumbPaint, z: Size) Ui.Error!bool {
    const t = &ui.theme;
    const st = e.stack;
    const mid = Id.from(cell_id, @src(), 0);
    const in = ui.interaction(mid);
    const fit: Rect = if (thumb.words != null) thumb.fit else .{ .w = z.pic[0], .h = z.pic[1] };
    const clickable = st.closed() or st.at == 0;
    const back = if (clickable and in.hovered) 0xe0303030 else thumb.mark_back;
    const name = ui.say(seriesName(e.series_kind));
    const count = try ui.print("{d}", .{st.count});
    const icon: SeriesIcon = .{ .kind = e.series_kind, .color = thumb.mark };
    var offset: Ui.Point = .{ .x = pad + fit.x + 4, .y = pad + fit.y + 4 };
    if (thumb.provisional) offset.x += 22;
    const at: [2]Ui.Align = if (st.closed()) .{ .end, .start } else .{ .start, .start };
    if (st.closed()) offset.x = -(z.w - (pad + fit.x + fit.w) + 4 + (if (thumb.edited) @as(f32, 22) else 0) + (if (thumb.marked) @as(f32, 20) else 0));

    try ui.open(mid, .{
        .direction = .row,
        .gap = 4,
        .align_y = .center,
        .padding = .{ .left = 4, .right = 6, .top = 2, .bottom = 2 },
        .radius = 3,
        .fill = back,
        .hit = clickable,
        .float = .{ .within = true, .anchor = .parent, .at = at, .pivot = at, .offset = offset },
    });
    if (st.closed()) {
        try ui.leaf(.none, .{ .width = .px(16), .height = .px(14), .paint = try ui.paintWith(SeriesIcon, icon, paintSeriesIcon) });
        try ui.text(.none, .{ .data = count }, .{ .size = t.small_size, .weight = .semibold, .color = thumb.mark });
    } else if (st.at == 0) {
        try ui.leaf(.none, .{ .width = .px(8), .height = .px(14), .paint = try ui.paintWith(u32, thumb.mark, paintFold) });
        try ui.leaf(.none, .{ .width = .px(16), .height = .px(14), .paint = try ui.paintWith(SeriesIcon, icon, paintSeriesIcon) });
        try ui.text(.none, .{ .data = try ui.print("1/{d}", .{st.count}) }, .{ .size = t.small_size, .weight = .semibold, .color = thumb.mark });
    } else {
        try ui.text(.none, .{ .data = try ui.print("{d}/{d}", .{ st.at + 1, st.count }) }, .{ .size = t.small_size, .weight = .semibold, .color = thumb.mark });
    }
    ui.close();
    if (!clickable) return false;
    try w.tooltip(ui, mid, try ui.format(if (st.closed()) .series_open_tip else .series_close_tip, &.{ name, count }));
    return in.clicks == 1 and in.button == .left;
}

const SeriesIcon = struct { kind: @import("bz_raw").modes.Series.Kind, color: u32 };

/// A bracket: three frames side by side, the middle one larger. A burst: a frame with the
/// lines of its pace behind.
fn paintSeriesIcon(v: *const SeriesIcon, p: *Painter, a: Rect) Allocator.Error!void {
    const x = @round(a.x + (a.w - 14) / 2);
    const y = @round(a.y + (a.h - 12) / 2);
    const faint = (v.color & 0x00ffffff) | 0x90000000;
    switch (v.kind) {
        .bracket => {
            try p.rect(.{ .x = x, .y = y + 2, .w = 4, .h = 8 }, faint, 0.8, 1.2);
            try p.rect(.{ .x = x + 10, .y = y + 2, .w = 4, .h = 8 }, faint, 0.8, 1.2);
            try p.rect(.{ .x = x + 4.5, .y = y, .w = 5, .h = 12 }, v.color, 0.8, 1.2);
        },
        .burst, .pro_capture => {
            try p.rect(.{ .x = x + 5, .y = y + 1, .w = 9, .h = 10 }, v.color, 0.8, 1.2);
            for ([_]f32{ 3, 6, 9 }, [_]f32{ 3, 3.5, 3 }) |dy, len| try p.line(.{ .x = x, .y = y + dy }, .{ .x = x + len, .y = y + dy }, 1.2, v.color);
        },
    }
}

/// An arrow pointing left: closes.
fn paintFold(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx + 1.5, .y = cy - 3.5 }, .{ .x = cx - 2, .y = cy }, 1.5, color.*);
    try p.line(.{ .x = cx - 2, .y = cy }, .{ .x = cx + 1.5, .y = cy + 3.5 }, 1.5, color.*);
}

/// Five stars on a dark tag at the picture's lower left (`thumb.fit`, within the cell's
/// padding): lit up to the one pointed at; a click gives that many (the one given again: none).
fn hoverStars(ui: *Ui, cell_id: Id, thumb: ThumbPaint, r: Rating) Ui.Error!?Rating {
    const tag_w: f32 = 5 * Stars.side + 4 * hover_gap + 8;
    const tag_h: f32 = Stars.side + 6;
    try ui.open(.none, .{
        .direction = .row,
        .gap = hover_gap,
        .padding = .{ .left = 4, .right = 4, .top = 3, .bottom = 3 },
        .width = .px(tag_w),
        .height = .px(tag_h),
        .radius = 3,
        .fill = thumb.mark_back,
        .float = .{ .within = true, .anchor = .parent, .at = .{ .start, .start }, .pivot = .{ .start, .start }, .offset = .{ .x = pad + thumb.fit.x + 4, .y = pad + thumb.fit.y + thumb.fit.h - tag_h - 4 } },
    });
    defer ui.close();
    return starRow(ui, Id.from(cell_id, @src(), 0), r, thumb.mark);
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

pub const ThumbPaint = struct {
    words: ?[]const u32 = null,
    width: u32 = 0,
    height: u32 = 0,
    /// Where the picture lies in the box.
    fit: Rect = .{},
    back: u32,
    mark_back: u32,
    mark: u32,
    /// The stars' colour.
    stars: u32,
    dim: bool,
    folder: bool,
    folder_color: u32,
    edited: bool = false,
    provisional: bool = false,
    unreadable: bool = false,
    rating: Rating = .none,
    /// Its stars to click shown over it instead.
    hide_rating: bool = false,
    /// The cover of a closed series: frames stacked behind it.
    stacked: bool = false,
    /// Marked to come back to: a ribbon.
    marked: bool = false,
    /// Waiting to be exported: an arrow out of a tray.
    waiting: bool = false,
    /// Not a RAW: a strip on its left, outside the picture.
    strip: bool = false,
};

pub fn paintThumb(v: *const ThumbPaint, p: *Painter, a: Rect) Allocator.Error!void {
    if (v.folder) return paintFolder(p, a, v.folder_color);
    const words = v.words orelse {
        // Not made yet: a quiet frame where it will be.
        const r: Rect = .{ .x = a.x + a.w * 0.08, .y = a.y + a.h * 0.08, .w = a.w * 0.84, .h = a.h * 0.84 };
        try p.rect(r, v.back, 3, 0);
        if (v.unreadable) try paintUnreadable(p, r, v.folder_color);
        return;
    };
    const r: Rect = .{ .x = a.x + v.fit.x, .y = a.y + v.fit.y, .w = v.fit.w, .h = v.fit.h };
    if (v.stacked) for ([_]f32{ 6, 3 }, [_]u32{ 0xff4a4a4a, 0xff5c5c5c }) |o, fill| {
        const behind: Rect = .{ .x = r.x + o, .y = r.y - o, .w = r.w, .h = r.h };
        try p.rect(behind, fill, 2, 0);
        try p.rect(behind, 0x66000000, 2, 1);
    };
    if (v.strip) try p.rect(.{ .x = r.x - 3, .y = r.y, .w = 3, .h = r.h }, format_color, 0, 0);
    try p.image(r, v.width, v.height, words);
    if (v.dim) try p.rect(r, 0x99000000, 0, 0);
    // A rejected photo is dimmed too, and marked.
    if (v.rating == .rejected and !v.dim) try p.rect(r, 0x80000000, 0, 0);
    if (!v.hide_rating) try paintRating(p, r, v.rating, v.mark_back, v.mark, v.stars);
    if (v.edited) try paintEdited(p, .{ .x = r.x + r.w - 22, .y = r.y + 4, .w = 18, .h = 14 }, v.mark_back, v.mark);
    if (v.marked) {
        const m: Rect = .{ .x = r.x + r.w - 20 - (if (v.edited) @as(f32, 22) else 0), .y = r.y, .w = 16, .h = 20 };
        try p.rect(m, v.mark_back, 3, 0);
        try sources.paintBookmarked(p, .{ .x = m.x, .y = m.y + 2, .w = 16, .h = 16 }, v.mark);
    }
    if (v.provisional) try paintCamera(p, .{ .x = r.x + 4, .y = r.y + 4, .w = 18, .h = 14 }, v.mark_back, v.mark);
    if (v.waiting) {
        const m: Rect = .{ .x = r.x + 4 + (if (v.provisional) @as(f32, 22) else 0), .y = r.y + 4, .w = 18, .h = 16 };
        try p.rect(m, v.mark_back, 3, 0);
        try paintExporting(p, .{ .x = m.x + 3, .y = m.y + 2, .w = 12, .h = 12 }, v.mark);
    }
}

/// An arrow up out of an open tray: a photo waiting to be exported.
pub fn paintExporting(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const top = a.y + 0.5;
    try p.line(.{ .x = cx, .y = top }, .{ .x = cx, .y = a.y + a.h * 0.65 }, 1.4, color);
    try p.line(.{ .x = cx - a.w * 0.28, .y = top + a.h * 0.28 }, .{ .x = cx, .y = top }, 1.4, color);
    try p.line(.{ .x = cx + a.w * 0.28, .y = top + a.h * 0.28 }, .{ .x = cx, .y = top }, 1.4, color);
    const b = a.y + a.h - 0.7;
    try p.line(.{ .x = a.x + 0.7, .y = a.y + a.h * 0.55 }, .{ .x = a.x + 0.7, .y = b }, 1.4, color);
    try p.line(.{ .x = a.x + 0.7, .y = b }, .{ .x = a.x + a.w - 0.7, .y = b }, 1.4, color);
    try p.line(.{ .x = a.x + a.w - 0.7, .y = b }, .{ .x = a.x + a.w - 0.7, .y = a.y + a.h * 0.55 }, 1.4, color);
}

/// A rating on a dark tag: its stars at the picture's lower left, or a crossed circle at its
/// lower right when rejected.
fn paintRating(p: *Painter, r: Rect, rating: Rating, back: u32, color: u32, stars: u32) Allocator.Error!void {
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
            const m: Rect = .{ .x = r.x + 4, .y = r.y + r.h - 18, .w = n * side + 6, .h = 14 };
            try p.rect(m, back, 3, 0);
            for (0..rating.stars()) |i| try p.shape(&icons.star, m.x + 3 + @as(f32, @floatFromInt(i)) * side, m.y + 2, side, stars);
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

/// Five stars to click, laid out in the element open: lit up to the one pointed at (in the
/// hover accent), else up to `r`'s; `idle` the colour of those not lit. A click gives that many
/// stars, the one given again none.
pub fn starRow(ui: *Ui, id: Id, r: Rating, idle: u32) Ui.Error!?Rating {
    return starRowSized(ui, id, r, idle, Stars.side);
}

/// `starRow` with stars `side` pixels big (the row's gap sets them apart).
pub fn starRowSized(ui: *Ui, id: Id, r: Rating, idle: u32, side: f32) Ui.Error!?Rating {
    const t = &ui.theme;
    var pointed: u8 = 0;
    for (1..6) |n| {
        if (ui.interaction(Id.from(id, @src(), n)).hovered) pointed = @intCast(n);
    }
    var out: ?Rating = null;
    for (1..6) |n| {
        const sid = Id.from(id, @src(), n);
        const lit = if (pointed > 0) n <= pointed else n <= r.stars();
        const color = if (pointed > 0 and lit) t.accent_hover else if (lit) t.accent else idle;
        try ui.leaf(sid, .{ .width = .px(side), .height = .px(side), .hit = true, .paint = try ui.paintWith(OneStar, .{ .filled = lit, .color = color, .side = side }, paintOneStar) });
        const as = Rating.ofStars(@intCast(n)).?;
        const given: Rating = if (r == as) .none else as;
        try w.tooltip(ui, sid, .{ .data = try ratingWords(ui, given) });
        const in = ui.interaction(sid);
        if (in.clicks == 1 and in.button == .left) out = given;
    }
    return out;
}

/// One star, filled (given) or outlined.
pub const OneStar = struct { filled: bool, color: u32, side: f32 = Stars.side };

pub fn paintOneStar(v: *const OneStar, p: *Painter, a: Rect) Allocator.Error!void {
    const y = a.y + (a.h - v.side) / 2;
    try p.shape(if (v.filled) &icons.star else &icons.star_outline, a.x, y, v.side, v.color);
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

/// Four squares: cells of one size.
pub fn paintViewGrid(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    for ([_][2]f32{ .{ 0, 0 }, .{ 8, 0 }, .{ 0, 8 }, .{ 8, 8 } }) |o| try p.rect(.{ .x = x + o[0], .y = y + o[1], .w = 6, .h = 6 }, color, 1, 1.2);
}

/// Two rows of frames of different widths: rows of one height.
pub fn paintViewRows(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 8, .h = 6 }, color, 1, 1.2);
    try p.rect(.{ .x = x + 10, .y = y, .w = 4, .h = 6 }, color, 1, 1.2);
    try p.rect(.{ .x = x, .y = y + 8, .w = 4, .h = 6 }, color, 1, 1.2);
    try p.rect(.{ .x = x + 6, .y = y + 8, .w = 8, .h = 6 }, color, 1, 1.2);
}

/// Two columns of frames of different heights: columns of one width.
pub fn paintViewColumns(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 6, .h = 8 }, color, 1, 1.2);
    try p.rect(.{ .x = x, .y = y + 10, .w = 6, .h = 4 }, color, 1, 1.2);
    try p.rect(.{ .x = x + 8, .y = y, .w = 6, .h = 4 }, color, 1, 1.2);
    try p.rect(.{ .x = x + 8, .y = y + 6, .w = 6, .h = 8 }, color, 1, 1.2);
}

/// A picture with a line under it: names under the photos.
pub fn paintNames(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.rect(.{ .x = x + 1, .y = y, .w = 12, .h = 8 }, color, 1, 1.2);
    try p.rect(.{ .x = x + 3, .y = y + 11, .w = 8, .h = 1.5 }, color, 0.5, 0);
}

/// An i in a circle: help.
pub fn paintInfo(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 14 }, color, 7, 1.2);
    try p.rect(.{ .x = x + 6.25, .y = y + 3, .w = 1.5, .h = 1.5 }, color, 0.75, 0);
    try p.rect(.{ .x = x + 6.25, .y = y + 6, .w = 1.5, .h = 5 }, color, 0.5, 0);
}

/// An arrow pointing up: the folder holding this one.
pub fn paintUp(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + area.w / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.line(.{ .x = x, .y = y + 1 }, .{ .x = x, .y = y + 13 }, 1.4, color);
    try p.line(.{ .x = x - 5, .y = y + 6 }, .{ .x = x, .y = y + 1 }, 1.4, color);
    try p.line(.{ .x = x + 5, .y = y + 6 }, .{ .x = x, .y = y + 1 }, 1.4, color);
}

/// A folder opened: choose a folder to show.
pub fn paintFolderOpen(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 16) / 2);
    const y = @round(area.y + (area.h - 16) / 2);
    try p.line(.{ .x = x + 1.5, .y = y + 13 }, .{ .x = x + 1.5, .y = y + 3.5 }, 1.3, color);
    try p.line(.{ .x = x + 1.5, .y = y + 3.5 }, .{ .x = x + 6, .y = y + 3.5 }, 1.3, color);
    try p.line(.{ .x = x + 6, .y = y + 3.5 }, .{ .x = x + 7.5, .y = y + 5.5 }, 1.3, color);
    try p.line(.{ .x = x + 7.5, .y = y + 5.5 }, .{ .x = x + 13, .y = y + 5.5 }, 1.3, color);
    try p.line(.{ .x = x + 13, .y = y + 5.5 }, .{ .x = x + 13, .y = y + 7.5 }, 1.3, color);
    try p.line(.{ .x = x + 1.5, .y = y + 13 }, .{ .x = x + 4, .y = y + 7.5 }, 1.3, color);
    try p.line(.{ .x = x + 4, .y = y + 7.5 }, .{ .x = x + 15, .y = y + 7.5 }, 1.3, color);
    try p.line(.{ .x = x + 15, .y = y + 7.5 }, .{ .x = x + 12.5, .y = y + 13 }, 1.3, color);
    try p.line(.{ .x = x + 12.5, .y = y + 13 }, .{ .x = x + 1.5, .y = y + 13 }, 1.3, color);
}

/// A window with a panel at its right: the sidebar.
pub fn paintSidebar(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    return paintSidebarAt(p, area, color, 8.5);
}

/// The same, the panel at its left.
pub fn paintSidebarLeft(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    return paintSidebarAt(p, area, color, 4.3);
}

fn paintSidebarAt(p: *Painter, area: Rect, color: u32, line: f32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 12 }, color, 1.5, 1.2);
    try p.rect(.{ .x = x + line, .y = y, .w = 1.2, .h = 12 }, color, 0, 0);
}

test {
    _ = @import("tests/grid_test.zig");
}
