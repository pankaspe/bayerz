//! Colour grading: shadows, midtones and highlights each given a tint, a saturation and a
//! brilliance, in Oklab (Björn Ottosson's, public domain), plus a vibrance over the whole.
//!
//! The zones are read on the brightness a mask's range reads (`mask.perceptual`: CIE L* of what
//! AgX makes of the light, 0 to 100): shadows full below their edge's fade, highlights above
//! theirs, midtones between; the fades cross linearly, so the three always sum to one.
//!
//! A pixel's chroma is scaled (saturation, then vibrance: more on dull colours, less on skin),
//! a tint added to its a, b in proportion to its lightness (a toned grey keeps the same tint
//! from dark to light), its light scaled in stops (brilliance), all weighed by the zones; a
//! mask and an opacity weigh the whole.

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;
const mask = @import("mask.zig");
const colour_equalizer = @import("colour_equalizer.zig");

/// The zones, in the order the settings hold them.
pub const Zone = enum(u2) { shadows, midtones, highlights };

pub const Grade = struct {
    /// The tint's hue, Oklab's degrees.
    hue: f32 = 0,
    /// The tint's strength, 0 to 1 (1: a chroma of `max_tint` of the lightness).
    strength: f32 = 0,
    /// Chroma added, a share (−1 grey).
    saturation: f32 = 0,
    /// Light changed, in stops.
    stops: f32 = 0,

    pub fn neutral(g: Grade) bool {
        return g.strength == 0 and g.saturation == 0 and g.stops == 0;
    }
};

pub const Settings = struct {
    zones: [3]Grade = @splat(.{}),
    /// Chroma added to dull colours, a share (−1 to 1); skin spared.
    vibrance: f32 = 0,
    /// Where shadows give way to midtones and midtones to highlights, on 0-100, and the half
    /// width of each fade.
    shadows_end: f32 = 35,
    highlights_start: f32 = 70,
    softness: f32 = 12,

    /// Whether nothing would change.
    pub fn neutral(s: Settings) bool {
        for (s.zones) |z| if (!z.neutral()) return false;
        return s.vibrance == 0;
    }

    /// The points of the two fades, `lo` shadows to midtones and `hi` midtones to highlights;
    /// the softness is narrowed when the fades would overlap.
    pub fn fades(s: Settings) [4]f32 {
        const e1 = @min(s.shadows_end, s.highlights_start);
        const e2 = @max(s.shadows_end, s.highlights_start);
        const half = std.math.clamp(@min(s.softness, (e2 - e1) / 2), 0, 50);
        return .{ e1 - half, e1 + half, e2 - half, e2 + half };
    }
};

/// A tint at full strength: chroma this share of the lightness.
pub const max_tint: f32 = 0.2;
/// Brilliance at ±100 %: stops.
pub const max_stops: f32 = 1;

/// Skin's hue (Oklab's degrees) and the half width vibrance spares around it, and how much.
pub const skin_hue: f32 = 55;
pub const skin_width: f32 = 70;
pub const skin_spared: f32 = 0.7;
/// Vibrance fades out towards this chroma: colours already vivid take little.
pub const vivid_chroma: f32 = 0.2;

/// What the GPU entry point receives as push constants, and what `pixel` reads (through a
/// pointer: the device reads fields one by one).
pub const Push = extern struct {
    count: u32 = 0,
    /// 0: no mask, the opacity alone weighs every pixel.
    masked: u32 = 0,
    opacity: f32 = 1,
    /// The fades: `Settings.fades`.
    f0: f32,
    f1: f32,
    f2: f32,
    f3: f32,
    vibrance: f32,
    /// Per zone: the tint's a and b per unit of lightness, chroma added, stops.
    s_a: f32,
    s_b: f32,
    s_sat: f32,
    s_stops: f32,
    m_a: f32,
    m_b: f32,
    m_sat: f32,
    m_stops: f32,
    h_a: f32,
    h_b: f32,
    h_sat: f32,
    h_stops: f32,

    /// The push constants of `s`, for `count` pixels.
    pub fn of(s: Settings, count: u32, opacity: f32, masked: bool) Push {
        const f = s.fades();
        var t: [3][2]f32 = undefined;
        for (s.zones, &t) |z, *o| {
            const r = std.math.degreesToRadians(z.hue);
            const c = std.math.clamp(z.strength, 0, 1) * max_tint;
            o.* = .{ c * @cos(r), c * @sin(r) };
        }
        const z = s.zones;
        return .{
            .count = count,
            .masked = @intFromBool(masked),
            .opacity = opacity,
            .f0 = f[0],
            .f1 = f[1],
            .f2 = f[2],
            .f3 = f[3],
            .vibrance = s.vibrance,
            .s_a = t[0][0],
            .s_b = t[0][1],
            .s_sat = z[0].saturation,
            .s_stops = z[0].stops,
            .m_a = t[1][0],
            .m_b = t[1][1],
            .m_sat = z[1].saturation,
            .m_stops = z[1].stops,
            .h_a = t[2][0],
            .h_b = t[2][1],
            .h_sat = z[2].saturation,
            .h_stops = z[2].stops,
        };
    }
};

/// How much of each zone a brightness `v` (0-100) is in, by the fades `f0`..`f3`: shadows,
/// midtones, highlights, summing to one.
pub inline fn zoneWeights(v: f32, f0: f32, f1: f32, f2: f32, f3: f32) [3]f32 {
    const shadows = mask.trapezoid(v, -1, -1, f0, f1, false);
    const highlights = mask.trapezoid(v, f2, f3, 101, 101, false);
    return .{ shadows, @max(1 - shadows - highlights, 0), highlights };
}

/// How much vibrance a colour of chroma `c` and hue `h` takes: all of it for a dull colour,
/// less for a vivid one, less again for skin.
pub inline fn vibranceShare(c: f32, h: f32) f32 {
    const dull = 1 - std.math.clamp(c / vivid_chroma, 0, 1);
    const skin = colour_equalizer.bump(.{ .at = skin_hue, .width = 2 * skin_width, .value = 1 }, h);
    return dull * (1 - skin_spared * skin);
}

/// Pixel `p` (linear Rec.2020) graded by `q` (a pointer to a `Push`), the effect weighed by `w`
/// (mask times opacity). The CPU driver and the GPU entry point both call this.
pub inline fn pixel(p: Pixel, q: anytype, w: f32) Pixel {
    if (!(w > 0)) return p;
    const v = mask.channelValue(simd.withAlpha(p, 0), .luminance);
    const z = zoneWeights(v, q.f0, q.f1, q.f2, q.f3);
    const lab = mask.oklab(p);
    var a = lab[1];
    var b = lab[2];
    var gain = 1 + z[0] * q.s_sat + z[1] * q.m_sat + z[2] * q.h_sat;
    const vibrance = q.vibrance;
    if (vibrance != 0) {
        const c = @sqrt(a * a + b * b);
        gain *= 1 + vibrance * vibranceShare(c, mask.angle(b, a));
    }
    gain = @max(gain, 0);
    const l = @max(lab[0], 0);
    a = a * gain + l * (z[0] * q.s_a + z[1] * q.m_a + z[2] * q.h_a);
    b = b * gain + l * (z[0] * q.s_b + z[1] * q.m_b + z[2] * q.h_b);
    const stops = z[0] * q.s_stops + z[1] * q.m_stops + z[2] * q.h_stops;
    const out = colour_equalizer.fromOklab(.{ lab[0], a, b, 0 }) * simd.splat(std.math.exp2(stops));
    return simd.withAlpha(p + (out - p) * simd.splat(w), p[3]);
}

/// Grades `picture` in place by `s`, through `weights` (null: everywhere) at `opacity`.
pub fn apply(io: std.Io, picture: core.Image, weights: ?[]const f32, s: Settings, opacity: f32) error{Canceled}!void {
    if (s.neutral()) return;
    const Ctx = struct {
        picture: core.Image,
        weights: ?[]const f32,
        q: Push,
        opacity: f32,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            const wd = c.picture.width;
            for (begin * wd..end * wd) |i| {
                const w = if (c.weights) |m| m[i] * c.opacity else c.opacity;
                c.picture.pixels[i] = pixel(c.picture.pixels[i], &c.q, w);
            }
        }
    };
    const ctx: Ctx = .{ .picture = picture, .weights = weights, .q = .of(s, 0, opacity, weights != null), .opacity = opacity };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, grain, &ctx, Ctx.band);
}

test {
    _ = @import("tests/colour_grading_test.zig");
}
