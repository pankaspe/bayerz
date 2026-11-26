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
//! The pixel forms use `core.fastmath`; `exact` is the same in f64 with the standard
//! functions, which the tests measure them against.

const std = @import("std");
const core = @import("bz_core");
const Mat3 = core.Mat3;
const Pixel = core.Pixel;
const simd = core.simd;
const fastmath = core.fastmath;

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

/// What the GPU entry point receives as push constants.
pub const Push = extern struct {
    /// Pixels in the buffer.
    count: u32,
};

/// `toSrgb` on every pixel of `image`, in place.
pub fn apply(io: std.Io, image: core.Image) error{Canceled}!void {
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), image.height, 16);
    try core.parallel.forRange(io, image.height, grain, &image, band);
}

fn band(image: *const core.Image, begin: usize, end: usize) void {
    for (begin..end) |y| {
        for (image.row(@intCast(y))) |*p| p.* = toSrgb(p.*);
    }
}

/// The same chain in f64 with the standard functions, for linear Rec.2020 `rgb`: sRGB-encoded
/// values in [0, 1].
pub fn exact(rgb: [3]f64) [3]f64 {
    const inner = inset.apply(rgb);
    var shaped: [3]f64 = undefined;
    for (&shaped, inner) |*o, v| {
        const stops = @log2(@max(v, 1e-10));
        const t = std.math.clamp((stops - min_ev) / (max_ev - min_ev), 0, 1);
        var c: f64 = sigmoid[0];
        for (sigmoid[1..]) |k| c = c * t + k;
        o.* = c;
    }
    const formed = outset.apply(shaped);
    var linear: [3]f64 = undefined;
    for (&linear, formed) |*o, v| o.* = std.math.pow(f64, std.math.clamp(v, 0, 1), display_gamma);
    const srgb = (core.color.rgbToRgb(.rec2020, .srgb, .cat16) orelse unreachable).apply(linear);
    var out: [3]f64 = undefined;
    for (&out, srgb) |*o, v| o.* = core.transfer.Curve.srgb.encodeExact(std.math.clamp(v, 0, 1));
    return out;
}

test {
    _ = @import("tests/agx_test.zig");
}
