//! A finished picture ready to be written: 8 or 16 bits per sample, one (grey), three (RGB)
//! or four (CMYK, 0 no ink) channels, rows packed one after the other. Every encoder takes this and writes every
//! combination. Samples are display-referred (encoded) values: 0 is black, the maximum white.
//! 16-bit samples are native-endian `u16`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Raster = @This();

pub const Channels = enum(u8) {
    grey = 1,
    rgb = 3,
    /// Cyan, magenta, yellow, black: what PNG cannot hold.
    cmyk = 4,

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
/// of the given depth, turned by `orientation` so the result stands upright (its size is the
/// image's, swapped for a quarter turn). Values outside [0, 1] and NaN are clamped (NaN becomes
/// 0). For `.grey` the channels are weighed with Rec. 709 luma (on the encoded values). The
/// last lane is ignored, except by `.cmyk` (it holds black). Free with `Owned.deinit`.
pub fn quantize(gpa: Allocator, io: std.Io, image: core.Image, bits: Depth, channels: Channels, orientation: core.Orientation) QuantizeError!Owned {
    const n_channels = channels.count();
    const size = orientation.size(image.width, image.height);
    const count = @as(usize, size[0]) * size[1] * n_channels;
    var owned: Owned = .{ .width = size[0], .height = size[1], .channels = channels, .samples = switch (bits) {
        .@"8" => .{ .@"8" = try gpa.alloc(u8, count) },
        .@"16" => .{ .@"16" = try gpa.alloc(u16, count) },
    } };
    errdefer owned.deinit(gpa);
    const Ctx = struct {
        image: core.Image,
        owned: *Owned,
        channels: usize,
        orientation: core.Orientation,

        /// The samples of `p` at pixel `at` of the output.
        inline fn put(c: *const @This(), comptime tag: Depth, dst: anytype, at: usize, p: core.Pixel) void {
            const T = @typeInfo(@TypeOf(dst)).pointer.child;
            const full: f32 = if (tag == .@"8") 255 else 65535;
            const v = core.quantize.scaled(p, full);
            if (c.channels == 4) {
                inline for (0..4) |k| dst[at * 4 + k] = @intFromFloat(v[k]);
            } else if (c.channels == 3) {
                dst[at * 3 + 0] = @intFromFloat(v[0]);
                dst[at * 3 + 1] = @intFromFloat(v[1]);
                dst[at * 3 + 2] = @intFromFloat(v[2]);
            } else {
                // Luma of the clamped values; the +0.5 is already in `v`.
                dst[at] = @as(T, @intFromFloat(core.quantize.luma(v)));
            }
        }

        fn run(c: *const @This(), begin: usize, end: usize) void {
            const w = c.image.width;
            const h = c.image.height;
            const out_w: usize = c.orientation.size(w, h)[0];
            switch (c.owned.samples) {
                inline else => |dst, tag| {
                    if (!c.orientation.swapsAxes()) {
                        for (begin..end) |y| {
                            const px = c.image.row(@intCast(y));
                            for (px, 0..) |p, x| {
                                const to = c.orientation.map(@intCast(x), @intCast(y), w, h);
                                c.put(tag, dst, @as(usize, to[1]) * out_w + to[0], p);
                            }
                        }
                    } else {
                        // A quarter turn writes down columns: take the band's rows a pixel
                        // column at a time, so each step lands next to the last one.
                        for (0..w) |x| {
                            for (begin..end) |y| {
                                const to = c.orientation.map(@intCast(x), @intCast(y), w, h);
                                c.put(tag, dst, @as(usize, to[1]) * out_w + to[0], c.image.row(@intCast(y))[x]);
                            }
                        }
                    }
                },
            }
        }
    };
    const ctx: Ctx = .{ .image = image, .owned = &owned, .channels = n_channels, .orientation = orientation };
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

    var rgb8 = try quantize(testing.allocator, testing.io, img, .@"8", .rgb, .normal);
    defer rgb8.deinit(testing.allocator);
    try testing.expectEqualSlices(u8, &.{ 0, 128, 255, 0, 255, 0, 255, 255, 255 }, rgb8.samples.@"8");

    var rgb16 = try quantize(testing.allocator, testing.io, img, .@"16", .rgb, .normal);
    defer rgb16.deinit(testing.allocator);
    try testing.expectEqualSlices(u16, &.{ 0, 32768, 65535, 0, 65535, 0, 65535, 65535, 65535 }, rgb16.samples.@"16");
    try rgb16.raster().validate();

    var grey = try quantize(testing.allocator, testing.io, img, .@"8", .grey, .normal);
    defer grey.deinit(testing.allocator);
    // 0.7152 * 0.5 + 0.0722 = 0.4298 -> 110; 0.7152 -> 182; white stays white.
    try testing.expectEqualSlices(u8, &.{ 110, 182, 255 }, grey.samples.@"8");
}

test "quantize turns the picture upright, every orientation, wide enough to be cut in bands" {
    // 40 x 33 pixels whose red value is the column, green the row: any misplaced pixel shows.
    const w = 40;
    const h = 33;
    var img = try core.Image.init(testing.allocator, w, h);
    defer img.deinit(testing.allocator);
    for (0..h) |y| for (0..w) |x| {
        img.row(@intCast(y))[x] = .{ @as(f32, @floatFromInt(x)) / 255.0, @as(f32, @floatFromInt(y)) / 255.0, 0, 1 };
    };
    for (std.enums.values(core.Orientation)) |o| {
        var out = try quantize(testing.allocator, testing.io, img, .@"8", .rgb, o);
        defer out.deinit(testing.allocator);
        const size = o.size(w, h);
        try testing.expectEqual(size[0], out.width);
        try testing.expectEqual(size[1], out.height);
        try out.raster().validate();
        for (0..h) |y| for (0..w) |x| {
            const to = o.map(@intCast(x), @intCast(y), w, h);
            const at = (@as(usize, to[1]) * out.width + to[0]) * 3;
            try testing.expectEqual(@as(u8, @intCast(x)), out.samples.@"8"[at]);
            try testing.expectEqual(@as(u8, @intCast(y)), out.samples.@"8"[at + 1]);
        };
    }
}
