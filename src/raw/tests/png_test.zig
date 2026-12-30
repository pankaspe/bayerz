const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const codec = @import("bz_codec");
const png = @import("../png.zig");

/// 45 × 35 pictures, and the checksum of the pixels ImageMagick reads.
const samples = [_]struct { name: []const u8, bytes: []const u8, crc: u32 }{
    .{ .name = "rgb, interlaced", .bytes = @embedFile("png/rgb_i.png"), .crc = 0x1eb07dd6 },
    .{ .name = "16 bits", .bytes = @embedFile("png/rgb16.png"), .crc = 0x20d3eea0 },
    .{ .name = "palette of 4 bits, interlaced", .bytes = @embedFile("png/pal4_i.png"), .crc = 0xf1777e76 },
    .{ .name = "grey of 2 bits", .bytes = @embedFile("png/grey2.png"), .crc = 0xbd5e3a68 },
};

test "the pixels another reader gives" {
    const gpa = testing.allocator;
    for (samples) |s| {
        errdefer std.debug.print("{s}\n", .{s.name});
        var p = try png.decode(gpa, s.bytes, 0);
        defer p.deinit(gpa);
        try testing.expectEqual(45, p.width);
        try testing.expectEqual(35, p.height);
        try testing.expectEqual(s.crc, switch (p.samples) {
            .bytes => |b| std.hash.Crc32.hash(b),
            .words => |w| std.hash.Crc32.hash(std.mem.sliceAsBytes(w)),
        });
    }
}

/// A PNG of one row of data after another, each with its filter, its checksums left at 0.
fn file(gpa: Allocator, width: u32, height: u32, depth: u8, color: u8, extra: []const struct { *const [4]u8, []const u8 }, rows: []const u8, cuts: usize) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, png.signature);
    var head: [13]u8 = @splat(0);
    std.mem.writeInt(u32, head[0..4], width, .big);
    std.mem.writeInt(u32, head[4..8], height, .big);
    head[8] = depth;
    head[9] = color;
    try chunk(gpa, &out, "IHDR", &head);
    for (extra) |e| try chunk(gpa, &out, e[0], e[1]);
    const data = try codec.deflate.zlibCompress(gpa, .default, rows);
    defer gpa.free(data);
    for (0..cuts) |i| try chunk(gpa, &out, "IDAT", data[data.len * i / cuts .. data.len * (i + 1) / cuts]);
    try chunk(gpa, &out, "IEND", "");
    return out.toOwnedSlice(gpa);
}

fn chunk(gpa: Allocator, out: *std.ArrayList(u8), kind: *const [4]u8, data: []const u8) !void {
    var len: [4]u8 = undefined;
    std.mem.writeInt(u32, &len, @intCast(data.len), .big);
    try out.appendSlice(gpa, &len);
    try out.appendSlice(gpa, kind);
    try out.appendSlice(gpa, data);
    try out.appendNTimes(gpa, 0, 4);
}

fn expectPixels(bytes: []const u8, want: []const u8) !void {
    const gpa = testing.allocator;
    var p = try png.decode(gpa, bytes, 0);
    defer p.deinit(gpa);
    try testing.expectEqualSlices(u8, want, p.samples.bytes);
}

test "see-through: a channel, a palette's entries, one colour" {
    const gpa = testing.allocator;
    const alpha = try file(gpa, 2, 1, 8, 6, &.{}, &.{ 0, 100, 0, 200, 128, 1, 2, 3, 255 }, 1);
    defer gpa.free(alpha);
    try expectPixels(alpha, &.{ 177, 127, 227, 1, 2, 3 });
    const palette = try file(gpa, 2, 1, 1, 3, &.{ .{ "PLTE", &.{ 9, 8, 7, 1, 2, 3 } }, .{ "tRNS", &.{0} } }, &.{ 0, 0b01000000 }, 1);
    defer gpa.free(palette);
    try expectPixels(palette, &.{ 255, 255, 255, 1, 2, 3 });
    const key = try file(gpa, 3, 1, 2, 0, &.{.{ "tRNS", &.{ 0, 1 } }}, &.{ 0, 0b00011000 }, 1);
    defer gpa.free(key);
    try expectPixels(key, &.{ 0, 0, 0, 255, 255, 255, 170, 170, 170 });
}

test "every filter, the data in many chunks" {
    const gpa = testing.allocator;
    const rows = [_]u8{ 1, 10, 10, 10, 1, 1, 1 } ++ [_]u8{ 2, 5, 5, 5, 5, 5, 5 } ++ [_]u8{ 3, 1, 1, 1, 1, 1, 1 } ++ [_]u8{ 4, 2, 2, 2, 2, 2, 2 };
    const f = try file(gpa, 2, 4, 8, 2, &.{}, &rows, 5);
    defer gpa.free(f);
    try expectPixels(f, &(@as([3]u8, @splat(10)) ++ @as([3]u8, @splat(11)) ++ @as([3]u8, @splat(15)) ++ @as([3]u8, @splat(16)) ++
        @as([3]u8, @splat(8)) ++ @as([3]u8, @splat(13)) ++ @as([3]u8, @splat(10)) ++ @as([3]u8, @splat(15))));
}

test "a file cut in its picture keeps the rows it holds, the rest black" {
    const gpa = testing.allocator;
    var rows: [40 * 4]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(1);
    prng.random().bytes(&rows);
    for (0..40) |y| rows[y * 4] = 0;
    const f = try file(gpa, 1, 40, 8, 2, &.{}, &rows, 1);
    defer gpa.free(f);
    var p = try png.decode(gpa, f[0 .. f.len - 80], 0);
    defer p.deinit(gpa);
    try testing.expectEqualSlices(u8, rows[1..4], p.samples.bytes[0..3]);
    try testing.expectEqualSlices(u8, rows[4 * 10 + 1 ..][0..3], p.samples.bytes[30..33]);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0 }, p.samples.bytes[39 * 3 ..]);
}

test "the profile our writer embeds comes out whole" {
    const gpa = testing.allocator;
    const icc = try codec.icc.write(gpa, .ofBuiltin(.adobe_rgb));
    defer gpa.free(icc);
    const px: [16 * 16 * 3]u16 = @splat(12345);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try codec.png.encode(gpa, testing.io, &out.writer, .{ .width = 16, .height = 16, .channels = .rgb, .samples = .{ .@"16" = &px } }, .{ .color = .{ .icc = .{ .data = icc } } });
    const got = (try png.profile(gpa, out.written())).?;
    defer gpa.free(got);
    try testing.expectEqualSlices(u8, icc, got);
    var p = try png.decode(gpa, out.written(), 0);
    defer p.deinit(gpa);
    try testing.expectEqualSlices(u16, &px, p.samples.words);
    try testing.expectEqual(null, try png.profile(gpa, samples[1].bytes));
}

test "sizes and headers that cannot be are refused" {
    const gpa = testing.allocator;
    const huge = try file(gpa, 1 << 20, 1 << 20, 8, 2, &.{}, &.{0}, 1);
    defer gpa.free(huge);
    try testing.expectError(error.Unsupported, png.decode(gpa, huge, 0));
    const depth = try file(gpa, 1, 1, 4, 2, &.{}, &.{ 0, 0, 0 }, 1);
    defer gpa.free(depth);
    try testing.expectError(error.InvalidData, png.decode(gpa, depth, 0));
    const bare = try file(gpa, 1, 1, 8, 3, &.{}, &.{ 0, 0 }, 1);
    defer gpa.free(bare);
    try testing.expectError(error.InvalidData, png.decode(gpa, bare, 0));
}

fn decodeAny(gpa: Allocator, bytes: []const u8) !void {
    if (try png.profile(gpa, bytes)) |p| gpa.free(p);
    // Sizes that take a while to fill are for the other tests.
    if (bytes.len >= 24 and @as(u64, std.mem.readInt(u32, bytes[16..20], .big)) * std.mem.readInt(u32, bytes[20..24], .big) > 1 << 18) return error.Unsupported;
    for ([_]u32{ 0, 16 }) |box| {
        var p = try png.decode(gpa, bytes, box);
        p.deinit(gpa);
    }
}

test "a damaged or shortened file ends cleanly" {
    const gpa = testing.allocator;
    var prng = std.Random.DefaultPrng.init(7);
    for (samples) |s| {
        var n: usize = 0;
        while (n < s.bytes.len) : (n += 1 + s.bytes.len / 100) decodeAny(gpa, s.bytes[0..n]) catch |err| if (err == error.OutOfMemory) return err;
        const copy = try gpa.dupe(u8, s.bytes);
        defer gpa.free(copy);
        for (0..100) |_| {
            @memcpy(copy, s.bytes);
            for (0..3) |_| copy[prng.random().intRangeLessThan(usize, 24, copy.len)] = prng.random().int(u8);
            decodeAny(gpa, copy) catch |err| if (err == error.OutOfMemory) return err;
        }
    }
}

test "allocation failures: PNG" {
    for ([_]usize{ 2, 3 }) |i| try core.testing.expectAllocationFailureSafe(decodeAny, samples[i].bytes);
}

test "fuzz: PNG" {
    const gpa = testing.allocator;
    // Two pixels of 16 bits a row, a row for each filter.
    var rows: [5 * 13]u8 = undefined;
    for (0..5) |y| for (0..13) |x| {
        rows[y * 13 + x] = @intCast(if (x == 0) y else (x * 37 + y * 11) % 256);
    };
    const deep = try file(gpa, 2, 5, 16, 2, &.{}, &rows, 1);
    defer gpa.free(deep);
    try core.testing.fuzzParser(decodeAny, &.{ deep, samples[2].bytes, samples[3].bytes });
}
