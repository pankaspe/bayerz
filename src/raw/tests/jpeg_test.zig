const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const jpeg = @import("../jpeg.zig");

/// A made-up picture of 37 × 21 written by cjpeg; the CRC is of djpeg's pixels.
const Sample = struct { name: []const u8, bytes: []const u8, crc: u32 };
const samples = [_]Sample{
    .{ .name = "grey", .bytes = @embedFile("jpeg/grey.jpg"), .crc = 0xfc355150 },
    .{ .name = "half_both", .bytes = @embedFile("jpeg/half_both.jpg"), .crc = 0x66ffa829 },
    .{ .name = "half_down", .bytes = @embedFile("jpeg/half_down.jpg"), .crc = 0x5b485962 },
    .{ .name = "progressive", .bytes = @embedFile("jpeg/progressive.jpg"), .crc = 0x59addf00 },
    .{ .name = "quarter", .bytes = @embedFile("jpeg/quarter.jpg"), .crc = 0x2f6d645a },
    .{ .name = "rgb", .bytes = @embedFile("jpeg/rgb.jpg"), .crc = 0xd89fbbd1 },
};

fn named(name: []const u8) []const u8 {
    for (samples) |s| if (std.mem.eql(u8, s.name, name)) return s.bytes;
    unreachable;
}

test "the pixels are libjpeg's, by sampling, scans and colours" {
    for (samples) |s| {
        errdefer std.debug.print("{s}\n", .{s.name});
        var p = try jpeg.decode(testing.allocator, s.bytes, .full);
        defer p.deinit(testing.allocator);
        try testing.expectEqual(37, p.width);
        try testing.expectEqual(21, p.height);
        try testing.expectEqual(s.crc, std.hash.Crc32.hash(p.pixels));
    }
}

test "a picture read small is the whole one averaged" {
    const gpa = testing.allocator;
    // Smooth pictures of 64 × 48: on a noisy one a mean and a transform cut short differ.
    for ([_][]const u8{ @embedFile("jpeg/smooth_both.jpg"), @embedFile("jpeg/smooth_down.jpg") }, 0..) |file, which| {
        var whole = try jpeg.decode(gpa, file, .full);
        defer whole.deinit(gpa);
        for ([_]jpeg.Scale{ .half, .quarter, .eighth }) |scale| {
            var p = try jpeg.decode(gpa, file, scale);
            defer p.deinit(gpa);
            const n = 8 / @as(usize, @backingInt(scale));
            // The second's colours are half as tall: at an eighth they are enlarged again
            // (djpeg's go as far from the mean there: 5.7).
            const limit: u32 = if (which == 1 and scale == .eighth) 6 else 3;
            try testing.expectEqual(64 / n, p.width);
            try testing.expectEqual(48 / n, p.height);
            for (0..p.height) |y| for (0..p.width) |x| for (0..3) |c| {
                var sum: u32 = 0;
                for (0..n) |dy| for (0..n) |dx| {
                    sum += whole.pixels[((y * n + dy) * 64 + x * n + dx) * 3 + c];
                };
                const mean: i32 = @intCast((sum + n * n / 2) / (n * n));
                try testing.expect(@abs(mean - p.pixels[(y * p.width + x) * 3 + c]) <= limit);
            };
        }
    }
    // Rounded up when the sides do not divide.
    var odd = try jpeg.decode(gpa, named("grey"), .quarter);
    defer odd.deinit(gpa);
    try testing.expectEqual(10, odd.width);
    try testing.expectEqual(6, odd.height);
}

test "the scale that covers a box" {
    try testing.expectEqual(.eighth, jpeg.Scale.covering(5184, 3888, 648));
    try testing.expectEqual(.quarter, jpeg.Scale.covering(5184, 3888, 649));
    try testing.expectEqual(.half, jpeg.Scale.covering(3888, 5184, 2000));
    try testing.expectEqual(.full, jpeg.Scale.covering(300, 200, 512));
}

/// `file` with segments put right after its start.
fn with(gpa: Allocator, file: []const u8, segments: []const struct { u8, []const u8 }) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, file[0..2]);
    for (segments) |s| {
        const len: u16 = @intCast(s[1].len + 2);
        try out.appendSlice(gpa, &.{ 0xff, s[0], @intCast(len >> 8), @truncate(len) });
        try out.appendSlice(gpa, s[1]);
    }
    try out.appendSlice(gpa, file[2..]);
    return out.toOwnedSlice(gpa);
}

test "JFIF before Adobe's marker, whatever their order; bytes of no segment passed" {
    const gpa = testing.allocator;
    const jfif = "JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00";
    const adobe_rgb = "Adobe\x00\x64\x00\x00\x00\x00\x00";
    // Written with JFIF's marker, then with Adobe's.
    for ([_]struct { []const u8, u8, []const u8 }{ .{ "quarter", 0xee, adobe_rgb }, .{ "rgb", 0xe0, jfif } }, 0..) |c, i| {
        const file = try with(gpa, named(c[0]), &.{.{ c[1], c[2] }});
        defer gpa.free(file);
        var p = try jpeg.decode(gpa, file, .full);
        defer p.deinit(gpa);
        var ycc = try jpeg.decodeAs(gpa, file, .full, false);
        defer ycc.deinit(gpa);
        try testing.expectEqualSlices(u8, ycc.pixels, p.pixels);
        var rgb = try jpeg.decodeAs(gpa, file, .full, true);
        defer rgb.deinit(gpa);
        try testing.expect(!std.mem.eql(u8, rgb.pixels, p.pixels));
        // The first is as it was without the other marker.
        if (i == 0) try testing.expectEqual(samples[4].crc, std.hash.Crc32.hash(p.pixels));
    }
    for ([_][]const u8{ "\x00\x12abc", "\xff\x00", "\xff\x01\xff\xd3" }) |stray| {
        const file = try std.mem.concat(gpa, u8, &.{ named("quarter")[0..2], stray, named("quarter")[2..] });
        defer gpa.free(file);
        try testing.expectEqual(37, (try jpeg.info(file)).width);
        var p = try jpeg.decode(gpa, file, .full);
        defer p.deinit(gpa);
        try testing.expectEqual(samples[4].crc, std.hash.Crc32.hash(p.pixels));
    }
}

test "size, EXIF and colour profile" {
    const gpa = testing.allocator;
    const plain = try jpeg.info(named("rgb"));
    try testing.expectEqual(37, plain.width);
    try testing.expectEqual(21, plain.height);
    try testing.expect(plain.exif == null);
    try testing.expect(try jpeg.profile(gpa, named("rgb")) == null);

    // Out of order, as they may come.
    const file = try with(gpa, named("progressive"), &.{
        .{ 0xe1, "http://ns.adobe.com/xap/1.0/\x00<x/>" },
        .{ 0xe1, "Exif\x00\x00II*\x00" },
        .{ 0xe2, "ICC_PROFILE\x00\x02\x02def" },
        .{ 0xe2, "ICC_PROFILE\x00\x01\x02abc" },
    });
    defer gpa.free(file);
    try testing.expectEqualStrings("II*\x00", (try jpeg.info(file)).exif.?);
    const p = (try jpeg.profile(gpa, file)).?;
    defer gpa.free(p);
    try testing.expectEqualStrings("abcdef", p);

    const half = try with(gpa, named("progressive"), &.{.{ 0xe2, "ICC_PROFILE\x00\x01\x02abc" }});
    defer gpa.free(half);
    try testing.expect(try jpeg.profile(gpa, half) == null);
}

test "files not read are refused" {
    const gpa = testing.allocator;
    try testing.expectError(error.InvalidData, jpeg.decode(gpa, "", .full));
    try testing.expectError(error.InvalidData, jpeg.decode(gpa, "\x89PNG\r\n\x1a\n", .full));
    const copy = try gpa.dupe(u8, named("half_down"));
    defer gpa.free(copy);
    const sof = std.mem.indexOf(u8, copy, &.{ 0xff, 0xc0 }).?;
    copy[sof + 1] = 0xc9;
    try testing.expectError(error.Unsupported, jpeg.decode(gpa, copy, .full));
    copy[sof + 1] = 0xc0;
    copy[sof + 4] = 12;
    try testing.expectError(error.Unsupported, jpeg.decode(gpa, copy, .full));
    copy[sof + 4] = 8;
    @memset(copy[sof + 5 ..][0..4], 0xff);
    try testing.expectError(error.Unsupported, jpeg.decode(gpa, copy, .full));
    @memset(copy[sof + 7 ..][0..2], 0);
    try testing.expectError(error.InvalidData, jpeg.decode(gpa, copy, .full));
}

fn decodeAny(gpa: Allocator, bytes: []const u8) !void {
    // Sizes that take a while to fill are for the other tests.
    const said = jpeg.info(bytes) catch return error.InvalidData;
    if (@as(u64, said.width) * said.height > 1 << 18) return error.Unsupported;
    if (try jpeg.profile(gpa, bytes)) |p| gpa.free(p);
    for ([_]jpeg.Scale{ .full, .half, .quarter, .eighth }) |s| {
        var p = try jpeg.decode(gpa, bytes, s);
        p.deinit(gpa);
    }
}

test "a damaged or shortened file ends cleanly" {
    const gpa = testing.allocator;
    var prng = std.Random.DefaultPrng.init(7);
    for (samples) |s| {
        for (0..s.bytes.len) |n| decodeAny(gpa, s.bytes[0..n]) catch |err| if (err == error.OutOfMemory) return err;
        const copy = try gpa.dupe(u8, s.bytes);
        defer gpa.free(copy);
        // Past the size, so that no picture of millions of pixels is made here.
        const from = (std.mem.indexOf(u8, copy, &.{ 0xff, 0xda }) orelse unreachable) + 2;
        for (0..200) |_| {
            @memcpy(copy, s.bytes);
            for (0..3) |_| copy[prng.random().intRangeLessThan(usize, from, copy.len)] = prng.random().int(u8);
            decodeAny(gpa, copy) catch |err| if (err == error.OutOfMemory) return err;
        }
    }
}

test "a file cut in its picture keeps what it holds" {
    const gpa = testing.allocator;
    const file = named("quarter");
    var whole = try jpeg.decode(gpa, file, .full);
    defer whole.deinit(gpa);
    var cut = try jpeg.decode(gpa, file[0 .. file.len - 40], .full);
    defer cut.deinit(gpa);
    try testing.expectEqualSlices(u8, whole.pixels[0 .. 37 * 3 * 4], cut.pixels[0 .. 37 * 3 * 4]);
}

/// Where the bits of the first scan of `file` start.
fn scanOf(file: []const u8) usize {
    const at = std.mem.indexOf(u8, file, &.{ 0xff, 0xda }).?;
    return at + 2 + std.mem.readInt(u16, file[at + 2 ..][0..2], .big);
}

test "a file cut short is flat after what it holds, nothing made up" {
    const gpa = testing.allocator;
    const file = @embedFile("jpeg/smooth_both.jpg");
    const from = scanOf(file);
    var cut = try jpeg.decode(gpa, file[0 .. from + (file.len - from) / 2], .full);
    defer cut.deinit(gpa);
    // Its last rows of blocks: grey.
    const row = @as(usize, cut.width) * 3;
    for (cut.pixels[(cut.height - 8) * row ..]) |v| try testing.expectEqual(128, v);
    // Nothing of the picture at all: damaged.
    try testing.expectError(error.InvalidData, jpeg.decode(gpa, file[0..from], .full));
}

test "a progressive file cut in its last scan stays near the whole one" {
    const gpa = testing.allocator;
    const file = named("progressive");
    var whole = try jpeg.decode(gpa, file, .full);
    defer whole.deinit(gpa);
    const last = std.mem.lastIndexOf(u8, file, &.{ 0xff, 0xda }).?;
    // Before the last scan, then in it.
    var before = try jpeg.decode(gpa, file[0..last], .full);
    defer before.deinit(gpa);
    var cut = try jpeg.decode(gpa, file[0 .. last + (file.len - last) / 2], .full);
    defer cut.deinit(gpa);
    try testing.expect(off(whole.pixels, cut.pixels) <= off(whole.pixels, before.pixels));
}

/// The sum of the squares of what `a` and `b` differ by.
fn off(a: []const u8, b: []const u8) u64 {
    var sum: u64 = 0;
    for (a, b) |x, y| {
        const d: u64 = @max(x, y) - @min(x, y);
        sum += d * d;
    }
    return sum;
}

test "restart markers: what is damaged between two is lost, the rest kept" {
    const gpa = testing.allocator;
    const file = named("half_both");
    try testing.expect(std.mem.indexOf(u8, file, &.{ 0xff, 0xdd }) != null);
    const from = scanOf(file);
    var whole = try jpeg.decode(gpa, file, .full);
    defer whole.deinit(gpa);
    // Cut after the first marker.
    const first = std.mem.indexOfPos(u8, file, from, &.{ 0xff, 0xd0 }).?;
    var cut = try jpeg.decode(gpa, file[0 .. first + 3], .full);
    defer cut.deinit(gpa);
    try testing.expectEqualSlices(u8, whole.pixels[0 .. 3 * 8], cut.pixels[0 .. 3 * 8]);
    // That marker spoilt: the end of the picture is still there.
    const copy = try gpa.dupe(u8, file);
    defer gpa.free(copy);
    copy[first + 1] = 0;
    var spoilt = try jpeg.decode(gpa, copy, .full);
    defer spoilt.deinit(gpa);
    try testing.expectEqualSlices(u8, whole.pixels[0 .. 3 * 8], spoilt.pixels[0 .. 3 * 8]);
    try testing.expectEqualSlices(u8, whole.pixels[whole.pixels.len - 3 * 4 ..], spoilt.pixels[whole.pixels.len - 3 * 4 ..]);
}

test "allocation failures: JPEG" {
    for ([_][]const u8{ named("half_both"), named("progressive") }) |f| try core.testing.expectAllocationFailureSafe(decodeAny, f);
}

test "fuzz: JPEG" {
    try core.testing.fuzzParser(decodeAny, &.{ named("half_both"), named("progressive"), named("grey"), named("rgb") });
}
