const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const gpu = @import("bz_gpu");
const canvas = @import("bz_ui").canvas;
const Developer = @import("../Developer.zig");

/// A smooth mosaic of `width` × `height` with a bright corner (clipped) and a dark one, turned
/// a quarter clockwise, calibrated.
fn sensor(gpa: std.mem.Allocator, width: u32, height: u32) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, @as(usize, width) * height);
    errdefer gpa.free(pixels);
    for (0..height) |y| for (0..width) |x| {
        const fx = @as(f32, @floatFromInt(x)) / @as(f32, @floatFromInt(width));
        const fy = @as(f32, @floatFromInt(y)) / @as(f32, @floatFromInt(height));
        const v = 256 + (fx * fx * 1.6 + fy * 0.3) * 3839 * (1 + 0.1 * @as(f32, @floatFromInt((x + y) % 2)));
        pixels[y * width + x] = @intFromFloat(std.math.clamp(v, 0, 4095));
    };
    const levels = try gpa.dupe(f32, &.{256});
    errdefer gpa.free(levels);
    const dh = try gpa.alloc(f32, width);
    errdefer gpa.free(dh);
    @memset(dh, 0);
    const dv = try gpa.alloc(f32, height);
    @memset(dv, 0);
    return .{
        .width = width,
        .height = height,
        .pixels = pixels,
        .cfa = .bayer("RGGB"),
        .black = .{ .rows = 1, .columns = 1, .levels = levels, .delta_h = dh, .delta_v = dv },
        .white = .{ 4095, 4095, 4095, 4095 },
        .active_area = .sized(width, height),
        .crop = .sized(width, height),
        .orientation = .rotate_90_cw,
        .color = .{
            .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1.2, -0.1, -0.1, -0.2, 1.3, -0.1, 0, -0.2, 1.2 } }, null },
            .source = .file,
            .as_shot_neutral = .{ 0.55, 1, 0.7 },
        },
    };
}

fn openOrSkip() !gpu.Context {
    return gpu.Context.init(testing.allocator, .{ .validation = true }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return error.SkipZigTest,
        else => return e,
    };
}

const Shot = struct { words: []u32, shares: canvas.Shares, histogram: [3][256]u32 };

/// The preview and a zoomed part, developed by `d`; the words of the part.
fn shoot(d: *Developer, image: raw.SensorImage) !Shot {
    // Upright the picture is 120 × 200.
    var view: canvas.View = .{ .width = 120, .height = 200 };
    const preview = view.previewWanted(50, 80).?;
    try testing.expect(try d.reserve(50, 80));
    try testing.expect(!try d.reserve(40, 70));
    // Pushed up: AgX keeps all but the brightest under the near-white mark.
    const p = try d.develop(0, image, preview, .{ .ev = 4 });
    view.zoomTo(50, 80, 1, .{ 10, 10 });
    const want = view.wanted(50, 80).?;
    try testing.expect(want.width == 50 or want.width == 51);
    const s = try d.develop(1, image, want, .{ .ev = 0.5 });
    try testing.expect(s.stamp != p.stamp);
    try testing.expectEqual(d.slot_words, s.offset);
    // The spare slot is one neither lies in.
    try testing.expectEqual(2, d.spare(&.{ p, s }));
    try testing.expectEqual(0, d.spare(&.{ null, s }));
    try testing.expectEqual(1, d.spare(&.{ p, null, null, null }));
    // A develop larger than a slot is refused.
    try testing.expectError(error.OutOfBounds, d.develop(1, image, .{ .region = .{ .width = 120, .height = 200 }, .width = 120, .height = 200 }, .{}));
    const words = try testing.allocator.alloc(u32, want.width * want.height);
    errdefer testing.allocator.free(words);
    switch (d.photos().?) {
        .cpu => |w| @memcpy(words, w[s.offset..][0..words.len]),
        .gpu => |b| try d.device.?.context.download(b, s.offset * 4, std.mem.sliceAsBytes(words)),
    }
    const reading = try d.read(p);
    return .{ .words = words, .shares = reading.shares, .histogram = reading.histogram };
}

test "the CPU's photos: developed in their slots, clipping counted" {
    var image = try sensor(testing.allocator, 200, 120);
    defer image.deinit(testing.allocator);
    var d = try Developer.init(testing.allocator, testing.io, null);
    defer d.deinit();
    try testing.expectEqual(null, d.photos());
    const shot = try shoot(&d, image);
    defer testing.allocator.free(shot.words);
    try testing.expect(shot.shares.highlights > 0.01 and shot.shares.highlights < 0.9);
    try testing.expect(shot.shares.shadows < 0.5);
    // The histogram counts every pixel of the preview once per channel; the clipped corner
    // fills the top level.
    var total: [3]u64 = @splat(0);
    for (shot.histogram, 0..) |ch, i| for (ch) |c| {
        total[i] += c;
    };
    try testing.expect(total[0] > 0 and total[0] == total[1] and total[1] == total[2]);
    try testing.expect(shot.histogram[1][255] > 0);
}

test "the GPU's photos are the CPU's, within a step" {
    var ctx = try openOrSkip();
    defer ctx.deinit();
    var image = try sensor(testing.allocator, 200, 120);
    defer image.deinit(testing.allocator);
    var cpu = try Developer.init(testing.allocator, testing.io, null);
    defer cpu.deinit();
    const want = try shoot(&cpu, image);
    defer testing.allocator.free(want.words);
    var d = try Developer.init(testing.allocator, testing.io, &ctx);
    defer d.deinit();
    const got = try shoot(&d, image);
    defer testing.allocator.free(got.words);
    var worst: i32 = 0;
    for (got.words, want.words) |g, w| inline for (.{ 0, 8, 16 }) |s| {
        const a: i32 = @intCast((g >> s) & 0xff);
        const b: i32 = @intCast((w >> s) & 0xff);
        worst = @max(worst, @as(i32, @intCast(@abs(a - b))));
    };
    // The GPU's demosaic and colour differ from the CPU's by a little (`gpu` tests).
    try testing.expect(worst <= 2);
    try testing.expectApproxEqAbs(want.shares.highlights, got.shares.highlights, 0.01);
    try testing.expectApproxEqAbs(want.shares.shadows, got.shares.shadows, 0.01);
    try testing.expectEqual(@as(u32, 0), ctx.validationErrors());
}
