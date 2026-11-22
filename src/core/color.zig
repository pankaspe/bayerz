//! Colour science in f64: chromaticities and white points, RGB primaries and the matrices
//! derived from them, chromatic adaptation (CAT16, Bradford), CIE Lab and ΔE 2000. These
//! derive the constants a pixel kernel uses (`Mat3.kernel`); they are not per-pixel code,
//! except Lab and ΔE 2000, which compare images and run on scalars.
//!
//! The primaries, adaptation and matrices are `comptime`-evaluable: a colour space is a
//! constant the compiler folds.

const std = @import("std");
const Mat3 = @import("Mat3.zig");

/// A CIE 1931 chromaticity.
pub const Xy = struct { x: f64, y: f64 };

/// CIE XYZ tristimulus values.
pub const Xyz = [3]f64;

/// The XYZ of the chromaticity `c` at luminance Y = `luminance`.
pub fn xyzOf(c: Xy, luminance: f64) Xyz {
    return .{ c.x * luminance / c.y, luminance, (1 - c.x - c.y) * luminance / c.y };
}

/// The chromaticity of `xyz`; null for a colour with no light.
pub fn xyOf(xyz: Xyz) ?Xy {
    const sum = xyz[0] + xyz[1] + xyz[2];
    if (!(sum > 0)) return null;
    return .{ .x = xyz[0] / sum, .y = xyz[1] / sum };
}

/// The correlated colour temperature of `c` in kelvin, by McCamy's cubic: good to a few kelvin
/// from 2000 K to 12500 K near the Planckian locus, which is where the light of a photograph
/// lies; the answer is clamped to that range, so it is always finite.
pub fn correlatedTemperature(c: Xy) f64 {
    const denominator = c.y - 0.1858;
    // On the vertical through the epicentre the cubic has no meaning: read it as very cool.
    if (@abs(denominator) < 1e-9) return 12500;
    const n = (c.x - 0.3320) / denominator;
    const t = ((-449 * n + 3525) * n - 6823.3) * n + 5520.33;
    return std.math.clamp(if (std.math.isFinite(t)) t else 6500, 2000, 12500);
}

/// Standard illuminants (2° observer) as chromaticities.
pub const illuminant = struct {
    pub const d50: Xy = .{ .x = 0.3457, .y = 0.3585 };
    pub const d65: Xy = .{ .x = 0.3127, .y = 0.3290 };
    /// Equal energy.
    pub const e: Xy = .{ .x = 1.0 / 3.0, .y = 1.0 / 3.0 };
};

/// RGB primaries and the white they add up to.
pub const Primaries = struct {
    r: Xy,
    g: Xy,
    b: Xy,
    white: Xy,

    /// ITU-R BT.709, and sRGB.
    pub const srgb: Primaries = .{
        .r = .{ .x = 0.640, .y = 0.330 },
        .g = .{ .x = 0.300, .y = 0.600 },
        .b = .{ .x = 0.150, .y = 0.060 },
        .white = illuminant.d65,
    };
    /// ITU-R BT.2020: Bayerz's working space.
    pub const rec2020: Primaries = .{
        .r = .{ .x = 0.708, .y = 0.292 },
        .g = .{ .x = 0.170, .y = 0.797 },
        .b = .{ .x = 0.131, .y = 0.046 },
        .white = illuminant.d65,
    };
    pub const display_p3: Primaries = .{
        .r = .{ .x = 0.680, .y = 0.320 },
        .g = .{ .x = 0.265, .y = 0.690 },
        .b = .{ .x = 0.150, .y = 0.060 },
        .white = illuminant.d65,
    };
    pub const adobe_rgb: Primaries = .{
        .r = .{ .x = 0.640, .y = 0.330 },
        .g = .{ .x = 0.210, .y = 0.710 },
        .b = .{ .x = 0.150, .y = 0.060 },
        .white = illuminant.d65,
    };
    /// ROMM RGB, with its D50 white.
    pub const prophoto: Primaries = .{
        .r = .{ .x = 0.7347, .y = 0.2653 },
        .g = .{ .x = 0.1596, .y = 0.8404 },
        .b = .{ .x = 0.0366, .y = 0.0001 },
        .white = illuminant.d50,
    };

    /// The matrix from linear RGB to XYZ (Y of white = 1), or null for primaries that
    /// are degenerate (collinear, or a white outside them).
    pub fn rgbToXyz(p: Primaries) ?Mat3 {
        const prim = Mat3.fromColumns(xyzOf(p.r, 1), xyzOf(p.g, 1), xyzOf(p.b, 1));
        const inv = prim.inverse() orelse return null;
        const s = inv.apply(xyzOf(p.white, 1));
        // A white that needs a negative amount of a primary lies outside the triangle.
        for (s) |v| if (!(v > 0)) return null;
        return prim.mul(Mat3.diagonal(s));
    }

    pub fn xyzToRgb(p: Primaries) ?Mat3 {
        return (p.rgbToXyz() orelse return null).inverse();
    }
};

/// Chromatic adaptation transforms: the cone-like space a white point is scaled in.
pub const Cat = enum {
    /// CAT16 (Li et al. 2017), the transform of CIECAM16; what Bayerz uses.
    cat16,
    bradford,

    pub fn matrix(c: Cat) Mat3 {
        return switch (c) {
            .cat16 => .{ .rows = .{
                .{ 0.401288, 0.650173, -0.051461 },
                .{ -0.250268, 1.204414, 0.045854 },
                .{ -0.002079, 0.048952, 0.953127 },
            } },
            .bradford => .{ .rows = .{
                .{ 0.8951, 0.2664, -0.1614 },
                .{ -0.7502, 1.7135, 0.0367 },
                .{ 0.0389, -0.0685, 1.0296 },
            } },
        };
    }

    /// The XYZ matrix that adapts colours seen under `src` to look the same under `dst`
    /// (both XYZ whites). `degree` is the share of the adaptation done, 0 to 1: each cone
    /// gain is `degree · dst/src + (1 - degree)`; 1 maps `src` exactly onto `dst`. Null when
    /// a white has no positive cone response.
    pub fn adaptation(c: Cat, src: Xyz, dst: Xyz, degree: f64) ?Mat3 {
        const m = c.matrix();
        const inv = m.inverse() orelse return null;
        const s = m.apply(src);
        const d = m.apply(dst);
        var gain: [3]f64 = undefined;
        for (&gain, s, d) |*g, si, di| {
            if (!(si > 0 and di > 0)) return null;
            g.* = degree * (di / si) + (1 - degree);
        }
        return inv.mul(Mat3.diagonal(gain)).mul(m);
    }
};

/// The matrix taking linear `from` RGB to linear `to` RGB, adapting the white with `cat`
/// when they differ; null when either set of primaries is degenerate.
pub fn rgbToRgb(from: Primaries, to: Primaries, cat: Cat) ?Mat3 {
    const into_xyz = from.rgbToXyz() orelse return null;
    const out_of_xyz = to.xyzToRgb() orelse return null;
    const adapt = cat.adaptation(xyzOf(from.white, 1), xyzOf(to.white, 1), 1) orelse return null;
    return out_of_xyz.mul(adapt).mul(into_xyz);
}

// --- CIE Lab and ΔE 2000 ----------------------------------------------------------------

pub const Lab = struct { l: f64, a: f64, b: f64 };

const lab_epsilon = 216.0 / 24389.0;
const lab_kappa = 24389.0 / 27.0;

fn labF(t: f64) f64 {
    return if (t > lab_epsilon) std.math.cbrt(t) else (lab_kappa * t + 16) / 116;
}

fn labFInverse(f: f64) f64 {
    const cubed = f * f * f;
    return if (cubed > lab_epsilon) cubed else (116 * f - 16) / lab_kappa;
}

/// CIE Lab of `xyz` relative to `white` (an XYZ).
pub fn xyzToLab(xyz: Xyz, white: Xyz) Lab {
    const fx = labF(xyz[0] / white[0]);
    const fy = labF(xyz[1] / white[1]);
    const fz = labF(xyz[2] / white[2]);
    return .{ .l = 116 * fy - 16, .a = 500 * (fx - fy), .b = 200 * (fy - fz) };
}

pub fn labToXyz(lab: Lab, white: Xyz) Xyz {
    const fy = (lab.l + 16) / 116;
    const fx = fy + lab.a / 500;
    const fz = fy - lab.b / 200;
    return .{ labFInverse(fx) * white[0], labFInverse(fy) * white[1], labFInverse(fz) * white[2] };
}

/// CIEDE2000 colour difference (Sharma, Wu, Dalal 2005), with kL = kC = kH = 1. Symmetric;
/// about 1 is a just noticeable difference.
pub fn deltaE2000(x: Lab, y: Lab) f64 {
    const rad = std.math.rad_per_deg;

    const c1 = std.math.hypot(x.a, x.b);
    const c2 = std.math.hypot(y.a, y.b);
    const c_mean = (c1 + c2) / 2;
    const c7 = std.math.pow(f64, c_mean, 7);
    const g = 0.5 * (1 - @sqrt(c7 / (c7 + std.math.pow(f64, 25, 7))));
    const a1 = (1 + g) * x.a;
    const a2 = (1 + g) * y.a;
    const cp1 = std.math.hypot(a1, x.b);
    const cp2 = std.math.hypot(a2, y.b);
    const hp1 = hueDegrees(x.b, a1);
    const hp2 = hueDegrees(y.b, a2);

    const dl = y.l - x.l;
    const dc = cp2 - cp1;
    const chroma_product = cp1 * cp2;
    var dh_angle: f64 = 0;
    if (chroma_product != 0) {
        dh_angle = hp2 - hp1;
        if (dh_angle > 180) dh_angle -= 360 else if (dh_angle < -180) dh_angle += 360;
    }
    const dh = 2 * @sqrt(chroma_product) * @sin(dh_angle * rad / 2);

    const l_mean = (x.l + y.l) / 2;
    const cp_mean = (cp1 + cp2) / 2;
    var hp_mean = hp1 + hp2;
    if (chroma_product != 0) {
        if (@abs(hp1 - hp2) > 180) hp_mean += if (hp1 + hp2 < 360) 360 else -360;
        hp_mean /= 2;
    }

    const t = 1 - 0.17 * @cos((hp_mean - 30) * rad) + 0.24 * @cos(2 * hp_mean * rad) +
        0.32 * @cos((3 * hp_mean + 6) * rad) - 0.20 * @cos((4 * hp_mean - 63) * rad);
    const delta_theta = 30 * @exp(-std.math.pow(f64, (hp_mean - 275) / 25, 2));
    const cp7 = std.math.pow(f64, cp_mean, 7);
    const rc = 2 * @sqrt(cp7 / (cp7 + std.math.pow(f64, 25, 7)));
    const l50 = (l_mean - 50) * (l_mean - 50);
    const sl = 1 + 0.015 * l50 / @sqrt(20 + l50);
    const sc = 1 + 0.045 * cp_mean;
    const sh = 1 + 0.015 * cp_mean * t;
    const rt = -@sin(2 * delta_theta * rad) * rc;

    const el = dl / sl;
    const ec = dc / sc;
    const eh = dh / sh;
    return @sqrt(el * el + ec * ec + eh * eh + rt * ec * eh);
}

/// The hue angle of (a, b) in degrees [0, 360); 0 for the origin.
fn hueDegrees(b: f64, a: f64) f64 {
    if (a == 0 and b == 0) return 0;
    const h = std.math.atan2(b, a) * std.math.deg_per_rad;
    return if (h < 0) h + 360 else h;
}

test {
    _ = @import("tests/color_test.zig");
}
