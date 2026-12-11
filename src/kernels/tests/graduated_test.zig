const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const gd = @import("../graduated.zig");
const mask = @import("../mask.zig");

const gpa = testing.allocator;

fn flat(w: u32, h: u32, v: f32) !core.Image {
    const img = try core.Image.init(gpa, w, h);
    @memset(img.pixels, .{ v, v, v, 1 });
    return img;
}

fn stopsAt(img: core.Image, x: u32, y: u32, v: f32) f32 {
    return std.math.log2(img.pixels[y * img.width + x][1] / v);
}

test "level: the top darkened by the density, the bottom kept, eased across the band" {
    var img = try flat(40, 100, 0.18);
    defer img.deinit(gpa);
    try gd.apply(testing.io, img, null, .{ .density = -2, .band = 0.2 }, 1, .whole(40, 100));
    // The band runs from y 40 to 60 (a fifth of the longer side, 100).
    try testing.expectApproxEqAbs(@as(f32, -2), stopsAt(img, 20, 0, 0.18), 1e-4);
    try testing.expectApproxEqAbs(@as(f32, -2), stopsAt(img, 3, 39, 0.18), 1e-4);
    try testing.expectApproxEqAbs(@as(f32, -1), stopsAt(img, 20, 50, 0.18), 0.1);
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(img, 20, 61, 0.18), 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(img, 39, 99, 0.18), 1e-4);
    // Every column alike; down the band, each row darker than the one below.
    for (40..60) |y| {
        try testing.expectEqual(img.pixels[y * 40][0], img.pixels[y * 40 + 39][0]);
        try testing.expect(img.pixels[y * 40][0] <= img.pixels[(y + 1) * 40][0]);
    }
    // Alpha kept, colours kept.
    try testing.expectEqual(@as(f32, 1), img.pixels[0][3]);
}

test "turned: 90° darkens the right; 180° the bottom; positive lightens" {
    var img = try flat(100, 50, 0.1);
    defer img.deinit(gpa);
    try gd.apply(testing.io, img, null, .{ .density = -1, .angle = 90, .band = 0.1 }, 1, .whole(100, 50));
    try testing.expectApproxEqAbs(@as(f32, -1), stopsAt(img, 99, 25, 0.1), 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(img, 0, 25, 0.1), 1e-4);
    var down = try flat(100, 50, 0.1);
    defer down.deinit(gpa);
    try gd.apply(testing.io, down, null, .{ .density = 1.5, .angle = 180, .centre = .{ 0.5, 0.3 }, .band = 0.05 }, 1, .whole(100, 50));
    try testing.expectApproxEqAbs(@as(f32, 1.5), stopsAt(down, 50, 49, 0.1), 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(down, 50, 5, 0.1), 1e-4);
}

test "a part of the picture, smaller, is the same filter at the same spot" {
    const s: gd.Settings = .{ .density = -3, .angle = 30, .centre = .{ 0.4, 0.6 }, .band = 0.4 };
    var whole = try flat(200, 120, 0.5);
    defer whole.deinit(gpa);
    try gd.apply(testing.io, whole, null, s, 1, .whole(200, 120));
    // Pixels 60..100 × 30..70 of the whole, at half size: pixel (x, y) of the part is the
    // whole's (60 + 2x + 1, 30 + 2y + 1) at its centre.
    var part = try flat(20, 20, 0.5);
    defer part.deinit(gpa);
    const place: mask.Place = .{ .m = .{ 2, 0, 61, 0, 2, 31 }, .size = .{ 200, 120 }, .scale = 0.5 };
    try gd.apply(testing.io, part, null, s, 1, place);
    for (0..20) |y| for (0..20) |x| {
        const a = whole.pixels[(30 + 2 * y + 1) * 200 + 60 + 2 * x + 1][0];
        // The whole's pixel centres are half a pixel off the part's: nearly the same.
        try testing.expectApproxEqRel(a, part.pixels[y * 20 + x][0], 0.03);
    };
}

test "a mask and an opacity mix the filtered light with the light" {
    var img = try flat(10, 10, 0.2);
    defer img.deinit(gpa);
    var weights: [100]f32 = @splat(1);
    @memset(weights[50..], 0);
    try gd.apply(testing.io, img, &weights, .{ .density = -1, .centre = .{ 0.5, 2 } }, 0.5, .whole(10, 10));
    // Everywhere above a line below the picture: −1 stop, at half: 0.2 · 0.75.
    try testing.expectApproxEqAbs(@as(f32, 0.15), img.pixels[0][0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.2), img.pixels[99][0], 1e-7);
}

test "no density changes nothing; a band at its narrowest is a hard edge" {
    var img = try flat(8, 8, 0.3);
    defer img.deinit(gpa);
    try gd.apply(testing.io, img, null, .{ .density = 0 }, 1, .whole(8, 8));
    for (img.pixels) |p| try testing.expectEqual(@as(f32, 0.3), p[0]);
    var hard = try flat(8, 1000, 0.3);
    defer hard.deinit(gpa);
    try gd.apply(testing.io, hard, null, .{ .density = -1, .band = 0 }, 1, .whole(8, 1000));
    try testing.expectApproxEqAbs(@as(f32, 0.15), hard.pixels[498 * 8][0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.3), hard.pixels[501 * 8][0], 1e-6);
}
