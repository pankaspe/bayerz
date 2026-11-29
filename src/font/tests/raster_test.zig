const std = @import("std");
const testing = std.testing;
const Font = @import("../Font.zig");
const raster = @import("../raster.zig");

fn outlineOf(contours: []const []const Font.Point) !Font.Outline {
    var o: Font.Outline = .{};
    errdefer o.deinit(testing.allocator);
    for (contours) |c| {
        try o.points.appendSlice(testing.allocator, c);
        try o.ends.append(testing.allocator, @intCast(o.points.items.len));
    }
    return o;
}

fn rect(x0: f32, y0: f32, x1: f32, y1: f32, clockwise: bool) [4]Font.Point {
    const a: Font.Point = .{ .x = x0, .y = y0, .on = true };
    const b: Font.Point = .{ .x = x0, .y = y1, .on = true };
    const c: Font.Point = .{ .x = x1, .y = y1, .on = true };
    const d: Font.Point = .{ .x = x1, .y = y0, .on = true };
    return if (clockwise) .{ a, b, c, d } else .{ a, d, c, b };
}

fn total(b: raster.Bitmap) f64 {
    var sum: f64 = 0;
    for (b.pixels) |p| sum += @as(f64, @floatFromInt(p)) / 255;
    return sum;
}

test "raster: a square on the pixel grid covers whole pixels" {
    const sq = rect(0, 0, 1000, 1000, true);
    var o = try outlineOf(&.{&sq});
    defer o.deinit(testing.allocator);
    var r: raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    const b = try r.render(testing.allocator, o.contours(), 0.01, 0);
    try testing.expectEqual(10, b.width);
    try testing.expectEqual(10, b.height);
    try testing.expectEqual(0, b.left);
    try testing.expectEqual(-10, b.top);
    for (b.pixels) |p| try testing.expectEqual(255, p);
    const box = try raster.measure(o.contours(), 0.01, 0);
    try testing.expectEqual(raster.Box{ .left = 0, .top = -10, .width = 10, .height = 10 }, box);
}

test "raster: edges halfway through pixels cover half of them" {
    const sq = rect(0, 50, 1000, 1050, false);
    var o = try outlineOf(&.{&sq});
    defer o.deinit(testing.allocator);
    var r: raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    const b = try r.render(testing.allocator, o.contours(), 0.01, 0.5);
    try testing.expectEqual(11, b.width);
    try testing.expectEqual(11, b.height);
    try testing.expectEqual(-11, b.top);
    for (0..11) |y| for (0..11) |x| {
        const edge_x = x == 0 or x == 10;
        const edge_y = y == 0 or y == 10;
        const want: u8 = if (edge_x and edge_y) 64 else if (edge_x or edge_y) 128 else 255;
        try testing.expectEqual(want, b.pixels[y * 11 + x]);
    };
}

test "raster: coverage adds up to the area" {
    var r: raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    // A triangle with a slanted edge across many pixels.
    {
        var o = try outlineOf(&.{&.{
            .{ .x = 0, .y = 0, .on = true }, .{ .x = 0, .y = 1000, .on = true }, .{ .x = 1000, .y = 0, .on = true },
        }});
        defer o.deinit(testing.allocator);
        const s: f32 = 0.0137;
        const b = try r.render(testing.allocator, o.contours(), s, 0.3);
        const want = 0.5 * 13.7 * 13.7;
        try testing.expectApproxEqAbs(want, total(b), 0.3);
    }
    // A contour of control points only (the corners of a square): four parabolic arcs
    // through the sides' midpoints, area 10/3 R².
    {
        var o = try outlineOf(&.{&.{
            .{ .x = -500, .y = -500, .on = false }, .{ .x = -500, .y = 500, .on = false },
            .{ .x = 500, .y = 500, .on = false },   .{ .x = 500, .y = -500, .on = false },
        }});
        defer o.deinit(testing.allocator);
        const b = try r.render(testing.allocator, o.contours(), 0.02, 0);
        try testing.expectEqual(20, b.width); // the curves stay inside the control square
        // The lines cut inside the curves: a little short, never over.
        const want = 10.0 / 3.0 * 100.0;
        try testing.expect(total(b) < want);
        try testing.expectApproxEqRel(want, total(b), 0.01);
    }
}

test "raster: winding: a hole, and an overlap counted once" {
    var r: raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    const outer = rect(0, 0, 1000, 1000, true);
    const inner_hole = rect(300, 300, 700, 700, false);
    const inner_same = rect(300, 300, 700, 700, true);
    {
        var o = try outlineOf(&.{ &outer, &inner_hole });
        defer o.deinit(testing.allocator);
        const b = try r.render(testing.allocator, o.contours(), 0.01, 0);
        try testing.expectEqual(0, b.pixels[5 * 10 + 5]);
        try testing.expectEqual(255, b.pixels[1 * 10 + 1]);
        try testing.expectApproxEqAbs(100 - 16, total(b), 1e-3);
    }
    {
        var o = try outlineOf(&.{ &outer, &inner_same });
        defer o.deinit(testing.allocator);
        const b = try r.render(testing.allocator, o.contours(), 0.01, 0);
        try testing.expectApproxEqAbs(100, total(b), 1e-3);
    }
}

test "raster: subpixel offsets move the ink by as much" {
    var r: raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    const bar = rect(0, 0, 100, 1000, true);
    var o = try outlineOf(&.{&bar});
    defer o.deinit(testing.allocator);
    for ([_]f32{ 0, 0.25, 0.5, 0.75 }) |dx| {
        const b = try r.render(testing.allocator, o.contours(), 0.01, dx);
        var mass: f64 = 0;
        var moment: f64 = 0;
        for (0..b.height) |y| for (0..b.width) |x| {
            const v: f64 = @floatFromInt(b.pixels[y * b.width + x]);
            mass += v;
            moment += v * (@as(f64, @floatFromInt(x)) + 0.5 + @as(f64, @floatFromInt(b.left)));
        };
        try testing.expectApproxEqAbs(0.5 + dx, moment / mass, 0.01);
    }
}

test "raster: nothing to draw, and limits" {
    var r: raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    const empty: Font.Outline = .{};
    const b = try r.render(testing.allocator, empty.contours(), 1, 0);
    try testing.expectEqual(0, b.width);
    try testing.expectEqual(0, b.pixels.len);

    // One point, a line there and back, a contour with no points: drawn, no ink.
    var o = try outlineOf(&.{
        &.{.{ .x = 10, .y = 10, .on = true }},
        &.{ .{ .x = 0, .y = 0, .on = true }, .{ .x = 500, .y = 900, .on = true } },
        &.{},
        &.{ .{ .x = 0, .y = 0, .on = false }, .{ .x = 900, .y = 100, .on = false } },
    });
    defer o.deinit(testing.allocator);
    const z = try r.render(testing.allocator, o.contours(), 0.01, 0);
    try testing.expectApproxEqAbs(0, total(z), 1e-2);

    for ([_][2]f32{ .{ 0, 0 }, .{ -1, 0 }, .{ std.math.nan(f32), 0 }, .{ 1000, 0 }, .{ 1, 1 }, .{ 1, -0.1 }, .{ 1, std.math.nan(f32) } }) |c| {
        try testing.expectError(error.TooLarge, r.render(testing.allocator, o.contours(), c[0], c[1]));
    }
    const huge = rect(-30000, -30000, 30000, 30000, true);
    var h = try outlineOf(&.{&huge});
    defer h.deinit(testing.allocator);
    try testing.expectError(error.TooLarge, r.render(testing.allocator, h.contours(), 1, 0));
    try testing.expectError(error.TooLarge, raster.measure(h.contours(), 1, 0));
    var bad = try outlineOf(&.{&.{ .{ .x = std.math.inf(f32), .y = 0, .on = true }, .{ .x = 0, .y = 1, .on = true } }});
    defer bad.deinit(testing.allocator);
    try testing.expectError(error.TooLarge, r.render(testing.allocator, bad.contours(), 1, 0));
}
