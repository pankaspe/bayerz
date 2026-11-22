//! Netpbm binary images with 16-bit samples: PGM (P5, one channel) and PPM (P6, three).
//! The simplest lossless format every image tool reads; Bayerz writes raw sensor data in it.
//! Samples are 8 or 16 bits; the 16-bit form is the one `write` takes.

const std = @import("std");
const Writer = std.Io.Writer;
const Raster = @import("Raster.zig");

pub const Error = error{
    /// Not 1 or 3 channels, a size of 0, or fewer samples than the size says.
    Unsupported,
    /// A sample above `maxval`.
    SampleTooLarge,
} || Writer.Error;

/// Writes `width * height * channels` samples, row by row. `maxval` (256 to 65535) is the
/// value the format takes as full scale; it sets 2 bytes per sample, big-endian.
pub fn write(w: *Writer, width: u32, height: u32, channels: u8, maxval: u16, samples: []const u16) Error!void {
    if (width == 0 or height == 0 or maxval < 256) return error.Unsupported;
    const magic = switch (channels) {
        1 => "P5",
        3 => "P6",
        else => return error.Unsupported,
    };
    if (samples.len != @as(u64, width) * height * channels) return error.Unsupported;
    try w.print("{s}\n{d} {d}\n{d}\n", .{ magic, width, height, maxval });
    // Converted a chunk at a time: one write per chunk, not per sample.
    var buf: [4096]u8 = undefined;
    var k: usize = 0;
    while (k < samples.len) {
        const n: usize = @min(samples.len - k, buf.len / 2); // @min alone narrows to u12
        for (samples[k..][0..n], 0..) |v, i| {
            if (v > maxval) return error.SampleTooLarge;
            std.mem.writeInt(u16, buf[i * 2 ..][0..2], v, .big);
        }
        try w.writeAll(buf[0 .. n * 2]);
        k += n;
    }
}

/// A `Raster` of either depth: 8-bit samples as maxval 255, 16-bit as 65535.
pub fn writeRaster(w: *Writer, r: Raster) Error!void {
    r.validate() catch return error.Unsupported;
    switch (r.samples) {
        .@"16" => |s| try write(w, r.width, r.height, @intCast(r.channels.count()), 65535, s),
        .@"8" => |s| {
            try w.print("{s}\n{d} {d}\n255\n", .{ if (r.channels == .rgb) "P6" else "P5", r.width, r.height });
            try w.writeAll(s);
        },
    }
}

/// The smallest `2^k - 1` that holds `largest`, at least 511 (so samples always take 2 bytes).
pub fn maxvalFor(largest: u16) u16 {
    const bits = @max(9, 16 - @as(u5, @intCast(@clz(largest))));
    return @intCast((@as(u32, 1) << bits) - 1);
}

const testing = std.testing;

test "a 16-bit PGM and PPM, byte for byte" {
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try write(&out.writer, 2, 1, 1, 4095, &.{ 0x0102, 0x0fff });
    try testing.expectEqualSlices(u8, "P5\n2 1\n4095\n\x01\x02\x0f\xff", out.written());

    out.clearRetainingCapacity();
    try write(&out.writer, 1, 1, 3, 65535, &.{ 1, 2, 0xffff });
    try testing.expectEqualSlices(u8, "P6\n1 1\n65535\n\x00\x01\x00\x02\xff\xff", out.written());
}

test "a raster of either depth" {
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try writeRaster(&out.writer, .{ .width = 2, .height = 1, .channels = .grey, .samples = .{ .@"8" = &.{ 7, 255 } } });
    try testing.expectEqualSlices(u8, "P5\n2 1\n255\n\x07\xff", out.written());
    out.clearRetainingCapacity();
    try writeRaster(&out.writer, .{ .width = 1, .height = 1, .channels = .rgb, .samples = .{ .@"16" = &.{ 1, 2, 0xffff } } });
    try testing.expectEqualSlices(u8, "P6\n1 1\n65535\n\x00\x01\x00\x02\xff\xff", out.written());
    try testing.expectError(error.Unsupported, writeRaster(&out.writer, .{ .width = 3, .height = 1, .channels = .grey, .samples = .{ .@"8" = &.{1} } }));
}

test "more samples than one chunk" {
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    var samples: [5000]u16 = undefined;
    for (&samples, 0..) |*s, k| s.* = @intCast(k);
    try write(&out.writer, 100, 50, 1, 8191, &samples);
    const body = out.written()["P5\n100 50\n8191\n".len..];
    try testing.expectEqual(10000, body.len);
    for (samples, 0..) |s, k| try testing.expectEqual(s, std.mem.readInt(u16, body[k * 2 ..][0..2], .big));
}

test "refused" {
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try testing.expectError(error.Unsupported, write(&out.writer, 1, 1, 4, 4095, &.{ 1, 2, 3, 4 }));
    try testing.expectError(error.Unsupported, write(&out.writer, 0, 1, 1, 4095, &.{}));
    try testing.expectError(error.Unsupported, write(&out.writer, 2, 1, 1, 4095, &.{1}));
    try testing.expectError(error.Unsupported, write(&out.writer, 1, 1, 1, 255, &.{1}));
    try testing.expectError(error.SampleTooLarge, write(&out.writer, 1, 1, 1, 4095, &.{4096}));
}

test maxvalFor {
    try testing.expectEqual(511, maxvalFor(0));
    try testing.expectEqual(511, maxvalFor(300));
    try testing.expectEqual(4095, maxvalFor(4095));
    try testing.expectEqual(8191, maxvalFor(4096));
    try testing.expectEqual(16383, maxvalFor(15000));
    try testing.expectEqual(65535, maxvalFor(65535));
}
