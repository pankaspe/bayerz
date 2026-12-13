const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const bw = @import("../black_white.zig");
const mask = @import("../mask.zig");
const colour_equalizer = @import("../colour_equalizer.zig");

const gpa = testing.allocator;

fn one(p: core.Pixel, m: bw.Mix, w: f32) core.Pixel {
    const q: bw.MixPush = .of(m, 1, w, false);
    return bw.mixPixel(p, &q, w);
}

test "the colours' shares: one at their own hue, none past their neighbours, summing to one" {
    inline for (0..8) |k| {
        try testing.expectApproxEqAbs(@as(f32, 1), bw.share(k, bw.hues[k]), 1e-6);
        try testing.expectApproxEqAbs(@as(f32, 1), bw.share(k, bw.hues[k] + 360), 1e-5);
        try testing.expectApproxEqAbs(@as(f32, 0), bw.share(k, bw.hues[(k + 4) % 8]), 1e-6);
    }
    var h: f32 = 0;
    while (h < 360) : (h += 0.7) {
        var sum: f32 = 0;
        inline for (0..8) |k| sum += bw.share(k, h);
        try testing.expectApproxEqAbs(@as(f32, 1), sum, 1e-5);
    }
    // Across 0/360: red's and magenta's halves meet.
    try testing.expectApproxEqAbs(@as(f32, 0.5), bw.share(0, (bw.hues[7] + bw.hues[0] + 360) / 2 - 360), 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 0.5), bw.share(7, (bw.hues[7] + bw.hues[0] + 360) / 2), 1e-5);
}

test "the mix: a grey keeps its light under every filter; colours become a grey" {
    for (0..bw.filter_weights.len) |f| {
        const m: bw.Mix = .{ .weights = bw.filter_weights[f] };
        const g = one(.{ 0.3, 0.3, 0.3, 1 }, m, 1);
        try testing.expectApproxEqAbs(@as(f32, 0.3), g[0], 1e-6);
        try testing.expectEqual(g[0], g[1]);
        try testing.expectEqual(g[0], g[2]);
        try testing.expectEqual(@as(f32, 1), g[3]);
    }
    // None: Rec.2020's luminance.
    const c = one(.{ 0.5, 0.2, 0.1, 1 }, .{}, 1);
    try testing.expectApproxEqAbs(0.2627 * 0.5 + 0.678 * 0.2 + 0.0593 * 0.1, c[0], 1e-5);
    try testing.expect(c[0] == c[1] and c[1] == c[2]);
}

test "the filters: red darkens a blue sky and lightens a red; blue the other way" {
    const sky: core.Pixel = .{ 0.08, 0.15, 0.4, 1 };
    const brick: core.Pixel = .{ 0.4, 0.12, 0.06, 1 };
    const red: bw.Mix = .{ .weights = bw.filter_weights[@backingInt(bw.Filter.red)] };
    const blue: bw.Mix = .{ .weights = bw.filter_weights[@backingInt(bw.Filter.blue)] };
    const none: bw.Mix = .{};
    try testing.expect(one(sky, red, 1)[0] < one(sky, none, 1)[0]);
    try testing.expect(one(brick, red, 1)[0] > one(brick, none, 1)[0]);
    try testing.expect(one(sky, blue, 1)[0] > one(sky, none, 1)[0]);
    try testing.expect(one(brick, blue, 1)[0] < one(brick, none, 1)[0]);
}

test "weights are normalised; none or negative fall back to the luminance" {
    const m: bw.Mix = .{ .weights = .{ 2, 2, 0 } };
    try testing.expectEqual([3]f32{ 0.5, 0.5, 0 }, m.normalised());
    const z: bw.Mix = .{ .weights = .{ 0, -1, 0 } };
    try testing.expectEqual(bw.filter_weights[0], z.normalised());
}

test "the colours: a blue sky darkened by its stops, a grey untouched, a pale colour less" {
    var m: bw.Mix = .{};
    m.colours[@backingInt(bw.Colour.blue)] = -1;
    const sky: core.Pixel = .{ 0.05, 0.12, 0.45, 1 };
    const plain = one(sky, .{}, 1);
    const dark = one(sky, m, 1);
    const h = mask.angle(mask.oklab(sky)[2], mask.oklab(sky)[1]);
    try testing.expect(h > 230 and h < 290);
    const lab = mask.oklab(sky);
    const k = bw.colourful(@sqrt(lab[1] * lab[1] + lab[2] * lab[2]));
    var q: bw.MixPush = .of(m, 1, 1, false);
    try testing.expectApproxEqRel(plain[0] * std.math.exp2(k * bw.stopsAt(&q, h)), dark[0], 1e-5);
    try testing.expect(dark[0] < plain[0] * 0.7);
    // A grey takes nothing.
    try testing.expectEqual(one(.{ 0.2, 0.2, 0.2, 1 }, .{}, 1), one(.{ 0.2, 0.2, 0.2, 1 }, m, 1));
    // A pale blue takes less than a vivid one.
    const pale: core.Pixel = .{ 0.16, 0.18, 0.22, 1 };
    const pale_ratio = one(pale, m, 1)[0] / one(pale, .{}, 1)[0];
    try testing.expect(pale_ratio > dark[0] / plain[0] and pale_ratio < 1);
    q = .of(m, 1, 1, false);
    try testing.expectEqual(@as(u32, 1), q.coloured);
    try testing.expectEqual(@as(u32, 0), bw.MixPush.of(.{}, 1, 1, false).coloured);
    // Clamped to the most stops.
    m.colours[@backingInt(bw.Colour.blue)] = -9;
    try testing.expectEqual(-bw.max_stops, bw.MixPush.of(m, 1, 1, false).blue);
}

test "the mix weighed: halfway between the colour and its grey; none leaves it" {
    const p: core.Pixel = .{ 0.5, 0.2, 0.1, 1 };
    const g = one(p, .{}, 1);
    const half = one(p, .{}, 0.5);
    inline for (0..3) |c| try testing.expectApproxEqAbs((p[c] + g[c]) / 2, half[c], 1e-6);
    try testing.expectEqual(p, one(p, .{}, 0));
}

fn finishOne(p: core.Pixel, f: bw.Finish) core.Pixel {
    const q: bw.FinishPush = .of(f, 1, 1, .{ 1, 0, 0.5, 0, 1, 0.5 }, 1, 1, false);
    return bw.finishPixel(p, &q, 0, 1);
}

test "the finish: contrast spreads tones about the middle, keeps black, white and middle" {
    try testing.expectEqual(@as(f32, 0), bw.curve(0, 1));
    try testing.expectEqual(@as(f32, 1), bw.curve(1, -1));
    try testing.expectApproxEqAbs(@as(f32, 0.5), bw.curve(0.5, 0.7), 1e-6);
    try testing.expect(bw.curve(0.25, 0.5) < 0.25 and bw.curve(0.75, 0.5) > 0.75);
    try testing.expect(bw.curve(0.25, -0.5) > 0.25 and bw.curve(0.75, -0.5) < 0.75);
    // Monotone at both ends of the range.
    var v: f32 = 0;
    while (v < 1) : (v += 0.01) {
        try testing.expect(bw.curve(v + 0.01, 1) >= bw.curve(v, 1));
        try testing.expect(bw.curve(v + 0.01, -1) > bw.curve(v, -1));
    }
}

test "the finish: fade lifts black and lowers white a little; neutral changes nothing" {
    const black = finishOne(.{ 0, 0, 0, 1 }, .{ .fade = 1 });
    try testing.expectApproxEqAbs(bw.max_fade, black[0], 1e-6);
    const white = finishOne(.{ 1, 1, 1, 1 }, .{ .fade = 1 });
    try testing.expectApproxEqAbs(1 - bw.max_fade * bw.fade_white, white[0], 1e-6);
    try testing.expect((bw.Finish{}).neutral());
    try testing.expect((bw.Finish{ .toning = .sepia, .toning_strength = 0 }).neutral());
    try testing.expect(!(bw.Finish{ .toning = .sepia }).neutral());
    const p: core.Pixel = .{ 0.3, 0.4, 0.5, 1 };
    try testing.expectEqual(p, finishOne(p, .{}));
}

test "the finish: sepia warms the midtones, black and white stay neutral" {
    const f: bw.Finish = .{ .toning = .sepia, .toning_strength = 1 };
    const mid = finishOne(.{ 0.4, 0.4, 0.4, 1 }, f);
    try testing.expect(mid[0] > mid[1] and mid[1] > mid[2]);
    try testing.expectEqual(core.Pixel{ 0, 0, 0, 1 }, finishOne(.{ 0, 0, 0, 1 }, f));
    try testing.expectEqual(core.Pixel{ 1, 1, 1, 1 }, finishOne(.{ 1, 1, 1, 1 }, f));
    const cool = finishOne(.{ 0.4, 0.4, 0.4, 1 }, .{ .toning = .cool, .toning_strength = 1 });
    try testing.expect(cool[2] > cool[0]);
}

test "the finish: grain the same at the same place of the photo whatever the view; of the stated strength" {
    const f: bw.Finish = .{ .grain = 1, .grain_size = 1.7 };
    // The whole photo, 64 × 64, and a part of it from (20, 10).
    var whole = try core.Image.init(gpa, 64, 64);
    defer whole.deinit(gpa);
    @memset(whole.pixels, .{ 0.5, 0.5, 0.5, 1 });
    try bw.finish(testing.io, whole, null, f, 1, .whole(64, 64));
    var part = try core.Image.init(gpa, 16, 16);
    defer part.deinit(gpa);
    @memset(part.pixels, .{ 0.5, 0.5, 0.5, 1 });
    try bw.finish(testing.io, part, null, f, 1, .{ .m = .{ 1, 0, 20.5, 0, 1, 10.5 }, .size = .{ 64, 64 } });
    for (0..16) |y| for (0..16) |x| {
        try testing.expectApproxEqAbs(whole.pixels[(y + 10) * 64 + x + 20][0], part.pixels[y * 16 + x][0], 1e-5);
    };
    // Grey stays grey; its deviation near the stated one.
    var sq: f64 = 0;
    for (whole.pixels) |p| {
        try testing.expect(p[0] == p[1] and p[1] == p[2]);
        sq += (p[0] - 0.5) * (p[0] - 0.5);
    }
    const dev: f32 = @floatCast(@sqrt(sq / 4096));
    try testing.expectApproxEqRel(@import("../grain.zig").max_strength, dev, 0.3);
}

test "the finish through a mask: only where it is" {
    var img = try core.Image.init(gpa, 4, 1);
    defer img.deinit(gpa);
    @memset(img.pixels, .{ 0, 0, 0, 1 });
    const weights = [_]f32{ 1, 0, 0.5, 1 };
    try bw.finish(testing.io, img, &weights, .{ .fade = 1 }, 1, .whole(4, 1));
    try testing.expectApproxEqAbs(bw.max_fade, img.pixels[0][0], 1e-6);
    try testing.expectEqual(@as(f32, 0), img.pixels[1][0]);
    try testing.expectApproxEqAbs(bw.max_fade / 2, img.pixels[2][0], 1e-6);
}

test "spared greys agree with the equalizer's idea of grey" {
    try testing.expectEqual(@as(f32, 0), bw.colourful(colour_equalizer.grey_below));
    try testing.expectEqual(@as(f32, 1), bw.colourful(bw.colourful_full));
}
