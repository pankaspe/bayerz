const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const vp8l = @import("../vp8l.zig");
const Raster = @import("../Raster.zig");
const reader = @import("vp8l_reader.zig");

const Kind = enum { photo, noise, flat, stripes, blocks };

/// A picture of a kind: `photo` smooth with edges and grain, `blocks` flat squares of 32 pixels,
/// some of noise, so that copies begin and end where the codes change.
fn picture(gpa: Allocator, width: u32, height: u32, channels: Raster.Channels, kind: Kind, seed: u64) ![]u8 {
    var prng = std.Random.DefaultPrng.init(seed);
    const rand = prng.random();
    const n = channels.count();
    const out = try gpa.alloc(u8, @as(usize, width) * height * n);
    for (out, 0..) |*v, i| {
        const x = i / n % width;
        const y = i / n / width;
        v.* = switch (kind) {
            .noise => rand.int(u8),
            .flat => 77,
            .stripes => @truncate((x % 5) * 50 + i % n * 9),
            .photo => @intCast(@min(255, (x * 3 + y * 2 + i % n * 40) % 200 + rand.uintLessThan(usize, 6) + @as(usize, if ((x / 17 + y / 11) % 2 == 0) 40 else 0))),
            .blocks => if ((x / 32 * 7 + y / 32 * 3) % 4 == 0) rand.int(u8) else @truncate(x / 32 * 31 + y / 32 * 17),
        };
    }
    return out;
}

fn expectSame(data: []const u8, raster: Raster) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const got = try reader.read(arena.allocator(), data);
    try testing.expectEqual(raster.width, got.width);
    try testing.expectEqual(raster.height, got.height);
    const s = raster.samples.@"8";
    const n = raster.channels.count();
    for (got.pixels, 0..) |p, i| {
        const r: u32 = s[i * n];
        const g: u32 = s[i * n + (if (n == 3) @as(usize, 1) else 0)];
        const b: u32 = s[i * n + (if (n == 3) @as(usize, 2) else 0)];
        try testing.expectEqual(0xff000000 | r << 16 | g << 8 | b, p);
    }
}

fn check(width: u32, height: u32, channels: Raster.Channels, kind: Kind, seed: u64) !usize {
    const gpa = testing.allocator;
    const px = try picture(gpa, width, height, channels, kind, seed);
    defer gpa.free(px);
    const raster: Raster = .{ .width = width, .height = height, .channels = channels, .samples = .{ .@"8" = px } };
    const data = try vp8l.encode(gpa, testing.io, raster, 2);
    defer gpa.free(data);
    try expectSame(data, raster);
    return data.len;
}

test "every kind of picture reads back exactly, whatever its size" {
    for (std.enums.values(Kind)) |kind| for ([_]Raster.Channels{ .rgb, .grey }) |channels| {
        for ([_][2]u32{ .{ 1, 1 }, .{ 1, 40 }, .{ 40, 1 }, .{ 2, 3 }, .{ 15, 17 }, .{ 16, 16 }, .{ 33, 31 }, .{ 91, 53 } }) |size| {
            _ = try check(size[0], size[1], channels, kind, 3);
        }
    };
}

test "copies that start where the codes change" {
    // Large enough for several sets of codes.
    for (0..4) |seed| _ = try check(256 + 5 * @as(u32, @intCast(seed)), 320, .rgb, .blocks, seed);
}

test "a flat picture takes almost nothing, a photo less than its samples" {
    try testing.expect(try check(640, 400, .rgb, .flat, 0) < 400);
    try testing.expect(try check(320, 200, .rgb, .photo, 0) < 320 * 200 * 3 * 6 / 10);
}

test "the same bits whatever the threads" {
    const gpa = testing.allocator;
    const px = try picture(gpa, 300, 700, .rgb, .photo, 9);
    defer gpa.free(px);
    const raster: Raster = .{ .width = 300, .height = 700, .channels = .rgb, .samples = .{ .@"8" = px } };
    const one = try vp8l.encode(gpa, testing.io, raster, 1);
    defer gpa.free(one);
    try expectSame(one, raster);
    for ([_]usize{ 2, 3, 8 }) |threads| {
        const more = try vp8l.encode(gpa, testing.io, raster, threads);
        defer gpa.free(more);
        try testing.expectEqualSlices(u8, one, more);
    }
}

fn fuzzOne(gpa: Allocator, bytes: []const u8) anyerror!void {
    if (bytes.len < 5) return;
    const width: u32 = 1 + @as(u32, bytes[0]) % 90;
    const height: u32 = 1 + @as(u32, bytes[1]) % 90;
    const channels: Raster.Channels = if (bytes[2] & 1 == 0) .grey else .rgb;
    const kinds = std.enums.values(Kind);
    const px = try picture(gpa, width, height, channels, kinds[bytes[2] / 2 % kinds.len], bytes[3]);
    defer gpa.free(px);
    // Any values, repeated: runs of every length and distance.
    if (bytes[3] & 1 == 1) for (px, 0..) |*v, i| {
        v.* = bytes[4 + i % (bytes.len - 4)];
    } else for (bytes[4..], 0..) |b, i| if (i < px.len) {
        px[i] = b;
    };
    const raster: Raster = .{ .width = width, .height = height, .channels = channels, .samples = .{ .@"8" = px } };
    const data = try vp8l.encode(gpa, core.testing.fuzz_io, raster, 2);
    defer gpa.free(data);
    expectSame(data, raster) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => @panic("the WebP written does not read back"),
    };
}

test "fuzz: any samples read back exactly" {
    try core.testing.fuzzParser(fuzzOne, &.{
        &.{ 70, 80, 9, 1, 5, 1, 2, 3, 4, 5, 6, 7 },
        &.{ 89, 40, 3, 0, 255, 0, 255, 0, 255, 0, 255, 0 },
    });
}
