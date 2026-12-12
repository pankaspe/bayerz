const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const mask = @import("../mask.zig");
const Pixel = core.Pixel;

fn scale(v: f32) f32 {
    return mask.perceptual(@splat(v))[0];
}

test "the perceptual scale: the finished picture's lightness, grey about 53, white 100" {
    // L* of AgX's rendering of a grey, worked out in f64: 0.18 × 2^stops.
    const want = [_][2]f32{ .{ -3, 16.3 }, .{ -1, 40.5 }, .{ 0, 53.4 }, .{ 1, 65.8 }, .{ 2, 76.8 }, .{ 4, 92.2 } };
    for (want) |w| try testing.expectApproxEqAbs(w[1], scale(0.18 * std.math.exp2(w[0])), 0.1);
    // Rising all along, and on the scale whatever comes in.
    var last: f32 = -1;
    var stops: f32 = -14;
    while (stops < 9) : (stops += 0.25) {
        const s = scale(0.18 * std.math.exp2(stops));
        try testing.expect(s >= last);
        last = s;
    }
    for ([_]f32{ 0, -1, 1e-30, 1e6, std.math.floatMax(f32) }) |v| {
        const s = scale(v);
        try testing.expect(s >= 0 and s <= 100);
    }
    try testing.expectEqual(@as(f32, 0), scale(0));
    // AgX's sigmoid ends a hair under 1.
    try testing.expectApproxEqAbs(@as(f32, 100), scale(1e6), 0.2);
}

test "luminance, R, G and B of a pixel" {
    const p: Pixel = .{ 0.18, 0.36, 0.09, 1 };
    try testing.expectApproxEqAbs(@as(f32, 53.4), mask.channelValue(p, .red), 0.1);
    try testing.expectApproxEqAbs(@as(f32, 65.8), mask.channelValue(p, .green), 0.1);
    try testing.expectApproxEqAbs(@as(f32, 40.5), mask.channelValue(p, .blue), 0.1);
    // A grey's luminance is its value's.
    try testing.expectApproxEqAbs(@as(f32, 53.4), mask.channelValue(.{ 0.18, 0.18, 0.18, 0 }, .luminance), 0.1);
}

test "angles within a thousandth of a degree" {
    var max: f64 = 0;
    var t: f32 = 0;
    while (t < 360) : (t += 0.37) {
        const r = t * std.math.pi / 180.0;
        for ([_]f32{ 1e-4, 0.3, 7 }) |len| {
            const a = mask.angle(len * @sin(r), len * @cos(r));
            var d = @abs(@as(f64, a) - t);
            if (d > 180) d = 360 - d;
            max = @max(max, d);
            try testing.expect(a >= 0 and a < 360);
        }
    }
    try testing.expect(max < 1e-3);
    try testing.expectEqual(@as(f32, 0), mask.angle(0, 0));
}

/// Oklab's hue and chroma in f64, from the published matrices.
fn oklabExact(rgb: [3]f64) [2]f64 {
    const xyz = (core.color.Primaries.rec2020.rgbToXyz() orelse unreachable).apply(rgb);
    const m1: core.Mat3 = .{ .rows = .{ .{ 0.8189330101, 0.3618667424, -0.1288597137 }, .{ 0.0329845436, 0.9293118715, 0.0361456387 }, .{ 0.0482003018, 0.2643662691, 0.6338517070 } } };
    const m2: core.Mat3 = .{ .rows = .{ .{ 0.2104542553, 0.7936177850, -0.0040720468 }, .{ 1.9779984951, -2.4285922050, 0.4505937099 }, .{ 0.0259040371, 0.7827717662, -0.8086757660 } } };
    var lms = m1.apply(xyz);
    for (&lms) |*v| v.* = std.math.cbrt(v.*);
    const lab = m2.apply(lms);
    var h = std.math.atan2(lab[2], lab[1]) * 180 / std.math.pi;
    if (h < 0) h += 360;
    return .{ h, @sqrt(lab[1] * lab[1] + lab[2] * lab[2]) * 250 };
}

test "hue and chroma are Oklab's" {
    for ([_][3]f32{ .{ 0.5, 0.1, 0.05 }, .{ 0.05, 0.4, 0.1 }, .{ 0.02, 0.05, 0.6 }, .{ 0.3, 0.3, 0.02 }, .{ 0.2, 0.18, 0.19 }, .{ 2, 0.5, 0.1 } }) |c| {
        const p: Pixel = .{ c[0], c[1], c[2], 0 };
        const want = oklabExact(.{ c[0], c[1], c[2] });
        try testing.expectApproxEqAbs(want[0], mask.channelValue(p, .hue), 0.05);
        try testing.expectApproxEqAbs(@min(want[1], 100), mask.channelValue(p, .chroma), 0.05);
    }
    // A grey has no chroma.
    try testing.expect(mask.channelValue(.{ 0.4, 0.4, 0.4, 0 }, .chroma) < 0.05);
    // Negative light (outside the gamut) still gives a hue.
    const h = mask.channelValue(.{ -0.01, 0.2, 0.1, 0 }, .hue);
    try testing.expect(h >= 0 and h < 360);
}

test "trapezoids: edges, steps, inversion and hues across 0" {
    const t = mask.trapezoid;
    try testing.expectEqual(@as(f32, 0), t(10, 20, 30, 40, 50, false));
    try testing.expectEqual(@as(f32, 0.5), t(25, 20, 30, 40, 50, false));
    try testing.expectEqual(@as(f32, 1), t(35, 20, 30, 40, 50, false));
    try testing.expectEqual(@as(f32, 0.25), t(47.5, 20, 30, 40, 50, false));
    try testing.expectEqual(@as(f32, 0), t(60, 20, 30, 40, 50, false));
    // Hard edges: points that coincide.
    try testing.expectEqual(@as(f32, 1), t(20, 20, 20, 40, 40, false));
    try testing.expectEqual(@as(f32, 1), t(40, 20, 20, 40, 40, false));
    try testing.expectEqual(@as(f32, 0), t(40.01, 20, 20, 40, 40, false));
    // Reds on both sides of 0°.
    try testing.expectEqual(@as(f32, 1), t(355, 340, 350, 370, 380, true));
    try testing.expectEqual(@as(f32, 1), t(5, 340, 350, 370, 380, true));
    try testing.expectEqual(@as(f32, 0.5), t(15, 340, 350, 370, 380, true));
    try testing.expectEqual(@as(f32, 0), t(30, 340, 350, 370, 380, true));
    try testing.expectEqual(@as(f32, 0), t(200, 340, 350, 370, 380, true));
    // A grey has no hue: in no hue range, and in every inverted one.
    const grey: Pixel = .{ 0.3, 0.3, 0.3, 0 };
    try testing.expect(mask.rangeWeight(grey, 1, .hue, 0, 0, 360, 360, false) < 0.01);
    try testing.expect(mask.rangeWeight(grey, 1, .hue, 0, 0, 360, 360, true) > 0.99);
    try testing.expectEqual(@as(f32, 1), mask.rangeWeight(.{ 0.5, 0.1, 0.05, 0 }, 1, .hue, 0, 0, 360, 360, false));
    // Inverted.
    const p: Pixel = .{ 0.18, 0.18, 0.18, 0 };
    try testing.expectEqual(@as(f32, 1), mask.rangeWeight(p, 1, .luminance, 40, 45, 55, 60, false));
    try testing.expectEqual(@as(f32, 0), mask.rangeWeight(p, 1, .luminance, 40, 45, 55, 60, true));
    // The prescale reads the light as it was: a grey doubled, read at half.
    try testing.expectEqual(@as(f32, 1), mask.rangeWeight(p * @as(Pixel, @splat(2)), 0.5, .luminance, 40, 45, 55, 60, false));
}

test "combining: add is a union, intersect a product, subtract takes away" {
    try testing.expectEqual(@as(f32, 0), mask.start(.add));
    try testing.expectEqual(@as(f32, 1), mask.start(.intersect));
    try testing.expectEqual(@as(f32, 1), mask.start(.subtract));
    try testing.expectApproxEqAbs(@as(f32, 0.75), mask.combine(0.5, 0.5, .add), 1e-7);
    try testing.expectApproxEqAbs(@as(f32, 0.25), mask.combine(0.5, 0.5, .intersect), 1e-7);
    try testing.expectApproxEqAbs(@as(f32, 0.1), mask.combine(0.5, 0.8, .subtract), 1e-7);
    // Subtract first is the inverse.
    try testing.expectApproxEqAbs(@as(f32, 0.3), mask.combine(mask.start(.subtract), 0.7, .subtract), 1e-7);
}

test "contrast keeps 0, a half and 1, and steepens or flattens between" {
    for ([_]f32{ -1, -0.3, 0, 0.5, 1 }) |c| {
        const g = mask.contrastGamma(c);
        try testing.expectEqual(@as(f32, 0), mask.curve(0, g));
        try testing.expectApproxEqAbs(@as(f32, 0.5), mask.curve(0.5, g), 1e-6);
        try testing.expectApproxEqAbs(@as(f32, 1), mask.curve(1, g), 1e-6);
    }
    try testing.expectApproxEqAbs(@as(f32, 0.7), mask.curve(0.7, mask.contrastGamma(0)), 1e-6);
    try testing.expect(mask.curve(0.7, mask.contrastGamma(0.5)) > 0.8);
    try testing.expect(mask.curve(0.7, mask.contrastGamma(-0.5)) < 0.65);
    try testing.expect(mask.curve(0.2, mask.contrastGamma(0.5)) < 0.1);
}

const Line = struct { v: []Pixel };

test "a box along a line is the mean of its window, at any radius" {
    var prng = std.Random.DefaultPrng.init(3);
    var src: [300]Pixel = undefined;
    for (&src) |*p| p.* = .{ prng.random().float(f32), prng.random().float(f32), 0, 1 };
    var dst: [300]Pixel = undefined;
    for ([_]u32{ 1, 2, 7, 40, 64, 149, 400 }) |r| {
        for ([_]u32{ 1, 17, 300 }) |n| {
            mask.boxLine(Line{ .v = &src }, Line{ .v = &dst }, 0, 1, n, r);
            for (0..n) |k| {
                const lo = if (k > r) k - r else 0;
                const hi = @min(k + r, n - 1);
                var sum: f64 = 0;
                for (lo..hi + 1) |j| sum += src[j][0];
                const want = sum / @as(f64, @floatFromInt(hi - lo + 1));
                try testing.expectApproxEqAbs(want, dst[k][0], 1e-5);
            }
        }
    }
    // With a stride: every third element.
    mask.boxLine(Line{ .v = &src }, Line{ .v = &dst }, 1, 3, 99, 2);
    const want = (src[1][1] + src[4][1] + src[7][1]) / 3;
    try testing.expectApproxEqAbs(want, dst[1][1], 1e-6);
}

test "radii at a view's scale" {
    try testing.expectEqual(@as(u32, 8), mask.scaledRadius(8, 1));
    try testing.expectEqual(@as(u32, 2), mask.scaledRadius(8, 0.25));
    try testing.expectEqual(@as(u32, 0), mask.scaledRadius(8, 0.05));
    try testing.expectEqual(@as(u32, 0), mask.scaledRadius(0, 1));
    // Three boxes of b have the variance b(b + 1).
    try testing.expectEqual(@as(u32, 10), mask.blurRadius(@sqrt(110.0), 1));
    try testing.expectEqual(@as(u32, 0), mask.blurRadius(0.4, 1));
    try testing.expectEqual(@as(u32, 1), mask.blurRadius(1.4, 1));
}

/// A picture with a dark left half and a bright right half, edge at column `edge`.
fn halves(gpa: std.mem.Allocator, w: u32, h: u32, edge: u32) !core.Image {
    var img = try core.Image.init(gpa, w, h);
    for (0..h) |y| for (0..w) |x| {
        const v: f32 = if (x < edge) 0.02 else 0.8;
        img.pixels[y * w + x] = .{ v, v, v, 1 };
    };
    return img;
}

test "a luminance range picks the bright half; no parts is the whole picture" {
    const gpa = testing.allocator;
    var img = try halves(gpa, 40, 10, 20);
    defer img.deinit(gpa);
    const out = try gpa.alloc(f32, img.pixels.len);
    defer gpa.free(out);
    const bright: []const mask.Part = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } }};
    try mask.evaluate(gpa, testing.io, img, .{ .parts = bright }, &.{}, 1, mask.Place.whole(img.width, img.height), out);
    for (0..10) |y| for (0..40) |x| try testing.expectEqual(@as(f32, if (x < 20) 0 else 1), out[y * 40 + x]);
    try mask.evaluate(gpa, testing.io, img, .{ .parts = &.{} }, &.{}, 1, mask.Place.whole(img.width, img.height), out);
    for (out) |v| try testing.expectEqual(@as(f32, 1), v);

    // A plane intersected: only where both are.
    const plane = try gpa.alloc(f32, img.pixels.len);
    defer gpa.free(plane);
    for (plane, 0..) |*v, i| v.* = if (i / 40 < 5) 1 else 0; // the top half
    const both: []const mask.Part = &.{ bright[0], .{ .op = .intersect, .source = .{ .plane = 0 } } };
    try mask.evaluate(gpa, testing.io, img, .{ .parts = both }, &.{plane}, 1, mask.Place.whole(img.width, img.height), out);
    for (0..10) |y| for (0..40) |x| try testing.expectEqual(@as(f32, if (x >= 20 and y < 5) 1 else 0), out[y * 40 + x]);
}

test "feather: the mask's edge moves to the picture's" {
    const gpa = testing.allocator;
    // The picture's edge at 20; the mask's (drawn badly) at 24.
    var img = try halves(gpa, 48, 12, 20);
    defer img.deinit(gpa);
    const parts: []const mask.Part = &.{.{ .op = .add, .source = .{ .plane = 0 } }};
    const plane = try gpa.alloc(f32, img.pixels.len);
    defer gpa.free(plane);
    for (plane, 0..) |*v, i| v.* = if (i % 48 >= 24) 1 else 0;
    const out = try gpa.alloc(f32, img.pixels.len);
    defer gpa.free(out);
    try mask.evaluate(gpa, testing.io, img, .{ .parts = parts, .refine = .{ .feather = 8 } }, &.{plane}, 1, mask.Place.whole(img.width, img.height), out);
    const row = out[6 * 48 ..][0..48];
    // It now jumps where the picture does, and stays off on the dark side.
    try testing.expect(row[20] - row[19] > 0.3);
    for (0..20) |x| try testing.expect(row[x] < 0.05);
    for (20..24) |x| try testing.expect(row[x] > 0.4);
    for (row) |v| try testing.expect(v >= 0 and v <= 1);
    // A blur alone spreads it evenly around its own edge instead.
    try mask.evaluate(gpa, testing.io, img, .{ .parts = parts, .refine = .{ .blur = 3 } }, &.{plane}, 1, mask.Place.whole(img.width, img.height), out);
    try testing.expect(out[6 * 48 + 21] < 0.25);
    try testing.expect(out[6 * 48 + 23] > 0.3 and out[6 * 48 + 23] < 0.5);
    try testing.expect(out[6 * 48 + 24] > 0.5 and out[6 * 48 + 24] < 0.7);
    for (out[6 * 48 ..][0..47], out[6 * 48 + 1 ..][0..47]) |a, b| try testing.expect(b >= a - 1e-6);
}

test "exposure through a mask, at an opacity" {
    const gpa = testing.allocator;
    var img = try core.Image.init(gpa, 4, 1);
    defer img.deinit(gpa);
    for (img.pixels) |*p| p.* = .{ 0.1, 0.2, 0.3, 0.5 };
    const m = [_]f32{ 0, 0.5, 1, 1 };
    try mask.applyExposure(testing.io, img, &m, 4, 1);
    const got = [4][4]f32{ img.pixels[0], img.pixels[1], img.pixels[2], img.pixels[3] };
    try testing.expectApproxEqAbs(@as(f32, 0.1), got[0][0], 1e-7);
    try testing.expectApproxEqAbs(@as(f32, 0.25), got[1][0], 1e-7);
    try testing.expectApproxEqAbs(@as(f32, 0.4), got[2][0], 1e-7);
    try testing.expectEqual(@as(f32, 0.5), got[3][3]);
    for (img.pixels) |*p| p.* = .{ 0.1, 0.2, 0.3, 0.5 };
    try mask.applyExposure(testing.io, img, null, 4, 0.5);
    try testing.expectApproxEqAbs(@as(f32, 0.25), img.pixels[0][0], 1e-7);
}

test "a mask shown: the picture a dim grey, yellow over it by the weight" {
    const gpa = testing.allocator;
    var img = try core.Image.init(gpa, 2, 1);
    defer img.deinit(gpa);
    for (img.pixels) |*p| p.* = .{ 0.4, 0.2, 0.1, 0.5 };
    const m = [_]f32{ 0, 1 };
    const o = mask.overlay;
    try mask.applyMatrix(testing.io, img, null, o.grey, @splat(0), 1);
    const g = img.pixels[0];
    // A grey: the three alike, half the luminance.
    try testing.expectApproxEqAbs(g[0], g[1], 1e-7);
    try testing.expectApproxEqAbs(g[0], g[2], 1e-7);
    try testing.expectApproxEqAbs(0.5 * mask.luminance(.{ 0.4, 0.2, 0.1, 0 }), g[0], 1e-6);
    try mask.applyMatrix(testing.io, img, &m, .{ .cols = @splat(@splat(0)) }, o.yellow, o.strength);
    try testing.expectEqual(g, img.pixels[0]);
    const y = img.pixels[1];
    inline for (0..3) |c| try testing.expectApproxEqAbs(g[c] + (o.yellow[c] - g[c]) * o.strength, y[c], 1e-6);
    try testing.expectEqual(@as(f32, 0.5), y[3]);
}

test "refining fails cleanly when memory runs out" {
    const Run = struct {
        fn run(gpa: std.mem.Allocator) !void {
            var img = try halves(gpa, 16, 8, 8);
            defer img.deinit(gpa);
            const out = try gpa.alloc(f32, img.pixels.len);
            defer gpa.free(out);
            try mask.evaluate(gpa, testing.io, img, .{ .parts = &.{}, .refine = .{ .feather = 2, .blur = 1, .contrast = 0.5 } }, &.{}, 1, mask.Place.whole(img.width, img.height), out);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{});
}

test "a gradient: nothing before its first point, all past its second, eased between" {
    // A vertical gradient on a 10 × 100 picture, from y = 80 % up to y = 20 %.
    const d = mask.drawn(.{ .gradient = .{ .from = .{ 0.5, 0.8 }, .to = .{ 0.5, 0.2 } } }, mask.Place.whole(10, 100));
    const at = struct {
        fn f(dd: mask.Drawn, x: u32, y: u32) f32 {
            return mask.shapeWeight(dd.kind == .ellipse, dd.a[0], dd.a[1], dd.a[2], dd.a[3], dd.a[4], dd.a[5], dd.feather, x, y);
        }
    }.f;
    try testing.expectEqual(@as(f32, 0), at(d, 5, 99));
    try testing.expectEqual(@as(f32, 0), at(d, 0, 80));
    try testing.expectEqual(@as(f32, 1), at(d, 9, 19));
    try testing.expectEqual(@as(f32, 1), at(d, 5, 0));
    // Half way is y = 50, between pixels 49 and 50 (centres 49.5 and 50.5).
    try testing.expectApproxEqAbs(@as(f32, 0.5), (at(d, 3, 49) + at(d, 3, 50)) / 2, 1e-5);
    // The same along a row, rising row by row.
    var last: f32 = -1;
    var y: u32 = 99;
    while (y > 0) : (y -= 1) {
        const v = at(d, 2, y);
        try testing.expectEqual(v, at(d, 7, y));
        try testing.expect(v >= last);
        last = v;
    }
}

test "an ellipse: full inside, gone past its soft edge, turned by its angle, round on any picture" {
    const at = struct {
        fn f(dd: mask.Drawn, x: u32, y: u32) f32 {
            return mask.shapeWeight(dd.kind == .ellipse, dd.a[0], dd.a[1], dd.a[2], dd.a[3], dd.a[4], dd.a[5], dd.feather, x, y);
        }
    }.f;
    // A circle of radius 0.1 of the longer side (20 px on 200 × 100), centred at (100, 50).
    const circle = mask.drawn(.{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.1, 0.1 }, .feather = 0.5 } }, mask.Place.whole(200, 100));
    try testing.expectEqual(@as(f32, 1), at(circle, 100, 50));
    try testing.expectEqual(@as(f32, 1), at(circle, 117, 50));
    try testing.expectEqual(@as(f32, 1), at(circle, 99, 67)); // as far up as across: round
    try testing.expect(at(circle, 124, 50) > 0 and at(circle, 124, 50) < 1);
    try testing.expectEqual(@as(f32, 0), at(circle, 131, 50)); // past 1.5 × the radius
    try testing.expectEqual(@as(f32, 0), at(circle, 99, 81));
    // A hard edge.
    const hard = mask.drawn(.{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.1, 0.1 }, .feather = 0 } }, mask.Place.whole(200, 100));
    try testing.expectEqual(@as(f32, 1), at(hard, 119, 49));
    try testing.expectEqual(@as(f32, 0), at(hard, 121, 50));
    // Long across, short up; turned a quarter clockwise it is long up instead.
    const wide = mask.Shape{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.2, 0.05 }, .feather = 0 } };
    const flat = mask.drawn(wide, mask.Place.whole(200, 200));
    try testing.expectEqual(@as(f32, 1), at(flat, 130, 99));
    try testing.expectEqual(@as(f32, 0), at(flat, 99, 130));
    var turned = wide;
    turned.ellipse.angle = 90;
    const up = mask.drawn(turned, mask.Place.whole(200, 200));
    try testing.expectEqual(@as(f32, 0), at(up, 130, 99));
    try testing.expectEqual(@as(f32, 1), at(up, 99, 130));
    // 45° clockwise: along the diagonal down to the right (y grows downwards).
    turned.ellipse.angle = 45;
    const diag = mask.drawn(turned, mask.Place.whole(200, 200));
    try testing.expectEqual(@as(f32, 1), at(diag, 125, 125));
    try testing.expectEqual(@as(f32, 0), at(diag, 125, 74));
}

test "a path: its pieces, full inside any loop, fading over its feather outside" {
    const gpa = testing.allocator;
    // A square from (0.25, 0.25) to (0.75, 0.75) of a 200 × 100 picture: 100 × 50 pixels.
    const square = [_]mask.PathNode{ .{ .at = .{ 0.25, 0.25 } }, .{ .at = .{ 0.75, 0.25 } }, .{ .at = .{ 0.75, 0.75 } }, .{ .at = .{ 0.25, 0.75 } } };
    try testing.expectEqual(@as(usize, 4), mask.flatLen(&square));
    var segs: [4]core.Pixel = undefined;
    mask.flatten(&square, &segs);
    try testing.expectEqual(core.Pixel{ 0.75, 0.75, 0.25, 0.75 }, segs[2]);
    const at = struct {
        fn f(dd: mask.Drawn, x: u32, y: u32) f32 {
            const v: struct { v: []const core.Pixel } = .{ .v = dd.segments };
            return mask.pathWeight(v, 0, @intCast(dd.segments.len), dd.a[0], dd.a[1], dd.a[2], dd.a[3], dd.a[4], dd.a[5], dd.scale[0], dd.scale[1], dd.box[0], dd.box[1], dd.box[2], dd.box[3], dd.feather, x, y);
        }
    }.f;
    // Feather 0.05 of the longer side: 10 pixels.
    const d = mask.drawn(.{ .path = .{ .segments = &segs, .feather = 0.05 } }, mask.Place.whole(200, 100));
    try testing.expectEqual(@as(f32, 1), at(d, 100, 50));
    try testing.expectEqual(@as(f32, 1), at(d, 50, 25));
    try testing.expectEqual(@as(f32, 1), at(d, 149, 74));
    const half = at(d, 154, 50); // 5 pixels out (centre 154.5: 4.5)
    try testing.expect(half > 0.4 and half < 0.7);
    try testing.expectEqual(@as(f32, 0), at(d, 161, 50));
    try testing.expectEqual(@as(f32, 0), at(d, 100, 90));
    try testing.expectEqual(@as(f32, 0), at(d, 0, 0)); // outside the box
    // A hard edge.
    const hard = mask.drawn(.{ .path = .{ .segments = &segs, .feather = 0 } }, mask.Place.whole(200, 100));
    try testing.expectEqual(@as(f32, 1), at(hard, 50, 50));
    try testing.expectEqual(@as(f32, 0), at(hard, 49, 50));

    // Curved: a circle-like path of four smooth nodes is round, its pieces many.
    const k: f32 = 0.5523 * 0.2;
    const round = [_]mask.PathNode{
        .{ .at = .{ 0.7, 0.5 }, .in = .{ 0, -k }, .out = .{ 0, k } },
        .{ .at = .{ 0.5, 0.7 }, .in = .{ k, 0 }, .out = .{ -k, 0 } },
        .{ .at = .{ 0.3, 0.5 }, .in = .{ 0, k }, .out = .{ 0, -k } },
        .{ .at = .{ 0.5, 0.3 }, .in = .{ -k, 0 }, .out = .{ k, 0 } },
    };
    const n = mask.flatLen(&round);
    try testing.expect(n >= 16 and n <= 4 * mask.max_pieces);
    const flat = try gpa.alloc(core.Pixel, n);
    defer gpa.free(flat);
    mask.flatten(&round, flat);
    const c = mask.drawn(.{ .path = .{ .segments = flat, .feather = 0 } }, mask.Place.whole(100, 100));
    try testing.expectEqual(@as(f32, 1), at(c, 50, 50));
    try testing.expectEqual(@as(f32, 1), at(c, 63, 63)); // inside the circle of radius 20 (18.4)
    try testing.expectEqual(@as(f32, 0), at(c, 66, 66)); // beyond it (22.6), inside the box
    try testing.expectEqual(@as(f32, 1), at(c, 69, 50));
    try testing.expectEqual(@as(f32, 0), at(c, 71, 50));

    // A figure of eight crossing itself: both loops inside (and the crossing).
    const eight = [_]mask.PathNode{ .{ .at = .{ 0.1, 0.1 } }, .{ .at = .{ 0.9, 0.9 } }, .{ .at = .{ 0.9, 0.1 } }, .{ .at = .{ 0.1, 0.9 } } };
    var es: [4]core.Pixel = undefined;
    mask.flatten(&eight, &es);
    const e = mask.drawn(.{ .path = .{ .segments = &es, .feather = 0 } }, mask.Place.whole(100, 100));
    try testing.expectEqual(@as(f32, 1), at(e, 20, 50));
    try testing.expectEqual(@as(f32, 1), at(e, 80, 50));
    try testing.expectEqual(@as(f32, 0), at(e, 50, 20));

    // A view of the right half at half size: the same spot of the photo.
    const place: mask.Place = .{ .m = .{ 2, 0, 101, 0, 2, 1 }, .size = .{ 200, 100 }, .scale = 0.5 };
    const v = mask.drawn(.{ .path = .{ .segments = &segs, .feather = 0 } }, place);
    try testing.expectEqual(@as(f32, 1), at(v, 0, 20)); // the photo's (101, 41)
    try testing.expectEqual(@as(f32, 0), at(v, 30, 20)); // (161, 41)
}

test "a path on the CPU: each row reads only the segments near it, the weights exactly those of all of them" {
    const gpa = testing.allocator;
    var img = try halves(gpa, 300, 200, 150);
    defer img.deinit(gpa);
    // A wobbly lasso of 64 smooth nodes, and a second path crossing it.
    var nodes: [64]mask.PathNode = undefined;
    for (&nodes, 0..) |*n, i| {
        const t = 2 * std.math.pi * @as(f32, @floatFromInt(i)) / 64;
        const r = 0.3 + 0.05 * @sin(5 * t);
        n.* = .{ .at = .{ 0.5 + r * @cos(t), 0.5 + r * @sin(t) }, .in = .{ 0.01 * @sin(t), -0.01 * @cos(t) }, .out = .{ -0.01 * @sin(t), 0.01 * @cos(t) } };
    }
    const segs = try gpa.alloc(core.Pixel, mask.flatLen(&nodes));
    defer gpa.free(segs);
    mask.flatten(&nodes, segs);
    const tri = [_]mask.PathNode{ .{ .at = .{ 0.1, 0.9 } }, .{ .at = .{ 0.9, 0.85 } }, .{ .at = .{ 0.5, 0.05 } } };
    var tri_segs: [3]core.Pixel = undefined;
    mask.flatten(&tri, &tri_segs);
    const parts: []const mask.Part = &.{
        .{ .op = .add, .source = .{ .shape = .{ .path = .{ .segments = segs, .feather = 0.04 } } } },
        .{ .op = .subtract, .source = .{ .shape = .{ .path = .{ .segments = &tri_segs, .feather = 0 } } } },
    };
    for ([_]mask.Place{
        mask.Place.whole(img.width, img.height),
        // A part at half size, and a quarter turn (read whole).
        .{ .m = .{ 2, 0, 41, 0, 2, 21 }, .size = .{ 600, 400 }, .scale = 0.5 },
        .{ .m = .{ 0, -1, 299.5, 1, 0, 0.5 }, .size = .{ 300, 200 } },
    }) |place| {
        const out = try gpa.alloc(f32, img.pixels.len);
        defer gpa.free(out);
        try mask.evaluate(gpa, testing.io, img, .{ .parts = parts }, &.{}, 1, place, out);
        const a = mask.drawn(parts[0].source.shape, place);
        const b = mask.drawn(parts[1].source.shape, place);
        var inside: usize = 0;
        for (out, 0..) |got, i| {
            const x: u32 = @intCast(i % img.width);
            const y: u32 = @intCast(i / img.width);
            const all = struct {
                fn of(dd: mask.Drawn, xx: u32, yy: u32) f32 {
                    const v: struct { v: []const core.Pixel } = .{ .v = dd.segments };
                    return mask.pathWeight(v, 0, @intCast(dd.segments.len), dd.a[0], dd.a[1], dd.a[2], dd.a[3], dd.a[4], dd.a[5], dd.scale[0], dd.scale[1], dd.box[0], dd.box[1], dd.box[2], dd.box[3], dd.feather, xx, yy);
                }
            }.of;
            const want = mask.combine(mask.combine(mask.start(.add), all(a, x, y), .add), all(b, x, y), .subtract);
            try testing.expectEqual(want, got);
            inside += @intFromBool(got == 1);
        }
        try testing.expect(inside > 100);
    }
}

test "shapes combine with ranges in a mask" {
    const gpa = testing.allocator;
    var img = try halves(gpa, 40, 10, 20);
    defer img.deinit(gpa);
    const out = try gpa.alloc(f32, img.pixels.len);
    defer gpa.free(out);
    // The bright half, less a hard circle on its middle.
    const parts: []const mask.Part = &.{
        .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } },
        .{ .op = .subtract, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.75, 0.5 }, .radii = .{ 0.05, 0.05 }, .feather = 0 } } } },
    };
    try mask.evaluate(gpa, testing.io, img, .{ .parts = parts }, &.{}, 1, mask.Place.whole(40, 10), out);
    try testing.expectEqual(@as(f32, 0), out[5 * 40 + 30]);
    try testing.expectEqual(@as(f32, 1), out[5 * 40 + 37]);
    try testing.expectEqual(@as(f32, 0), out[5 * 40 + 10]);
}

test "a sample: the span of most of its lightness and chroma; a hue only when most have one" {
    var px: [100]Pixel = undefined;
    var work: [100]f32 = undefined;
    // Greys from dark to mid: no hue.
    for (&px, 0..) |*p, i| {
        const v = 0.02 + 0.002 * @as(f32, @floatFromInt(i));
        p.* = .{ v, v, v, 1 };
    }
    const g = mask.sampled(&px, 1, &work).?;
    try testing.expectEqual(null, g.hue);
    try testing.expect(g.lightness[0] < g.lightness[1]);
    // The ends left out: 5 of each side.
    try testing.expectApproxEqAbs(mask.channelValue(px[5], .luminance), g.lightness[0], 1e-4);
    try testing.expectApproxEqAbs(mask.channelValue(px[94], .luminance), g.lightness[1], 1e-4);
    try testing.expect(g.chroma[1] < 1);
    // Prescaled: brighter.
    try testing.expect(mask.sampled(&px, 4, &work).?.lightness[0] > g.lightness[0]);
    try testing.expectEqual(null, mask.sampled(&.{}, 1, &work));
}

test "a sample of reds on both sides of 0 degrees gives an arc across it" {
    var px: [40]Pixel = undefined;
    var work: [40]f32 = undefined;
    // From red (Oklab's hue near 30 degrees) towards magenta (near 330) in steps.
    for (&px, 0..) |*p, i| {
        const f = @as(f32, @floatFromInt(i)) / 39;
        p.* = .{ 0.4, 0.02, 0.3 * f, 1 };
    }
    var lo: f32 = 360;
    var hi: f32 = 0;
    for (px) |p| {
        const h = mask.channelValue(p, .hue);
        const u = if (h > 180) h - 360 else h;
        lo = @min(lo, u);
        hi = @max(hi, u);
    }
    // The colours do cross 0.
    try testing.expect(lo < 0 and hi > 0);
    const s = mask.sampled(&px, 1, &work).?;
    const h = s.hue.?;
    try testing.expect(h[0] > 180 and h[0] < 360);
    try testing.expect(h[1] > 360 and h[1] - h[0] < 90);
}
