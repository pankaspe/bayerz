const std = @import("std");
const testing = std.testing;
const Mat3 = @import("../Mat3.zig");
const simd = @import("../simd.zig");

const sample: Mat3 = .{ .rows = .{ .{ 2, -1, 0 }, .{ -1, 2, -1 }, .{ 0, -1, 2 } } };

test "multiplication, application and transposition" {
    try testing.expect(sample.mul(.identity).approxEqual(sample, 0));
    try testing.expect(Mat3.identity.mul(sample).approxEqual(sample, 0));
    const v = sample.apply(.{ 1, 2, 3 });
    try testing.expectEqual([3]f64{ 0, 0, 4 }, v);
    // (a·b)(v) = a(b(v))
    const b: Mat3 = .{ .rows = .{ .{ 1, 2, 3 }, .{ 0, 1, 4 }, .{ 5, 6, 0 } } };
    const ab = sample.mul(b).apply(.{ 1, -1, 2 });
    const a_b = sample.apply(b.apply(.{ 1, -1, 2 }));
    try testing.expectEqual(a_b, ab);
    try testing.expect(b.transpose().transpose().approxEqual(b, 0));
    try testing.expectEqual(@as(f64, 1), b.transpose().rows[0][2] / 5);
    try testing.expect(Mat3.fromColumns(.{ 1, 2, 3 }, .{ 4, 5, 6 }, .{ 7, 8, 9 }).approxEqual(.{ .rows = .{ .{ 1, 4, 7 }, .{ 2, 5, 8 }, .{ 3, 6, 9 } } }, 0));
}

test "the inverse undoes the matrix" {
    const b: Mat3 = .{ .rows = .{ .{ 1, 2, 3 }, .{ 0, 1, 4 }, .{ 5, 6, 0 } } };
    try testing.expectApproxEqAbs(@as(f64, 1), b.determinant(), 1e-12);
    try testing.expect(b.mul(b.inverse().?).approxEqual(.identity, 1e-12));
    try testing.expect(b.inverse().?.mul(b).approxEqual(.identity, 1e-12));
    // A known one.
    try testing.expect(b.inverse().?.approxEqual(.{ .rows = .{ .{ -24, 18, 5 }, .{ 20, -15, -4 }, .{ -5, 4, 1 } } }, 1e-12));
    // Badly scaled, still invertible: the determinant is judged against the entries' size.
    const small = Mat3.diagonal(.{ 1e-5, 2e-5, 3e-5 });
    try testing.expect(small.mul(small.inverse().?).approxEqual(.identity, 1e-12));
}

test "what has no inverse" {
    try testing.expectEqual(@as(?Mat3, null), (Mat3{ .rows = .{ .{ 1, 2, 3 }, .{ 2, 4, 6 }, .{ 0, 1, 1 } } }).inverse());
    try testing.expectEqual(@as(?Mat3, null), (Mat3{ .rows = @splat(@splat(0)) }).inverse());
    try testing.expectEqual(@as(?Mat3, null), Mat3.diagonal(.{ 1, std.math.nan(f64), 1 }).inverse());
    try testing.expectEqual(@as(?Mat3, null), Mat3.diagonal(.{ 1, std.math.inf(f64), 1 }).inverse());
    try testing.expectEqual(@as(?Mat3, null), Mat3.diagonal(.{ 1, 1, 1e-20 }).inverse());
}

test "usable at compile time" {
    const inv = comptime sample.inverse().?;
    try testing.expect(sample.mul(inv).approxEqual(.identity, 1e-12));
}

test "the pixel form agrees with the f64 matrix, and leaves A alone" {
    const m: Mat3 = .{ .rows = .{ .{ 0.6, 0.3, 0.1 }, .{ -0.2, 1.1, 0.1 }, .{ 0.05, 0.1, 0.85 } } };
    const k = m.kernel();
    const p: simd.Pixel = .{ 0.25, 0.5, 0.75, 0.5 };
    const got: [4]f32 = k.apply(p);
    const want = m.apply(.{ 0.25, 0.5, 0.75 });
    for (0..3) |i| try testing.expectApproxEqAbs(@as(f32, @floatCast(want[i])), got[i], 1e-6);
    try testing.expectEqual(@as(f32, 0.5), got[3]);
}

test "scaling" {
    const s = sample.scale(0.5);
    try testing.expectEqual(@as(f64, 1), s.rows[0][0]);
    try testing.expectEqual(@as(f64, -0.5), s.rows[0][1]);
    try testing.expectEqual(sample.apply(.{ 1, 2, 3 })[2] * 0.5, s.apply(.{ 1, 2, 3 })[2]);
}
