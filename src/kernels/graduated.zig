//! Graduated density: one side of a line made darker (or lighter) by a number of stops, eased
//! across a band around the line, as a graduated ND filter on the lens does. On the scene's
//! light before AgX, so tone mapping handles the range it opens or closes; colours kept.
//!
//! The line lies on the upright picture: its centre in fractions of the width and height, its
//! angle clockwise from level, the band's width a fraction of the longer side. A pixel's share
//! `t` is a gradient across the band (`mask.drawn`), 0 on the clear side, 1 on the dense one; its
//! light is times 2^(density·t).

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;
const mask = @import("mask.zig");

/// The narrowest band, a fraction of the longer side: a hard edge, still eased over a pixel or
/// two of a large photo.
pub const min_band: f32 = 0.0005;

pub const Settings = struct {
    /// Stops on the dense side: negative darkens.
    density: f32 = -1,
    /// The line's centre on the upright picture, fractions of its width and height.
    centre: [2]f32 = .{ 0.5, 0.5 },
    /// Degrees clockwise from level; at 0 the dense side is above the line.
    angle: f32 = 0,
    /// From no effect to full, a fraction of the longer side.
    band: f32 = 0.3,

    pub fn neutral(s: Settings) bool {
        return s.density == 0;
    }

    /// The unit vector from the line towards the dense side, in pixels of the upright picture.
    pub fn normal(s: Settings) [2]f64 {
        const a = std.math.degreesToRadians(@as(f64, s.angle));
        return .{ @sin(a), -@cos(a) };
    }

    /// The gradient across the band on a picture of `size` (its upright pixels).
    pub fn shape(s: Settings, size: [2]f64) mask.Shape {
        const n = s.normal();
        const w = @max(size[0], 1);
        const h = @max(size[1], 1);
        const half = @max(s.band, min_band) / 2 * @max(w, h);
        const cx = s.centre[0] * w;
        const cy = s.centre[1] * h;
        return .{ .gradient = .{
            .from = .{ @floatCast((cx - n[0] * half) / w), @floatCast((cy - n[1] * half) / h) },
            .to = .{ @floatCast((cx + n[0] * half) / w), @floatCast((cy + n[1] * half) / h) },
        } };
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
    density: f32 = 0,
    /// The gradient's `t` as an affine function of the pixel's position (`mask.Drawn`).
    a0: f32 = 0,
    a1: f32 = 0,
    a2: f32 = 0,

    /// The push constants of `s` for a picture of `width` × `count / width` pixels placed by
    /// `place`.
    pub fn of(s: Settings, count: u32, width: u32, place: mask.Place, opacity: f32, masked: bool) Push {
        const d = mask.drawn(s.shape(place.size), place);
        return .{ .count = count, .width = width, .masked = @intFromBool(masked), .opacity = opacity, .density = s.density, .a0 = d.a[0], .a1 = d.a[1], .a2 = d.a[2] };
    }
};

/// The stops pixel `i` is given (before its mask and opacity).
pub inline fn stopsAt(q: anytype, i: u32) f32 {
    const width = q.width;
    return q.density * mask.shapeWeight(false, q.a0, q.a1, q.a2, 0, 0, 0, 0, i % width, i / width);
}

/// Pixel `i` (`p`) through the filter, mixed with itself by `w` (its mask times the opacity).
pub inline fn pixel(p: Pixel, q: anytype, i: u32, w: f32) Pixel {
    if (!(w > 0)) return p;
    const gain = std.math.exp2(stopsAt(q, i));
    const out = p * simd.splat(gain);
    return simd.withAlpha(p + (out - p) * simd.splat(w), p[3]);
}

/// `picture` (placed by `place`) through the filter `s`, in place, through `weights` (null:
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
    _ = @import("tests/graduated_test.zig");
}
