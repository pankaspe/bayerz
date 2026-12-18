const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const lens = @import("../lens.zig");

const gpa = testing.allocator;

/// The 17 mm f/1.8 of the OM-1 test file: barrel distortion, strong falloff.
const barrel: raw.SensorImage.Lens = .{
    .distortion = .{ -0.0757730454206467, -0.00604655733332038, 0.00558952707797289, 1 },
    .vignetting = .{ 1.0004, 1.0071, 1.0372, 1.0773, 1.1272, 1.1927, 1.2654, 1.3523, 1.4618, 1.5909, 1.7538, 1.9552, 2.2107, 2.5386, 2.9547, 3.6359 },
};

/// The 12-100 at 61 mm: pincushion, the camera's scale below 1.
const pincushion: raw.SensorImage.Lens = .{
    .distortion = .{ 0.0402805767953396, -0.0104288831353188, 0.00267059565521777, 0.966796875 },
};

test "nothing recorded or nothing used: no model" {
    try testing.expectEqual(null, lens.Model.init(.{}, .{}, 100, 80));
    try testing.expectEqual(null, lens.Model.init(barrel, .none, 100, 80));
    const only = lens.Model.init(barrel, .{ .distortion = false }, 100, 80).?;
    try testing.expectEqual(null, only.distortion);
    try testing.expect(only.vignetting != null);
}

test "barrel: the centre stays, the corner reads from nearer the centre, no zoom" {
    const m = lens.Model.init(barrel, .{}, 5184, 3888).?;
    const c = m.source(2592, 1944);
    try testing.expectApproxEqAbs(@as(f64, 2592), c[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 1944), c[1], 1e-9);
    // The recorded radius at the corner: 1 − 0.0758 − 0.0060 + 0.0056 of it.
    try testing.expectApproxEqAbs(@as(f64, 0.9238), m.ratio(1), 1e-4);
    try testing.expectEqual(@as(f64, 1), m.distortion.?[3]);
    const corner = m.source(0, 0);
    try testing.expect(corner[0] > 0 and corner[1] > 0);
}

test "pincushion: the camera's scale already fits; without it, zoomed just enough" {
    const w = 5184;
    const h = 3888;
    const own = lens.Model.init(pincushion, .{}, w, h).?;
    try testing.expectEqual(@as(f64, pincushion.distortion.?[3]), own.distortion.?[3]);
    var unscaled = pincushion;
    unscaled.distortion.?[3] = 1;
    const m = lens.Model.init(unscaled, .{}, w, h).?;
    try testing.expect(m.distortion.?[3] < 1);
    // Every point of the edge within the recorded picture, one at least on its edge.
    var closest: f64 = std.math.inf(f64);
    for (0..w + 1) |x| for ([_]f64{ 0, h }) |y| {
        const s = m.source(@floatFromInt(x), y);
        try testing.expect(s[0] >= -0.01 and s[0] <= w + 0.01 and s[1] >= -0.01 and s[1] <= h + 0.01);
        closest = @min(closest, @min(s[1], h - s[1]));
    };
    for (0..h + 1) |y| for ([_]f64{ 0, w }) |x| {
        const s = m.source(x, @floatFromInt(y));
        try testing.expect(s[0] >= -0.01 and s[0] <= w + 0.01);
        closest = @min(closest, @min(s[0], w - s[0]));
    };
    try testing.expect(closest < 0.5);
}

test "the falloff's polynomial follows the camera's gains" {
    const a = lens.fitFalloff(barrel.vignetting.?);
    for (barrel.vignetting.?, 0..) |g, i| {
        const r = @as(f64, @floatFromInt(i)) / 15;
        const t = r * r;
        const fit = 1 + t * (a[0] + t * (a[1] + t * (a[2] + t * (a[3] + t * a[4]))));
        try testing.expectApproxEqRel(@as(f64, g), fit, 0.005);
    }
}

test "the reach of an area covers where its every point is read" {
    const m = lens.Model.init(pincushion, .{}, 600, 400).?;
    const area: core.Rect = .{ .x = 400, .y = 20, .width = 150, .height = 100 };
    const r = m.reach(area);
    for (0..area.height + 1) |dy| for (0..area.width + 1) |dx| {
        const s = m.source(@floatFromInt(area.x + dx), @floatFromInt(area.y + dy));
        try testing.expect(s[0] >= @as(f64, @floatFromInt(r.x)) and s[0] <= @as(f64, @floatFromInt(r.right())));
        try testing.expect(s[1] >= @as(f64, @floatFromInt(r.y)) and s[1] <= @as(f64, @floatFromInt(r.bottom())));
    };
}

test "the reach of the whole picture stays within the crop, zoomed pincushion too" {
    const sizes = [_][2]u32{ .{ 600, 400 }, .{ 5184, 3888 } };
    for (sizes) |sz| for ([_]f32{ 0.02, 0.05, 0.1, 0.2 }) |k1| {
        const m = lens.Model.init(.{ .distortion = .{ k1, 0, 0, 1 } }, .{}, sz[0], sz[1]) orelse continue;
        const r = m.reach(.{ .x = 0, .y = 0, .width = sz[0], .height = sz[1] });
        try testing.expect(r.right() <= sz[0] and r.bottom() <= sz[1]);
        try testing.expect(r.width > 0 and r.height > 0);
    };
}

fn ramp(w: u32, h: u32) !core.Image {
    const img = try core.Image.init(gpa, w, h);
    for (0..h) |y| for (img.row(@intCast(y)), 0..) |*px, x| {
        const fx: f32 = @floatFromInt(x);
        const fy: f32 = @floatFromInt(y);
        px.* = .{ fx, fy, 0.5 * fx + 2 * fy, 1 };
    };
    return img;
}

test "no model at the same size is the part itself" {
    var src = try ramp(40, 30);
    defer src.deinit(gpa);
    const area: core.Rect = .{ .x = 5, .y = 4, .width = 20, .height = 10 };
    const p = lens.Push.init(null, area, 20, 10, .{ .x = 2, .y = 1, .width = 40, .height = 30 }, 40, 30, 1);
    var out = try lens.apply(gpa, testing.io, src, &.{}, p);
    defer out.deinit(gpa);
    for (0..10) |y| for (0..20) |x| {
        try testing.expectEqual(src.row(@intCast(y + 3))[x + 3], out.row(@intCast(y))[x]);
    };
}

test "distortion: each pixel read where the lens put it" {
    const w = 120;
    const h = 90;
    var src = try ramp(w, h);
    defer src.deinit(gpa);
    const m = lens.Model.init(barrel, .{ .vignetting = false }, w, h).?;
    const whole: core.Rect = .sized(w, h);
    const p = lens.Push.init(m, whole, w, h, whole, w, h, 1);
    var out = try lens.apply(gpa, testing.io, src, &.{}, p);
    defer out.deinit(gpa);
    // On a ramp, Catmull-Rom is exact: the value is the position read.
    for ([_][2]u32{ .{ 60, 45 }, .{ 0, 0 }, .{ 119, 10 }, .{ 30, 80 } }) |q| {
        const s = m.source(@as(f64, @floatFromInt(q[0])) + 0.5, @as(f64, @floatFromInt(q[1])) + 0.5);
        const px = out.row(q[1])[q[0]];
        try testing.expectApproxEqAbs(@as(f32, @floatCast(s[0] - 0.5)), px[0], 2e-3);
        try testing.expectApproxEqAbs(@as(f32, @floatCast(s[1] - 0.5)), px[1], 2e-3);
    }
}

test "falloff: the centre kept, the corners raised by the camera's gain" {
    const w = 160;
    const h = 120;
    const src = try core.Image.init(gpa, w, h);
    defer {
        var s = src;
        s.deinit(gpa);
    }
    @memset(src.pixels, .{ 0.1, 0.2, 0.3, 1 });
    const m = lens.Model.init(barrel, .{ .distortion = false }, w, h).?;
    const whole: core.Rect = .sized(w, h);
    var out = try lens.apply(gpa, testing.io, src, &.{}, lens.Push.init(m, whole, w, h, whole, w, h, 1));
    defer out.deinit(gpa);
    try testing.expectApproxEqRel(@as(f32, 0.2), out.row(60)[80][1], 2e-3);
    // The corner pixel's centre lies just inside r = 1.
    try testing.expectApproxEqRel(@as(f32, 0.2 * 3.6), out.row(0)[0][1], 0.03);
    try testing.expectEqual(@as(f32, 1), out.row(0)[0][3]);
}

test "smaller: a mean of the area, a flat picture stays flat" {
    const src = try core.Image.init(gpa, 200, 100);
    defer {
        var s = src;
        s.deinit(gpa);
    }
    @memset(src.pixels, .{ 0.5, 0.5, 0.5, 1 });
    const m = lens.Model.init(pincushion, .{}, 200, 100).?;
    const whole: core.Rect = .sized(200, 100);
    const p = lens.Push.init(m, whole, 50, 25, whole, 200, 100, 1);
    try testing.expect(p.samples >= 4);
    var out = try lens.apply(gpa, testing.io, src, &.{}, p);
    defer out.deinit(gpa);
    for (out.pixels) |px| try testing.expectApproxEqAbs(@as(f32, 0.5), px[1], 1e-5);
}

test "superpixels: the developed picture at half the size is read at half the positions" {
    var src = try ramp(60, 40); // a 120 × 80 crop as superpixels
    defer src.deinit(gpa);
    const area: core.Rect = .{ .x = 20, .y = 10, .width = 60, .height = 40 };
    const p = lens.Push.init(null, area, 30, 20, .sized(120, 80), 60, 40, 0.5);
    try testing.expectEqual(@as(u32, 1), p.samples);
    var out = try lens.apply(gpa, testing.io, src, &.{}, p);
    defer out.deinit(gpa);
    // Result pixel 0 spans crop 20..22: superpixel 10.
    try testing.expectApproxEqAbs(@as(f32, 10), out.row(0)[0][0], 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 5), out.row(0)[0][1], 1e-4);
}

test "an optical centre off the crop's: r measured from it, 1 at the farthest corner" {
    var off = barrel;
    off.centre = .{ 0.125, -0.0625 };
    const m = lens.Model.init(off, .{}, 200, 100).?;
    try testing.expectEqual(@as(f64, 125), m.cx);
    try testing.expectEqual(@as(f64, 43.75), m.cy);
    try testing.expectApproxEqAbs(@sqrt(125.0 * 125.0 + 56.25 * 56.25), m.unit, 1e-9);
    // The centre itself does not move.
    const s = m.source(125, 43.75);
    try testing.expectApproxEqAbs(@as(f64, 125), s[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 43.75), s[1], 1e-9);
    // The zoom still leaves no empty corner.
    for ([_][2]f64{ .{ 0, 0 }, .{ 200, 0 }, .{ 0, 100 }, .{ 200, 100 } }) |p| {
        const q = m.source(p[0], p[1]);
        try testing.expect(q[0] >= -1e-3 and q[0] <= 200 + 1e-3 and q[1] >= -1e-3 and q[1] <= 100 + 1e-3);
    }
}

test "shading: each colour raised by the map's gain where the pixel is read, and only with the vignetting" {
    const w = 80;
    const h = 60;
    const src = try core.Image.init(gpa, w, h);
    defer {
        var s = src;
        s.deinit(gpa);
    }
    @memset(src.pixels, .{ 0.1, 0.2, 0.3, 1 });
    // 2 × 2 nodes: red 1 → 3 left to right, green 2 everywhere, blue 1 → 2 top to bottom.
    var gains = [_]f32{ 1, 2, 1, 3, 2, 1, 1, 2, 2, 3, 2, 2 };
    const shading: raw.SensorImage.Shading = .{ .columns = 2, .rows = 2, .planes = 3, .gains = &gains };
    try testing.expectEqual(null, lens.Model.initShaded(.{}, shading, .{ .vignetting = false }, w, h));
    const m = lens.Model.initShaded(.{}, shading, .{}, w, h).?;
    const whole: core.Rect = .sized(w, h);
    const p = lens.Push.init(m, whole, w, h, whole, w, h, 1);
    try testing.expectEqual(12, p.gainCount());
    try testing.expectError(error.OutOfBounds, lens.apply(gpa, testing.io, src, gains[0..11], p));
    var out = try lens.apply(gpa, testing.io, src, &gains, p);
    defer out.deinit(gpa);
    for ([_][2]u32{ .{ 0, 0 }, .{ 39, 29 }, .{ 79, 59 }, .{ 10, 50 } }) |q| {
        const u = (@as(f32, @floatFromInt(q[0])) + 0.5) / w;
        const v = (@as(f32, @floatFromInt(q[1])) + 0.5) / h;
        const px = out.row(q[1])[q[0]];
        try testing.expectApproxEqRel(0.1 * shading.at(u, v, 0), px[0], 1e-4);
        try testing.expectApproxEqRel(0.2 * 2, px[1], 1e-4);
        try testing.expectApproxEqRel(0.3 * shading.at(u, v, 2), px[2], 1e-4);
        try testing.expectEqual(@as(f32, 1), px[3]);
    }
}
