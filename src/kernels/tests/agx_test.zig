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
    try agx.apply(testing.io, image, .{}, null);
    const px: [4]f32 = image.row(44)[60];
    try testing.expectEqual(@as(f32, 0.25), px[3]);
    const want = sdr(.{ 0.18, 0.18, 0.18 });
    for (0..3) |k| try testing.expectApproxEqAbs(@as(f32, @floatCast(want[k])), px[k], 2e-5);
}

fn fastLook(rgb: [3]f32, l: agx.Look) [3]f32 {
    const k: agx.Push = .init(0, l);
    const out: [4]f32 = agx.toSrgbWith(.{ rgb[0], rgb[1], rgb[2], 0.7 }, &k);
    return .{ out[0], out[1], out[2] };
}

/// A look with every field drawn within the module's ranges.
fn randomLook(r: std.Random) agx.Look {
    return .{
        .white = 0.5 + r.float(f32) * 19.5,
        .black = -20 + r.float(f32) * 19.5,
        .scaling = r.float(f32) * 1.5 - 0.5,
        .contrast = std.math.exp2(r.float(f32) * 2 - 1),
        .pivot = r.float(f32) * 6 - 3,
        .pivot_output = r.float(f32) * 4 - 2,
        .toe = 0.5 + r.float(f32) * 9.5,
        .shoulder = 0.5 + r.float(f32) * 9.5,
        .toe_start = r.float(f32),
        .shoulder_start = r.float(f32),
        .target_black = r.float(f32) * 0.15,
        .target_white = 0.2 + r.float(f32) * 0.8,
        .saturation = r.float(f32) * 2,
        .brightness = std.math.exp2(r.float(f32) * 2 - 1),
        .hue = if (r.boolean()) r.float(f32) else 0,
    };
}

fn randomLight(r: std.Random, i: usize) [3]f32 {
    var v: [3]f32 = undefined;
    if (i % 4 == 0) {
        const g = std.math.exp2(r.float(f32) * 30 - 18);
        v = .{ g, g, g };
    } else for (&v) |*c| {
        c.* = std.math.exp2(r.float(f32) * 24 - 14) * (if (i % 7 == 0 and r.boolean()) @as(f32, -0.2) else 1);
    }
    return v;
}

test "the look's pixel form stays within its stated error of the exact one" {
    var worst: f64 = 0;
    var prng: std.Random.DefaultPrng = .init(11);
    const r = prng.random();
    var i: usize = 0;
    while (i < 200_000) : (i += 1) {
        const l = randomLook(r);
        const v = randomLight(r, i);
        const got = fastLook(v, l);
        const want = agx.exactLook(.{ v[0], v[1], v[2] }, l);
        for (got, want) |g, w| {
            try testing.expect(g >= 0 and g <= 1);
            worst = @max(worst, @abs(@as(f64, g) - w));
        }
    }
    try testing.expect(worst <= agx.max_look_error);
}

test "the curve at its own powers stays within two 8-bit steps of the polynomial" {
    // Anything but the defaults takes the curve: moving a control must not jump the picture.
    const d = (agx.Look{}).derive();
    var worst: f64 = 0;
    var x: f64 = -14;
    while (x < 8) : (x += 1.0 / 64.0) {
        const v = 0.18 * std.math.exp2(x);
        worst = @max(worst, @abs(d.ofLight(v) - std.math.clamp(agx.formedGrey(v), 0, 1)));
    }
    try testing.expect(worst < 0.0066);
    try testing.expect(!(agx.Look{ .contrast = 1.0001 }).ownCurve());
    try testing.expect((agx.Look{ .saturation = 1.2 }).ownCurve());
}

test "the curve goes through the pivot at its slope, from black to white, never down" {
    var prng: std.Random.DefaultPrng = .init(21);
    const r = prng.random();
    for (0..400) |_| {
        const l = randomLook(r);
        const d = l.derive();
        try testing.expectApproxEqAbs(d.pivot_y, d.at(d.pivot_x), 1e-9);
        const h = 1e-6;
        const left = (d.at(d.pivot_x) - d.at(d.pivot_x - h)) / h;
        const right = (d.at(d.pivot_x + h) - d.at(d.pivot_x)) / h;
        if (d.pivot_x - h > d.toe_x or d.toe_x == d.pivot_x) try testing.expectApproxEqRel(d.slope, right, 1e-3);
        if (d.pivot_y > d.black + 0.01 and d.pivot_y < d.white - 0.01 and d.pivot_x > 0.01 and d.pivot_x < 0.99) {
            try testing.expect(left > 0 and right > 0);
        }
        try testing.expectApproxEqAbs(d.black, d.at(0), 2e-3);
        try testing.expectApproxEqAbs(d.white, d.at(1), 2e-3);
        var last: f64 = -1;
        var x: f64 = 0;
        while (x <= 1) : (x += 1.0 / 2048.0) {
            const y = d.at(x);
            try testing.expect(std.math.isFinite(y) and y >= last - 1e-9);
            last = y;
        }
    }
}

test "a narrower range keeps the mid grey and brings the white in" {
    const own = (agx.Look{ .contrast = 1.0001 }).derive();
    const narrow = (agx.Look{ .white = 3, .black = -7 }).derive();
    try testing.expectApproxEqAbs(own.ofLight(0.18), narrow.ofLight(0.18), 1e-3);
    // 3 stops over grey is the top now, and the top of the range reaches white.
    try testing.expect(narrow.ofLight(0.18 * 8.0) > 0.99);
    try testing.expect(own.ofLight(0.18 * 8.0) < 0.95);
    try testing.expect(narrow.ofLight(0.18 / 128.0) < 0.002);
    // Scaling widens both ends.
    const wide = (agx.Look{ .white = 3, .black = -7, .scaling = 1 }).derive();
    try testing.expect(wide.ofLight(0.18 * 8.0) < narrow.ofLight(0.18 * 8.0));
    try testing.expectApproxEqAbs(own.ofLight(0.18), wide.ofLight(0.18), 1e-3);
}

test "contrast steepens the mid tones, pivot output moves them, targets move the ends" {
    const own = (agx.Look{ .contrast = 1.0001 }).derive();
    const more = (agx.Look{ .contrast = 2 }).derive();
    try testing.expectApproxEqRel(own.slope * 2, more.slope, 1e-3);
    try testing.expect(more.ofLight(0.18 / 4.0) < own.ofLight(0.18 / 4.0));
    try testing.expect(more.ofLight(0.18 * 4.0) > own.ofLight(0.18 * 4.0));
    const lifted = (agx.Look{ .pivot_output = 1 }).derive();
    try testing.expectApproxEqRel(own.pivot_y * std.math.exp2(1.0 / agx.display_gamma), lifted.pivot_y, 1e-3);
    const faded = (agx.Look{ .target_black = 0.05, .target_white = 0.9 }).derive();
    try testing.expectApproxEqAbs(std.math.pow(f64, 0.05, 1.0 / agx.display_gamma), faded.ofLight(1e-9), 1e-6);
    try testing.expectApproxEqAbs(std.math.pow(f64, 0.9, 1.0 / agx.display_gamma), faded.ofLight(1e9), 1e-6);
}

test "saturation 0 is black and white, more saturation is more colour, greys stay grey" {
    const colour = [3]f64{ 0.3, 0.12, 0.05 };
    const none = agx.exactLook(colour, .{ .saturation = 0 });
    try testing.expectApproxEqAbs(none[0], none[1], 1e-6);
    try testing.expectApproxEqAbs(none[1], none[2], 1e-6);
    const own = sdr(colour);
    const more = agx.exactLook(colour, .{ .saturation = 1.5 });
    try testing.expect(more[0] - more[2] > own[0] - own[2]);
    const grey = agx.exactLook(.{ 0.4, 0.4, 0.4 }, .{ .saturation = 2, .contrast = 1.3, .hue = 1 });
    try testing.expectApproxEqAbs(grey[0], grey[1], 1e-9);
    try testing.expectApproxEqAbs(grey[1], grey[2], 1e-9);
}

test "brightness lifts the mid tones and keeps black and white" {
    const own = sdr(.{ 0.18, 0.18, 0.18 });
    const brighter = agx.exactLook(.{ 0.18, 0.18, 0.18 }, .{ .brightness = 0.7 });
    try testing.expect(brighter[1] > own[1] + 0.03);
    try testing.expect(agx.exactLook(.{ 1e-9, 1e-9, 1e-9 }, .{ .brightness = 0.5 })[1] < 0.001);
    try testing.expect(agx.exactLook(.{ 1e9, 1e9, 1e9 }, .{ .brightness = 2 })[1] > 0.99);
}

fn hueDistance(a: [3]f64, b: [3]f64) f64 {
    const ha = std.math.atan2(@sqrt(3.0) * (a[1] - a[2]), 2 * a[0] - a[1] - a[2]);
    const hb = std.math.atan2(@sqrt(3.0) * (b[1] - b[2]), 2 * b[0] - b[1] - b[2]);
    var d = @abs(ha - hb);
    if (d > std.math.pi) d = 2 * std.math.pi - d;
    return d;
}

test "preserving the hue brings a bright colour's hue back toward the scene's" {
    // A bright orange: AgX's curve pushes it toward yellow.
    const scene = [3]f64{ 4, 1.2, 0.2 };
    const in_srgb = blk: {
        const m = core.color.rgbToRgb(.rec2020, .srgb, .cat16) orelse unreachable;
        break :blk m.apply(scene);
    };
    const own = sdr(scene);
    const kept = agx.exactLook(scene, .{ .hue = 1 });
    const half = agx.exactLook(scene, .{ .hue = 0.5 });
    try testing.expect(hueDistance(kept, in_srgb) < hueDistance(own, in_srgb));
    try testing.expect(hueDistance(half, in_srgb) < hueDistance(own, in_srgb));
    try testing.expect(hueDistance(kept, in_srgb) <= hueDistance(half, in_srgb) + 1e-9);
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
    try agx.apply(testing.io, image, .{}, null);
    for (image.pixels, copy) |got, in| try testing.expectEqual(agx.toSrgb(in), got);
    try testing.expect((agx.Look{}).isNeutral());
    const l: agx.Look = .{ .contrast = 1.4, .saturation = 0.6, .pivot = -0.5, .hue = 0.3 };
    const k: agx.Push = .init(0, l);
    @memcpy(image.pixels, copy);
    try agx.apply(testing.io, image, l, null);
    for (image.pixels, copy) |got, in| try testing.expectEqual(agx.toSrgbWith(in, &k), got);
}

test "a look keeps odd values finite and in range" {
    const odd = [_][3]f32{ .{ -1, 0.5, 2 }, .{ 0, 0, 0 }, .{ 1e30, 0, 0 }, .{ -1e5, -1e5, -1e5 }, .{ 1e-30, 1e-30, 1e-30 }, .{ 3, -2, 0.001 } };
    const extremes = [_]agx.Look{
        .{ .contrast = 2, .saturation = 2, .pivot = 3, .white = 0.5, .black = -0.5, .toe = 10, .shoulder = 10, .hue = 1 },
        .{ .contrast = 0.5, .saturation = 0, .pivot = -3, .white = 20, .black = -20, .scaling = 1, .toe = 0.5, .shoulder = 0.5, .brightness = 2 },
        .{ .toe_start = 1, .shoulder_start = 1, .target_black = 0.15, .target_white = 0.2, .pivot_output = 2, .brightness = 0.5 },
        .{ .pivot = 3, .white = 0.5, .scaling = -0.5, .pivot_output = -2 },
    };
    for (odd) |v| for (extremes) |l| {
        for (fastLook(v, l)) |c| try testing.expect(std.math.isFinite(c) and c >= 0 and c <= 1);
        for (agx.exactLook(.{ v[0], v[1], v[2] }, l)) |c| try testing.expect(std.math.isFinite(c));
    };
}

test "auto range finds the picture's white and black" {
    const gpa = testing.allocator;
    var image = try core.Image.init(gpa, 100, 100);
    defer image.deinit(gpa);
    // A ramp from 5 stops under grey to 3 over it.
    for (image.pixels, 0..) |*p, i| {
        const ev = -5 + 8 * @as(f32, @floatFromInt(i)) / 9999;
        const v = 0.18 * std.math.exp2(ev);
        p.* = .{ v, v, v, 1 };
    }
    // The ramp's ends land near white and near black, on the default curve and on another.
    const looks = [_]agx.Look{ .{}, .{ .contrast = 1.4, .toe = 1.5, .shoulder = 4, .pivot = 1, .scaling = 0.2 } };
    for (looks) |l| {
        const r = try agx.autoRange(gpa, testing.io, image, l);
        var fitted = l;
        fitted.white = r.white;
        fitted.black = r.black;
        const d = fitted.derive();
        const share = struct {
            fn of(dd: agx.Derived, ev: f64) f64 {
                return (dd.ofLight(0.18 * std.math.exp2(ev)) - dd.black) / (dd.white - dd.black);
            }
        }.of;
        try testing.expectApproxEqAbs(agx.auto_bright, share(d, 3), 0.01);
        try testing.expectApproxEqAbs(agx.auto_dark, share(d, -5), 0.01);
    }
    // Light too deep for any black to lift it to near black: the farthest black.
    try testing.expectEqual(@as(f32, -20), agx.fitRange(3, -12, .{}).black);
    // Limits: black never above −0.5, white never under 0.5; zero and negatives are dark.
    image.view().fill(.{ 0.18, 0.18, 0.18, 1 });
    image.pixels[0] = .{ -1, 0, std.math.nan(f32), 1 };
    const flat = try agx.autoRange(gpa, testing.io, image, .{});
    try testing.expectEqual(@as(f32, 0.5), flat.white);
    try testing.expectEqual(@as(f32, -0.5), flat.black);
}
