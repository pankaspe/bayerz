const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const fringe = @import("../fringe.zig");

const gpa = testing.allocator;

const sky: core.Pixel = .{ 0.9, 0.9, 0.9, 1 };
const branch: core.Pixel = .{ 0.02, 0.02, 0.02, 1 };
const purple: core.Pixel = .{ 0.2, 0.08, 0.3, 1 };
const blue: core.Pixel = .{ 0.25, 0.4, 0.7, 1 };

/// A bright picture with a dark vertical branch at columns 20 to 23, and on its left edge
/// (column 19) a rim of `rim`.
fn picture(rim: core.Pixel) !core.Image {
    const img = try core.Image.init(gpa, 48, 24);
    for (img.pixels, 0..) |*p, i| {
        const x = i % 48;
        p.* = if (x >= 20 and x < 24) branch else if (x == 19) rim else sky;
    }
    return img;
}

fn chroma(p: core.Pixel) f32 {
    const y = 0.25 * p[0] + 0.5 * p[1] + 0.25 * p[2];
    return @max(@abs(p[0] - y), @abs(p[1] - y), @abs(p[2] - y));
}

test "a purple rim on a dark edge is greyed, its luminance kept" {
    for ([_]fringe.Level{ .low, .high }) |level| {
        var img = try picture(purple);
        defer img.deinit(gpa);
        try fringe.apply(gpa, testing.io, img, level, false);
        const p = img.pixels[10 * 48 + 19];
        try testing.expect(chroma(p) < 0.3 * chroma(purple));
        const y = 0.25 * purple[0] + 0.5 * purple[1] + 0.25 * purple[2];
        try testing.expectApproxEqAbs(y, 0.25 * p[0] + 0.5 * p[1] + 0.25 * p[2], 1e-5);
        // The rest is untouched: grey has no fringe colour.
        try testing.expectEqual(sky, img.pixels[10 * 48 + 2]);
        try testing.expectEqual(branch, img.pixels[10 * 48 + 21]);
    }
}

test "purple away from edges and blue on an edge are kept; off does nothing" {
    {
        var img = try core.Image.init(gpa, 32, 32);
        defer img.deinit(gpa);
        @memset(img.pixels, purple);
        try fringe.apply(gpa, testing.io, img, .high, false);
        for (img.pixels) |p| try testing.expectEqual(purple, p);
    }
    {
        var img = try picture(blue);
        defer img.deinit(gpa);
        try fringe.apply(gpa, testing.io, img, .low, false);
        try testing.expectEqual(blue, img.pixels[10 * 48 + 19]);
    }
    {
        var img = try picture(purple);
        defer img.deinit(gpa);
        try fringe.apply(gpa, testing.io, img, .off, false);
        try testing.expectEqual(purple, img.pixels[10 * 48 + 19]);
    }
    try testing.expectEqual(@as(?fringe.Push, null), fringe.Push.init(.low, 2, 40, false));
}

test "for superpixels the neighbourhood is narrower" {
    const full = fringe.Push.init(.high, 100, 100, false).?;
    const half = fringe.Push.init(.high, 100, 100, true).?;
    try testing.expect(half.radius < full.radius and half.radius >= 1);
    try testing.expect(full.radius <= fringe.reach);
}

test "fringes end cleanly when allocations fail" {
    var img = try picture(purple);
    defer img.deinit(gpa);
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator, im: core.Image) !void {
            try fringe.apply(a, testing.io, im, .low, false);
        }
    }.run, .{img});
}

test "the least contrast that counts is over a stop, and any width of neighbourhood reads alike" {
    // `pixel` stops at a stop of contrast without reading it out.
    for ([_]fringe.Level{ .low, .high }) |level| try testing.expect(fringe.Push.init(level, 9, 9, false).?.edge_from > 1);
    // A dark dot anywhere in the neighbourhood of a purple pixel greys it; just outside, no.
    for ([_]bool{ false, true }) |half| for ([_]fringe.Level{ .low, .high }) |level| {
        const r: i32 = @intCast(fringe.Push.init(level, 31, 31, half).?.radius);
        var dy: i32 = -r - 1;
        while (dy <= r + 1) : (dy += 1) {
            var dx: i32 = -r - 1;
            while (dx <= r + 1) : (dx += 1) {
                if (dx == 0 and dy == 0) continue;
                var img = try core.Image.init(gpa, 31, 31);
                defer img.deinit(gpa);
                @memset(img.pixels, purple);
                img.pixels[@intCast((15 + dy) * 31 + 15 + dx)] = .{ 0.001, 0.001, 0.001, 1 };
                try fringe.apply(gpa, testing.io, img, level, half);
                const inside = @abs(dx) <= r and @abs(dy) <= r;
                try testing.expectEqual(inside, chroma(img.pixels[15 * 31 + 15]) < 0.9 * chroma(purple));
            }
        }
    };
}
