//! Tests of `previews`: JPEGs found in IFDs and in the Olympus maker note, frame headers.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const ByteSource = @import("../ByteSource.zig");
const Tiff = @import("../Tiff.zig");
const Metadata = @import("../Metadata.zig");
const previews = @import("../previews.zig");
const raw_testing = @import("../testing.zig");
const Builder = raw_testing.TiffBuilder;
const T = Tiff.tag;

/// A JPEG's header: SOI, an APP0 segment, a frame header of type `sof`, then `tail`.
fn jpeg(comptime sof: u8, comptime width: u16, comptime height: u16, comptime tail: []const u8) []const u8 {
    const w: [2]u8 = comptime @bitCast(std.mem.nativeToBig(u16, width));
    const h: [2]u8 = comptime @bitCast(std.mem.nativeToBig(u16, height));
    return comptime "\xff\xd8" ++ "\xff\xe0\x00\x06JFIF" ++ "\xff" ++ [_]u8{sof} ++ "\x00\x11\x08" ++ h ++ w ++
        "\x03\x01\x22\x00\x02\x11\x01\x03\x11\x01" ++ tail ++ "\xff\xd9";
}

test "frame size: baseline and progressive; not lossless, not broken" {
    try testing.expectEqual([2]u16{ 640, 480 }, previews.frameSize(.init(jpeg(0xc0, 640, 480, ""))).?);
    try testing.expectEqual([2]u16{ 3200, 2400 }, previews.frameSize(.init(jpeg(0xc2, 3200, 2400, ""))).?);
    try testing.expectEqual([2]u16{ 1, 1 }, previews.frameSize(.init("\xff\xd8\xff\xff\xff\xc0\x00\x11\x08\x00\x01\x00\x01")).?); // fill bytes
    try testing.expectEqual(null, previews.frameSize(.init(jpeg(0xc3, 640, 480, "")))); // lossless
    try testing.expectEqual(null, previews.frameSize(.init(jpeg(0xc0, 0, 480, ""))));
    try testing.expectEqual(null, previews.frameSize(.init("\xff\xd8\xff\xda\x00\x02")));
    try testing.expectEqual(null, previews.frameSize(.init("\xff\xd8\xff\xe0\x00\x01")));
    try testing.expectEqual(null, previews.frameSize(.init("\xff\xd8\x00")));
    try testing.expectEqual(null, previews.frameSize(.init("GIF89a")));
    try testing.expectEqual(null, previews.frameSize(.init("")));
    // Cut anywhere: null or the size, never past the end.
    const full = jpeg(0xc0, 64, 32, "");
    for (0..full.len) |cut| _ = previews.frameSize(.init(full[0..cut]));
}

/// A TIFF with a JPEG strip in IFD0 (compression 6, as CR2), a thumbnail pair in IFD1, a
/// lossless JPEG strip and a JPEG preview in SubIFDs (compression 7, as DNG), and a duplicate.
fn fileWithPreviews(gpa: Allocator) ![]u8 {
    var b: Builder = try .init(gpa, .little, false);
    defer b.deinit();
    const big = try b.blob(jpeg(0xc0, 1600, 1200, "big"));
    const thumb = try b.blob(jpeg(0xc0, 160, 120, ""));
    const lossless = try b.blob(jpeg(0xc3, 4000, 3000, ""));
    const mid = try b.blob(jpeg(0xc2, 800, 600, "mid"));
    const raw_ifd = try b.ifd(&.{
        .{ .tag = T.compression, .value = .{ .shorts = &.{7} } },
        .{ .tag = T.photometric, .value = .{ .shorts = &.{32803} } }, // sensor data: skipped
        .{ .tag = T.strip_offsets, .value = .{ .longs = &.{@intCast(big)} } },
        .{ .tag = T.strip_byte_counts, .value = .{ .longs = &.{100} } },
    });
    const lossless_ifd = try b.ifd(&.{
        .{ .tag = T.compression, .value = .{ .shorts = &.{6} } },
        .{ .tag = T.strip_offsets, .value = .{ .longs = &.{@intCast(lossless)} } },
        .{ .tag = T.strip_byte_counts, .value = .{ .longs = &.{@intCast(jpeg(0xc3, 4000, 3000, "").len)} } },
    });
    const preview_ifd = try b.ifd(&.{
        .{ .tag = T.compression, .value = .{ .shorts = &.{7} } },
        .{ .tag = T.photometric, .value = .{ .shorts = &.{6} } },
        .{ .tag = T.strip_offsets, .value = .{ .longs = &.{@intCast(mid)} } },
        .{ .tag = T.strip_byte_counts, .value = .{ .longs = &.{@intCast(jpeg(0xc2, 800, 600, "mid").len)} } },
    });
    const ifd1 = try b.ifd(&.{
        .{ .tag = T.jpeg_interchange_format, .value = .{ .longs = &.{@intCast(thumb)} } },
        .{ .tag = T.jpeg_interchange_format_length, .value = .{ .longs = &.{@intCast(jpeg(0xc0, 160, 120, "").len)} } },
    });
    const ifd0 = try b.ifd(&.{
        .{ .tag = T.compression, .value = .{ .shorts = &.{6} } },
        .{ .tag = T.strip_offsets, .value = .{ .longs = &.{@intCast(big)} } },
        .{ .tag = T.strip_byte_counts, .value = .{ .longs = &.{@intCast(jpeg(0xc0, 1600, 1200, "big").len)} } },
        .{ .tag = T.sub_ifds, .value = .{ .ifds = &.{ raw_ifd, lossless_ifd, preview_ifd } } },
        .{ .tag = T.jpeg_interchange_format, .value = .{ .longs = &.{@intCast(big)} } }, // the same JPEG again
        .{ .tag = T.jpeg_interchange_format_length, .value = .{ .longs = &.{@intCast(jpeg(0xc0, 1600, 1200, "big").len)} } },
    });
    b.setNext(ifd0, ifd1);
    b.setFirstIfd(ifd0);
    return b.finish();
}

test "previews in IFDs: largest first, lossless and sensor data left out, no duplicates" {
    const file = try fileWithPreviews(testing.allocator);
    defer testing.allocator.free(file);
    const m = try Metadata.read(.init(file), null);
    const list = previews.find(m);
    const p = list.slice();
    try testing.expectEqual(3, p.len);
    try testing.expectEqual([2]u16{ 1600, 1200 }, [2]u16{ p[0].width, p[0].height });
    try testing.expectEqual([2]u16{ 800, 600 }, [2]u16{ p[1].width, p[1].height });
    try testing.expectEqual([2]u16{ 160, 120 }, [2]u16{ p[2].width, p[2].height });
    try testing.expectEqualStrings(jpeg(0xc0, 1600, 1200, "big"), file[@intCast(p[0].offset)..][0..@intCast(p[0].length)]);
    try testing.expectEqual(p[0], list.largest().?);
}

test "the OM-1 preview in the maker note" {
    const file = try raw_testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(file);
    const p = previews.find(try Metadata.read(.init(file), null)).largest().?;
    try testing.expectEqual([2]u16{ 3200, 2400 }, [2]u16{ p.width, p.height });
    try testing.expectEqualStrings(raw_testing.om1.preview, file[@intCast(p.offset)..][0..@intCast(p.length)]);
}

test "more previews than the list holds: the largest kept" {
    var b: Builder = try .init(testing.allocator, .little, false);
    defer b.deinit();
    var fields: [previews.max_previews + 3]Builder.Field = undefined;
    var at: [fields.len]u64 = undefined;
    inline for (0..fields.len) |k| at[k] = try b.blob(jpeg(0xc0, 10 + k, 10, ""));
    var ifds: [fields.len]u64 = undefined;
    for (0..fields.len) |k| {
        ifds[k] = try b.ifd(&.{
            .{ .tag = T.jpeg_interchange_format, .value = .{ .longs = &.{@intCast(at[k])} } },
            .{ .tag = T.jpeg_interchange_format_length, .value = .{ .longs = &.{@intCast(jpeg(0xc0, 10, 10, "").len)} } },
        });
    }
    fields[0] = .{ .tag = T.sub_ifds, .value = .{ .ifds = &ifds } };
    b.setFirstIfd(try b.ifd(fields[0..1]));
    const file = try b.finish();
    defer testing.allocator.free(file);
    const list = previews.find(try Metadata.read(.init(file), null));
    try testing.expectEqual(previews.max_previews, list.len);
    try testing.expectEqual(@as(u16, 10 + fields.len - 1), list.slice()[0].width);
    try testing.expectEqual(@as(u16, 10 + 3), list.slice()[list.len - 1].width);
}

fn findAny(_: Allocator, bytes: []const u8) !void {
    const m = Metadata.read(.init(bytes), null) catch return;
    const list = previews.find(m);
    for (list.slice()) |p| _ = try m.tiff.src.slice(p.offset, p.length);
}

test "a file cut anywhere, or with any byte set to 0xFF" {
    const file = try fileWithPreviews(testing.allocator);
    defer testing.allocator.free(file);
    for (0..file.len) |cut| try findAny(testing.allocator, file[0..cut]);
    const bent = try testing.allocator.dupe(u8, file);
    defer testing.allocator.free(bent);
    for (0..file.len) |k| {
        bent[k] = 0xFF;
        try findAny(testing.allocator, bent);
        bent[k] = file[k];
    }
}

test "fuzz: previews" {
    const file = try fileWithPreviews(testing.allocator);
    defer testing.allocator.free(file);
    try core.testing.fuzzParser(findAny, &.{file});
}

test "RW2: the camera's JPEG in Panasonic's JpgFromRaw field" {
    const gpa = testing.allocator;
    const full = jpeg(0xc0, 1920, 1440, "");
    var b: Builder = try .initMagic(gpa, .little, "IIU\x00");
    defer b.deinit();
    const ifd = try b.ifd(&.{
        .{ .tag = 0x02, .value = .{ .shorts = &.{14} } },
        .{ .tag = 0x2E, .value = .{ .undef = full } },
    });
    b.setFirstIfd(ifd);
    const file = try b.finish();
    defer gpa.free(file);
    const list = previews.find(try Metadata.read(.init(file), null));
    try testing.expectEqual(1, list.len);
    try testing.expectEqual(1920, list.largest().?.width);
    try testing.expectEqual(full.len, list.largest().?.length);
    // The same field in a plain TIFF means nothing.
    file[2] = 42;
    try testing.expectEqual(0, previews.find(try Metadata.read(.init(file), null)).len);
}
