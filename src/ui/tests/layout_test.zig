const std = @import("std");
const layout = @import("../layout.zig");
const Node = layout.Node;
const none = layout.none;

/// Nodes linked as a tree: `parents[i]` is node i's parent (node 0 is the window).
fn link(nodes: []Node, parents: []const u32) void {
    for (parents, 0..) |p, i| {
        if (i == 0) continue;
        nodes[i].parent = p;
        const parent = &nodes[p];
        if (parent.last == none) parent.first = @intCast(i) else nodes[parent.last].next = @intCast(i);
        parent.last = @intCast(i);
    }
    for (nodes) |*n| n.sanitize();
}

fn expectRect(n: Node, x: f32, y: f32, w: f32, h: f32) !void {
    const tol = 1e-3;
    try std.testing.expectApproxEqAbs(x, n.rect.x, tol);
    try std.testing.expectApproxEqAbs(y, n.rect.y, tol);
    try std.testing.expectApproxEqAbs(w, n.rect.w, tol);
    try std.testing.expectApproxEqAbs(h, n.rect.h, tol);
}

test "a row shares what is left by weight, after fixed sizes and gaps" {
    var nodes = [_]Node{
        .{},
        .{ .size = .{ .fill, .fill }, .direction = .row, .gap = 10, .padding = .all(5) },
        .{ .size = .{ .px(100), .fill } },
        .{ .size = .{ .flex(1), .px(20) } },
        .{ .size = .{ .flex(2), .fill } },
    };
    link(&nodes, &.{ 0, 0, 1, 1, 1 });
    layout.solve(&nodes, .{ 430, 200 });
    try expectRect(nodes[1], 0, 0, 430, 200);
    // 430 - 10 padding - 20 gaps - 100 = 300, one third and two.
    try expectRect(nodes[2], 5, 5, 100, 190);
    try expectRect(nodes[3], 115, 5, 100, 20);
    try expectRect(nodes[4], 225, 5, 200, 190);
}

test "a column fits its content, padding and gaps" {
    var nodes = [_]Node{
        .{},
        .{ .direction = .column, .gap = 4, .padding = .xy(8, 6) },
        .{ .content = .{ 50, 10 } },
        .{ .content = .{ 70, 12 } },
    };
    link(&nodes, &.{ 0, 0, 1, 1 });
    layout.solve(&nodes, .{ 1000, 1000 });
    try expectRect(nodes[1], 0, 0, 86, 6 + 10 + 4 + 12 + 6);
    try expectRect(nodes[2], 8, 6, 50, 10);
    try expectRect(nodes[3], 8, 20, 70, 12);
}

test "fit bounds hold the content" {
    var nodes = [_]Node{
        .{},
        .{ .size = .{ .{ .fit = .{ .min = 40, .max = 60 } }, .{ .fit = .{ .min = 30 } } } },
        .{ .content = .{ 100, 5 } },
    };
    link(&nodes, &.{ 0, 0, 1 });
    layout.solve(&nodes, .{ 500, 500 });
    try expectRect(nodes[1], 0, 0, 60, 30);
}

test "a reversed row runs from right to left, its padding, gap and scroll kept" {
    var nodes = [_]Node{
        .{ .direction = .row, .reversed = true, .gap = 10, .padding = .{ .left = 5, .right = 7 } },
        .{ .size = .{ .fill, .fill } },
        .{ .size = .{ .px(50), .fill } },
        .{ .size = .{ .px(30), .fill } },
    };
    link(&nodes, &.{ 0, 0, 0, 0 });
    layout.solve(&nodes, .{ 212, 10 });
    try expectRect(nodes[3], 5, 0, 30, 10);
    try expectRect(nodes[2], 45, 0, 50, 10);
    try expectRect(nodes[1], 105, 0, 100, 10);
    nodes[0].offset = .{ .x = 3 };
    layout.solve(&nodes, .{ 212, 10 });
    try expectRect(nodes[3], 2, 0, 30, 10);
}

test "a growing box held at its maximum leaves the rest to the others" {
    var nodes = [_]Node{
        .{ .direction = .row },
        .{ .size = .{ .{ .grow = .{ .max = 50 } }, .fill } },
        .{ .size = .{ .fill, .fill } },
    };
    link(&nodes, &.{ 0, 0, 0 });
    layout.solve(&nodes, .{ 300, 10 });
    try expectRect(nodes[1], 0, 0, 50, 10);
    try expectRect(nodes[2], 50, 0, 250, 10);
}

test "growing boxes shrink to their minimum when the content does not fit" {
    var nodes = [_]Node{
        .{ .direction = .row },
        .{ .size = .{ .{ .grow = .{ .min = 80 } }, .fill }, .content = .{ 200, 0 } },
        .{ .size = .{ .{ .grow = .{ .min = 10 } }, .fill }, .content = .{ 200, 0 } },
    };
    link(&nodes, &.{ 0, 0, 0 });
    layout.solve(&nodes, .{ 200, 10 });
    // 400 wanted in 200: each gives 100, the first then stops at 80 only if it had to give more.
    try expectRect(nodes[1], 0, 0, 100, 10);
    try expectRect(nodes[2], 100, 0, 100, 10);
    layout.solve(&nodes, .{ 120, 10 });
    try expectRect(nodes[1], 0, 0, 80, 10);
    try expectRect(nodes[2], 80, 0, 40, 10);
}

test "children are aligned in the space they leave; a scrolled box moves them back" {
    var nodes = [_]Node{
        .{ .direction = .column },
        .{ .size = .{ .px(100), .px(100) }, .alignment = .{ .center, .end } },
        .{ .content = .{ 20, 10 } },
        .{ .size = .{ .px(100), .px(100) }, .direction = .column, .offset = .{ .x = 5, .y = 30 } },
        .{ .content = .{ 20, 10 } },
    };
    link(&nodes, &.{ 0, 0, 1, 0, 3 });
    layout.solve(&nodes, .{ 500, 500 });
    try expectRect(nodes[2], 40, 90, 20, 10);
    try expectRect(nodes[3], 0, 100, 100, 100);
    try expectRect(nodes[4], -5, 70, 20, 10);
}

test "lengths that are not numbers become harmless" {
    const nan = std.math.nan(f32);
    const inf = std.math.inf(f32);
    var nodes = [_]Node{
        .{ .direction = .row },
        .{ .size = .{ .px(nan), .{ .grow = .{ .weight = nan, .min = -inf, .max = nan } } }, .gap = inf, .padding = .all(-3), .offset = .{ .x = nan, .y = inf } },
        .{ .content = .{ inf, nan }, .size = .{ .{ .fit = .{ .min = inf, .max = -1 } }, .flex(inf) } },
        .{ .size = .{ .flex(-1), .fill } },
    };
    link(&nodes, &.{ 0, 0, 1, 0 });
    layout.solve(&nodes, .{ 300, 200 });
    for (nodes) |n| {
        inline for (.{ n.rect.x, n.rect.y, n.rect.w, n.rect.h }) |v| try std.testing.expect(std.math.isFinite(v));
        try std.testing.expect(n.rect.w >= 0 and n.rect.h >= 0);
    }
}

/// As `link`, but a floating node only knows its parent: it is none of its children.
fn linkFloats(nodes: []Node, parents: []const u32) void {
    for (parents, 0..) |p, i| {
        if (i == 0) continue;
        nodes[i].parent = p;
        if (nodes[i].float != null) continue;
        const parent = &nodes[p];
        if (parent.last == none) parent.first = @intCast(i) else nodes[parent.last].next = @intCast(i);
        parent.last = @intCast(i);
    }
    for (nodes) |*n| n.sanitize();
}

test "a floating box takes no room in its parent and hangs under it" {
    var nodes = [_]Node{
        .{},
        .{ .size = .{ .px(100), .px(30) }, .direction = .column },
        .{ .size = .{ .px(150), .px(80) }, .float = .{ .offset = .{ .y = 4 } } },
        .{ .size = .{ .px(100), .px(30) } },
    };
    linkFloats(&nodes, &.{ 0, 0, 1, 0 });
    nodes[0].direction = .column;
    layout.solve(&nodes, .{ 400, 300 });
    try expectRect(nodes[1], 0, 0, 100, 30);
    // The parent fits only what flows in it; the box after it follows straight on.
    try expectRect(nodes[3], 0, 30, 100, 30);
    try expectRect(nodes[2], 0, 34, 150, 80);
}

test "a floating box turns to the anchor's other side when it has more room, then stays inside" {
    var nodes = [_]Node{
        .{},
        .{ .size = .{ .px(150), .px(80) }, .float = .{ .anchor = .{ .rect = .{ .x = 300, .y = 250, .w = 60, .h = 20 } }, .offset = .{ .y = 4 } } },
        .{ .size = .{ .px(150), .px(80) }, .float = .{ .anchor = .{ .point = .{ .x = 390, .y = 10 } }, .at = .{ .start, .start } } },
        .{ .size = .{ .px(500), .px(40) }, .float = .{ .anchor = .{ .point = .{ .x = 50, .y = 50 } } } },
    };
    linkFloats(&nodes, &.{ 0, 0, 0, 0 });
    layout.solve(&nodes, .{ 400, 300 });
    // Below would leave the window: above, 4 above the anchor; across, its right edge on
    // the anchor's.
    try expectRect(nodes[1], 360 - 150, 250 - 4 - 80, 150, 80);
    // At a point near the right edge: to the point's left.
    try expectRect(nodes[2], 390 - 150, 10, 150, 80);
    // Wider than the window: at its left edge.
    try expectRect(nodes[3], 0, 50, 500, 40);
}

test "a growing floating box fills the window; its children are laid out in it" {
    var nodes = [_]Node{
        .{},
        .{ .size = .{ .px(50), .px(50) } },
        .{ .size = .{ .fill, .fill }, .direction = .column, .padding = .all(10), .float = .{ .anchor = .window, .at = .{ .start, .start } } },
        .{ .size = .{ .fill, .px(20) } },
    };
    linkFloats(&nodes, &.{ 0, 1, 1, 2 });
    layout.solve(&nodes, .{ 400, 300 });
    try expectRect(nodes[2], 0, 0, 400, 300);
    try expectRect(nodes[3], 10, 10, 380, 20);
}

test "a float's numbers are sanitised" {
    var nodes = [_]Node{
        .{},
        .{ .size = .{ .px(10), .px(10) }, .float = .{ .anchor = .{ .rect = .{ .x = std.math.nan(f32), .y = std.math.inf(f32), .w = -5, .h = std.math.nan(f32) } }, .offset = .{ .x = std.math.inf(f32) } } },
    };
    linkFloats(&nodes, &.{ 0, 0 });
    layout.solve(&nodes, .{ 100, 100 });
    try std.testing.expect(std.math.isFinite(nodes[1].rect.x) and std.math.isFinite(nodes[1].rect.y));
    try std.testing.expect(nodes[1].rect.x >= 0 and nodes[1].rect.x <= 90);
}
