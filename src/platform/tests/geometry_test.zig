const std = @import("std");
const platform = @import("../root.zig");
const testing = std.testing;
const Geometry = platform.Geometry;
const Scale = platform.Scale;

test "an integer scale doubles the physical size exactly" {
    const g = try Geometry.fromLogical(800, 600, .integer(2));
    try testing.expectEqual(platform.PhysicalSize{ .w = 1600, .h = 1200 }, g.physical);
    try testing.expectEqual(platform.Size{ .w = 800, .h = 600 }, g.logical());
}

test "a fractional scale rounds the buffer half away from zero" {
    // 1.25: 101 × 1.25 = 126.25 → 126; 102 × 1.25 = 127.5 → 128.
    const s: Scale = .{ .per120 = 150 };
    try testing.expectEqual(@as(u64, 126), s.toPhysical(101));
    try testing.expectEqual(@as(u64, 128), s.toPhysical(102));
    // Windows at 144 DPI is 1.5, exact in 120ths.
    const g = try Geometry.fromPhysical(1920, 1080, .{ .per120 = 144 * 120 / 96 });
    try testing.expectEqual(platform.Size{ .w = 1280, .h = 720 }, g.logical());
}

test "points convert both ways" {
    const s: Scale = .{ .per120 = 180 };
    const p = s.pointToPhysical(.{ .x = 10, .y = -4 });
    try testing.expectEqual(platform.Point{ .x = 15, .y = -6 }, p);
    try testing.expectEqual(platform.Point{ .x = 10, .y = -4 }, s.pointToLogical(p));
}

test "sizes and scales outside the limits are refused" {
    try testing.expectError(error.InvalidGeometry, Geometry.fromPhysical(0, 10, .one));
    try testing.expectError(error.InvalidGeometry, Geometry.fromPhysical(10, 0, .one));
    try testing.expectError(error.InvalidGeometry, Geometry.fromPhysical(platform.geometry.max_side + 1, 10, .one));
    try testing.expectError(error.InvalidGeometry, Geometry.fromLogical(10_000, 10, .integer(2)));
    try testing.expectError(error.InvalidGeometry, Geometry.fromLogical(10, 10, .{ .per120 = 0 }));
    try testing.expectError(error.InvalidGeometry, Geometry.fromLogical(10, 10, .{ .per120 = Scale.max + 1 }));
    try testing.expectError(error.InvalidGeometry, Geometry.fromLogical(10, 10, .integer(std.math.maxInt(u32))));
    _ = try Geometry.fromPhysical(platform.geometry.max_side, platform.geometry.max_side, .{ .per120 = Scale.min });
    // The largest logical size the largest scale allows.
    _ = try Geometry.fromLogical(platform.geometry.max_side / 8, 1, .integer(8));
    try testing.expectError(error.InvalidGeometry, Geometry.fromLogical(std.math.maxInt(u32), 1, .integer(8)));
}
