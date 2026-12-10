const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const cg = @import("../colour_grading.zig");
const mask = @import("../mask.zig");

const gpa = testing.allocator;

fn lab(p: core.Pixel) core.Pixel {
    return mask.oklab(p);
}

fn hueOf(p: core.Pixel) f32 {
    const l = lab(p);
    return mask.angle(l[2], l[1]);
}

fn chromaOf(p: core.Pixel) f32 {
    const l = lab(p);
    return @sqrt(l[1] * l[1] + l[2] * l[2]);
}

fn brightness(p: core.Pixel) f32 {
    return mask.channelValue(.{ p[0], p[1], p[2], 0 }, .luminance);
}

/// A dark grey, a middle grey, a light grey; a sky blue and a skin tone (linear Rec.2020).
const dark: core.Pixel = .{ 0.004, 0.004, 0.004, 1 };
const middle: core.Pixel = .{ 0.18, 0.18, 0.18, 1 };
const light: core.Pixel = .{ 3, 3, 3, 1 };
const blue: core.Pixel = .{ 0.06, 0.12, 0.40, 1 };
const skin: core.Pixel = .{ 0.45, 0.28, 0.20, 1 };

fn run(p: core.Pixel, s: cg.Settings, w: f32) core.Pixel {
    const q: cg.Push = .of(s, 1, 1, false);
    return cg.pixel(p, &q, w);
}

fn zones(p: core.Pixel, s: cg.Settings) [3]f32 {
    const f = s.fades();
    return cg.zoneWeights(brightness(p), f[0], f[1], f[2], f[3]);
}

test "the zones sum to one and fall where the brightness is" {
    const s: cg.Settings = .{};
    try testing.expectEqual([3]f32{ 1, 0, 0 }, zones(dark, s));
    try testing.expectEqual([3]f32{ 0, 1, 0 }, zones(middle, s));
    try testing.expectEqual([3]f32{ 0, 0, 1 }, zones(light, s));
    var v: f32 = 0;
    while (v <= 100) : (v += 0.5) {
        const f = s.fades();
        const z = cg.zoneWeights(v, f[0], f[1], f[2], f[3]);
        try testing.expectApproxEqAbs(@as(f32, 1), z[0] + z[1] + z[2], 1e-6);
        for (z) |x| try testing.expect(x >= 0 and x <= 1);
    }
    // Edges too close: the fades narrow and still meet, none overlapping.
    const tight: cg.Settings = .{ .shadows_end = 50, .highlights_start = 54, .softness = 20 };
    const f = tight.fades();
    try testing.expect(f[1] <= f[2]);
    try testing.expectEqual(@as(f32, 52), f[1]);
}

test "neutral changes nothing" {
    try testing.expect((cg.Settings{}).neutral());
    try testing.expect(!(cg.Settings{ .vibrance = 0.1 }).neutral());
    for ([_]core.Pixel{ dark, middle, light, blue, skin }) |p| {
        const q = run(p, .{}, 1);
        inline for (0..3) |c| try testing.expectApproxEqRel(p[c], q[c], 2e-4);
    }
    var img = try core.Image.init(gpa, 3, 2);
    defer img.deinit(gpa);
    for (img.pixels, 0..) |*p, i| p.* = ([_]core.Pixel{ dark, middle, blue })[i % 3];
    const before = try gpa.dupe(core.Pixel, img.pixels);
    defer gpa.free(before);
    try cg.apply(testing.io, img, null, .{}, 1);
    try testing.expectEqualSlices(core.Pixel, before, img.pixels);
}

test "a zone's tint colours its own greys at its hue, and only them" {
    var s: cg.Settings = .{};
    s.zones[0] = .{ .hue = 215, .strength = 0.5 };
    const toned = run(dark, s, 1);
    try testing.expectApproxEqAbs(@as(f32, 215), hueOf(toned), 0.5);
    // A chroma of half the full tint's share of its lightness.
    try testing.expectApproxEqRel(0.5 * cg.max_tint * lab(dark)[0], chromaOf(toned), 1e-3);
    // Its lightness kept.
    try testing.expectApproxEqAbs(lab(dark)[0], lab(toned)[0], 1e-4);
    // Highlights untouched.
    const kept = run(light, s, 1);
    inline for (0..3) |c| try testing.expectApproxEqRel(light[c], kept[c], 2e-4);
    // Weighed: half the mask, about half the chroma.
    try testing.expect(chromaOf(run(dark, s, 0.5)) < chromaOf(toned) * 0.6);
    try testing.expectEqual(dark, run(dark, s, 0));
}

test "saturation and brilliance by zone" {
    var s: cg.Settings = .{};
    s.zones[1] = .{ .saturation = -1 };
    const mid_blue: core.Pixel = blk: {
        // The blue brought to the middle: its brightness in the midtones.
        var p = blue;
        while (brightness(p) < 50) p *= @splat(1.1);
        p[3] = 1;
        break :blk p;
    };
    try testing.expectEqual([3]f32{ 0, 1, 0 }, zones(mid_blue, s));
    try testing.expect(chromaOf(run(mid_blue, s, 1)) < 1e-4);
    s.zones[1] = .{ .saturation = 0.5 };
    try testing.expectApproxEqRel(1.5 * chromaOf(mid_blue), chromaOf(run(mid_blue, s, 1)), 1e-3);
    s.zones[1] = .{ .stops = 1 };
    const brighter = run(middle, s, 1);
    inline for (0..3) |c| try testing.expectApproxEqRel(2 * middle[c], brighter[c], 1e-3);
}

test "vibrance lifts dull colours more than vivid ones, and spares skin" {
    const s: cg.Settings = .{ .vibrance = 0.5 };
    const dull: core.Pixel = .{ 0.16, 0.18, 0.21, 1 };
    const vivid: core.Pixel = .{ 0.02, 0.05, 0.6, 1 };
    const gain_dull = chromaOf(run(dull, s, 1)) / chromaOf(dull);
    const gain_vivid = chromaOf(run(vivid, s, 1)) / chromaOf(vivid);
    try testing.expect(gain_dull > 1.4 and gain_vivid < gain_dull);
    try testing.expectApproxEqAbs(@as(f32, 1), cg.vibranceShare(0, 235), 1e-6);
    try testing.expect(cg.vibranceShare(0.02, cg.skin_hue) < 0.35);
    // Hues kept.
    try testing.expectApproxEqAbs(hueOf(dull), hueOf(run(dull, s, 1)), 0.5);
}

test "a masked grade weighs by its weights" {
    var img = try core.Image.init(gpa, 2, 1);
    defer img.deinit(gpa);
    img.pixels[0] = dark;
    img.pixels[1] = dark;
    var s: cg.Settings = .{};
    s.zones[0] = .{ .hue = 40, .strength = 1 };
    try cg.apply(testing.io, img, &.{ 0, 1 }, s, 1);
    try testing.expectEqual(dark, img.pixels[0]);
    try testing.expect(chromaOf(img.pixels[1]) > 0.5 * cg.max_tint * lab(dark)[0]);
}
