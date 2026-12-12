const std = @import("std");
const path = @import("../path.zig");
const testing = std.testing;
const Node = path.Node;

fn near(a: [2]f64, b: [2]f64, tol: f64) bool {
    return @abs(a[0] - b[0]) <= tol and @abs(a[1] - b[1]) <= tol;
}

test "a freehand circle becomes a few smooth nodes that follow it" {
    var pts: [400][2]f64 = undefined;
    for (&pts, 0..) |*p, i| {
        const t = 2 * std.math.pi * @as(f64, @floatFromInt(i)) / pts.len;
        p.* = .{ 500 + 200 * @cos(t), 400 + 200 * @sin(t) };
    }
    var out: [64]Node = undefined;
    const n = path.fit(&pts, 2, &out);
    try testing.expect(n >= 6 and n <= 40);
    for (out[0..n]) |node| try testing.expect(!node.isCorner());
    // The curves stay near the circle.
    for (0..n) |k| {
        var j: usize = 0;
        while (j <= 8) : (j += 1) {
            const q = path.point(out[0..n], k, @as(f64, @floatFromInt(j)) / 8);
            const r = @sqrt((q[0] - 500) * (q[0] - 500) + (q[1] - 400) * (q[1] - 400));
            try testing.expect(@abs(r - 200) < 6);
        }
    }
    try testing.expect(path.contains(out[0..n], .{ 500, 400 }));
    try testing.expect(!path.contains(out[0..n], .{ 750, 400 }));
    // Fewer nodes allowed: the tolerance grows until they fit.
    var few: [8]Node = undefined;
    const m = path.fit(&pts, 0.01, &few);
    try testing.expect(m >= 3 and m <= 8);
    // Too little to be a path.
    try testing.expectEqual(@as(usize, 0), path.fit(pts[0..2], 2, &out));
}

test "a freehand square keeps its corners" {
    var pts: [200][2]f64 = undefined;
    for (&pts, 0..) |*p, i| {
        const s: f64 = @floatFromInt(i % 50);
        p.* = switch (i / 50) {
            0 => .{ 100 + s * 4, 100 },
            1 => .{ 300, 100 + s * 4 },
            2 => .{ 300 - s * 4, 300 },
            else => .{ 100, 300 - s * 4 },
        };
    }
    var out: [64]Node = undefined;
    const n = path.fit(&pts, 1, &out);
    try testing.expectEqual(@as(usize, 4), n);
    for (out[0..n]) |node| try testing.expect(node.isCorner());
}

test "a node put on a curve keeps its shape; on a line, a corner" {
    var nodes: [8]Node = .{
        .{ .at = .{ 0, 0 }, .out = .{ 30, -40 } },
        .{ .at = .{ 100, 0 }, .in = .{ -20, -50 } },
        .{ .at = .{ 50, 80 } },
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
    };
    const before = nodes;
    var want: [9][2]f64 = undefined;
    for (&want, 0..) |*q, j| q.* = path.point(before[0..3], 0, @as(f64, @floatFromInt(j)) / 8);
    path.split(&nodes, 3, 0, 0.4);
    // The first curve is now two: the same points.
    try testing.expect(near(nodes[1].at, path.point(before[0..3], 0, 0.4), 1e-9));
    for (0..9) |j| {
        const t = @as(f64, @floatFromInt(j)) / 8;
        const q = if (t <= 0.4) path.point(nodes[0..4], 0, t / 0.4) else path.point(nodes[0..4], 1, (t - 0.4) / 0.6);
        try testing.expect(near(q, want[j], 1e-9));
    }
    try testing.expect(near(nodes[2].at, .{ 100, 0 }, 0) and near(nodes[3].at, .{ 50, 80 }, 0));
    // The closing curve (last to first, straight) split: a corner at its middle.
    path.split(&nodes, 4, 3, 0.5);
    try testing.expect(nodes[4].isCorner());
    try testing.expect(near(nodes[4].at, .{ 25, 40 }, 1e-9));
    try testing.expect(near(nodes[0].out, .{ 12, -16 }, 1e-9)); // unchanged by the second cut
}

test "a node made smooth and back; the nearest point; inside a figure of eight" {
    var nodes = [_]Node{ .{ .at = .{ 0, 0 } }, .{ .at = .{ 100, 0 } }, .{ .at = .{ 100, 100 } }, .{ .at = .{ 0, 100 } } };
    path.setSmooth(&nodes, 1, true);
    try testing.expect(!nodes[1].isCorner());
    // Along the line from the node before to the one after, a third of each side.
    try testing.expect(near(nodes[1].out, .{ 100.0 / 3.0 * @sqrt(0.5), 100.0 / 3.0 * @sqrt(0.5) }, 1e-9));
    try testing.expect(near(nodes[1].in, .{ -100.0 / 3.0 * @sqrt(0.5), -100.0 / 3.0 * @sqrt(0.5) }, 1e-9));
    path.setSmooth(&nodes, 1, false);
    try testing.expect(nodes[1].isCorner());
    const n = path.nearest(&nodes, .{ 50, -5 }).?;
    try testing.expectEqual(@as(usize, 0), n.curve);
    try testing.expectApproxEqAbs(@as(f64, 0.5), n.t, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 5), n.distance, 1e-9);
    const eight = [_]Node{ .{ .at = .{ 0, 0 } }, .{ .at = .{ 100, 100 } }, .{ .at = .{ 100, 0 } }, .{ .at = .{ 0, 100 } } };
    try testing.expect(path.contains(&eight, .{ 10, 50 }));
    try testing.expect(path.contains(&eight, .{ 90, 50 }));
    try testing.expect(!path.contains(&eight, .{ 50, 10 }));
}
