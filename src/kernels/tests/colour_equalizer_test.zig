const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const eq = @import("../colour_equalizer.zig");
const mask = @import("../mask.zig");

const gpa = testing.allocator;

fn hueOf(p: core.Pixel) f32 {
    const lab = mask.oklab(p);
    return mask.angle(lab[2], lab[1]);
}

fn chromaOf(p: core.Pixel) f32 {
    const lab = mask.oklab(p);
    return @sqrt(lab[1] * lab[1] + lab[2] * lab[2]);
}

/// A sky blue, a foliage green, a skin tone, a grey (linear Rec.2020).
const blue: core.Pixel = .{ 0.06, 0.12, 0.40, 1 };
const green: core.Pixel = .{ 0.08, 0.20, 0.05, 1 };
const skin: core.Pixel = .{ 0.45, 0.28, 0.20, 1 };
const grey: core.Pixel = .{ 0.18, 0.18, 0.18, 1 };

fn one(c: eq.Curve, at: f32, value: f32, width: f32) eq.Settings {
    var s: eq.Settings = .{};
    s.curves[@backingInt(c)][0] = .{ .at = at, .value = value, .width = width };
    return s;
}

fn run(p: core.Pixel, s: eq.Settings, w: f32) core.Pixel {
    const t = eq.table(s);
    const T = struct { v: *const [eq.table_size]core.Pixel };
    return eq.pixel(p, T{ .v = &t }, 0, w);
}

test "a node is a bump of its width, across 0/360" {
    const n: eq.Node = .{ .at = 350, .value = 1, .width = 60 };
    try testing.expectEqual(@as(f32, 1), eq.bump(n, 350));
    try testing.expectApproxEqAbs(@as(f32, 0.5), eq.bump(n, 5), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.5), eq.bump(n, 335), 1e-6);
    try testing.expectEqual(@as(f32, 0), eq.bump(n, 20));
    try testing.expectEqual(@as(f32, 0), eq.bump(n, 300));
    try testing.expectEqual(@as(f32, 0), eq.bump(.{ .at = 0, .value = 1, .width = 0 }, 0));
}

test "curves sum their nodes within limits" {
    var s = one(.saturation, 100, -0.8, 90);
    s.curves[1][1] = .{ .at = 110, .value = -0.8, .width = 90 };
    try testing.expectEqual(@as(f32, -1), eq.curveAt(s, .saturation, 105));
    try testing.expectEqual(@as(f32, 0), eq.curveAt(s, .saturation, 250));
    const id = eq.entry(.{}, 123);
    try testing.expectEqual(core.Pixel{ 1, 0, 1, 1 }, id);
    try testing.expect((eq.Settings{}).neutral() and !s.neutral());
}

test "Oklab there and back" {
    for ([_]core.Pixel{ blue, green, skin, grey, .{ 3, 2.5, 1.2, 1 }, .{ 0.001, 0.002, 0.0005, 1 } }) |p| {
        const q = eq.fromOklab(mask.oklab(p));
        inline for (0..3) |c| try testing.expectApproxEqRel(p[c], q[c], 2e-4);
    }
}

test "a neutral equalizer changes nothing, nor does it touch another hue or a grey" {
    var img = try core.Image.init(gpa, 4, 3);
    defer img.deinit(gpa);
    for (img.pixels, 0..) |*p, i| p.* = ([_]core.Pixel{ blue, green, skin, grey })[i % 4];
    const before = try gpa.dupe(core.Pixel, img.pixels);
    defer gpa.free(before);
    try eq.apply(testing.io, img, null, .{}, 1);
    try testing.expectEqualSlices(core.Pixel, before, img.pixels);
    // Blue's saturation down: green, skin and grey stay bit for bit.
    const h = hueOf(blue);
    try eq.apply(testing.io, img, null, one(.saturation, h, -0.5, 60), 1);
    for (img.pixels, before) |p, b| {
        if (std.meta.eql(b, blue)) continue;
        try testing.expectEqual(b, p);
    }
}

test "saturation scales chroma and keeps hue and lightness" {
    const h = hueOf(blue);
    const less = run(blue, one(.saturation, h, -1, 60), 1);
    try testing.expect(chromaOf(less) < 1e-3);
    try testing.expectApproxEqRel(mask.oklab(blue)[0], mask.oklab(less)[0], 1e-3);
    const more = run(blue, one(.saturation, h, 0.5, 60), 1);
    try testing.expectApproxEqRel(chromaOf(blue) * 1.5, chromaOf(more), 2e-3);
    try testing.expectApproxEqAbs(h, hueOf(more), 0.1);
}

test "hue turns, brightness is stops" {
    const h = hueOf(green);
    const turned = run(green, one(.hue, h, 20, 60), 1);
    try testing.expectApproxEqAbs(h + 20, hueOf(turned), 0.1);
    try testing.expectApproxEqRel(chromaOf(green), chromaOf(turned), 2e-3);
    const lit = run(skin, one(.brightness, hueOf(skin), 1, 60), 1);
    inline for (0..3) |c| try testing.expectApproxEqRel(skin[c] * 2, lit[c], 2e-3);
    try testing.expectEqual(skin[3], lit[3]);
}

test "greys are spared, the weight weighs" {
    const s = one(.brightness, hueOf(grey), 1, 360);
    try testing.expectEqual(grey, run(grey, s, 1));
    // A near grey (chroma under the threshold) stays.
    const near: core.Pixel = .{ 0.181, 0.18, 0.179, 1 };
    try testing.expect(chromaOf(near) < eq.grey_below);
    try testing.expectEqual(near, run(near, one(.brightness, hueOf(near), 1, 360), 1));
    const sb = one(.brightness, hueOf(blue), 1, 60);
    try testing.expectEqual(blue, run(blue, sb, 0));
    const half = run(blue, sb, 0.5);
    inline for (0..3) |c| try testing.expectApproxEqRel(blue[c] * 1.5, half[c], 2e-3);
}

test "the mask and the opacity" {
    var img = try core.Image.init(gpa, 2, 1);
    defer img.deinit(gpa);
    img.pixels[0] = blue;
    img.pixels[1] = blue;
    const weights = [_]f32{ 1, 0 };
    try eq.apply(testing.io, img, &weights, one(.brightness, hueOf(blue), 1, 60), 0.5);
    try testing.expectApproxEqRel(blue[2] * 1.5, img.pixels[0][2], 2e-3);
    try testing.expectEqual(blue, img.pixels[1]);
}
