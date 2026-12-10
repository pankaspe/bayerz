//! Colour grading's controls: three colour wheels side by side (shadows, midtones,
//! highlights), each with one point whose angle is a tint's hue and whose distance from the
//! centre its strength; and the brightness ribbon, a bar from black to white with the two edges
//! where the zones meet.
//!
//! A press on the chosen wheel puts its point there and drags it; a press on another wheel
//! chooses it, and drags its point only when pressed on it. Shift while dragging asks the
//! opposite zone to follow with the complementary hue; a double click takes a tint away.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Ui = @import("Ui.zig");
const ranges = @import("ranges.zig");
const Id = Ui.Id;
const Rect = Ui.Rect;
const Point = Ui.Point;
const Painter = Ui.Painter;
const Error = Ui.Error;

/// A tint: its hue (Oklab's degrees) and strength (0 to 100).
pub const Tint = struct { hue: f32, strength: f32 };

pub const Options = struct {
    tints: [3]Tint,
    /// The wheel chosen: the sliders under the wheels are its zone's.
    chosen: usize,
};

pub const Moved = struct { zone: usize, tint: Tint, mirror: bool };

pub const Result = struct {
    /// A wheel's point placed or dragged: show it (`mirror`: Shift held, the opposite zone
    /// takes the complementary hue at the same strength).
    moved: ?Moved = null,
    /// A drag ended that moved something: record it.
    released: bool = false,
    /// A wheel pressed: it is the chosen one.
    chosen: ?usize = null,
    /// A wheel double clicked: its tint taken away.
    cleared: ?usize = null,
};

/// The row's height and a wheel's largest diameter.
pub const height = max_diameter + 6;
const max_diameter = 84;
const gap = 10;
/// How near a press must be to a point to take it, logical pixels.
const reach = 8;

const State = struct {
    grabbed: ?u8 = null,
    moved: bool = false,
    /// The last move asked for the mirror (Shift).
    mirrored: bool = false,
};

const Frame = struct {
    centres: [3]Point,
    radius: f32,

    fn of(r: Rect) Frame {
        const d = @min((r.w - 2 * gap) / 3, max_diameter);
        const cell = (r.w - 2 * gap) / 3;
        var out: Frame = .{ .centres = undefined, .radius = @max(d / 2, 4) };
        for (&out.centres, 0..) |*c, k| c.* = .{ .x = r.x + (cell + gap) * @as(f32, @floatFromInt(k)) + cell / 2, .y = r.y + r.h / 2 };
        return out;
    }

    /// Where tint `t` of wheel `k` is drawn.
    fn point(f: Frame, k: usize, t: Tint) Point {
        const a = std.math.degreesToRadians(t.hue);
        const d = std.math.clamp(t.strength / 100, 0, 1) * f.radius;
        return .{ .x = f.centres[k].x + d * @cos(a), .y = f.centres[k].y - d * @sin(a) };
    }

    /// The tint at `p` on wheel `k`: its angle and distance, the distance held within the rim.
    fn tint(f: Frame, k: usize, p: Point) Tint {
        const dx = p.x - f.centres[k].x;
        const dy = f.centres[k].y - p.y;
        const d = @sqrt(dx * dx + dy * dy);
        const hue = if (d < 0.5) 0 else @mod(std.math.radiansToDegrees(std.math.atan2(dy, dx)), 360);
        return .{ .hue = @round(hue), .strength = @round(@min(d / @max(f.radius, 1), 1) * 200) / 2 };
    }

    /// The wheel under `p`, within its rim (and a little past it).
    fn wheelAt(f: Frame, p: Point) ?usize {
        for (f.centres, 0..) |c, k| {
            const dx = p.x - c.x;
            const dy = p.y - c.y;
            if (dx * dx + dy * dy <= (f.radius + 4) * (f.radius + 4)) return k;
        }
        return null;
    }
};

/// The wheels `id`.
pub fn wheels(ui: *Ui, id: Id, o: Options) Error!Result {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const st = try ui.state(State, id, .{});
    var out: Result = .{};
    var hovered: ?usize = null;
    if (in.rect) |rect| {
        const f: Frame = .of(rect);
        if (ui.pointerPos()) |p| if (in.hovered and !in.held) {
            hovered = f.wheelAt(p);
        };
        if (in.pressed and in.button == .left) {
            st.moved = false;
            st.mirrored = false;
            st.grabbed = null;
            if (f.wheelAt(in.press)) |k| {
                out.chosen = k;
                const pt = f.point(k, o.tints[k]);
                const near = (pt.x - in.press.x) * (pt.x - in.press.x) + (pt.y - in.press.y) * (pt.y - in.press.y) <= reach * reach;
                if (k == o.chosen or near) {
                    st.grabbed = @intCast(k);
                    if (!near) {
                        out.moved = .{ .zone = k, .tint = f.tint(k, in.press), .mirror = in.mods.shift };
                        st.moved = true;
                        st.mirrored = in.mods.shift;
                    }
                }
            }
        }
        if (in.held and in.button == .left) if (st.grabbed) |k| if (ui.pointerPos()) |p| {
            const next = f.tint(k, p);
            const now = o.tints[k];
            // Shift pressed while still: the mirror asked once.
            if (next.hue != now.hue or next.strength != now.strength or (in.mods.shift and !st.mirrored)) {
                out.moved = .{ .zone = k, .tint = next, .mirror = in.mods.shift };
                st.moved = true;
                st.mirrored = in.mods.shift;
            }
        };
        if (in.released) {
            if (st.grabbed != null and st.moved) out.released = true;
            if (in.clicks == 2 and in.button == .left) if (f.wheelAt(in.press)) |k| {
                out.cleared = k;
                out.moved = null;
                out.released = false;
            };
            st.grabbed = null;
            st.moved = false;
        }
    }
    const grabbed = in.held and st.grabbed != null;
    try ui.leaf(id, .{
        .width = .fill,
        .height = .px(height),
        .hit = true,
        .cursor = if (grabbed) .grabbing else if (hovered != null) .crosshair else null,
        .paint = try ui.paintWith(Paint, .{
            .o = o,
            .hovered = hovered,
            .back = t.module_body,
            .line = t.text,
            .grid = t.divider,
            .accent = t.accent,
        }, paint),
    });
    return out;
}

/// The wheels `id` hold the pointer: changes are shown, recorded once let go.
pub fn held(ui: *Ui, id: Id) bool {
    return ui.interaction(id).held;
}

const Paint = struct {
    o: Options,
    hovered: ?usize,
    back: u32,
    line: u32,
    grid: u32,
    accent: u32,
};

fn withAlpha(color: u32, alpha: u8) u32 {
    return color & 0x00ffffff | @as(u32, alpha) << 24;
}

/// A tint's colour as the wheel shows it.
pub fn tintColor(tn: Tint) u32 {
    return ranges.oklch(0.74, 0.13 * std.math.clamp(tn.strength / 100, 0, 1), tn.hue);
}

/// A wheel's disc, `n` pixels a side: the hues round it, grey at its centre, its rim smoothed.
fn disc(ui: *Ui, n: u32) Allocator.Error![]u32 {
    const px = try ui.arena().alloc(u32, @as(usize, n) * n);
    const half = @as(f32, @floatFromInt(n)) / 2;
    for (0..n) |y| for (0..n) |x| {
        const dx = @as(f32, @floatFromInt(x)) + 0.5 - half;
        const dy = half - (@as(f32, @floatFromInt(y)) + 0.5);
        const d = @sqrt(dx * dx + dy * dy) / half;
        const cover = std.math.clamp((1 - d) * half, 0, 1);
        if (cover <= 0) {
            px[y * n + x] = 0;
            continue;
        }
        const hue = @mod(std.math.radiansToDegrees(std.math.atan2(dy, dx)), 360);
        const c = ranges.oklch(0.70, 0.13 * @min(d, 1), hue);
        px[y * n + x] = withAlpha(c, @intFromFloat(@round(cover * 255)));
    };
    return px;
}

fn paint(v: *const Paint, p: *Painter, a: Rect) Allocator.Error!void {
    const o = v.o;
    const f: Frame = .of(a);
    const s = p.ui.geometry.scale.factor();
    const n: u32 = @max(@as(u32, @intFromFloat(@round(2 * f.radius * s))), 2);
    const px = try disc(p.ui, n);
    for (f.centres, 0..) |c, k| {
        const r = f.radius;
        // The chosen wheel ringed in the accent, a hovered one faintly.
        if (k == o.chosen) {
            try p.rect(.{ .x = c.x - r - 4, .y = c.y - r - 4, .w = 2 * r + 8, .h = 2 * r + 8 }, v.accent, r + 4, 2);
        } else if (v.hovered == k) try p.rect(.{ .x = c.x - r - 3, .y = c.y - r - 3, .w = 2 * r + 6, .h = 2 * r + 6 }, withAlpha(v.line, 0x50), r + 3, 1);
        try p.image(.{ .x = c.x - r, .y = c.y - r, .w = 2 * r, .h = 2 * r }, n, n, px);
        // The centre: a small cross.
        try p.rect(.{ .x = @round(c.x) - 3, .y = @round(c.y) - 0.5, .w = 6, .h = 1 }, withAlpha(v.grid, 0xc0), 0, 0);
        try p.rect(.{ .x = @round(c.x) - 0.5, .y = @round(c.y) - 3, .w = 1, .h = 6 }, withAlpha(v.grid, 0xc0), 0, 0);
        const tn = o.tints[k];
        const pt = f.point(k, tn);
        if (tn.strength > 0) try p.line(c, pt, 1, withAlpha(0xffffffff, 0xa0));
        const pr: f32 = if (k == o.chosen) 6 else 5;
        try p.rect(.{ .x = pt.x - pr - 1, .y = pt.y - pr - 1, .w = 2 * pr + 2, .h = 2 * pr + 2 }, 0x90000000, pr + 1, 0);
        try p.rect(.{ .x = pt.x - pr, .y = pt.y - pr, .w = 2 * pr, .h = 2 * pr }, 0xfff2f2f2, pr, 0);
        try p.rect(.{ .x = pt.x - pr + 2, .y = pt.y - pr + 2, .w = 2 * pr - 4, .h = 2 * pr - 4 }, tintColor(tn), pr - 2, 0);
    }
}

// --- The brightness ribbon --------------------------------------------------------------------

pub const RibbonOptions = struct {
    /// Where shadows end and highlights start, on 0-100.
    edges: [2]f32,
    /// The half width of each fade.
    softness: f32,
};

pub const Edge = struct { edge: usize, value: f32 };

pub const RibbonResult = struct {
    /// An edge dragged: show it.
    moved: ?Edge = null,
    /// A drag ended that moved something: record it.
    released: bool = false,
    /// The edge held now, if any (its zone is shown while it is).
    holding: ?usize = null,
};

pub const ribbon_height = 22;
const bar_top = 4;
const bar_height = 10;
/// Edges stay this far apart, and within these.
pub const min_apart: f32 = 2;
pub const lowest: f32 = 5;
pub const highest: f32 = 95;

const RibbonState = struct {
    grabbed: ?u8 = null,
    start: f32 = 0,
    moved: bool = false,
};

fn ribbonX(r: Rect, v: f32) f32 {
    return r.x + r.w * v / 100;
}

/// The ribbon `id`.
pub fn ribbon(ui: *Ui, id: Id, o: RibbonOptions) Error!RibbonResult {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const st = try ui.state(RibbonState, id, .{});
    var out: RibbonResult = .{};
    var hovered: ?usize = null;
    if (in.rect) |r| {
        const nearest = struct {
            fn of(rr: Rect, edges: [2]f32, x: f32) usize {
                const d0 = @abs(ribbonX(rr, edges[0]) - x);
                const d1 = @abs(ribbonX(rr, edges[1]) - x);
                // On the same spot, the one the pointer is past.
                if (d0 == d1) return if (x > ribbonX(rr, edges[0])) 1 else 0;
                return if (d0 < d1) 0 else 1;
            }
        }.of;
        if (ui.pointerPos()) |p| if (in.hovered and !in.held) {
            hovered = nearest(r, o.edges, p.x);
        };
        if (in.pressed and in.button == .left) {
            const k = nearest(r, o.edges, in.press.x);
            st.grabbed = @intCast(k);
            st.start = o.edges[k];
            st.moved = false;
        }
        if (in.held and in.button == .left) if (st.grabbed) |k| if (ui.pointerPos()) |p| {
            out.holding = k;
            const fine: f32 = if (in.mods.shift) 0.2 else 1;
            const raw_v = st.start + (p.x - in.press.x) / @max(r.w, 1) * 100 * fine;
            const lo = if (k == 0) lowest else o.edges[0] + min_apart;
            const hi = if (k == 0) o.edges[1] - min_apart else highest;
            const v = @round(std.math.clamp(raw_v, lo, hi) * 2) / 2;
            if (v != o.edges[k]) {
                out.moved = .{ .edge = k, .value = v };
                st.moved = true;
            }
        };
        if (in.released) {
            if (st.grabbed != null and st.moved) out.released = true;
            st.grabbed = null;
            st.moved = false;
        }
    }
    try ui.leaf(id, .{
        .width = .fill,
        .height = .px(ribbon_height),
        .hit = true,
        .cursor = .resize_ew,
        .paint = try ui.paintWith(RibbonPaint, .{
            .o = o,
            .hot = if (in.held) (if (st.grabbed) |g| @as(?usize, g) else null) else hovered,
            .line = t.text,
            .accent = t.accent,
        }, ribbonPaint),
    });
    return out;
}

const RibbonPaint = struct {
    o: RibbonOptions,
    hot: ?usize,
    line: u32,
    accent: u32,
};

fn ribbonPaint(v: *const RibbonPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const bar: Rect = .{ .x = a.x, .y = a.y + bar_top, .w = a.w, .h = bar_height };
    const s = p.ui.geometry.scale.factor();
    const n: u32 = @max(@as(u32, @intFromFloat(@ceil(bar.w * s))), 1);
    const row = try p.ui.arena().alloc(u32, n);
    for (row, 0..) |*px, i| px.* = ranges.scaleColor(.lightness, (@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(n)));
    try p.image(bar, n, 1, row);
    // Each fade as a light band over the bar, each edge a handle.
    for (v.o.edges, 0..) |e, k| {
        const lo = ribbonX(bar, std.math.clamp(e - v.o.softness, 0, 100));
        const hi = ribbonX(bar, std.math.clamp(e + v.o.softness, 0, 100));
        try p.rect(.{ .x = lo, .y = bar.y + bar.h, .w = @max(hi - lo, 1), .h = 2 }, withAlpha(v.line, 0x60), 0, 0);
        const x = @round(ribbonX(bar, e));
        const hot = v.hot == k;
        const color = if (hot) v.accent else v.line;
        try p.rect(.{ .x = x - 3, .y = a.y, .w = 6, .h = bar_height + 2 * bar_top }, 0x90000000, 3, 0);
        try p.rect(.{ .x = x - 2, .y = a.y + 1, .w = 4, .h = bar_height + 2 * bar_top - 2 }, color, 2, 0);
    }
}

test "a frame maps tints to points and back" {
    const f: Frame = .of(.{ .x = 0, .y = 0, .w = 3 * 84 + 2 * gap, .h = height });
    try std.testing.expectEqual(@as(f32, 42), f.radius);
    const t: Tint = .{ .hue = 90, .strength = 50 };
    const pt = f.point(1, t);
    try std.testing.expectApproxEqAbs(f.centres[1].x, pt.x, 1e-3);
    try std.testing.expectApproxEqAbs(f.centres[1].y - 21, pt.y, 1e-3);
    const back = f.tint(1, pt);
    try std.testing.expectEqual(@as(f32, 90), back.hue);
    try std.testing.expectEqual(@as(f32, 50), back.strength);
    // Past the rim: full strength.
    try std.testing.expectEqual(@as(f32, 100), f.tint(0, .{ .x = f.centres[0].x + 60, .y = f.centres[0].y }).strength);
    try std.testing.expectEqual(@as(usize, 2), f.wheelAt(f.centres[2]).?);
    try std.testing.expectEqual(null, f.wheelAt(.{ .x = f.centres[0].x, .y = f.centres[0].y + 60 }));
}
