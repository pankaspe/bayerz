//! Small systems of linear equations.

const std = @import("std");

/// `m`·x = `v` by Gaussian elimination with partial pivoting; null when singular.
pub fn solve(comptime n: usize, m: [n][n]f64, v: [n]f64) ?[n]f64 {
    var a = m;
    var b = v;
    for (0..n) |col| {
        var pivot = col;
        for (col + 1..n) |r| if (@abs(a[r][col]) > @abs(a[pivot][col])) {
            pivot = r;
        };
        if (!(@abs(a[pivot][col]) > 1e-300)) return null;
        std.mem.swap([n]f64, &a[col], &a[pivot]);
        std.mem.swap(f64, &b[col], &b[pivot]);
        for (0..n) |r| if (r != col) {
            const f = a[r][col] / a[col][col];
            for (col..n) |c| a[r][c] -= f * a[col][c];
            b[r] -= f * b[col];
        };
    }
    var x: [n]f64 = undefined;
    for (&x, 0..) |*o, i| o.* = b[i] / a[i][i];
    for (x) |e| if (!std.math.isFinite(e)) return null;
    return x;
}

test solve {
    const x = solve(3, .{ .{ 0, 2, 1 }, .{ 1, 1, 0 }, .{ 2, 0, 3 } }, .{ 7, 3, 11 }).?;
    for ([3]f64{ 1, 2, 3 }, x) |want, got| try std.testing.expectApproxEqAbs(want, got, 1e-12);
    try std.testing.expectEqual(null, solve(2, .{ .{ 1, 2 }, .{ 2, 4 } }, .{ 1, 2 }));
}
