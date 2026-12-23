//! The colour equalizer's graph: three curves over the hue circle in one box, told apart by
//! their stroke (hue dashed, saturation dotted, brightness solid), the one being edited bright
//! and the others faint, over a faint veil of the hues and a bar of them under it. The chosen
//! curve's nodes are free: a press on the graph away from them places a new one there, a node
//! is dragged across (its colour) and up or down (its value), a double click takes it away, the
//! wheel over it sets its width.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Ui = @import("Ui.zig");
const ranges = @import("ranges.zig");
const Id = Ui.Id;
const Rect = Ui.Rect;
const Point = Ui.Point;
const Painter = Ui.Painter;
const Error = Ui.Error;

/// Nodes on each curve.
pub const nodes = 6;
/// The points each curve is drawn through, from 0° to 360°.
pub const samples = 181;

pub const Node = struct { at: f32, value: f32, width: f32, used: bool };

pub const Options = struct {
    /// Each curve's nodes.
    nodes: [3][nodes]Node,
    /// Each curve drawn: its value at `samples` hues, as a share of its span (−1 to 1).
    shapes: [3][samples]f32,
    /// Each curve's values run from −span to +span.
    spans: [3]f32,
    /// The curve edited.
    chosen: usize,
    /// The node of the chosen curve shown chosen (its width marked).
    selected: ?usize = null,
    /// The node a press away from the others becomes: a free one; null when none is left.
    free: ?usize = null,
    /// A hue marked over the graph (what the photo is being adjusted at).
    marker: ?f32 = null,
};

pub const Moved = struct { node: usize, at: f32, value: f32 };
pub const Widened = struct { node: usize, width: f32 };

pub const Result = struct {
    /// A node of the chosen curve placed or dragged: show it.
    moved: ?Moved = null,
    /// A drag ended that moved something: record it.
    released: bool = false,
    /// A node double clicked: take it away.
    removed: ?usize = null,
    /// A node's width changed by the wheel.
    widened: ?Widened = null,
    /// A node pressed: it is the chosen one.
    selected: ?usize = null,
};

/// The graph's height, its hue bar included.
pub const height = graph_height + 4 + bar_height;
const graph_height = 120;
const bar_height = 8;
/// How near a press must be to a node to take it, logical pixels.
const reach = 9;
/// The wheel's step on a node's width, degrees (Shift: coarse).
const width_step: f32 = 5;
const width_coarse: f32 = 15;
pub const min_width: f32 = 10;
pub const max_width: f32 = 180;

const State = struct {
    grabbed: ?u8 = null,
    start: [2]f32 = .{ 0, 0 },
    from: Point = .{},
    moved: bool = false,
};

const Frame = struct {
    r: Rect,

    fn x(f: Frame, at: f32) f32 {
        return f.r.x + f.r.w * at / 360;
    }
    fn y(f: Frame, part: f32) f32 {
        return f.r.y + f.r.h * (0.5 - 0.5 * part);
    }
    fn hue(f: Frame, px: f32) f32 {
        return std.math.clamp((px - f.r.x) / @max(f.r.w, 1) * 360, 0, 360);
    }
    fn share(f: Frame, py: f32) f32 {
        return std.math.clamp(1 - 2 * (py - f.r.y) / @max(f.r.h, 1), -1, 1);
    }
};

/// The used node of curve `c` nearest to `p` within `reach`, if any.
fn nearest(o: Options, c: usize, f: Frame, p: Point) ?usize {
    var best: ?usize = null;
    var dist: f32 = reach * reach;
    for (o.nodes[c], 0..) |n, k| {
        if (!n.used) continue;
        const dx = f.x(n.at) - p.x;
        const dy = f.y(n.value / o.spans[c]) - p.y;
        const d = dx * dx + dy * dy;
        if (d < dist) {
            dist = d;
            best = k;
        }
    }
    return best;
}

/// One decimal for degrees and percent, two for stops: what a drag lands on.
fn rounded(v: f32, span: f32) f32 {
    const q: f32 = if (span <= 4) 100 else 10;
    return @round(v * q) / q + 0.0;
}

/// The graph `id`.
pub fn graph(ui: *Ui, id: Id, o: Options) Error!Result {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const st = try ui.state(State, id, .{});
    var out: Result = .{};
    const c = o.chosen;
    const span = o.spans[c];
    var hovered_node: ?usize = null;
    if (in.rect) |rect| {
        const f: Frame = .{ .r = .{ .x = rect.x, .y = rect.y, .w = rect.w, .h = graph_height } };
        if (ui.pointerPos()) |p| if (in.hovered and !in.held) {
            hovered_node = nearest(o, c, f, p);
        };
        if (in.pressed and in.button == .left) {
            st.moved = false;
            st.from = in.press;
            if (nearest(o, c, f, in.press)) |k| {
                st.grabbed = @intCast(k);
                st.start = .{ o.nodes[c][k].at, o.nodes[c][k].value };
                out.selected = k;
            } else if (o.free) |k| {
                // A new node where the press is: placed at once, then dragged on.
                st.grabbed = @intCast(k);
                st.start = .{ rounded(f.hue(in.press.x), 360), rounded(f.share(in.press.y) * span, span) };
                st.moved = true;
                out.moved = .{ .node = k, .at = st.start[0], .value = st.start[1] };
                out.selected = k;
            } else st.grabbed = null;
        }
        if (in.held and in.button == .left) if (st.grabbed) |k| if (ui.pointerPos()) |p| {
            const fine: f32 = if (in.mods.shift) 0.1 else 1;
            const da = (p.x - st.from.x) / @max(f.r.w, 1) * 360 * fine;
            const dv = -(p.y - st.from.y) / @max(f.r.h, 1) * 2 * span * fine;
            const at = rounded(@mod(st.start[0] + da, 360), 360);
            const value = rounded(std.math.clamp(st.start[1] + dv, -span, span), span);
            const now = o.nodes[c][k];
            // Only what differs from the node as shown: a held still pointer asks nothing.
            if (!now.used or now.at != at or now.value != value) {
                out.moved = .{ .node = k, .at = at, .value = value };
                st.moved = true;
            }
        };
        if (in.released) {
            if (st.grabbed != null and st.moved) out.released = true;
            if (in.clicks == 2 and in.button == .left) if (nearest(o, c, f, in.press)) |k| {
                out.removed = k;
                out.moved = null;
                out.released = false;
            };
            st.grabbed = null;
            st.moved = false;
        }
        // The wheel over a node: its width.
        if (hovered_node) |k| {
            const notches = if (in.pushed_steps.x != 0 or in.pushed_steps.y != 0) in.pushed_steps.x - in.pushed_steps.y else (in.pushed.x - in.pushed.y) / 24;
            if (notches != 0 and std.math.isFinite(notches)) {
                const step = if (in.mods.shift) width_coarse else width_step;
                const wd = std.math.clamp(@round((o.nodes[c][k].width + notches * step) / step) * step, min_width, max_width);
                if (wd != o.nodes[c][k].width) out.widened = .{ .node = k, .width = wd };
            }
        }
    }
    const zone: ?Ui.WheelZone = if (hovered_node) |k| .{ .at = o.nodes[c][k].at / 360, .half = reach } else null;
    const grabbed: ?usize = if (in.held) (if (st.grabbed) |g| @as(usize, g) else null) else null;
    try ui.leaf(id, .{
        .width = .fill,
        .height = .px(height),
        .hit = true,
        .wheel = zone != null,
        .wheel_zone = zone,
        .cursor = if (in.held and st.grabbed != null) .grabbing else if (hovered_node != null) .grab else .crosshair,
        .paint = try ui.paintWith(Paint, .{
            .o = o,
            .selected = grabbed orelse o.selected,
            .hovered = hovered_node,
            .back = t.module_body,
            .line = t.text,
            .faint = t.text_dim,
            .grid = t.divider,
            .accent = t.accent,
        }, paint),
    });
    return out;
}

/// The graph `id` holds the pointer: changes are shown, recorded once let go.
pub fn held(ui: *Ui, id: Id) bool {
    return ui.interaction(id).held;
}

const Paint = struct {
    o: Options,
    selected: ?usize,
    hovered: ?usize,
    back: u32,
    line: u32,
    faint: u32,
    grid: u32,
    accent: u32,
};

fn withAlpha(color: u32, alpha: u8) u32 {
    return color & 0x00ffffff | @as(u32, alpha) << 24;
}

/// The hues across `r`, mixed towards `back` by `veil`.
fn hues(p: *Painter, r: Rect, back: u32, veil: f32) Allocator.Error!void {
    const s = p.ui.geometry.scale.factor();
    const n: u32 = @max(@as(u32, @intFromFloat(@ceil(r.w * s))), 1);
    const row = try p.ui.arena().alloc(u32, n);
    for (row, 0..) |*px, i| {
        const f = (@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(n));
        px.* = mix(ranges.scaleColor(.hue, f), back, veil);
    }
    try p.image(r, n, 1, row);
}

fn mix(a: u32, b: u32, f: f32) u32 {
    var out: u32 = 0xff000000;
    inline for (.{ 16, 8, 0 }) |sh| {
        const ca: f32 = @floatFromInt((a >> sh) & 0xff);
        const cb: f32 = @floatFromInt((b >> sh) & 0xff);
        out |= @as(u32, @intFromFloat(std.math.clamp(@round(ca + (cb - ca) * f), 0, 255))) << sh;
    }
    return out;
}

/// A vertical line of dashes at `x` from `top` to `bottom`.
fn dashes(p: *Painter, x: f32, top: f32, bottom: f32, color: u32) Allocator.Error!void {
    var y = top;
    while (y < bottom) : (y += 6) try p.rect(.{ .x = @round(x) - 0.5, .y = y, .w = 1, .h = @min(3, bottom - y) }, color, 0, 0);
}

/// Curve `c`'s stroke: hue dashed, saturation dotted, brightness solid.
fn stroke(p: *Painter, f: Frame, shape: []const f32, c: usize, width: f32, color: u32) Allocator.Error!void {
    const on: f32, const off: f32 = switch (c) {
        0 => .{ 6, 4 },
        1 => .{ 1.5, 3 },
        else => .{ 1e9, 0 },
    };
    var run: f32 = 0;
    var prev: Point = .{ .x = f.x(0), .y = f.y(shape[0]) };
    for (shape[1..], 1..) |v, i| {
        const next: Point = .{ .x = f.x(@as(f32, @floatFromInt(i)) * 360 / (samples - 1)), .y = f.y(v) };
        const len = @sqrt((next.x - prev.x) * (next.x - prev.x) + (next.y - prev.y) * (next.y - prev.y));
        if (@mod(run, on + off) < on) try p.line(prev, next, width, color);
        run += len;
        prev = next;
    }
}

fn paint(v: *const Paint, p: *Painter, a: Rect) Allocator.Error!void {
    const o = v.o;
    const f: Frame = .{ .r = .{ .x = a.x, .y = a.y, .w = a.w, .h = graph_height } };
    try hues(p, f.r, v.back, 0.84);
    // The zero line and the quarters.
    try p.rect(.{ .x = a.x, .y = @round(f.y(0)) - 0.5, .w = a.w, .h = 1 }, withAlpha(v.grid, 0xff), 0, 0);
    for ([_]f32{ 90, 180, 270 }) |h| try p.rect(.{ .x = @round(f.x(h)) - 0.5, .y = a.y, .w = 1, .h = graph_height }, withAlpha(v.grid, 0x60), 0, 0);
    const c = o.chosen;
    // The chosen node's reach: a light band, dashed at its ends.
    if (v.selected) |k| if (k < nodes and o.nodes[c][k].used) {
        const n = o.nodes[c][k];
        const lo = n.at - n.width / 2;
        const hi = n.at + n.width / 2;
        const band = withAlpha(v.line, 0x16);
        const parts = [_][2]f32{ .{ lo, hi }, .{ lo + 360, hi + 360 }, .{ lo - 360, hi - 360 } };
        for (parts) |pt| {
            const x0 = @max(pt[0], 0);
            const x1 = @min(pt[1], 360);
            if (x1 > x0) try p.rect(.{ .x = f.x(x0), .y = a.y, .w = f.x(x1) - f.x(x0), .h = graph_height }, band, 0, 0);
        }
        for ([_]f32{ @mod(lo, 360), @mod(hi, 360) }) |h| try dashes(p, f.x(h), a.y, a.y + graph_height, withAlpha(v.line, 0x70));
        try dashes(p, f.x(n.at), a.y, a.y + graph_height, withAlpha(v.line, 0xa0));
    };
    if (o.marker) |h| try dashes(p, f.x(h), a.y, a.y + graph_height, v.accent);
    // The others faint first, the chosen one over them.
    for (0..3) |k| if (k != c) try stroke(p, f, &o.shapes[k], k, 1, withAlpha(v.faint, 0x90));
    try stroke(p, f, &o.shapes[c], c, 1.6, v.line);
    for (o.nodes[c], 0..) |n, k| {
        if (!n.used) continue;
        const cx = @round(f.x(n.at));
        const cy = @round(f.y(n.value / o.spans[c]));
        const chosen = v.selected == k;
        const r: f32 = if (chosen or v.hovered == k) 5 else 4;
        try p.rect(.{ .x = cx - r - 1, .y = cy - r - 1, .w = 2 * r + 2, .h = 2 * r + 2 }, 0x80000000, r + 1, 0);
        try p.rect(.{ .x = cx - r, .y = cy - r, .w = 2 * r, .h = 2 * r }, if (chosen) v.accent else v.line, r, 0);
        if (!chosen) try p.rect(.{ .x = cx - r + 1.5, .y = cy - r + 1.5, .w = 2 * r - 3, .h = 2 * r - 3 }, mix(ranges.scaleColor(.hue, n.at / 360), v.back, 0.3), r - 1.5, 0);
    }
    try hues(p, .{ .x = a.x, .y = a.y + graph_height + 4, .w = a.w, .h = bar_height }, v.back, 0);
}

test "a frame maps hues and values both ways" {
    const f: Frame = .{ .r = .{ .x = 10, .y = 20, .w = 360, .h = 100 } };
    try std.testing.expectEqual(@as(f32, 100), f.x(90));
    try std.testing.expectEqual(@as(f32, 70), f.y(0));
    try std.testing.expectEqual(@as(f32, 20), f.y(1));
    try std.testing.expectEqual(@as(f32, 90), f.hue(100));
    try std.testing.expectEqual(@as(f32, 0.5), f.share(45));
    try std.testing.expectEqual(@as(f32, 1.25), rounded(1.2549, 2));
    try std.testing.expectEqual(@as(f32, 33.3), rounded(33.33, 90));
}
