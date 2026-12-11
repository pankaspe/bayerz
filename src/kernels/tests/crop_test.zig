const std = @import("std");
const testing = std.testing;
const crop = @import("../crop.zig");
const mask = @import("../mask.zig");
const Crop = crop.Crop;

fn near(a: [2]f64, b: [2]f64, tol: f64) !void {
    try testing.expectApproxEqAbs(a[0], b[0], tol);
    try testing.expectApproxEqAbs(a[1], b[1], tol);
}

test "the whole picture: its own size, every point where it was" {
    const c: Crop = .whole;
    try testing.expect(c.isWhole());
    try testing.expectEqual([2]u32{ 600, 400 }, c.size(600, 400));
    try near(.{ 12.5, 300.25 }, c.toPicture(600, 400, .{ 12.5, 300.25 }), 1e-9);
    try testing.expectEqual([4]u32{ 0, 0, 600, 400 }, c.rect(600, 400));
}

test "unturned: whole pixels, kept within the picture" {
    const c: Crop = .{ .x = 0.25, .y = 0.5, .width = 0.5, .height = 0.5 };
    try testing.expectEqual([4]u32{ 0, 100, 300, 200 }, c.rect(600, 400));
    try near(.{ 0, 100 }, c.toPicture(600, 400, .{ 0, 0 }), 1e-9);
    // Out past the left edge: moved in, not cut.
    const out: Crop = .{ .x = 0.1, .width = 0.5 };
    try testing.expectEqual(@as(u32, 0), out.rect(600, 400)[0]);
}

test "turned clockwise: the top left corner seen on the picture moves right and up" {
    // A picture turned clockwise shows, at its top left, what lay further right and up
    // before... the rectangle's corner, seen on the picture, turned the other way.
    const c: Crop = .{ .angle = 10, .width = 0.5, .height = 0.5 };
    const k = c.corners(1000, 1000);
    // The top left corner of a centred 500 × 500 square turned counter-clockwise about the
    // centre by 10°: further down than the unturned (250, 250)... its y grows.
    const t = std.math.degreesToRadians(@as(f64, 10));
    const want = [2]f64{ 500 + (-250 * @cos(t) - 250 * @sin(t)), 500 + (250 * @sin(t) - 250 * @cos(t)) };
    try near(want, k[0], 1e-9);
    // Inverse.
    const p = c.toPicture(1000, 1000, .{ 123, 456 });
    try near(.{ 123, 456 }, c.fromPicture(1000, 1000, p), 1e-9);
}

test "levelling: a line falling to the right is turned back, either way it is drawn" {
    // 10° down to the right.
    const t = std.math.degreesToRadians(@as(f64, 10));
    const a = [2]f64{ 100, 100 };
    const b = [2]f64{ 100 + 500 * @cos(t), 100 + 500 * @sin(t) };
    try testing.expectApproxEqAbs(@as(f64, -10), crop.levelling(a, b), 1e-9);
    try testing.expectApproxEqAbs(@as(f64, -10), crop.levelling(b, a), 1e-9);
    // A plumb line whose top leans right by 5°: turned back counter-clockwise.
    const u = std.math.degreesToRadians(@as(f64, 5));
    const top = [2]f64{ 300 + 400 * @sin(u), 100 };
    const bottom = [2]f64{ 300, 100 + 400 * @cos(u) };
    try testing.expectApproxEqAbs(@as(f64, -5), crop.levelling(bottom, top), 1e-9);
    try testing.expectApproxEqAbs(@as(f64, -5), crop.levelling(top, bottom), 1e-9);
    try testing.expectEqual(@as(f64, 0), crop.levelling(a, a));
    // Levelling then turning: the line runs along the kept picture's rows.
    const c = (Crop{ .angle = crop.levelling(a, b) }).largest(crop.levelling(a, b), 1.5, 1200, 800);
    const pa = c.fromPicture(1200, 800, a);
    const pb = c.fromPicture(1200, 800, b);
    try testing.expectApproxEqAbs(pa[1], pb[1], 1e-6);
}

test "fitted: corners within, shape kept; largest at an angle fills what it can" {
    const uw = 6000;
    const uh = 4000;
    for ([_]f64{ -45, -12.5, -1, 0.3, 7, 30, 45 }) |angle| {
        const c = (Crop{ .angle = angle }).fitted(uw, uh);
        for (c.corners(uw, uh)) |p| {
            try testing.expect(p[0] >= -1e-6 and p[0] <= uw + 1e-6);
            try testing.expect(p[1] >= -1e-6 and p[1] <= uh + 1e-6);
        }
        // The shape kept within a pixel.
        try testing.expectApproxEqAbs(c.width * uw / (c.height * uh), 1.5, 1e-3);
        const l = c.largest(angle, 1.5, uw, uh);
        try testing.expect(l.isLargest(uw, uh));
        try testing.expectApproxEqRel(@as(f64, 1.5), l.width * uw / (l.height * uh), 1e-3);
        try testing.expectApproxEqAbs(l.width, l.fitted(uw, uh).width, 1e-9);
    }
    // Unturned, the largest of the picture's own shape is the picture.
    const w = (Crop{}).largest(0, 1.5, uw, uh);
    try testing.expectApproxEqAbs(@as(f64, 1), w.width, 1e-12);
    try testing.expectApproxEqAbs(@as(f64, 1), w.height, 1e-12);
    // Nonsense is made sense of.
    const bad = (Crop{ .angle = std.math.nan(f64), .x = -3, .width = 0 }).fitted(uw, uh);
    try testing.expectEqual(@as(f64, 0), bad.angle);
    try testing.expect(bad.width >= crop.min_side);
}

test "framedPlace: a vignette's place on the kept picture" {
    const place = mask.Place.whole(600, 400);
    try testing.expectEqual(place, (Crop{}).framedPlace(place));
    const c: Crop = .{ .x = 0.75, .y = 0.5, .width = 0.5, .height = 1 };
    const f = c.framedPlace(place);
    try testing.expectEqual([2]f64{ 300, 400 }, f.size);
    // Pixel 300 of the picture is the kept one's first.
    try near(.{ 0.5, 0.5 }, crop.apply(f.m, .{ 300, 0 }), 1e-9);
}
