const std = @import("std");
const testing = std.testing;
const raw = @import("bz_raw");
const capture_blur = @import("../capture_blur.zig");

const gpa = testing.allocator;
const rggb: raw.SensorImage.Cfa = .bayer("RGGB");

/// A dark mosaic of `cfa` (black 256, white 4095) scattered with Gaussian points of `sigma` at
/// sub-pixel places, light noise, and `hot` single bright sites.
fn points(cfa: raw.SensorImage.Cfa, sigma: f32, count: u32, hot: u32) !raw.SensorImage {
    // As many points as far apart: an X-Trans pattern has fewer greens to centre them on.
    const n: usize = if (cfa.width == 2) 512 else 1024;
    const black: f32 = 256;
    const white: f32 = 4095;
    const light = try gpa.alloc(f32, n * n);
    defer gpa.free(light);
    @memset(light, 0);
    var prng = std.Random.DefaultPrng.init(11);
    const r = prng.random();
    for (0..count) |_| {
        const cx = 16 + r.float(f32) * @as(f32, @floatFromInt(n - 32));
        const cy = 16 + r.float(f32) * @as(f32, @floatFromInt(n - 32));
        const amp = 0.3 + r.float(f32) * 0.5;
        const x0: usize = @intFromFloat(cx - 6);
        const y0: usize = @intFromFloat(cy - 6);
        for (y0..y0 + 13) |y| for (x0..x0 + 13) |x| {
            const dx = @as(f32, @floatFromInt(x)) - cx;
            const dy = @as(f32, @floatFromInt(y)) - cy;
            light[y * n + x] += amp * @exp(-(dx * dx + dy * dy) / (2 * sigma * sigma));
        };
    }
    const pixels = try gpa.alloc(u16, n * n);
    for (pixels, light) |*p, l| {
        const noise = (r.float(f32) - 0.5) * 4;
        p.* = @intFromFloat(std.math.clamp(@round(black + 4 + l * (white - black) + noise), 0, white));
    }
    for (0..hot) |_| {
        const x = 8 + r.uintLessThan(usize, n - 16);
        const y = 8 + r.uintLessThan(usize, n - 16);
        pixels[y * n + x] = 3000;
    }
    return .{
        .width = @intCast(n),
        .height = @intCast(n),
        .pixels = pixels,
        .cfa = cfa,
        .black = .{},
        .white = @splat(white),
        .active_area = .sized(@intCast(n), @intCast(n)),
        .crop = .{ .x = 4, .y = 4, .width = @intCast(n - 8), .height = @intCast(n - 8) },
    };
}

fn blackOf(image: *raw.SensorImage, level: f32) !void {
    image.black.levels = try gpa.alloc(f32, 1);
    image.black.levels[0] = level;
    image.black.rows = 1;
    image.black.columns = 1;
}

test "the blur of Gaussian points is read back, hot pixels left out" {
    for ([_]raw.SensorImage.Cfa{ rggb, .xtrans, raw.SensorImage.Cfa.xtrans.shifted(4, 1) }) |cfa| for ([_]f32{ 0.5, 0.7, 0.9 }) |sigma| {
        var image = try points(cfa, sigma, if (cfa.width == 2) 1000 else 4000, 200);
        defer image.deinit(gpa);
        try blackOf(&image, 256);
        const e = try capture_blur.estimate(gpa, testing.io, image);
        try testing.expect(e.points >= capture_blur.min_points);
        try testing.expectApproxEqRel(sigma, e.sigma.?, 0.1);
    };
}

test "the radius stays within what capture sharpening takes" {
    var image = try points(rggb, 1.4, 1000, 0);
    defer image.deinit(gpa);
    try blackOf(&image, 256);
    const e = try capture_blur.estimate(gpa, testing.io, image);
    try testing.expectEqual(capture_blur.max_sigma, e.sigma.?);
}

test "a picture with no points says so" {
    for ([_]raw.SensorImage.Cfa{ rggb, .xtrans }) |cfa| {
        var image = try points(cfa, 0.7, 0, 50);
        defer image.deinit(gpa);
        try blackOf(&image, 256);
        const e = try capture_blur.estimate(gpa, testing.io, image);
        try testing.expectEqual(@as(?f32, null), e.sigma);
    }
}

test "linear raw and tiny pictures give nothing" {
    var image = try points(rggb, 0.7, 10, 0);
    defer image.deinit(gpa);
    try blackOf(&image, 256);
    const keep = image.cfa;
    image.cfa = null;
    try testing.expectEqual(@as(?f32, null), (try capture_blur.estimate(gpa, testing.io, image)).sigma);
    image.cfa = keep;
    image.crop = .{ .x = 4, .y = 4, .width = 6, .height = 6 };
    try testing.expectEqual(@as(?f32, null), (try capture_blur.estimate(gpa, testing.io, image)).sigma);
}
