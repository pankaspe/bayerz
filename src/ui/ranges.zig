//! A parametric mask's range on one scale (lightness, hue, chroma): a bar painted with what the
//! scale reads, and a trapezoid over it set by four handles: no effect outside the outer two,
//! full between the inner two, a feathered ramp between. A handle is dragged on its own; the
//! middle drags the four together; a double click takes the whole scale again. On hue the bar
//! wraps: a range may run across 0° (its points then past 360).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Ui = @import("Ui.zig");
const Id = Ui.Id;
const Label = Ui.Label;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const Error = Ui.Error;

pub const Scale = enum {
    lightness,
    hue,
    chroma,

    /// The scale's end: 360 for hue's degrees, 100 for the others.
    pub fn span(s: Scale) f32 {
        return if (s == .hue) 360 else 100;
    }

    /// The four points of the whole scale (no effect left out).
    pub fn whole(s: Scale) [4]f32 {
        return .{ 0, 0, s.span(), s.span() };
    }
};

pub const Options = struct {
    scale: Scale,
    label: ?Label = null,
    /// The trapezoid flipped: full outside, none inside; a switch for it in the words' row.
    invert: ?*bool = null,
};

/// A bar's height: its words over the bar and its handles.
pub const height = 18 + 26;

const handle_reach = 9;

const State = struct {
    /// What a drag holds: a handle (0-3) or the four (4).
    grabbed: u8 = 0,
    start: [4]f32 = @splat(0),
    from: f32 = 0,
};

/// The weight of trapezoid `p` at `v` (`invert` flips it), as a mask reads it; on hue `v` is
/// read again a turn later, so a range across 0° covers both ends.
pub fn weight(p: [4]f32, v: f32, scale: Scale, invert: bool) f32 {
    var out = trapezoid(p, v);
    if (scale == .hue) out = @max(out, trapezoid(p, v + 360));
    return if (invert) 1 - out else out;
}

fn trapezoid(p: [4]f32, v: f32) f32 {
    if (v < p[0] or v > p[3]) return 0;
    if (v < p[1]) return if (p[1] > p[0]) (v - p[0]) / (p[1] - p[0]) else 1;
    if (v <= p[2]) return 1;
    return if (p[3] > p[2]) (p[3] - v) / (p[3] - p[2]) else 1;
}

/// Where point `v` stands across the bar, 0 to 1 (hue's points past 360 wrap round).
fn place(v: f32, scale: Scale) f32 {
    const s = scale.span();
    if (scale != .hue or v <= s) return std.math.clamp(v / s, 0, 1);
    return (v - s) / s;
}

/// `points` moved by a drag of `delta` (in the scale's units) from `start`, handle `k` (4: all
/// four), each kept between its neighbours; hue's start kept within the first turn.
pub fn dragged(start: [4]f32, k: u8, delta: f32, scale: Scale) [4]f32 {
    const s = scale.span();
    var p = start;
    if (k == 4) {
        if (scale == .hue) {
            for (&p) |*v| v.* += delta;
        } else {
            const d = std.math.clamp(delta, -start[0], s - start[3]);
            for (&p) |*v| v.* += d;
        }
    } else {
        const lo = if (k > 0) start[k - 1] else if (scale == .hue) start[3] - s else 0;
        const hi = if (k < 3) start[k + 1] else if (scale == .hue) start[0] + s else s;
        p[k] = std.math.clamp(start[k] + delta, lo, hi);
    }
    if (scale == .hue) {
        const turns = @floor(p[0] / s);
        if (turns != 0) for (&p) |*v| {
            v.* -= turns * s;
        };
    }
    for (&p) |*v| v.* = @round(v.* * 10) / 10 + 0.0;
    return p;
}

/// The handle of `points` nearest to `x` (0 to 1 across the bar) within `reach`, or 4 (all)
/// for a press inside the range's middle; null for none.
fn grab(points: [4]f32, x: f32, reach: f32, scale: Scale) ?u8 {
    var best: ?u8 = null;
    var dist = reach;
    // The inner handles first: where two stand together, the inner is taken.
    for ([_]u8{ 1, 2, 0, 3 }) |k| {
        const d = @abs(place(points[k], scale) - x);
        if (d < dist) {
            dist = d;
            best = k;
        }
    }
    if (best) |b| return b;
    const v = x * scale.span();
    if (weight(points, v, scale, false) > 0) return 4;
    return null;
}

/// The range bar `id`: true when `points` or the invert changed.
pub fn rangeBar(ui: *Ui, id: Id, points: *[4]f32, o: Options) Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const st = try ui.state(State, id, .{});
    const before = points.*;
    const flip_id = Id.from(id, @src(), 0);
    var flipped = false;
    if (o.invert) |i| if (ui.interaction(flip_id).clicks > 0) {
        i.* = !i.*;
        flipped = true;
    };
    const invert = if (o.invert) |i| i.* else false;
    const inset = handle_reach - 2;
    if (in.rect) |r| {
        const w = @max(r.w - 2 * inset, 1);
        if (in.pressed and in.button == .left) {
            if (grab(points.*, (in.press.x - r.x - inset) / w, handle_reach / w, o.scale)) |k| {
                st.grabbed = k;
                st.start = points.*;
                st.from = in.press.x;
            } else st.grabbed = 5;
        }
        if (in.held and in.button == .left and st.grabbed < 5) if (ui.pointerPos()) |p| {
            const delta = (p.x - st.from) / w * o.scale.span() * (if (in.mods.shift) @as(f32, 0.1) else 1);
            points.* = dragged(st.start, st.grabbed, delta, o.scale);
        };
        if (in.clicks == 2 and in.button == .left) points.* = o.scale.whole();
    }

    try ui.open(id, .{ .width = .fill, .height = .px(height), .direction = .column, .padding = .{ .top = 2 }, .radius = t.radius_sm, .hit = true, .cursor = if (in.held) .resize_ew else null });
    try ui.open(.none, .{ .width = .fill, .height = .px(18), .align_y = .center, .gap = 8 });
    const small: Ui.TextStyle = .{ .size = t.text_size, .color = t.text };
    if (o.label) |l| try ui.textIn(.none, l, small, .{ .width = .fill }) else try ui.leaf(.none, .{ .width = .fill });
    try ui.textIn(.none, try describe(ui, points.*, o.scale, invert), .{ .size = t.text_size, .color = if (in.hovered or in.held) t.text else t.text_dim }, .{});
    if (o.invert != null) {
        const fin = ui.interaction(flip_id);
        try ui.open(flip_id, .{ .padding = .xy(6, 0), .radius = t.radius_sm, .hit = true, .fill = if (invert) t.accent else if (fin.hovered) t.control_hover else t.control, .border = if (invert) 0 else 1, .border_color = t.divider, .cursor = .pointer });
        try ui.text(.none, .{ .str = .mask_invert }, .{ .size = t.small_size, .color = if (invert) t.on_accent else t.text });
        ui.close();
    }
    ui.close();
    try ui.leaf(.none, .{ .width = .fill, .height = .fill, .paint = try ui.paintWith(Paint, .{
        .points = points.*,
        .scale = o.scale,
        .invert = invert,
        .inset = inset,
        .back = t.module_body,
        .knob = t.text,
        .hollow = t.module_body,
    }, paint) });
    ui.close();
    return flipped or !std.meta.eql(before, points.*);
}

/// The bar `id` is being dragged: its changes are shown, recorded once let go.
pub fn rangeHeld(ui: *Ui, id: Id) bool {
    return ui.interaction(id).held;
}

/// "45 – 100" (the full part), "all", or "not 45 – 100" when inverted.
fn describe(ui: *Ui, p: [4]f32, scale: Scale, invert: bool) Error!Label {
    if (std.meta.eql(p, scale.whole())) return .{ .str = if (invert) .mask_none else .mask_all };
    const unit: []const u8 = if (scale == .hue) "°" else "";
    const a = if (scale == .hue) @mod(p[1], 360) else p[1];
    const b = if (scale == .hue) @mod(p[2], 360) else p[2];
    const text = try ui.print("{d:.0}{s} – {d:.0}{s}", .{ a, unit, b, unit });
    return if (invert) ui.format(.mask_not, &.{text}) else .{ .data = text };
}

const Paint = struct {
    points: [4]f32,
    scale: Scale,
    invert: bool,
    inset: f32,
    back: u32,
    knob: u32,
    hollow: u32,
};

/// The colour the scale reads at `f` (0 to 1 across it), as an sRGB pixel.
pub fn scaleColor(scale: Scale, f: f32) u32 {
    return switch (scale) {
        // CIE L* of f × 100 as a grey.
        .lightness => grey(lightnessToY(f * 100)),
        .hue => oklch(0.74, 0.13, f * 360),
        .chroma => oklch(0.70, f * 0.26, 40),
    };
}

fn lightnessToY(l: f32) f32 {
    const fy = (l + 16) / 116;
    return if (fy > 6.0 / 29.0) fy * fy * fy else 3 * (6.0 / 29.0) * (6.0 / 29.0) * (fy - 4.0 / 29.0);
}

fn grey(y: f32) u32 {
    const c = encode(y);
    return 0xff000000 | c << 16 | c << 8 | c;
}

/// Oklab's L, chroma and hue (degrees) as sRGB, each channel clipped.
pub fn oklch(l: f32, c: f32, h: f32) u32 {
    const hr = std.math.degreesToRadians(h);
    const a = c * @cos(hr);
    const b = c * @sin(hr);
    const l_ = l + 0.3963377774 * a + 0.2158037573 * b;
    const m_ = l - 0.1055613458 * a - 0.0638541728 * b;
    const s_ = l - 0.0894841775 * a - 1.2914855480 * b;
    const lc = l_ * l_ * l_;
    const mc = m_ * m_ * m_;
    const sc = s_ * s_ * s_;
    const r = 4.0767416621 * lc - 3.3077115913 * mc + 0.2309699292 * sc;
    const g = -1.2684380046 * lc + 2.6097574011 * mc - 0.3413193965 * sc;
    const bl = -0.0041960863 * lc - 0.7034186147 * mc + 1.7076147010 * sc;
    return 0xff000000 | encode(r) << 16 | encode(g) << 8 | encode(bl);
}

fn encode(v: f32) u32 {
    const x = std.math.clamp(v, 0, 1);
    const e = if (x <= 0.0031308) 12.92 * x else 1.055 * std.math.pow(f32, x, 1.0 / 2.4) - 0.055;
    return @intFromFloat(@round(e * 255));
}

/// `a` towards `b` by `f`, channel by channel, opaque.
fn mix(a: u32, b: u32, f: f32) u32 {
    var out: u32 = 0xff000000;
    inline for (.{ 16, 8, 0 }) |sh| {
        const ca: f32 = @floatFromInt((a >> sh) & 0xff);
        const cb: f32 = @floatFromInt((b >> sh) & 0xff);
        out |= @as(u32, @intFromFloat(std.math.clamp(@round(ca + (cb - ca) * f), 0, 255))) << sh;
    }
    return out;
}

/// The bar's colours, column by column, as one row of pixels, what the range leaves out faded
/// towards `back`.
fn strip(p: *Painter, v: *const Paint, r: Rect) Allocator.Error!void {
    const s = p.ui.geometry.scale.factor();
    const n: u32 = @max(@as(u32, @intFromFloat(@ceil(r.w * s))), 1);
    const row = try p.ui.arena().alloc(u32, n);
    for (row, 0..) |*px, i| {
        const f = (@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(n));
        const c = scaleColor(v.scale, f);
        px.* = mix(c, v.back, 0.82 * (1 - weight(v.points, f * v.scale.span(), v.scale, v.invert)));
    }
    try p.image(r, n, 1, row);
}

/// The scale, veiled where the range leaves it out; the handles as notches across it with a
/// knob under it: the inner solid (full effect from there), the outer hollow (none from there).
fn paint(v: *const Paint, p: *Painter, a: Rect) Allocator.Error!void {
    const left = a.x + v.inset;
    const w = @max(a.w - 2 * v.inset, 1);
    const bar: Rect = .{ .x = left, .y = a.y + 3, .w = w, .h = 12 };
    try strip(p, v, bar);
    for (v.points, 0..) |pt, k| {
        const inner = k == 1 or k == 2;
        const cx = @round(left + w * place(pt, v.scale));
        try p.rect(.{ .x = cx - 0.5, .y = bar.y - 2, .w = 1, .h = bar.h + 4 }, if (inner) v.knob else v.knob & 0x00ffffff | 0x90000000, 0, 0);
        const r: f32 = 4;
        const cy = bar.y + bar.h + 6;
        try p.rect(.{ .x = cx - r - 1, .y = cy - r - 1, .w = 2 * r + 2, .h = 2 * r + 2 }, 0x80000000, r + 1, 0);
        try p.rect(.{ .x = cx - r, .y = cy - r, .w = 2 * r, .h = 2 * r }, v.knob, r, 0);
        if (!inner) try p.rect(.{ .x = cx - r + 2, .y = cy - r + 2, .w = 2 * r - 4, .h = 2 * r - 4 }, v.hollow, r - 2, 0);
    }
}
