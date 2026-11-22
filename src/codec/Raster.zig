//! A finished picture ready to be written: 8 or 16 bits per sample, one (grey) or three (RGB)
//! channels, rows packed one after the other. Every encoder takes this and writes every
//! combination. Samples are display-referred (encoded) values: 0 is black, the maximum white.
//! 16-bit samples are native-endian `u16`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Raster = @This();

pub const Channels = enum(u8) {
    grey = 1,
    rgb = 3,

    pub fn count(c: Channels) usize {
        return @backingInt(c);
    }
};

pub const Depth = enum(u8) { @"8" = 8, @"16" = 16 };

pub const Samples = union(Depth) {
    @"8": []const u8,
    @"16": []const u16,
};

/// Why a raster cannot be written.
pub const Error = error{
    /// A size of 0 or over the limits, or a sample count that does not match the size.
    InvalidRaster,
};

width: u32,
height: u32,
channels: Channels,
samples: Samples,

/// Checks that the size is within `core.limits` and matches the samples.
pub fn validate(r: Raster) Error!void {
    if (r.width == 0 or r.height == 0) return error.InvalidRaster;
    if (r.width > core.limits.max_dimension or r.height > core.limits.max_dimension) return error.InvalidRaster;
    const pixels = @as(u64, r.width) * r.height;
    if (pixels > core.limits.max_pixels) return error.InvalidRaster;
    const expected = pixels * r.channels.count();
    const actual: u64 = switch (r.samples) {
        inline else => |s| s.len,
    };
    if (actual != expected) return error.InvalidRaster;
}

pub fn depth(r: Raster) Depth {
    return r.samples;
}

/// Samples in one row.
pub fn rowSamples(r: Raster) usize {
    return @as(usize, r.width) * r.channels.count();
}

/// Bytes of one row as stored (16-bit samples count twice).
pub fn rowBytes(r: Raster) usize {
    return r.rowSamples() * switch (r.samples) {
        .@"8" => @as(usize, 1),
        .@"16" => 2,
    };
}

/// A raster that owns its samples.
pub const Owned = struct {
    width: u32,
    height: u32,
    channels: Channels,
    samples: union(Depth) { @"8": []u8, @"16": []u16 },

    pub fn raster(o: Owned) Raster {
        return .{ .width = o.width, .height = o.height, .channels = o.channels, .samples = switch (o.samples) {
            .@"8" => |s| .{ .@"8" = s },
            .@"16" => |s| .{ .@"16" = s },
        } };
    }

    pub fn deinit(o: *Owned, gpa: Allocator) void {
        switch (o.samples) {
            inline else => |s| gpa.free(s),
        }
        o.* = undefined;
    }
};

pub const QuantizeError = error{ InvalidRaster, OutOfMemory, Canceled };

/// Rounds an image of encoded values in [0, 1] (what `kernels.agx` gives) to whole samples
/// of the given depth. Values outside [0, 1] and NaN are clamped (NaN becomes 0). For
/// `.grey` the channels are weighed with Rec. 709 luma (on the encoded values). The alpha lane is
/// ignored. Free with `Owned.deinit`.
pub fn quantize(gpa: Allocator, io: std.Io, image: core.Image, bits: Depth, channels: Channels) QuantizeError!Owned {
    const n_channels = channels.count();
    const count = @as(usize, image.width) * image.height * n_channels;
    var owned: Owned = .{ .width = image.width, .height = image.height, .channels = channels, .samples = switch (bits) {
        .@"8" => .{ .@"8" = try gpa.alloc(u8, count) },
        .@"16" => .{ .@"16" = try gpa.alloc(u16, count) },
    } };
    errdefer owned.deinit(gpa);
    const Ctx = struct {
        image: core.Image,
        owned: *Owned,
        channels: usize,
        fn run(c: *const @This(), begin: usize, end: usize) void {
            for (begin..end) |y| {
                const px = c.image.row(@intCast(y));
                const base = y * px.len * c.channels;
                switch (c.owned.samples) {
                    inline else => |dst, tag| {
                        const T = @typeInfo(@TypeOf(dst)).pointer.child;
                        const full: f32 = if (tag == .@"8") 255 else 65535;
                        for (px, 0..) |p, x| {
                            const v = @min(@max(p, core.simd.splat(0)), core.simd.splat(1)) * core.simd.splat(full) + core.simd.splat(0.5);
                            if (c.channels == 3) {
                                dst[base + x * 3 + 0] = @intFromFloat(v[0]);
                                dst[base + x * 3 + 1] = @intFromFloat(v[1]);
                                dst[base + x * 3 + 2] = @intFromFloat(v[2]);
                            } else {
                                // Luma of the clamped values; the +0.5 is already in `v`.
                                const luma = (v[0] - 0.5) * 0.2126 + (v[1] - 0.5) * 0.7152 + (v[2] - 0.5) * 0.0722 + 0.5;
                                dst[base + x] = @as(T, @intFromFloat(luma));
                            }
                        }
                    },
                }
            }
        }
    };
    const ctx: Ctx = .{ .image = image, .owned = &owned, .channels = n_channels };
    try core.parallel.forRange(io, image.height, core.parallel.suggestGrain(core.parallel.cpuCount(), image.height, 16), &ctx, Ctx.run);
    return owned;
}

const testing = std.testing;

test "validate" {
    const ok: Raster = .{ .width = 2, .height = 1, .channels = .rgb, .samples = .{ .@"8" = &.{ 1, 2, 3, 4, 5, 6 } } };
    try ok.validate();
    var bad = ok;
    bad.width = 3;
    try testing.expectError(error.InvalidRaster, bad.validate());
    bad = ok;
    bad.height = 0;
    try testing.expectError(error.InvalidRaster, bad.validate());
    bad = ok;
    bad.width = core.limits.max_dimension + 1;
    try testing.expectError(error.InvalidRaster, bad.validate());
    try testing.expectEqual(6, ok.rowBytes());
}

test "quantize rounds, clamps and weighs" {
    var img = try core.Image.init(testing.allocator, 3, 1);
    defer img.deinit(testing.allocator);
    img.pixels[0] = .{ 0, 0.5, 1, 1 };
    img.pixels[1] = .{ -3, 7, std.math.nan(f32), 0 };
    img.pixels[2] = .{ 1, 1, 1, 0 };

    var rgb8 = try quantize(testing.allocator, testing.io, img, .@"8", .rgb);
    defer rgb8.deinit(testing.allocator);
    try testing.expectEqualSlices(u8, &.{ 0, 128, 255, 0, 255, 0, 255, 255, 255 }, rgb8.samples.@"8");

    var rgb16 = try quantize(testing.allocator, testing.io, img, .@"16", .rgb);
    defer rgb16.deinit(testing.allocator);
    try testing.expectEqualSlices(u16, &.{ 0, 32768, 65535, 0, 65535, 0, 65535, 65535, 65535 }, rgb16.samples.@"16");
    try rgb16.raster().validate();

    var grey = try quantize(testing.allocator, testing.io, img, .@"8", .grey);
    defer grey.deinit(testing.allocator);
    // 0.7152 * 0.5 + 0.0722 = 0.4298 -> 110; 0.7152 -> 182; white stays white.
    try testing.expectEqualSlices(u8, &.{ 110, 182, 255 }, grey.samples.@"8");
}
