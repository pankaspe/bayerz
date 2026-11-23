//! How a picture must be turned to stand upright: the eight values of the EXIF and DNG
//! `Orientation` tag. A camera records the sensor's rows as they are and notes here how it was
//! held; applying it is what makes a portrait stand.

const std = @import("std");

pub const Orientation = enum(u8) {
    /// Upright as recorded.
    normal = 1,
    /// Mirrored left to right.
    mirror_horizontal = 2,
    /// Turned half a circle.
    rotate_180 = 3,
    /// Mirrored top to bottom.
    mirror_vertical = 4,
    /// Mirrored along the diagonal from the top-left corner.
    transpose = 5,
    /// Turned a quarter circle clockwise to stand upright.
    rotate_90_cw = 6,
    /// Mirrored along the diagonal from the top-right corner.
    transverse = 7,
    /// Turned three quarters of a circle clockwise (a quarter counter-clockwise).
    rotate_270_cw = 8,

    /// The orientation a tag value names; null for anything outside 1 to 8.
    pub fn fromTag(v: u64) ?Orientation {
        return std.enums.fromInt(Orientation, std.math.cast(u8, v) orelse return null);
    }

    /// Whether width and height trade places.
    pub fn swapsAxes(o: Orientation) bool {
        return @backingInt(o) >= 5;
    }

    /// The size of the upright picture made from one of `width` × `height`.
    pub fn size(o: Orientation, width: u32, height: u32) [2]u32 {
        return if (o.swapsAxes()) .{ height, width } else .{ width, height };
    }

    /// Which pixel of a `width` × `height` picture lands at (`x`, `y`) of the upright one: the
    /// inverse of `map`.
    pub fn unmap(o: Orientation, x: u32, y: u32, width: u32, height: u32) [2]u32 {
        return switch (o) {
            .normal => .{ x, y },
            .mirror_horizontal => .{ width - 1 - x, y },
            .rotate_180 => .{ width - 1 - x, height - 1 - y },
            .mirror_vertical => .{ x, height - 1 - y },
            .transpose => .{ y, x },
            .rotate_90_cw => .{ y, height - 1 - x },
            .transverse => .{ width - 1 - y, height - 1 - x },
            .rotate_270_cw => .{ width - 1 - y, x },
        };
    }

    /// Where the pixel (`x`, `y`) of a `width` × `height` picture lands in the upright one.
    pub fn map(o: Orientation, x: u32, y: u32, width: u32, height: u32) [2]u32 {
        return switch (o) {
            .normal => .{ x, y },
            .mirror_horizontal => .{ width - 1 - x, y },
            .rotate_180 => .{ width - 1 - x, height - 1 - y },
            .mirror_vertical => .{ x, height - 1 - y },
            .transpose => .{ y, x },
            .rotate_90_cw => .{ height - 1 - y, x },
            .transverse => .{ height - 1 - y, width - 1 - x },
            .rotate_270_cw => .{ y, width - 1 - x },
        };
    }
};

const testing = std.testing;

/// The 3 × 2 picture "ABC / DEF" turned by `o`, as rows of letters joined by '/'.
fn turned(o: Orientation, out: []u8) []const u8 {
    const src = "ABCDEF";
    const dims = o.size(3, 2);
    var grid: [6]u8 = undefined;
    for (0..2) |y| for (0..3) |x| {
        const to = o.map(@intCast(x), @intCast(y), 3, 2);
        grid[to[1] * dims[0] + to[0]] = src[y * 3 + x];
    };
    var n: usize = 0;
    for (0..dims[1]) |y| {
        if (y != 0) {
            out[n] = '/';
            n += 1;
        }
        @memcpy(out[n..][0..dims[0]], grid[y * dims[0] ..][0..dims[0]]);
        n += dims[0];
    }
    return out[0..n];
}

test "unmap undoes map, for every orientation and shape" {
    for (std.enums.values(Orientation)) |o| {
        for ([_][2]u32{ .{ 1, 1 }, .{ 3, 2 }, .{ 2, 5 }, .{ 7, 7 } }) |size| {
            for (0..size[1]) |y| for (0..size[0]) |x| {
                const to = o.map(@intCast(x), @intCast(y), size[0], size[1]);
                const back = o.unmap(to[0], to[1], size[0], size[1]);
                try testing.expectEqual([2]u32{ @intCast(x), @intCast(y) }, back);
            };
        }
    }
}

test "the eight orientations of a 3 x 2 picture" {
    var buf: [16]u8 = undefined;
    const want = [_][]const u8{ "ABC/DEF", "CBA/FED", "FED/CBA", "DEF/ABC", "AD/BE/CF", "DA/EB/FC", "FC/EB/DA", "CF/BE/AD" };
    for (want, 1..) |expected, tag| {
        try testing.expectEqualStrings(expected, turned(Orientation.fromTag(tag).?, &buf));
    }
}

test "tags, sizes, and every pixel lands once" {
    try testing.expectEqual(@as(?Orientation, null), Orientation.fromTag(0));
    try testing.expectEqual(@as(?Orientation, null), Orientation.fromTag(9));
    try testing.expectEqual(@as(?Orientation, null), Orientation.fromTag(257));
    try testing.expectEqual(Orientation.rotate_270_cw, Orientation.fromTag(8).?);
    try testing.expectEqual([2]u32{ 5, 7 }, Orientation.rotate_90_cw.size(7, 5));
    try testing.expectEqual([2]u32{ 7, 5 }, Orientation.mirror_vertical.size(7, 5));
    for (std.enums.values(Orientation)) |o| {
        const dims = o.size(7, 5);
        var seen: [35]bool = @splat(false);
        for (0..5) |y| for (0..7) |x| {
            const to = o.map(@intCast(x), @intCast(y), 7, 5);
            try testing.expect(to[0] < dims[0] and to[1] < dims[1]);
            const i = to[1] * dims[0] + to[0];
            try testing.expect(!seen[i]);
            seen[i] = true;
        };
    }
}
