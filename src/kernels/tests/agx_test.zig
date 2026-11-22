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
    try agx.apply(testing.io, image);
    const px: [4]f32 = image.row(44)[60];
    try testing.expectEqual(@as(f32, 0.25), px[3]);
    const want = sdr(.{ 0.18, 0.18, 0.18 });
    for (0..3) |k| try testing.expectApproxEqAbs(@as(f32, @floatCast(want[k])), px[k], 2e-5);
}
