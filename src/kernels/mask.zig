//! Masks on pixels: where a module acts, as a weight in [0, 1] per pixel.
//!
//! A mask is parts combined in order, each a range on one channel of a picture (a trapezoid on
//! luminance, R, G, B, hue or chroma), a shape drawn on it (a gradient, an ellipse, a path) or a plane
//! made before (a named mask). The weight starts
//! at 0 when the first part adds and at 1 when it intersects or subtracts; each part's own
//! weight `w` then combines into it: add `m + w − m·w`, intersect `m·w`, subtract `m·(1 − w)`.
//! It is then refined: edges that follow the picture's (a guided filter guided by the
//! luminance), a blur, a contrast. A module mixes its result with its input by it:
//! `in + (module(in) − in) × mask × opacity`.
//!
//! Luminance and R, G, B are read on a perceptual scale from 0 to 100: how light the value looks
//! in the finished picture (CIE L* of AgX's rendering of a grey of that light). 0 is black, an
//! 18 % grey about 53, a stop over it 66, three under 16, white 100. "Shadows" and "highlights"
//! then mean what the eye sees, in every module. Hue and chroma are Oklab's
//! (hue in degrees from 0 to 360; chroma times 250, so 100 is a very saturated colour).
//!
//! Every function a pixel needs is written once, for the CPU driver here and the GPU entry
//! points; the GPU runs one part per dispatch, the CPU all of a pixel's parts at once.

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;
const fastmath = core.fastmath;
const Mat3 = core.Mat3;
const Allocator = std.mem.Allocator;
const agx = @import("agx.zig");

pub const Channel = enum(u32) { luminance, red, green, blue, hue, chroma };
pub const Op = enum(u32) { add, intersect, subtract };

/// A trapezoid on one channel: no effect at `points[0]` or below, full from `points[1]` to
/// `points[2]`, none again from `points[3]`. On hue the points may run past 360.
pub const Range = struct {
    channel: Channel,
    points: [4]f32,
    invert: bool = false,
};

/// A shape on the upright picture: positions are fractions of its width and height (0, 0 the
/// top left corner), lengths fractions of its longer side.
pub const Shape = union(enum) {
    /// No effect at `from`, full at `to` and beyond, eased between.
    gradient: struct { from: [2]f32, to: [2]f32 },
    /// Full inside, fading to none over `feather` (a fraction of the radii) outside; `angle` in
    /// degrees, clockwise.
    ellipse: struct { centre: [2]f32, radii: [2]f32, angle: f32 = 0, feather: f32 = 0.5 },
    /// Full inside the closed line through `segments` (as `flatten` makes them: x0, y0, x1, y1
    /// in fractions of the width and height), fading to none over `feather` (a fraction of the
    /// longer side) outside. Any loop is inside.
    path: struct { segments: []const Pixel, feather: f32 },
};

/// A point of a path and its handles, offsets from it (fractions of the width and height).
pub const PathNode = struct { at: [2]f32, in: [2]f32 = .{ 0, 0 }, out: [2]f32 = .{ 0, 0 } };

/// The most straight pieces one curve of a path becomes.
pub const max_pieces = 32;
/// A curve becomes a piece per this length of its handles' polygon (a fraction of the picture).
const piece_length = 0.008;

/// The pieces the curve from `a` to `b` becomes: one when straight.
fn pieces(a: PathNode, b: PathNode) u32 {
    if (a.out[0] == 0 and a.out[1] == 0 and b.in[0] == 0 and b.in[1] == 0) return 1;
    const p1: [2]f32 = .{ a.at[0] + a.out[0], a.at[1] + a.out[1] };
    const p2: [2]f32 = .{ b.at[0] + b.in[0], b.at[1] + b.in[1] };
    const len = dist(a.at, p1) + dist(p1, p2) + dist(p2, b.at);
    return @intFromFloat(std.math.clamp(@ceil(len / piece_length), 4, max_pieces));
}

fn dist(a: [2]f32, b: [2]f32) f32 {
    return @sqrt((a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1]));
}

/// How many segments `flatten` makes of the closed path through `nodes`.
pub fn flatLen(nodes: []const PathNode) usize {
    var n: usize = 0;
    for (nodes, 0..) |a, k| n += pieces(a, nodes[(k + 1) % nodes.len]);
    return n;
}

/// The closed path through `nodes` as straight segments into `out` (`flatLen` of them).
pub fn flatten(nodes: []const PathNode, out: []Pixel) void {
    std.debug.assert(out.len == flatLen(nodes));
    var at: usize = 0;
    for (nodes, 0..) |a, k| {
        const b = nodes[(k + 1) % nodes.len];
        const n = pieces(a, b);
        const p0 = a.at;
        const p1: [2]f32 = .{ a.at[0] + a.out[0], a.at[1] + a.out[1] };
        const p2: [2]f32 = .{ b.at[0] + b.in[0], b.at[1] + b.in[1] };
        const p3 = b.at;
        var prev = p0;
        for (1..n + 1) |j| {
            const t: f32 = @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(n));
            const q = if (j == n) p3 else cubic(p0, p1, p2, p3, t);
            out[at] = .{ prev[0], prev[1], q[0], q[1] };
            at += 1;
            prev = q;
        }
    }
}

fn cubic(p0: [2]f32, p1: [2]f32, p2: [2]f32, p3: [2]f32, t: f32) [2]f32 {
    const u = 1 - t;
    const b0 = u * u * u;
    const b1 = 3 * u * u * t;
    const b2 = 3 * u * t * t;
    const b3 = t * t * t;
    return .{ b0 * p0[0] + b1 * p1[0] + b2 * p2[0] + b3 * p3[0], b0 * p0[1] + b1 * p1[1] + b2 * p2[1] + b3 * p3[1] };
}

pub const Part = struct {
    op: Op,
    source: union(enum) {
        range: Range,
        shape: Shape,
        /// A plane made before: the index of a named mask.
        plane: u32,
    },
};

/// The most parts a mask may have.
pub const max_parts = 32;

/// Where the pixels of a picture lie in the whole upright one: pixel (x, y) of the picture
/// (its centre, x + ½, y + ½) is at (`m[0]`·x + `m[1]`·y + `m[2]`, `m[3]`·x + `m[4]`·y + `m[5]`)
/// in pixels of the upright picture, whose size is `size`. A view that is a part, smaller, or in
/// the sensor's orientation says so here; shapes then fall on the same spot of the photo.
pub const Place = struct {
    m: [6]f64,
    size: [2]f64,
    /// Pixels of the picture per pixel of the whole one at full size (radii of refinements).
    scale: f32 = 1,

    /// A picture that is the whole upright one.
    pub fn whole(width: u32, height: u32) Place {
        return .{ .m = .{ 1, 0, 0.5, 0, 1, 0.5 }, .size = .{ @floatFromInt(width), @floatFromInt(height) } };
    }
};

/// A shape as a pixel evaluates it: two affine functions of the pixel's position (`a[0..3]`
/// and `a[3..6]`), so the view's place and the shape's own geometry cost nothing per pixel.
/// A gradient reads `t` = the first (0 at `from`, 1 at `to`); an ellipse the distance of
/// (first, second) from 0, 1 on its edge.
pub const Drawn = struct {
    kind: Kind,
    a: [6]f32,
    feather: f32,
    /// A path's: its segments, the scales from fractions of the width and height to fractions
    /// of the longer side, the box (in those) beyond which no pixel is reached.
    segments: []const Pixel = &.{},
    scale: [2]f32 = .{ 1, 1 },
    box: [4]f32 = .{ 0, 0, 0, 0 },

    pub const Kind = enum(u32) { gradient, ellipse, path };
};

/// `shape` for pixels placed by `place`.
pub fn drawn(shape: Shape, place: Place) Drawn {
    const m = place.m;
    const w = place.size[0];
    const h = place.size[1];
    switch (shape) {
        .gradient => |g| {
            const fx = g.from[0] * w;
            const fy = g.from[1] * h;
            const dx = g.to[0] * w - fx;
            const dy = g.to[1] * h - fy;
            const len2 = dx * dx + dy * dy;
            // t = (u − from)·d / |d|², u the upright position.
            const gx = dx / len2;
            const gy = dy / len2;
            const a: [3]f64 = .{ gx * m[0] + gy * m[3], gx * m[1] + gy * m[4], gx * (m[2] - fx) + gy * (m[5] - fy) };
            return .{ .kind = .gradient, .a = .{ @floatCast(a[0]), @floatCast(a[1]), @floatCast(a[2]), 0, 0, 0 }, .feather = 0 };
        },
        .ellipse => |e| {
            const long = @max(w, h);
            const cx = e.centre[0] * w;
            const cy = e.centre[1] * h;
            const rx = e.radii[0] * long;
            const ry = e.radii[1] * long;
            // Into the ellipse's own frame: turned back by its angle, then over its radii.
            const t = std.math.degreesToRadians(@as(f64, e.angle));
            const c = @cos(t);
            const sn = @sin(t);
            const r: [2][2]f64 = .{ .{ c / rx, sn / rx }, .{ -sn / ry, c / ry } };
            var a: [6]f32 = undefined;
            for (0..2) |row| {
                a[row * 3 + 0] = @floatCast(r[row][0] * m[0] + r[row][1] * m[3]);
                a[row * 3 + 1] = @floatCast(r[row][0] * m[1] + r[row][1] * m[4]);
                a[row * 3 + 2] = @floatCast(r[row][0] * (m[2] - cx) + r[row][1] * (m[5] - cy));
            }
            return .{ .kind = .ellipse, .a = a, .feather = e.feather };
        },
        .path => |pa| {
            // A pixel's place in fractions of the longer side, where the segments are scaled to.
            const long = @max(w, h);
            var a: [6]f32 = undefined;
            for (0..6) |k| a[k] = @floatCast(m[k] / long);
            const sx: f32 = @floatCast(w / long);
            const sy: f32 = @floatCast(h / long);
            var bounds: [4]f32 = .{ std.math.inf(f32), std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };
            for (pa.segments) |sg| {
                bounds[0] = @min(bounds[0], @min(sg[0], sg[2]) * sx);
                bounds[1] = @min(bounds[1], @min(sg[1], sg[3]) * sy);
                bounds[2] = @max(bounds[2], @max(sg[0], sg[2]) * sx);
                bounds[3] = @max(bounds[3], @max(sg[1], sg[3]) * sy);
            }
            const f = pa.feather;
            return .{ .kind = .path, .a = a, .feather = f, .segments = pa.segments, .scale = .{ sx, sy }, .box = .{ bounds[0] - f, bounds[1] - f, bounds[2] + f, bounds[3] + f } };
        },
    }
}

/// 0 to 1 with an eased start and end.
inline fn smooth(t: f32) f32 {
    const c = std.math.clamp(t, 0, 1);
    return c * c * (3 - 2 * c);
}

/// The weight of a shape (as `drawn` makes it) at pixel (`x`, `y`).
pub inline fn shapeWeight(ellipse: bool, a0: f32, a1: f32, a2: f32, a3: f32, a4: f32, a5: f32, feather: f32, x: u32, y: u32) f32 {
    const fx: f32 = @floatFromInt(x);
    const fy: f32 = @floatFromInt(y);
    const u = @mulAdd(f32, a0, fx, @mulAdd(f32, a1, fy, a2));
    if (!ellipse) return smooth(u);
    const v = @mulAdd(f32, a3, fx, @mulAdd(f32, a4, fy, a5));
    const r = @sqrt(u * u + v * v);
    if (feather > 0) return 1 - smooth((r - 1) / feather);
    return if (r <= 1) 1 else 0;
}

/// The weight of a path (as `drawn` makes it: `a` to fractions of the longer side, segments
/// `segments.v[first..][0..count]` scaled by `sx`, `sy`, box `b*`) at pixel (`x`, `y`): 1 inside
/// (a winding number not 0), fading over `feather` outside.
pub inline fn pathWeight(segments: anytype, first: u32, count: u32, a0: f32, a1: f32, a2: f32, a3: f32, a4: f32, a5: f32, sx: f32, sy: f32, bx0: f32, by0: f32, bx1: f32, by1: f32, feather: f32, x: u32, y: u32) f32 {
    const fx: f32 = @floatFromInt(x);
    const fy: f32 = @floatFromInt(y);
    const u = @mulAdd(f32, a0, fx, @mulAdd(f32, a1, fy, a2));
    const v = @mulAdd(f32, a3, fx, @mulAdd(f32, a4, fy, a5));
    if (u < bx0 or u > bx1 or v < by0 or v > by1) return 0;
    var winding: i32 = 0;
    var near: f32 = std.math.inf(f32);
    var k: u32 = 0;
    while (k < count) : (k += 1) {
        const sg = segments.v[first + k];
        const x0 = sg[0] * sx;
        const y0 = sg[1] * sy;
        const x1 = sg[2] * sx;
        const y1 = sg[3] * sy;
        const dx = x1 - x0;
        const dy = y1 - y0;
        const ux = u - x0;
        const vy = v - y0;
        // Which side of the segment the pixel is: > 0 on its left.
        const side = dx * vy - dy * ux;
        if (y0 <= v) {
            if (y1 > v and side > 0) winding += 1;
        } else if (y1 <= v and side < 0) winding -= 1;
        const len2 = dx * dx + dy * dy;
        const t = if (len2 > 0) std.math.clamp((ux * dx + vy * dy) / len2, 0, 1) else 0;
        const ex = ux - t * dx;
        const ey = vy - t * dy;
        near = @min(near, ex * ex + ey * ey);
    }
    if (winding != 0) return 1;
    if (!(feather > 0)) return 0;
    return 1 - smooth(@sqrt(near) / feather);
}

/// What is done to a combined mask, in this order. Radii are in pixels of the picture at its
/// full size (a smaller view scales them).
pub const Refine = struct {
    /// The radius of the guided filter that makes the mask's edges follow the picture's.
    feather: f32 = 0,
    /// A Gaussian's standard deviation.
    blur: f32 = 0,
    /// -1 to 1, 0 changes nothing.
    contrast: f32 = 0,
};

pub const Mask = struct {
    parts: []const Part,
    refine: Refine = .{},
};

// --- The scale and the channels -------------------------------------------------------------

/// How light `v` (four lanes at once) looks in the finished picture, on 0-100: CIE L* of what
/// AgX makes of a grey of that light on the display. 0 black, about 53 an 18 % grey, 100 white.
pub inline fn perceptual(v: Pixel) Pixel {
    const y = fastmath.pow(simd.clamp(agx.curve(v), 0, 1), simd.splat(agx.display_gamma));
    const cube = @mulAdd(Pixel, fastmath.pow(y, simd.splat(1.0 / 3.0)), simd.splat(116), simd.splat(-16));
    const linear = y * simd.splat(24389.0 / 27.0);
    return simd.clamp(@select(f32, y > simd.splat(216.0 / 24389.0), cube, linear), 0, 100);
}

/// The luminance of linear Rec.2020: the Y row of its matrix to XYZ.
const luminance_row: [3]f32 = blk: {
    const m = core.color.Primaries.rec2020.rgbToXyz() orelse unreachable;
    break :blk .{ @floatCast(m.rows[1][0]), @floatCast(m.rows[1][1]), @floatCast(m.rows[1][2]) };
};

pub inline fn luminance(p: Pixel) f32 {
    return p[0] * luminance_row[0] + p[1] * luminance_row[1] + p[2] * luminance_row[2];
}

/// Linear Rec.2020 to Oklab's cone responses (its M1 after Rec.2020 to XYZ: the same white).
pub const lms_of_rec2020: Mat3 = blk: {
    const m1: Mat3 = .{ .rows = .{
        .{ 0.8189330101, 0.3618667424, -0.1288597137 },
        .{ 0.0329845436, 0.9293118715, 0.0361456387 },
        .{ 0.0482003018, 0.2643662691, 0.6338517070 },
    } };
    break :blk m1.mul(core.color.Primaries.rec2020.rgbToXyz() orelse unreachable);
};
const to_lms: Mat3.Kernel = lms_of_rec2020.kernel();

/// The cone responses' cube roots to Oklab's L, a, b.
pub const lab_of_lms: Mat3 = .{ .rows = .{
    .{ 0.2104542553, 0.7936177850, -0.0040720468 },
    .{ 1.9779984951, -2.4285922050, 0.4505937099 },
    .{ 0.0259040371, 0.7827717662, -0.8086757660 },
} };
const to_lab: Mat3.Kernel = lab_of_lms.kernel();

/// Oklab of linear Rec.2020 `p`: L, a, b in the first three lanes.
pub inline fn oklab(p: Pixel) Pixel {
    const lms = to_lms.apply(p);
    const root = fastmath.pow(@abs(lms), simd.splat(1.0 / 3.0));
    return to_lab.apply(@select(f32, lms < simd.splat(0), -root, root));
}

/// atan(t) for t in [0, 1], within 1e-5 radians.
inline fn atanUnit(t: f32) f32 {
    const t2 = t * t;
    var poly: f32 = -0.01172120;
    inline for (.{ 0.05265332, -0.11643287, 0.19354346, -0.33262347, 0.99997726 }) |c| poly = @mulAdd(f32, poly, t2, c);
    return t * poly;
}

/// The angle of (`x`, `y`) in degrees, in [0, 360); 0 for the origin.
pub inline fn angle(y: f32, x: f32) f32 {
    const ax = @abs(x);
    const ay = @abs(y);
    const hi = @max(ax, ay);
    if (hi == 0) return 0;
    var a = atanUnit(@min(ax, ay) / hi);
    if (ay > ax) a = std.math.pi / 2.0 - a;
    if (x < 0) a = std.math.pi - a;
    if (y < 0) a = -a;
    const deg = a * (180.0 / std.math.pi);
    return if (deg < 0) deg + 360 else deg;
}

/// What `channel` reads of linear Rec.2020 `p`.
pub inline fn channelValue(p: Pixel, channel: Channel) f32 {
    switch (channel) {
        .hue, .chroma => {
            const lab = oklab(p);
            if (channel == .hue) return angle(lab[2], lab[1]);
            return @min(@sqrt(lab[1] * lab[1] + lab[2] * lab[2]) * 250, 100);
        },
        else => {
            const s = perceptual(.{ luminance(p), p[0], p[1], p[2] });
            return switch (channel) {
                .luminance => s[0],
                .red => s[1],
                .green => s[2],
                else => s[3],
            };
        },
    }
}

/// The weight of value `v` in the trapezoid `p0`..`p3` (a hue below `p0` is read a turn on).
pub inline fn trapezoid(v_in: f32, p0: f32, p1: f32, p2: f32, p3: f32, hue: bool) f32 {
    const v = if (hue and v_in < p0) v_in + 360 else v_in;
    if (v < p1) {
        if (v < p0) return 0;
        return if (p1 > p0) (v - p0) / (p1 - p0) else 1;
    }
    if (v > p2) {
        if (v > p3) return 0;
        return if (p3 > p2) (p3 - v) / (p3 - p2) else 1;
    }
    return 1;
}

/// Chroma under which a colour counts as grey, with no hue: a hue range takes it only in part,
/// fading to nothing at 0 (the angle of almost nothing is noise).
pub const grey_chroma: f32 = 6;

/// The weight of a range given as numbers, on pixel `p` scaled by `prescale` first.
pub inline fn rangeWeight(p: Pixel, prescale: f32, channel: Channel, p0: f32, p1: f32, p2: f32, p3: f32, invert: bool) f32 {
    const q = simd.withAlpha(p * simd.splat(prescale), 0);
    var w = trapezoid(channelValue(q, channel), p0, p1, p2, p3, channel == .hue);
    if (channel == .hue) w *= @min(channelValue(q, .chroma) / grey_chroma, 1);
    return if (invert) 1 - w else w;
}

/// What a sample of pixels holds, as a mask reads them: the span of most of their lightness
/// and chroma, and of their hue when enough of them have one; each `[low, high]`, a hue's high
/// past 360 when the span crosses 0°.
pub const Sampled = struct {
    lightness: [2]f32,
    hue: ?[2]f32,
    chroma: [2]f32,
};

/// The share of a sample left out at each end of a span (stray pixels, noise).
pub const sample_trim = 0.05;

/// `pixels` (linear Rec.2020, scaled by `prescale` first) as `Sampled`; null for none. `work`
/// holds as many floats as there are pixels.
pub fn sampled(pixels: []const Pixel, prescale: f32, work: []f32) ?Sampled {
    std.debug.assert(work.len >= pixels.len);
    if (pixels.len == 0) return null;
    const n = pixels.len;
    var out: Sampled = .{ .lightness = undefined, .hue = null, .chroma = undefined };
    const s = simd.splat(prescale);
    for (pixels, work[0..n]) |p, *v| v.* = channelValue(simd.withAlpha(p * s, 0), .luminance);
    out.lightness = span(work[0..n]);
    for (pixels, work[0..n]) |p, *v| v.* = channelValue(simd.withAlpha(p * s, 0), .chroma);
    out.chroma = span(work[0..n]);
    // Hues of the pixels with a colour; too few of them: no hue.
    var k: usize = 0;
    for (pixels) |p| {
        const q = simd.withAlpha(p * s, 0);
        if (channelValue(q, .chroma) < grey_chroma) continue;
        work[k] = channelValue(q, .hue);
        k += 1;
    }
    if (k * 2 < n) return out;
    const hues = work[0..k];
    std.mem.sort(f32, hues, {}, std.sort.asc(f32));
    // The arc they fill: the circle without its widest empty gap.
    var gap_at: usize = 0;
    var gap: f32 = hues[0] + 360 - hues[k - 1];
    for (1..k) |i| if (hues[i] - hues[i - 1] > gap) {
        gap = hues[i] - hues[i - 1];
        gap_at = i;
    };
    // From the gap's far side round: trimmed at both ends.
    const drop: usize = @intFromFloat(@floor(@as(f32, @floatFromInt(k)) * sample_trim));
    const first = (gap_at + drop) % k;
    const last = (gap_at + k - 1 - drop) % k;
    var lo = hues[first];
    var hi = hues[last];
    if (hi < lo) hi += 360;
    if (lo >= 360) lo -= 360;
    out.hue = .{ lo, hi };
    return out;
}

/// The span of `v` without `sample_trim` at each end (sorted in place).
fn span(v: []f32) [2]f32 {
    std.mem.sort(f32, v, {}, std.sort.asc(f32));
    const drop: usize = @intFromFloat(@floor(@as(f32, @floatFromInt(v.len)) * sample_trim));
    return .{ v[drop], v[v.len - 1 - drop] };
}

/// Where a mask starts when its first part is `op`.
pub inline fn start(op: Op) f32 {
    return if (op == .add) 0 else 1;
}

/// `m` with a part's weight `w` combined into it by `op`.
pub inline fn combine(m: f32, w: f32, op: Op) f32 {
    return switch (op) {
        .add => m + w - m * w,
        .intersect => m * w,
        .subtract => m * (1 - w),
    };
}

/// The contrast curve of `c` (in -1..1) on `m`: steeper or flatter around one half, 0 and 1
/// kept. `gamma` is `contrastGamma(c)`.
pub inline fn curve(m: f32, gamma: f32) f32 {
    const v = fastmath.pow(@Vector(2, f32){ m, 1 - m }, @as(@Vector(2, f32), @splat(gamma)));
    const sum = v[0] + v[1];
    return if (sum > 0) v[0] / sum else m;
}

pub fn contrastGamma(c: f32) f32 {
    return std.math.exp2(3 * c);
}

/// A pixel mixed with its exposed self by weight `w`: `p × (1 + (factor − 1) × w)`.
pub inline fn exposed(p: Pixel, factor: f32, w: f32) Pixel {
    return simd.withAlpha(p * simd.splat(@mulAdd(f32, factor - 1, w, 1)), p[3]);
}

/// A pixel mixed with itself through matrix `k` plus `offset` by weight `w`:
/// `p + (k·p + offset − p) × w`.
pub inline fn rebalanced(p: Pixel, k: core.Mat3.Kernel, offset: Pixel, w: f32) Pixel {
    const q = k.apply(p) + offset;
    return simd.withAlpha(@mulAdd(Pixel, q - p, simd.splat(w), p), p[3]);
}

// --- The guided filter, and boxes -----------------------------------------------------------

/// The guided filter's regularisation, on the guide's 0-1 scale: edges much fainter than its
/// square root (3 units of the 0-100 scale) are smoothed over, stronger ones kept.
pub const guide_epsilon: f32 = 1e-3;

/// The guide of a pixel: its perceptual luminance on 0-1.
pub inline fn guide(p: Pixel, prescale: f32) f32 {
    return perceptual(simd.splat(luminance(p) * prescale))[0] * 0.01;
}

/// What the guided filter box-filters first: the guide, the mask, their squares and product.
pub inline fn guideInputs(i: f32, m: f32) Pixel {
    return .{ i, m, i * i, i * m };
}

/// From the means of `guideInputs` to the filter's coefficients a and b.
pub inline fn guideCoefficients(means: Pixel) Pixel {
    const var_i = means[2] - means[0] * means[0];
    const cov = means[3] - means[0] * means[1];
    const a = cov / (@max(var_i, 0) + guide_epsilon);
    return .{ a, means[1] - a * means[0], 0, 0 };
}

/// The filtered mask from the means of the coefficients and the guide.
pub inline fn guided(means: Pixel, i: f32) f32 {
    return std.math.clamp(@mulAdd(f32, means[0], i, means[1]), 0, 1);
}

/// A box filter along one line: `dst.v[at(k)]` = the mean of `src.v[at(j)]` for |j − k| ≤
/// `radius` within the line of `n`, where `at(k) = first + k × step`. Running sums, started
/// afresh every block of outputs so their rounding never builds up. `src` and `dst` have a `v`
/// to index (a slice wrapper on the CPU, a storage buffer on the GPU); they may not be the same.
pub inline fn boxLine(src: anytype, dst: anytype, first: u32, step: u32, n: u32, radius: u32) void {
    const block = @max(2 * radius + 1, 64);
    var sum: Pixel = simd.splat(0);
    var k: u32 = 0;
    while (k < n) : (k += 1) {
        const lo = if (k > radius) k - radius else 0;
        const hi = @min(k + radius, n - 1);
        if (k % block == 0) {
            sum = simd.splat(0);
            var j = lo;
            while (j <= hi) : (j += 1) sum += src.v[first + j * step];
        } else {
            // Slide: the one that came in on the right, the one that left on the left.
            if (k + radius <= n - 1) sum += src.v[first + hi * step];
            if (k > radius) sum -= src.v[first + (lo - 1) * step];
        }
        const count: f32 = @floatFromInt(hi - lo + 1);
        dst.v[first + k * step] = sum * simd.splat(1 / count);
    }
}

/// The box radius in pixels of a view at `scale` (its pixels per pixel of the full picture)
/// for a radius of `r` full-size pixels.
pub fn scaledRadius(r: f32, scale: f32) u32 {
    const v = @round(r * scale);
    return if (v >= 1) @intFromFloat(@min(v, 65535)) else 0;
}

/// Three boxes of radius b have the variance b(b + 1): the b for a Gaussian of `sigma`.
pub fn blurRadius(sigma: f32, scale: f32) u32 {
    const s = sigma * scale;
    if (!(s >= 0.5)) return 0;
    return @intFromFloat(@min(@round(@sqrt(s * s + 0.25) - 0.5), 65535));
}

// --- What the GPU entry points receive ------------------------------------------------------

/// One part, one dispatch.
pub const PartPush = extern struct {
    count: u32,
    /// The picture's width: a shape needs each pixel's position.
    width: u32,
    op: u32,
    /// What the part reads: one of `Source`.
    source: u32,
    channel: u32,
    invert: u32,
    /// 1 when this is the mask's first part: it starts the mask instead of combining.
    first: u32,
    p0: f32,
    p1: f32,
    p2: f32,
    p3: f32,
    prescale: f32,
    /// A shape's `Drawn`.
    a0: f32 = 0,
    a1: f32 = 0,
    a2: f32 = 0,
    a3: f32 = 0,
    a4: f32 = 0,
    a5: f32 = 0,
    feather: f32 = 0,
    /// A path's segments in the segments buffer, its scales and its box (`Drawn`).
    seg_first: u32 = 0,
    seg_count: u32 = 0,
    sx: f32 = 1,
    sy: f32 = 1,
    bx0: f32 = 0,
    by0: f32 = 0,
    bx1: f32 = 0,
    by1: f32 = 0,

    pub const Source = enum(u32) { range, plane, gradient, ellipse, path };
};

/// The weight of part `p` (a pointer to a `PartPush`: on the device the push constants, read
/// field by field) at pixel `i`; `picture`, `plane` and `segments` are indexable through `v`.
pub inline fn partWeight(p: anytype, picture: anytype, plane: anytype, segments: anytype, i: u32) f32 {
    const source = p.source;
    if (source == @backingInt(PartPush.Source.plane)) return plane.v[i];
    if (source == @backingInt(PartPush.Source.range))
        return rangeWeight(picture.v[i], p.prescale, @fromBackingInt(@intCast(p.channel)), p.p0, p.p1, p.p2, p.p3, p.invert != 0);
    const width = p.width;
    if (source == @backingInt(PartPush.Source.path))
        return pathWeight(segments, p.seg_first, p.seg_count, p.a0, p.a1, p.a2, p.a3, p.a4, p.a5, p.sx, p.sy, p.bx0, p.by0, p.bx1, p.by1, p.feather, i % width, i / width);
    return shapeWeight(source == @backingInt(PartPush.Source.ellipse), p.a0, p.a1, p.a2, p.a3, p.a4, p.a5, p.feather, i % width, i / width);
}

/// What `mask_refine` does to a mask, its picture and a work plane, one pixel per invocation.
pub const Mode = enum(u32) {
    /// work = guideInputs(guide(picture), mask)
    guide_inputs,
    /// work = guideCoefficients(work)
    guide_coefficients,
    /// mask = guided(work, guide(picture))
    guide_apply,
    /// work = (mask, 0, 0, 0)
    spread,
    /// mask = work.x
    gather,
    /// mask = curve(mask, gamma)
    curve,
};

pub const RefinePush = extern struct {
    count: u32,
    mode: u32,
    prescale: f32,
    gamma: f32,
};

/// One pass of a box: along rows (`columns` 0: one invocation per row) or along columns.
pub const BoxPush = extern struct {
    width: u32,
    height: u32,
    radius: u32,
    columns: u32,

    pub fn lines(p: BoxPush) u32 {
        return if (p.columns != 0) p.width else p.height;
    }
};

/// A pixel of a refinement pass, as the GPU runs it (`picture`, `mask`, `work` are indexable
/// through `v`).
pub inline fn refinePixel(picture: anytype, mask: anytype, work: anytype, p: RefinePush, i: u32) void {
    switch (@as(Mode, @fromBackingInt(@intCast(p.mode)))) {
        .guide_inputs => work.v[i] = guideInputs(guide(picture.v[i], p.prescale), mask.v[i]),
        .guide_coefficients => work.v[i] = guideCoefficients(work.v[i]),
        .guide_apply => mask.v[i] = guided(work.v[i], guide(picture.v[i], p.prescale)),
        .spread => work.v[i] = .{ mask.v[i], 0, 0, 0 },
        .gather => mask.v[i] = work.v[i][0],
        .curve => mask.v[i] = curve(mask.v[i], p.gamma),
    }
}

/// One line of a box pass (`line` < `p.lines()`).
pub inline fn boxPass(src: anytype, dst: anytype, p: BoxPush, line: u32) void {
    if (p.columns != 0) boxLine(src, dst, line, p.width, p.height, p.radius) else boxLine(src, dst, line * p.width, 1, p.width, p.radius);
}

pub const ExposurePush = extern struct {
    count: u32,
    factor: f32,
    opacity: f32,
};

/// A mask shown over the picture, in the scene's light (AgX forms it after): the picture made
/// a dim grey (its luminance at half), then mixed towards a yellow by the mask's weight times
/// `strength`, so shadows picked show as clearly as highlights.
pub const overlay = struct {
    pub const grey: core.Mat3.Kernel = .{ .cols = .{
        @splat(luminance_row[0] * 0.5),
        @splat(luminance_row[1] * 0.5),
        @splat(luminance_row[2] * 0.5),
    } };
    pub const yellow: Pixel = .{ 0.9, 0.55, 0.02, 0 };
    pub const strength: f32 = 0.75;
};

/// The push constants of a matrix through a mask (`rebalanced`).
pub const MatrixPush = extern struct {
    /// The matrix as `Mat3.Kernel` holds it: three columns of four.
    cols: [3][4]f32,
    /// Added after the matrix (the fourth lane unused).
    offset: [4]f32,
    count: u32,
    opacity: f32,
    /// 0: no mask, the opacity alone weighs every pixel.
    masked: u32,

    pub fn init(k: core.Mat3.Kernel, offset: Pixel, count: u32, opacity: f32, masked: bool) MatrixPush {
        return .{ .cols = .{ k.cols[0], k.cols[1], k.cols[2] }, .offset = .{ offset[0], offset[1], offset[2], 0 }, .count = count, .opacity = opacity, .masked = @intFromBool(masked) };
    }
};

// --- The CPU driver -------------------------------------------------------------------------

const Pixels = struct { v: []Pixel };
const ConstPixels = struct { v: []const Pixel };
const Floats = struct { v: []f32 };

/// Writes `mask` evaluated on `picture` (scaled by `prescale` when read, placed in the whole
/// picture by `place`) into `out`, one weight per pixel, then refines it at `place.scale`.
/// `planes` are the named masks parts refer to. No parts: the whole picture.
pub fn evaluate(gpa: Allocator, io: std.Io, picture: core.Image, mask: Mask, planes: []const []const f32, prescale: f32, place: Place, out: []f32) (Allocator.Error || error{Canceled})!void {
    std.debug.assert(out.len == picture.pixels.len);
    std.debug.assert(mask.parts.len <= max_parts);
    var shapes: [max_parts]Drawn = undefined;
    for (mask.parts, 0..) |part, n| if (part.source == .shape) {
        shapes[n] = drawn(part.source.shape, place);
    };
    const ctx: EvalContext = .{ .picture = picture, .parts = mask.parts, .shapes = &shapes, .planes = planes, .prescale = prescale, .out = out };
    try rows(io, picture, &ctx, EvalContext.band);
    try refine(gpa, io, picture, mask.refine, prescale, place.scale, out);
}

/// The most segments of the paths near one row a CPU band keeps aside.
const row_segments = 1024;

const EvalContext = struct {
    picture: core.Image,
    parts: []const Part,
    shapes: *const [max_parts]Drawn,
    planes: []const []const f32,
    prescale: f32,
    out: []f32,

    fn band(c: *const EvalContext, begin: usize, end: usize) void {
        const w = c.picture.width;
        // A path whose rows lie along the photo's (no quarter turn) reads, row by row, only the
        // segments near that row: the same weights (a segment farther than the feather is never
        // the nearest that counts, nor crosses the row), far fewer to read.
        var near: [row_segments]Pixel = undefined;
        var from: [max_parts]usize = @splat(0);
        var count: [max_parts]usize = @splat(0);
        var culled: [max_parts]bool = @splat(false);
        for (begin..end) |y| {
            var used: usize = 0;
            for (c.parts, 0..) |part, n| {
                culled[n] = false;
                if (part.source != .shape) continue;
                const d = &c.shapes[n];
                if (d.kind != .path or d.a[3] != 0) continue;
                const v = @mulAdd(f32, d.a[4], @floatFromInt(y), d.a[5]);
                from[n] = used;
                for (d.segments) |sg| {
                    const lo = @min(sg[1], sg[3]) * d.scale[1] - d.feather;
                    const hi = @max(sg[1], sg[3]) * d.scale[1] + d.feather;
                    if (v < lo or v > hi) continue;
                    if (used == near.len) break;
                    near[used] = sg;
                    used += 1;
                } else {
                    count[n] = used - from[n];
                    culled[n] = true;
                    continue;
                }
                // Too many near this row: all of them, as the device reads them.
                used = from[n];
            }
            for (y * w..(y + 1) * w) |i| {
                const p = c.picture.pixels[i];
                var m: f32 = if (c.parts.len == 0) 1 else start(c.parts[0].op);
                for (c.parts, 0..) |part, n| {
                    const weight = switch (part.source) {
                        .range => |r| rangeWeight(p, c.prescale, r.channel, r.points[0], r.points[1], r.points[2], r.points[3], r.invert),
                        .shape => blk: {
                            const d = &c.shapes[n];
                            const x: u32 = @intCast(i % w);
                            const yy: u32 = @intCast(y);
                            if (d.kind == .path) {
                                const segs: ConstPixels = .{ .v = if (culled[n]) near[from[n]..][0..count[n]] else d.segments };
                                break :blk pathWeight(segs, 0, @intCast(segs.v.len), d.a[0], d.a[1], d.a[2], d.a[3], d.a[4], d.a[5], d.scale[0], d.scale[1], d.box[0], d.box[1], d.box[2], d.box[3], d.feather, x, yy);
                            }
                            break :blk shapeWeight(d.kind == .ellipse, d.a[0], d.a[1], d.a[2], d.a[3], d.a[4], d.a[5], d.feather, x, yy);
                        },
                        .plane => |k| c.planes[k][i],
                    };
                    m = combine(m, weight, part.op);
                }
                c.out[i] = m;
            }
        }
    }
};

fn rows(io: std.Io, picture: core.Image, ctx: anytype, comptime func: anytype) error{Canceled}!void {
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, grain, ctx, func);
}

/// The refinements of `r` on `mask` (of `picture`'s size) in place.
pub fn refine(gpa: Allocator, io: std.Io, picture: core.Image, r: Refine, prescale: f32, scale: f32, mask: []f32) (Allocator.Error || error{Canceled})!void {
    const feather = scaledRadius(r.feather, scale);
    const blur = blurRadius(r.blur, scale);
    if (feather != 0 or blur != 0) {
        const n = picture.pixels.len;
        const work = try gpa.alloc(Pixel, n);
        defer gpa.free(work);
        const temp = try gpa.alloc(Pixel, n);
        defer gpa.free(temp);
        const w: Pixels = .{ .v = work };
        const m: Floats = .{ .v = mask };
        const pic: Pixels = .{ .v = picture.pixels };
        const dims: Dims = .{ .width = picture.width, .height = picture.height };
        if (feather != 0) {
            try refinePass(io, dims, pic, m, w, .guide_inputs, prescale, 1);
            try box(io, dims, work, temp, feather);
            try refinePass(io, dims, pic, m, w, .guide_coefficients, prescale, 1);
            try box(io, dims, work, temp, feather);
            try refinePass(io, dims, pic, m, w, .guide_apply, prescale, 1);
        }
        if (blur != 0) {
            try refinePass(io, dims, pic, m, w, .spread, prescale, 1);
            for (0..3) |_| try box(io, dims, work, temp, blur);
            try refinePass(io, dims, pic, m, w, .gather, prescale, 1);
        }
    }
    if (r.contrast != 0) {
        try refinePass(io, .{ .width = picture.width, .height = picture.height }, .{ .v = picture.pixels }, .{ .v = mask }, .{ .v = &.{} }, .curve, prescale, contrastGamma(r.contrast));
    }
}

const Dims = struct { width: u32, height: u32 };

fn refinePass(io: std.Io, dims: Dims, picture: Pixels, mask: Floats, work: Pixels, mode: Mode, prescale: f32, gamma: f32) error{Canceled}!void {
    const Ctx = struct {
        picture: Pixels,
        mask: Floats,
        work: Pixels,
        push: RefinePush,
        width: u32,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            for (begin * c.width..end * c.width) |i| refinePixel(c.picture, c.mask, c.work, c.push, @intCast(i));
        }
    };
    const ctx: Ctx = .{
        .picture = picture,
        .mask = mask,
        .work = work,
        .push = .{ .count = dims.width * dims.height, .mode = @backingInt(mode), .prescale = prescale, .gamma = gamma },
        .width = dims.width,
    };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), dims.height, 16);
    try core.parallel.forRange(io, dims.height, grain, &ctx, Ctx.band);
}

/// A box of `radius` over `plane`, in place (`temp` of the same size in between).
fn box(io: std.Io, dims: Dims, plane: []Pixel, temp: []Pixel, radius: u32) error{Canceled}!void {
    try boxPasses(io, .{ .v = plane }, .{ .v = temp }, .{ .width = dims.width, .height = dims.height, .radius = radius, .columns = 0 });
    try boxPasses(io, .{ .v = temp }, .{ .v = plane }, .{ .width = dims.width, .height = dims.height, .radius = radius, .columns = 1 });
}

fn boxPasses(io: std.Io, src: Pixels, dst: Pixels, push: BoxPush) error{Canceled}!void {
    const Ctx = struct {
        src: Pixels,
        dst: Pixels,
        push: BoxPush,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            for (begin..end) |line| boxPass(c.src, c.dst, c.push, @intCast(line));
        }
    };
    const ctx: Ctx = .{ .src = src, .dst = dst, .push = push };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), push.lines(), 16);
    try core.parallel.forRange(io, push.lines(), grain, &ctx, Ctx.band);
}

/// Exposure by `factor` through `mask` (null: everywhere) at `opacity`, in place.
pub fn applyExposure(io: std.Io, picture: core.Image, mask: ?[]const f32, factor: f32, opacity: f32) error{Canceled}!void {
    const Ctx = struct {
        picture: core.Image,
        mask: ?[]const f32,
        factor: f32,
        opacity: f32,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            const w = c.picture.width;
            for (begin * w..end * w) |i| {
                const weight = if (c.mask) |m| m[i] * c.opacity else c.opacity;
                c.picture.pixels[i] = exposed(c.picture.pixels[i], c.factor, weight);
            }
        }
    };
    const ctx: Ctx = .{ .picture = picture, .mask = mask, .factor = factor, .opacity = opacity };
    try rows(io, picture, &ctx, Ctx.band);
}

/// Matrix `k` plus `offset` on `picture` through `mask` (null: everywhere) at `opacity`, in
/// place.
pub fn applyMatrix(io: std.Io, picture: core.Image, mask: ?[]const f32, k: core.Mat3.Kernel, offset: Pixel, opacity: f32) error{Canceled}!void {
    const Ctx = struct {
        picture: core.Image,
        mask: ?[]const f32,
        kernel: core.Mat3.Kernel,
        offset: Pixel,
        opacity: f32,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            const w = c.picture.width;
            for (begin * w..end * w) |i| {
                const weight = if (c.mask) |m| m[i] * c.opacity else c.opacity;
                c.picture.pixels[i] = rebalanced(c.picture.pixels[i], c.kernel, c.offset, weight);
            }
        }
    };
    const ctx: Ctx = .{ .picture = picture, .mask = mask, .kernel = k, .offset = offset, .opacity = opacity };
    try rows(io, picture, &ctx, Ctx.band);
}

test {
    _ = @import("tests/mask_test.zig");
}
