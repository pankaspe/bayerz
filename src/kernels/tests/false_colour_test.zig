const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const false_colour = @import("../false_colour.zig");

fn filled(gpa: std.mem.Allocator, w: u32, h: u32, v: core.Pixel) !core.Image {
    const img = try core.Image.init(gpa, w, h);
    @memset(img.pixels, v);
    return img;
}

test "the median of nine is right for every order of nine values" {
    // Every permutation of 0..8 would be 362 880 orders: a spread of them is enough.
    var prng = std.Random.DefaultPrng.init(7);
    var v: [9]f32 = undefined;
    for (0..20_000) |_| {
        for (&v, 0..) |*x, i| x.* = @floatFromInt(i);
        prng.random().shuffle(f32, &v);
        var w = v;
        try testing.expectEqual(@as(f32, 4), false_colour.median9(&w));
    }
    // Ties.
    var t = [9]f32{ 1, 1, 1, 1, 0, 0, 0, 0, 5 };
    try testing.expectEqual(@as(f32, 1), false_colour.median9(&t));
}

test "a lone coloured dot goes, its green stays, the rest is untouched" {
    const gpa = testing.allocator;
    const grey: core.Pixel = .{ 0.3, 0.3, 0.3, 1 };
    var img = try filled(gpa, 32, 24, grey);
    defer img.deinit(gpa);
    img.pixels[10 * 32 + 12] = .{ 0.6, 0.35, 0.1, 1 };
    img.pixels[0] = .{ 0.1, 0.3, 0.7, 1 }; // in the corner: its neighbours mirrored
    try false_colour.apply(gpa, testing.io, img, .low);
    for (img.pixels, 0..) |p, i| {
        const g: f32 = if (i == 10 * 32 + 12) 0.35 else 0.3;
        try testing.expectApproxEqAbs(g, p[0], 1e-6);
        try testing.expectApproxEqAbs(g, p[1], 1e-6);
        try testing.expectApproxEqAbs(g, p[2], 1e-6);
        try testing.expectEqual(@as(f32, 1), p[3]);
    }
}

test "colour regions and the edge between them are kept" {
    const gpa = testing.allocator;
    const w = 40;
    const h = 30;
    var img = try core.Image.init(gpa, w, h);
    defer img.deinit(gpa);
    for ([_]false_colour.Level{ .low, .high }) |level| {
        for (0..h) |y| for (0..w) |x| {
            // A red half and a blue half, a brightness ramp along the edge: real colour.
            const l: f32 = 0.1 + 0.01 * @as(f32, @floatFromInt(y));
            img.pixels[y * w + x] = if (x < 17) .{ 2 * l, l, 0.5 * l, 1 } else .{ 0.4 * l, l, 1.8 * l, 1 };
        };
        const before = try gpa.dupe(core.Pixel, img.pixels);
        defer gpa.free(before);
        try false_colour.apply(gpa, testing.io, img, level);
        // Inside a region nothing moves; by the edge (a column a pass) a colour may take a
        // neighbour row's, one step of the ramp (0.01) a pass at most.
        const passes = level.passes();
        const step = 0.01 * @as(f32, @floatFromInt(passes)) + 1e-4;
        for (img.pixels, before, 0..) |a, b, i| {
            const x = i % w;
            const tolerance: f32 = if (x + passes >= 17 and x < 17 + passes) step else 1e-5;
            inline for (0..3) |c| try testing.expectApproxEqAbs(b[c], a[c], tolerance);
        }
    }
}

test "off changes nothing" {
    const gpa = testing.allocator;
    var img = try filled(gpa, 8, 8, .{ 0.2, 0.3, 0.4, 1 });
    defer img.deinit(gpa);
    img.pixels[9] = .{ 0.9, 0.1, 0.9, 1 };
    try false_colour.apply(gpa, testing.io, img, .off);
    try testing.expectEqual(core.Pixel{ 0.9, 0.1, 0.9, 1 }, img.pixels[9]);
}

test "out of memory leaves no leak" {
    const S = struct {
        fn run(gpa: std.mem.Allocator) !void {
            var img = try filled(gpa, 16, 16, .{ 0.2, 0.3, 0.4, 1 });
            defer img.deinit(gpa);
            try false_colour.apply(gpa, testing.io, img, .high);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, S.run, .{});
}
