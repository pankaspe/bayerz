const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const icons = @import("../icons.zig");

test "sun and moon: closed contours inside their box" {
    for ([_]*const font.Font.Shape{ &icons.sun, &icons.moon }) |sh| {
        try testing.expect(sh.contours.ends.len > 0);
        try testing.expectEqual(sh.contours.points.len, sh.contours.ends[sh.contours.ends.len - 1]);
        for (sh.contours.points) |p| {
            try testing.expect(p.x >= -0.01 and p.x <= icons.icon_px + 0.01);
            try testing.expect(p.y >= -0.01 and p.y <= icons.icon_px + 0.01);
        }
    }
    try testing.expectEqual(@as(usize, 9), icons.sun.contours.ends.len);
    try testing.expectEqual(@as(usize, 1), icons.moon.contours.ends.len);
}

/// Coverage of the pixel whose corner nearest the shape's origin is (`fx`, `fy`), in the
/// shape's units (y up).
fn cover(bm: font.raster.Bitmap, fx: i32, fy: i32) u8 {
    const col = fx - bm.left;
    const row = -fy - 1 - bm.top;
    if (col < 0 or row < 0 or col >= bm.width or row >= bm.height) return 0;
    return bm.pixels[@as(usize, @intCast(row)) * bm.width + @as(usize, @intCast(col))];
}

test "sun and moon at their size: the sun's disc and upright rays solid with a gap between; the moon bitten at the upper right" {
    var r: font.raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    const sun = try r.render(testing.allocator, icons.sun.contours, 1, 0);
    try testing.expectEqual(@as(u8, 255), cover(sun, 6, 6));
    try testing.expectEqual(@as(u8, 0), cover(sun, 10, 6));
    for ([_][2]i32{ .{ 11, 6 }, .{ 13, 7 }, .{ 0, 6 }, .{ 6, 13 }, .{ 7, 0 } }) |p| try testing.expectEqual(@as(u8, 255), cover(sun, p[0], p[1]));
    const moon = try r.render(testing.allocator, icons.moon.contours, 1, 0);
    try testing.expectEqual(@as(u8, 255), cover(moon, 3, 3));
    try testing.expectEqual(@as(u8, 0), cover(moon, 9, 9));
    try testing.expectEqual(@as(u8, 0), cover(moon, 0, 13));
}
