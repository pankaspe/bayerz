const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const linear = @import("../linear.zig");
const highlights = @import("../highlights.zig");
const white_point = @import("../white_point.zig");
const Multipliers = @import("../white_balance.zig").Multipliers;

const balance: Multipliers = .{ .rgb = .{ 2, 1, 1.5 } };

/// Linear raw whose value `c` of pixel (x, y) is `at(x, y, c)`.
fn imageOf(gpa: Allocator, w: u32, h: u32, channels: u8, at: *const fn (u32, u32, u32) u16) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, @as(usize, w) * h * channels);
    for (pixels, 0..) |*p, i| {
        const n = i / channels;
        p.* = at(@intCast(n % w), @intCast(n / w), @intCast(i % channels));
    }
    return .{ .width = w, .height = h, .channels = channels, .pixels = pixels, .white = @splat(1000), .active_area = .sized(w, h), .crop = .sized(w, h) };
}

fn steps(x: u32, y: u32, c: u32) u16 {
    return @intCast(100 + 10 * x + 3 * y + 100 * c);
}

test "levels per colour, place, row and column; the balance; the area; pairs of pixels averaged" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa, 10, 8, 3, steps);
    defer img.deinit(gpa);
    img.active_area = .{ .x = 1, .y = 2, .width = 9, .height = 6 };
    img.crop = img.active_area;
    img.white = .{ 900, 1000, 1100, 1 };
    img.black = .{ .rows = 2, .columns = 1, .levels = try gpa.dupe(f32, &.{ 10, 20, 30, 40, 50, 60 }), .delta_h = try gpa.alloc(f32, 9), .delta_v = try gpa.alloc(f32, 6) };
    for (img.black.delta_h, 0..) |*d, i| d.* = @floatFromInt(i);
    for (img.black.delta_v, 0..) |*d, i| d.* = 0.5 * @as(f32, @floatFromInt(i));
    const area: core.Rect = .{ .x = 3, .y = 3, .width = 6, .height = 4 };
    var out = try linear.picture(gpa, testing.io, img, area, balance, null, false);
    defer out.deinit(gpa);
    try testing.expectEqual(6, out.width);
    for (0..4) |y| for (0..6) |x| for (0..3) |c| {
        const ax = x + 2;
        const ay = y + 1;
        const level = img.black.levels[(ay % 2) * 3 + c];
        const v: f32 = @floatFromInt(steps(@intCast(x + 3), @intCast(y + 3), @intCast(c)));
        const want = (v - level - img.black.delta_h[ax] - img.black.delta_v[ay]) / (img.white[c] - level) * balance.rgb[c];
        const px: [4]f32 = out.row(@intCast(y))[x];
        try testing.expectApproxEqAbs(want, px[c], 1e-6);
    };
    var half = try linear.picture(gpa, testing.io, img, area, balance, null, true);
    defer half.deinit(gpa);
    try testing.expectEqual(3, half.width);
    try testing.expectEqual(2, half.height);
    for (0..2) |y| for (0..3) |x| for (0..3) |c| {
        var sum: f32 = 0;
        for (0..2) |j| for (0..2) |i| {
            const px: [4]f32 = out.row(@intCast(2 * y + j))[2 * x + i];
            sum += px[c];
        };
        const px: [4]f32 = half.row(@intCast(y))[x];
        try testing.expectApproxEqAbs(sum / 4, px[c], 1e-6);
    };
}

/// A neutral scene (as `balance` sees it) with a burnt disc.
fn sun(x: u32, y: u32, c: u32) u16 {
    const dx = @as(f32, @floatFromInt(x)) - 24;
    const dy = @as(f32, @floatFromInt(y)) - 24;
    const light: f32 = if (dx * dx + dy * dy < 100) 3 else 0.5;
    return @intFromFloat(@min(light / balance.rgb[c] * 1000, 1000));
}

fn dim(_: u32, _: u32, _: u32) u16 {
    return 300;
}

test "burnt lights: white, not pink, and the ground untouched; clip levels them" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa, 48, 48, 3, sun);
    defer img.deinit(gpa);
    const r = (try highlights.survey(gpa, testing.io, img, balance, .reconstruct)).?;
    for (r.chroma) |c| try testing.expectApproxEqAbs(0, c, 5e-3);
    var plain = try linear.picture(gpa, testing.io, img, img.crop, balance, null, false);
    defer plain.deinit(gpa);
    var out = try linear.picture(gpa, testing.io, img, img.crop, balance, r, false);
    defer out.deinit(gpa);
    try testing.expectEqual(plain.pixels[0], out.pixels[0]);
    const burnt: [4]f32 = out.row(24)[24];
    // As clipped: 2, 1, 1.5; the lowest rises to the others' mean.
    try testing.expectApproxEqAbs(1.75, burnt[1], 5e-3);
    try testing.expectApproxEqAbs(2, burnt[0], 1e-4);
    var clipped = try linear.picture(gpa, testing.io, img, img.crop, balance, (try highlights.survey(gpa, testing.io, img, balance, .clip)).?, false);
    defer clipped.deinit(gpa);
    try testing.expectEqual(core.Pixel{ 1, 1, 1, 1 }, clipped.row(24)[24]);
    // Nothing clipped: nothing to rebuild.
    var quiet = try imageOf(gpa, 16, 16, 3, dim);
    defer quiet.deinit(gpa);
    try testing.expectEqual(null, try highlights.survey(gpa, testing.io, quiet, balance, .reconstruct));
}

test "one value a pixel: grey, whatever the multipliers" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa, 12, 9, 1, steps);
    defer img.deinit(gpa);
    img.pixels[5] = 1200;
    try testing.expectEqual(null, try highlights.survey(gpa, testing.io, img, balance, .reconstruct));
    var out = try linear.picture(gpa, testing.io, img, img.crop, balance, null, false);
    defer out.deinit(gpa);
    try testing.expectEqual(core.Pixel{ 0.1, 0.1, 0.1, 1 }, out.pixels[0]);
    try testing.expectApproxEqAbs(1.2, @as([4]f32, out.pixels[5])[1], 1e-6);
    var clipped = try linear.picture(gpa, testing.io, img, img.crop, balance, .{ .method = .clip }, false);
    defer clipped.deinit(gpa);
    try testing.expectEqual(core.Pixel{ 1, 1, 1, 1 }, clipped.pixels[5]);
}

/// Greys under a light of 4500 K (sRGB values), a corner of them clipped.
fn warm(x: u32, y: u32, c: u32) u16 {
    if (x < 8 and y < 8) return 1000;
    const level: f32 = @floatFromInt(100 + (x * 7 + y * 5) % 300);
    const light = [3]f32{ 1.375, 1, 0.69 };
    return @intFromFloat(@round(level * light[c]));
}

test "auto and the picker read the pixels of linear raw" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa, 64, 64, 3, warm);
    defer img.deinit(gpa);
    img.color = .grey;
    const picked = white_point.picked(img, .{ .x = 0, .y = 0, .width = 32, .height = 32 }).?;
    try testing.expectApproxEqAbs(1.375, picked[0], 5e-3);
    try testing.expectApproxEqAbs(0.69, picked[2], 5e-3);
    const auto = (try white_point.auto(gpa, img)).?;
    try testing.expectApproxEqAbs(1.375, auto[0], 0.05);
    try testing.expectApproxEqAbs(0.69, auto[2], 0.05);
}

test "refused: other numbers of values, an area outside, a white not above black" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa, 8, 8, 2, dim);
    defer img.deinit(gpa);
    try testing.expectError(error.NotMosaic, linear.picture(gpa, testing.io, img, img.crop, balance, null, false));
    try testing.expectError(error.NotMosaic, highlights.survey(gpa, testing.io, img, balance, .reconstruct));
    var ok = try imageOf(gpa, 8, 8, 3, dim);
    defer ok.deinit(gpa);
    try testing.expectError(error.OutOfBounds, linear.picture(gpa, testing.io, ok, .sized(9, 8), balance, null, false));
    ok.black.levels = try gpa.dupe(f32, &.{ 0, 1000, 0 });
    try testing.expectError(error.InvalidData, linear.picture(gpa, testing.io, ok, ok.crop, balance, null, false));
}

fn allocations(gpa: Allocator) !void {
    var img = try imageOf(gpa, 48, 48, 3, sun);
    defer img.deinit(gpa);
    const r = try highlights.survey(gpa, testing.io, img, balance, .reconstruct);
    var out = try linear.picture(gpa, testing.io, img, img.crop, balance, r, true);
    out.deinit(gpa);
}

test "failing allocations end cleanly" {
    try testing.checkAllAllocationFailures(testing.allocator, allocations, .{});
}
