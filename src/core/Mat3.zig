//! A 3×3 matrix in f64, for deriving colour transforms (primaries, adaptation, camera
//! matrices) where precision matters and speed does not. `Kernel` is its f32 form for
//! pixels. Everything here is `comptime`-evaluable.

const std = @import("std");
const simd = @import("simd.zig");
const Mat3 = @This();

/// Row-major: `rows[r][c]`.
rows: [3][3]f64,

pub const identity: Mat3 = .{ .rows = .{ .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 0, 0, 1 } } };

pub fn diagonal(d: [3]f64) Mat3 {
    return .{ .rows = .{ .{ d[0], 0, 0 }, .{ 0, d[1], 0 }, .{ 0, 0, d[2] } } };
}

/// The matrix whose columns are `a`, `b` and `c`.
pub fn fromColumns(a: [3]f64, b: [3]f64, c: [3]f64) Mat3 {
    return .{ .rows = .{
        .{ a[0], b[0], c[0] },
        .{ a[1], b[1], c[1] },
        .{ a[2], b[2], c[2] },
    } };
}

/// `a` applied after `b`: (a.mul(b)).apply(v) = a.apply(b.apply(v)).
pub fn mul(a: Mat3, b: Mat3) Mat3 {
    var r: Mat3 = undefined;
    for (0..3) |i| for (0..3) |j| {
        r.rows[i][j] = a.rows[i][0] * b.rows[0][j] + a.rows[i][1] * b.rows[1][j] + a.rows[i][2] * b.rows[2][j];
    };
    return r;
}

pub fn apply(m: Mat3, v: [3]f64) [3]f64 {
    var r: [3]f64 = undefined;
    for (0..3) |i| r[i] = m.rows[i][0] * v[0] + m.rows[i][1] * v[1] + m.rows[i][2] * v[2];
    return r;
}

/// Every entry times `k`.
pub fn scale(m: Mat3, k: f64) Mat3 {
    var r = m;
    for (&r.rows) |*row| for (row) |*x| {
        x.* *= k;
    };
    return r;
}

pub fn transpose(m: Mat3) Mat3 {
    var r: Mat3 = undefined;
    for (0..3) |i| for (0..3) |j| {
        r.rows[i][j] = m.rows[j][i];
    };
    return r;
}

pub fn determinant(m: Mat3) f64 {
    const a = m.rows;
    return a[0][0] * (a[1][1] * a[2][2] - a[1][2] * a[2][1]) -
        a[0][1] * (a[1][0] * a[2][2] - a[1][2] * a[2][0]) +
        a[0][2] * (a[1][0] * a[2][1] - a[1][1] * a[2][0]);
}

pub fn isFinite(m: Mat3) bool {
    for (m.rows) |row| for (row) |x| if (!std.math.isFinite(x)) return false;
    return true;
}

/// The inverse, or null when the matrix is not finite or too close to singular: its
/// determinant is within rounding of zero relative to its entries' size.
pub fn inverse(m: Mat3) ?Mat3 {
    if (!m.isFinite()) return null;
    var largest: f64 = 0;
    for (m.rows) |row| for (row) |x| {
        largest = @max(largest, @abs(x));
    };
    const det = m.determinant();
    if (largest == 0 or @abs(det) <= 1e-12 * largest * largest * largest) return null;
    const a = m.rows;
    var r: Mat3 = undefined;
    r.rows[0] = .{ a[1][1] * a[2][2] - a[1][2] * a[2][1], a[0][2] * a[2][1] - a[0][1] * a[2][2], a[0][1] * a[1][2] - a[0][2] * a[1][1] };
    r.rows[1] = .{ a[1][2] * a[2][0] - a[1][0] * a[2][2], a[0][0] * a[2][2] - a[0][2] * a[2][0], a[0][2] * a[1][0] - a[0][0] * a[1][2] };
    r.rows[2] = .{ a[1][0] * a[2][1] - a[1][1] * a[2][0], a[0][1] * a[2][0] - a[0][0] * a[2][1], a[0][0] * a[1][1] - a[0][1] * a[1][0] };
    for (&r.rows) |*row| for (row) |*x| {
        x.* /= det;
    };
    return r;
}

/// Whether every entry of `a` is within `tolerance` of `b`'s.
pub fn approxEqual(a: Mat3, b: Mat3, tolerance: f64) bool {
    for (a.rows, b.rows) |ra, rb| for (ra, rb) |x, y| if (!(@abs(x - y) <= tolerance)) return false;
    return true;
}

/// The matrix as three column vectors, so applying it to a pixel is three fused
/// multiply-adds on whole pixels. f32; lane 3 (A) is left alone.
pub const Kernel = struct {
    cols: [3]simd.Pixel,

    pub inline fn apply(k: Kernel, p: simd.Pixel) simd.Pixel {
        const x: simd.Pixel = @splat(p[0]);
        const y: simd.Pixel = @splat(p[1]);
        const z: simd.Pixel = @splat(p[2]);
        return simd.withAlpha(@mulAdd(simd.Pixel, k.cols[2], z, @mulAdd(simd.Pixel, k.cols[1], y, k.cols[0] * x)), p[3]);
    }
};

/// This matrix for pixels.
pub fn kernel(m: Mat3) Kernel {
    var k: Kernel = undefined;
    for (0..3) |c| k.cols[c] = .{ @floatCast(m.rows[0][c]), @floatCast(m.rows[1][c]), @floatCast(m.rows[2][c]), 0 };
    return k;
}

test {
    _ = @import("tests/mat3_test.zig");
}
