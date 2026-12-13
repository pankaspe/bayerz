//! Black and white's controls: the looks as small pictures of the photo itself, the filters as
//! flat squares in the interface's own hues, and the eight colours as a strip of bars dragged
//! up or down.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Ui = @import("Ui.zig");
const widgets = @import("widgets.zig");
const ranges = @import("ranges.zig");
const Id = Ui.Id;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const Error = Ui.Error;

/// The interface's colour of a hue (Oklab's degrees): the lightness and chroma of the masks'
/// hue bar, so every swatch is of one family.
pub fn swatch(hue: f32) u32 {
    return ranges.oklch(0.74, 0.13, hue);
}

/// A look's small picture: `pixels` (`0xFFRRGGBB`, `width` × `height`) or none yet.
pub const Picture = struct { width: u32 = 0, height: u32 = 0, pixels: []const u32 = &.{} };

/// Tiles in a row, and their shape (width over height).
pub const columns = 4;
const tile_aspect: f32 = 7.0 / 6.0;
const gap = 6;
const name_height = 16;

/// One tile: its picture (empty: a soft grey while it is read), its name; `save` draws a "+"
/// in place of a picture.
pub const Tile = struct { picture: Picture = .{}, name: Ui.Label, tip: ?Ui.Label = null, plus: bool = false };

/// The grid of `tiles` (`columns` a row), `chosen` ringed in the accent: the tile clicked (or
/// Enter/Space on the focused one), if any.
pub fn looks(ui: *Ui, id: Id, tiles: []const Tile, chosen: ?usize) Error!?usize {
    const t = &ui.theme;
    var out: ?usize = null;
    // Every tile the same width: a share of the grid's, as laid out last frame.
    const grid_id = Id.from(id, @src(), 0);
    const room = if (ui.interaction(grid_id).rect) |r| r.w else 280;
    const tw = @floor((room - gap * (columns - 1)) / columns);
    const th = @round(tw / tile_aspect);
    try ui.open(grid_id, .{ .width = .fill, .direction = .column, .gap = 6 });
    var k: usize = 0;
    while (k < tiles.len) : (k += columns) {
        try ui.open(.none, .{ .width = .fill, .gap = gap });
        for (k..k + columns) |i| {
            if (i >= tiles.len) {
                try ui.leaf(.none, .{ .width = .px(tw) });
                continue;
            }
            const tile = tiles[i];
            const tid = Id.from(id, @src(), i);
            const in = ui.interaction(tid);
            if (in.clicks > 0 or widgets.activates(ui, tid)) out = i;
            const on = chosen == i;
            try ui.open(.none, .{ .width = .px(tw), .direction = .column, .gap = 2 });
            try ui.leaf(tid, .{
                .width = .px(tw),
                .height = .px(th),
                .hit = true,
                .focusable = true,
                .cursor = .pointer,
                .paint = try ui.paintWith(TilePaint, .{
                    .picture = tile.picture,
                    .plus = tile.plus,
                    .ring = if (on) t.accent else if (in.focus_visible) t.focus else if (in.hovered) t.text_dim else 0,
                    .ring_width = if (on) 2 else 1,
                    .back = t.control,
                    .mark = t.text_dim,
                }, paintTile),
            });
            if (tile.tip) |tip| try widgets.tooltip(ui, tid, tip);
            try ui.textIn(.none, tile.name, .{ .size = t.small_size, .color = if (on) t.text else t.text_dim, .weight = if (on) .semibold else .regular }, .{ .width = .fill, .align_x = .center, .height = .px(name_height), .clip = true });
            ui.close();
        }
        ui.close();
    }
    ui.close();
    return out;
}

const TilePaint = struct { picture: Picture, plus: bool, ring: u32, ring_width: f32, back: u32, mark: u32 };

fn paintTile(v: *const TilePaint, p: *Painter, a: Rect) Allocator.Error!void {
    const pic = v.picture;
    if (pic.pixels.len != 0 and pic.width != 0 and pic.height != 0) {
        // The middle of the picture, cut to the tile's shape.
        const pw: f32 = @floatFromInt(pic.width);
        const ph: f32 = @floatFromInt(pic.height);
        const k = @max(a.w / pw, a.h / ph);
        const cw: u32 = @intFromFloat(@max(1, @min(pw, @round(a.w / k))));
        const ch: u32 = @intFromFloat(@max(1, @min(ph, @round(a.h / k))));
        const x0 = (pic.width - cw) / 2;
        const y0 = (pic.height - ch) / 2;
        const cut = try p.ui.arena().alloc(u32, @as(usize, cw) * ch);
        for (0..ch) |y| @memcpy(cut[y * cw ..][0..cw], pic.pixels[(y0 + y) * pic.width + x0 ..][0..cw]);
        try p.pushClip(a);
        try p.image(a, cw, ch, cut);
        try p.popClip();
    } else {
        try p.rect(a, v.back, 3, 0);
        if (v.plus) {
            const cx = @round(a.x + a.w / 2);
            const cy = @round(a.y + a.h / 2);
            try p.rect(.{ .x = cx - 6, .y = cy - 0.75, .w = 12, .h = 1.5 }, v.mark, 0, 0);
            try p.rect(.{ .x = cx - 0.75, .y = cy - 6, .w = 1.5, .h = 12 }, v.mark, 0, 0);
        }
    }
    if (v.ring != 0) try p.rect(.{ .x = a.x - 1, .y = a.y - 1, .w = a.w + 2, .h = a.h + 2 }, v.ring, 4, v.ring_width);
}

/// One filter: its hue (null: none, a slash), its name, its tooltip.
pub const Swatch = struct { hue: ?f32, name: Ui.Label, tip: Ui.Label };

/// The row of `swatches`, `chosen` ringed: the one clicked (or Enter/Space), if any.
pub fn filters(ui: *Ui, id: Id, swatches: []const Swatch, chosen: usize) Error!?usize {
    const t = &ui.theme;
    var out: ?usize = null;
    try ui.open(.none, .{ .width = .fill, .gap = 4 });
    for (swatches, 0..) |sw, i| {
        const sid = Id.from(id, @src(), i);
        const in = ui.interaction(sid);
        if (in.clicks > 0 or widgets.activates(ui, sid)) out = i;
        const on = chosen == i;
        try ui.open(.none, .{ .width = .fill, .direction = .column, .align_x = .center, .gap = 3 });
        try ui.leaf(sid, .{
            .width = .px(28),
            .height = .px(28),
            .hit = true,
            .focusable = true,
            .cursor = .pointer,
            .paint = try ui.paintWith(SwatchPaint, .{
                .fill = if (sw.hue) |h| swatch(h) else t.control,
                .slash = if (sw.hue == null) t.text_dim else null,
                .ring = if (on) t.accent else if (in.focus_visible) t.focus else if (in.hovered) t.text_dim else 0,
            }, paintSwatch),
        });
        try widgets.tooltip(ui, sid, sw.tip);
        try ui.textIn(.none, sw.name, .{ .size = t.small_size, .color = if (on) t.text else t.text_dim, .weight = if (on) .semibold else .regular }, .{ .clip = true });
        ui.close();
    }
    ui.close();
    return out;
}

const SwatchPaint = struct { fill: u32, slash: ?u32, ring: u32 };

fn paintSwatch(v: *const SwatchPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const inner: Rect = .{ .x = a.x + 3, .y = a.y + 3, .w = a.w - 6, .h = a.h - 6 };
    try p.rect(inner, v.fill, 4, 0);
    if (v.slash) |c| try p.line(.{ .x = inner.x + 5, .y = inner.y + inner.h - 5 }, .{ .x = inner.x + inner.w - 5, .y = inner.y + 5 }, 1.4, c);
    if (v.ring != 0) try p.rect(a, v.ring, 6, 2);
}

/// The colours' strip: one bar per value, its hue's swatch under it.
pub const Strip = struct {
    /// Each colour's value, within ±`span`.
    values: []const f32,
    hues: []const f32,
    span: f32,
    /// The bar shown chosen (a press, or the colour last moved).
    chosen: ?usize = null,
};

pub const Moved = struct { index: usize, value: f32 };

pub const StripResult = struct {
    /// A bar dragged: show it.
    moved: ?Moved = null,
    /// A drag that moved something ended: record it.
    released: bool = false,
    /// A bar double clicked: back to 0.
    cleared: ?usize = null,
    /// A bar pressed.
    pressed: ?usize = null,
};

pub const strip_height = bars_height + 6 + chip_height;
const bars_height = 72;
const chip_height = 8;

const StripState = struct { grabbed: ?u8 = null, start: f32 = 0, from: f32 = 0, moved: bool = false };

/// Hundredths of a stop: what a drag lands on.
fn hundredths(v: f32) f32 {
    return @round(v * 100) / 100 + 0.0;
}

/// The strip `id`.
pub fn strip(ui: *Ui, id: Id, o: Strip) Error!StripResult {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const st = try ui.state(StripState, id, .{});
    var out: StripResult = .{};
    const n = o.values.len;
    if (in.rect) |r| if (n != 0) {
        const cell = r.w / @as(f32, @floatFromInt(n));
        const at = struct {
            fn index(x: f32, rr: Rect, c: f32, count: usize) usize {
                const i: i64 = @intFromFloat(@floor((x - rr.x) / c));
                return @intCast(std.math.clamp(i, 0, @as(i64, @intCast(count)) - 1));
            }
        };
        if (in.pressed and in.button == .left) {
            const k = at.index(in.press.x, r, cell, n);
            st.* = .{ .grabbed = @intCast(k), .start = o.values[k], .from = in.press.y };
            out.pressed = k;
        }
        if (in.held and in.button == .left) if (st.grabbed) |k| if (ui.pointerPos()) |p| {
            const fine: f32 = if (in.mods.shift) 0.1 else 1;
            const dv = -(p.y - st.from) / (bars_height / 2) * o.span * fine;
            const v = hundredths(std.math.clamp(st.start + dv, -o.span, o.span));
            if (v != o.values[k]) {
                out.moved = .{ .index = k, .value = v };
                st.moved = true;
            }
        };
        if (in.released) {
            if (st.grabbed != null and st.moved) out.released = true;
            if (in.clicks == 2 and in.button == .left) {
                out.cleared = at.index(in.press.x, r, cell, n);
                out.moved = null;
                out.released = false;
            }
            st.* = .{};
        }
    };
    try ui.leaf(id, .{
        .width = .fill,
        .height = .px(strip_height),
        .hit = true,
        .cursor = if (in.held) .grabbing else .grab,
        .paint = try ui.paintWith(StripPaint, .{
            .o = .{ .values = try ui.arena().dupe(f32, o.values), .hues = try ui.arena().dupe(f32, o.hues), .span = o.span, .chosen = o.chosen },
            .back = t.module_body,
            .zero = t.divider,
            .bar = t.text_dim,
            .knob = t.text,
            .accent = t.accent,
        }, paintStrip),
    });
    return out;
}

/// The strip `id` holds the pointer.
pub fn held(ui: *Ui, id: Id) bool {
    return ui.interaction(id).held;
}

const StripPaint = struct { o: Strip, back: u32, zero: u32, bar: u32, knob: u32, accent: u32 };

fn paintStrip(v: *const StripPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const o = v.o;
    const n = o.values.len;
    if (n == 0) return;
    try p.rect(.{ .x = a.x, .y = a.y, .w = a.w, .h = bars_height }, v.back, 3, 0);
    const mid = @round(a.y + bars_height / 2);
    try p.rect(.{ .x = a.x + 4, .y = mid - 0.5, .w = a.w - 8, .h = 1 }, v.zero, 0, 0);
    const cell = a.w / @as(f32, @floatFromInt(n));
    for (o.values, o.hues, 0..) |value, hue, i| {
        const x = a.x + cell * @as(f32, @floatFromInt(i));
        const bw = @round(@min(cell * 0.45, 22));
        const bx = @round(x + (cell - bw) / 2);
        const y = @round(mid - value / o.span * (bars_height / 2 - 6));
        const top = @min(y, mid);
        const h = @abs(y - mid);
        if (h > 0) try p.rect(.{ .x = bx + 2, .y = top, .w = bw - 4, .h = h }, v.bar & 0x00ffffff | 0x80000000, 0, 0);
        const chosen = o.chosen == i;
        try p.rect(.{ .x = bx, .y = y - 2, .w = bw, .h = 4 }, if (chosen) v.accent else v.knob, 2, 0);
        try p.rect(.{ .x = @round(x + (cell - bw) / 2), .y = a.y + bars_height + 6, .w = bw, .h = chip_height }, swatch(hue), 2, 0);
    }
}

test "hundredths round a drag" {
    try std.testing.expectEqual(@as(f32, -0.63), hundredths(-0.6349));
    try std.testing.expectEqual(@as(f32, 0), hundredths(-0.001));
}
