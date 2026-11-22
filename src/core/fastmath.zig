//! Vectorised log2, exp2 and pow on f32, for per-pixel kernels: the compiler scalarises
//! `@log2` on vectors (a libm call per lane), these stay in SIMD registers and use only
//! arithmetic, bit casts and selects: the operations a GPU kernel has too.
//!
//! Each works on a vector of any length (`@Vector(n, f32)`), and states its error, measured
//! against the exact f64 function over a dense sweep of the whole domain; the tests keep
//! the measured errors under the constants below.

const std = @import("std");

/// Smallest positive normal f32: `log2` reads anything below it as this.
const min_normal: f32 = 0x1p-126;

/// Largest relative error of `exp2` for x in [-126, 127].
pub const exp2_max_relative_error: f64 = 1.2e-7; // measured 7.0e-8
/// Largest error of `log2` for finite x ≥ 2^-126, in ulps of the result (a result is never
/// finer than 2^-23, so near 0 an ulp is that).
pub const log2_max_ulps: f64 = 1.1; // measured 1.003

fn Parts(comptime V: type) type {
    const n = @typeInfo(V).vector.len;
    return struct {
        const F = @Vector(n, f32);
        const U = @Vector(n, u32);
        const I = @Vector(n, i32);
        const Shift = @Vector(n, u5);
        fn splat(comptime T: type, v: anytype) @Vector(n, T) {
            return @splat(v);
        }
    };
}

/// log2(x) for finite x. Zero, negative, NaN and subnormal inputs read as 2^-126 (result
/// -126); an infinity gives a meaningless finite value. Error: `log2_max_ulps`.
pub inline fn log2(x: anytype) @TypeOf(x) {
    const P = Parts(@TypeOf(x));
    const bits: P.U = @bitCast(@max(x, P.splat(f32, min_normal)));
    const sh23: P.Shift = @splat(23);
    var e: P.I = @as(P.I, @bitCast(bits >> sh23)) - P.splat(i32, 127);
    var m: P.F = @bitCast((bits & P.splat(u32, 0x007fffff)) | P.splat(u32, 0x3f800000)); // [1, 2)
    // Centre the mantissa on 1: [sqrt(1/2), sqrt(2)).
    const high = m > P.splat(f32, std.math.sqrt2);
    m = @select(f32, high, m * P.splat(f32, 0.5), m);
    e = @select(i32, high, e + P.splat(i32, 1), e);
    // ln(m) = 2 atanh(s), s = (m - 1) / (m + 1), |s| ≤ 0.1716: five odd terms leave 1e-9.
    const s = (m - P.splat(f32, 1)) / (m + P.splat(f32, 1));
    const s2 = s * s;
    var poly = P.splat(f32, 1.0 / 9.0);
    inline for (.{ 1.0 / 7.0, 1.0 / 5.0, 1.0 / 3.0, 1.0 }) |c| poly = @mulAdd(P.F, poly, s2, P.splat(f32, c));
    const e_f: P.F = @floatFromInt(e);
    return @mulAdd(P.F, s * poly, P.splat(f32, 2.0 / std.math.ln2), e_f);
}

/// The Taylor coefficients of 2^f around 0: ln(2)^k / k!.
const exp2_coefficients = blk: {
    var c: [8]f32 = undefined;
    var term: f64 = 1;
    for (&c, 0..) |*o, k| {
        if (k > 0) term *= std.math.ln2 / @as(f64, @floatFromInt(k));
        o.* = @floatCast(term);
    }
    break :blk c;
};

/// 2^x for x in [-126, 127]: smaller x (and NaN) gives 0, larger x gives 2^127. Error:
/// `exp2_max_relative_error`.
pub inline fn exp2(x: anytype) @TypeOf(x) {
    const P = Parts(@TypeOf(x));
    const xc = @min(@max(x, P.splat(f32, -126)), P.splat(f32, 127));
    const n = @round(xc);
    const f = xc - n; // [-1/2, 1/2]
    var poly = P.splat(f32, exp2_coefficients[7]);
    inline for (0..7) |i| poly = @mulAdd(P.F, poly, f, P.splat(f32, exp2_coefficients[6 - i]));
    // 2^n built in the exponent field.
    const sh23: P.Shift = @splat(23);
    const scale: P.F = @bitCast(@as(P.U, @bitCast(@as(P.I, @intFromFloat(n)) + P.splat(i32, 127))) << sh23);
    return @select(f32, x >= P.splat(f32, -126), poly * scale, P.splat(f32, 0));
}

/// x^y for x ≥ 0 and y > 0: `exp2(y log2 x)`, and 0 for x = 0. The relative error is
/// that of `exp2` plus `|y log2 x|` times that of `log2` (for the curves of colour
/// spaces, y between 0.4 and 2.4 on [0, 1], it stays under 1e-6).
pub inline fn pow(x: anytype, y: anytype) @TypeOf(x) {
    const P = Parts(@TypeOf(x));
    const r = exp2(y * log2(x));
    return @select(f32, x > P.splat(f32, 0), r, P.splat(f32, 0));
}

test {
    _ = @import("tests/fastmath_test.zig");
}
