//! The navigator: the whole photo, small, in a corner of the canvas while it is zoomed in, the
//! part in view framed and the rest dimmed. Pressed or dragged it moves the view there; the
//! wheel over it zooms around the middle of the view.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Ui = @import("Ui.zig");
const cv = @import("canvas.zig");
const draw = @import("draw.zig");
const widgets = @import("widgets.zig");
const Rect = Ui.Rect;

/// Its longer side, logical pixels; the shorter one is never under `least`.
pub const side = 176;
const least = 36;
/// From the corner.
const gap = 12;
/// No navigator over a canvas smaller than this.
const room = [2]f32{ 480, 320 };

/// The whole photo made small, words `0xRRGGBB`.
pub const Picture = struct { words: []const u32, width: u32, height: u32 };

/// Its size for a photo of `width` × `height`, logical pixels.
pub fn sizeOf(width: u32, height: u32) [2]f32 {
    const w: f32 = @floatFromInt(@max(width, 1));
    const h: f32 = @floatFromInt(@max(height, 1));
    const s = side / @max(w, h);
    return .{ @max(@round(w * s), least), @max(@round(h * s), least) };
}

/// The part of the photo in view: left, top, right, bottom, fractions of its size.
pub fn seen(c: *const cv.Canvas) ?[4]f64 {
    const r = (c.view.wanted(@floatFromInt(c.viewport[0]), @floatFromInt(c.viewport[1])) orelse return null).region;
    const w: f64 = @floatFromInt(c.view.width);
    const h: f64 = @floatFromInt(c.view.height);
    const x: f64 = @floatFromInt(r.x);
    const y: f64 = @floatFromInt(r.y);
    return .{ x / w, y / h, (x + @as(f64, @floatFromInt(r.width))) / w, (y + @as(f64, @floatFromInt(r.height))) / h };
}

/// Moves the view's middle to (`x`, `y`), fractions of the photo, no further than its edges.
pub fn moveTo(c: *cv.Canvas, x: f64, y: f64) void {
    const s = c.view.zoom orelse return;
    const along = struct {
        fn f(at: f64, size: u32, px: u32, scale: f64) f64 {
            const n: f64 = @floatFromInt(size);
            const half = @as(f64, @floatFromInt(px)) / scale / 2;
            return if (2 * half >= n) n / 2 else std.math.clamp(at * n, half, n - half);
        }
    }.f;
    if (!std.math.isFinite(x) or !std.math.isFinite(y)) return;
    c.view.cx = along(x, c.view.width, c.viewport[0], s);
    c.view.cy = along(y, c.view.height, c.viewport[1], s);
}

/// Ends a drag of the navigator's: let go, or no longer shown (its release would never come).
pub fn letGo(ui: *Ui, c: *cv.Canvas) void {
    if (!c.nav_held) return;
    c.nav_held = false;
    c.dragging = false;
    ui.requestFrame();
}

/// The navigator of `c` in the corner of `over` (where the photo is shown), `picture` its photo; nothing unless part of the
/// photo is out of view.
pub fn navigator(ui: *Ui, id: Ui.Id, c: *cv.Canvas, picture: Picture, over: Rect) Ui.Error!void {
    const vw: f64 = @floatFromInt(c.viewport[0]);
    const vh: f64 = @floatFromInt(c.viewport[1]);
    const in = ui.interaction(id);
    if (!in.held) letGo(ui, c);
    if (over.w < room[0] or over.h < room[1] or !c.view.pannable(vw, vh)) return letGo(ui, c);
    const t = &ui.theme;
    if (in.rect) |r| if (r.w > 0 and r.h > 0) {
        if ((in.pressed or in.held) and in.button == .left) if (ui.pointerPos()) |now| {
            const p = if (in.pressed) in.press else now;
            const at = [2]f64{ (p.x - r.x) / r.w, (p.y - r.y) / r.h };
            if (in.pressed) {
                // The frame taken where it is pressed; elsewhere it comes under the pointer.
                const s = seen(c) orelse return;
                const inside = at[0] >= s[0] and at[0] < s[2] and at[1] >= s[1] and at[1] < s[3];
                c.nav_grab = if (inside) .{ (s[0] + s[2]) / 2 - at[0], (s[1] + s[3]) / 2 - at[1] } else .{ 0, 0 };
            }
            const was = [2]f64{ c.view.cx, c.view.cy };
            moveTo(c, at[0] + c.nav_grab[0], at[1] + c.nav_grab[1]);
            c.dragging = in.held;
            c.nav_held = in.held;
            // The canvas is written already: it follows in the next frame.
            if (was[0] != c.view.cx or was[1] != c.view.cy) ui.requestFrame();
        };
        if (in.steps.y != 0) {
            const s = c.view.scale(vw, vh) * std.math.pow(f64, cv.wheel_factor, -in.steps.y);
            c.view.zoomTo(vw, vh, s, .{ vw / 2, vh / 2 });
            c.quiet_from = ui.now + cv.settle_ns;
            ui.wakeAt(c.quiet_from);
        }
    };
    const size = sizeOf(c.view.width, c.view.height);
    try ui.open(id, .{
        .width = .px(size[0]),
        .height = .px(size[1]),
        .hit = true,
        .scrollable = true,
        .cursor = if (in.held) .grabbing else .grab,
        .float = .{ .anchor = .{ .rect = over }, .at = .{ .end, .end }, .pivot = .{ .end, .end }, .offset = .{ .x = -gap, .y = -gap } },
        .paint = try ui.paintWith(Paint, .{ .picture = picture, .seen = seen(c) orelse .{ 0, 0, 1, 1 }, .line = t.popup_border }, paint),
    });
    ui.close();
    try widgets.tooltip(ui, id, try widgets.withKey(ui, .{ .str = .tip_navigator }, .{ .data = "N" }));
}

const Paint = struct { picture: Picture, seen: [4]f64, line: u32 };

fn paint(v: *const Paint, p: *Ui.Painter, a: Rect) Allocator.Error!void {
    const f = p.ui.geometry.scale.factor();
    const w: u32 = @intFromFloat(@max(@round((a.x + a.w) * f) - @round(a.x * f), 1));
    const h: u32 = @intFromFloat(@max(@round((a.y + a.h) * f) - @round(a.y * f), 1));
    const px = try p.ui.arena().alloc(u32, @as(usize, w) * h);
    draw.resample(v.picture.words, v.picture.width, v.picture.height, px, w, h);
    try p.rect(.{ .x = a.x - 1, .y = a.y - 1, .w = a.w + 2, .h = a.h + 2 }, v.line, 0, 1);
    try p.image(a, w, h, px);
    // The part in view on whole pixels, large enough to be seen at any zoom.
    const x0: f32 = @floatCast(v.seen[0] * a.w);
    const y0: f32 = @floatCast(v.seen[1] * a.h);
    const bw = @max(@as(f32, @floatCast((v.seen[2] - v.seen[0]) * a.w)), 6);
    const bh = @max(@as(f32, @floatCast((v.seen[3] - v.seen[1]) * a.h)), 6);
    const box: Rect = .{ .x = a.x + @round(@min(x0, a.w - bw)), .y = a.y + @round(@min(y0, a.h - bh)), .w = @round(bw), .h = @round(bh) };
    const dim: u32 = 0x66000000;
    const right = @min(box.x + box.w, a.x + a.w);
    const bottom = @min(box.y + box.h, a.y + a.h);
    try p.rect(.{ .x = a.x, .y = a.y, .w = a.w, .h = box.y - a.y }, dim, 0, 0);
    try p.rect(.{ .x = a.x, .y = bottom, .w = a.w, .h = a.y + a.h - bottom }, dim, 0, 0);
    try p.rect(.{ .x = a.x, .y = box.y, .w = box.x - a.x, .h = bottom - box.y }, dim, 0, 0);
    try p.rect(.{ .x = right, .y = box.y, .w = a.x + a.w - right, .h = bottom - box.y }, dim, 0, 0);
    // White with a dark line inside: seen on any photo.
    try p.rect(box, 0xffffffff, 0, 1.5);
    try p.rect(.{ .x = box.x + 1.5, .y = box.y + 1.5, .w = box.w - 3, .h = box.h - 3 }, 0x99000000, 0, 1);
}
