//! Benchmark cases. Each case is a type with:
//!   `name: []const u8`, `init(gpa, io) !Case`, `run(*Case) void`, `deinit(*Case, gpa) void`.
//! `run` is the measured part and must keep its result observable (`doNotOptimizeAway`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const isolate = @import("bz_isolate");
const codec = @import("bz_codec");
const gpu = @import("bz_gpu");
const analysis = @import("bz_analysis");
const font = @import("bz_font");
const render = @import("bz_render");
const bz_ui = @import("bz_ui");
const bench_options = @import("bench_options");

/// All cases, in report order.
pub const all = .{ Copy64MiB, ScaleRgbaF32, ScaleRgbaF32Parallel, MatrixLog, MatrixLogParallel, MatrixFastLog, MatrixSrgb, MatrixSrgbParallel, PrepareNormalize, PrepareNormalizeOne, PrepareNormalizeFresh, WhiteBalanceMosaic, HighlightsSurvey, HighlightsApply, WhiteAuto, DemosaicRcd, DemosaicRcdOne, DemosaicBilinear, Superpixel, InputColor, MaskRange, MaskFeather, MaskBlur, MaskShapes, Sharpen, CaptureBlur, Unsharp, Agx, AgxParallel, AgxLook, BitsMsb12, HuffmanDiff, TiffWalk, Om1Metadata, OrfDecompress, DngLjpeg, Om1LoadFile, Om1Pool, DeflateDefault, PngRgb16, PngRgb8, TiffRgb16, JpegRgb8, JpegRgb8One, WebpRgb8, WebpLossyRgb8, GpuUpload, GpuDownload, GpuExposure, DevelopCpu, DevelopGpu, AnalysisTones, AnalysisCompare, FontRaster, FontLayout, RenderUiCpu, UiFrame, UiWidgets, UiShell, UiScopes };

/// The image size of the per-pixel cases: an OM-1 sensor (20 MP).
const width = 5184;
const height = 3888;
const gain: core.Pixel = .{ 1.0001, 1.0001, 1.0001, 1.0 };

/// Memory bandwidth calibration: tells a slower machine state apart from a code regression.
pub const Copy64MiB = struct {
    pub const name = "calibration.copy_64mib";
    src: []u8,
    dst: []u8,

    pub fn init(gpa: Allocator, io: std.Io) !Copy64MiB {
        _ = io;
        const src = try gpa.alloc(u8, 64 << 20);
        errdefer gpa.free(src);
        const dst = try gpa.alloc(u8, 64 << 20);
        for (src, 0..) |*b, i| b.* = @truncate(i);
        return .{ .src = src, .dst = dst };
    }

    pub fn run(c: *Copy64MiB) void {
        @memcpy(c.dst, c.src);
        std.mem.doNotOptimizeAway(c.dst.ptr);
    }

    pub fn deinit(c: *Copy64MiB, gpa: Allocator) void {
        gpa.free(c.src);
        gpa.free(c.dst);
    }
};

/// A per-pixel kernel over a 20 MP image, on one thread or on every CPU through
/// `core.parallel.forRange` (bands of rows). One generic, so every per-pixel case is
/// measured the same way.
fn PerPixel(comptime case_name: []const u8, comptime kernel: fn (core.Pixel) core.Pixel, comptime threaded: bool) type {
    return struct {
        const Self = @This();
        pub const name = case_name;
        image: core.Image,
        io: std.Io,
        grain: usize,

        pub fn init(gpa: Allocator, io: std.Io) !Self {
            const image = try core.Image.init(gpa, width, height);
            image.view().fill(.{ 0.18, 0.5, 0.9, 1.0 });
            return .{ .image = image, .io = io, .grain = core.parallel.suggestGrain(core.parallel.cpuCount(), height, 16) };
        }

        fn band(image: *const core.Image, begin: usize, end: usize) void {
            for (begin..end) |y| {
                for (image.row(@intCast(y))) |*p| p.* = kernel(p.*);
            }
        }

        pub fn run(c: *Self) void {
            if (threaded) {
                core.parallel.forRange(c.io, height, c.grain, &c.image, band) catch unreachable;
            } else {
                band(&c.image, 0, height);
            }
            std.mem.doNotOptimizeAway(c.image.pixels.ptr);
        }

        pub fn deinit(c: *Self, gpa: Allocator) void {
            c.image.deinit(gpa);
        }
    };
}

/// One multiply per pixel: bound by memory bandwidth, not by arithmetic.
fn scale(p: core.Pixel) core.Pixel {
    return p * gain;
}

/// A 3×3 colour matrix followed by a log2 encoding per channel, roughly the arithmetic of an
/// input-colour + AgX-style stage: bound by arithmetic, the shape most real modules have.
fn matrixLog(p: core.Pixel) core.Pixel {
    const m = [3]core.Pixel{ .{ 0.6, 0.3, 0.1, 0 }, .{ 0.2, 0.7, 0.1, 0 }, .{ 0.1, 0.1, 0.8, 0 } };
    const rgb: core.Pixel = .{ core.simd.dot3(m[0], p), core.simd.dot3(m[1], p), core.simd.dot3(m[2], p), 1 };
    const encoded = @log2(@max(rgb, core.simd.splat(1e-6))) * core.simd.splat(1.0 / 16.0) + core.simd.splat(0.75);
    return core.simd.withAlpha(core.simd.clamp(encoded, 0, 1), p[3]);
}

/// `matrixLog` with `core.fastmath.log2` in place of `@log2` (scalarised on vectors).
fn matrixFastLog(p: core.Pixel) core.Pixel {
    const m = [3]core.Pixel{ .{ 0.6, 0.3, 0.1, 0 }, .{ 0.2, 0.7, 0.1, 0 }, .{ 0.1, 0.1, 0.8, 0 } };
    const rgb: core.Pixel = .{ core.simd.dot3(m[0], p), core.simd.dot3(m[1], p), core.simd.dot3(m[2], p), 1 };
    const encoded = core.fastmath.log2(@max(rgb, core.simd.splat(1e-6))) * core.simd.splat(1.0 / 16.0) + core.simd.splat(0.75);
    return core.simd.withAlpha(core.simd.clamp(encoded, 0, 1), p[3]);
}

/// The output stage of the pipeline: linear Rec.2020 to sRGB primaries (a 3×3 matrix), then
/// the sRGB transfer curve.
const rec2020_to_srgb = (core.color.rgbToRgb(.rec2020, .srgb, .cat16) orelse unreachable).kernel();

fn matrixSrgb(p: core.Pixel) core.Pixel {
    return core.transfer.srgbEncode(core.simd.clamp(rec2020_to_srgb.apply(p), 0, 1));
}

/// Memory-bound per-pixel case, one thread.
pub const ScaleRgbaF32 = PerPixel("kernel.scale_rgba_f32_20mp", scale, false);
/// Memory-bound per-pixel case, all threads.
pub const ScaleRgbaF32Parallel = PerPixel("kernel.scale_rgba_f32_20mp_mt", scale, true);
/// Arithmetic-bound per-pixel case, one thread.
pub const MatrixLog = PerPixel("kernel.matrix_log_20mp", matrixLog, false);
/// Arithmetic-bound per-pixel case, all threads.
pub const MatrixLogParallel = PerPixel("kernel.matrix_log_20mp_mt", matrixLog, true);

/// `matrixLog` with the vectorised log2, one thread.
pub const MatrixFastLog = PerPixel("kernel.matrix_fastlog_20mp", matrixFastLog, false);
/// Colour matrix + sRGB encode (the output stage), one thread.
pub const MatrixSrgb = PerPixel("kernel.matrix_srgb_20mp", matrixSrgb, false);
/// Colour matrix + sRGB encode, all threads.
pub const MatrixSrgbParallel = PerPixel("kernel.matrix_srgb_20mp_mt", matrixSrgb, true);

/// A 20 MP OM-1-like sensor: RGGB, black level per colour, white 4095.
fn sensor(gpa: Allocator) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, width * height);
    errdefer gpa.free(pixels);
    var prng: std.Random.DefaultPrng = .init(3);
    for (pixels) |*p| p.* = 250 + prng.random().uintLessThan(u16, 3500);
    const levels = try gpa.dupe(f32, &.{ 254, 255, 255, 254 });
    return .{
        .width = width,
        .height = height,
        .pixels = pixels,
        .cfa = .bayer("RGGB"),
        .black = .{ .rows = 2, .columns = 2, .levels = levels },
        .white = @splat(4095),
        .active_area = .sized(width, height),
        .crop = .sized(width, height),
    };
}

/// Raw prepare of a 20 MP sensor (black and white normalisation to f32) into a kept buffer,
/// all threads: the kernel, without the page faults of fresh memory.
pub const PrepareNormalize = struct {
    pub const name = "kernel.prepare_normalize_20mp_mt";
    image: raw.SensorImage,
    out: []f32,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !PrepareNormalize {
        const out = try gpa.alloc(f32, width * height);
        return .{ .image = try sensor(gpa), .out = out, .io = io, .gpa = gpa };
    }

    pub fn run(c: *PrepareNormalize) void {
        const cfa = kernels.normalizeInto(c.gpa, c.io, c.image, c.image.active_area, c.out) catch unreachable;
        std.mem.doNotOptimizeAway(cfa);
        std.mem.doNotOptimizeAway(c.out.ptr);
    }

    pub fn deinit(c: *PrepareNormalize, gpa: Allocator) void {
        gpa.free(c.out);
        c.image.deinit(gpa);
    }
};

/// The same on one thread (an `Io` that runs the bands one after the other).
pub const PrepareNormalizeOne = struct {
    pub const name = "kernel.prepare_normalize_20mp";
    image: raw.SensorImage,
    out: []f32,
    gpa: Allocator,
    threaded: std.Io.Threaded,

    pub fn init(gpa: Allocator, io: std.Io) !PrepareNormalizeOne {
        _ = io;
        const out = try gpa.alloc(f32, width * height);
        return .{ .image = try sensor(gpa), .out = out, .gpa = gpa, .threaded = .init_single_threaded };
    }

    pub fn run(c: *PrepareNormalizeOne) void {
        const cfa = kernels.normalizeInto(c.gpa, c.threaded.io(), c.image, c.image.active_area, c.out) catch unreachable;
        std.mem.doNotOptimizeAway(cfa);
        std.mem.doNotOptimizeAway(c.out.ptr);
    }

    pub fn deinit(c: *PrepareNormalizeOne, gpa: Allocator) void {
        gpa.free(c.out);
        c.image.deinit(gpa);
    }
};

/// With fresh memory every time (what a one-shot `normalize` costs), all threads.
pub const PrepareNormalizeFresh = struct {
    pub const name = "kernel.prepare_normalize_fresh_20mp_mt";
    image: raw.SensorImage,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !PrepareNormalizeFresh {
        return .{ .image = try sensor(gpa), .io = io, .gpa = gpa };
    }

    pub fn run(c: *PrepareNormalizeFresh) void {
        var m = kernels.normalize(c.gpa, c.io, c.image, c.image.active_area) catch unreachable;
        std.mem.doNotOptimizeAway(m.samples.ptr);
        m.deinit(c.gpa);
    }

    pub fn deinit(c: *PrepareNormalizeFresh, gpa: Allocator) void {
        c.image.deinit(gpa);
    }
};

/// As-shot white balance of a 20 MP mosaic, all threads.
pub const WhiteBalanceMosaic = struct {
    pub const name = "kernel.white_balance_20mp_mt";
    mosaic: kernels.Mosaic,
    io: std.Io,

    pub fn init(gpa: Allocator, io: std.Io) !WhiteBalanceMosaic {
        const samples = try gpa.alloc(f32, width * height);
        @memset(samples, 0.5);
        return .{ .mosaic = .{ .width = width, .height = height, .samples = samples, .cfa = .bayer("RGGB") }, .io = io };
    }

    pub fn run(c: *WhiteBalanceMosaic) void {
        (kernels.Multipliers{ .rgb = .{ 2.0, 1.0, 1.5 } }).apply(c.io, &c.mosaic) catch unreachable;
        std.mem.doNotOptimizeAway(c.mosaic.samples.ptr);
    }

    pub fn deinit(c: *WhiteBalanceMosaic, gpa: Allocator) void {
        c.mosaic.deinit(gpa);
    }
};

/// `sensor` with a tenth of it clipped: discs of light across the picture.
fn clippedSensor(gpa: Allocator) !raw.SensorImage {
    var image = try sensor(gpa);
    for (0..height) |y| for (0..width) |x| {
        const dx = @as(i64, @intCast(x % 1000)) - 500;
        const dy = @as(i64, @intCast(y % 1000)) - 500;
        if (dx * dx + dy * dy < 178 * 178) image.pixels[y * width + x] = 4095;
    };
    return image;
}

const highlight_balance: kernels.Multipliers = .{ .rgb = .{ 2.2, 1, 1.8 } };

/// What highlight reconstruction learns of the whole picture (the CPU's share on either
/// backend), all threads.
pub const HighlightsSurvey = struct {
    pub const name = "kernel.highlights_survey_20mp_mt";
    image: raw.SensorImage,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !HighlightsSurvey {
        return .{ .image = try clippedSensor(gpa), .io = io, .gpa = gpa };
    }

    pub fn run(c: *HighlightsSurvey) void {
        const r = kernels.highlights.survey(c.gpa, c.io, c.image, highlight_balance, .reconstruct) catch unreachable;
        std.mem.doNotOptimizeAway(r);
    }

    pub fn deinit(c: *HighlightsSurvey, gpa: Allocator) void {
        c.image.deinit(gpa);
    }
};

/// Auto white balance on a 20 MP sensor (one thread: the CPU's share on either backend).
pub const WhiteAuto = struct {
    pub const name = "kernel.white_auto_20mp";
    image: raw.SensorImage,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !WhiteAuto {
        _ = io;
        var image = try sensor(gpa);
        image.color = .{
            .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 } }, null },
            .source = .file,
            .as_shot_neutral = .{ 0.95, 1, 1.09 },
        };
        return .{ .image = image, .gpa = gpa };
    }

    pub fn run(c: *WhiteAuto) void {
        std.mem.doNotOptimizeAway(kernels.white_point.auto(c.gpa, c.image) catch unreachable);
    }

    pub fn deinit(c: *WhiteAuto, gpa: Allocator) void {
        c.image.deinit(gpa);
    }
};

/// The clipped sites of a balanced 20 MP mosaic rebuilt on the CPU, all threads.
pub const HighlightsApply = struct {
    pub const name = "kernel.highlights_apply_20mp_mt";
    mosaic: kernels.Mosaic,
    rebuild: kernels.highlights.Reconstruction,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !HighlightsApply {
        var image = try clippedSensor(gpa);
        defer image.deinit(gpa);
        var m = try kernels.normalize(gpa, io, image, image.active_area);
        errdefer m.deinit(gpa);
        try highlight_balance.apply(io, &m);
        const r = (try kernels.highlights.survey(gpa, io, image, highlight_balance, .reconstruct)).?;
        return .{ .mosaic = m, .rebuild = r, .io = io, .gpa = gpa };
    }

    pub fn run(c: *HighlightsApply) void {
        // Rebuilt sites stay at or above their clip: every run does the same work.
        kernels.highlights.apply(c.gpa, c.io, &c.mosaic, highlight_balance, c.rebuild) catch unreachable;
        std.mem.doNotOptimizeAway(c.mosaic.samples.ptr);
    }

    pub fn deinit(c: *HighlightsApply, gpa: Allocator) void {
        c.mosaic.deinit(gpa);
    }
};

/// A 20 MP mosaic with structure (stripes, a gradient): not that it matters for the time.
fn mosaic(gpa: Allocator) !kernels.Mosaic {
    const samples = try gpa.alloc(f32, width * height);
    for (samples, 0..) |*v, i| {
        const x = i % width;
        const y = i / width;
        v.* = 0.1 + 0.6 * @as(f32, @floatFromInt((x / 7 + y / 11) % 5)) / 5 + 0.2 * @as(f32, @floatFromInt(x)) / width;
    }
    return .{ .width = width, .height = height, .samples = samples, .cfa = .bayer("RGGB") };
}

/// Demosaic of a 20 MP mosaic into a kept image, all threads.
pub const DemosaicRcd = struct {
    pub const name = "kernel.demosaic_rcd_20mp_mt";
    mosaic: kernels.Mosaic,
    out: core.Image,
    io: std.Io,

    pub fn init(gpa: Allocator, io: std.Io) !DemosaicRcd {
        return .{ .mosaic = try mosaic(gpa), .out = try core.Image.init(gpa, width, height), .io = io };
    }

    pub fn run(c: *DemosaicRcd) void {
        kernels.demosaic.rcdInto(c.io, c.mosaic, c.out) catch unreachable;
        std.mem.doNotOptimizeAway(c.out.pixels.ptr);
    }

    pub fn deinit(c: *DemosaicRcd, gpa: Allocator) void {
        c.out.deinit(gpa);
        c.mosaic.deinit(gpa);
    }
};

/// The same on one thread.
pub const DemosaicRcdOne = struct {
    pub const name = "kernel.demosaic_rcd_20mp";
    mosaic: kernels.Mosaic,
    out: core.Image,
    threaded: std.Io.Threaded,

    pub fn init(gpa: Allocator, io: std.Io) !DemosaicRcdOne {
        _ = io;
        return .{ .mosaic = try mosaic(gpa), .out = try core.Image.init(gpa, width, height), .threaded = .init_single_threaded };
    }

    pub fn run(c: *DemosaicRcdOne) void {
        kernels.demosaic.rcdInto(c.threaded.io(), c.mosaic, c.out) catch unreachable;
        std.mem.doNotOptimizeAway(c.out.pixels.ptr);
    }

    pub fn deinit(c: *DemosaicRcdOne, gpa: Allocator) void {
        c.out.deinit(gpa);
        c.mosaic.deinit(gpa);
    }
};

/// The floor of quality, for scale: bilinear on a 20 MP mosaic, all threads, fresh memory.
pub const DemosaicBilinear = struct {
    pub const name = "kernel.demosaic_bilinear_20mp_mt";
    mosaic: kernels.Mosaic,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !DemosaicBilinear {
        return .{ .mosaic = try mosaic(gpa), .io = io, .gpa = gpa };
    }

    pub fn run(c: *DemosaicBilinear) void {
        var img = kernels.demosaic.bilinear(c.gpa, c.io, c.mosaic) catch unreachable;
        std.mem.doNotOptimizeAway(img.pixels.ptr);
        img.deinit(c.gpa);
    }

    pub fn deinit(c: *DemosaicBilinear, gpa: Allocator) void {
        c.mosaic.deinit(gpa);
    }
};

/// Half-size RGB for thumbnails from a 20 MP mosaic, all threads.
pub const Superpixel = struct {
    pub const name = "kernel.superpixel_20mp_mt";
    mosaic: kernels.Mosaic,
    out: core.Image,
    io: std.Io,

    pub fn init(gpa: Allocator, io: std.Io) !Superpixel {
        return .{ .mosaic = try mosaic(gpa), .out = try core.Image.init(gpa, width / 2, height / 2), .io = io };
    }

    pub fn run(c: *Superpixel) void {
        kernels.demosaic.superpixel(c.io, c.mosaic, c.out) catch unreachable;
        std.mem.doNotOptimizeAway(c.out.pixels.ptr);
    }

    pub fn deinit(c: *Superpixel, gpa: Allocator) void {
        c.out.deinit(gpa);
        c.mosaic.deinit(gpa);
    }
};

/// Input colour (a 3 × 3 matrix) on a 20 MP RGB image in place, all threads.
pub const InputColor = struct {
    pub const name = "kernel.input_color_20mp_mt";
    image: core.Image,
    io: std.Io,
    kernel: core.Mat3.Kernel,

    pub fn init(gpa: Allocator, io: std.Io) !InputColor {
        const image = try core.Image.init(gpa, width, height);
        image.view().fill(.{ 0.18, 0.5, 0.9, 1.0 });
        // A matrix that changes the values little, so repeated runs stay in range.
        const m: core.Mat3 = .{ .rows = .{ .{ 1.0001, 0, -0.0001 }, .{ 0, 1, 0 }, .{ -0.0001, 0, 1.0001 } } };
        return .{ .image = image, .io = io, .kernel = m.kernel() };
    }

    pub fn run(c: *InputColor) void {
        kernels.input_color.apply(c.io, c.image, c.kernel) catch unreachable;
        std.mem.doNotOptimizeAway(c.image.pixels.ptr);
    }

    pub fn deinit(c: *InputColor, gpa: Allocator) void {
        c.image.deinit(gpa);
    }
};

/// A mask evaluated on a 20 MP picture, all threads: what one masked instance adds to a
/// develop on the CPU (a luminance range and a hue range intersected; then refined).
fn MaskCase(comptime case_name: []const u8, comptime refine: kernels.mask.Refine, comptime shapes: bool) type {
    return struct {
        pub const name = case_name;
        const Self = @This();
        image: core.Image,
        out: []f32,
        io: std.Io,
        gpa: Allocator,

        pub fn init(gpa: Allocator, io: std.Io) !Self {
            const image = try core.Image.init(gpa, width, height);
            errdefer @constCast(&image).deinit(gpa);
            for (0..height) |y| for (0..width) |x| {
                const v: f32 = @floatFromInt((x * 7 + y * 3) % 1000);
                image.pixels[y * width + x] = .{ v * 1e-3, v * 5e-4, 0.3, 1 };
            };
            return .{ .image = image, .out = try gpa.alloc(f32, image.pixels.len), .io = io, .gpa = gpa };
        }

        pub fn run(c: *Self) void {
            const ranges: []const kernels.mask.Part = &.{
                .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } },
                .{ .op = .intersect, .source = .{ .range = .{ .channel = .hue, .points = .{ 180, 200, 260, 280 } } } },
            };
            const drawn: []const kernels.mask.Part = &.{
                .{ .op = .add, .source = .{ .shape = .{ .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } } } },
                .{ .op = .subtract, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.4, 0.3 }, .radii = .{ 0.2, 0.1 }, .angle = 30 } } } },
            };
            const place = kernels.mask.Place.whole(width, height);
            kernels.mask.evaluate(c.gpa, c.io, c.image, .{ .parts = if (shapes) drawn else ranges, .refine = refine }, &.{}, 1, place, c.out) catch unreachable;
            std.mem.doNotOptimizeAway(c.out.ptr);
        }

        pub fn deinit(c: *Self, gpa: Allocator) void {
            gpa.free(c.out);
            c.image.deinit(gpa);
        }
    };
}

pub const MaskRange = MaskCase("kernel.mask_ranges_20mp_mt", .{}, false);
pub const MaskFeather = MaskCase("kernel.mask_feather12_20mp_mt", .{ .feather = 12 }, false);
pub const MaskBlur = MaskCase("kernel.mask_blur4_20mp_mt", .{ .blur = 4 }, false);
/// A gradient less an ellipse: what drawn shapes cost.
pub const MaskShapes = MaskCase("kernel.mask_shapes_20mp_mt", .{}, true);

/// Capture sharpening at its defaults on a 20 MP picture, all threads. Each run sharpens the
/// last one's result: the work is the same (the range guard keeps it bounded).
pub const Sharpen = struct {
    pub const name = "kernel.sharpen_20mp_mt";
    image: core.Image,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !Sharpen {
        const image = try core.Image.init(gpa, width, height);
        for (0..height) |y| for (0..width) |x| {
            const v: f32 = 0.05 + 0.5 * @as(f32, @floatFromInt((x / 3 + y / 5) % 4)) / 4;
            image.pixels[y * width + x] = .{ v * 0.8, v, v * 0.6, 1 };
        };
        return .{ .image = image, .io = io, .gpa = gpa };
    }

    pub fn run(c: *Sharpen) void {
        kernels.sharpen.apply(c.gpa, c.io, c.image, .{}, null, 1, 1, 1) catch unreachable;
        std.mem.doNotOptimizeAway(c.image.pixels.ptr);
    }

    pub fn deinit(c: *Sharpen, gpa: Allocator) void {
        c.image.deinit(gpa);
    }
};

/// The capture blur read from a 20 MP noisy sensor (every site a candidate, few points), all
/// threads.
pub const CaptureBlur = struct {
    pub const name = "kernel.capture_blur_20mp_mt";
    image: raw.SensorImage,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !CaptureBlur {
        return .{ .image = try sensor(gpa), .io = io, .gpa = gpa };
    }

    pub fn run(c: *CaptureBlur) void {
        const e = kernels.capture_blur.estimate(c.gpa, c.io, c.image) catch unreachable;
        std.mem.doNotOptimizeAway(e);
    }

    pub fn deinit(c: *CaptureBlur, gpa: Allocator) void {
        c.image.deinit(gpa);
    }
};

/// The Sharpen module on a 20 MP formed picture, its three scales on, all threads.
pub const Unsharp = struct {
    pub const name = "kernel.unsharp_20mp_mt";
    image: core.Image,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !Unsharp {
        const image = try core.Image.init(gpa, width, height);
        for (0..height) |y| for (0..width) |x| {
            const v: f32 = 0.05 + 0.5 * @as(f32, @floatFromInt((x / 3 + y / 5) % 4)) / 4;
            image.pixels[y * width + x] = .{ v * 0.8, v, v * 0.6, 1 };
        };
        return .{ .image = image, .io = io, .gpa = gpa };
    }

    pub fn run(c: *Unsharp) void {
        kernels.unsharp.apply(c.gpa, c.io, c.image, .{ .medium = 1, .coarse = 1, .edges = 0.5 }, null, 1, 1) catch unreachable;
        std.mem.doNotOptimizeAway(c.image.pixels.ptr);
    }

    pub fn deinit(c: *Unsharp, gpa: Allocator) void {
        c.image.deinit(gpa);
    }
};

/// AgX and the output transform to sRGB on every pixel of a 20 MP image: the real arithmetic
/// of the last stage, on one thread and on all.
pub const Agx = PerPixel("kernel.agx_srgb_20mp", core_agx, false);
pub const AgxParallel = PerPixel("kernel.agx_srgb_20mp_mt", core_agx, true);

/// With a look: contrast, pivot and saturation, all moved (since 0.10.14 the parametric
/// curve, not the polynomial).
pub const AgxLook = PerPixel("kernel.agx_look_20mp", core_agx_look, false);

const bench_look: kernels.agx.Push = .init(0, .{ .contrast = 1.4, .pivot = 0.3, .saturation = 1.2 });

fn core_agx_look(p: core.Pixel) core.Pixel {
    return kernels.agx.toSrgbWith(p, &bench_look);
}

fn core_agx(p: core.Pixel) core.Pixel {
    return kernels.agx.toSrgb(p);
}

/// Reads 12-bit fields MSB-first over 30 MB (one 20 MP sensor at 12 bits): the raw bit
/// throughput every MSB decoder (ORF, LJPEG, NEF) is built on.
pub const BitsMsb12 = struct {
    pub const name = "raw.bits_msb_12bit_20mp";
    const count = width * height;
    data: []u8,

    pub fn init(gpa: Allocator, io: std.Io) !BitsMsb12 {
        _ = io;
        const data = try gpa.alloc(u8, count * 12 / 8);
        var prng: std.Random.DefaultPrng = .init(1);
        prng.random().bytes(data);
        return .{ .data = data };
    }

    pub fn run(c: *BitsMsb12) void {
        var r: raw.bit_reader.Msb = .init(c.data);
        var sum: u32 = 0;
        for (0..count) |_| sum +%= r.read(12);
        std.mem.doNotOptimizeAway(sum);
    }

    pub fn deinit(c: *BitsMsb12, gpa: Allocator) void {
        gpa.free(c.data);
    }
};

/// Decodes 20 M lossless-JPEG differences (T.81 table K.3, JPEG stuffing): the inner loop of
/// an LJPEG/DNG decoder for one 20 MP sensor.
pub const HuffmanDiff = struct {
    pub const name = "raw.huffman_diff_20mp";
    const count = width * height;
    const counts = [16]u8{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0 };
    const symbols = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };
    data: []u8,
    table: raw.Huffman,

    pub fn init(gpa: Allocator, io: std.Io) !HuffmanDiff {
        _ = io;
        // Encode random small differences (typical of a smooth image) with canonical codes,
        // stuffing a 0x00 after every 0xFF as JPEG does.
        var code_of: [12]struct { code: u32, len: u5 } = undefined;
        var code: u32 = 0;
        var k: usize = 0;
        for (counts, 1..) |n, len| {
            for (0..n) |_| {
                code_of[symbols[k]] = .{ .code = code, .len = @intCast(len) };
                code += 1;
                k += 1;
            }
            code <<= 1;
        }
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(gpa);
        var acc: u64 = 0;
        var nbits: u6 = 0;
        var prng: std.Random.DefaultPrng = .init(2);
        const random = prng.random();
        for (0..count) |_| {
            const ssss: u5 = random.uintAtMost(u5, 6);
            const c = code_of[ssss];
            const extra: u32 = if (ssss == 0) 0 else random.uintLessThan(u32, @as(u32, 1) << ssss);
            const bits = (@as(u64, c.code) << ssss) | extra;
            const len: u6 = @as(u6, c.len) + ssss;
            acc = (acc << len) | bits;
            nbits += len;
            while (nbits >= 8) {
                nbits -= 8;
                const byte: u8 = @truncate(acc >> nbits);
                try out.append(gpa, byte);
                if (byte == 0xFF) try out.append(gpa, 0x00);
            }
        }
        if (nbits > 0) try out.append(gpa, @truncate(acc << @intCast(8 - nbits)));
        return .{ .data = try out.toOwnedSlice(gpa), .table = raw.Huffman.init(&counts, &symbols) catch unreachable };
    }

    pub fn run(c: *HuffmanDiff) void {
        var r: raw.bit_reader.Jpeg = .init(c.data);
        var sum: i32 = 0;
        for (0..count) |_| sum +%= c.table.decodeDiff(&r) catch unreachable;
        std.mem.doNotOptimizeAway(sum);
    }

    pub fn deinit(c: *HuffmanDiff, gpa: Allocator) void {
        gpa.free(c.data);
    }
};

/// Opens a DNG-shaped TIFF (IFD0 with 40 entries, a raw SubIFD with 30, an EXIF IFD with 40,
/// a second IFD) and walks its tree reading every entry as integers and reals, 10 000 times:
/// the per-file cost of the container in `bayerz info` and the decoders.
pub const TiffWalk = struct {
    pub const name = "raw.tiff_walk_10k";
    const repeat = 10_000;
    file: []u8,

    pub fn init(gpa: Allocator, io: std.Io) !TiffWalk {
        _ = io;
        const T = raw.Tiff;
        var b: raw.testing.TiffBuilder = try .init(gpa, .little, false);
        defer b.deinit();
        var fields: [40]raw.testing.TiffBuilder.Field = undefined;
        const neutral = [_][2]u32{ .{ 1, 2 }, .{ 1, 1 }, .{ 2, 3 } };
        for (&fields, 0..) |*f, k| f.* = .{ .tag = @intCast(0xC000 + k), .value = switch (k % 4) {
            0 => .{ .shorts = &.{ 12, 12, 12 } },
            1 => .{ .longs = &.{5184} },
            2 => .{ .rationals = &neutral },
            else => .{ .ascii = "OM Digital Solutions\x00" },
        } };
        const sub = try b.ifd(fields[0..30]);
        const exif = try b.ifd(&fields);
        fields[0] = .{ .tag = T.tag.sub_ifds, .value = .{ .ifds = &.{sub} } };
        fields[1] = .{ .tag = T.tag.exif_ifd, .value = .{ .longs = &.{@intCast(exif)} } };
        const ifd0 = try b.ifd(&fields);
        b.setNext(ifd0, try b.ifd(fields[2..10]));
        b.setFirstIfd(ifd0);
        return .{ .file = try b.finish() };
    }

    const Reader = struct {
        sum: f64 = 0,
        pub fn visit(r: *Reader, ifd: raw.Tiff.Ifd, place: raw.Tiff.Place) void {
            _ = place;
            for (0..ifd.len()) |k| {
                const e = ifd.entry(@intCast(k));
                if (ifd.intsOf(e, 64)) |v| for (0..v.len()) |i| {
                    r.sum += @floatFromInt(v.get(i));
                };
                if (ifd.realsOf(e, 64)) |v| for (0..v.len()) |i| {
                    r.sum += v.get(i);
                };
            }
        }
    };

    pub fn run(c: *TiffWalk) void {
        var reader: Reader = .{};
        for (0..repeat) |_| {
            const t = raw.Tiff.open(.init(c.file), .{}, null) catch unreachable;
            const r = t.walk(&reader, .{}, null);
            std.debug.assert(r.visited == 4);
        }
        std.mem.doNotOptimizeAway(reader.sum);
    }

    pub fn deinit(c: *TiffWalk, gpa: Allocator) void {
        gpa.free(c.file);
    }
};

/// Reads the metadata of an OM-1-shaped ORF (container, EXIF, maker note and its summary),
/// 10 000 times: the parsing cost of `bayerz info`, without the file read.
pub const Om1Metadata = struct {
    pub const name = "raw.om1_metadata_10k";
    const repeat = 10_000;
    file: []u8,

    pub fn init(gpa: Allocator, io: std.Io) !Om1Metadata {
        _ = io;
        return .{ .file = try raw.testing.omSystemOrf(gpa) };
    }

    pub fn run(c: *Om1Metadata) void {
        var sum: u64 = 0;
        for (0..repeat) |_| {
            const m = raw.Metadata.read(.init(c.file), null) catch unreachable;
            const s = m.olympus_note.?.summary();
            sum +%= s.wb_rb_levels.?[0] + m.exif.iso.?;
        }
        std.mem.doNotOptimizeAway(sum);
    }

    pub fn deinit(c: *Om1Metadata, gpa: Allocator) void {
        gpa.free(c.file);
    }
};

/// Decompresses 20 MP of Olympus-compressed sensor data (the OM-1's 5220 × 3912, a smooth
/// pattern with grain): the decode step of every ORF.
pub const OrfDecompress = struct {
    pub const name = "raw.orf_decompress_20mp";
    const w = 5220;
    const h = 3912;
    stream: []u8,
    out: []u16,

    pub fn init(gpa: Allocator, io: std.Io) !OrfDecompress {
        _ = io;
        const px = try raw.testing.sensorPattern(gpa, w, h, 1);
        defer gpa.free(px);
        const stream = try raw.testing.olympusCompress(gpa, px, w, h);
        errdefer gpa.free(stream);
        return .{ .stream = stream, .out = try gpa.alloc(u16, w * h) };
    }

    pub fn run(c: *OrfDecompress) void {
        raw.orf.decompress(c.stream[7..], w, h, 0xFFF, c.out) catch unreachable;
        std.mem.doNotOptimizeAway(c.out.ptr);
    }

    pub fn deinit(c: *OrfDecompress, gpa: Allocator) void {
        gpa.free(c.stream);
        gpa.free(c.out);
    }
};

/// Decodes a 24 MP DNG whose CFA data is one lossless JPEG strip (5984 × 4000, 14 bits,
/// predictor 1, as the Leica M240 writes it): the DNG path from container to samples.
pub const DngLjpeg = struct {
    pub const name = "raw.dng_ljpeg_24mp";
    const w = 5984;
    const h = 4000;
    file: []u8,
    raw: raw.dng.Raw,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !DngLjpeg {
        const px = try raw.testing.sensorPattern(gpa, w, h, 3);
        defer gpa.free(px);
        for (px) |*p| p.* *= 4; // 14 bits
        const file = try raw.testing.dngFile(gpa, px, .{ .width = w, .height = h, .bits = 14, .compression = .lossless_jpeg });
        errdefer gpa.free(file);
        const t = try raw.Tiff.open(.init(file), .{}, null);
        return .{ .file = file, .raw = try raw.dng.open(t, null), .io = io, .gpa = gpa };
    }

    pub fn run(c: *DngLjpeg) void {
        var image = raw.dng.decode(c.gpa, c.io, c.raw, null) catch unreachable;
        std.mem.doNotOptimizeAway(image.pixels.ptr);
        image.deinit(c.gpa);
    }

    pub fn deinit(c: *DngLjpeg, gpa: Allocator) void {
        gpa.free(c.file);
    }
};

/// An OM-1-sized ORF (20 MP) in a memory file, read as from disk: on demand, through a file
/// descriptor. Shared by the two cases below, so they differ only in the path taken.
const Om1File = struct {
    const w = 5220;
    const h = 3912;
    file: std.Io.File,

    fn init(gpa: Allocator) !Om1File {
        // Its helper is Linux's, and so is the file.
        if (@import("builtin").os.tag != .linux) return error.Unsupported;
        const px = try raw.testing.sensorPattern(gpa, w, h, 5);
        defer gpa.free(px);
        const bytes = try raw.testing.compressedOrf(gpa, px, w, h);
        defer gpa.free(bytes);
        const linux = core.linux;
        const rc = linux.memfd_create("bench-orf", linux.MFD.CLOEXEC);
        if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
        const fd: linux.fd_t = @intCast(rc);
        errdefer _ = linux.close(fd);
        if (linux.write(fd, bytes.ptr, bytes.len) != bytes.len) return error.SystemResources;
        return .{ .file = .{ .handle = fd, .flags = .{ .nonblocking = false } } };
    }

    fn deinit(f: *Om1File) void {
        if (@import("builtin").os.tag == .linux) _ = core.linux.close(f.file.handle);
    }
};

/// Loads the 20 MP ORF from its file in this process: file read on demand, decode, levels,
/// areas, colour. The reference for the isolated path.
pub const Om1LoadFile = struct {
    pub const name = "raw.load_om1_20mp_file";
    orf: Om1File,
    io: std.Io,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !Om1LoadFile {
        return .{ .orf = try .init(gpa), .io = io, .gpa = gpa };
    }

    pub fn run(c: *Om1LoadFile) void {
        var paged = raw.PagedFile.init(c.gpa, c.io, c.orf.file) catch unreachable;
        defer paged.deinit(c.gpa);
        var image = raw.load(c.gpa, c.io, paged.source(), null) catch unreachable;
        std.mem.doNotOptimizeAway(image.pixels.ptr);
        image.deinit(c.gpa);
    }

    pub fn deinit(c: *Om1LoadFile, gpa: Allocator) void {
        _ = gpa;
        c.orf.deinit();
    }
};

/// The same load through `isolate.Pool`: a warm, sandboxed `bayerz-decode` process (built
/// `fast` like this benchmark): request, decode straight into a prepared memory file, reply
/// checked, payload mapped, then released. Against `raw.load_om1_20mp_file`: the cost of
/// isolation.
pub const Om1Pool = struct {
    pub const name = "isolate.pool_om1_20mp";
    orf: Om1File,
    gpa: Allocator,
    pool: isolate.Pool,

    pub fn init(gpa: Allocator, io: std.Io) !Om1Pool {
        var orf: Om1File = try .init(gpa);
        errdefer orf.deinit();
        return .{ .orf = orf, .gpa = gpa, .pool = try .init(gpa, io, .{ .argv = &.{ bench_options.helper, "--serve" }, .size = 1 }) };
    }

    pub fn run(c: *Om1Pool) void {
        var d = c.pool.decode(c.gpa, c.orf.file, null) catch unreachable;
        std.mem.doNotOptimizeAway(d.image.pixels.ptr);
        d.deinit(c.gpa);
    }

    pub fn deinit(c: *Om1Pool, gpa: Allocator) void {
        _ = gpa;
        c.pool.deinit();
        c.orf.deinit();
    }
};

/// A 20 MP picture like a photograph in its statistics: smooth fields with edges and grain,
/// so the encoders see runs, small differences and noise, not a gradient they would crush.
fn photoRaster(gpa: Allocator, comptime depth: codec.Raster.Depth) !codec.Raster.Owned {
    const n = @as(usize, width) * height * 3;
    var prng = std.Random.DefaultPrng.init(42);
    const rand = prng.random();
    const T = if (depth == .@"8") u8 else u16;
    const max: f32 = if (depth == .@"8") 255 else 65535;
    const samples = try gpa.alloc(T, n);
    errdefer gpa.free(samples);
    for (0..height) |y| {
        const fy: f32 = @floatFromInt(y);
        for (0..width) |x| {
            const fx: f32 = @floatFromInt(x);
            const field = 0.5 + 0.25 * @sin(fx / 230.0) + 0.2 * @cos(fy / 170.0 - fx / 410.0);
            const edge: f32 = if ((x / 300 + y / 200) % 2 == 0) 0.08 else 0;
            for (0..3) |c| {
                const grain = (rand.float(f32) - 0.5) * 0.02;
                const v = (field + edge + grain + 0.03 * @as(f32, @floatFromInt(c))) * max;
                samples[(y * width + x) * 3 + c] = @intFromFloat(std.math.clamp(v, 0, max));
            }
        }
    }
    return .{
        .width = width,
        .height = height,
        .channels = .rgb,
        .samples = if (depth == .@"8") .{ .@"8" = samples } else .{ .@"16" = samples },
    };
}

/// Encodes a 20 MP RGB picture into a writer that drops the bytes; the encoder's own memory is
/// part of the time, as it is in use.
fn Encode(comptime case_name: []const u8, comptime depth: codec.Raster.Depth, comptime encodeFn: fn (Allocator, std.Io, *std.Io.Writer, codec.Raster) anyerror!void) type {
    return struct {
        const Self = @This();
        pub const name = case_name;
        picture: codec.Raster.Owned,
        gpa: Allocator,
        io: std.Io,

        pub fn init(gpa: Allocator, io: std.Io) !Self {
            return .{ .picture = try photoRaster(gpa, depth), .gpa = gpa, .io = io };
        }

        pub fn run(c: *Self) void {
            var sink: std.Io.Writer.Discarding = .init(&.{});
            encodeFn(c.gpa, c.io, &sink.writer, c.picture.raster()) catch unreachable;
            std.mem.doNotOptimizeAway(sink.fullCount());
        }

        pub fn deinit(c: *Self, gpa: Allocator) void {
            c.picture.deinit(gpa);
        }
    };
}

fn pngDefault(gpa: Allocator, io: std.Io, w: *std.Io.Writer, r: codec.Raster) anyerror!void {
    try codec.png.encode(gpa, io, w, r, .{ .color = .srgb });
}

fn tiffDefault(gpa: Allocator, io: std.Io, w: *std.Io.Writer, r: codec.Raster) anyerror!void {
    try codec.tiff.encode(gpa, io, w, r, .{});
}

fn jpegDefault(gpa: Allocator, io: std.Io, w: *std.Io.Writer, r: codec.Raster) anyerror!void {
    try codec.jpeg.encode(gpa, io, w, r, .{});
}

fn jpegOneThread(gpa: Allocator, io: std.Io, w: *std.Io.Writer, r: codec.Raster) anyerror!void {
    try codec.jpeg.encode(gpa, io, w, r, .{ .threads = 1 });
}

fn webpDefault(gpa: Allocator, io: std.Io, w: *std.Io.Writer, r: codec.Raster) anyerror!void {
    try codec.webp.encode(gpa, io, w, r, .{});
}

/// WebP, lossless, all CPUs.
pub const WebpRgb8 = Encode("codec.webp_rgb8_20mp", .@"8", webpDefault);
fn webpLossy(gpa: Allocator, io: std.Io, w: *std.Io.Writer, r: codec.Raster) anyerror!void {
    try codec.webp.encode(gpa, io, w, r, .{ .quality = 90 });
}

/// The same with a quality of 90.
pub const WebpLossyRgb8 = Encode("codec.webp_lossy_rgb8_20mp", .@"8", webpLossy);
/// PNG, 16-bit RGB, default level, all CPUs: filtering, compression and checksums.
pub const PngRgb16 = Encode("codec.png_rgb16_20mp", .@"16", pngDefault);
/// The same for 8 bits.
pub const PngRgb8 = Encode("codec.png_rgb8_20mp", .@"8", pngDefault);
/// TIFF, 16-bit RGB, Deflate with the predictor, all CPUs.
pub const TiffRgb16 = Encode("codec.tiff_rgb16_20mp", .@"16", tiffDefault);
/// JPEG, 8-bit RGB, quality 90, 4:4:4, optimized tables, all CPUs.
pub const JpegRgb8 = Encode("codec.jpeg_rgb8_20mp", .@"8", jpegDefault);
/// The same on one thread.
pub const JpegRgb8One = Encode("codec.jpeg_rgb8_20mp_1t", .@"8", jpegOneThread);

/// Deflate at the default level on one thread: 16 MiB of filtered-photograph-like bytes (small
/// differences around zero with some noise), in segments as the PNG writer cuts them.
pub const DeflateDefault = struct {
    pub const name = "codec.deflate_default_16mib";
    data: []u8,
    out: []u8,
    scratch: *codec.deflate.Scratch,

    pub fn init(gpa: Allocator, io: std.Io) !DeflateDefault {
        _ = io;
        const data = try gpa.alloc(u8, 16 << 20);
        errdefer gpa.free(data);
        var prng = std.Random.DefaultPrng.init(7);
        const rand = prng.random();
        for (data, 0..) |*b, i| {
            const smooth: i32 = @intFromFloat(6 * @sin(@as(f32, @floatFromInt(i / 3)) / 90.0));
            b.* = @bitCast(@as(i8, @intCast(smooth + rand.intRangeAtMost(i32, -3, 3))));
        }
        const out = try gpa.alloc(u8, codec.deflate.boundSize(1 << 20));
        errdefer gpa.free(out);
        return .{ .data = data, .out = out, .scratch = try codec.deflate.Scratch.create(gpa) };
    }

    pub fn run(c: *DeflateDefault) void {
        const segment = 1 << 20;
        var total: usize = 0;
        var start: usize = 0;
        while (start < c.data.len) : (start += segment) {
            const from = start -| 32768;
            total += codec.deflate.compress(c.scratch, .default, c.out, c.data[from .. start + segment], start - from, false);
        }
        std.mem.doNotOptimizeAway(total);
    }

    pub fn deinit(c: *DeflateDefault, gpa: Allocator) void {
        gpa.free(c.data);
        gpa.free(c.out);
        c.scratch.destroy(gpa);
    }
};

/// The work a batch holds on the GPU cases' device, when not the device's own (`--gpu-batch-us`).
pub var gpu_batch_ns: ?u64 = null;

/// A device for the GPU cases; a machine with none skips them (`error.Unsupported`).
fn gpuContext(gpa: Allocator) !gpu.Context {
    var c = gpu.Context.init(gpa, .{ .validation = false }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return error.Unsupported,
        else => return e,
    };
    if (gpu_batch_ns) |ns| c.batch_ns = ns;
    return c;
}

const image_bytes = @as(usize, width) * height * @sizeOf(core.Pixel);

/// A 20 MP picture, host memory to device memory through the staging buffer.
pub const GpuUpload = struct {
    pub const name = "gpu.upload_20mp";
    context: gpu.Context,
    image: gpu.Image,
    host: []u8,

    pub fn init(gpa: Allocator, io: std.Io) !GpuUpload {
        _ = io;
        var context = try gpuContext(gpa);
        errdefer context.deinit();
        var image = try gpu.Image.init(&context, width, height);
        errdefer image.deinit(&context);
        const host = try gpa.alloc(u8, image_bytes);
        @memset(host, 1);
        return .{ .context = context, .image = image, .host = host };
    }

    pub fn run(c: *GpuUpload) void {
        c.context.upload(c.image.buffer, 0, c.host) catch unreachable;
    }

    pub fn deinit(c: *GpuUpload, gpa: Allocator) void {
        gpa.free(c.host);
        c.image.deinit(&c.context);
        c.context.deinit();
    }
};

/// A 20 MP picture, device memory to host memory.
pub const GpuDownload = struct {
    pub const name = "gpu.download_20mp";
    context: gpu.Context,
    image: gpu.Image,
    host: []u8,

    pub fn init(gpa: Allocator, io: std.Io) !GpuDownload {
        _ = io;
        var context = try gpuContext(gpa);
        errdefer context.deinit();
        var image = try gpu.Image.init(&context, width, height);
        errdefer image.deinit(&context);
        const host = try gpa.alloc(u8, image_bytes);
        @memset(host, 1);
        try context.upload(image.buffer, 0, host);
        return .{ .context = context, .image = image, .host = host };
    }

    pub fn run(c: *GpuDownload) void {
        c.context.download(c.image.buffer, 0, c.host) catch unreachable;
        std.mem.doNotOptimizeAway(c.host.ptr);
    }

    pub fn deinit(c: *GpuDownload, gpa: Allocator) void {
        gpa.free(c.host);
        c.image.deinit(&c.context);
        c.context.deinit();
    }
};

/// The exposure kernel over a 20 MP picture that is already on the device: submit, run, wait.
pub const GpuExposure = struct {
    pub const name = "gpu.exposure_20mp";
    context: gpu.Context,
    image: gpu.Image,
    kernel: gpu.Kernel,

    pub fn init(gpa: Allocator, io: std.Io) !GpuExposure {
        _ = io;
        var context = try gpuContext(gpa);
        errdefer context.deinit();
        var image = try gpu.Image.init(&context, width, height);
        errdefer image.deinit(&context);
        var kernel = try gpu.Kernel.init(&context, kernels.spirv.exposure, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.exposure.Push) });
        errdefer kernel.deinit(&context);
        try kernel.bind(&context, 0, &.{image.buffer});
        return .{ .context = context, .image = image, .kernel = kernel };
    }

    pub fn run(c: *GpuExposure) void {
        const count: u32 = width * height;
        const push: kernels.exposure.Push = .{ .factor = 1.0001, .count = count };
        c.kernel.dispatch(&c.context, std.mem.asBytes(&push), .{ (count + 63) / 64, 1, 1 }) catch unreachable;
    }

    pub fn deinit(c: *GpuExposure, gpa: Allocator) void {
        _ = gpa;
        c.kernel.deinit(&c.context);
        c.image.deinit(&c.context);
        c.context.deinit();
    }
};

/// A 20 MP sensor recording something with structure, and a calibration: what both developing
/// chains are timed on.
fn syntheticSensor(gpa: Allocator) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, @as(usize, width) * height);
    errdefer gpa.free(pixels);
    for (0..height) |y| for (0..width) |x| {
        const shade = (x * 3 + y * 5) % 3000;
        const edge: usize = if ((x / 64 + y / 64) % 2 == 0) 600 else 0;
        const noise = (x * 2654435761 ^ y * 40503) % 64;
        pixels[y * width + x] = @intCast(250 + shade + edge + noise);
    };
    const levels = try gpa.dupe(f32, &.{ 250, 250, 250, 250 });
    return .{
        .width = width,
        .height = height,
        .pixels = pixels,
        .cfa = .bayer("RGGB"),
        .black = .{ .rows = 2, .columns = 2, .levels = levels },
        .white = .{ 4095, 4095, 4095, 4095 },
        .active_area = .sized(width, height),
        .crop = .{ .x = 4, .y = 4, .width = width - 8, .height = height - 8 },
        .color = .{
            .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1.2, -0.1, -0.1, -0.2, 1.3, -0.1, 0, -0.2, 1.2 } }, null },
            .source = .file,
            .as_shot_neutral = .{ 0.55, 1, 0.7 },
        },
    };
}

/// The whole chain on the CPU, from the sensor's samples to sRGB-encoded values.
pub const DevelopCpu = struct {
    pub const name = "kernel.develop_20mp";
    sensor: raw.SensorImage,
    io: std.Io,

    pub fn init(gpa: Allocator, io: std.Io) !DevelopCpu {
        return .{ .sensor = try syntheticSensor(gpa), .io = io };
    }

    pub fn run(c: *DevelopCpu) void {
        var out = kernels.develop.develop(std.heap.page_allocator, c.io, c.sensor, .{}) catch unreachable;
        std.mem.doNotOptimizeAway(out.pixels.ptr);
        out.deinit(std.heap.page_allocator);
    }

    pub fn deinit(c: *DevelopCpu, gpa: Allocator) void {
        c.sensor.deinit(gpa);
    }
};

/// The same chain on the GPU to 8-bit RGB samples: raw samples up, six kernel stages and the
/// quantisation on the device, 60 MB of samples back.
pub const DevelopGpu = struct {
    pub const name = "gpu.render_20mp";
    sensor: raw.SensorImage,
    context: *gpu.Context,
    pipeline: gpu.Pipeline,
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !DevelopGpu {
        const context = try gpa.create(gpu.Context);
        errdefer gpa.destroy(context);
        context.* = try gpuContext(gpa);
        errdefer context.deinit();
        var pipeline = try gpu.Pipeline.init(context, io);
        errdefer pipeline.deinit();
        return .{ .sensor = try syntheticSensor(gpa), .context = context, .pipeline = pipeline, .gpa = gpa };
    }

    pub fn run(c: *DevelopGpu) void {
        var out = c.pipeline.render(std.heap.page_allocator, c.sensor, .{}, .@"8", .rgb) catch unreachable;
        std.mem.doNotOptimizeAway(out.samples.@"8".ptr);
        out.deinit(std.heap.page_allocator);
    }

    pub fn deinit(c: *DevelopGpu, gpa: Allocator) void {
        c.sensor.deinit(gpa);
        c.pipeline.deinit();
        c.context.deinit();
        gpa.destroy(c.context);
    }
};

/// The tones of a developed 20 MP picture (16-bit): what `analyze` measures.
pub const AnalysisTones = struct {
    pub const name = "analysis.tones_rgb16_20mp";
    picture: codec.Raster.Owned,
    gpa: Allocator,
    io: std.Io,

    pub fn init(gpa: Allocator, io: std.Io) !AnalysisTones {
        return .{ .picture = try photoRaster(gpa, .@"16"), .gpa = gpa, .io = io };
    }

    pub fn run(c: *AnalysisTones) void {
        const t = analysis.tones.measure(c.gpa, c.io, c.picture.raster()) catch unreachable;
        std.mem.doNotOptimizeAway(t.mean);
    }

    pub fn deinit(c: *AnalysisTones, gpa: Allocator) void {
        c.picture.deinit(gpa);
    }
};

/// ΔE 2000 of every pixel of two 20 MP pictures (16-bit), with the difference picture: what
/// `compare` measures.
pub const AnalysisCompare = struct {
    pub const name = "analysis.compare_rgb16_20mp";
    a: codec.Raster.Owned,
    b: codec.Raster.Owned,
    heat: []u8,
    gpa: Allocator,
    io: std.Io,

    pub fn init(gpa: Allocator, io: std.Io) !AnalysisCompare {
        var a = try photoRaster(gpa, .@"16");
        errdefer a.deinit(gpa);
        var b = try photoRaster(gpa, .@"16");
        errdefer b.deinit(gpa);
        // A brighter second picture: every pixel differs.
        for (b.samples.@"16") |*v| v.* +|= 3000;
        const heat = try gpa.alloc(u8, @as(usize, width) * height * 3);
        return .{ .a = a, .b = b, .heat = heat, .gpa = gpa, .io = io };
    }

    pub fn run(c: *AnalysisCompare) void {
        const r = analysis.difference.compare(c.gpa, c.io, c.a.raster(), c.b.raster(), .{}, c.heat) catch unreachable;
        std.mem.doNotOptimizeAway(r.mean);
    }

    pub fn deinit(c: *AnalysisCompare, gpa: Allocator) void {
        c.a.deinit(gpa);
        c.b.deinit(gpa);
        gpa.free(c.heat);
    }
};

/// The 95 printable ASCII glyphs of IBM Plex Sans read and drawn at 13 px: what a glyph
/// missing from the cache costs.
pub const FontRaster = struct {
    pub const name = "font.raster_ascii_13px";
    face: font.Font,
    ids: [95]font.GlyphId,
    outline: font.Outline = .{},
    rasterizer: font.raster.Rasterizer = .{},
    gpa: Allocator,

    pub fn init(gpa: Allocator, io: std.Io) !FontRaster {
        _ = io;
        const face = try font.Font.init(font.plex.regular);
        var ids: [95]font.GlyphId = undefined;
        for (&ids, 0x20..) |*id, cp| id.* = face.glyphIndex(@intCast(cp));
        return .{ .face = face, .ids = ids, .gpa = gpa };
    }

    pub fn run(c: *FontRaster) void {
        var ink: u32 = 0;
        const px_per_unit = c.face.scaleFor(13);
        for (c.ids, 0..) |id, i| {
            c.face.outline(c.gpa, id, &c.outline) catch unreachable;
            const b = c.rasterizer.render(c.gpa, c.outline.contours(), px_per_unit, @as(f32, @floatFromInt(i % 4)) / 4) catch unreachable;
            if (b.pixels.len > 0) ink +%= b.pixels[b.pixels.len / 2];
        }
        std.mem.doNotOptimizeAway(ink);
    }

    pub fn deinit(c: *FontRaster, gpa: Allocator) void {
        c.outline.deinit(gpa);
        c.rasterizer.deinit(gpa);
    }
};

/// A thousand characters of interface text laid out with kerning: characters to glyphs,
/// advances, pair adjustments.
pub const FontLayout = struct {
    pub const name = "font.layout_1k_chars";
    face: font.Font,
    text: []u8,

    pub fn init(gpa: Allocator, io: std.Io) !FontLayout {
        _ = io;
        const line = "Esposizione +0,37 EV · Bilanciamento del bianco: Luce diurna (5500 K) — più è già. AVATAR Wavy Toy LT ";
        const text = try gpa.alloc(u8, 1000);
        for (text, 0..) |*b, i| b.* = line[i % line.len];
        // Never cut a character in two at the end.
        var end: usize = text.len;
        while (end > 0 and text[end - 1] & 0x80 != 0) end -= 1;
        @memset(text[end..], ' ');
        return .{ .face = try font.Font.init(font.plex.regular), .text = text };
    }

    pub fn run(c: *FontLayout) void {
        std.mem.doNotOptimizeAway(font.layout.width(&c.face, 13, c.text));
    }

    pub fn deinit(c: *FontLayout, gpa: Allocator) void {
        gpa.free(c.text);
    }
};

/// A frame of interface on the CPU, 1280 × 800: panels, 200 rounded rectangles, 40 lines of
/// text (glyphs already in the atlas), 64 lines and a 900 × 600 picture, sorted into tiles and
/// drawn.
pub const RenderUiCpu = struct {
    pub const name = "render.ui_cpu_1280x800";
    renderer: render.Renderer,
    face: *font.Font,
    picture: render.Renderer.Image,
    pixels: []u32,

    pub fn init(gpa: Allocator, io: std.Io) !RenderUiCpu {
        const face = try gpa.create(font.Font);
        errdefer gpa.destroy(face);
        face.* = try font.Font.init(font.plex.regular);
        var r = try render.Renderer.init(gpa, io, .{});
        errdefer r.deinit();
        const pic = try gpa.alloc(u32, 900 * 600);
        defer gpa.free(pic);
        for (pic, 0..) |*p, i| p.* = 0xff000000 | @as(u32, @truncate(i *% 2654435761)) & 0xffffff;
        const picture = try r.addImage(900, 600, pic);
        const pixels = try gpa.alloc(u32, 1280 * 800);
        var c: RenderUiCpu = .{ .renderer = r, .face = face, .picture = picture, .pixels = pixels };
        // The first frame draws the glyphs.
        c.frame() catch unreachable;
        return c;
    }

    fn frame(c: *RenderUiCpu) !void {
        const r = &c.renderer;
        r.begin(.{ .cpu = .{ .pixels = c.pixels, .width = 1280, .height = 800, .stride = 1280 } }, 0x262626);
        try r.rect(.{ .x0 = 0, .y0 = 0, .x1 = 1280, .y1 = 32 }, .{ .color = 0xff1e1e1e });
        try r.image(c.picture, null, 40, 100, 900, 600, 255);
        try r.rect(.{ .x0 = 980, .y0 = 32, .x1 = 1280, .y1 = 800 }, .{ .color = 0xff2d2d2d });
        for (0..200) |i| {
            const x: f32 = @floatFromInt(990 + (i % 4) * 70);
            const y: f32 = @floatFromInt(40 + (i / 4) * 15);
            try r.rect(.{ .x0 = x, .y0 = y + 0.5, .x1 = x + 62.5, .y1 = y + 6 }, .{ .color = 0xff404040, .radius = 3 });
        }
        for (0..40) |i| {
            const y: f32 = @floatFromInt(50 + i * 19);
            _ = try r.text(.{ .font = c.face, .id = 0 }, 12, 996, y, "Esposizione +0,37 EV", 0xffdcdcdc);
        }
        for (0..64) |i| {
            const fi: f32 = @floatFromInt(i);
            try r.line(990 + fi * 4, 700 - fi, 994 + fi * 4, 702 - fi * 0.5, 1.5, 0xc0c8c8c8);
        }
        try r.end();
    }

    pub fn run(c: *RenderUiCpu) void {
        c.frame() catch unreachable;
        std.mem.doNotOptimizeAway(c.pixels[640 * 400]);
    }

    pub fn deinit(c: *RenderUiCpu, gpa: Allocator) void {
        c.renderer.deinit();
        gpa.destroy(c.face);
        gpa.free(c.pixels);
    }
};

/// A frame of the immediate-mode core: a sidebar of 12 panels, each a title and 8 rows of a
/// label, a value and a bar (601 elements, 204 lines of text measured), every row asked
/// for its interaction and its state; laid out, painted into a packet, hashed.
pub const UiFrame = struct {
    pub const name = "ui.frame_600_elements";
    fonts: *[2]font.Font,
    ui: bz_ui.Ui,

    pub fn init(gpa: Allocator, io: std.Io) !UiFrame {
        _ = io;
        const fonts = try gpa.create([2]font.Font);
        errdefer gpa.destroy(fonts);
        fonts.* = .{ try font.Font.init(font.plex.regular), try font.Font.init(font.plex.semibold) };
        const ui: bz_ui.Ui = .init(gpa, .{ .regular = &fonts[0], .semibold = &fonts[1] }, try .fromLogical(1280, 800, .one), .{});
        var c: UiFrame = .{ .fonts = fonts, .ui = ui };
        c.frame() catch unreachable;
        return c;
    }

    fn frame(c: *UiFrame) !void {
        const ui = &c.ui;
        try ui.begin(0);
        try ui.open(.none, .{ .width = .px(300), .height = .fill, .direction = .column, .padding = .all(16), .gap = 6, .clip = true, .fill = 0xff2d2d2d });
        for (0..12) |p| {
            try ui.open(ui.idIndex(@src(), p), .{ .width = .fill, .direction = .column, .gap = 4 });
            try ui.text(.none, .{ .str = .demo_panel }, .{ .weight = .semibold, .size = 14 });
            for (0..8) |row| {
                const id = ui.idIndex(@src(), row);
                const in = ui.interaction(id);
                const v = try ui.state(f32, id, 0.5);
                if (in.held) v.* += in.drag.x;
                try ui.open(id, .{ .width = .fill, .direction = .column, .hit = true, .fill = if (in.hovered) 0xff404040 else 0 });
                try ui.open(.none, .{ .width = .fill });
                try ui.text(.none, try ui.format(.demo_row, &.{try ui.print("{d}", .{row})}), .{ .size = 12 });
                try ui.leaf(.none, .{ .width = .fill });
                try ui.text(.none, .{ .data = try ui.print("{d:.2} EV", .{v.*}) }, .{ .size = 12 });
                ui.close();
                try ui.leaf(.none, .{ .width = .fill, .height = .px(4), .fill = 0xff8a8a8a, .radius = 2 });
                ui.close();
            }
            ui.close();
        }
        ui.close();
        _ = try ui.end();
    }

    pub fn run(c: *UiFrame) void {
        c.ui.requestFrame();
        c.frame() catch unreachable;
        std.mem.doNotOptimizeAway(c.ui.packet().len);
    }

    pub fn deinit(c: *UiFrame, gpa: Allocator) void {
        c.ui.deinit();
        gpa.destroy(c.fonts);
    }
};

/// A frame of widgets: a sidebar scrolled, 12 open sections each with its switch, 6 sliders, a
/// dropdown and a toggle; laid out, painted, hashed.
pub const UiWidgets = struct {
    pub const name = "ui.frame_widgets";
    fonts: *[2]font.Font,
    ui: bz_ui.Ui,
    values: [12][6]f32 = @splat(@splat(0.25)),
    on: [12]bool = @splat(true),
    choice: [12]usize = @splat(1),

    const options = [_]bz_ui.Label{ .{ .str = .wb_as_shot }, .{ .str = .wb_daylight }, .{ .str = .wb_cloudy } };

    pub fn init(gpa: Allocator, io: std.Io) !UiWidgets {
        _ = io;
        const fonts = try gpa.create([2]font.Font);
        errdefer gpa.destroy(fonts);
        fonts.* = .{ try font.Font.init(font.plex.regular), try font.Font.init(font.plex.semibold) };
        const ui: bz_ui.Ui = .init(gpa, .{ .regular = &fonts[0], .semibold = &fonts[1] }, try .fromLogical(1280, 800, .one), .{});
        var c: UiWidgets = .{ .fonts = fonts, .ui = ui };
        c.frame() catch unreachable;
        return c;
    }

    fn frame(c: *UiWidgets) !void {
        const ui = &c.ui;
        const w = bz_ui.widgets;
        try ui.begin(0);
        try ui.open(.none, .{ .width = .px(320), .height = .fill, .direction = .column, .padding = .all(10) });
        const sc = try w.scroll(ui, ui.id(@src()), .{ .gap = 4 });
        for (0..12) |p| {
            if (try w.section(ui, ui.idIndex(@src(), p), .{ .str = .module_exposure }, .{ .enabled = &c.on[p] })) {
                for (&c.values[p], 0..) |*v, i| _ = try w.slider(ui, ui.idIndex(@src(), p * 8 + i), v, .{ .min = -3, .max = 3, .origin = 0, .unit = "EV", .label = .{ .str = .param_exposure } });
                _ = try w.dropdown(ui, ui.idIndex(@src(), p), &options, &c.choice[p], .{});
                _ = try w.toggle(ui, ui.idIndex(@src(), p), &c.on[p], .{ .str = .param_reconstruct });
            }
        }
        try sc.end();
        ui.close();
        _ = try ui.end();
    }

    pub fn run(c: *UiWidgets) void {
        c.ui.requestFrame();
        c.frame() catch unreachable;
        std.mem.doNotOptimizeAway(c.ui.packet().len);
    }

    pub fn deinit(c: *UiWidgets, gpa: Allocator) void {
        c.ui.deinit();
        gpa.destroy(c.fonts);
    }
};

/// The window's shell: the title bar (logo, context, gear, window buttons) and the tab bar
/// (back, forward, the Library, five photos' tabs) over an empty workspace, laid out,
/// painted, hashed, and the title bar's regions for the platform.
pub const UiShell = struct {
    pub const name = "ui.frame_shell";
    fonts: *[2]font.Font,
    ui: bz_ui.Ui,
    shell: bz_ui.shell.Shell,

    pub fn init(gpa: Allocator, io: std.Io) !UiShell {
        _ = io;
        const fonts = try gpa.create([2]font.Font);
        errdefer gpa.destroy(fonts);
        fonts.* = .{ try font.Font.init(font.plex.regular), try font.Font.init(font.plex.semibold) };
        const ui: bz_ui.Ui = .init(gpa, .{ .regular = &fonts[0], .semibold = &fonts[1] }, try .fromLogical(1280, 800, .one), .{});
        var c: UiShell = .{ .fonts = fonts, .ui = ui, .shell = .init(gpa) };
        errdefer c.ui.deinit();
        errdefer c.shell.deinit();
        c.shell.context = .{ .data = "fotografia" };
        for ([_][]const u8{ "_8310007.ORF", "_8310012.ORF", "_8310015.ORF", "_8310021.ORF", "_8310030.ORF" }) |n| _ = try c.shell.tabs.add(n);
        c.frame() catch unreachable;
        return c;
    }

    fn frame(c: *UiShell) !void {
        const ui = &c.ui;
        try ui.begin(0);
        if (c.shell.id == .none) c.shell.id = ui.id(@src());
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        _ = try bz_ui.shell.bar(ui, &c.shell);
        try ui.leaf(.none, .{ .width = .fill, .height = .fill });
        try bz_ui.shell.sheets(ui, &c.shell);
        ui.close();
        _ = try ui.end();
        const chrome = bz_ui.shell.chrome(ui, &c.shell);
        std.mem.doNotOptimizeAway(chrome.hole_count);
    }

    pub fn run(c: *UiShell) void {
        c.ui.requestFrame();
        c.frame() catch unreachable;
        std.mem.doNotOptimizeAway(c.ui.packet().len);
    }

    pub fn deinit(c: *UiShell, gpa: Allocator) void {
        c.shell.deinit();
        c.ui.deinit();
        gpa.destroy(c.fonts);
    }
};

/// The scopes of a 1280 × 800 preview (about 1 MP, the screen's words): histogram, waveform,
/// parade, vectorscope.
pub const UiScopes = struct {
    pub const name = "ui.scopes_count_1mp";
    words: []u32,
    data: *bz_ui.scopes.Data,

    const across = 1280;
    const down = 800;

    pub fn init(gpa: Allocator, io: std.Io) !UiScopes {
        _ = io;
        const words = try gpa.alloc(u32, across * down);
        errdefer gpa.free(words);
        var rng: std.Random.DefaultPrng = .init(7);
        // A smooth picture with some noise, as a photo's words.
        for (words, 0..) |*w, i| {
            const x: u32 = @intCast(i % across);
            const y: u32 = @intCast(i / across);
            const n = rng.random().int(u8) & 15;
            w.* = (((x * 255 / across) +| n) & 0xff) << 16 | ((y * 255 / down) & 0xff) << 8 | ((128 + n) & 0xff);
        }
        return .{ .words = words, .data = try gpa.create(bz_ui.scopes.Data) };
    }

    pub fn run(c: *UiScopes) void {
        c.data.count(c.words, across, down);
        std.mem.doNotOptimizeAway(c.data.vector[64][64]);
    }

    pub fn deinit(c: *UiScopes, gpa: Allocator) void {
        gpa.free(c.words);
        gpa.destroy(c.data);
    }
};
