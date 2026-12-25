const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const raw = @import("bz_raw");
const prepare = @import("../prepare.zig");
const highlights = @import("../highlights.zig");
const Multipliers = @import("../white_balance.zig").Multipliers;
const Cfa = raw.SensorImage.Cfa;

const white = 4095;
const balance: Multipliers = .{ .rgb = .{ 2, 1, 1.5 } };

/// A sensor that saw a neutral scene: `light(x, y)` is the light after white balance (1: where
/// green clips), clipped as the sensor clips it.
fn scene(gpa: Allocator, cfa: Cfa, w: u32, h: u32, light: *const fn (u32, u32) f32) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, @as(usize, w) * h);
    for (0..h) |y| for (0..w) |x| {
        const c = cfa.at(@intCast(x), @intCast(y));
        const v = light(@intCast(x), @intCast(y)) / balance.rgb[c] * white;
        pixels[y * w + x] = @intFromFloat(@round(@min(v, white)));
    };
    return .{
        .width = w,
        .height = h,
        .pixels = pixels,
        .cfa = cfa,
        .white = @splat(white),
        .active_area = .sized(w, h),
        .crop = .sized(w, h),
    };
}

/// The sensor's mosaic normalised and balanced, as the chain has it before the reconstruction.
fn balanced(gpa: Allocator, image: raw.SensorImage) !prepare.Mosaic {
    var m = try prepare.normalize(gpa, testing.io, image, image.crop);
    errdefer m.deinit(gpa);
    try balance.apply(testing.io, &m);
    return m;
}

const size = 48;

fn dim(x: u32, y: u32) f32 {
    return 0.3 + 0.002 * @as(f32, @floatFromInt(x + y));
}

/// A disc of light 3 (everything clipped) on a neutral ground.
fn sun(x: u32, y: u32) f32 {
    const dx = @as(f32, @floatFromInt(x)) - 24;
    const dy = @as(f32, @floatFromInt(y)) - 24;
    return if (dx * dx + dy * dy < 100) 3 else 0.5;
}

/// A neutral ramp that clips green only (it stays under the clip of red and blue: 1.5).
fn ramp(x: u32, _: u32) f32 {
    return 0.6 + 0.8 * @as(f32, @floatFromInt(x)) / size;
}

test "nothing clipped: nothing to do" {
    const gpa = testing.allocator;
    var img = try scene(gpa, .bayer("RGGB"), size, size, dim);
    defer img.deinit(gpa);
    try testing.expectEqual(null, try highlights.survey(gpa, testing.io, img, balance, .reconstruct));
    try testing.expectEqual(highlights.Method.clip, (try highlights.survey(gpa, testing.io, img, balance, .clip)).?.method);
}

test "a light clipped in all three comes out far less pink, its ground untouched" {
    const gpa = testing.allocator;
    for ([_]Cfa{ .bayer("RGGB"), .bayer("GRBG"), .bayer("GBRG"), .bayer("BGGR"), .xtrans, Cfa.xtrans.shifted(4, 1) }) |cfa| {
        var img = try scene(gpa, cfa, size, size, sun);
        defer img.deinit(gpa);
        const r = (try highlights.survey(gpa, testing.io, img, balance, .reconstruct)).?;
        // The ground is neutral: no colour stands apart from the others there.
        for (r.chroma) |c| try testing.expectApproxEqAbs(@as(f32, 0), c, 1e-3);
        var m = try balanced(gpa, img);
        defer m.deinit(gpa);
        const before = try gpa.dupe(f32, m.samples);
        defer gpa.free(before);
        try highlights.apply(gpa, testing.io, &m, balance, r);
        for (0..size) |y| for (0..size) |x| {
            const i = y * size + x;
            const c = m.cfa.at(@intCast(x), @intCast(y));
            if (sun(@intCast(x), @intCast(y)) < 1) {
                // Only clipped sites change.
                try testing.expectEqual(before[i], m.samples[i]);
            } else if (x > 17 and x < 31 and y > 17 and y < 31) {
                // Inside the disc green rises from 1 to the mean of red (2) and blue (1.5);
                // red and blue keep what they hold.
                const want: f32 = if (c == 1) 1.75 else before[i];
                try testing.expectApproxEqAbs(want, m.samples[i], 1e-3);
            }
        };
    }
}

test "green clipped alone is rebuilt from red and blue" {
    const gpa = testing.allocator;
    var img = try scene(gpa, .bayer("GRBG"), size, size, ramp);
    defer img.deinit(gpa);
    const r = (try highlights.survey(gpa, testing.io, img, balance, .reconstruct)).?;
    var m = try balanced(gpa, img);
    defer m.deinit(gpa);
    try highlights.apply(gpa, testing.io, &m, balance, r);
    var rebuilt: usize = 0;
    for (1..size - 1) |y| for (1..size - 1) |x| {
        const light = ramp(@intCast(x), @intCast(y));
        if (light < 1 or m.cfa.at(@intCast(x), @intCast(y)) != 1) continue;
        // The ramp is linear, so the neighbours' mean is the light itself.
        try testing.expectApproxEqRel(light, m.samples[y * size + x], 0.01);
        rebuilt += 1;
    };
    try testing.expect(rebuilt > 100);
}

test "black levels per site and deltas below zero: a site just at white still counts" {
    const gpa = testing.allocator;
    var img = try scene(gpa, .bayer("RGGB"), size, size, dim);
    defer img.deinit(gpa);
    const levels = try gpa.dupe(f32, &.{ 60, 64, 64, 70 });
    const delta_v = try gpa.alloc(f32, size);
    for (delta_v, 0..) |*d, i| d.* = -@as(f32, @floatFromInt(i % 7));
    const delta_h = try gpa.alloc(f32, size);
    for (delta_h, 0..) |*d, i| d.* = -@as(f32, @floatFromInt(i % 5)) * 0.5;
    img.black = .{ .rows = 2, .columns = 2, .levels = levels, .delta_h = delta_h, .delta_v = delta_v };
    // The site whose black is lowest (row 6, column 4; a red one at level 60 - 6 - 2), held at
    // exactly what normalises to the clipped level.
    const black: f32 = 60 - 6 - 2;
    const at_clip = highlights.clipped_level * (white - 60) + black;
    img.pixels[6 * size + 4] = @intFromFloat(@ceil(at_clip));
    try testing.expect(try highlights.survey(gpa, testing.io, img, balance, .reconstruct) != null);
    img.pixels[6 * size + 4] = @intFromFloat(@ceil(at_clip) - 2);
    try testing.expectEqual(null, try highlights.survey(gpa, testing.io, img, balance, .reconstruct));
}

test "the clip method holds every site at the lowest clip level" {
    const gpa = testing.allocator;
    var img = try scene(gpa, .bayer("RGGB"), size, size, sun);
    defer img.deinit(gpa);
    const r = (try highlights.survey(gpa, testing.io, img, balance, .clip)).?;
    var m = try balanced(gpa, img);
    defer m.deinit(gpa);
    const before = try gpa.dupe(f32, m.samples);
    defer gpa.free(before);
    try highlights.apply(gpa, testing.io, &m, balance, r);
    for (before, m.samples) |b, a| try testing.expectEqual(@min(b, 1), a);
}

test "the pattern reaches the kernel as the mosaic has it" {
    for ([_]Cfa{ .bayer("RGGB"), .bayer("GRBG"), .bayer("GBRG"), .bayer("BGGR"), .xtrans, Cfa.xtrans.shifted(5, 2) }) |cfa| {
        const p: highlights.Push = .init(.{ .method = .reconstruct }, balance, cfa, 8, 8);
        for (0..13) |y| for (0..13) |x| {
            try testing.expectEqual(@as(u32, cfa.at(@intCast(x), @intCast(y))), @import("../colors.zig").at(&p.colors, @intCast(x), @intCast(y)));
        };
        try testing.expectEqual(@as(f32, 1), p.floor);
        try testing.expectEqual(@as(f32, 2 * highlights.clipped_level), p.clip[0]);
    }
}

test "failing allocations end cleanly" {
    const Run = struct {
        fn run(gpa: Allocator) !void {
            var img = try scene(gpa, .bayer("RGGB"), size, size, sun);
            defer img.deinit(gpa);
            const r = (try highlights.survey(gpa, testing.io, img, balance, .reconstruct)).?;
            var m = try balanced(gpa, img);
            defer m.deinit(gpa);
            try highlights.apply(gpa, testing.io, &m, balance, r);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{});
}
