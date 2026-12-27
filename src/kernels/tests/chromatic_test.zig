const std = @import("std");
const testing = std.testing;
const raw = @import("bz_raw");
const prepare = @import("../prepare.zig");
const chromatic = @import("../chromatic.zig");

const gpa = testing.allocator;

/// Light at (x, y): waves in several directions, so every part of the picture has edges
/// running every way.
fn scene(x: f32, y: f32) f32 {
    return 0.35 + 0.1 * @sin(0.31 * x + 0.17 * y) + 0.08 * @sin(-0.23 * x + 0.29 * y) + 0.07 * @sin(0.41 * x - 0.05 * y + 1);
}

const width = 1840;
const height = 1320;
const black: f32 = 256;
const white: f32 = 4095;

/// A mosaic of `scene`, of pattern `cfa`, whose red light comes from `red`'s shift away and blue from
/// `blue`'s (no shift for green), in a picture of its own centre; light noise.
fn shifted(cfa: raw.SensorImage.Cfa, red: chromatic.Shift, blue: chromatic.Shift, seed: u64) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, width * height);
    errdefer gpa.free(pixels);
    var image: raw.SensorImage = .{
        .width = width,
        .height = height,
        .pixels = pixels,
        .cfa = cfa,
        .black = .{},
        .white = @splat(white),
        .active_area = .sized(width, height),
        .crop = .{ .x = 8, .y = 8, .width = width - 16, .height = height - 16 },
    };
    const frame: chromatic.Model = .frame(image);
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    for (0..height) |yy| for (0..width) |xx| {
        const x: f32 = @floatFromInt(xx);
        const y: f32 = @floatFromInt(yy);
        const u = (x - frame.cx) * frame.inv_norm;
        const v = (y - frame.cy) * frame.inv_norm;
        const colour = image.cfa.?.at(@intCast(xx), @intCast(yy));
        const d: [2]f32 = switch (colour) {
            0 => red.at(u, v),
            2 => blue.at(u, v),
            else => .{ 0, 0 },
        };
        // The colour's light at p comes from p − d.
        const l = scene(x - d[0], y - d[1]);
        const noise = (r.float(f32) - 0.5) * 3;
        pixels[yy * width + xx] = @intFromFloat(std.math.clamp(@round(black + l * (white - black) + noise), 0, white));
    };
    return image;
}

fn blackOf(image: *raw.SensorImage) !void {
    image.black.levels = try gpa.alloc(f32, 1);
    image.black.levels[0] = black;
    image.black.rows = 1;
    image.black.columns = 1;
}

fn free(image: *raw.SensorImage) void {
    gpa.free(image.pixels);
    gpa.free(image.black.levels);
}

const rggb: raw.SensorImage.Cfa = .bayer("RGGB");
const patterns = [_]raw.SensorImage.Cfa{ rggb, raw.SensorImage.Cfa.xtrans.shifted(1, 4) };
const red_shift: chromatic.Shift = .{ .tx = 0.1, .a = 1.2, .b = -0.4 };
const blue_shift: chromatic.Shift = .{ .ty = -0.1, .a = -0.9, .c = 0.5 };

test "a lens's shift of red and blue is read back from the photo" {
    for (patterns) |cfa| try readBack(cfa);
}

fn readBack(cfa: raw.SensorImage.Cfa) !void {
    var image = try shifted(cfa, red_shift, blue_shift, 1);
    defer free(&image);
    try blackOf(&image);
    const e = try chromatic.estimate(gpa, testing.io, image);
    const m = e.model orelse return error.TestExpectedModel;
    try testing.expect(e.kept >= 100);
    // Over the picture (the tiles reach r ≈ 0.85), the shifts agree within a tenth of a site.
    var k: u32 = 0;
    while (k <= 20) : (k += 1) {
        const t = @as(f32, @floatFromInt(k)) / 20 * 0.85;
        for ([_][2]f32{ .{ t * 0.8, t * 0.6 }, .{ -t * 0.8, t * 0.6 }, .{ t, 0 }, .{ 0, -t * 0.7 } }) |p| {
            const want_r = red_shift.at(p[0], p[1]);
            const got_r = m.red.at(p[0], p[1]);
            const want_b = blue_shift.at(p[0], p[1]);
            const got_b = m.blue.at(p[0], p[1]);
            for (0..2) |i| {
                try testing.expectApproxEqAbs(want_r[i], got_r[i], 0.1);
                try testing.expectApproxEqAbs(want_b[i], got_b[i], 0.1);
            }
        }
    }
}

test "corrected, red and blue follow the green again" {
    for (patterns) |cfa| try follow(cfa);
}

fn follow(cfa: raw.SensorImage.Cfa) !void {
    var image = try shifted(cfa, red_shift, blue_shift, 2);
    defer free(&image);
    try blackOf(&image);
    const model = (try chromatic.estimate(gpa, testing.io, image)).model.?;
    // A part away from the centre, where the shift is largest.
    const area: @import("bz_core").Rect = .{ .x = 1400, .y = 900, .width = 300, .height = 260 };
    var m = try prepare.normalize(gpa, testing.io, image, area);
    defer m.deinit(gpa);
    const before = try errorOf(m, area);
    try chromatic.apply(gpa, testing.io, &m, model, area.x, area.y);
    const after = try errorOf(m, area);
    try testing.expect(before > 0.02);
    try testing.expect(after < before / 5);
}

/// The root mean square distance of the red and blue sites of `m` (cut at `area`) from the
/// scene's light at their own place, inside a margin.
fn errorOf(m: prepare.Mosaic, area: @import("bz_core").Rect) !f32 {
    var sum: f64 = 0;
    var n: f64 = 0;
    for (12..m.height - 12) |y| for (12..m.width - 12) |x| {
        const c = m.cfa.at(@intCast(x), @intCast(y));
        if (c == 1) continue;
        const want = scene(@floatFromInt(area.x + x), @floatFromInt(area.y + y));
        const d = m.samples[y * m.width + x] - want;
        sum += d * d;
        n += 1;
    };
    return @floatCast(@sqrt(sum / n));
}

test "a lens without the shift, a flat picture and a small one give no model" {
    for (patterns) |cfa| {
        var image = try shifted(cfa, .{}, .{}, 3);
        defer free(&image);
        try blackOf(&image);
        const e = try chromatic.estimate(gpa, testing.io, image);
        try testing.expect(e.tiles > 100);
        try testing.expectEqual(@as(?chromatic.Model, null), e.model);
        try testing.expect(e.largest < 0.1);
    }
    {
        var image = try shifted(rggb, .{}, .{}, 4);
        defer free(&image);
        try blackOf(&image);
        @memset(image.pixels, 1500);
        const e = try chromatic.estimate(gpa, testing.io, image);
        try testing.expectEqual(@as(u32, 0), e.tiles);
        try testing.expectEqual(@as(?chromatic.Model, null), e.model);
    }
    {
        var image = try shifted(rggb, red_shift, blue_shift, 5);
        defer free(&image);
        try blackOf(&image);
        image.crop = .{ .x = 0, .y = 0, .width = 600, .height = 400 };
        try testing.expectEqual(@as(?chromatic.Model, null), (try chromatic.estimate(gpa, testing.io, image)).model);
        image.cfa = null;
        try testing.expectEqual(@as(?chromatic.Model, null), (try chromatic.estimate(gpa, testing.io, image)).model);
    }
}

test "a shift past the usual is taken when the whole picture agrees, never past the most" {
    for ([_]f32{ 7.2, 9.5 }, [_]bool{ true, false }) |a, taken| {
        var image = try shifted(rggb, .{ .a = a }, blue_shift, 8);
        defer free(&image);
        try blackOf(&image);
        const e = try chromatic.estimate(gpa, testing.io, image);
        try testing.expectEqual(taken, e.model != null);
        if (e.model) |m| try testing.expectApproxEqAbs(a, m.largest(), 0.2);
    }
}

test "no shift leaves the mosaic as it was; green sites are never changed" {
    for ([_]raw.SensorImage.Cfa{ .bayer("GBRG"), .xtrans, raw.SensorImage.Cfa.xtrans.shifted(2, 3) }) |cfa| {
        var samples: [64 * 48]f32 = undefined;
        var prng = std.Random.DefaultPrng.init(6);
        for (&samples) |*v| v.* = prng.random().float(f32);
        const copy = samples;
        var m: prepare.Mosaic = .{ .width = 64, .height = 48, .samples = &samples, .cfa = cfa };
        const frame: chromatic.Model = .{ .cx = 40, .cy = 30, .inv_norm = 0.02 };
        try chromatic.apply(gpa, testing.io, &m, frame, 3, 5);
        for (samples, copy) |a, b| try testing.expectApproxEqAbs(b, a, 1e-5);
        var model = frame;
        model.red.a = 2;
        model.blue.tx = -1.5;
        try chromatic.apply(gpa, testing.io, &m, model, 3, 5);
        var changed: usize = 0;
        for (samples, copy, 0..) |a, b, i| {
            if (m.cfa.at(@intCast(i % 64), @intCast(i / 64)) == 1) try testing.expectEqual(b, a) else changed += @intFromBool(a != b);
        }
        // The red and blue sites, nearly all: a half on Bayer, four of nine on X-Trans.
        try testing.expect(changed > samples.len / 3);
    }
}

test "the largest shift is read at the corners" {
    var m: chromatic.Model = .{ .cx = 0, .cy = 0, .inv_norm = 1 };
    m.red.a = 1.5;
    try testing.expectApproxEqAbs(@as(f32, 1.5), m.largest(), 1e-4);
    m.blue.tx = 2;
    m.blue.a = 0.5;
    try testing.expect(m.largest() > 2.3);
}

test "estimating ends cleanly when allocations fail" {
    var image = try shifted(rggb, red_shift, blue_shift, 7);
    defer free(&image);
    try blackOf(&image);
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator, im: raw.SensorImage) !void {
            _ = try chromatic.estimate(a, testing.io, im);
        }
    }.run, .{image});
}

test "an active area and a crop starting on an odd site: tiles stay inside" {
    for (patterns) |cfa| {
        var image = try shifted(cfa, red_shift, blue_shift, 6);
        defer free(&image);
        try blackOf(&image);
        image.active_area = .{ .x = 1, .y = 1, .width = width - 1, .height = height - 1 };
        image.crop = .{ .x = 1, .y = 1, .width = width - 2, .height = height - 2 };
        const e = try chromatic.estimate(gpa, testing.io, image);
        try testing.expect(e.tiles > 100);
    }
}
