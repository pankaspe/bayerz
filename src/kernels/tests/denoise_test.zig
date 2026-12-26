const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const raw = @import("bz_raw");
const prepare = @import("../prepare.zig");
const denoise = @import("../denoise.zig");
const Multipliers = @import("../white_balance.zig").Multipliers;
const Cfa = raw.SensorImage.Cfa;

const rggb: Cfa = .bayer("RGGB");
const white = 16383;
/// Below it the noise of the darkest light is kept, as a sensor keeps it.
const black = 1024;
const balance: Multipliers = .{ .rgb = .{ 2, 1, 1.5 } };

/// A sensor that saw a neutral scene: `light(x, y)` is the light after white balance, with
/// noise of variance `a·x + b` (normalised units, before the balance) drawn from `seed`.
fn scene(gpa: Allocator, cfa: Cfa, w: u32, h: u32, light: *const fn (u32, u32) f32, model: denoise.Model, seed: u64) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, @as(usize, w) * h);
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    for (0..h) |y| for (0..w) |x| {
        const c = cfa.at(@intCast(x), @intCast(y));
        const v = light(@intCast(x), @intCast(y)) / balance.rgb[c];
        const noisy = v + model.sigma(v) * r.floatNorm(f32);
        pixels[y * w + x] = @intFromFloat(@round(std.math.clamp(black + noisy * (white - black), 0, white)));
    };
    return .{
        .width = w,
        .height = h,
        .pixels = pixels,
        .cfa = cfa,
        .white = @splat(white),
        .black = .{ .levels = try gpa.dupe(f32, &.{black}) },
        .active_area = .sized(w, h),
        .crop = .sized(w, h),
    };
}

fn balanced(gpa: Allocator, image: raw.SensorImage, area: @import("bz_core").Rect) !prepare.Mosaic {
    var m = try prepare.normalize(gpa, testing.io, image, area);
    errdefer m.deinit(gpa);
    try balance.apply(testing.io, &m);
    return m;
}

/// A slow ramp of light, darkest top left: flat enough everywhere for the noise to show.
fn ramp(x: u32, y: u32) f32 {
    return 0.002 + 0.3 * @as(f32, @floatFromInt(x + y)) / 1024;
}

fn grey(_: u32, _: u32) f32 {
    return 0.2;
}

/// Two greys side by side, an edge down the middle.
fn edge(x: u32, _: u32) f32 {
    return if (x < 48) 0.1 else 0.3;
}

const iso3200: denoise.Model = .{ .a = 4e-4, .b = 4e-6 };

test "the noise model is read from the photo" {
    const gpa = testing.allocator;
    for ([_]Cfa{ rggb, .xtrans }) |cfa| {
        var image = try scene(gpa, cfa, 512, 512, ramp, iso3200, 11);
        defer image.deinit(gpa);
        const m = (try denoise.readModel(gpa, testing.io, image)).?;
        try testing.expectApproxEqRel(iso3200.a, m.a, 0.05);
        try testing.expectApproxEqRel(iso3200.b, m.b, 0.15);
    }
}

test "a picture with no noise has no model, or one of almost none" {
    const gpa = testing.allocator;
    var image = try scene(gpa, rggb, 256, 256, ramp, .{ .a = 0, .b = 0 }, 1);
    defer image.deinit(gpa);
    if (try denoise.readModel(gpa, testing.io, image)) |m| try testing.expect(m.sigma(0.18) < 1e-3);
}

fn spread(values: []const f32, w: u32, x0: u32, y0: u32, size: u32) [2]f64 {
    // Mean and standard deviation of the green sites of a square.
    var sum: f64 = 0;
    var squares: f64 = 0;
    var n: f64 = 0;
    for (y0..y0 + size) |y| for (x0..x0 + size) |x| {
        if ((x + y) % 2 == 0) continue; // RGGB: greens where x + y is odd
        const v = values[y * w + x];
        sum += v;
        squares += v * v;
        n += 1;
    };
    const mean = sum / n;
    return .{ mean, @sqrt(@max(squares / n - mean * mean, 0)) };
}

test "a flat grey gets quieter and keeps its light" {
    const gpa = testing.allocator;
    var image = try scene(gpa, rggb, 96, 96, grey, iso3200, 2);
    defer image.deinit(gpa);
    var m = try balanced(gpa, image, image.crop);
    defer m.deinit(gpa);
    const before = spread(m.samples, 96, 16, 16, 64);
    try denoise.apply(gpa, testing.io, &m, 0, 0, iso3200, balance, .{ .luminance = 1 }, false);
    const after = spread(m.samples, 96, 16, 16, 64);
    try testing.expectApproxEqAbs(before[0], after[0], 0.002);
    try testing.expect(after[1] < before[1] / 4);
}

test "an edge stays where and as steep as it was" {
    const gpa = testing.allocator;
    var image = try scene(gpa, rggb, 96, 96, edge, iso3200, 3);
    defer image.deinit(gpa);
    var m = try balanced(gpa, image, image.crop);
    defer m.deinit(gpa);
    try denoise.apply(gpa, testing.io, &m, 0, 0, iso3200, balance, .{ .luminance = 1 }, false);
    // The greens either side of the edge, one site from it.
    var dark: f64 = 0;
    var light: f64 = 0;
    for (16..80) |y| {
        const l = if ((y + 46) % 2 == 1) m.samples[y * 96 + 46] else m.samples[y * 96 + 47];
        const r = if ((y + 48) % 2 == 1) m.samples[y * 96 + 48] else m.samples[y * 96 + 49];
        dark += l;
        light += r;
    }
    try testing.expectApproxEqAbs(0.1, dark / 64, 0.01);
    try testing.expectApproxEqAbs(0.3, light / 64, 0.01);
}

test "strength 0 and pictures too small to search are left as they are" {
    const gpa = testing.allocator;
    var image = try scene(gpa, rggb, 96, 96, grey, iso3200, 4);
    defer image.deinit(gpa);
    var m = try balanced(gpa, image, image.crop);
    defer m.deinit(gpa);
    const copy = try gpa.dupe(f32, m.samples);
    defer gpa.free(copy);
    try denoise.apply(gpa, testing.io, &m, 0, 0, iso3200, balance, .{ .strength = 0 }, false);
    try testing.expectEqualSlices(f32, copy, m.samples);
    var small = try balanced(gpa, image, .sized(denoise.minSize(2) - 2, 96));
    defer small.deinit(gpa);
    const copy_small = try gpa.dupe(f32, small.samples);
    defer gpa.free(copy_small);
    try denoise.apply(gpa, testing.io, &small, 0, 0, iso3200, balance, .{}, false);
    try testing.expectEqualSlices(f32, copy_small, small.samples);
}

test "a part denoised alone is the whole's away from its border" {
    const gpa = testing.allocator;
    const size = 400;
    var image = try scene(gpa, rggb, size, size, ramp, iso3200, 5);
    defer image.deinit(gpa);
    var whole = try balanced(gpa, image, image.crop);
    defer whole.deinit(gpa);
    try denoise.apply(gpa, testing.io, &whole, 0, 0, iso3200, balance, .{}, false);
    // A part at an odd corner: the pattern shifted.
    const area: @import("bz_core").Rect = .{ .x = 37, .y = 54, .width = 300, .height = 290 };
    var part = try balanced(gpa, image, area);
    defer part.deinit(gpa);
    try denoise.apply(gpa, testing.io, &part, area.x, area.y, iso3200, balance, .{}, false);
    const r = denoise.reach(2);
    for (r..area.height - r) |y| for (r..area.width - r) |x| {
        try testing.expectEqual(whole.samples[(area.y + y) * size + area.x + x], part.samples[y * area.width + x]);
    };
}

test "the luminance share left is grain: grey, and as much as asked" {
    const gpa = testing.allocator;
    var image = try scene(gpa, rggb, 96, 96, grey, iso3200, 6);
    defer image.deinit(gpa);
    var full = try balanced(gpa, image, image.crop);
    defer full.deinit(gpa);
    var half = try balanced(gpa, image, image.crop);
    defer half.deinit(gpa);
    const before = spread(full.samples, 96, 16, 16, 64);
    try denoise.apply(gpa, testing.io, &full, 0, 0, iso3200, balance, .{ .luminance = 1 }, false);
    try denoise.apply(gpa, testing.io, &half, 0, 0, iso3200, balance, .{ .luminance = 0.5 }, false);
    const quiet = spread(full.samples, 96, 16, 16, 64);
    const grainy = spread(half.samples, 96, 16, 16, 64);
    try testing.expect(grainy[1] > 2 * quiet[1]);
    try testing.expect(grainy[1] < before[1]);
    // The colour noise is taken out all the same: the cells' red against blue as quiet.
    try testing.expectApproxEqRel(colourSpread(full.samples), colourSpread(half.samples), 0.05);
}

/// The spread of red against blue over the cells of the middle of a 96 × 96 RGGB mosaic,
/// balanced as `balance` (a grey is equal in both).
fn colourSpread(values: []const f32) f64 {
    var sum: f64 = 0;
    var squares: f64 = 0;
    var n: f64 = 0;
    var y: usize = 16;
    while (y < 80) : (y += 2) {
        var x: usize = 16;
        while (x < 80) : (x += 2) {
            const d: f64 = values[y * 96 + x] - values[(y + 1) * 96 + x + 1];
            sum += d;
            squares += d * d;
            n += 1;
        }
    }
    const mean = sum / n;
    return @sqrt(@max(squares / n - mean * mean, 0));
}

test "luminance and colour both 0 leave the mosaic as it is" {
    const gpa = testing.allocator;
    var image = try scene(gpa, rggb, 96, 96, grey, iso3200, 7);
    defer image.deinit(gpa);
    var m = try balanced(gpa, image, image.crop);
    defer m.deinit(gpa);
    const copy = try gpa.dupe(f32, m.samples);
    defer gpa.free(copy);
    try denoise.apply(gpa, testing.io, &m, 0, 0, iso3200, balance, .{ .luminance = 0, .colour = 0 }, false);
    try testing.expectEqualSlices(f32, copy, m.samples);
}

test "a preview takes the noise out of what a picture at a quarter of its size shows" {
    const gpa = testing.allocator;
    var image = try scene(gpa, rggb, 256, 256, grey, iso3200, 8);
    defer image.deinit(gpa);
    var m = try balanced(gpa, image, image.crop);
    defer m.deinit(gpa);
    const before = cellGreens(m.samples);
    try denoise.apply(gpa, testing.io, &m, 0, 0, iso3200, balance, .{ .luminance = 1 }, true);
    const after = cellGreens(m.samples);
    try testing.expectApproxEqAbs(before[0], after[0], 0.002);
    try testing.expect(after[1] < before[1] / 2);
}

/// Mean and spread of the greens of each 4 × 4 block (about what a pixel of a picture shown at
/// a quarter of its size or less averages) in the middle of a 256 × 256 RGGB mosaic.
fn cellGreens(values: []const f32) [2]f64 {
    var sum: f64 = 0;
    var squares: f64 = 0;
    var n: f64 = 0;
    var y: usize = 32;
    while (y < 224) : (y += 4) {
        var x: usize = 32;
        while (x < 224) : (x += 4) {
            var g: f64 = 0;
            for (0..4) |v| for (0..4) |u| {
                if ((x + u + y + v) % 2 == 1) g += values[(y + v) * 256 + x + u];
            };
            g /= 8;
            sum += g;
            squares += g * g;
            n += 1;
        }
    }
    const mean = sum / n;
    return .{ mean, @sqrt(@max(squares / n - mean * mean, 0)) };
}

/// The mean and the spread, colour by colour, of the sites of a square of `m` from (`at`, `at`).
fn spreads(m: prepare.Mosaic, at: u32, size: u32) [3][2]f64 {
    var out: [3][2]f64 = undefined;
    for (&out, 0..) |*o, c| {
        var sum: f64 = 0;
        var squares: f64 = 0;
        var n: f64 = 0;
        for (at..at + size) |y| for (at..at + size) |x| {
            if (m.cfa.at(@intCast(x), @intCast(y)) != c) continue;
            const v: f64 = m.samples[y * m.width + x];
            sum += v;
            squares += v * v;
            n += 1;
        };
        const mean = sum / n;
        o.* = .{ mean, @sqrt(@max(squares / n - mean * mean, 0)) };
    }
    return out;
}

test "X-Trans: a flat grey gets quieter in every colour and keeps its light, wherever the pattern starts" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0, 0 }, .{ 1, 4 }, .{ 5, 2 } }) |at| {
        var image = try scene(gpa, Cfa.xtrans.shifted(at[0], at[1]), 160, 160, grey, iso3200, 2);
        defer image.deinit(gpa);
        var m = try balanced(gpa, image, image.crop);
        defer m.deinit(gpa);
        const before = spreads(m, 24, 112);
        try denoise.apply(gpa, testing.io, &m, 0, 0, iso3200, balance, .{ .luminance = 1 }, false);
        const after = spreads(m, 24, 112);
        for (before, after) |b, a| {
            try testing.expectApproxEqAbs(b[0], a[0], 0.002);
            try testing.expect(a[1] < b[1] / 4);
        }
    }
}

test "X-Trans: without noise to take, any mosaic comes back as it was: the cells' channels turn back" {
    const gpa = testing.allocator;
    var image = try scene(gpa, .xtrans, 100, 97, grey, .{ .a = 0.02, .b = 1e-3 }, 9);
    defer image.deinit(gpa);
    var m = try balanced(gpa, image, image.crop);
    defer m.deinit(gpa);
    const copy = try gpa.dupe(f32, m.samples);
    defer gpa.free(copy);
    // Noise far below what is there: nothing looks alike.
    try denoise.apply(gpa, testing.io, &m, 0, 0, .{ .a = 1e-9, .b = 1e-10 }, balance, .{ .luminance = 1 }, false);
    for (copy, m.samples) |a, b| try testing.expectApproxEqAbs(a, b, 1e-3);
}

test "X-Trans: an edge stays where and as steep as it was" {
    const gpa = testing.allocator;
    var image = try scene(gpa, .xtrans, 96, 96, edge, iso3200, 3);
    defer image.deinit(gpa);
    var m = try balanced(gpa, image, image.crop);
    defer m.deinit(gpa);
    try denoise.apply(gpa, testing.io, &m, 0, 0, iso3200, balance, .{ .luminance = 1 }, false);
    // Every site of the columns beside the edge.
    var sides: [2]f64 = @splat(0);
    for (16..80) |y| {
        sides[0] += m.samples[y * 96 + 47] / 64.0;
        sides[1] += m.samples[y * 96 + 48] / 64.0;
    }
    try testing.expectApproxEqAbs(0.1, sides[0], 0.01);
    try testing.expectApproxEqAbs(0.3, sides[1], 0.01);
}

test "X-Trans: a part denoised alone is the whole's away from its border; one too small is left" {
    const gpa = testing.allocator;
    const size = 460;
    var image = try scene(gpa, Cfa.xtrans.shifted(3, 1), size, size, ramp, iso3200, 5);
    defer image.deinit(gpa);
    var whole = try balanced(gpa, image, image.crop);
    defer whole.deinit(gpa);
    try denoise.apply(gpa, testing.io, &whole, 0, 0, iso3200, balance, .{}, false);
    const area: @import("bz_core").Rect = .{ .x = 37, .y = 58, .width = 330, .height = 300 };
    var part = try balanced(gpa, image, area);
    defer part.deinit(gpa);
    try denoise.apply(gpa, testing.io, &part, area.x, area.y, iso3200, balance, .{}, false);
    const r = denoise.reach(3);
    for (r..area.height - r) |y| for (r..area.width - r) |x| {
        try testing.expectEqual(whole.samples[(area.y + y) * size + area.x + x], part.samples[y * area.width + x]);
    };
    var small = try balanced(gpa, image, .sized(denoise.minSize(3) - 6, 96));
    defer small.deinit(gpa);
    const copy = try gpa.dupe(f32, small.samples);
    defer gpa.free(copy);
    try denoise.apply(gpa, testing.io, &small, 0, 0, iso3200, balance, .{}, false);
    try testing.expectEqualSlices(f32, copy, small.samples);
}

test "X-Trans: a preview takes the coarse noise out" {
    const gpa = testing.allocator;
    // The first cell at the first site: the blocks below are the half level's.
    var image = try scene(gpa, Cfa.xtrans.shifted(1, 1), 288, 288, grey, iso3200, 8);
    defer image.deinit(gpa);
    var m = try balanced(gpa, image, image.crop);
    defer m.deinit(gpa);
    const before = blockSpread(m);
    try denoise.apply(gpa, testing.io, &m, 0, 0, iso3200, balance, .{ .luminance = 1 }, true);
    try testing.expect(blockSpread(m) < before / 2);
}

/// The spread of the means of the blocks of 6 × 6 sites in the middle of `m`.
fn blockSpread(m: prepare.Mosaic) f64 {
    var sum: f64 = 0;
    var squares: f64 = 0;
    var n: f64 = 0;
    var y: usize = 48;
    while (y < 240) : (y += 6) {
        var x: usize = 48;
        while (x < 240) : (x += 6) {
            var b: f64 = 0;
            for (0..6) |v| for (0..6) |u| {
                b += m.samples[(y + v) * m.width + x + u] / 36.0;
            };
            sum += b;
            squares += b * b;
            n += 1;
        }
    }
    const mean = sum / n;
    return @sqrt(@max(squares / n - mean * mean, 0));
}
