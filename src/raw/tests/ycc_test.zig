//! Tests of the small raws' pixels.

const std = @import("std");
const testing = std.testing;
const ycc = @import("../ycc.zig");

/// Brightness and colours as they are.
const Same = struct {
    pub fn rgb(_: Same, y: u16, b: u16, r: u16) [3]u16 {
        return .{ y, b, r };
    }
};

test "colours shared by two: the first's, then the mean with the next" {
    var px: [6 * 2 * 3]u16 = @splat(0);
    const p: ycc.Picture = .{ .width = 6, .height = 2, .sampling = .half, .pixels = &px };
    p.put(&.{ 1, 2, 100, 200, 3, 4, 110, 180, 5, 6, 121, 150 }, 0, 0);
    p.put(&.{ 7, 8, 10, 20 }, 2, 1);
    // Two units, one of them past the edge; then a line below the last.
    p.put(&.{ 9, 10, 30, 40, 1, 1, 1, 1 }, 4, 1);
    p.put(&.{ 1, 1, 1, 1 }, 0, 2);
    try p.finish(testing.io, Same{});
    try testing.expectEqualSlices(u16, &.{
        1, 100, 200, 2, 105, 190, 3, 110, 180, 4, 116, 165, 5, 121, 150, 6,  121, 150,
        0, 0,   0,   0, 5,   10,  7, 10,  20,  8, 20,  30,  9, 30,  40,  10, 30,  40,
    }, &px);
}

test "colours shared by four" {
    var px: [4 * 4 * 3]u16 = @splat(0);
    const p: ycc.Picture = .{ .width = 4, .height = 4, .sampling = .quarter, .pixels = &px };
    p.put(&.{ 1, 2, 5, 6, 100, 10, 3, 4, 7, 8, 200, 20 }, 0, 0);
    p.put(&.{ 9, 10, 13, 14, 300, 30, 11, 12, 15, 16, 400, 40 }, 0, 2);
    try p.finish(testing.io, Same{});
    const blue = [4][4]u16{ .{ 100, 150, 200, 200 }, .{ 200, 250, 300, 300 }, .{ 300, 350, 400, 400 }, .{ 300, 350, 400, 400 } };
    for (0..4) |y| for (0..4) |x| {
        const b = blue[y][x];
        try testing.expectEqualSlices(u16, &.{ @intCast(y * 4 + x + 1), b, b / 10 }, px[(y * 4 + x) * 3 ..][0..3]);
    };
}
