const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const gpu = @import("bz_gpu");
const canvas = @import("bz_ui").canvas;
const Developer = @import("../Developer.zig");
const Document = @import("../Document.zig");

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
    try testing.expectEqual(2, d.spare(&.{ p, s }, null));
    try testing.expectEqual(0, d.spare(&.{ null, s }, null));
    try testing.expectEqual(1, d.spare(&.{ p, null, null, null }, null));
    try testing.expectEqual(3, d.spare(&.{ p, s }, 2));
    try testing.expectEqual(2, d.spare(&.{ null, s }, 0));
    // A develop larger than a slot is refused.
    try testing.expectError(error.OutOfBounds, d.develop(1, image, .{ .region = .{ .width = 120, .height = 200 }, .width = 120, .height = 200 }, .{}));
    const words = try testing.allocator.alloc(u32, want.width * want.height);
    errdefer testing.allocator.free(words);
    switch (d.photos().?) {
        .cpu => |w| @memcpy(words, w[s.offset..][0..words.len]),
        .gpu => |b| try d.device.?.context.download(b, s.offset * 4, std.mem.sliceAsBytes(words)),
    }
    var reading = try d.read(p);
    defer reading.deinit(testing.allocator);
    // The preview is smaller than a thumbnail's side: its words, the marks left out.
    const thumb = reading.thumb.?;
    try testing.expectEqual(p.want.width, thumb.width);
    try testing.expectEqual(p.want.height, thumb.height);
    try testing.expect(std.meta.eql(p.want.region, thumb.region));
    const back = try testing.allocator.alloc(u32, thumb.words.len);
    defer testing.allocator.free(back);
    switch (d.photos().?) {
        .cpu => |w| @memcpy(back, w[p.offset..][0..back.len]),
        .gpu => |b| try d.device.?.context.download(b, p.offset * 4, std.mem.sliceAsBytes(back)),
    }
    for (thumb.words, back) |t, w| try testing.expectEqual(w & 0xffffff, t);
    // Shown in a slot of its own: the same words, a stamp no develop gives.
    const shown = try d.show(3, thumb);
    try testing.expectEqual(3 * d.slot_words, shown.offset);
    try testing.expect(shown.want.eql(p.want));
    try testing.expect(shown.stamp >= 1 << 63);
    switch (d.photos().?) {
        .cpu => |w| try testing.expectEqualSlices(u32, thumb.words, w[shown.offset..][0..thumb.words.len]),
        .gpu => |b| {
            try d.device.?.context.download(b, shown.offset * 4, std.mem.sliceAsBytes(back));
            try testing.expectEqualSlices(u32, thumb.words, back);
        },
    }
    return .{ .words = words, .shares = reading.shares, .histogram = reading.scopes.?.histogram };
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

test "a photo larger than the device takes is developed on the CPU into the device's slots" {
    var ctx = try openOrSkip();
    defer ctx.deinit();
    var image = try sensor(testing.allocator, 200, 120);
    defer image.deinit(testing.allocator);
    var cpu = try Developer.init(testing.allocator, testing.io, null);
    defer cpu.deinit();
    const want = try shoot(&cpu, image);
    defer testing.allocator.free(want.words);
    const want_range = try cpu.autoRange(image, .{});
    // As a High Res file on a device that dispatches too few workgroups.
    ctx.max_pixels = 1000;
    var d = try Developer.init(testing.allocator, testing.io, &ctx);
    defer d.deinit();
    const got = try shoot(&d, image);
    defer testing.allocator.free(got.words);
    try testing.expectEqualSlices(u32, want.words, got.words);
    try testing.expectEqual(want.shares, got.shares);
    try testing.expectEqual(want_range, try d.autoRange(image, .{}));
    // The bar's mark says so, for this photo alone.
    const whole: canvas.Want = .{ .region = .{ .width = 120, .height = 200 }, .width = 30, .height = 50 };
    try testing.expect((try d.develop(0, image, whole, .{})).cpu);
    ctx.max_pixels = kernels.gpu_max_pixels;
    try testing.expect(!(try d.develop(0, image, whole, .{})).cpu);
    try testing.expect((try cpu.develop(0, image, whole, .{})).cpu);
    try testing.expectEqual(@as(u32, 0), ctx.validationErrors());
}

test "a device's picture limit: its workgroups, never past the kernels' buffers" {
    try testing.expectEqual(@as(u32, 1 << 26), gpu.Context.maxPixels(1 << 20));
    try testing.expectEqual(kernels.gpu_max_pixels, gpu.Context.maxPixels(std.math.maxInt(u32)));
    try testing.expectEqual(kernels.gpu_max_pixels, gpu.Context.maxPixels(kernels.gpu_max_pixels / kernels.workgroup));
    // Every High Res mode fits: the OM-1's 10 368 × 7 776, the GH6's 11 552 × 8 672.
    try testing.expect(10368 * 7776 <= kernels.gpu_max_pixels);
    try testing.expect(11552 * 8672 <= kernels.gpu_max_pixels);
}

test "a thumbnail averages the preview down to its side" {
    const gpa = testing.allocator;
    // 1024 × 300 of two halves, with marks: 512 × 150, each pixel the mean of 2 × 2.
    const words = try gpa.alloc(u32, 1024 * 300);
    defer gpa.free(words);
    for (0..300) |y| for (0..1024) |x| {
        const left = x < 512;
        const odd: u32 = @intCast((x + y) % 2);
        words[y * 1024 + x] = (if (left) @as(u32, 0x102030) else 0xf0e0d0) + odd * 0x020202 | kernels.display.mark_highlight;
    };
    var t = try Developer.Thumb.of(gpa, words, 1024, 300, .{ .width = 2048, .height = 600 });
    defer t.deinit(gpa);
    try testing.expectEqual(512, t.width);
    try testing.expectEqual(150, t.height);
    try testing.expectEqual(0x112131, t.words[0]);
    try testing.expectEqual(0xf1e1d1, t.words[150 * 512 - 1]);
    try testing.expectEqual(2048, t.region.width);
    // Upright and narrow: the height is the side; never below a pixel.
    const tall = try gpa.alloc(u32, 3 * 2000);
    defer gpa.free(tall);
    @memset(tall, 0x808080);
    var n = try Developer.Thumb.of(gpa, tall, 3, 2000, .{});
    defer n.deinit(gpa);
    try testing.expectEqual(1, n.width);
    try testing.expectEqual(512, n.height);
    try testing.expectEqual(0x808080, n.words[100]);
    // Too large for a slot: refused.
    var d = try Developer.init(gpa, testing.io, null);
    defer d.deinit();
    _ = try d.reserve(10, 10);
    try testing.expectError(error.OutOfBounds, d.show(0, t));
}

test "a screen larger than the slots hold is developed smaller, never refused" {
    try testing.expect(@as(u64, Developer.max_slot_words) * Developer.slots <= kernels.gpu_max_pixels);
    // An 8K screen's preview, in what a slot holds: the same region, the shape kept.
    var c: canvas.Canvas = .{};
    c.view = .{ .width = 10368, .height = 7776 };
    c.viewport = .{ 7680, 4320 };
    c.max_pixels = Developer.max_slot_words;
    const big = c.view.previewWanted(7680, 4320).?;
    const p = c.previewWant().?;
    try testing.expect(@as(u64, p.width) * p.height <= Developer.max_slot_words);
    try testing.expectEqual(big.region, p.region);
    const ratio = @as(f64, @floatFromInt(big.width)) / @as(f64, @floatFromInt(big.height));
    const kept = @as(f64, @floatFromInt(p.width)) / @as(f64, @floatFromInt(p.height));
    try testing.expectApproxEqRel(ratio, kept, 0.01);
}

test "a mask's picker reads the marked area as that mask reads the picture" {
    const gpa = testing.allocator;
    var image = try sensor(gpa, 200, 120);
    defer image.deinit(gpa);
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(gpa, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    try doc.change("exposure:a.ev", "1");
    const sb = @import("../sidebar.zig");
    // Upright, the picture grows lighter downwards (the sensor's right turned a quarter).
    const top = (try sb.sampleArea(gpa, testing.io, image, &doc, "exposure:a", .{ 0.1, 0.05, 0.8, 0.1 })).?;
    const low = (try sb.sampleArea(gpa, testing.io, image, &doc, "exposure:a", .{ 0.1, 0.85, 0.8, 0.1 })).?;
    try testing.expect(top.lightness[1] < low.lightness[0]);
    // A point is read too; an exposure before the instance lightens what it reads.
    const point = (try sb.sampleArea(gpa, testing.io, image, &doc, "exposure:a", .{ 0.5, 0.5, 0, 0 })).?;
    try doc.change("exposure:a.ev", "0");
    try doc.change("exposure.ev", "2");
    const brighter = (try sb.sampleArea(gpa, testing.io, image, &doc, "exposure:a", .{ 0.5, 0.5, 0, 0 })).?;
    try testing.expect(brighter.lightness[0] > point.lightness[0] + 5);
    try testing.expectError(error.UnknownModule, sb.sampleArea(gpa, testing.io, image, &doc, "nonsense..", .{ 0.5, 0.5, 0, 0 }));
}
