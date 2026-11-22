const std = @import("std");
const testing = std.testing;
const transfer = @import("../transfer.zig");
const simd = @import("../simd.zig");
const Curve = transfer.Curve;

const steps = 1 << 20;

/// The worst absolute error of `curve`'s pixel form against the exact one on [0, 1].
fn worstError(curve: Curve, comptime decode: bool) f64 {
    var worst: f64 = 0;
    var i: usize = 0;
    while (i < steps) : (i += 4) {
        var x: [4]f32 = undefined;
        for (&x, 0..) |*o, l| o.* = @floatCast(@as(f64, @floatFromInt(i + l)) / (steps - 1));
        const got: [4]f32 = if (decode) curve.decode(x) else curve.encode(x);
        for (x[0..3], got[0..3]) |xi, gi| {
            const want = if (decode) curve.decodeExact(xi) else curve.encodeExact(xi);
            worst = @max(worst, @abs(@as(f64, gi) - want));
        }
    }
    return worst;
}

test "every curve stays within the stated error, both ways" {
    inline for (.{ Curve.srgb, Curve.bt709, Curve.gamma22 }) |c| {
        const e = worstError(c, false);
        const d = worstError(c, true);
        try testing.expect(e <= transfer.max_absolute_error);
        try testing.expect(d <= transfer.max_absolute_error);
    }
}

test "known values" {
    const sd = transfer.srgbDecode(.{ 0.5, 0, 1, 1 });
    try testing.expectApproxEqAbs(@as(f32, 0.21404114), sd[0], 1e-6);
    try testing.expectEqual(@as(f32, 0), sd[1]);
    try testing.expectApproxEqAbs(@as(f32, 1), sd[2], 1e-6);
    const se = transfer.srgbEncode(.{ 0.18, 0.5, 1, 0 });
    try testing.expectApproxEqAbs(@as(f32, 0.46135613), se[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.73535698), se[1], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 1), se[2], 1e-6);
    // The linear toe: 12.92 × x, below the break at 0.0031308.
    try testing.expectApproxEqAbs(@as(f32, 0.01292), transfer.srgbEncode(.{ 0.001, 0, 0, 0 })[0], 1e-8);
    const be = transfer.bt709Encode(.{ 0.18, 0.01, 1, 0 });
    try testing.expectApproxEqAbs(@as(f32, 0.40884811), be[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.045), be[1], 1e-7);
    try testing.expectApproxEqAbs(@as(f32, 1), be[2], 1e-6);
}

test "the exact curves are continuous where they change shape" {
    try testing.expectApproxEqAbs(Curve.srgb.encodeExact(0.0031308), Curve.srgb.encodeExact(0.0031308 + 1e-12), 1e-5);
    try testing.expectApproxEqAbs(Curve.srgb.decodeExact(0.04045), Curve.srgb.decodeExact(0.04045 + 1e-12), 1e-5);
    try testing.expectApproxEqAbs(Curve.bt709.encodeExact(0.018053968510807), Curve.bt709.encodeExact(0.018053968510807 + 1e-12), 1e-5);
}

test "decoding what was encoded gives it back" {
    inline for (.{ Curve.srgb, Curve.bt709, Curve.gamma22 }) |c| {
        var i: usize = 0;
        while (i < 4096) : (i += 1) {
            const x: f32 = @as(f32, @floatFromInt(i)) / 4095 * 4; // past 1: scene-referred highlights
            const back: [4]f32 = c.decode(c.encode(.{ x, x, x, 1 }));
            try testing.expectApproxEqAbs(x, back[0], 2e-6 * @max(x, 1));
        }
    }
}

test "negative values keep their sign, alpha is left alone" {
    inline for (.{ Curve.srgb, Curve.bt709, Curve.gamma22 }) |c| {
        const p: [4]f32 = c.encode(.{ -0.25, 0.25, 0, 0.3 });
        try testing.expectEqual(-p[1], p[0]);
        try testing.expectEqual(@as(f32, 0.3), p[3]);
        const q: [4]f32 = c.decode(.{ -0.25, 0.25, 0, 0.3 });
        try testing.expectEqual(-q[1], q[0]);
        try testing.expectEqual(@as(f32, 0.3), q[3]);
        try testing.expectEqual(@as(f32, 0), p[2]);
    }
    try testing.expectEqual(@as(f64, -0.5), Curve.linear.encodeExact(-0.5));
    const same: [4]f32 = Curve.linear.encode(.{ 1, -2, 3, 4 });
    try testing.expectEqual([4]f32{ 1, -2, 3, 4 }, same);
}
