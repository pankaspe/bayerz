//! Benchmark cases. Each case is a type with:
//!   `name: []const u8`, `init(gpa) !Case`, `run(*Case) void`, `deinit(*Case, gpa) void`.
//! `run` is the measured part and must keep its result observable (`doNotOptimizeAway`).

const std = @import("std");
const Allocator = std.mem.Allocator;

/// All cases, in report order.
pub const all = .{ Copy64MiB, ScaleRgbaF32 };

/// Memory bandwidth calibration: tells a slower machine state apart from a code regression.
pub const Copy64MiB = struct {
    pub const name = "calibration.copy_64mib";
    src: []u8,
    dst: []u8,

    pub fn init(gpa: Allocator) !Copy64MiB {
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

/// One RGBA f32 multiply per pixel over a 20 MP image, single thread: the floor every
/// per-pixel CPU kernel is measured against.
pub const ScaleRgbaF32 = struct {
    pub const name = "kernel.scale_rgba_f32_20mp";
    pixels: []@Vector(4, f32),

    pub fn init(gpa: Allocator) !ScaleRgbaF32 {
        const pixels = try gpa.alloc(@Vector(4, f32), 5184 * 3888);
        @memset(pixels, @splat(0.5));
        return .{ .pixels = pixels };
    }

    pub fn run(c: *ScaleRgbaF32) void {
        const gain: @Vector(4, f32) = .{ 1.0001, 1.0001, 1.0001, 1.0 };
        for (c.pixels) |*p| p.* *= gain;
        std.mem.doNotOptimizeAway(c.pixels.ptr);
    }

    pub fn deinit(c: *ScaleRgbaF32, gpa: Allocator) void {
        gpa.free(c.pixels);
    }
};
