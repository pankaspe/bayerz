//! The whole chain on the device against `kernels.develop` and `Raster.quantize` on the CPU.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const Context = @import("../Context.zig");
const Pipeline = @import("../Pipeline.zig");
const k = @import("kernels_test.zig");

/// A sensor that records something like a photograph: the structured mosaic of the demosaic
/// test as 12-bit samples above a black level, with a calibration (an identity colour matrix
/// under D65 and a neutral), a crop that starts on an odd site, and an orientation.
fn photoSensor(gpa: std.mem.Allocator, width: u32, height: u32, order: *const [4]u8, orientation: core.Orientation) !raw.SensorImage {
    var image = try k.testSensor(gpa, width, height, 77);
    errdefer image.deinit(gpa);
    var mosaic = try k.testMosaic(gpa, width, height, order, 99);
    defer mosaic.deinit(gpa);
    image.cfa = mosaic.cfa;
    for (image.pixels, mosaic.samples) |*p, v| {
        p.* = @intFromFloat(std.math.clamp(250 + v * 3800, 0, 4095));
    }
    image.orientation = orientation;
    image.color = .{
        .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1.2, -0.1, -0.1, -0.2, 1.3, -0.1, 0, -0.2, 1.2 } }, null },
        .source = .file,
        .as_shot_neutral = .{ 0.55, 1, 0.7 },
    };
    return image;
}

test "the whole chain: the device's picture and the CPU's agree" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c);
    defer pipeline.deinit();
    inline for (.{ "RGGB", "GBRG" }) |order| {
        var image = try photoSensor(testing.allocator, 203, 101, order, .normal);
        defer image.deinit(testing.allocator);
        var want = try kernels.develop.develop(testing.allocator, testing.io, image, .{ .ev = 0.5 });
        defer want.deinit(testing.allocator);
        var got = try pipeline.develop(testing.allocator, image, .{ .ev = 0.5 });
        defer got.deinit(testing.allocator);
        try testing.expectEqual(want.width, got.width);
        try testing.expectEqual(want.height, got.height);
        const worst = k.maxDifference(want.pixels, got.pixels);
        // Measured: 1.2e-6, a few ulps of f32 through the whole chain.
        try testing.expect(worst <= 1e-5);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "the whole chain to samples: turned upright, 8 and 16 bit, colour and grey" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c);
    defer pipeline.deinit();
    for ([_]core.Orientation{ .normal, .rotate_90_cw, .rotate_180, .transpose }) |orientation| {
        var image = try photoSensor(testing.allocator, 131, 77, "RGGB", orientation);
        defer image.deinit(testing.allocator);
        var developed = try kernels.develop.develop(testing.allocator, testing.io, image, .{});
        defer developed.deinit(testing.allocator);
        for ([_]codec.Raster.Depth{ .@"8", .@"16" }) |depth| {
            for ([_]codec.Raster.Channels{ .rgb, .grey }) |channels| {
                var want = try codec.Raster.quantize(testing.allocator, testing.io, developed, depth, channels, orientation);
                defer want.deinit(testing.allocator);
                var got = try pipeline.render(testing.allocator, image, .{}, depth, channels);
                defer got.deinit(testing.allocator);
                try testing.expectEqual(want.width, got.width);
                try testing.expectEqual(want.height, got.height);
                // Within two steps of 8 bit (the chain's own differences, then the rounding), a
                // few steps of 16 bit; and almost always the same.
                var far: usize = 0;
                var total: usize = 0;
                const limit: i32 = if (depth == .@"8") 1 else 16;
                switch (want.samples) {
                    .@"8" => |w| for (w, got.samples.@"8") |a, b| {
                        total += 1;
                        far += @intFromBool(@abs(@as(i32, a) - b) > limit);
                    },
                    .@"16" => |w| for (w, got.samples.@"16") |a, b| {
                        total += 1;
                        far += @intFromBool(@abs(@as(i32, a) - b) > limit);
                    },
                }
                try testing.expectEqual(@as(usize, 0), far);
            }
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "a file that cannot be developed is refused before the device is touched" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 66, 40, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    var no_matrix = image;
    no_matrix.color = .{};
    try testing.expectError(error.NoCalibration, pipeline.develop(testing.allocator, no_matrix, .{}));
    var linear = image;
    linear.cfa = null;
    try testing.expectError(error.NotMosaic, pipeline.develop(testing.allocator, linear, .{}));
    var odd = image;
    odd.cfa = .bayer("RGBG");
    try testing.expectError(error.NotBayer, pipeline.develop(testing.allocator, odd, .{}));
}

test "a picture over the kernels' limit is refused before anything is made on the device" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c);
    defer pipeline.deinit();
    // A crop of 2^26 + 1 pixels: the sensor's samples are not even needed to say no.
    var image = try photoSensor(testing.allocator, 66, 40, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    image.crop = .{ .x = 0, .y = 0, .width = 8200, .height = 8200 };
    try testing.expect(image.crop.area() > kernels.gpu_max_pixels);
    const reserved = c.memory.reserved;
    try testing.expectError(error.TooLarge, pipeline.develop(testing.allocator, image, .{}));
    try testing.expectError(error.TooLarge, pipeline.render(testing.allocator, image, .{}, .@"8", .rgb));
    try testing.expectEqual(reserved, c.memory.reserved);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}
