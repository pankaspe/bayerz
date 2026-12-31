const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const codec = @import("bz_codec");
const picture = @import("../tiff_picture.zig");
const Metadata = @import("../Metadata.zig");
const Tiff = @import("../Tiff.zig");
const builders = @import("../testing.zig");
const tag = Tiff.tag;

/// 45 × 35 pictures written by libtiff, and the checksum of the pixels ImageMagick reads.
const samples = [_]struct { name: []const u8, bytes: []const u8, crc: u32 }{
    .{ .name = "lzw", .bytes = @embedFile("tiff/lzw.tif"), .crc = 0x1eb07dd6 },
    .{ .name = "packbits", .bytes = @embedFile("tiff/packbits.tif"), .crc = 0x1eb07dd6 },
    .{ .name = "tiles", .bytes = @embedFile("tiff/tiles.tif"), .crc = 0x1eb07dd6 },
    .{ .name = "apart", .bytes = @embedFile("tiff/apart.tif"), .crc = 0x1eb07dd6 },
    .{ .name = "jpeg", .bytes = @embedFile("tiff/jpeg.tif"), .crc = 0x0d0eb931 },
    .{ .name = "float", .bytes = @embedFile("tiff/float.tif"), .crc = 0x20d3eea0 },
    .{ .name = "words_be", .bytes = @embedFile("tiff/words_be.tif"), .crc = 0x20d3eea0 },
    .{ .name = "palette", .bytes = @embedFile("tiff/palette.tif"), .crc = 0xf1777e76 },
    .{ .name = "bits", .bytes = @embedFile("tiff/bits.tif"), .crc = 0xd49abfb0 },
    .{ .name = "turned", .bytes = @embedFile("tiff/turned.tif"), .crc = 0x95be48a4 },
};

test "the pixels another reader gives" {
    const gpa = testing.allocator;
    for (samples) |s| {
        errdefer std.debug.print("{s}\n", .{s.name});
        var p = try picture.decode(gpa, s.bytes, 0);
        defer p.deinit(gpa);
        try testing.expectEqual(45, p.width);
        try testing.expectEqual(35, p.height);
        try testing.expectEqual(s.crc, switch (p.samples) {
            .bytes => |b| std.hash.Crc32.hash(b),
            .words => |w| std.hash.Crc32.hash(std.mem.sliceAsBytes(w)),
        });
        try testing.expect(picture.isPicture(try .read(.init(s.bytes), null)));
        var small = try picture.decode(gpa, s.bytes, 10);
        defer small.deinit(gpa);
        try testing.expectEqual(12, small.width);
        try testing.expectEqual(9, small.height);
    }
}

test "what our writer writes comes back, with its profile" {
    const gpa = testing.allocator;
    const icc = try codec.icc.write(gpa, .ofBuiltin(.adobe_rgb));
    defer gpa.free(icc);
    var px: [70 * 41 * 3]u16 = undefined;
    for (&px, 0..) |*v, i| v.* = @truncate(i *% 40503);
    for ([_]codec.tiff.Compression{ .none, .deflate }) |c| {
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try codec.tiff.encode(gpa, testing.io, &out.writer, .{ .width = 70, .height = 41, .channels = .rgb, .samples = .{ .@"16" = &px } }, .{ .compression = c, .color = .{ .icc = .{ .data = icc } } });
        var p = try picture.decode(gpa, out.written(), 0);
        defer p.deinit(gpa);
        try testing.expectEqualSlices(u16, &px, p.samples.words);
        try testing.expectEqualSlices(u8, icc, (try picture.profile(out.written())).?);
    }
}

/// A plain TIFF of `data`, 2 × 1, with `more` fields.
fn plain(gpa: Allocator, photometric: u32, samples_: u32, bits: u32, data: []const u8, more: []const builders.TiffBuilder.Field) ![]u8 {
    var b: builders.TiffBuilder = try .init(gpa, .little, false);
    defer b.deinit();
    const at = try b.blob(data);
    var fields: std.ArrayList(builders.TiffBuilder.Field) = .empty;
    defer fields.deinit(gpa);
    try fields.appendSlice(gpa, &.{
        .{ .tag = tag.image_width, .value = .{ .shorts = &.{2} } },
        .{ .tag = tag.image_length, .value = .{ .shorts = &.{1} } },
        .{ .tag = tag.bits_per_sample, .value = .{ .shorts = &.{@intCast(bits)} } },
        .{ .tag = tag.photometric, .value = .{ .shorts = &.{@intCast(photometric)} } },
        .{ .tag = tag.strip_offsets, .value = .{ .longs = &.{@intCast(at)} } },
        .{ .tag = tag.samples_per_pixel, .value = .{ .shorts = &.{@intCast(samples_)} } },
    });
    try fields.appendSlice(gpa, more);
    b.setFirstIfd(try b.ifd(fields.items));
    return b.finish();
}

test "white at 0, colour already less by what shows through, whole numbers of 32 bits" {
    const gpa = testing.allocator;
    const Case = struct { photometric: u32, samples: u32, bits: u32, data: []const u8, more: []const builders.TiffBuilder.Field = &.{}, bytes: []const u8 = &.{}, words: []const u16 = &.{} };
    for ([_]Case{
        .{ .photometric = 0, .samples = 1, .bits = 8, .data = &.{ 0, 200 }, .bytes = &.{ 255, 255, 255, 55, 55, 55 } },
        .{ .photometric = 2, .samples = 4, .bits = 8, .data = &.{ 50, 0, 100, 128, 1, 2, 3, 255 }, .more = &.{.{ .tag = tag.extra_samples, .value = .{ .shorts = &.{1} } }}, .bytes = &.{ 177, 127, 227, 1, 2, 3 } },
        .{ .photometric = 2, .samples = 4, .bits = 8, .data = &.{ 100, 0, 200, 128, 1, 2, 3, 255 }, .more = &.{.{ .tag = tag.extra_samples, .value = .{ .shorts = &.{2} } }}, .bytes = &.{ 177, 127, 227, 1, 2, 3 } },
        // A sample beyond the colours that says nothing.
        .{ .photometric = 2, .samples = 4, .bits = 8, .data = &.{ 100, 0, 200, 128, 1, 2, 3, 255 }, .bytes = &.{ 100, 0, 200, 1, 2, 3 } },
        .{ .photometric = 1, .samples = 1, .bits = 32, .data = &.{ 0, 0, 1, 2, 9, 9, 0xff, 0xff }, .words = &.{ 0x0201, 0x0201, 0x0201, 0xffff, 0xffff, 0xffff } },
    }) |c| {
        const f = try plain(gpa, c.photometric, c.samples, c.bits, c.data, c.more);
        defer gpa.free(f);
        var p = try picture.decode(gpa, f, 0);
        defer p.deinit(gpa);
        switch (p.samples) {
            .bytes => |b| try testing.expectEqualSlices(u8, c.bytes, b),
            .words => |w| try testing.expectEqualSlices(u16, c.words, w),
        }
    }
    for ([_][2]u32{ .{ 5, 4 }, .{ 32803, 1 }, .{ 8, 3 } }) |x| {
        const f = try plain(gpa, x[0], x[1], 8, &.{ 0, 0, 0, 0, 0, 0, 0, 0 }, &.{});
        defer gpa.free(f);
        try testing.expectError(error.Unsupported, picture.decode(gpa, f, 0));
    }
}

test "a palette of sixteen bits, up to its lightest entries" {
    const gpa = testing.allocator;
    // The reds, the greens, then the blues of its two colours.
    const map: builders.TiffBuilder.Field = .{ .tag = tag.color_map, .value = .{ .shorts = &.{ 0, 65535, 128, 65408, 257, 65406 } } };
    const f = try plain(gpa, 3, 1, 1, &.{0x40}, &.{map});
    defer gpa.free(f);
    var p = try picture.decode(gpa, f, 0);
    defer p.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 1, 255, 255, 254 }, p.samples.bytes);
}

test "bytes written from their lowest bit" {
    const gpa = testing.allocator;
    const f = try plain(gpa, 1, 1, 8, &.{ 0x01, 0xd0 }, &.{.{ .tag = tag.fill_order, .value = .{ .shorts = &.{2} } }});
    defer gpa.free(f);
    var p = try picture.decode(gpa, f, 0);
    defer p.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 0x80, 0x80, 0x80, 0x0b, 0x0b, 0x0b }, p.samples.bytes);
}

test "a RAW built as a TIFF is not a finished picture" {
    const gpa = testing.allocator;
    const values: [16 * 16]u16 = @splat(100);
    const dng = try builders.dngFile(gpa, &values, .{ .width = 16, .height = 16 });
    defer gpa.free(dng);
    try testing.expect(!picture.isPicture(try Metadata.read(.init(dng), null)));
    const cfa = try plain(gpa, 32803, 1, 8, &.{ 0, 0 }, &.{});
    defer gpa.free(cfa);
    try testing.expect(!picture.isPicture(try Metadata.read(.init(cfa), null)));
    // A preview, the sensor's data elsewhere.
    const small = try plain(gpa, 1, 1, 8, &.{ 0, 0 }, &.{.{ .tag = tag.new_subfile_type, .value = .{ .longs = &.{1} } }});
    defer gpa.free(small);
    try testing.expect(!picture.isPicture(try Metadata.read(.init(small), null)));
}

test "a predictor left in a file that packs nothing is not used" {
    const gpa = testing.allocator;
    const f = try plain(gpa, 1, 1, 8, &.{ 10, 20 }, &.{.{ .tag = tag.predictor, .value = .{ .shorts = &.{2} } }});
    defer gpa.free(f);
    var p = try picture.decode(gpa, f, 0);
    defer p.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 10, 10, 10, 20, 20, 20 }, p.samples.bytes);
}

/// A TIFF of tiles, all of them `data`.
fn tiled(gpa: Allocator, width: u32, height: u32, side: u16, compression: u16, data: []const u8, count: usize) ![]u8 {
    var b: builders.TiffBuilder = try .init(gpa, .little, false);
    defer b.deinit();
    const at = try b.blob(data);
    const offsets = try gpa.alloc(u32, count);
    defer gpa.free(offsets);
    @memset(offsets, @intCast(at));
    b.setFirstIfd(try b.ifd(&.{
        .{ .tag = tag.image_width, .value = .{ .longs = &.{width} } },
        .{ .tag = tag.image_length, .value = .{ .longs = &.{height} } },
        .{ .tag = tag.bits_per_sample, .value = .{ .shorts = &.{8} } },
        .{ .tag = tag.compression, .value = .{ .shorts = &.{compression} } },
        .{ .tag = tag.photometric, .value = .{ .shorts = &.{1} } },
        .{ .tag = tag.samples_per_pixel, .value = .{ .shorts = &.{1} } },
        .{ .tag = tag.tile_width, .value = .{ .shorts = &.{side} } },
        .{ .tag = tag.tile_length, .value = .{ .shorts = &.{side} } },
        .{ .tag = tag.tile_offsets, .value = .{ .longs = offsets } },
    }));
    return b.finish();
}

test "tiles, and more of them than any writer makes" {
    const gpa = testing.allocator;
    const px: [16 * 16]u8 = @splat(9);
    const f = try tiled(gpa, 20, 16, 16, 1, &px, 2);
    defer gpa.free(f);
    var p = try picture.decode(gpa, f, 0);
    defer p.deinit(gpa);
    try testing.expectEqualSlices(u8, &@as([20 * 16 * 3]u8, @splat(9)), p.samples.bytes);
    const many = try tiled(gpa, 16384, 8192, 1, 5, &px, 1);
    defer gpa.free(many);
    try testing.expectError(error.Unsupported, picture.decode(testing.failing_allocator, many, 0));
}

fn decodeAny(gpa: Allocator, bytes: []const u8) !void {
    _ = picture.profile(bytes) catch null;
    // Sizes that take a while to fill are for the other tests.
    const t = try Tiff.open(.init(bytes), .{}, null);
    const i = try t.ifd(t.first_ifd, null);
    if ((i.int(tag.image_width) orelse 0) *| (i.int(tag.image_length) orelse 0) *| (i.int(tag.samples_per_pixel) orelse 1) > 1 << 18) return error.Unsupported;
    if ((i.int(tag.tile_width) orelse 0) > 1 << 12) return error.Unsupported;
    for ([_]u32{ 0, 16 }) |box| {
        var p = try picture.decode(gpa, bytes, box);
        p.deinit(gpa);
    }
}

test "a damaged or shortened file ends cleanly" {
    const gpa = testing.allocator;
    var prng = std.Random.DefaultPrng.init(7);
    for (samples) |s| {
        var n: usize = 0;
        while (n < s.bytes.len) : (n += 1 + s.bytes.len / 50) decodeAny(gpa, s.bytes[0..n]) catch |err| if (err == error.OutOfMemory) return err;
        const copy = try gpa.dupe(u8, s.bytes);
        defer gpa.free(copy);
        for (0..100) |k| {
            @memcpy(copy, s.bytes);
            // The directory is at the end: half of the times there.
            for (0..3) |_| copy[prng.random().intRangeLessThan(usize, if (k % 2 == 0) 8 else copy.len - 300, copy.len)] = prng.random().int(u8);
            decodeAny(gpa, copy) catch |err| if (err == error.OutOfMemory) return err;
        }
    }
}

test "allocation failures: TIFF picture" {
    for ([_]usize{ 0, 4, 8 }) |i| try core.testing.expectAllocationFailureSafe(decodeAny, samples[i].bytes);
}

test "fuzz: TIFF picture" {
    const gpa = testing.allocator;
    const px: [16 * 16]u8 = @splat(9);
    const tiles = try tiled(gpa, 20, 16, 16, 1, &px, 2);
    defer gpa.free(tiles);
    const packed_ = try codec.deflate.zlibCompress(gpa, .default, &.{ 0, 0, 0, 0, 0, 0, 63, 63 });
    defer gpa.free(packed_);
    const float = try plain(gpa, 1, 1, 32, packed_, &.{
        .{ .tag = tag.compression, .value = .{ .shorts = &.{8} } },
        .{ .tag = tag.sample_format, .value = .{ .shorts = &.{3} } },
        .{ .tag = tag.predictor, .value = .{ .shorts = &.{3} } },
    });
    defer gpa.free(float);
    // The longest of them is a JPEG in strips.
    try core.testing.fuzzParserUpTo(5500, decodeAny, &.{ tiles, float, samples[0].bytes, samples[1].bytes, samples[3].bytes, samples[4].bytes, samples[7].bytes, samples[8].bytes });
}
