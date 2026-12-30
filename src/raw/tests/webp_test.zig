const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const codec = @import("bz_codec");
const webp = @import("../webp.zig");

/// 45 × 35 pictures written by libwebp, and the checksum of the pixels its own reader gives
/// (what is see-through then laid on white).
const samples = [_]struct { name: []const u8, bytes: []const u8, crc: u32 }{
    .{ .name = "strong", .bytes = @embedFile("webp/strong.webp"), .crc = 0x379e9aac },
    .{ .name = "simple", .bytes = @embedFile("webp/simple.webp"), .crc = 0xb3d0d423 },
    .{ .name = "fine", .bytes = @embedFile("webp/fine.webp"), .crc = 0x67f65891 },
    .{ .name = "alpha", .bytes = @embedFile("webp/alpha.webp"), .crc = 0x48c83cad },
    .{ .name = "alpha_plain", .bytes = @embedFile("webp/alpha_plain.webp"), .crc = 0x48c83cad },
    .{ .name = "lossless", .bytes = @embedFile("webp/lossless.webp"), .crc = 0x1eb07dd6 },
    .{ .name = "lossless_alpha", .bytes = @embedFile("webp/lossless_alpha.webp"), .crc = 0x2b2d2fb4 },
    .{ .name = "palette", .bytes = @embedFile("webp/palette.webp"), .crc = 0xf1777e76 },
};

test "the pixels libwebp reads" {
    const gpa = testing.allocator;
    for (samples) |s| {
        errdefer std.debug.print("{s}\n", .{s.name});
        var p = try webp.decode(gpa, s.bytes, 0);
        defer p.deinit(gpa);
        try testing.expectEqual(45, p.width);
        try testing.expectEqual(35, p.height);
        try testing.expectEqual(s.crc, std.hash.Crc32.hash(p.samples.bytes));
    }
}

test "what our writer writes without loss comes back" {
    const gpa = testing.allocator;
    var prng = std.Random.DefaultPrng.init(3);
    var px: [70 * 41 * 3]u8 = undefined;
    for (&px, 0..) |*v, i| v.* = @truncate(i / 3 % 70 * 2 + i / 210 * 3 + i % 3 * 40 + prng.random().uintLessThan(u8, 5));
    var file: std.Io.Writer.Allocating = .init(gpa);
    defer file.deinit();
    try codec.webp.encode(gpa, testing.io, &file.writer, .{ .width = 70, .height = 41, .channels = .rgb, .samples = .{ .@"8" = &px } }, .{});
    var p = try webp.decode(gpa, file.written(), 0);
    defer p.deinit(gpa);
    try testing.expectEqualSlices(u8, &px, p.samples.bytes);
}

test "read small, and an animation's first frame" {
    const gpa = testing.allocator;
    const still = samples[0].bytes;
    var small = try webp.decode(gpa, still, 20);
    defer small.deinit(gpa);
    try testing.expectEqual(23, small.width);
    try testing.expectEqual(45, small.full_width);

    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try file.appendSlice(gpa, "RIFF\x00\x00\x00\x00WEBPANIM\x06\x00\x00\x00\x00\x00\x00\x00\x00\x00ANMF");
    var len: [4]u8 = undefined;
    std.mem.writeInt(u32, &len, @intCast(16 + still.len - 12), .little);
    try file.appendSlice(gpa, &len);
    try file.appendNTimes(gpa, 0, 16);
    try file.appendSlice(gpa, still[12..]);
    var p = try webp.decode(gpa, file.items, 0);
    defer p.deinit(gpa);
    try testing.expectEqual(samples[0].crc, std.hash.Crc32.hash(p.samples.bytes));
}

test "an animation's first frame smaller than the whole lies in its place, white around it" {
    const gpa = testing.allocator;
    for ([_]usize{ 0, 5 }) |which| {
        const still = samples[which].bytes;
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        // 60 × 50, the frame at 4, 6.
        try file.appendSlice(gpa, "RIFF\x00\x00\x00\x00WEBPVP8X\x0a\x00\x00\x00\x02\x00\x00\x00\x3b\x00\x00\x31\x00\x00ANMF");
        var len: [4]u8 = undefined;
        std.mem.writeInt(u32, &len, @intCast(16 + still.len - 12), .little);
        try file.appendSlice(gpa, &len);
        const place = file.items.len;
        try file.appendSlice(gpa, "\x02\x00\x00\x03\x00\x00");
        try file.appendNTimes(gpa, 0, 10);
        try file.appendSlice(gpa, still[12..]);
        var own = try webp.decode(gpa, still, 0);
        defer own.deinit(gpa);
        var p = try webp.decode(gpa, file.items, 0);
        defer p.deinit(gpa);
        try testing.expectEqual(60, p.width);
        try testing.expectEqual(50, p.height);
        for (0..50) |y| for (0..60) |x| {
            const inside = x >= 4 and x < 49 and y >= 6 and y < 41;
            const wanted: [3]u8 = if (inside) own.samples.bytes[((y - 6) * 45 + x - 4) * 3 ..][0..3].* else @splat(255);
            try testing.expectEqual(wanted, p.samples.bytes[(y * 60 + x) * 3 ..][0..3].*);
        };
        var small = try webp.decode(gpa, file.items, 20);
        defer small.deinit(gpa);
        try testing.expectEqual(20, small.width);
        file.items[place] = 8;
        try testing.expectError(error.InvalidData, webp.decode(gpa, file.items, 0));
    }
}

fn decodeAny(gpa: Allocator, bytes: []const u8) !void {
    _ = webp.profile(bytes);
    if (std.mem.indexOf(u8, bytes, "VP8X")) |at| if (bytes.len >= at + 18) {
        const w = @as(u64, std.mem.readInt(u24, bytes[at + 12 ..][0..3], .little)) + 1;
        const h = @as(u64, std.mem.readInt(u24, bytes[at + 15 ..][0..3], .little)) + 1;
        if (w * h > 1 << 18) return error.Unsupported;
    };
    // Sizes that take a while to fill are for the other tests.
    if (std.mem.indexOf(u8, bytes, "VP8L")) |at| if (bytes.len >= at + 13) {
        const s = @import("../vp8l.zig").size(bytes[at + 8 ..]) catch return error.InvalidData;
        if (@as(u64, s.width) * s.height > 1 << 18) return error.Unsupported;
    };
    if (std.mem.indexOf(u8, bytes, "VP8 ")) |at| if (bytes.len >= at + 18) {
        const s = @import("../vp8.zig").size(bytes[at + 8 ..]) catch return error.InvalidData;
        if (@as(u64, s.width) * s.height > 1 << 18) return error.Unsupported;
    };
    for ([_]u32{ 0, 16 }) |box| {
        var p = try webp.decode(gpa, bytes, box);
        p.deinit(gpa);
    }
}

test "a damaged or shortened file ends cleanly" {
    const gpa = testing.allocator;
    var prng = std.Random.DefaultPrng.init(7);
    for (samples) |s| {
        var n: usize = 0;
        while (n < s.bytes.len) : (n += 1 + s.bytes.len / 200) decodeAny(gpa, s.bytes[0..n]) catch |err| if (err == error.OutOfMemory) return err;
        const copy = try gpa.dupe(u8, s.bytes);
        defer gpa.free(copy);
        for (0..200) |_| {
            @memcpy(copy, s.bytes);
            for (0..3) |_| copy[prng.random().intRangeLessThan(usize, 12, copy.len)] = prng.random().int(u8);
            decodeAny(gpa, copy) catch |err| if (err == error.OutOfMemory) return err;
        }
    }
}

test "allocation failures: WebP" {
    for ([_]usize{ 0, 3, 7 }) |i| try core.testing.expectAllocationFailureSafe(decodeAny, samples[i].bytes);
}

test "fuzz: WebP" {
    const gpa = testing.allocator;
    // A small lossless one with every kind of colour in it.
    var px: [12 * 9 * 3]u8 = undefined;
    for (&px, 0..) |*v, i| v.* = @truncate(i * 7 + i / 36 * 13);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try codec.webp.encode(gpa, testing.io, &out.writer, .{ .width = 12, .height = 9, .channels = .rgb, .samples = .{ .@"8" = &px } }, .{});
    try core.testing.fuzzParser(decodeAny, &.{ out.written(), samples[0].bytes, samples[1].bytes, samples[2].bytes, samples[3].bytes, samples[7].bytes });
}
