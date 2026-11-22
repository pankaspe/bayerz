const std = @import("std");
const testing = std.testing;
const fm = @import("../fastmath.zig");

const lanes = 8;
const V = @Vector(lanes, f32);

/// Calls `f` on `count` values of `at(i)`, `lanes` at a time, and gives the worst error
/// `err(x, got)` and where it was.
fn sweep(comptime count: usize, comptime at: fn (usize) f32, comptime f: fn (V) V, comptime err: fn (f32, f32) f64) struct { worst: f64, at: f32 } {
    var worst: f64 = 0;
    var where: f32 = 0;
    var i: usize = 0;
    while (i + lanes <= count) : (i += lanes) {
        var x: [lanes]f32 = undefined;
        for (&x, 0..) |*o, l| o.* = at(i + l);
        const y: [lanes]f32 = f(x);
        for (x, y) |xi, yi| {
            const e = err(xi, yi);
            if (e > worst) {
                worst = e;
                where = xi;
            }
        }
    }
    return .{ .worst = worst, .at = where };
}

fn log2V(x: V) V {
    return fm.log2(x);
}
fn exp2V(x: V) V {
    return fm.exp2(x);
}

// x of the i-th step: every binade from 2^-126 up, 4096 steps in each, nothing skipped.
fn logAt(i: usize) f32 {
    const e: i32 = @as(i32, @intCast(i / 4096)) - 126;
    const frac: f64 = @as(f64, @floatFromInt(i % 4096)) / 4096.0;
    return @floatCast(std.math.ldexp(1.0 + frac, e));
}
/// The error of a log2 result in ulps of the result (at least 2^-23 wide, near zero).
fn logUlps(x: f32, got: f32) f64 {
    const want = @log2(@as(f64, x));
    const ulp = @max(std.math.ldexp(@as(f64, 1), @as(i32, @intFromFloat(@floor(@log2(@abs(want) + 1e-300)))) - 23), 0x1p-23);
    return @abs(@as(f64, got) - want) / ulp;
}

test "log2 stays within its stated error over every binade" {
    const r = sweep(254 * 4096, logAt, log2V, logUlps);
    try testing.expect(r.worst <= fm.log2_max_ulps);
}

fn expAt(i: usize) f32 {
    return -126.0 + 253.0 * @as(f32, @floatFromInt(i)) / 4_000_000.0;
}
fn expErr(x: f32, got: f32) f64 {
    const want = std.math.exp2(@as(f64, x));
    return @abs(@as(f64, got) - want) / want;
}

test "exp2 stays within its stated error over its whole domain" {
    const r = sweep(4_000_000, expAt, exp2V, expErr);
    try testing.expect(r.worst <= fm.exp2_max_relative_error);
}

test "exact cases" {
    // Powers of two come out as integers.
    inline for (.{ -126, -10, -1, 0, 1, 7, 100, 127 }) |k| {
        const x: V = @splat(std.math.ldexp(@as(f32, 1), k));
        const l: [lanes]f32 = fm.log2(x);
        try testing.expectApproxEqAbs(@as(f32, k), l[0], 3e-7);
        const p: V = @splat(@as(f32, k));
        const e: [lanes]f32 = fm.exp2(p);
        try testing.expectEqual(std.math.ldexp(@as(f32, 1), k), e[0]);
    }
    // Out of domain: documented values, never a NaN or an infinity.
    const odd: [lanes]f32 = fm.log2(V{ 0, -1, std.math.nan(f32), 1e-45, 1, 1, 1, 1 });
    for (odd[0..4]) |v| try testing.expectEqual(@as(f32, -126), v);
    const far: [lanes]f32 = fm.exp2(V{ -200, -126.5, 200, 128, std.math.nan(f32), 0, 0, 0 });
    try testing.expectEqual(@as(f32, 0), far[0]);
    try testing.expectEqual(@as(f32, 0), far[1]);
    try testing.expectEqual(std.math.ldexp(@as(f32, 1), 127), far[2]);
    try testing.expectEqual(std.math.ldexp(@as(f32, 1), 127), far[3]);
    try testing.expectEqual(@as(f32, 0), far[4]);
    for (far) |v| try testing.expect(std.math.isFinite(v));
}

test "pow" {
    const x = V{ 0, 0.001, 0.0031308, 0.18, 0.5, 0.9, 1, 2 };
    for ([_]f32{ 0.4, 1.0 / 2.4, 0.45, 1, 2.2, 2.4 }) |y| {
        const got: [lanes]f32 = fm.pow(x, @as(V, @splat(y)));
        const xs: [lanes]f32 = x;
        for (xs, got) |xi, gi| {
            const want = std.math.pow(f64, xi, y);
            try testing.expect(@abs(@as(f64, gi) - want) <= 1e-6 * @max(want, 1e-3));
        }
    }
    const zero: [lanes]f32 = fm.pow(@as(V, @splat(0)), @as(V, @splat(2.4)));
    try testing.expectEqual(@as(f32, 0), zero[3]);
}

test "any vector length" {
    const four: [4]f32 = fm.exp2(@Vector(4, f32){ 0, 1, 2, 3 });
    try testing.expectEqual([4]f32{ 1, 2, 4, 8 }, four);
    const sixteen: [16]f32 = fm.log2(@as(@Vector(16, f32), @splat(8)));
    try testing.expectApproxEqAbs(@as(f32, 3), sixteen[15], 3e-7);
}
