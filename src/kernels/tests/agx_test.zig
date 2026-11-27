const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const agx = @import("../agx.zig");
const Pixel = core.Pixel;

fn sdr(rgb: [3]f64) [3]f64 {
    return agx.exact(rgb);
}

fn fast(rgb: [3]f32) [3]f32 {
    const out: [4]f32 = agx.toSrgb(.{ rgb[0], rgb[1], rgb[2], 0.7 });
    return .{ out[0], out[1], out[2] };
}

test "the constants are what their definitions say" {
    // 10 stops below an 18 % grey and 6.5 above.
    try testing.expectApproxEqAbs(@log2(0.18) - 10, agx.min_ev, 1e-5);
    try testing.expectApproxEqAbs(@log2(0.18) + 6.5, agx.max_ev, 1e-5);
    // Both matrices keep white white.
    for ([_]core.Mat3{ agx.inset, agx.outset }) |m| {
        for (m.apply(.{ 1, 1, 1 })) |v| try testing.expectApproxEqAbs(@as(f64, 1), v, 1e-12);
    }
}

test "the sigmoid goes from 0 to 1, passing near the middle for a mid grey" {
    // Through the exact chain with the matrices out of the way: a grey at the range's ends.
    const bottom = sdr(.{ 1e-9, 1e-9, 1e-9 });
    const top = sdr(.{ 1e9, 1e9, 1e9 });
    for (bottom) |v| try testing.expect(v < 0.001);
    for (top) |v| try testing.expect(v > 0.99 and v <= 1);
    // 18 % grey is at 10 / 16.5 of the range: it lands near the middle of the display range.
    const grey = sdr(.{ 0.18, 0.18, 0.18 });
    for (grey) |v| try testing.expect(v > 0.45 and v < 0.55);
}

test "a grey stays grey, rises with the light, and stays in range" {
    var last: f64 = -1;
    var x: f64 = 1e-6;
    while (x < 1e4) : (x *= 1.01) {
        const o = sdr(.{ x, x, x });
        try testing.expect(@abs(o[0] - o[1]) < 1e-12 and @abs(o[1] - o[2]) < 1e-12);
        try testing.expect(o[0] >= last);
        try testing.expect(o[0] >= 0 and o[0] <= 1);
        last = o[0];
    }
}

test "the pixel form stays within its stated error of the exact one" {
    // Neutrals over the whole range, and saturated colours of every kind, including ones
    // outside the gamut (negative) and far too bright.
    var worst: f64 = 0;
    var prng: std.Random.DefaultPrng = .init(5);
    const r = prng.random();
    var i: usize = 0;
    while (i < 200_000) : (i += 1) {
        var v: [3]f32 = undefined;
        if (i % 4 == 0) {
            const g = std.math.exp2(r.float(f32) * 30 - 18);
            v = .{ g, g, g };
        } else for (&v) |*c| {
            c.* = std.math.exp2(r.float(f32) * 24 - 14) * (if (i % 7 == 0 and r.boolean()) @as(f32, -0.2) else 1);
        }
        const got = fast(v);
        const want = sdr(.{ v[0], v[1], v[2] });
        for (got, want) |g, w| {
            try testing.expect(g >= 0 and g <= 1);
            worst = @max(worst, @abs(@as(f64, g) - w));
        }
    }
    try testing.expect(worst <= agx.max_absolute_error);
}

test "a bright saturated light goes toward white, a dim one keeps its colour" {
    // Red at four stops over grey, and at two stops under.
    const bright = sdr(.{ 12, 0.2, 0.2 });
    const dim = sdr(.{ 0.05, 0.004, 0.004 });
    try testing.expect(bright[1] > dim[1] + 0.2); // the other channels fill in as the light rises
    try testing.expect(bright[0] > bright[1] and dim[0] > dim[1]);
    // Pure white-ish blown light is not left tinted.
    const blown = sdr(.{ 200, 40, 40 });
    try testing.expect(blown[1] > 0.5);
}

test "colours outside the gamut, huge values and black stay finite and in range" {
    for ([_][3]f32{ .{ -1, 0.5, 2 }, .{ 0, 0, 0 }, .{ 1e30, 0, 0 }, .{ -1e5, -1e5, -1e5 }, .{ 1e-30, 1e-30, 1e-30 }, .{ 3, -2, 0.001 } }) |v| {
        const o = fast(v);
        for (o) |c| try testing.expect(std.math.isFinite(c) and c >= 0 and c <= 1);
    }
    const black = fast(.{ 0, 0, 0 });
    for (black) |c| try testing.expect(c < 0.001);
}

test "alpha is kept, on a pixel and on an image" {
    const p: [4]f32 = agx.toSrgb(.{ 0.2, 0.4, 0.1, 0.37 });
    try testing.expectEqual(@as(f32, 0.37), p[3]);
    const gpa = testing.allocator;
    var image = try core.Image.init(gpa, 61, 45);
    defer image.deinit(gpa);
    image.view().fill(.{ 0.18, 0.18, 0.18, 0.25 });
    try agx.apply(testing.io, image, .{});
    const px: [4]f32 = image.row(44)[60];
    try testing.expectEqual(@as(f32, 0.25), px[3]);
    const want = sdr(.{ 0.18, 0.18, 0.18 });
    for (0..3) |k| try testing.expectApproxEqAbs(@as(f32, @floatCast(want[k])), px[k], 2e-5);
}

fn fastLook(rgb: [3]f32, l: agx.Look) [3]f32 {
    const out: [4]f32 = agx.toSrgbLook(.{ rgb[0], rgb[1], rgb[2], 0.7 }, l.kernel());
    return .{ out[0], out[1], out[2] };
}

test "the look's pixel form stays within its stated error of the exact one" {
    var worst: f64 = 0;
    var prng: std.Random.DefaultPrng = .init(11);
    const r = prng.random();
    var i: usize = 0;
    while (i < 200_000) : (i += 1) {
        const l: agx.Look = .{
            .contrast = std.math.exp2(r.float(f32) * 2 - 1),
            .pivot = r.float(f32) * 6 - 3,
            .saturation = r.float(f32) * 2,
        };
        var v: [3]f32 = undefined;
        if (i % 4 == 0) {
            const g = std.math.exp2(r.float(f32) * 30 - 18);
            v = .{ g, g, g };
        } else for (&v) |*c| {
            c.* = std.math.exp2(r.float(f32) * 24 - 14) * (if (i % 7 == 0 and r.boolean()) @as(f32, -0.2) else 1);
        }
        const got = fastLook(v, l);
        const want = agx.exactLook(.{ v[0], v[1], v[2] }, l);
        for (got, want) |g, w| {
            try testing.expect(g >= 0 and g <= 1);
            worst = @max(worst, @abs(@as(f64, g) - w));
        }
    }
    try testing.expect(worst <= agx.max_look_error);
}

test "contrast keeps black, white and the pivot, and moves the tones apart around it" {
    for ([_]f32{ -2, 0, 1.5 }) |pivot| {
        for ([_]f32{ 0.5, 0.8, 1.25, 2 }) |a| {
            const k = (agx.Look{ .contrast = a, .pivot = pivot }).kernel();
            const shape = struct {
                fn f(y: f32, kk: agx.LookKernel) f32 {
                    return agx.look(.{ y, y, y, 0 }, kk)[0];
                }
            }.f;
            try testing.expectEqual(@as(f32, 0), shape(0, k));
            try testing.expectApproxEqAbs(@as(f32, 1), shape(1, k), 1e-6);
            try testing.expectApproxEqAbs(k.pivot, shape(k.pivot, k), 1e-6);
            // The slope at the pivot is the contrast, from both sides.
            const h = 1e-3;
            try testing.expectApproxEqRel(a, (shape(k.pivot, k) - shape(k.pivot - h, k)) / h, 0.01);
            try testing.expectApproxEqRel(a, (shape(k.pivot + h, k) - shape(k.pivot, k)) / h, 0.01);
            // More contrast: shadows darker, highlights lighter; less: the other way round.
            const dark = shape(k.pivot / 2, k);
            const light = shape((1 + k.pivot) / 2, k);
            if (a > 1) {
                try testing.expect(dark < k.pivot / 2 and light > (1 + k.pivot) / 2);
            } else {
                try testing.expect(dark > k.pivot / 2 and light < (1 + k.pivot) / 2);
            }
            // A grey ramp stays a ramp.
            var last: f32 = -1;
            var y: f32 = 0;
            while (y <= 1) : (y += 1.0 / 4096.0) {
                const o = shape(y, k);
                try testing.expect(o >= last);
                last = o;
            }
        }
    }
}

test "the pivot's grey comes out as AgX's own" {
    for ([_]f32{ -3, -1, 0, 2.5 }) |pivot| {
        const g = 0.18 * std.math.exp2(pivot);
        const own = sdr(.{ g, g, g });
        const shaped = agx.exactLook(.{ g, g, g }, .{ .contrast = 1.7, .pivot = pivot });
        // The matrices keep a grey grey to within rounding, which the contrast magnifies.
        for (own, shaped) |o, s| try testing.expectApproxEqAbs(o, s, 1e-7);
    }
}

test "saturation 0 is black and white, more saturation is more colour, greys stay grey" {
    const colour = [3]f64{ 0.3, 0.12, 0.05 };
    const none = agx.exactLook(colour, .{ .saturation = 0 });
    try testing.expectApproxEqAbs(none[0], none[1], 1e-6);
    try testing.expectApproxEqAbs(none[1], none[2], 1e-6);
    const own = sdr(colour);
    const more = agx.exactLook(colour, .{ .saturation = 1.5 });
    try testing.expect(more[0] - more[2] > own[0] - own[2]);
    const grey = agx.exactLook(.{ 0.4, 0.4, 0.4 }, .{ .saturation = 2, .contrast = 1.3 });
    try testing.expectApproxEqAbs(grey[0], grey[1], 1e-9);
    try testing.expectApproxEqAbs(grey[1], grey[2], 1e-9);
}

test "the neutral look is AgX's own, bit for bit; a look on an image is the pixel form" {
    const gpa = testing.allocator;
    var image = try core.Image.init(gpa, 37, 29);
    defer image.deinit(gpa);
    var prng: std.Random.DefaultPrng = .init(3);
    const r = prng.random();
    for (image.pixels) |*p| p.* = .{ r.float(f32) * 2, r.float(f32), r.float(f32) * 0.5, 0.5 };
    const copy = try gpa.dupe(core.Pixel, image.pixels);
    defer gpa.free(copy);
    try agx.apply(testing.io, image, .{});
    for (image.pixels, copy) |got, in| try testing.expectEqual(agx.toSrgb(in), got);
    try testing.expect((agx.Look{}).isNeutral());
    const l: agx.Look = .{ .contrast = 1.4, .saturation = 0.6, .pivot = -0.5 };
    @memcpy(image.pixels, copy);
    try agx.apply(testing.io, image, l);
    for (image.pixels, copy) |got, in| try testing.expectEqual(agx.toSrgbLook(in, l.kernel()), got);
}

test "a look keeps odd values finite and in range" {
    for ([_][3]f32{ .{ -1, 0.5, 2 }, .{ 0, 0, 0 }, .{ 1e30, 0, 0 }, .{ -1e5, -1e5, -1e5 }, .{ 1e-30, 1e-30, 1e-30 }, .{ 3, -2, 0.001 } }) |v| {
        for ([_]agx.Look{ .{ .contrast = 2, .saturation = 2, .pivot = 3 }, .{ .contrast = 0.5, .saturation = 0, .pivot = -3 } }) |l| {
            for (fastLook(v, l)) |c| try testing.expect(std.math.isFinite(c) and c >= 0 and c <= 1);
        }
    }
}
