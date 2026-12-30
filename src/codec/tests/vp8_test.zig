const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const vp8 = @import("../vp8.zig");
const Raster = @import("../Raster.zig");
const reader = @import("vp8_reader.zig");

const Kind = enum { photo, noise, flat, stripes, corners };

/// A picture of a kind: `photo` smooth with edges and grain, `corners` black and white at their
/// furthest, `stripes` leaning, for the modes that follow a direction.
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
            .stripes => @truncate((x * (1 + y / 64 % 4) + y * (x / 64 % 4)) % 23 * 11),
            .photo => @intCast(@min(255, (x + y * 2) / 5 % 160 + i % n * 20 + rand.uintLessThan(usize, 4) + @as(usize, if ((x / 37 + y / 29) % 3 == 0) 40 else 0))),
            .corners => if ((x / 4 + y / 4) % 2 == 0) 255 else 0,
        };
    }
    return out;
}

const Checked = struct { len: usize, picture: reader.Picture, error_of_luma: f64 };

/// Writes and reads back: what the writer thinks a reader sees is what one sees.
fn check(arena: Allocator, raster: Raster, options: vp8.Options) !Checked {
    var kept = try vp8.Planes.init(arena, raster.width, raster.height);
    var o = options;
    o.rebuilt = &kept;
    const data = try vp8.encode(arena, testing.io, raster, o);
    const got = try reader.read(arena, data);
    try testing.expectEqual(raster.width, got.width);
    try testing.expectEqual(raster.height, got.height);
    try testing.expectEqualSlices(u8, kept.y, got.y);
    try testing.expectEqualSlices(u8, kept.u, got.u);
    try testing.expectEqualSlices(u8, kept.v, got.v);
    // Against the picture itself.
    const s = raster.samples.@"8";
    const n = raster.channels.count();
    var sum: f64 = 0;
    for (0..raster.height) |y| for (0..raster.width) |x| {
        const p = s[(y * raster.width + x) * n ..][0..n];
        const luma = if (n == 1) @as(f64, p[0]) else 0.299 * @as(f64, p[0]) + 0.587 * @as(f64, p[1]) + 0.114 * @as(f64, p[2]);
        const d = 16 + luma * 219 / 255 - @as(f64, got.y[y * got.columns * 16 + x]);
        sum += d * d;
    };
    return .{ .len = data.len, .picture = got, .error_of_luma = sum / @as(f64, @floatFromInt(raster.width * raster.height)) };
}

fn checkKind(width: u32, height: u32, channels: Raster.Channels, kind: Kind, options: vp8.Options) !Checked {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const px = try picture(arena.allocator(), width, height, channels, kind, 5);
    return check(arena.allocator(), .{ .width = width, .height = height, .channels = channels, .samples = .{ .@"8" = px } }, options);
}

test "a reader rebuilds what the writer did, whatever the picture, its size and the quality" {
    for (std.enums.values(Kind)) |kind| for ([_]Raster.Channels{ .rgb, .grey }) |channels| {
        for ([_][2]u32{ .{ 1, 1 }, .{ 1, 40 }, .{ 40, 1 }, .{ 15, 17 }, .{ 16, 16 }, .{ 33, 31 }, .{ 91, 53 } }, 0..) |size, i| {
            _ = try checkKind(size[0], size[1], channels, kind, .{ .quality = @intCast(@min(100, 1 + i * 17)), .threads = 2 });
        }
    };
    // Rows enough for each number of partitions.
    for ([_]u32{ 130, 260, 530 }, [_]usize{ 2, 4, 8 }) |height, partitions| {
        var arena: std.heap.ArenaAllocator = .init(testing.allocator);
        defer arena.deinit();
        const px = try picture(arena.allocator(), 70, height, .rgb, .photo, 1);
        const got = try check(arena.allocator(), .{ .width = 70, .height = height, .channels = .rgb, .samples = .{ .@"8" = px } }, .{ .threads = 3 });
        try testing.expectEqual(partitions, got.picture.partitions);
    }
}

test "more quality, less error and more bytes" {
    var last: ?Checked = null;
    for ([_]u8{ 1, 30, 60, 80, 90, 95, 100 }) |quality| {
        const now = try checkKind(320, 240, .rgb, .photo, .{ .quality = quality, .threads = 2 });
        if (last) |l| {
            try testing.expect(now.error_of_luma < l.error_of_luma);
            try testing.expect(now.len > l.len);
        }
        last = now;
    }
    try testing.expect(last.?.error_of_luma < 0.8);
    // Nothing in it: the modes alone, under 5 bits a macroblock.
    const flat = try checkKind(640, 400, .rgb, .flat, .{ .threads = 2 });
    try testing.expect(flat.len < 625);
    try testing.expect(flat.picture.empty > 900);
}

test "smooth parts are quantized finer than busy ones" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const px = try picture(a, 256, 256, .grey, .noise, 2);
    // The upper half a slope.
    for (px[0 .. 256 * 128], 0..) |*v, i| v.* = @intCast(i % 256 / 4 + i / 256 / 2);
    const got = try check(a, .{ .width = 256, .height = 256, .channels = .grey, .samples = .{ .@"8" = px } }, .{ .quality = 70 });
    var least: usize = 3;
    var most: usize = 0;
    for (got.picture.segments, 0..) |n, i| if (n > 0) {
        least = @min(least, i);
        most = @max(most, i);
    };
    try testing.expect(got.picture.indices[least] + 5 < got.picture.indices[most]);
}

test "the frame's smoothing is on when any part asks for it, however fine the finest" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const px = try picture(a, 256, 256, .grey, .noise, 2);
    for (px[0 .. 256 * 128], 0..) |*v, i| v.* = @intCast(i % 256 / 4 + i / 256 / 2);
    // The reader refuses a frame that says none while its segments ask for some.
    for (85..101) |q| _ = try check(a, .{ .width = 256, .height = 256, .channels = .grey, .samples = .{ .@"8" = px } }, .{ .quality = @intCast(q) });
}

test "modes and coefficients kept in the room the format has" {
    const free = try checkKind(480, 640, .rgb, .stripes, .{ .threads = 2 });
    try testing.expect(free.picture.by_blocks > 0);
    // Fewer modes, then the fewest.
    const less = try checkKind(480, 640, .rgb, .stripes, .{ .threads = 2, .modes_room = 2000 });
    try testing.expect(less.picture.by_blocks < free.picture.by_blocks);
    const least = try checkKind(480, 640, .rgb, .stripes, .{ .threads = 2, .modes_room = 1 });
    try testing.expectEqual(0, least.picture.by_blocks);
    try testing.expectEqual(1200, least.picture.segments[0]);
    // Coarser, until the partitions fit, or nothing is coarser.
    const coarser = try checkKind(480, 640, .rgb, .noise, .{ .threads = 2, .partition_room = 40_000 });
    try testing.expect(coarser.len < 8 * 41_000);
    _ = try checkKind(480, 640, .rgb, .noise, .{ .threads = 2, .partition_room = 1 });
}

test "the same bits whatever the threads" {
    const gpa = testing.allocator;
    const px = try picture(gpa, 300, 700, .rgb, .photo, 9);
    defer gpa.free(px);
    const raster: Raster = .{ .width = 300, .height = 700, .channels = .rgb, .samples = .{ .@"8" = px } };
    const one = try vp8.encode(gpa, testing.io, raster, .{ .threads = 1 });
    defer gpa.free(one);
    for ([_]usize{ 2, 3, 8, 40 }) |threads| {
        const more = try vp8.encode(gpa, testing.io, raster, .{ .threads = threads });
        defer gpa.free(more);
        try testing.expectEqualSlices(u8, one, more);
    }
}

fn fuzzOne(gpa: Allocator, bytes: []const u8) anyerror!void {
    if (bytes.len < 6) return;
    const width: u32 = 1 + @as(u32, bytes[0]) % 70;
    const height: u32 = 1 + @as(u32, bytes[1]) % 70;
    const channels: Raster.Channels = if (bytes[2] & 1 == 0) .grey else .rgb;
    const kinds = std.enums.values(Kind);
    const px = try picture(gpa, width, height, channels, kinds[bytes[2] / 2 % kinds.len], bytes[3]);
    defer gpa.free(px);
    if (bytes[3] & 1 == 1) for (px, 0..) |*v, i| {
        v.* = bytes[5 + i % (bytes.len - 5)];
    } else for (bytes[5..], 0..) |b, i| if (i < px.len) {
        px[i] = b;
    };
    var kept = try vp8.Planes.init(gpa, width, height);
    defer kept.deinit(gpa);
    const raster: Raster = .{ .width = width, .height = height, .channels = channels, .samples = .{ .@"8" = px } };
    const data = try vp8.encode(gpa, core.testing.fuzz_io, raster, .{ .quality = 1 + bytes[4] % 100, .threads = 2, .rebuilt = &kept });
    defer gpa.free(data);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const got = reader.read(arena.allocator(), data) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => @panic("the frame written does not read"),
    };
    if (!std.mem.eql(u8, kept.y, got.y) or !std.mem.eql(u8, kept.u, got.u) or !std.mem.eql(u8, kept.v, got.v)) @panic("a reader sees another picture");
}

test "fuzz: any samples read back as the writer rebuilt them" {
    try core.testing.fuzzParser(fuzzOne, &.{
        &.{ 70, 80, 9, 1, 5, 1, 2, 3, 4, 5, 6, 7 },
        &.{ 69, 40, 3, 0, 99, 0, 255, 0, 255, 0, 255, 0 },
        &.{ 40, 69, 5, 1, 60, 255, 0, 0, 255, 255, 0 },
    });
}
