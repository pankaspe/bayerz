//! Benchmark cases. Each case is a type with:
//!   `name: []const u8`, `init(gpa, io) !Case`, `run(*Case) void`, `deinit(*Case, gpa) void`.
//! `run` is the measured part and must keep its result observable (`doNotOptimizeAway`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");

/// All cases, in report order.
pub const all = .{ Copy64MiB, ScaleRgbaF32, ScaleRgbaF32Parallel, MatrixLog, MatrixLogParallel };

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

/// Memory-bound per-pixel case, one thread.
pub const ScaleRgbaF32 = PerPixel("kernel.scale_rgba_f32_20mp", scale, false);
/// Memory-bound per-pixel case, all threads.
pub const ScaleRgbaF32Parallel = PerPixel("kernel.scale_rgba_f32_20mp_mt", scale, true);
/// Arithmetic-bound per-pixel case, one thread.
pub const MatrixLog = PerPixel("kernel.matrix_log_20mp", matrixLog, false);
/// Arithmetic-bound per-pixel case, all threads.
pub const MatrixLogParallel = PerPixel("kernel.matrix_log_20mp_mt", matrixLog, true);
