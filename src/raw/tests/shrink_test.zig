const std = @import("std");
const testing = std.testing;
const shrink = @import("../shrink.zig");

test "averaged by whole pixels, the last ones over what there is" {
    const gpa = testing.allocator;
    // 5 × 3 made at least 2: two to one.
    var s: shrink.Shrink(u8) = try .init(gpa, 5, 3, 2);
    for (0..3) |y| {
        for (s.line(), 0..) |*v, i| v.* = @intCast(10 * (i / 3) + 100 * y);
        s.push();
    }
    var p = s.finish(gpa);
    defer p.deinit(gpa);
    try testing.expectEqual(3, p.width);
    try testing.expectEqual(2, p.height);
    try testing.expectEqual(5, p.full_width);
    for ([_]u8{ 55, 75, 90, 205, 225, 240 }, 0..) |want, i| try testing.expectEqualSlices(u8, &@as([3]u8, @splat(want)), p.samples.bytes[i * 3 ..][0..3]);
}

test "whole when there is no box, or it is larger" {
    const gpa = testing.allocator;
    for ([_]u32{ 0, 4, 100 }) |box| {
        var s: shrink.Shrink(u16) = try .init(gpa, 4, 1, box);
        @memset(s.line(), 65535);
        s.push();
        var p = s.finish(gpa);
        defer p.deinit(gpa);
        try testing.expectEqual(4, p.width);
        try testing.expectEqual(65535, p.samples.words[11]);
    }
}

test "sizes refused before anything is allocated" {
    const none = testing.failing_allocator;
    try testing.expectError(error.InvalidData, shrink.Shrink(u8).init(none, 0, 5, 0));
    try testing.expectError(error.Unsupported, shrink.Shrink(u8).init(none, 1 << 20, 1 << 20, 0));
}

test "what is see-through is laid on white" {
    var out: [3]u8 = undefined;
    shrink.toRgb(u8, &.{ 100, 0, 200, 128 }, 4, .rgb_alpha, false, &out);
    try testing.expectEqualSlices(u8, &.{ 177, 127, 227 }, &out);
    // Already less by it, and more than it could be.
    shrink.toRgb(u8, &.{ 50, 0, 255, 128 }, 4, .rgb_alpha, true, &out);
    try testing.expectEqualSlices(u8, &.{ 177, 127, 255 }, &out);
    shrink.toRgb(u8, &.{ 7, 0 }, 2, .grey_alpha, false, &out);
    try testing.expectEqualSlices(u8, &.{ 255, 255, 255 }, &out);
}
