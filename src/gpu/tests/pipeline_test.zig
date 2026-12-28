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
    var mosaic = try k.testMosaic(gpa, width, height, order, 99);
    defer mosaic.deinit(gpa);
    return photoOf(gpa, mosaic, orientation);
}

/// `mosaic` as `photoSensor`'s sensor records it.
fn photoOf(gpa: std.mem.Allocator, mosaic: kernels.Mosaic, orientation: core.Orientation) !raw.SensorImage {
    const width = mosaic.width;
    const height = mosaic.height;
    var image = try k.testSensor(gpa, width, height, 77);
    errdefer image.deinit(gpa);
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
    var pipeline = try Pipeline.init(&c, testing.io);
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

test "X-Trans: the device's picture and the CPU's agree, whole, a part, at half size and smaller" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    for ([_]raw.SensorImage.Cfa{ .xtrans, raw.SensorImage.Cfa.xtrans.shifted(5, 4) }) |cfa| {
        var mosaic = try k.testMosaicOf(testing.allocator, 263, 181, cfa, 99);
        defer mosaic.deinit(testing.allocator);
        // Clipped lights and hot sites too.
        for (0..30) |n| mosaic.samples[(n * 7919) % mosaic.samples.len] = 1.2;
        for (60..80) |y| @memset(mosaic.samples[y * 263 + 90 ..][0..30], 1.1);
        var image = try photoOf(testing.allocator, mosaic, .normal);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        const options: kernels.develop.Options = .{ .denoise = .{} };
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 37, .y = 41, .width = 101, .height = 90 } },
            .{ .width = crop.width / 2, .height = crop.height / 2 },
            .{ .width = crop.width / 3, .height = crop.height / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expectEqual(want.width, got.width);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-4);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "linear raw and a monochrome sensor: the device's picture and the CPU's agree, whole, a part, at half size and smaller" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const w = 263;
    const h = 181;
    for ([_]u8{ 3, 1 }) |channels| {
        var image = try photoSensor(testing.allocator, w, h, "RGGB", .rotate_90_cw);
        defer image.deinit(testing.allocator);
        const pixels = try testing.allocator.alloc(u16, @as(usize, w * h) * channels);
        for (pixels, 0..) |*p, i| p.* = image.pixels[(i * 31 / channels) % image.pixels.len];
        // Lights clipped in one colour, in all.
        for (60..80) |y| @memset(pixels[(y * w + 90) * channels ..][0 .. 30 * @as(usize, channels)], 4095);
        for (0..60) |n| pixels[(n * 7919) % pixels.len] = 4095;
        testing.allocator.free(image.pixels);
        image.pixels = pixels;
        image.cfa = null;
        image.channels = channels;
        // A level per colour and place, and per row and column.
        const levels = try testing.allocator.alloc(f32, 4 * @as(usize, channels));
        for (levels, 0..) |*l, i| l.* = 240 + @as(f32, @floatFromInt(i));
        testing.allocator.free(image.black.levels);
        image.black.levels = levels;
        image.black.rows = 2;
        image.black.columns = 2;
        if (channels == 1) image.color = .grey;
        const crop = image.crop;
        const spots = [_]kernels.retouch.Spot{.{ .shape = .{ .circle = .{ .centre = .{ 0.4, 0.4 }, .radius = 0.05 } }, .source = .{ 0.2, 0.1 }, .feather = 0.02 }};
        for ([_]kernels.develop.Options{ .{ .denoise = .{}, .retouch = &spots }, .{ .highlights = .clip, .false_colour = .high }, .{ .highlights = null, .false_colour = .off, .fringe = .off } }) |options| {
            for ([_]Pipeline.View{
                .{},
                .{ .area = .{ .x = 37, .y = 41, .width = 101, .height = 90 } },
                .{ .width = crop.width / 2, .height = crop.height / 2 },
                .{ .width = crop.width / 3, .height = crop.height / 3 },
            }) |view| {
                var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
                defer want.deinit(testing.allocator);
                var got = try pipeline.developView(testing.allocator, image, view, options);
                defer got.deinit(testing.allocator);
                try testing.expectEqual(want.width, got.width);
                try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-4);
            }
        }
        try testing.expectError(error.NotMosaic, pipeline.developUpTo(testing.allocator, image, .{}, .normalize));
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "AgX's look: the device's picture and the CPU's agree, and the kept base serves both" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 203, 101, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    var plain = try pipeline.develop(testing.allocator, image, .{});
    defer plain.deinit(testing.allocator);
    const options: kernels.develop.Options = .{ .look = .{ .contrast = 1.5, .pivot = 0.5, .saturation = 0.3 } };
    var want = try kernels.develop.develop(testing.allocator, testing.io, image, options);
    defer want.deinit(testing.allocator);
    var got = try pipeline.develop(testing.allocator, image, options);
    defer got.deinit(testing.allocator);
    try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 2 * kernels.agx.max_look_error);
    try testing.expect(k.maxDifference(plain.pixels, got.pixels) > 0.02);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "clipped lights: the device and the CPU agree on both methods, and the kept base follows the method" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 203, 101, "GRBG", .normal);
    defer image.deinit(testing.allocator);
    for ([_][3]u32{ .{ 30, 30, 9 }, .{ 120, 60, 20 }, .{ 180, 20, 5 } }) |l| {
        for (l[1] - l[2]..l[1] + l[2]) |y| for (l[0] - l[2]..l[0] + l[2]) |x| {
            image.pixels[y * image.width + x] = @intFromFloat(image.white[0]);
        };
    }
    var previous: ?core.Image = null;
    defer if (previous) |*p| p.deinit(testing.allocator);
    for ([_]kernels.highlights.Method{ .reconstruct, .clip }) |method| {
        const options: Pipeline.Options = .{ .highlights = method };
        var want = try kernels.develop.develop(testing.allocator, testing.io, image, options);
        defer want.deinit(testing.allocator);
        var got = try pipeline.develop(testing.allocator, image, options);
        errdefer got.deinit(testing.allocator);
        // Measured: 1.1e-6.
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-5);
        if (previous) |p| try testing.expect(k.maxDifference(p.pixels, got.pixels) > 0.01);
        if (previous) |*p| p.deinit(testing.allocator);
        previous = got;
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "the whole chain to samples: turned upright, 8 and 16 bit, colour and grey" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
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
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 66, 40, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    var no_matrix = image;
    no_matrix.color = .{};
    try testing.expectError(error.NoCalibration, pipeline.develop(testing.allocator, no_matrix, .{}));
    var two = image;
    two.cfa = null;
    two.channels = 2;
    two.width /= 2;
    two.active_area = .sized(33, 40);
    two.crop = .sized(33, 40);
    try testing.expectError(error.NotMosaic, pipeline.develop(testing.allocator, two, .{}));
    var odd = image;
    odd.cfa = .bayer("RGBG");
    try testing.expectError(error.NotBayer, pipeline.develop(testing.allocator, odd, .{}));
}

test "a picture over the kernels' limit is refused before anything is made on the device" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    // A crop over 2^27 pixels: the sensor's samples are not even needed to say no.
    var image = try photoSensor(testing.allocator, 66, 40, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    image.crop = .{ .x = 0, .y = 0, .width = 11600, .height = 11600 };
    try testing.expect(image.crop.area() > kernels.gpu_max_pixels);
    const reserved = c.memory.reserved;
    try testing.expectError(error.TooLarge, pipeline.develop(testing.allocator, image, .{}));
    try testing.expectError(error.TooLarge, pipeline.render(testing.allocator, image, .{}, .@"8", .rgb));
    try testing.expectEqual(reserved, c.memory.reserved);
    // Under it, but over what this device dispatches.
    image.crop = .sized(66, 40);
    c.max_pixels = 66 * 40 - 1;
    try testing.expectError(error.TooLarge, pipeline.develop(testing.allocator, image, .{}));
    try testing.expectEqual(reserved, c.memory.reserved);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "a view: a part and a smaller picture, as the CPU makes them" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 203, 101, "GBRG", .normal);
    defer image.deinit(testing.allocator);
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
        .{ .area = .{ .x = 0, .y = 0, .width = 70, .height = 40 }, .width = 50, .height = 30 },
        .{ .width = crop.width / 3, .height = crop.height / 3 },
    }) |view| {
        var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .ev = 0.3 });
        defer want.deinit(testing.allocator);
        var got = try pipeline.developView(testing.allocator, image, view, .{ .ev = 0.3 });
        defer got.deinit(testing.allocator);
        try testing.expectEqual(want.width, got.width);
        try testing.expectEqual(want.height, got.height);
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-5);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "the base is kept: another exposure of the same view reuses it, another view does not" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 120, 80, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    var a = try pipeline.develop(testing.allocator, image, .{});
    defer a.deinit(testing.allocator);
    const kept = pipeline.newest().?.buffer.handle;
    var b = try pipeline.develop(testing.allocator, image, .{ .ev = 1 });
    defer b.deinit(testing.allocator);
    try testing.expectEqual(kept, pipeline.newest().?.buffer.handle);
    // The second picture is what a fresh pipeline makes.
    var fresh = try Pipeline.init(&c, testing.io);
    defer fresh.deinit();
    var want = try fresh.develop(testing.allocator, image, .{ .ev = 1 });
    defer want.deinit(testing.allocator);
    try testing.expectEqualSlices(core.Pixel, want.pixels, b.pixels);
    // And the first was left as it was: developing it again gives it again.
    var again = try pipeline.develop(testing.allocator, image, .{});
    defer again.deinit(testing.allocator);
    try testing.expectEqualSlices(core.Pixel, a.pixels, again.pixels);

    var small = try pipeline.developView(testing.allocator, image, .{ .width = 30, .height = 20 }, .{});
    defer small.deinit(testing.allocator);
    try testing.expect(pipeline.newest().?.view.half);
    pipeline.forget();
    try testing.expectEqual(null, pipeline.newest());
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "display: the screen's words of a view, as the CPU makes them from the same picture; two bases kept" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    pipeline.keep = 2;
    var image = try photoSensor(testing.allocator, 160, 96, "RGGB", .rotate_90_cw);
    defer image.deinit(testing.allocator);
    const Buffer = @import("../Buffer.zig");
    var out = try Buffer.init(&c, 4 * 4096, .{ .storage_buffer = true }, .device);
    defer out.deinit(&c);
    const views = [_]kernels.develop.View{
        .{ .width = 60, .height = 36 }, // half or less: superpixels
        .{ .area = .{ .x = 20, .y = 10, .width = 50, .height = 40 } }, // a part at full size
    };
    var bases: [2]u64 = undefined;
    for (views, 0..) |view, n| {
        const options: kernels.develop.Options = .{ .ev = 0.8 };
        const offset: u32 = 7;
        const shown = try pipeline.display(testing.allocator, image, view, options, out, offset);
        bases[n] = @backingInt(pipeline.newest().?.buffer.handle);
        var picture = try pipeline.developView(testing.allocator, image, view, options);
        defer picture.deinit(testing.allocator);
        // Upright: the sensor's width becomes the height.
        try testing.expectEqual(picture.width, shown.height);
        try testing.expectEqual(picture.height, shown.width);
        const count = shown.width * shown.height;
        const got = try testing.allocator.alloc(u32, count);
        defer testing.allocator.free(got);
        try c.download(out, offset * 4, std.mem.sliceAsBytes(got));
        const want = try testing.allocator.alloc(u32, count + offset);
        defer testing.allocator.free(want);
        try kernels.display.into(testing.io, picture, .init(picture.width, picture.height, image.orientation, offset), want);
        var marks_apart: u32 = 0;
        for (got, want[offset..]) |g, w| {
            // The device may fuse a multiply and an add: one step, on a rounding boundary.
            inline for (.{ 0, 8, 16 }) |shift| {
                const a: i32 = @intCast((g >> shift) & 0xff);
                const b: i32 = @intCast((w >> shift) & 0xff);
                try testing.expect(@abs(a - b) <= 1);
            }
            try testing.expectEqual(@as(u32, 0xfc), (g >> 24) & 0xfc);
            marks_apart += @intFromBool((g ^ w) & kernels.display.marks != 0);
        }
        try testing.expect(marks_apart * 100 <= count);
    }
    // Both bases are kept: the first view again makes no new one, and puts it first.
    _ = try pipeline.display(testing.allocator, image, views[0], .{}, out, 0);
    try testing.expectEqual(bases[0], @backingInt(pipeline.newest().?.buffer.handle));
    try testing.expectEqual(bases[1], @backingInt(pipeline.bases[1].?.buffer.handle));
    // A third view drops the oldest.
    _ = try pipeline.display(testing.allocator, image, .{ .width = 40, .height = 24 }, .{}, out, 0);
    try testing.expectEqual(bases[0], @backingInt(pipeline.bases[1].?.buffer.handle));
    // No room for it: refused.
    try testing.expectError(error.TooLarge, pipeline.display(testing.allocator, image, .{}, .{}, out, 0));
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "masks: every channel, named masks, every refinement, at full size and in views" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 203, 101, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    // The masks read the picture with it.
    image.color.baseline_exposure = 0.3;
    const m = kernels.mask;
    // Soft edges everywhere: a pixel a hair from a hard edge may fall either side on two devices.
    const bright: m.Part = .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } };
    const named = [_]m.Mask{
        .{ .parts = &.{bright}, .refine = .{ .blur = 2.5 } },
        .{ .parts = &.{} },
        .{ .parts = &.{ .{ .op = .intersect, .source = .{ .range = .{ .channel = .red, .points = .{ 20, 40, 60, 80 }, .invert = true } } }, .{ .op = .subtract, .source = .{ .range = .{ .channel = .chroma, .points = .{ 10, 30, 100, 100 } } } } }, .refine = .{ .contrast = 0.4 } },
    };
    const stages = [_]kernels.develop.Stage{
        .{ .exposure = .{ .ev = -1, .opacity = 0.8, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .plane = 0 } },
            .{ .op = .intersect, .source = .{ .range = .{ .channel = .hue, .points = .{ 300, 340, 400, 440 } } } },
            .{ .op = .add, .source = .{ .range = .{ .channel = .green, .points = .{ 0, 10, 30, 50 } } } },
        }, .refine = .{ .feather = 3, .contrast = -0.3 } } } },
        .{ .exposure = .{ .ev = 0.7, .opacity = 0.5 } },
        .{ .exposure = .{ .ev = 1.5, .mask = .{ .parts = &.{ .{ .op = .add, .source = .{ .plane = 2 } }, .{ .op = .add, .source = .{ .plane = 1 } }, .{ .op = .intersect, .source = .{ .range = .{ .channel = .blue, .points = .{ 30, 45, 60, 75 } } } } }, .refine = .{ .feather = 6, .blur = 1.5 } } } },
        .{ .exposure = .{ .ev = 0.2, .mask = .{ .parts = &.{} } } },
    };
    const options: kernels.develop.Options = .{ .ev = 0.4, .named = &named, .stages = &stages };
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
        .{ .width = crop.width / 3, .height = crop.height / 3 },
    }) |view| {
        var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
        defer want.deinit(testing.allocator);
        var got = try pipeline.developView(testing.allocator, image, view, options);
        defer got.deinit(testing.allocator);
        // Measured: 2.4e-6 at most.
        // Measured: 1.5e-4 (an 8-bit step is 3.9e-3). Ranges steep enough turn a few ulps of
        // input into more; the stages without a hue range agree to 3e-6.
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
        // And the masks did something: not the picture without them.
        var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .ev = 0.4 });
        defer plain.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.05);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "drawn masks: gradients and ellipses agree with the CPU, in every view and orientation" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const m = kernels.mask;
    const named = [_]m.Mask{
        .{ .parts = &.{.{ .op = .add, .source = .{ .shape = .{ .gradient = .{ .from = .{ 0.1, 0.9 }, .to = .{ 0.3, 0.2 } } } } }} },
    };
    const stages = [_]kernels.develop.Stage{
        .{ .exposure = .{ .ev = -1.2, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .plane = 0 } },
            .{ .op = .subtract, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.6, 0.4 }, .radii = .{ 0.25, 0.1 }, .angle = -35, .feather = 0.5 } } } },
        } } } },
        .{ .exposure = .{ .ev = 1.3, .opacity = 0.7, .mask = .{ .parts = &.{
            .{ .op = .intersect, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.3, 0.7 }, .radii = .{ 0.15, 0.15 }, .feather = 0.8 } } } },
        }, .refine = .{ .blur = 1.5 } } } },
    };
    const options: kernels.develop.Options = .{ .named = &named, .stages = &stages };
    for ([_]core.Orientation{ .normal, .rotate_90_cw, .transverse }) |o| {
        var image = try photoSensor(testing.allocator, 203, 101, "RGGB", o);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
            .{ .width = crop.width / 3, .height = crop.height / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
            var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
            defer plain.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.05);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "drawn masks: paths agree with the CPU, in a named mask and stages, every view and orientation" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const m = kernels.mask;
    const kk: f32 = 0.5523 * 0.25;
    const round = [_]m.PathNode{
        .{ .at = .{ 0.75, 0.5 }, .in = .{ 0, -kk }, .out = .{ 0, kk } },
        .{ .at = .{ 0.5, 0.75 }, .in = .{ kk, 0 }, .out = .{ -kk, 0 } },
        .{ .at = .{ 0.25, 0.5 } },
        .{ .at = .{ 0.5, 0.25 }, .in = .{ -kk, 0 }, .out = .{ kk, 0 } },
    };
    var round_segs: [256]core.Pixel = undefined;
    const rs = round_segs[0..m.flatLen(&round)];
    m.flatten(&round, rs);
    const eight = [_]m.PathNode{ .{ .at = .{ 0.1, 0.1 } }, .{ .at = .{ 0.9, 0.9 } }, .{ .at = .{ 0.9, 0.1 } }, .{ .at = .{ 0.1, 0.9 } } };
    var eight_segs: [4]core.Pixel = undefined;
    m.flatten(&eight, &eight_segs);
    const named = [_]m.Mask{
        .{ .parts = &.{.{ .op = .add, .source = .{ .shape = .{ .path = .{ .segments = rs, .feather = 0.05 } } } }} },
    };
    const stages = [_]kernels.develop.Stage{
        .{ .exposure = .{ .ev = -1.2, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .plane = 0 } },
            .{ .op = .subtract, .source = .{ .shape = .{ .path = .{ .segments = &eight_segs, .feather = 0 } } } },
        } } } },
        .{ .exposure = .{ .ev = 1.3, .opacity = 0.7, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .path = .{ .segments = &eight_segs, .feather = 0.1 } } } },
            .{ .op = .intersect, .source = .{ .shape = .{ .path = .{ .segments = rs, .feather = 0.02 } } } },
        }, .refine = .{ .blur = 1.5 } } } },
    };
    const options: kernels.develop.Options = .{ .named = &named, .stages = &stages };
    for ([_]core.Orientation{ .normal, .rotate_90_cw, .transverse }) |o| {
        var image = try photoSensor(testing.allocator, 203, 101, "RGGB", o);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
            .{ .width = crop.width / 3, .height = crop.height / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
            var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
            defer plain.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.05);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "white balance: presets, auto and masked instances agree with the CPU, in views" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const stages = [_]kernels.develop.Stage{
        .{ .white_balance = .{ .white = .{ .preset = .tungsten }, .opacity = 0.8, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.4, 0.5 }, .radii = .{ 0.3, 0.2 }, .feather = 0.6 } } } },
            .{ .op = .intersect, .source = .{ .range = .{ .channel = .luminance, .points = .{ 20, 40, 100, 100 } } } },
        } } } },
        .{ .white_balance = .{ .white = .{ .custom = .{ .kelvin = 8000, .tint = -20 } }, .adaptation = 0.6, .opacity = 0.5 } },
        .{ .exposure = .{ .ev = 0.7, .mask = .{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .blue, .points = .{ 0, 10, 50, 70 } } } }} } } },
    };
    for ([_]kernels.develop.Options{
        .{ .white = .{ .preset = .shade } },
        .{ .white = .auto, .adaptation = 0.7, .ev = 0.3 },
        .{ .white = .{ .custom = .{ .kelvin = 3100, .tint = 15 } }, .ev = -0.4, .stages = &stages },
    }) |options| {
        var image = try photoSensor(testing.allocator, 203, 101, "GBRG", .rotate_90_cw);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
            .{ .width = crop.width / 3, .height = crop.height / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
            var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
            defer plain.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.02);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "colour equalizers: masked and not, two in a row, the device agrees with the CPU, in views, shown" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const eq = kernels.colour_equalizer;
    var wide: eq.Settings = .{};
    for (0..eq.nodes) |n| wide.curves[1][n] = .{ .at = @floatFromInt(n * 60), .value = 0.6, .width = 120 };
    wide.curves[0][0] = .{ .at = 30, .value = 40, .width = 160 };
    var dark: eq.Settings = .{};
    dark.curves[2][0] = .{ .at = 250, .value = -1.5, .width = 180 };
    dark.curves[2][1] = .{ .at = 100, .value = 1, .width = 180 };
    const stages = [_]kernels.develop.Stage{
        .{ .colour_equalizer = .{ .settings = wide } },
        .{ .colour_equalizer = .{ .settings = .{} } },
        .{ .colour_equalizer = .{ .settings = dark, .opacity = 0.7, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.3, 0.25 }, .feather = 0.6 } } } },
        } } } },
    };
    for ([_]kernels.develop.Options{
        .{ .stages = &stages },
        .{ .stages = &stages, .show_mask = true },
    }) |options| {
        var image = try photoSensor(testing.allocator, 203, 101, "GBRG", .rotate_90_cw);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
            .{ .width = crop.width / 3, .height = crop.height / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
            var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
            defer plain.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.02);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "colour gradings: masked and not, after an equalizer, the device agrees with the CPU, in views, shown" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const cg = kernels.colour_grading;
    var teal: cg.Settings = .{ .vibrance = 0.4 };
    teal.zones[0] = .{ .hue = 215, .strength = 0.6, .saturation = 0.2 };
    teal.zones[1] = .{ .hue = 40, .strength = 0.2, .stops = -0.3 };
    teal.zones[2] = .{ .hue = 60, .strength = 0.5, .saturation = -0.4, .stops = 0.5 };
    var bleach: cg.Settings = .{ .shadows_end = 20, .highlights_start = 80, .softness = 5 };
    bleach.zones[1] = .{ .saturation = -0.8 };
    var eq: kernels.colour_equalizer.Settings = .{};
    eq.curves[1][0] = .{ .at = 250, .value = 0.5, .width = 120 };
    const stages = [_]kernels.develop.Stage{
        .{ .colour_equalizer = .{ .settings = eq } },
        .{ .colour_grading = .{ .settings = teal } },
        .{ .colour_grading = .{ .settings = .{} } },
        .{ .colour_grading = .{ .settings = bleach, .opacity = 0.7, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.3, 0.25 }, .feather = 0.6 } } } },
        } } } },
    };
    for ([_]kernels.develop.Options{
        .{ .stages = &stages },
        .{ .stages = &stages, .show_mask = true },
    }) |options| {
        var image = try photoSensor(testing.allocator, 203, 101, "GBRG", .rotate_90_cw);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
            .{ .width = crop.width / 3, .height = crop.height / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
            var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
            defer plain.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.02);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "black and white: mixes and finishes, masked, grain, after a grading; the device agrees with the CPU, in views, shown" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const bw = kernels.black_white;
    var mix: bw.Mix = .{ .weights = bw.filter_weights[@backingInt(bw.Filter.red)] };
    mix.colours[@backingInt(bw.Colour.blue)] = -1.2;
    mix.colours[@backingInt(bw.Colour.green)] = 0.8;
    const colourful: kernels.mask.Mask = .{ .parts = &.{
        .{ .op = .add, .source = .{ .range = .{ .channel = .chroma, .points = .{ 2, 6, 101, 101 } } } },
    } };
    var cg: kernels.colour_grading.Settings = .{};
    cg.zones[0] = .{ .hue = 50, .strength = 0.4 };
    const stages = [_]kernels.develop.Stage{
        .{ .black_white = .{ .mix = mix } },
        .{ .black_white = .{ .mix = .{}, .mask = colourful, .opacity = 0.8 } },
        .{ .colour_grading = .{ .settings = cg } },
    };
    const post = [_]kernels.develop.Post{
        .{ .finish = .{ .contrast = 0.5, .fade = 0.3, .grain = 0.6, .grain_size = 1.3, .toning = .sepia, .toning_strength = 0.8 } },
        .{ .finish = .{ .contrast = -0.4, .grain = 1 }, .mask = colourful, .opacity = 0.8, .stage = 1 },
        .{ .settings = .{ .amount = 1, .radius = 0.8 } },
    };
    for ([_]kernels.develop.Options{
        .{ .stages = &stages, .post = &post },
        .{ .stages = stages[0..2], .show_mask = true },
    }) |options| {
        var image = try photoSensor(testing.allocator, 203, 101, "GBRG", .rotate_90_cw);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
            .{ .width = crop.width / 3, .height = crop.height / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 2e-3);
            var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
            defer plain.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.02);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "local contrast: the device agrees with the CPU, whole, a part, smaller, masked" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const stages = [_]kernels.develop.Stage{
        .{ .local_contrast = .{ .settings = .{ .fine = 0.8, .medium = 0.6, .coarse = 0.5, .shadows = 0.6 } } },
        .{ .local_contrast = .{ .settings = .{ .fine = -0.7, .medium = 0, .coarse = 0, .threshold = 0.6 }, .opacity = 0.7, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.3, 0.25 }, .feather = 0.6 } } } },
        } } } },
    };
    var image = try photoSensor(testing.allocator, 203, 101, "GBRG", .rotate_90_cw);
    defer image.deinit(testing.allocator);
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
        .{ .width = crop.width / 3, .height = crop.height / 3 },
    }) |view| {
        const options: kernels.develop.Options = .{ .stages = &stages };
        var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
        defer want.deinit(testing.allocator);
        var got = try pipeline.developView(testing.allocator, image, view, options);
        defer got.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
        var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
        defer plain.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.01);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "graduated density: the device agrees with the CPU, whole, a part, smaller, masked" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const stages = [_]kernels.develop.Stage{
        .{ .graduated = .{ .settings = .{ .density = -2.5, .angle = 20, .centre = .{ 0.45, 0.4 }, .band = 0.3 } } },
        .{ .graduated = .{ .settings = .{ .density = 1.2, .angle = -150, .centre = .{ 0.6, 0.7 }, .band = 0.05 }, .opacity = 0.7, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.3, 0.25 }, .feather = 0.6 } } } },
        } } } },
    };
    var image = try photoSensor(testing.allocator, 203, 101, "GBRG", .rotate_90_cw);
    defer image.deinit(testing.allocator);
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
        .{ .width = crop.width / 3, .height = crop.height / 3 },
    }) |view| {
        const options: kernels.develop.Options = .{ .stages = &stages };
        var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
        defer want.deinit(testing.allocator);
        var got = try pipeline.developView(testing.allocator, image, view, options);
        defer got.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
        var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
        defer plain.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.01);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "vignette: the device agrees with the CPU, whole, a part, smaller, masked" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const stages = [_]kernels.develop.Stage{
        .{ .vignette = .{ .settings = .{ .amount = -2.5, .centre = .{ 0.45, 0.55 }, .inner = 0.3, .outer = 1.1 } } },
        .{ .vignette = .{ .settings = .{ .amount = 1.2, .centre = .{ 0.6, 0.4 }, .round = 0.7, .inner = 0.5, .outer = 0.7 }, .opacity = 0.7, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.3, 0.25 }, .feather = 0.6 } } } },
        } } } },
        .{ .vignette = .{ .settings = .{ .amount = -0.8, .power = 6, .inner = 0.6, .outer = 0.9 } } },
    };
    var image = try photoSensor(testing.allocator, 203, 101, "GBRG", .rotate_90_cw);
    defer image.deinit(testing.allocator);
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
        .{ .width = crop.width / 3, .height = crop.height / 3 },
    }) |view| {
        const options: kernels.develop.Options = .{ .stages = &stages };
        var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
        defer want.deinit(testing.allocator);
        var got = try pipeline.developView(testing.allocator, image, view, options);
        defer got.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
        var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
        defer plain.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.01);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "a mask shown over the picture: the device agrees with the CPU, masked or not" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const masked = [_]kernels.develop.Stage{
        .{ .exposure = .{ .ev = 0.5, .mask = .{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 20, 40, 70, 90 } } } }} }, .opacity = 0.7 } },
    };
    const whole = [_]kernels.develop.Stage{.{ .white_balance = .{ .white = .{ .preset = .tungsten }, .opacity = 0.5 } }};
    for ([_]kernels.develop.Options{
        .{ .stages = &masked, .show_mask = true },
        .{ .stages = &whole, .show_mask = true },
    }) |options| {
        var image = try photoSensor(testing.allocator, 203, 101, "RGGB", .normal);
        defer image.deinit(testing.allocator);
        for ([_]Pipeline.View{ .{}, .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } } }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
            var hidden = options;
            hidden.show_mask = false;
            var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, hidden);
            defer plain.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, plain.pixels) > 0.05);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "capture sharpening: masked and not, the device agrees with the CPU, in views" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const stages = [_]kernels.develop.Stage{
        .{ .sharpen = .{ .settings = .{ .amount = 1.5, .radius = 0.9, .threshold = 0.5 }, .opacity = 0.9, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 10, 30, 100, 100 } } } },
        } } } },
        .{ .white_balance = .{ .white = .{ .preset = .tungsten }, .opacity = 0.5 } },
    };
    const plain = [_]kernels.develop.Stage{.{ .sharpen = .{ .settings = .{ .amount = 2, .threshold = 0 } } }};
    for ([_]kernels.develop.Options{
        .{ .ev = 0.4, .stages = &plain },
        .{ .ev = -0.3, .stages = &stages },
    }) |options| {
        var image = try photoSensor(testing.allocator, 203, 101, "RGGB", .rotate_180);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
            .{ .width = crop.width * 2 / 3, .height = crop.height * 2 / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
            var unsharpened = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .ev = options.ev, .stages = options.stages[1..] });
            defer unsharpened.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, unsharpened.pixels) > 0.01);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "capture sharpening's mask shown on a view too small to sharpen: the device agrees with the CPU" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const stages = [_]kernels.develop.Stage{.{ .sharpen = .{ .settings = .{ .amount = 1.5, .radius = 0.8 }, .mask = .{ .parts = &.{
        .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 10, 30, 100, 100 } } } },
    } } } }};
    const options: kernels.develop.Options = .{ .stages = &stages, .show_mask = true };
    var image = try photoSensor(testing.allocator, 203, 101, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    // A whole-size develop first leaves the device memory written, as a zoom out does.
    var whole = try pipeline.developView(testing.allocator, image, .{}, options);
    whole.deinit(testing.allocator);
    const crop = image.crop;
    const view: Pipeline.View = .{ .width = crop.width / 4, .height = crop.height / 4 };
    try testing.expect(kernels.sharpen.Push.init(stages[0].sharpen.settings, view.width, view.height, 0.25, 1, 1, true) == null);
    var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
    defer want.deinit(testing.allocator);
    var got = try pipeline.developView(testing.allocator, image, view, options);
    defer got.deinit(testing.allocator);
    try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 5e-4);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "sharpening after AgX and for the output: the device agrees with the CPU, masked, in views, shown" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const bright: kernels.mask.Mask = .{ .parts = &.{
        .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 10, 30, 100, 100 } } } },
    } };
    const post = [_]kernels.develop.Post{
        .{ .settings = .{ .amount = 2, .radius = 1.2, .edges = 0.2, .halo_light = 0.3 } },
        .{ .settings = .{ .amount = 1, .radius = 0.8, .medium = 0.5, .coarse = 0.5, .threshold = 0 }, .mask = bright, .opacity = 0.8 },
    };
    const wb = [_]kernels.develop.Stage{.{ .white_balance = .{ .white = .{ .preset = .tungsten }, .opacity = 0.5, .mask = bright } }};
    for ([_]kernels.develop.Options{
        .{ .ev = 0.3, .post = &post },
        .{ .ev = -0.2, .stages = &wb, .post = &post, .output = .{ .amount = 1.5, .radius = 0.6 } },
        .{ .post = &post, .show_mask = true },
    }) |options| {
        var image = try photoSensor(testing.allocator, 203, 101, "RGGB", .rotate_90_cw);
        defer image.deinit(testing.allocator);
        const crop = image.crop;
        for ([_]Pipeline.View{
            .{},
            .{ .area = .{ .x = 40, .y = 20, .width = 60, .height = 33 } },
            .{ .width = crop.width * 2 / 3, .height = crop.height * 2 / 3 },
        }) |view| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, options);
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
            if (options.show_mask) continue;
            var unsharpened = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .ev = options.ev, .stages = options.stages });
            defer unsharpened.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, unsharpened.pixels) > 0.01);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "capture sharpening's auto radius: the device reads it as the CPU does" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    const stages = [_]kernels.develop.Stage{.{ .sharpen = .{ .settings = .{ .radius = 1.1, .threshold = 0 }, .auto = true } }};
    const options: kernels.develop.Options = .{ .stages = &stages };
    var image = try photoSensor(testing.allocator, 203, 101, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    var want = try kernels.develop.develop(testing.allocator, testing.io, image, options);
    defer want.deinit(testing.allocator);
    var got = try pipeline.develop(testing.allocator, image, options);
    defer got.deinit(testing.allocator);
    try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
    // Twice: the radius kept for the same image.
    var again = try pipeline.develop(testing.allocator, image, options);
    defer again.deinit(testing.allocator);
    try testing.expectEqualSlices(core.Pixel, got.pixels, again.pixels);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "denoise and hot pixels: the device agrees with the CPU, in views and at half size" {
    for ([_]raw.SensorImage.Cfa{ .bayer("GRBG"), .xtrans }) |cfa| try denoisedAgrees(cfa);
}

fn denoisedAgrees(cfa: raw.SensorImage.Cfa) !void {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "GRBG", .normal);
    defer image.deinit(testing.allocator);
    image.cfa = cfa;
    // Noise that grows with the light, and a few hot sites.
    var prng: std.Random.DefaultPrng = .init(0xD0);
    for (image.pixels) |*p| {
        const v: f32 = @floatFromInt(p.*);
        p.* = @intFromFloat(std.math.clamp(v + @sqrt(v) * 1.5 * prng.random().floatNorm(f32), 0, 4095));
    }
    for (0..30) |n| image.pixels[(n * 7919) % image.pixels.len] = 4000;
    try testing.expect(try kernels.denoise.readModel(testing.allocator, testing.io, image) != null);
    const crop = image.crop;
    const settings: kernels.denoise.Settings = .{ .luminance = 0.9, .detail = 0.5 };
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 37, .y = 41, .width = 200, .height = 150 } },
        .{ .width = crop.width / 3, .height = crop.height / 3 },
    }) |view| {
        var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .denoise = settings });
        defer want.deinit(testing.allocator);
        var got = try pipeline.developView(testing.allocator, image, view, .{ .denoise = settings });
        defer got.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
        var undenoised = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
        defer undenoised.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, undenoised.pixels) > 0.01);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "small batches: a denoised develop with local contrast and a mask, split into many, is the same picture" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    var prng: std.Random.DefaultPrng = .init(0xBA);
    for (image.pixels) |*p| {
        const v: f32 = @floatFromInt(p.*);
        p.* = @intFromFloat(std.math.clamp(v + @sqrt(v) * 1.5 * prng.random().floatNorm(f32), 0, 4095));
    }
    const stages = [_]kernels.develop.Stage{
        .{ .local_contrast = .{ .settings = .{ .fine = 0.8, .medium = 0.6, .coarse = 0.5 }, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.3, 0.25 }, .feather = 0.6 } } } },
        } } } },
    };
    const options: kernels.develop.Options = .{ .denoise = .{ .luminance = 0.9, .detail = 0.5 }, .stages = &stages, .ev = 0.3 };
    var whole = whole: {
        var pipeline = try Pipeline.init(&c, testing.io);
        defer pipeline.deinit();
        break :whole try pipeline.develop(testing.allocator, image, options);
    };
    defer whole.deinit(testing.allocator);
    // About two of the denoise's workgroups a batch: thousands of batches, every big dispatch
    // in pieces.
    c.batch_ns = @import("../Recording.zig").command_ns + 300;
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var split = try pipeline.develop(testing.allocator, image, options);
    defer split.deinit(testing.allocator);
    try testing.expectEqualSlices(core.Pixel, whole.pixels, split.pixels);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "false colours: the device agrees with the CPU at every level, in views; the kept base follows the level" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 37, .y = 41, .width = 200, .height = 150 } },
        .{ .width = crop.width * 2 / 3, .height = crop.height * 2 / 3 },
    }) |view| {
        for ([_]kernels.false_colour.Level{ .off, .low, .high }) |level| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .false_colour = level });
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, .{ .false_colour = level });
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
        }
        var off = try pipeline.developView(testing.allocator, image, view, .{ .false_colour = .off });
        defer off.deinit(testing.allocator);
        var high = try pipeline.developView(testing.allocator, image, view, .{ .false_colour = .high });
        defer high.deinit(testing.allocator);
        try testing.expect(k.maxDifference(off.pixels, high.pixels) > 1e-3);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "purple fringes: the device agrees with the CPU at every level, in views and at half size" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "BGGR", .normal);
    defer image.deinit(testing.allocator);
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 37, .y = 41, .width = 200, .height = 150 } },
        .{ .width = crop.width / 2, .height = crop.height / 2 },
    }) |view| {
        for ([_]kernels.fringe.Level{ .off, .low, .high }) |level| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .fringe = level });
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, .{ .fringe = level });
            defer got.deinit(testing.allocator);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "retouching: the device agrees with the CPU, heal and clone, whole, parts and at half size" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    const crop = image.crop;
    const segs = [_]core.Pixel{ .{ 0.6, 0.2, 0.75, 0.25 }, .{ 0.75, 0.25, 0.7, 0.45 }, .{ 0.7, 0.45, 0.6, 0.2 } };
    const spots = [_]kernels.retouch.Spot{
        .{ .shape = .{ .circle = .{ .centre = .{ 0.3, 0.4 }, .radius = 0.05 } }, .source = .{ 0.2, 0.1 }, .feather = 0.02 },
        .{ .shape = .{ .circle = .{ .centre = .{ 0.2, 0.7 }, .radius = 0.04 } }, .source = .{ -0.15, 0 }, .feather = 0, .mode = .clone, .opacity = 0.7 },
        .{ .shape = .{ .path = &segs }, .source = .{ -0.2, 0.3 }, .feather = 0.01 },
    };
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 80, .y = 90, .width = 60, .height = 50 } },
        .{ .width = crop.width / 2, .height = crop.height / 2 },
    }) |view| {
        var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .retouch = &spots });
        defer want.deinit(testing.allocator);
        var got = try pipeline.developView(testing.allocator, image, view, .{ .retouch = &spots });
        defer got.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
        var plain = try pipeline.developView(testing.allocator, image, view, .{});
        defer plain.deinit(testing.allocator);
        try testing.expect(k.maxDifference(plain.pixels, got.pixels) > 1e-3);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

/// The 17 mm f/1.8's recorded corrections: barrel distortion and strong falloff.
const barrel: raw.SensorImage.Lens = .{
    .distortion = .{ -0.0757730454206467, -0.00604655733332038, 0.00558952707797289, 1 },
    .vignetting = .{ 1.0004, 1.0071, 1.0372, 1.0773, 1.1272, 1.1927, 1.2654, 1.3523, 1.4618, 1.5909, 1.7538, 1.9552, 2.2107, 2.5386, 2.9547, 3.6359 },
};

test "lens corrections: the device agrees with the CPU, whole, parts, at half size and smaller, each correction alone" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "GRBG", .rotate_90_cw);
    defer image.deinit(testing.allocator);
    image.lens = barrel;
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 0, .y = 0, .width = 150, .height = 100 } },
        .{ .area = .{ .x = 37, .y = 41, .width = 200, .height = 150 } },
        .{ .width = crop.width / 2, .height = crop.height / 2 },
        .{ .width = crop.width / 3, .height = crop.height / 3 },
        .{ .area = .{ .x = 101, .y = 51, .width = 180, .height = 120 }, .width = 60, .height = 40 },
    }) |view| {
        for ([_]kernels.lens.Use{ .{}, .none, .{ .vignetting = false }, .{ .distortion = false } }) |use| {
            var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .lens = use });
            defer want.deinit(testing.allocator);
            var got = try pipeline.developView(testing.allocator, image, view, .{ .lens = use });
            defer got.deinit(testing.allocator);
            try testing.expectEqual(want.width, got.width);
            try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "a lens off-centre and a shading map: the device agrees with the CPU" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    var off = barrel;
    off.centre = .{ 0.08, -0.04 };
    image.shading = .{ .columns = 5, .rows = 4, .planes = 3, .gains = try testing.allocator.alloc(f32, 5 * 4 * 3) };
    for (image.shading.gains, 0..) |*g, i| g.* = 1 + @as(f32, @floatFromInt((i * 7) % 11)) / 10;
    for ([_]raw.SensorImage.Lens{ .{}, off }) |l| {
        image.lens = l;
        for ([_]Pipeline.View{ .{}, .{ .area = .{ .x = 37, .y = 41, .width = 200, .height = 150 }, .width = 100, .height = 75 } }) |view| {
            for ([_]kernels.lens.Use{ .{}, .{ .vignetting = false } }) |use| {
                var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .lens = use });
                defer want.deinit(testing.allocator);
                var got = try pipeline.developView(testing.allocator, image, view, .{ .lens = use });
                defer got.deinit(testing.allocator);
                try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
            }
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "crop: the device agrees with the CPU, turned or not, with a lens, in parts, smaller, and the whole turned" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    for ([_]core.Orientation{ .rotate_90_cw, .mirror_horizontal }) |o| {
        var image = try photoSensor(testing.allocator, 420, 300, "GRBG", o);
        defer image.deinit(testing.allocator);
        const up = o.size(image.crop.width, image.crop.height);
        for ([_]raw.SensorImage.Lens{ .{}, barrel }) |lens| {
            image.lens = lens;
            for ([_]kernels.crop.Crop{
                .{ .x = 0.4, .y = 0.6, .width = 0.5, .height = 0.5 },
                .{ .angle = 8.5, .width = 0.7, .height = 0.7 },
                .{ .angle = -30, .x = 0.45, .y = 0.5, .width = 0.4, .height = 0.5 },
                kernels.crop.Crop.turned(-14, up[0], up[1]),
            }) |crop| {
                const kept = kernels.develop.framedSize(image, crop);
                for ([_]struct { region: core.Rect, w: u32, h: u32 }{
                    .{ .region = .{}, .w = 0, .h = 0 },
                    .{ .region = .{ .x = 10, .y = 7, .width = kept[0] / 2, .height = kept[1] / 2 }, .w = 0, .h = 0 },
                    .{ .region = .{}, .w = kept[0] / 2, .h = kept[1] / 2 },
                    .{ .region = .{}, .w = kept[0] / 3, .h = kept[1] / 3 },
                    .{ .region = .{ .x = 10, .y = 7, .width = kept[0] / 2, .height = kept[1] / 2 }, .w = kept[0] / 5, .h = kept[1] / 5 },
                }) |v| {
                    const view = try kernels.develop.framedView(image, crop, v.region, v.w, v.h);
                    var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .crop = crop });
                    defer want.deinit(testing.allocator);
                    var got = try pipeline.developView(testing.allocator, image, view, .{ .crop = crop });
                    defer got.deinit(testing.allocator);
                    try testing.expectEqual(want.width, got.width);
                    try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
                }
            }
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "lens corrections off, or none recorded: the picture as before; on: changed" {
    var image = try photoSensor(testing.allocator, 300, 220, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    const crop = image.crop;
    for ([_]kernels.develop.View{
        .{},
        .{ .area = .{ .x = 20, .y = 30, .width = 120, .height = 90 } },
        .{ .width = crop.width / 2, .height = crop.height / 2 },
        .{ .area = .{ .x = 21, .y = 31, .width = 100, .height = 80 }, .width = 33, .height = 27 },
    }) |view| {
        image.lens = .{};
        var plain = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
        defer plain.deinit(testing.allocator);
        image.lens = barrel;
        var off = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{ .lens = .none });
        defer off.deinit(testing.allocator);
        // Superpixels read a few real neighbours more where a lens is recorded (its reach):
        // the purple fringe's window sees them at the part's edge.
        if (view.width != 0) {
            try testing.expect(k.maxDifference(plain.pixels, off.pixels) <= 1e-4);
        } else try testing.expectEqualSlices(core.Pixel, plain.pixels, off.pixels);
        var on = try kernels.develop.developView(testing.allocator, testing.io, image, view, .{});
        defer on.deinit(testing.allocator);
        try testing.expect(k.maxDifference(plain.pixels, on.pixels) > 0.01);
    }
}

test "masked denoise: the device agrees with the CPU, in views and at half size; the mask moved, the base made again" {
    for ([_]raw.SensorImage.Cfa{ .bayer("GBRG"), .xtrans }) |cfa| try maskedAgrees(cfa);
}

fn maskedAgrees(cfa: raw.SensorImage.Cfa) !void {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "GBRG", .rotate_90_cw);
    defer image.deinit(testing.allocator);
    image.cfa = cfa;
    var prng: std.Random.DefaultPrng = .init(0xD2);
    for (image.pixels) |*p| {
        const v: f32 = @floatFromInt(p.*);
        p.* = @intFromFloat(std.math.clamp(v + @sqrt(v) * 1.5 * prng.random().floatNorm(f32), 0, 4095));
    }
    const kmask = kernels.mask;
    const named = [_]kmask.Mask{.{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 20, 40, 100, 100 } } } }}, .refine = .{ .feather = 3 } }};
    // The unmasked one first: a later one everywhere would take the place of the others.
    const masked = [_]kernels.develop.MaskedDenoise{
        .{ .settings = .{ .colour = 0.5 }, .opacity = 0.5 },
        .{ .settings = .{ .luminance = 1, .strength = 1.5 }, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.4, 0.5 }, .radii = .{ 0.3, 0.2 } } } } },
            .{ .op = .intersect, .source = .{ .plane = 0 } },
        }, .refine = .{ .blur = 4 } }, .opacity = 0.8 },
    };
    // The picture's own exposure in: what the masks read.
    const options: kernels.develop.Options = .{ .white = .auto, .exposure = 0.7, .ev = -0.5, .denoise = .{ .luminance = 0.5 }, .denoised = &masked, .raw_named = &named };
    const crop = image.crop;
    for ([_]Pipeline.View{
        .{},
        .{ .area = .{ .x = 37, .y = 41, .width = 200, .height = 150 } },
        .{ .width = crop.width / 3, .height = crop.height / 3 },
    }) |view| {
        var want = try kernels.develop.developView(testing.allocator, testing.io, image, view, options);
        defer want.deinit(testing.allocator);
        var got = try pipeline.developView(testing.allocator, image, view, options);
        defer got.deinit(testing.allocator);
        try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
    }
    // Only the mask's opacity changed: another base, as the CPU's.
    var other = masked;
    other[1].opacity = 0.2;
    const moved: kernels.develop.Options = .{ .white = .auto, .exposure = 0.7, .ev = -0.5, .denoise = .{ .luminance = 0.5 }, .denoised = &other, .raw_named = &named };
    var want = try kernels.develop.develop(testing.allocator, testing.io, image, moved);
    defer want.deinit(testing.allocator);
    var got = try pipeline.develop(testing.allocator, image, moved);
    defer got.deinit(testing.allocator);
    try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
    var before = try pipeline.develop(testing.allocator, image, options);
    defer before.deinit(testing.allocator);
    var before_cpu = try kernels.develop.develop(testing.allocator, testing.io, image, options);
    defer before_cpu.deinit(testing.allocator);
    try testing.expect(k.maxDifference(before_cpu.pixels, want.pixels) > 1e-3);
    try testing.expect(k.maxDifference(before.pixels, before_cpu.pixels) <= 1e-3);
    // Shown: the mask over the picture, read like the CPU's.
    const shown = [_]kernels.develop.Stage{.{ .raw = .{ .mask = masked[1].mask } }};
    const showing: kernels.develop.Options = .{ .white = .auto, .exposure = 0.7, .named = &named, .stages = &shown, .show_mask = true };
    var cpu = try kernels.develop.develop(testing.allocator, testing.io, image, showing);
    defer cpu.deinit(testing.allocator);
    var gpu = try pipeline.develop(testing.allocator, image, showing);
    defer gpu.deinit(testing.allocator);
    // Without a denoise, on noise alone, a rounding puts an X-Trans site between two classes in
    // one or the other: four pixels here.
    var over: usize = 0;
    for (cpu.pixels, gpu.pixels) |p, q| over += @intFromBool(k.maxDifference(&.{p}, &.{q}) > 1e-3);
    try testing.expect(over <= if (cfa.isBayer()) 0 else cpu.pixels.len / 10_000);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "the scene AgX's auto range reads: the device agrees with the CPU, denoised, with stages, at half size" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var image = try photoSensor(testing.allocator, 420, 300, "RGGB", .normal);
    defer image.deinit(testing.allocator);
    var prng: std.Random.DefaultPrng = .init(0xA6);
    for (image.pixels) |*p| {
        const v: f32 = @floatFromInt(p.*);
        p.* = @intFromFloat(std.math.clamp(v + @sqrt(v) * 1.5 * prng.random().floatNorm(f32), 0, 4095));
    }
    const stages = [_]kernels.develop.Stage{ .{ .sharpen = .{} }, .{ .exposure = .{ .ev = 0.7 } } };
    const options: kernels.develop.Options = .{ .ev = -0.3, .denoise = .{ .luminance = 0.9 }, .stages = &stages };
    const view = try kernels.develop.rangeView(image, .{});
    var want = try kernels.develop.scene(testing.allocator, testing.io, image, view, options);
    defer want.deinit(testing.allocator);
    var got = try pipeline.scene(testing.allocator, image, view, options);
    defer got.deinit(testing.allocator);
    try testing.expectEqual(image.crop.width / 2, got.width);
    try testing.expectEqual(want.height, got.height);
    try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
    // Not yet toned: values beyond 1 stay.
    var over = false;
    for (got.pixels) |p| over = over or p[0] > 1 or p[1] > 1 or p[2] > 1;
    try testing.expect(over);
    const cpu = try kernels.develop.autoRange(testing.allocator, testing.io, image, options);
    const gpu = try kernels.agx.autoRange(testing.allocator, testing.io, got, options.look);
    try testing.expectApproxEqAbs(cpu.white, gpu.white, 0.05);
    try testing.expectApproxEqAbs(cpu.black, gpu.black, 0.05);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "a CMYK device after the output sharpening: the device agrees with the CPU, to samples too" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var pipeline = try Pipeline.init(&c, testing.io);
    defer pipeline.deinit();
    var data: [27 * 4]f32 = undefined;
    for (&data, 0..) |*v, i| v.* = @as(f32, @floatFromInt((i * 37 + i / 4 * 11) % 23)) / 22;
    const stages = [_]core.lut.Stage{.{ .clut = .{ .inputs = 3, .outputs = 4, .grid = .{ 3, 3, 3, 0 }, .data = &data } }};
    const device: core.lut.Output = .{ .channels = 4, .to_device = .{ .inputs = 3, .outputs = 4, .stages = &stages }, .to_pcs = .lab_legacy };
    const cube = try testing.allocator.create(kernels.cube.Table);
    defer testing.allocator.destroy(cube);
    try kernels.cube.build(testing.io, &device, cube);
    const target = try testing.allocator.create(kernels.output.Table);
    defer testing.allocator.destroy(target);
    try kernels.output.build(core.profile.Builtin.rec2020.rgb(), target);
    const options: kernels.develop.Options = .{ .ev = 0.3, .target = target, .device = cube, .output = .{ .amount = 1, .radius = 0.7 } };
    var image = try photoSensor(testing.allocator, 131, 77, "RGGB", .rotate_90_cw);
    defer image.deinit(testing.allocator);
    var want = try kernels.develop.develop(testing.allocator, testing.io, image, options);
    defer want.deinit(testing.allocator);
    var got = try pipeline.develop(testing.allocator, image, options);
    defer got.deinit(testing.allocator);
    try testing.expect(k.maxDifference(want.pixels, got.pixels) <= 1e-3);
    // Without the device: another picture.
    var rgb = try kernels.develop.develop(testing.allocator, testing.io, image, .{ .ev = 0.3, .target = target, .output = options.output });
    defer rgb.deinit(testing.allocator);
    try testing.expect(k.maxDifference(want.pixels, rgb.pixels) > 0.05);
    var samples = try codec.Raster.quantize(testing.allocator, testing.io, want, .@"16", .cmyk, image.orientation);
    defer samples.deinit(testing.allocator);
    var rendered = try pipeline.render(testing.allocator, image, options, .@"16", .cmyk);
    defer rendered.deinit(testing.allocator);
    for (samples.samples.@"16", rendered.samples.@"16") |a, b| try testing.expect(@abs(@as(i32, a) - b) <= 80);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}
