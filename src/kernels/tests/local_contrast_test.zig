const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const lc = @import("../local_contrast.zig");

const gpa = testing.allocator;

fn picture(w: u32, h: u32, f: anytype) !core.Image {
    var img = try core.Image.init(gpa, w, h);
    for (0..h) |y| for (0..w) |x| {
        img.pixels[y * w + x] = f.at(@intCast(x), @intCast(y));
    };
    return img;
}

fn grey(stops: f32) core.Pixel {
    const v = lc.grey * std.math.exp2(stops);
    return .{ v, v, v, 1 };
}

fn stopsOf(p: core.Pixel) f32 {
    return std.math.log2((0.2627 * p[0] + 0.6780 * p[1] + 0.0593 * p[2]) / lc.grey);
}

/// A ripple of `amp` stops and `period` pixels across a mid grey.
const Ripple = struct {
    amp: f32,
    period: f32,
    fn at(r: Ripple, x: u32, _: u32) core.Pixel {
        return grey(r.amp * @sin(2 * std.math.pi * @as(f32, @floatFromInt(x)) / r.period));
    }
};

/// The ripple's amplitude in stops, away from the borders.
fn amplitude(img: core.Image) f32 {
    var lo: f32 = 100;
    var hi: f32 = -100;
    const y = img.height / 2;
    for (img.width / 4..3 * img.width / 4) |x| {
        const s = stopsOf(img.pixels[y * img.width + x]);
        lo = @min(lo, s);
        hi = @max(hi, s);
    }
    return (hi - lo) / 2;
}

fn io() std.Io {
    return testing.io;
}

test "neutral settings change nothing" {
    try testing.expectEqual(null, lc.Layout.of(.{ .fine = 0, .medium = 0, .coarse = 0 }, 100, 100, 1));
    // Too small a picture for the bands to reach.
    try testing.expectEqual(null, lc.Layout.of(.{}, 100, 100, 1.0 / 512.0));
}

test "a flat picture stays flat" {
    var img = try picture(97, 61, struct {
        fn at(_: @This(), _: u32, _: u32) core.Pixel {
            return .{ 0.3, 0.2, 0.1, 1 };
        }
    }{});
    defer img.deinit(gpa);
    try lc.apply(gpa, io(), img, .{ .fine = 1, .medium = 1, .coarse = 1 }, null, 1, 1);
    for (img.pixels) |p| {
        try testing.expectApproxEqRel(@as(f32, 0.3), p[0], 1e-5);
        try testing.expectApproxEqRel(@as(f32, 0.1), p[2], 1e-5);
        try testing.expectEqual(@as(f32, 1), p[3]);
    }
}

test "detail of the band's size grows, or softens" {
    // Medium: levels about 4, detail of 32-64 pixels.
    const ripple: Ripple = .{ .amp = 0.2, .period = 48 };
    var more = try picture(512, 64, ripple);
    defer more.deinit(gpa);
    var less = try picture(512, 64, ripple);
    defer less.deinit(gpa);
    var other = try picture(512, 64, ripple);
    defer other.deinit(gpa);
    try lc.apply(gpa, io(), more, .{ .fine = 0, .medium = 1, .coarse = 0, .highlights = 1 }, null, 1, 1);
    try lc.apply(gpa, io(), less, .{ .fine = 0, .medium = -1, .coarse = 0, .highlights = 1 }, null, 1, 1);
    // A band far from the ripple's size barely touches it.
    try lc.apply(gpa, io(), other, .{ .fine = 0, .medium = 0, .coarse = 1, .highlights = 1 }, null, 1, 1);
    try testing.expect(amplitude(more) > 0.26);
    try testing.expect(amplitude(less) < 0.14);
    try testing.expect(@abs(amplitude(other) - 0.2) < 0.04);
}

test "a step past the threshold is kept, without halos" {
    const step = struct {
        fn at(_: @This(), x: u32, _: u32) core.Pixel {
            return grey(if (x < 64) -2 else 2);
        }
    }{};
    var img = try picture(128, 32, step);
    defer img.deinit(gpa);
    try lc.apply(gpa, io(), img, .{ .fine = 1, .medium = 1, .coarse = 1, .highlights = 1, .threshold = 1 }, null, 1, 1);
    for (0..128) |x| {
        const s = stopsOf(img.pixels[16 * 128 + x]);
        const want: f32 = if (x < 64) -2 else 2;
        try testing.expect(@abs(s - want) < 0.1);
    }
}

test "colours kept: the three channels scaled alike" {
    const r = struct {
        fn at(_: @This(), x: u32, y: u32) core.Pixel {
            const v = 1 + 0.3 * @sin(@as(f32, @floatFromInt(x)) * 0.4) * @cos(@as(f32, @floatFromInt(y)) * 0.3);
            return .{ 0.2 * v, 0.1 * v, 0.05 * v, 1 };
        }
    }{};
    var img = try picture(80, 80, r);
    defer img.deinit(gpa);
    try lc.apply(gpa, io(), img, .{ .fine = 1, .medium = 1 }, null, 1, 1);
    var changed = false;
    for (img.pixels, 0..) |p, i| {
        try testing.expectApproxEqRel(@as(f32, 2), p[0] / p[1], 1e-5);
        try testing.expectApproxEqRel(@as(f32, 2), p[1] / p[2], 1e-5);
        const before = r.at(@intCast(i % 80), @intCast(i / 80));
        changed = changed or @abs(p[1] - before[1]) > 1e-3;
    }
    try testing.expect(changed);
}

test "through a mask: where it is 0 nothing changes" {
    const ripple: Ripple = .{ .amp = 0.3, .period = 8 };
    var img = try picture(64, 32, ripple);
    defer img.deinit(gpa);
    const weights = try gpa.alloc(f32, img.pixels.len);
    defer gpa.free(weights);
    for (weights, 0..) |*w, i| w.* = if (i % 64 < 32) 0 else 1;
    try lc.apply(gpa, io(), img, .{ .fine = 1, .medium = 1, .coarse = 1 }, weights, 1, 1);
    var moved = false;
    for (img.pixels, 0..) |p, i| {
        const before = ripple.at(@intCast(i % 64), 0);
        if (i % 64 < 32) try testing.expectEqual(before, p) else moved = moved or @abs(p[1] - before[1]) > 1e-3;
    }
    try testing.expect(moved);
}

test "a picture made smaller shows the same detail at its size" {
    // A 32-pixel ripple in the whole picture is a 16-pixel one at half its size.
    var whole = try picture(512, 32, Ripple{ .amp = 0.2, .period = 32 });
    defer whole.deinit(gpa);
    var half = try picture(256, 32, Ripple{ .amp = 0.2, .period = 16 });
    defer half.deinit(gpa);
    const s: lc.Settings = .{ .fine = 0.3, .medium = 0.8, .coarse = 0.4, .highlights = 1 };
    try lc.apply(gpa, io(), whole, s, null, 1, 1);
    try lc.apply(gpa, io(), half, s, null, 1, 0.5);
    try testing.expectApproxEqAbs(amplitude(whole), amplitude(half), 0.01);
    try testing.expect(amplitude(whole) > 0.25);
}

test "the gains: each band where it is centred, crossing between" {
    const s: lc.Settings = .{ .fine = 0.1, .medium = 0.2, .coarse = 0.4 };
    try testing.expectApproxEqAbs(@as(f32, 0.1), s.gain(2, 1), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.2), s.gain(4, 1), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.4), s.gain(6, 1), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.15), s.gain(3, 1), 1e-6);
    try testing.expectEqual(@as(f32, 0), s.gain(0, 1));
    try testing.expectEqual(@as(f32, 0), s.gain(8, 1));
    // At half the size, level 3 holds what level 4 of the whole does.
    try testing.expectApproxEqAbs(s.gain(4, 1), s.gain(3, 0.5), 1e-6);
}
