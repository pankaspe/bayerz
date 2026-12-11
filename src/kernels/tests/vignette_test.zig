const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const vg = @import("../vignette.zig");
const mask = @import("../mask.zig");

const gpa = testing.allocator;

fn flat(w: u32, h: u32, v: f32) !core.Image {
    const img = try core.Image.init(gpa, w, h);
    @memset(img.pixels, .{ v, v, v, 1 });
    return img;
}

fn stopsAt(img: core.Image, x: usize, y: usize, v: f32) f32 {
    return std.math.log2(img.pixels[y * img.width + x][1] / v);
}

test "the distance: 1 on the oval, a circle at 2, towards a square above" {
    try testing.expectApproxEqAbs(@as(f32, 1), vg.distance(0.6, 0.8, 2), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 1), vg.distance(0, -1, 5), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0), vg.distance(0, 0, 5), 0);
    // The diagonal (0.7, 0.7): outside the circle, inside the squarer oval.
    try testing.expect(vg.distance(0.7, 0.7, 2) > 0.98);
    try testing.expect(vg.distance(0.7, 0.7, 8) < 0.8);
    // Power 2 by the general way agrees with the circle.
    try testing.expectApproxEqAbs(vg.distance(0.3, 0.4, 2), vg.distance(0.3, 0.4, 2.0001), 1e-4);
}

test "a circle: the centre kept, the edge darkened by the amount, eased between" {
    var img = try flat(101, 101, 0.18);
    defer img.deinit(gpa);
    // Half axes of 50.5 pixels: inner at 20, outer at 40 from the centre (50.5, 50.5).
    try vg.apply(testing.io, img, null, .{ .amount = -2, .inner = 0.4, .outer = 0.8 }, 1, .whole(101, 101));
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(img, 50, 50, 0.18), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(img, 69, 50, 0.18), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, -1), stopsAt(img, 50, 80, 0.18), 0.05);
    try testing.expectApproxEqAbs(@as(f32, -2), stopsAt(img, 91, 50, 0.18), 1e-5);
    try testing.expectApproxEqAbs(@as(f32, -2), stopsAt(img, 0, 0, 0.18), 1e-5);
    // Round: the same at the same distance each way; darker going out.
    try testing.expectApproxEqAbs(stopsAt(img, 50, 20, 0.18), stopsAt(img, 20, 50, 0.18), 1e-5);
    for (60..95) |x| try testing.expect(img.pixels[50 * 101 + x][0] >= img.pixels[50 * 101 + x + 1][0]);
    try testing.expectEqual(@as(f32, 1), img.pixels[0][3]);
}

test "the oval follows its axes and its power; positive lightens; moved off centre" {
    var img = try flat(200, 100, 0.1);
    defer img.deinit(gpa);
    // Axes 100 × 50 pixels: the oval inscribed in the frame.
    const s: vg.Settings = .{ .amount = 1, .inner = 0.9, .outer = 0.95 };
    try vg.apply(testing.io, img, null, s, 1, .whole(200, 100));
    // 80 % of the way along each axis: kept; the corners: lightened by a stop.
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(img, 180, 50, 0.1), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(img, 100, 90, 0.1), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 1), stopsAt(img, 0, 0, 0.1), 1e-5);
    // A squarer oval keeps more of the diagonal than the ellipse.
    var square = try flat(200, 100, 0.1);
    defer square.deinit(gpa);
    var sq = s;
    sq.power = 8;
    try vg.apply(testing.io, square, null, sq, 1, .whole(200, 100));
    try testing.expect(stopsAt(img, 170, 85, 0.1) > 0.5);
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(square, 170, 85, 0.1), 1e-6);
    // Off centre: the dark side follows.
    var off = try flat(100, 100, 0.1);
    defer off.deinit(gpa);
    try vg.apply(testing.io, off, null, .{ .amount = -1, .centre = .{ 0.2, 0.5 }, .inner = 0.3, .outer = 0.6 }, 1, .whole(100, 100));
    try testing.expectApproxEqAbs(@as(f32, 0), stopsAt(off, 20, 50, 0.1), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, -1), stopsAt(off, 99, 50, 0.1), 1e-5);
}

test "a part of the picture, smaller, is the same vignette at the same spot" {
    const s: vg.Settings = .{ .amount = -3, .centre = .{ 0.45, 0.55 }, .round = 0.5, .power = 4, .inner = 0.3, .outer = 1.1 };
    var whole = try flat(200, 120, 0.5);
    defer whole.deinit(gpa);
    try vg.apply(testing.io, whole, null, s, 1, .whole(200, 120));
    var part = try flat(20, 20, 0.5);
    defer part.deinit(gpa);
    const place: mask.Place = .{ .m = .{ 2, 0, 61, 0, 2, 31 }, .size = .{ 200, 120 }, .scale = 0.5 };
    try vg.apply(testing.io, part, null, s, 1, place);
    for (0..20) |y| for (0..20) |x| {
        const a = whole.pixels[(30 + 2 * y + 1) * 200 + 60 + 2 * x + 1][0];
        try testing.expectApproxEqRel(a, part.pixels[y * 20 + x][0], 0.03);
    };
}

test "a mask and an opacity mix; no amount changes nothing; the narrowest ramp is a hard edge" {
    var img = try flat(10, 10, 0.2);
    defer img.deinit(gpa);
    var weights: [100]f32 = @splat(1);
    @memset(weights[50..], 0);
    // Every pixel beyond the outer oval (2.5 pixels from the centre): −1 stop at half: 0.2 · 0.75.
    try vg.apply(testing.io, img, &weights, .{ .amount = -1, .inner = 0, .outer = 0.5 }, 0.5, .whole(10, 10));
    try testing.expectApproxEqAbs(@as(f32, 0.15), img.pixels[0][0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.2), img.pixels[99][0], 1e-7);
    var same = try flat(8, 8, 0.3);
    defer same.deinit(gpa);
    try vg.apply(testing.io, same, null, .{ .amount = 0 }, 1, .whole(8, 8));
    for (same.pixels) |p| try testing.expectEqual(@as(f32, 0.3), p[0]);
    var hard = try flat(1000, 1, 0.3);
    defer hard.deinit(gpa);
    try vg.apply(testing.io, hard, null, .{ .amount = -1, .inner = 0.5, .outer = 0.5 }, 1, .whole(1000, 1));
    // Half axes of 500 pixels: the edge 250 pixels each side of the centre (500), 5 wide.
    try testing.expectApproxEqAbs(@as(f32, 0.3), hard.pixels[749][0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.15), hard.pixels[755][0], 1e-6);
}

test "the axes: the frame's at 0, a circle of the same area at 1" {
    const size: [2]f64 = .{ 400, 100 };
    try testing.expectEqual([2]f64{ 200, 50 }, (vg.Settings{}).axes(size));
    try testing.expectEqual([2]f64{ 100, 100 }, (vg.Settings{ .round = 1 }).axes(size));
    try testing.expectEqual([2]f64{ 150, 75 }, (vg.Settings{ .round = 0.5 }).axes(size));
}
