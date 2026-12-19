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
    if (count == 0) return null;
    const last = count - 1;
    const at = chosen orelse return switch (key) {
        .left, .right, .up, .down, .home, .page_up, .page_down => 0,
        .end => last,
        else => null,
    };
    const c = @min(at, last);
    const step = cols * @max(page, 1);
    return switch (key) {
        .left => c -| 1,
        .right => @min(c + 1, last),
        .up => if (c >= cols) c - cols else c,
        // Down from a row above the last, short one: its last cell.
        .down => if (c + cols <= last) c + cols else if (c / cols < last / cols) last else c,
        .home => 0,
        .end => last,
        .page_up => if (c >= step) c - step else c % cols,
        .page_down => if (c + step <= last) c + step else blk: {
            const col = c % cols;
            const bottom = last / cols * cols + col;
            break :blk if (bottom <= last) bottom else bottom -| cols;
        },
        else => null,
    };
}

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
    if (count == 0) return 0;
    const rh_old = old.height() + gap;
    const rh_new = new.height() + gap;
    const row_f = @max(@floor(p.y / rh_old), 0);
    const frac = std.math.clamp((p.y - row_f * rh_old) / rh_old, 0, 1);
    const col_f = @max(@floor(p.x / (old.width() + gap)), 0);
    const row: usize = @intFromFloat(@min(row_f, 1e9));
    const col: usize = @min(@as(usize, @intFromFloat(@min(col_f, 1e9))), cols_old - 1);
    const i = @min(row *| cols_old +| col, count - 1);
    const row_new: f32 = @floatFromInt(i / @max(cols_new, 1));
    return @max((row_new + frac) * rh_new - at, 0);
}

/// Whether the cell `i` (`cols` a row) meets the rectangle `band`, both in the content's
/// logical pixels.
pub fn covered(band: Rect, i: usize, cols: usize, c: Cell) bool {
    const col: f32 = @floatFromInt(i % cols);
    const row: f32 = @floatFromInt(i / cols);
    const x = col * (c.width() + gap);
    const y = row * (c.height() + gap);
    return band.x < x + c.width() and band.x + band.w > x and band.y < y + c.height() and band.y + band.h > y;
}

/// The rectangle between two points.
pub fn spanned(a: Ui.Point, b: Ui.Point) Rect {
    return .{ .x = @min(a.x, b.x), .y = @min(a.y, b.y), .w = @abs(a.x - b.x), .h = @abs(a.y - b.y) };
}

/// A rectangle being dragged on the grid's empty space: where it began and where it is, in
/// the content's logical pixels.
const Band = struct { on: bool = false, from: Ui.Point = .{}, to: Ui.Point = .{} };

/// The folder's cells in a scrolled view; `th`'s folder holds the list's photos in order
/// (they follow its folders). A click picks a cell, with Ctrl one more, with Shift a range; a
/// rectangle dragged on the empty space picks what it meets; Ctrl and the wheel, or a pinch,
/// change `box` (the thumbnails' width). The chosen cell is brought into view when `reveal`
/// is set (then cleared).
pub fn grid(ui: *Ui, id: Id, lib: *Library, th: *Thumbnails, box: *f32, reveal: *bool) Ui.Error!Action {
    var action: Action = .none;
    const entries = lib.entries.items;
    var folders: usize = 0;
    while (folders < entries.len and entries[folders].folder) folders += 1;
    const view = ui.interaction(id);
    var c: Cell = .{ .box = std.math.clamp(box.*, min_box, max_box) };
    var cols = columns((if (view.rect) |r| r.w else c.width()) - 4, c.width());

    // Ctrl and the wheel, or a pinch, size the cells; the one under the pointer stays there.
    if (view.rect) |r| {
        var to = c.box;
        if (view.mods.ctrl and (view.scroll.y != 0 or view.steps.y != 0)) to = sized(to, view.steps.y, view.scroll.y);
        if (ui.zoom()) |z| if (r.contains(.{ .x = z.pos.x, .y = z.pos.y })) {
            to = std.math.clamp(@round(to * z.factor), min_box, max_box);
        };
        if (to != c.box) {
            const n: Cell = .{ .box = to };
            const n_cols = columns(r.w - 4, n.width());
            const p = ui.pointerPos() orelse Ui.Point{ .x = r.x, .y = r.y };
            const off = try w.scrollOffset(ui, id);
            const at = std.math.clamp(p.y - r.y, 0, r.h);
            const in_content: Ui.Point = .{ .x = std.math.clamp(p.x - r.x, 0, r.w), .y = at + off };
            try w.scrollSet(ui, id, keptOffset(in_content, at, c, cols, n, n_cols, entries.len));
            box.* = to;
            c = n;
            cols = n_cols;
            ui.requestFrame();
        }
    }
    const rows_count = (entries.len + cols - 1) / cols;
    const row_h = c.height() + gap;
    if (reveal.*) if (lib.selected) |i| {
        reveal.* = false;
        const top = @as(f32, @floatFromInt(i / cols)) * row_h;
        try w.scrollReveal(ui, id, top, top + row_h);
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
                const most = @max(@as(f32, @floatFromInt(rows_count)) * row_h + 12 - r.h, 0);
                const to_off = std.math.clamp(off + move, 0, most);
                if (to_off != off) {
                    try w.scrollSet(ui, id, to_off);
                    off = to_off;
                }
            }
            band.to = .{ .x = std.math.clamp(p.x - r.x, 0, r.w), .y = std.math.clamp(p.y - r.y, 0, r.h) + off };
            const span = spanned(band.from, band.to);
            lib.bandReset();
            const first: usize = @intFromFloat(@max(@floor(span.y / row_h), 0));
            const last: usize = @intFromFloat(@max(@floor((span.y + span.h) / row_h), 0));
            if (entries.len > 0) for (first..@min(last + 1, rows_count)) |row| {
                for (row * cols..@min(entries.len, (row + 1) * cols)) |i| if (covered(span, i, cols, c)) lib.bandPick(i);
            };
        };
        if (!bin.held) band.on = false;
    }

    th.nextRound();
    try ui.open(band_id, .{ .width = .fill, .height = .fill, .hit = true });
    const sc = try w.scroll(ui, id, .{ .padding = .{ .bottom = 12 }, .ctrl_passes = true });
    const shown = sc.rows(rows_count, row_h);
    if (shown.before > 0) try ui.leaf(.none, .{ .width = .fill, .height = .px(shown.before) });
    const scale = ui.geometry.scale.factor();
    for (shown.first..shown.end) |row| {
        try ui.open(.none, .{ .direction = .row, .gap = gap, .padding = .{ .bottom = gap } });
        defer ui.close();
        for (row * cols..@min(entries.len, (row + 1) * cols)) |i| {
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
    if (shown.after > 0) try ui.leaf(.none, .{ .width = .fill, .height = .px(shown.after) });
    try sc.end();
    if (band.on and bin.held) {
        const span = spanned(band.from, band.to);
        const t = &ui.theme;
        const y = span.y - sc.offset;
        const top = @max(y, 0);
        const bottom = @min(y + span.h, sc.view);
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

/// The grid's columns and rows a screen as last laid out, for the keys.
pub fn layout(ui: *const Ui, id: Id, c: Cell) struct { cols: usize, page: usize } {
    const r = ui.interaction(id).rect orelse return .{ .cols = 1, .page = 1 };
    const rows: usize = @intFromFloat(@max(@floor(r.h / (c.height() + gap)), 1));
    return .{ .cols = columns(r.w - 4, c.width()), .page = rows };
}

const Pressed = enum { none, clicked, opened, menu };

fn cell(ui: *Ui, id: Id, gpa: Allocator, lib: *const Library, i: usize, entry: ?*Thumbnails.Entry, camera_only: bool, scale: f32, c: Cell) Ui.Error!Pressed {
    const t = &ui.theme;
    const e = lib.entries.items[i];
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
    }
    try ui.leaf(.none, .{ .width = .fill, .height = .px(c.boxHeight()), .paint = try ui.paintWith(ThumbPaint, thumb, paintThumb) });
    const color = if (dim) t.text_dim else t.text;
    try ui.open(.none, .{ .width = .fill, .height = .px(name_height), .direction = .row, .gap = 2, .align_y = .center, .clip = true });
    try ui.text(.none, .{ .data = e.name }, .{ .size = t.text_size, .weight = if (e.folder) .semibold else .regular, .color = color });
    // A folder's photos as a small superscript count.
    if (e.count) |n| try ui.textIn(.none, .{ .data = try ui.print("{d}", .{n}) }, .{ .size = t.text_size - 3, .color = t.text_dim }, .{ .padding = .{ .bottom = 6 } });
    ui.close();
    ui.close();
    const tip: Ui.Label = if (entry) |x| blk: {
        if (x.unreadable(camera_only)) break :blk try ui.format(.thumb_tip_unreadable, &.{e.name});
        const prov = x.provisional(camera_only);
        if (x.edited() and prov) break :blk try ui.format(.thumb_tip_both, &.{e.name});
        if (x.edited()) break :blk try ui.format(.thumb_tip_edited, &.{e.name});
        if (prov) break :blk try ui.format(.thumb_tip_camera, &.{e.name});
        break :blk .{ .data = e.name };
    } else .{ .data = e.name };
    try w.tooltip(ui, id, tip);
    if (opened) return .opened;
    if (menu) return .menu;
    return if (clicked) .clicked else .none;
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
    if (v.edited) try paintEdited(p, .{ .x = r.x + r.w - 22, .y = r.y + 4, .w = 18, .h = 14 }, v.mark_back, v.mark);
    if (v.provisional) try paintCamera(p, .{ .x = r.x + 4, .y = r.y + r.h - 18, .w = 18, .h = 14 }, v.mark_back, v.mark);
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
