//! AgX tone mapping and the output transform to sRGB, in its analytic form (see THIRD_PARTY.md
//! for the constants). Scene-referred linear Rec.2020 goes in; sRGB-encoded values in [0, 1]
//! come out.
//!
//! Two steps, each a pixel function. `formImage`: the primaries are inset (colours far out in
//! the gamut come inward, which is what desaturates bright saturated lights toward white), the
//! light is taken to a log scale over 16.5 stops around an 18 % grey, a polynomial gives the
//! sigmoid, and the primaries are put back out. The result is the picture as it looks, coded
//! with a gamma of about 2.2. `display`: that gamma undone, Rec.2020 to sRGB primaries (what
//! does not fit is clipped), sRGB's curve applied. `toSrgb` is the two together.
//!
//! A `Look` changes that. Its range and curve replace the polynomial by a parametric curve: the
//! log scale runs from a black to a white exposure of the user's, a straight part goes through
//! a pivot grey (its slope the contrast), and a toe and a shoulder, each a sigmoid of its own
//! power, bend it to the display's black and white. The pivot keeps the brightness the
//! polynomial gives its grey, so a wider or narrower range moves the ends and not the mid
//! tones. Its look then works on the formed values: a power (brightness), saturation around
//! luma, and the hue the light had before the curve given back in part. AgX's own look and
//! curve are skipped, so the defaults change nothing.
//!
//! The pixel forms use `core.fastmath`; `exact` is the same in f64 with the standard
//! functions, which the tests measure them against.

const std = @import("std");
const core = @import("bz_core");
const Mat3 = core.Mat3;
const Pixel = core.Pixel;
const simd = core.simd;
const fastmath = core.fastmath;
const output = @import("output.zig");

/// The exposure range, in stops of linear light: 10 below an 18 % grey and 6.5 above it.
pub const min_ev: f64 = -12.47393;
pub const max_ev: f64 = 4.026069;

/// Rec.2020 into the inset primaries. Each row sums to 1: grey stays grey.
pub const inset: Mat3 = .{ .rows = .{
    .{ 0.856627153315983, 0.0951212405381588, 0.0482516061458583 },
    .{ 0.137318972929847, 0.761241990602591, 0.101439036467562 },
    .{ 0.11189821299995, 0.0767994186031903, 0.811302368396859 },
} };

/// And back out: not the inverse of `inset`, but a smaller step (colour that was brought in
/// is not all given back, which keeps the picture from clipping at the edge of the gamut).
pub const outset: Mat3 = .{ .rows = .{
    .{ 1.1271005818144368, -0.11060664309660323, -0.016493938717834573 },
    .{ -0.1413297634984383, 1.157823702216272, -0.016493938717834257 },
    .{ -0.14132976349843826, -0.11060664309660294, 1.2519364065950405 },
} };

/// Largest difference between the pixel form (`toSrgb`) and `exact`, in the sRGB-encoded value:
/// measured 1.5e-5 over neutrals from 2^-18 to 2^12 and saturated colours, in gamut or not.
/// (An 8-bit step is 3.9e-3, a 16-bit one 1.5e-5.)
pub const max_absolute_error: f64 = 2e-5;
/// Likewise with a look of any values in its fields' ranges: the curve's slopes and the
/// look's power magnify the error.
pub const max_look_error: f64 = 2e-4;

/// The sigmoid: a polynomial fitted to AgX's curve, from 0 at the bottom of the range to 1
/// at the top, in Horner's order from the highest degree.
const sigmoid = [_]f64{ 15.5, -40.14, 31.96, -6.868, 0.4298, 0.1191, -0.00232 };

/// The gamma that turns the formed picture back into display light.
pub const display_gamma = 2.2;

const inset_kernel: Mat3.Kernel = inset.kernel();
const outset_kernel: Mat3.Kernel = outset.kernel();
const to_srgb_kernel: Mat3.Kernel = (core.color.rgbToRgb(.rec2020, .srgb, .cat16) orelse unreachable).kernel();

/// The picture as formed, from scene-referred linear Rec.2020: alpha is kept. Output values
/// are in about [0, 1] (the outset can leave a hair outside), in Rec.2020 primaries, coded
/// with a gamma of about 2.2.
pub fn formImage(p: Pixel) Pixel {
    const inner = inset_kernel.apply(p);
    // Stops from the range's bottom, over its width; the log of anything near or below 0 is
    // far under the range and clamps to its bottom.
    return outset_kernel.apply(simd.withAlpha(curve(inner), p[3]));
}

/// AgX's tone curve on light (four lanes at once): the log encoding over the range, then the
/// sigmoid. A neutral's formed value: `formImage` of a grey is this on each channel (both
/// matrices keep grey grey).
pub inline fn curve(light: Pixel) Pixel {
    // Stops from the range's bottom, over its width; the log of anything near or below 0 is
    // far under the range and clamps to its bottom.
    const stops = fastmath.log2(@max(light, simd.splat(1e-10)));
    const t = simd.clamp((stops - simd.splat(@floatCast(min_ev))) * simd.splat(@floatCast(1 / (max_ev - min_ev))), 0, 1);
    var c = simd.splat(@floatCast(sigmoid[0]));
    // By index: a slice of the table cannot be built on the GPU.
    inline for (1..sigmoid.len) |i| c = @mulAdd(Pixel, c, t, simd.splat(@floatCast(sigmoid[i])));
    return c;
}

/// The formed picture as sRGB-encoded values in [0, 1]: alpha is kept.
pub fn display(p: Pixel) Pixel {
    const linear = fastmath.pow(simd.clamp(p, 0, 1), simd.splat(display_gamma));
    const srgb = to_srgb_kernel.apply(simd.withAlpha(linear, p[3]));
    return core.transfer.srgbEncode(simd.withAlpha(simd.clamp(srgb, 0, 1), p[3]));
}

/// `formImage`, then `display`.
pub fn toSrgb(p: Pixel) Pixel {
    return display(formImage(p));
}

/// Rec.2020's luminance weights: the luma saturation turns around.
pub const luma_weights = [3]f64{ 0.2627, 0.6780, 0.0593 };

/// The toe's and the shoulder's powers that come closest to the polynomial (their curve is
/// within 0.0065 of it in formed values, under two 8-bit steps, over the whole range).
pub const own_toe: f32 = 2.65;
pub const own_shoulder: f32 = 2.54;

/// What a look asks of AgX. The default is AgX's own: the polynomial, nothing on top.
pub const Look = struct {
    /// The range: the scene's lightest light shown as white and darkest shown as black, in
    /// stops from an 18 % grey; both times 1 + `scaling`.
    white: f32 = 6.5,
    black: f32 = -10,
    scaling: f32 = 0,
    /// The slope at the pivot, as a factor of the polynomial's own there.
    contrast: f32 = 1,
    /// The scene light the curve turns around, in stops from an 18 % grey.
    pivot: f32 = 0,
    /// Where the pivot lands, in stops of display light from where the polynomial puts it.
    pivot_output: f32 = 0,
    /// How sharply the toe and the shoulder bend (higher: later, harder).
    toe: f32 = own_toe,
    shoulder: f32 = own_shoulder,
    /// How much of the way from the pivot to black (to white) stays straight, 0 to 1.
    toe_start: f32 = 0,
    shoulder_start: f32 = 0,
    /// Display light at the bottom and the top of the curve, 0 to 1.
    target_black: f32 = 0,
    target_white: f32 = 1,
    /// How far colours are taken from their luma: 1 is AgX's own, 0 grey.
    saturation: f32 = 1,
    /// The power on the formed values: under 1 brighter, over 1 darker; black and white kept.
    brightness: f32 = 1,
    /// How much of the hue the light had before the curve is given back, 0 to 1.
    hue: f32 = 0,

    /// The polynomial does: no range, curve or pivot of the user's.
    pub fn ownCurve(l: Look) bool {
        const d: Look = .{};
        return l.white == d.white and l.black == d.black and l.scaling == d.scaling and
            l.contrast == d.contrast and l.pivot == d.pivot and l.pivot_output == d.pivot_output and
            l.toe == d.toe and l.shoulder == d.shoulder and l.toe_start == d.toe_start and
            l.shoulder_start == d.shoulder_start and l.target_black == d.target_black and l.target_white == d.target_white;
    }

    /// Nothing on the formed values.
    pub fn ownLook(l: Look) bool {
        return l.saturation == 1 and l.brightness == 1 and l.hue == 0;
    }

    pub fn isNeutral(l: Look) bool {
        return l.ownCurve() and l.ownLook();
    }

    /// The range as it applies: white and black exposure scaled.
    pub fn range(l: Look) struct { white: f64, black: f64 } {
        const k = 1 + @as(f64, l.scaling);
        return .{ .white = l.white * k, .black = l.black * k };
    }

    /// The curve and look worked out once for the pixel functions, in f64.
    pub fn derive(l: Look) Derived {
        const eps = 1e-6;
        const r = l.range();
        const width = @max(r.white - r.black, 0.1);
        const tb = std.math.pow(f64, std.math.clamp(@as(f64, l.target_black), 0, 1), 1.0 / display_gamma);
        const tw = std.math.pow(f64, std.math.clamp(@as(f64, l.target_white), 0, 1), 1.0 / display_gamma);
        const px = std.math.clamp((@as(f64, l.pivot) - r.black) / width, 1e-3, 1 - 1e-3);
        const grey = 0.18 * std.math.exp2(@as(f64, l.pivot));
        const own = std.math.clamp(formedGrey(grey), 1e-3, 1);
        const py = std.math.clamp(own * std.math.exp2(@as(f64, l.pivot_output) / display_gamma), tb + 1e-3, @max(tw - 1e-3, tb + 2e-3));
        const slope = @max(ownSlope(grey) * width * l.contrast, 1e-3);
        var d: Derived = .{
            .lo = @log2(0.18) + r.black,
            .inv = 1 / width,
            .slope = slope,
            .black = tb,
            .white = tw,
            .toe_power = @max(@as(f64, l.toe), 0.01),
            .shoulder_power = @max(@as(f64, l.shoulder), 0.01),
            .saturation = l.saturation,
            .power = l.brightness,
            .hue = std.math.clamp(@as(f64, l.hue), 0, 1),
        };
        // The toe: from black at x = 0 to where the straight part starts.
        var dx = (py - tb) * std.math.clamp(@as(f64, l.toe_start), 0, 1) / slope;
        d.toe_x = @max(eps, px - dx);
        dx = px - d.toe_x;
        d.toe_y = py - slope * dx;
        d.intercept = d.toe_y - slope * d.toe_x;
        // The same sum as the shoulder's, turned upside down and back to front.
        d.toe_scale = -scaleOf(1, 1 - tb, 1 - d.toe_x, 1 - d.toe_y, slope, d.toe_power);
        const toe_rise = @max(eps, d.toe_y - tb);
        d.toe_fallback = toe_rise / d.toe_x > slope;
        d.toe_exp = slope * d.toe_x / toe_rise;
        d.toe_coeff = toe_rise / std.math.pow(f64, d.toe_x, d.toe_exp);
        // The shoulder: from where the straight part ends to white at x = 1.
        dx = (tw - py) * std.math.clamp(@as(f64, l.shoulder_start), 0, 1) / slope;
        d.shoulder_x = @min(1 - eps, px + dx);
        dx = d.shoulder_x - px;
        d.shoulder_y = py + slope * dx;
        d.shoulder_scale = scaleOf(1, tw, d.shoulder_x, d.shoulder_y, slope, d.shoulder_power);
        const shoulder_rise = @max(eps, tw - d.shoulder_y);
        const shoulder_run = 1 - d.shoulder_x;
        d.shoulder_fallback = shoulder_rise / shoulder_run > slope;
        d.shoulder_exp = slope * shoulder_run / shoulder_rise;
        d.shoulder_coeff = shoulder_rise / std.math.pow(f64, shoulder_run, d.shoulder_exp);
        d.pivot_x = px;
        d.pivot_y = py;
        return d;
    }
};

/// A look's curve and look in numbers (see `Look.derive`).
pub const Derived = struct {
    /// x = (log2 light − lo) · inv, clamped to [0, 1].
    lo: f64,
    inv: f64,
    pivot_x: f64 = 0,
    pivot_y: f64 = 0,
    /// The straight part: y = slope · x + intercept.
    slope: f64,
    intercept: f64 = 0,
    toe_x: f64 = 0,
    toe_y: f64 = 0,
    toe_scale: f64 = 0,
    toe_power: f64,
    /// The sigmoid cannot reach black from the straight part: a power curve does instead.
    toe_fallback: bool = false,
    toe_coeff: f64 = 0,
    toe_exp: f64 = 1,
    shoulder_x: f64 = 1,
    shoulder_y: f64 = 1,
    shoulder_scale: f64 = 0,
    shoulder_power: f64,
    shoulder_fallback: bool = false,
    shoulder_coeff: f64 = 0,
    shoulder_exp: f64 = 1,
    /// The curve's ends, as formed values.
    black: f64,
    white: f64,
    saturation: f64,
    power: f64,
    hue: f64,

    /// The curve at `x` in [0, 1], in f64.
    pub fn at(d: Derived, x: f64) f64 {
        const y = if (x < d.toe_x)
            (if (d.toe_fallback) d.black + d.toe_coeff * std.math.pow(f64, @max(x, 0), d.toe_exp) else d.toe_scale * exactSigmoid(d.slope * (x - d.toe_x) / d.toe_scale, d.toe_power) + d.toe_y)
        else if (x <= d.shoulder_x)
            d.slope * x + d.intercept
        else if (d.shoulder_fallback)
            d.white - d.shoulder_coeff * std.math.pow(f64, @max(1 - x, 0), d.shoulder_exp)
        else
            d.shoulder_scale * exactSigmoid(d.slope * (x - d.shoulder_x) / d.shoulder_scale, d.shoulder_power) + d.shoulder_y;
        return std.math.clamp(y, d.black, d.white);
    }

    /// The curve at the light `v`.
    pub fn ofLight(d: Derived, v: f64) f64 {
        return d.at(std.math.clamp((@log2(@max(v, 1e-10)) - d.lo) * d.inv, 0, 1));
    }
};

fn exactSigmoid(z: f64, p: f64) f64 {
    return z / std.math.pow(f64, 1 + std.math.pow(f64, z, p), 1 / p);
}

/// How wide the sigmoid from (`tx`, `ty`) at slope `s` must be to reach (`lx`, `ly`) with
/// power `p`.
fn scaleOf(lx: f64, ly: f64, tx: f64, ty: f64, s: f64, p: f64) f64 {
    const projected = s * @max(1e-6, lx - tx);
    const actual = @max(1e-6, ly - ty);
    const base = @max(1e-6, std.math.pow(f64, actual, -p) - std.math.pow(f64, projected, -p));
    return @min(1e9, std.math.pow(f64, base, -1 / p));
}

/// The polynomial's slope at the light `v`, per stop.
pub fn ownSlope(v: f64) f64 {
    const t = std.math.clamp((@log2(@max(v, 1e-10)) - min_ev) / (max_ev - min_ev), 0, 1);
    var c: f64 = 0;
    for (sigmoid[0 .. sigmoid.len - 1], 0..) |k, i| c = c * t + k * @as(f64, @floatFromInt(sigmoid.len - 1 - i));
    return c / (max_ev - min_ev);
}

/// The formed value of a grey of linear light `v`, in f64.
pub fn formedGrey(v: f64) f64 {
    const t = std.math.clamp((@log2(@max(v, 1e-10)) - min_ev) / (max_ev - min_ev), 0, 1);
    var c: f64 = sigmoid[0];
    for (sigmoid[1..]) |k| c = c * t + k;
    return c;
}

/// What the GPU entry point receives as push constants, and the CPU's pixel function too
/// (read through a pointer: a push block is never copied whole on the device).
pub const Push = extern struct {
    /// Pixels in the buffer.
    count: u32,
    /// 0: the polynomial (the curve's fields are not read); 1: the curve below.
    shaped: u32 = 0,
    /// 0: nothing on the formed values (the look's fields are not read); 1: the look below.
    look: u32 = 0,
    lo: f32 = 0,
    inv: f32 = 0,
    slope: f32 = 0,
    intercept: f32 = 0,
    toe_x: f32 = 0,
    toe_y: f32 = 0,
    toe_scale: f32 = 0,
    toe_power: f32 = 1,
    toe_fallback: u32 = 0,
    toe_coeff: f32 = 0,
    toe_exp: f32 = 1,
    shoulder_x: f32 = 1,
    shoulder_y: f32 = 1,
    shoulder_scale: f32 = 0,
    shoulder_power: f32 = 1,
    shoulder_fallback: u32 = 0,
    shoulder_coeff: f32 = 0,
    shoulder_exp: f32 = 1,
    black: f32 = 0,
    white: f32 = 1,
    saturation: f32 = 1,
    power: f32 = 1,
    hue: f32 = 0,
    /// 0: sRGB; 1: the output space in the table (`output.encode`) its kernel is given.
    space: u32 = 0,

    pub fn init(count: u32, l: Look) Push {
        const d = l.derive();
        return .{
            .count = count,
            .shaped = @intFromBool(!l.ownCurve()),
            .look = @intFromBool(!l.ownLook()),
            .lo = @floatCast(d.lo),
            .inv = @floatCast(d.inv),
            .slope = @floatCast(d.slope),
            .intercept = @floatCast(d.intercept),
            .toe_x = @floatCast(d.toe_x),
            .toe_y = @floatCast(d.toe_y),
            .toe_scale = @floatCast(d.toe_scale),
            .toe_power = @floatCast(d.toe_power),
            .toe_fallback = @intFromBool(d.toe_fallback),
            .toe_coeff = @floatCast(d.toe_coeff),
            .toe_exp = @floatCast(d.toe_exp),
            .shoulder_x = @floatCast(d.shoulder_x),
            .shoulder_y = @floatCast(d.shoulder_y),
            .shoulder_scale = @floatCast(d.shoulder_scale),
            .shoulder_power = @floatCast(d.shoulder_power),
            .shoulder_fallback = @intFromBool(d.shoulder_fallback),
            .shoulder_coeff = @floatCast(d.shoulder_coeff),
            .shoulder_exp = @floatCast(d.shoulder_exp),
            .black = @floatCast(d.black),
            .white = @floatCast(d.white),
            .saturation = @floatCast(d.saturation),
            .power = @floatCast(d.power),
            .hue = @floatCast(d.hue),
        };
    }
};

/// x / (1 + x^p)^(1/p) for x ≥ 0, in the log domain so a large x^p cannot overflow (it tends
/// to 1 there).
inline fn shapedSigmoid(z: Pixel, p: Pixel) Pixel {
    const l = fastmath.log2(@max(z, simd.splat(1e-30)));
    const q = @min(@max(l * p, simd.splat(-126)), simd.splat(126));
    const inner = @select(f32, q > simd.splat(24), q, fastmath.log2(simd.splat(1) + fastmath.exp2(q)));
    return fastmath.exp2(l - inner / p);
}

/// The parametric curve on light (four lanes at once), `k` a pointer to a `Push`.
pub inline fn shapedCurve(light: Pixel, k: anytype) Pixel {
    const stops = fastmath.log2(@max(light, simd.splat(1e-10)));
    const x = simd.clamp((stops - simd.splat(k.lo)) * simd.splat(k.inv), 0, 1);
    const slope = simd.splat(k.slope);
    const line = @mulAdd(Pixel, slope, x, simd.splat(k.intercept));
    const in_toe = x < simd.splat(k.toe_x);
    if (k.toe_fallback == 0 and k.shoulder_fallback == 0) {
        // One sigmoid a lane, the toe's or the shoulder's (the same values as both, at half
        // the cost).
        const sx = @select(f32, in_toe, simd.splat(k.toe_x), simd.splat(k.shoulder_x));
        const ss = @select(f32, in_toe, simd.splat(k.toe_scale), simd.splat(k.shoulder_scale));
        const sy = @select(f32, in_toe, simd.splat(k.toe_y), simd.splat(k.shoulder_y));
        const sp = @select(f32, in_toe, simd.splat(k.toe_power), simd.splat(k.shoulder_power));
        const bent = ss * shapedSigmoid(slope * (x - sx) / ss, sp) + sy;
        const y = @select(f32, in_toe, bent, @select(f32, x <= simd.splat(k.shoulder_x), line, bent));
        return @min(@max(y, simd.splat(k.black)), simd.splat(k.white));
    }
    const toe = if (k.toe_fallback != 0)
        simd.splat(k.black) + simd.splat(k.toe_coeff) * fastmath.pow(x, simd.splat(k.toe_exp))
    else
        simd.splat(k.toe_scale) * shapedSigmoid(slope * (x - simd.splat(k.toe_x)) / simd.splat(k.toe_scale), simd.splat(k.toe_power)) + simd.splat(k.toe_y);
    const shoulder = if (k.shoulder_fallback != 0)
        simd.splat(k.white) - simd.splat(k.shoulder_coeff) * fastmath.pow(simd.splat(1) - x, simd.splat(k.shoulder_exp))
    else
        simd.splat(k.shoulder_scale) * shapedSigmoid(slope * (x - simd.splat(k.shoulder_x)) / simd.splat(k.shoulder_scale), simd.splat(k.shoulder_power)) + simd.splat(k.shoulder_y);
    const y = @select(f32, in_toe, toe, @select(f32, x <= simd.splat(k.shoulder_x), line, shoulder));
    return @min(@max(y, simd.splat(k.black)), simd.splat(k.white));
}

/// The HSV hue of `c` in [0, 1), and its chroma (max − min): no hue without chroma.
inline fn hueOf(c: Pixel) struct { hue: f32, chroma: f32 } {
    const r = c[0];
    const g = c[1];
    const b = c[2];
    const mx = @max(r, @max(g, b));
    const d = mx - @min(r, @min(g, b));
    if (!(d > 1e-12)) return .{ .hue = 0, .chroma = 0 };
    const h = if (mx == r) (g - b) / d else if (mx == g) 2 + (b - r) / d else 4 + (r - g) / d;
    const t = h / 6;
    return .{ .hue = t - @floor(t), .chroma = d };
}

/// `c` with its HSV hue made `hue` (value and chroma kept).
inline fn withHue(c: Pixel, hue: f32) Pixel {
    const mx = @max(c[0], @max(c[1], c[2]));
    const d = mx - @min(c[0], @min(c[1], c[2]));
    const k6 = simd.splat(hue * 6) + Pixel{ 5, 3, 1, 0 };
    const k = k6 - simd.splat(6) * @floor(k6 / simd.splat(6));
    const f = @max(@min(@min(k, simd.splat(4) - k), simd.splat(1)), simd.splat(0));
    return simd.withAlpha(simd.splat(mx) - simd.splat(d) * f, c[3]);
}

/// The look on formed values (inset primaries, before the outset), `k` a pointer to a `Push`;
/// `inner` is the light before the curve, for its hue. Alpha is kept.
pub inline fn look(formed: Pixel, inner: Pixel, k: anytype) Pixel {
    const y = fastmath.pow(simd.clamp(formed, 0, 1), simd.splat(k.power));
    const luma = y[0] * @as(f32, @floatCast(luma_weights[0])) + y[1] * @as(f32, @floatCast(luma_weights[1])) + y[2] * @as(f32, @floatCast(luma_weights[2]));
    var out = simd.splat(luma) + simd.splat(k.saturation) * (y - simd.splat(luma));
    if (k.hue > 0) {
        const before = hueOf(@max(inner, simd.splat(0)));
        const after = hueOf(out);
        if (before.chroma > 0 and after.chroma > 0) {
            var dist = after.hue - before.hue;
            dist -= @floor(dist + 0.5);
            var h = before.hue + (1 - k.hue) * dist;
            h -= @floor(h);
            out = withHue(out, h);
        }
    }
    return simd.withAlpha(out, formed[3]);
}

/// The picture as formed with look `k` (a pointer to a `Push`): `formImage` when it has none.
pub inline fn formWith(p: Pixel, k: anytype) Pixel {
    const inner = inset_kernel.apply(p);
    var formed = if (k.shaped != 0) shapedCurve(inner, k) else curve(inner);
    if (k.look != 0) formed = look(formed, inner, k);
    return outset_kernel.apply(simd.withAlpha(formed, p[3]));
}

/// `toSrgb` with look `k` (a pointer to a `Push`).
pub inline fn toSrgbWith(p: Pixel, k: anytype) Pixel {
    return display(formWith(p, k));
}

/// The formed picture encoded for the output space in table `t.v` (`output.encode`): alpha
/// is kept.
pub inline fn displayTo(p: Pixel, t: anytype) Pixel {
    const linear = fastmath.pow(simd.clamp(p, 0, 1), simd.splat(display_gamma));
    return output.encode(simd.withAlpha(linear, p[3]), t);
}

/// `toSrgb` (with look `l`) on every pixel of `image`, in place; encoded for the space of
/// `target` instead of sRGB when given.
pub fn apply(io: std.Io, image: core.Image, l: Look, target: ?*const output.Table) error{Canceled}!void {
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), image.height, 16);
    if (target) |t| {
        const job: Targeted = .{ .image = image, .push = .init(0, l), .table = .{ .v = t } };
        return core.parallel.forRange(io, image.height, grain, &job, Targeted.band);
    }
    if (l.isNeutral()) return core.parallel.forRange(io, image.height, grain, &image, band);
    const job: Shaped = .{ .image = image, .push = .init(0, l) };
    try core.parallel.forRange(io, image.height, grain, &job, Shaped.band);
}

const Targeted = struct {
    image: core.Image,
    push: Push,
    table: struct { v: []const Pixel },

    fn band(j: *const Targeted, begin: usize, end: usize) void {
        for (begin..end) |y| {
            for (j.image.row(@intCast(y))) |*p| p.* = displayTo(formWith(p.*, &j.push), j.table);
        }
    }
};

fn band(image: *const core.Image, begin: usize, end: usize) void {
    for (begin..end) |y| {
        for (image.row(@intCast(y))) |*p| p.* = toSrgb(p.*);
    }
}

const Shaped = struct {
    image: core.Image,
    push: Push,

    fn band(j: *const Shaped, begin: usize, end: usize) void {
        for (begin..end) |y| {
            for (j.image.row(@intCast(y))) |*p| p.* = toSrgbWith(p.*, &j.push);
        }
    }
};

/// Where `autoRange` puts the picture's darkest and brightest light on the curve, as a share of
/// the way from its black to its white in formed values: near black and near white, not on
/// them, so the toe and the shoulder still bend there.
pub const auto_dark = 0.04;
pub const auto_bright = 0.95;

/// A range that holds the light of a picture: `white` and `black` in stops from an 18 % grey.
pub const Range = struct { white: f32, black: f32 };

/// The range for the scene-referred `image` (linear Rec.2020, as AgX takes it) under look `l`:
/// the brightest channel of all but the brightest 0.05 % of pixels lands near white
/// (`auto_bright`) and the darkest channel of all but the darkest 0.1 % near black
/// (`auto_dark`), on `l`'s own curve (contrast, pivot, toe, shoulder); the white and black
/// returned are before `l`'s scaling, within the look's limits (white 0.5 to 20, black −20 to
/// −0.5).
pub fn autoRange(gpa: std.mem.Allocator, io: std.Io, image: core.Image, l: Look) (std.mem.Allocator.Error || std.Io.Cancelable)!Range {
    const workers = std.math.clamp(core.parallel.cpuCount(), 1, image.pixels.len / 4096 + 1);
    const counts = try gpa.alloc(Counts, workers);
    defer gpa.free(counts);
    const job: CountJob = .{ .pixels = image.pixels, .counts = counts };
    try core.parallel.forWorkers(io, workers, &job, CountJob.run);
    for (counts[1..]) |c| for (&counts[0].bright, &counts[0].dark, c.bright, c.dark) |*b, *d, cb, cd| {
        b.* += cb;
        d.* += cd;
    };
    const bright = &counts[0].bright;
    const dark = &counts[0].dark;
    const n = image.pixels.len;
    const above = n / 2000;
    const below = n / 1000;
    var seen: usize = 0;
    var hi: usize = range_bins - 1;
    while (hi > 0) : (hi -= 1) {
        seen += bright[hi];
        if (seen > above) break;
    }
    seen = 0;
    var lo: usize = 0;
    while (lo < range_bins - 1) : (lo += 1) {
        seen += dark[lo];
        if (seen > below) break;
    }
    return fitRange(@as(f64, @floatFromInt(hi + 1)) / 32 - 24, @as(f64, @floatFromInt(lo)) / 32 - 24, l);
}

/// 1/32 stop from −24 to +12 stops around grey.
const range_bins = 36 * 32;
const range_base = @log2(0.18) - 24.0;

const Counts = struct { bright: [range_bins]u32, dark: [range_bins]u32 };

/// Each worker counts its share of the pixels' brightest and darkest channels.
const CountJob = struct {
    pixels: []const core.Pixel,
    counts: []Counts,

    fn run(j: *const CountJob, worker: usize) void {
        const c = &j.counts[worker];
        c.* = .{ .bright = @splat(0), .dark = @splat(0) };
        const share = j.pixels.len / j.counts.len;
        const end = if (worker + 1 == j.counts.len) j.pixels.len else (worker + 1) * share;
        for (j.pixels[worker * share .. end]) |p| {
            const top = @max(p[0], @max(p[1], p[2]));
            const bottom = @min(p[0], @min(p[1], p[2]));
            c.bright[binOf(top, range_base, range_bins)] += 1;
            c.dark[binOf(bottom, range_base, range_bins)] += 1;
        }
    }
};

/// The white and black (before `l`'s scaling) that put the light `top` stops from grey at
/// `auto_bright` and `bottom` at `auto_dark` on `l`'s curve. The toe depends on the black alone
/// and the shoulder on the white alone (the slope per stop is the same for any range), and each
/// moves its light monotonically: a bisection each.
pub fn fitRange(top: f64, bottom: f64, l: Look) Range {
    var w = l;
    w.scaling = 0;
    const black = bisect(w, .black, bottom, -20, -0.5);
    w.black = @floatCast(black);
    const white = bisect(w, .white, top, 0.5, 20);
    const k = 1 + @as(f64, l.scaling);
    const s = if (k > 0.05) k else 1;
    return .{
        .white = @floatCast(std.math.clamp(white / s, 0.5, 20)),
        .black = @floatCast(std.math.clamp(black / s, -20, -0.5)),
    };
}

/// The end `which` of `l`'s range, in [`a`, `b`], that puts the light `ev` stops from grey at
/// its target.
fn bisect(l: Look, which: enum { white, black }, ev: f64, a: f64, b: f64) f64 {
    const light = 0.18 * std.math.exp2(ev);
    var x = l;
    var lo = a;
    var hi = b;
    // A higher white or black (toward +) puts the light lower on the curve.
    for (0..40) |_| {
        const mid = (lo + hi) / 2;
        switch (which) {
            .white => x.white = @floatCast(mid),
            .black => x.black = @floatCast(mid),
        }
        const d = x.derive();
        const share = (d.ofLight(light) - d.black) / @max(d.white - d.black, 1e-6);
        const target: f64 = if (which == .white) auto_bright else auto_dark;
        if (share > target) lo = mid else hi = mid;
    }
    return (lo + hi) / 2;
}

fn binOf(v: f32, base: f64, bins: usize) usize {
    if (!(v > 0)) return 0;
    const b = (@log2(@as(f64, v)) - base) * 32;
    if (!(b > 0)) return 0;
    return @min(@as(usize, @intFromFloat(@min(b, 1e9))), bins - 1);
}

/// The same chain in f64 with the standard functions, for linear Rec.2020 `rgb`: sRGB-encoded
/// values in [0, 1].
pub fn exact(rgb: [3]f64) [3]f64 {
    return exactLook(rgb, null);
}

/// `exact` with look `l` (null: none).
pub fn exactLook(rgb: [3]f64, l: ?Look) [3]f64 {
    const inner = inset.apply(rgb);
    var shaped: [3]f64 = undefined;
    const lk = l orelse Look{};
    const d = lk.derive();
    for (&shaped, inner) |*o, v| o.* = if (lk.ownCurve()) formedGrey(v) else d.ofLight(v);
    if (!lk.ownLook()) shaped = exactShape(shaped, inner, d);
    const formed = outset.apply(shaped);
    var linear: [3]f64 = undefined;
    for (&linear, formed) |*o, v| o.* = std.math.pow(f64, std.math.clamp(v, 0, 1), display_gamma);
    const srgb = (core.color.rgbToRgb(.rec2020, .srgb, .cat16) orelse unreachable).apply(linear);
    var out: [3]f64 = undefined;
    for (&out, srgb) |*o, v| o.* = core.transfer.Curve.srgb.encodeExact(std.math.clamp(v, 0, 1));
    return out;
}

fn exactShape(formed: [3]f64, inner: [3]f64, d: Derived) [3]f64 {
    var c: [3]f64 = undefined;
    for (&c, formed) |*o, v| o.* = std.math.pow(f64, std.math.clamp(v, 0, 1), d.power);
    const luma = c[0] * luma_weights[0] + c[1] * luma_weights[1] + c[2] * luma_weights[2];
    var out: [3]f64 = undefined;
    for (&out, c) |*o, v| o.* = luma + d.saturation * (v - luma);
    if (d.hue > 0) {
        const before = exactHue(.{ @max(inner[0], 0), @max(inner[1], 0), @max(inner[2], 0) });
        const after = exactHue(out);
        if (before[1] > 0 and after[1] > 0) {
            var dist = after[0] - before[0];
            dist -= @floor(dist + 0.5);
            var h = before[0] + (1 - d.hue) * dist;
            h -= @floor(h);
            const mx = @max(out[0], @max(out[1], out[2]));
            const ch = after[1];
            for (&out, [3]f64{ 5, 3, 1 }) |*o, n| {
                const k = @mod(n + h * 6, 6);
                o.* = mx - ch * @max(@min(@min(k, 4 - k), 1), 0);
            }
        }
    }
    return out;
}

/// Hue in [0, 1) and chroma, as `hueOf`.
fn exactHue(c: [3]f64) [2]f64 {
    const mx = @max(c[0], @max(c[1], c[2]));
    const d = mx - @min(c[0], @min(c[1], c[2]));
    if (!(d > 1e-12)) return .{ 0, 0 };
    const h = if (mx == c[0]) (c[1] - c[2]) / d else if (mx == c[1]) 2 + (c[2] - c[0]) / d else 4 + (c[0] - c[1]) / d;
    const t = h / 6;
    return .{ t - @floor(t), d };
}

test {
    _ = @import("tests/agx_test.zig");
}
