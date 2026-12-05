const std = @import("std");
const testing = std.testing;
const ranges = @import("../ranges.zig");

test "a trapezoid's weight: none outside, full inside, ramps between; inverted flips it" {
    const p: [4]f32 = .{ 20, 40, 60, 80 };
    try testing.expectEqual(0, ranges.weight(p, 10, .lightness, false));
    try testing.expectApproxEqAbs(0.5, ranges.weight(p, 30, .lightness, false), 1e-6);
    try testing.expectEqual(1, ranges.weight(p, 50, .lightness, false));
    try testing.expectApproxEqAbs(0.25, ranges.weight(p, 75, .lightness, false), 1e-6);
    try testing.expectEqual(1, ranges.weight(p, 90, .lightness, true));
    // A hard edge (outer and inner together) is full at once.
    try testing.expectEqual(1, ranges.weight(.{ 0, 0, 100, 100 }, 0, .chroma, false));
}

test "a hue range across 0 degrees covers both ends" {
    const reds: [4]f32 = .{ 340, 350, 370, 380 };
    try testing.expectEqual(1, ranges.weight(reds, 5, .hue, false));
    try testing.expectEqual(1, ranges.weight(reds, 355, .hue, false));
    try testing.expectApproxEqAbs(0.5, ranges.weight(reds, 15, .hue, false), 1e-6);
    try testing.expectEqual(0, ranges.weight(reds, 180, .hue, false));
}

test "a handle stays between its neighbours; the middle moves all four within the scale" {
    const p: [4]f32 = .{ 20, 40, 60, 80 };
    try testing.expectEqual([4]f32{ 20, 60, 60, 80 }, ranges.dragged(p, 1, 50, .lightness));
    try testing.expectEqual([4]f32{ 0, 40, 60, 80 }, ranges.dragged(p, 0, -90, .lightness));
    try testing.expectEqual([4]f32{ 20, 40, 60, 100 }, ranges.dragged(p, 3, 90, .lightness));
    try testing.expectEqual([4]f32{ 40, 60, 80, 100 }, ranges.dragged(p, 4, 35, .lightness));
    try testing.expectEqual([4]f32{ 0, 20, 40, 60 }, ranges.dragged(p, 4, -35, .lightness));
}

test "a hue range dragged past 0 degrees wraps, its start in the first turn" {
    const blue: [4]f32 = .{ 10, 20, 40, 50 };
    // The four moved left by 30: start at -20, read as 340.
    try testing.expectEqual([4]f32{ 340, 350, 370, 380 }, ranges.dragged(blue, 4, -30, .hue));
    // And right again past 360.
    try testing.expectEqual([4]f32{ 10, 20, 40, 50 }, ranges.dragged(.{ 340, 350, 370, 380 }, 4, 30, .hue));
    // The start alone pulled back past 0: the range now crosses it, at most a turn wide.
    try testing.expectEqual([4]f32{ 350, 380, 400, 410 }, ranges.dragged(blue, 0, -20, .hue));
    try testing.expectEqual([4]f32{ 50, 380, 400, 410 }, ranges.dragged(blue, 0, -400, .hue));
}

test "the scales' colours: black to white, a hue circle, grey to colour" {
    try testing.expectEqual(@as(u32, 0xff000000), ranges.scaleColor(.lightness, 0));
    try testing.expectEqual(@as(u32, 0xffffffff), ranges.scaleColor(.lightness, 1));
    const g = ranges.scaleColor(.chroma, 0);
    try testing.expectEqual((g >> 16) & 0xff, g & 0xff);
    try testing.expectEqual(ranges.scaleColor(.hue, 0), ranges.scaleColor(.hue, 1));
}
