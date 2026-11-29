const std = @import("std");
const testing = std.testing;
const window = @import("../window.zig");

test "corner coverage: none at the corner's tip, all along the inner edges, about the arc's area" {
    const r: u32 = 8;
    try testing.expectEqual(@as(u32, 0), window.coverage(0, 0, r));
    for (0..r) |i| {
        try testing.expectEqual(@as(u32, 255), window.coverage(r - 1, @intCast(i), r));
    }
    // Inside the circle near the centre, fully covered.
    try testing.expectEqual(@as(u32, 255), window.coverage(r - 1, r - 1, r));
    // The uncovered area of the square is r² (1 − π/4).
    var sum: f64 = 0;
    for (0..r) |y| for (0..r) |x| {
        sum += @floatFromInt(255 - window.coverage(@intCast(x), @intCast(y), r));
    };
    const want = @as(f64, @floatFromInt(r * r)) * (1 - std.math.pi / 4.0) * 255;
    try testing.expectApproxEqRel(want, sum, 0.06);
}

test "corner coverage is symmetric about the diagonal" {
    for (1..12) |r| for (0..r) |y| for (0..r) |x| {
        try testing.expectEqual(window.coverage(@intCast(x), @intCast(y), @intCast(r)), window.coverage(@intCast(y), @intCast(x), @intCast(r)));
    };
}

test "mix: full coverage keeps the content, none the pixel under, half of each channel" {
    try testing.expectEqual(@as(u32, 0xff204060), window.mix(0xff204060, 0x40000000, 255));
    try testing.expectEqual(@as(u32, 0x40000000), window.mix(0xff204060, 0x40000000, 0));
    try testing.expectEqual(@as(u32, 0xa0102030), window.mix(0xff204060, 0x40000000, 128));
}

test "round: only the four corner squares change, mirrored" {
    const w = 20;
    const h = 12;
    const stride = 24;
    const offset = 2 * stride + 2;
    var out: [stride * 16]u32 = @splat(0xff808080);
    var under: [stride * 16]u32 = @splat(0x30000000);
    out[0] = 0x12345678;
    window.round(&out, &under, .{ .offset = offset, .stride = stride, .width = w, .height = h, .radius = 4 });
    try testing.expectEqual(@as(u32, 0x12345678), out[0]);
    const at = struct {
        fn f(o: []const u32, x: usize, y: usize) u32 {
            return o[offset + y * stride + x];
        }
    }.f;
    try testing.expectEqual(@as(u32, 0x30000000), at(&out, 0, 0));
    try testing.expectEqual(at(&out, 0, 0), at(&out, w - 1, 0));
    try testing.expectEqual(at(&out, 0, 0), at(&out, 0, h - 1));
    try testing.expectEqual(at(&out, 0, 0), at(&out, w - 1, h - 1));
    try testing.expectEqual(at(&out, 1, 0), at(&out, w - 2, h - 1));
    try testing.expectEqual(@as(u32, 0xff808080), at(&out, 4, 0));
    try testing.expectEqual(@as(u32, 0xff808080), at(&out, 10, 6));
    // A radius larger than half the content is cut to it; zero leaves all.
    try testing.expectEqual(@as(u32, 6), window.radiusFor(100, 20, 12));
    var same: [stride * 16]u32 = @splat(0xff808080);
    window.round(&same, &under, .{ .offset = offset, .stride = stride, .width = w, .height = h, .radius = 0 });
    try testing.expectEqual(@as(u32, 0xff808080), same[offset]);
}
