//! Vignetting: the light darkened (or lightened) towards the edges of the photo, eased from an
//! inner oval to an outer one, as an old lens does. On the scene's light before AgX, so tone
//! mapping handles the range it opens or closes; colours kept.
//!
//! The oval lies on the upright picture: its centre in fractions of the width and height; its
//! half axes those of the frame (an oval inscribed in it), or drawn towards a circle of the same
//! area; its shape a superellipse (|u|^p + |v|^p = 1; 2 an ellipse, larger towards a rectangle). A pixel's distance `d` (1 on the oval) gives its share
//! `t`, eased from 0 at `inner` to 1 at `outer`; its light is times 2^(amount·t).

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;
const mask = @import("mask.zig");

/// The narrowest ramp between the inner and outer oval, in units of the oval.
pub const min_ramp: f32 = 0.01;

pub const Settings = struct {
    /// Stops at the edges: negative darkens.
    amount: f32 = -1,
    /// The oval's centre on the upright picture, fractions of its width and height.
    centre: [2]f32 = .{ 0.5, 0.5 },
    /// 0: the oval inscribed in the frame; 1: a circle of the same area; between, between.
    round: f32 = 0,
    /// The superellipse's power: 2 an ellipse, up to 8 a rounded rectangle.
    power: f32 = 2,
    /// Where the effect starts and where it is full, in units of the oval.
    inner: f32 = 0.5,
    outer: f32 = 1,

    pub fn neutral(s: Settings) bool {
        return s.amount == 0;
    }

    /// The oval's half axes on a picture of `size` (its upright pixels), in its pixels.
    pub fn axes(s: Settings, size: [2]f64) [2]f64 {
        const hx = @max(size[0], 1) / 2;
        const hy = @max(size[1], 1) / 2;
        const r = @sqrt(hx * hy);
        const b: f64 = std.math.clamp(s.round, 0, 1);
        return .{ hx + (r - hx) * b, hy + (r - hy) * b };
    }

    /// The oval as an ellipse of the masks on a picture of `size`: its affine functions give
    /// (u, v).
    pub fn shape(s: Settings, size: [2]f64) mask.Shape {
        const a = s.axes(size);
        const long = @max(size[0], size[1], 1);
        return .{ .ellipse = .{ .centre = s.centre, .radii = .{ @floatCast(a[0] / long), @floatCast(a[1] / long) }, .feather = 0 } };
    }
};

/// What a pixel needs, for the CPU and the GPU alike.
pub const Push = extern struct {
    count: u32 = 0,
    /// The picture's width: each pixel's position.
    width: u32 = 0,
    /// 0: no mask, the opacity alone weighs every pixel.
    masked: u32 = 0,
    opacity: f32 = 1,
    amount: f32 = 0,
    power: f32 = 2,
    inner: f32 = 0,
    /// 1 / (outer − inner).
    ramp: f32 = 1,
    /// (u, v) as affine functions of the pixel's position (`mask.Drawn`).
    a0: f32 = 0,
    a1: f32 = 0,
    a2: f32 = 0,
    a3: f32 = 0,
    a4: f32 = 0,
    a5: f32 = 0,

    /// The push constants of `s` for a picture of `width` × `count / width` pixels placed by
    /// `place`.
    pub fn of(s: Settings, count: u32, width: u32, place: mask.Place, opacity: f32, masked: bool) Push {
        const d = mask.drawn(s.shape(place.size), place);
        const outer = @max(s.outer, s.inner + min_ramp);
        return .{
            .count = count,
            .width = width,
            .masked = @intFromBool(masked),
            .opacity = opacity,
            .amount = s.amount,
            .power = s.power,
            .inner = s.inner,
            .ramp = 1 / (outer - s.inner),
            .a0 = d.a[0],
            .a1 = d.a[1],
            .a2 = d.a[2],
            .a3 = d.a[3],
            .a4 = d.a[4],
            .a5 = d.a[5],
        };
    }
};

/// The superellipse's distance of (u, v) from its centre, power `p`: 1 on the oval.
pub inline fn distance(u: f32, v: f32, p: f32) f32 {
    const au = @abs(u);
    const av = @abs(v);
    if (p == 2) return @sqrt(au * au + av * av);
    const m = @max(au, av);
    if (!(m > 0)) return 0;
    // Over the larger one, so the powers stay within 0 to 1.
    const ru = au / m;
    const rv = av / m;
    const pu = if (ru > 0) std.math.exp2(p * std.math.log2(ru)) else 0;
    const pv = if (rv > 0) std.math.exp2(p * std.math.log2(rv)) else 0;
    return m * std.math.exp2(std.math.log2(pu + pv) / p);
}

/// The share of the effect pixel `i` is given (before its mask and opacity), 0 to 1.
pub inline fn shareAt(q: anytype, i: u32) f32 {
    const width = q.width;
    const fx: f32 = @floatFromInt(i % width);
    const fy: f32 = @floatFromInt(i / width);
    const u = @mulAdd(f32, q.a0, fx, @mulAdd(f32, q.a1, fy, q.a2));
    const v = @mulAdd(f32, q.a3, fx, @mulAdd(f32, q.a4, fy, q.a5));
    const t = std.math.clamp((distance(u, v, q.power) - q.inner) * q.ramp, 0, 1);
    return t * t * (3 - 2 * t);
}

/// Pixel `i` (`p`) through the vignette, mixed with itself by `w` (its mask times the opacity).
pub inline fn pixel(p: Pixel, q: anytype, i: u32, w: f32) Pixel {
    if (!(w > 0)) return p;
    const t = shareAt(q, i);
    if (!(t > 0)) return p;
    const gain = std.math.exp2(q.amount * t);
    const out = p * simd.splat(gain);
    return simd.withAlpha(p + (out - p) * simd.splat(w), p[3]);
}

/// `picture` (placed by `place`) through the vignette `s`, in place, through `weights` (null:
/// everywhere) at `opacity`.
pub fn apply(io: std.Io, picture: core.Image, weights: ?[]const f32, s: Settings, opacity: f32, place: mask.Place) error{Canceled}!void {
    if (s.neutral() or picture.width == 0) return;
    const Ctx = struct {
        picture: core.Image,
        weights: ?[]const f32,
        q: Push,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            const wd = c.picture.width;
            for (begin * wd..end * wd) |i| {
                const w = if (c.weights) |m| m[i] * c.q.opacity else c.q.opacity;
                c.picture.pixels[i] = pixel(c.picture.pixels[i], &c.q, @intCast(i), w);
            }
        }
    };
    const count: u32 = @intCast(picture.pixels.len);
    const ctx: Ctx = .{ .picture = picture, .weights = weights, .q = .of(s, count, @intCast(picture.width), place, opacity, weights != null) };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, grain, &ctx, Ctx.band);
}

test {
    _ = @import("tests/vignette_test.zig");
}
