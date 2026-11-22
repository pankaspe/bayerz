//! Transfer functions: the curves between linear light and an encoded signal. Each curve
//! has a pixel form (f32, built on `fastmath`, lane 3 (A) untouched) and an exact f64
//! scalar reference that the tests measure it against; the stated error is the largest
//! measured on [0, 1].
//!
//! `encode` takes linear light to the signal, `decode` goes back. Negative inputs (out of
//! gamut after a colour transform) keep their sign: f(-x) = -f(x), as CSS Color 4 does.

const std = @import("std");
const fastmath = @import("fastmath.zig");
const simd = @import("simd.zig");
const Pixel = simd.Pixel;

/// The curves a working or output space can use.
pub const Curve = enum {
    linear,
    /// IEC 61966-2-1 sRGB.
    srgb,
    /// ITU-R BT.709, and BT.2020 (same curve, the precise constants).
    bt709,
    /// A pure power, exponent 2.2.
    gamma22,

    pub fn encode(c: Curve, v: Pixel) Pixel {
        return switch (c) {
            .linear => v,
            .srgb => srgbEncode(v),
            .bt709 => bt709Encode(v),
            .gamma22 => gammaEncode(v, 2.2),
        };
    }

    pub fn decode(c: Curve, v: Pixel) Pixel {
        return switch (c) {
            .linear => v,
            .srgb => srgbDecode(v),
            .bt709 => bt709Decode(v),
            .gamma22 => gammaDecode(v, 2.2),
        };
    }

    pub fn encodeExact(c: Curve, x: f64) f64 {
        return switch (c) {
            .linear => x,
            .srgb => srgb_exact.encode(x),
            .bt709 => bt709_exact.encode(x),
            .gamma22 => odd(x, gamma_exact_encode, 2.2),
        };
    }

    pub fn decodeExact(c: Curve, x: f64) f64 {
        return switch (c) {
            .linear => x,
            .srgb => srgb_exact.decode(x),
            .bt709 => bt709_exact.decode(x),
            .gamma22 => odd(x, gamma_exact_decode, 2.2),
        };
    }
};

/// Largest error of any curve's pixel form against its exact one, on [0, 1]: absolute on
/// the signal for `encode`, and absolute on linear light for `decode`. Measured 2.4e-7 (sRGB
/// decode); a 16-bit step is 1.5e-5, an 8-bit one 3.9e-3.
pub const max_absolute_error: f64 = 3e-7;

// --- Pixel forms ------------------------------------------------------------------------

const a_srgb = 0.055;
const bt709_alpha = 1.09929682680944;
const bt709_beta = 0.018053968510807;

inline fn sign(x: Pixel, magnitude: Pixel) Pixel {
    return @select(f32, x < simd.splat(0), -magnitude, magnitude);
}

pub fn srgbEncode(v: Pixel) Pixel {
    const a = @abs(v);
    const low = a * simd.splat(12.92);
    const high = simd.splat(1 + a_srgb) * fastmath.pow(a, simd.splat(1.0 / 2.4)) - simd.splat(a_srgb);
    return simd.withAlpha(sign(v, @select(f32, a <= simd.splat(0.0031308), low, high)), v[3]);
}

pub fn srgbDecode(v: Pixel) Pixel {
    const a = @abs(v);
    const low = a / simd.splat(12.92);
    const high = fastmath.pow((a + simd.splat(a_srgb)) / simd.splat(1 + a_srgb), simd.splat(2.4));
    return simd.withAlpha(sign(v, @select(f32, a <= simd.splat(0.04045), low, high)), v[3]);
}

pub fn bt709Encode(v: Pixel) Pixel {
    const a = @abs(v);
    const low = a * simd.splat(4.5);
    const high = simd.splat(bt709_alpha) * fastmath.pow(a, simd.splat(0.45)) - simd.splat(bt709_alpha - 1);
    return simd.withAlpha(sign(v, @select(f32, a < simd.splat(bt709_beta), low, high)), v[3]);
}

pub fn bt709Decode(v: Pixel) Pixel {
    const a = @abs(v);
    const low = a / simd.splat(4.5);
    const high = fastmath.pow((a + simd.splat(bt709_alpha - 1)) / simd.splat(bt709_alpha), simd.splat(1.0 / 0.45));
    return simd.withAlpha(sign(v, @select(f32, a < simd.splat(4.5 * bt709_beta), low, high)), v[3]);
}

/// `v` raised to 1/g: the signal of linear light under a pure power.
pub fn gammaEncode(v: Pixel, comptime g: f32) Pixel {
    return simd.withAlpha(sign(v, fastmath.pow(@abs(v), simd.splat(1.0 / g))), v[3]);
}

pub fn gammaDecode(v: Pixel, comptime g: f32) Pixel {
    return simd.withAlpha(sign(v, fastmath.pow(@abs(v), simd.splat(g))), v[3]);
}

// --- Exact references -------------------------------------------------------------------

const srgb_exact = struct {
    fn encode(x: f64) f64 {
        return odd(x, enc, 0);
    }
    fn decode(x: f64) f64 {
        return odd(x, dec, 0);
    }
    fn enc(a: f64, _: f64) f64 {
        return if (a <= 0.0031308) a * 12.92 else (1 + a_srgb) * std.math.pow(f64, a, 1.0 / 2.4) - a_srgb;
    }
    fn dec(a: f64, _: f64) f64 {
        return if (a <= 0.04045) a / 12.92 else std.math.pow(f64, (a + a_srgb) / (1 + a_srgb), 2.4);
    }
};

const bt709_exact = struct {
    fn encode(x: f64) f64 {
        return odd(x, enc, 0);
    }
    fn decode(x: f64) f64 {
        return odd(x, dec, 0);
    }
    fn enc(a: f64, _: f64) f64 {
        return if (a < bt709_beta) a * 4.5 else bt709_alpha * std.math.pow(f64, a, 0.45) - (bt709_alpha - 1);
    }
    fn dec(a: f64, _: f64) f64 {
        return if (a < 4.5 * bt709_beta) a / 4.5 else std.math.pow(f64, (a + bt709_alpha - 1) / bt709_alpha, 1.0 / 0.45);
    }
};

fn gamma_exact_encode(a: f64, g: f64) f64 {
    return std.math.pow(f64, a, 1.0 / g);
}
fn gamma_exact_decode(a: f64, g: f64) f64 {
    return std.math.pow(f64, a, g);
}

/// `f` made odd: f(-x) = -f(x).
fn odd(x: f64, comptime f: fn (f64, f64) f64, g: f64) f64 {
    return if (x < 0) -f(-x, g) else f(x, g);
}

test {
    _ = @import("tests/transfer_test.zig");
}
