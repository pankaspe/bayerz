//! Tests of the CR3 container, on small files of `testing.cr3File`: its parts found, what Canon's
//! note says of the samples, damaged files.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const loader = @import("../load.zig");
const Metadata = @import("../Metadata.zig");
const previews = @import("../previews.zig");
const PagedFile = @import("../PagedFile.zig");
const raw_testing = @import("../testing.zig");

fn noise(gpa: Allocator, n: usize) ![]u16 {
    const out = try gpa.alloc(u16, n);
    var prng: std.Random.DefaultPrng = .init(3);
    for (out) |*v| v.* = prng.random().uintAtMost(u16, 0x3FFF);
    return out;
}

/// A JPEG's start, of this size, and `extra` bytes.
fn jpeg(comptime width: u16, comptime height: u16, comptime extra: usize) []const u8 {
    const pad: [extra]u8 = @splat(0);
    return "\xff\xd8\xff\xc0\x00\x11\x08" ++ std.mem.toBytes(std.mem.nativeToBig(u16, height)) ++ std.mem.toBytes(std.mem.nativeToBig(u16, width)) ++ "\x03\x01\x22\x00\x02\x11\x01\x03\x11\x01\xff\xd9" ++ pad;
}

test "samples, areas, levels, white balance and exif, each from its box" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 96 * 60);
    defer gpa.free(px);
    var colors: [3656]u16 = @splat(0);
    colors[0] = 33;
    @memcpy(colors[0x55..][0..4], &[_]u16{ 2048, 1024, 1024, 1536 });
    @memcpy(colors[0x96..][0..4], &[_]u16{ 2000, 1000, 1000, 1500 }); // daylight
    @memcpy(colors[0xB4..][0..4], &[_]u16{ 2300, 1000, 1000, 1200 }); // flash
    @memcpy(colors[0x157..][0..4], &[_]u16{ 511, 512, 513, 514 });
    colors[0x32B] = 12000;
    for ([_]raw_testing.CrxOptions{ .{}, .{ .tile_width = 48 }, .{ .levels = 3, .tile_width = 48 }, .{ .levels = 3, .by_place = true } }) |o| {
        const file = try raw_testing.cr3File(gpa, px, 96, .{
            .crx = o,
            // From an odd column: the pattern turns.
            .borders = .{ 11, 8, 90, 57 },
            .size = .{ 60, 50 },
            .note = &.{.{ .tag = 0x9A, .value = .{ .longs = &.{ 1, 60, 50, 10, 0 } } }},
            .colors = &.{.{ .tag = 0x4001, .value = .{ .shorts = &colors } }},
        });
        defer gpa.free(file);
        var image = try loader.load(gpa, testing.io, .init(file), null);
        defer image.deinit(gpa);
        try testing.expectEqualSlices(u16, px, image.pixels);
        try testing.expectEqual(core.Rect{ .x = 11, .y = 8, .width = 80, .height = 50 }, image.active_area);
        try testing.expectEqual(core.Rect{ .x = 21, .y = 8, .width = 60, .height = 50 }, image.crop);
        try testing.expectEqualSlices(f32, &.{ 512, 511, 514, 513 }, image.black.levels);
        try testing.expectEqual(12000, image.white[0]);
        try testing.expectEqual(0.5, image.color.as_shot_neutral.?[0]);
        try testing.expect(image.color.white_presets[0] != null and image.color.white_presets[5] != null);
        try testing.expectEqual(core.Orientation.fromTag(6).?, image.orientation);
    }
}

test "the previews and what the camera says, read whole or block by block" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 48);
    defer gpa.free(px);
    const file = try raw_testing.cr3File(gpa, px, 48, .{ .thumbnail = comptime jpeg(160, 120, 0), .middle = comptime jpeg(1620, 1080, 1), .full = comptime jpeg(6000, 4000, 2) });
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    try testing.expectEqualStrings("Canon EOS R5", m.exif.model.?);
    try testing.expectEqual(200, m.exif.iso.?);
    const found = previews.find(m);
    try testing.expectEqual(3, found.len);
    for (found.slice(), [_]u16{ 6000, 1620, 160 }, 0..) |p, width, k| {
        try testing.expectEqual(width, p.width);
        // The offsets are the file's.
        try testing.expectEqualStrings("\xff\xd8\xff\xc0", file[@intCast(p.offset)..][0..4]);
        try testing.expectEqual(23 + 2 - k, p.length);
    }

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.CR3", .data = file });
    const handle = try tmp.dir.openFile(testing.io, "a.CR3", .{});
    defer handle.close(testing.io);
    var paged: PagedFile = try .init(gpa, testing.io, handle);
    defer paged.deinit(gpa);
    try testing.expectEqual(found.slice()[1], previews.find(try Metadata.read(paged.source(), null)).slice()[1]);
}

test "a JPEG inside the first box is no preview: its offset is not the file's" {
    const gpa = testing.allocator;
    const inside = comptime jpeg(320, 240, 0);
    // After the header, the count and five entries: where the first long value goes is found below.
    var at: u32 = 0;
    for (0..2) |round| {
        const file = try raw_testing.cr3File(gpa, &@as([44 * 44]u16, @splat(0x2000)), 44, .{ .thumbnail = comptime jpeg(160, 120, 0), .first = &.{
            .{ .tag = 513, .value = .{ .longs = &.{at} } },
            .{ .tag = 514, .value = .{ .longs = &.{inside.len} } },
            .{ .tag = 700, .value = .{ .undef = inside } },
        } });
        defer gpa.free(file);
        const m = try Metadata.read(.init(file), null);
        if (round == 0) {
            at = @intCast(std.mem.indexOf(u8, m.tiff.src.bytes, inside).?);
            continue;
        }
        const found = previews.find(m);
        try testing.expectEqual(1, found.len);
        try testing.expectEqual(160, found.slice()[0].width);
    }
}

fn loadAny(gpa: Allocator, bytes: []const u8) !void {
    var image = loader.load(gpa, core.testing.fuzz_io, .init(bytes), null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    image.deinit(gpa);
}

fn describe(_: Allocator, bytes: []const u8) !void {
    const m = try Metadata.read(.init(bytes), null);
    std.mem.doNotOptimizeAway(previews.find(m).len);
}

test "damaged: the reason, cut anywhere, a byte changed, allocation failure, fuzz" {
    const gpa = testing.allocator;
    const flat = try gpa.alloc(u16, 44 * 44);
    defer gpa.free(flat);
    @memset(flat, 0x2000);
    // Little enough for the fuzzer: no colours, no previews.
    const small = try raw_testing.cr3File(gpa, flat, 44, .{ .model = "M\x00", .crx = .{ .levels = 1 } });
    defer gpa.free(small);

    const cases = [_]struct { []const u8, anyerror, []const u8 }{
        .{ "moov", error.InvalidData, "cr3 without a moov box" },
        .{ "CMT1", error.InvalidData, "cr3 without exif" },
        .{ "CMP1", error.Unsupported, "cr3 without sensor data" },
        .{ "co64", error.Unsupported, "cr3 without sensor data" },
        .{ "\x85\xc0\xb6", error.InvalidData, "cr3 without canon's boxes" },
    };
    for (cases) |c| {
        const broken = try gpa.dupe(u8, small);
        defer gpa.free(broken);
        var at: usize = 0;
        while (std.mem.indexOfPos(u8, broken, at, c[0])) |k| : (at = k + 1) broken[k] = '-';
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c[1], loader.load(gpa, testing.io, .init(broken), &d));
        try testing.expectEqualStrings(c[2], d.reason);
    }

    try core.testing.expectAllocationFailureSafe(loadAny, small);
    for (0..small.len) |n| try loadAny(gpa, small[0..n]);
    const broken = try gpa.dupe(u8, small);
    defer gpa.free(broken);
    for (broken) |*b| for ([_]u8{ 0x00, 0x01, 0xFF }) |v| {
        const was = b.*;
        b.* = v;
        try loadAny(gpa, broken);
        describe(gpa, broken) catch {};
        b.* = was;
    };
    try core.testing.fuzzParserUpTo(2 * core.testing.max_fuzz_input, loadAny, &.{small});
}
