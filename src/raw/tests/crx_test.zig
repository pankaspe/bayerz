//! Tests of the CRX codec, on data of `testing.crxCompress`: every kind of tile, and damaged ones.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const crx = @import("../crx.zig");
const raw_testing = @import("../testing.zig");

const Content = enum { noise, smooth, dark };

/// Samples of 14 bits: any, a slope with a little noise, or almost all the same.
fn samples(arena: Allocator, width: usize, height: usize, content: Content) ![]u16 {
    const out = try arena.alloc(u16, width * height);
    var prng: std.Random.DefaultPrng = .init(width * 31 + height);
    const r = prng.random();
    for (out, 0..) |*v, i| v.* = switch (content) {
        .noise => r.uintAtMost(u16, 0x3FFF),
        .smooth => @intCast(2000 + i % width * 20 + i / width * 9 + r.uintAtMost(u16, 12)),
        // The middle of the range is 0 to the codec.
        .dark => if (r.uintLessThan(u16, 40) == 0) r.uintAtMost(u16, 0x3FFF) else 0x2000,
    };
    return out;
}

fn layoutOf(width: u32, height: u32, o: raw_testing.CrxOptions, directory: u32) crx.Layout {
    return .{ .version = if (o.by_place) 2 else 1, .width = width, .height = height, .tile_width = o.tile_width orelse width, .bits = o.bits, .cfa = .bayer("RGGB"), .levels = o.levels, .directory = directory };
}

fn roundTrip(arena: Allocator, px: []const u16, width: u32, o: raw_testing.CrxOptions) !void {
    const made = try raw_testing.crxCompress(arena, px, width, o);
    const height: u32 = @intCast(px.len / width);
    const out = try arena.alloc(u16, px.len);
    var d: core.Diagnostic = .{ .reason = "" };
    crx.decode(testing.allocator, testing.io, layoutOf(width, height, o, made.directory), made.data, out, &d) catch |err| {
        std.debug.print("{d}x{d} {any}: {f}\n", .{ width, height, o, d });
        return err;
    };
    try testing.expectEqualSlices(u16, px, out);
}

test "every size a tile can have, with 0 to 3 levels, one tile and two" {
    var state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer state.deinit();
    const arena = state.allocator();
    for (std.enums.values(Content)) |content| for (0..4) |levels| for (22..31) |n| {
        const w: u32 = @intCast(2 * n);
        const h: u32 = @intCast(2 * (52 - n));
        try roundTrip(arena, try samples(arena, w, h, content), w, .{ .levels = @intCast(levels) });
        // The second tile takes the odd sizes; the cut between the two is where every level has a
        // whole sample.
        const two = 64 + w;
        try roundTrip(arena, try samples(arena, two, h, content), two, .{ .levels = @intCast(levels), .tile_width = 64 });
        if (levels != 0) try roundTrip(arena, try samples(arena, w, h, content), w, .{ .levels = @intCast(levels), .by_place = true });
        _ = state.reset(.retain_capacity);
    };
}

test "the first subband as it is, and the steps multiply" {
    var state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer state.deinit();
    const arena = state.allocator();
    for ([_]Content{ .noise, .dark }) |content| for (0..4) |levels| {
        try roundTrip(arena, try samples(arena, 60, 50, content), 60, .{ .levels = @intCast(levels), .plain = true });
    };
    // Even all over: its smallest picture is a multiple of 6, all else 0.
    const flat = try arena.alloc(u16, 60 * 50);
    @memset(flat, 0x2000 - 6 * 100);
    try roundTrip(arena, flat, 60, .{ .levels = 3, .by_place = true, .step = 6 });
}

test "samples out of range are held at its ends" {
    var state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer state.deinit();
    const arena = state.allocator();
    const px = try samples(arena, 48, 48, .noise);
    const made = try raw_testing.crxCompress(arena, px, 48, .{});
    // The same differences around the middle of 12 bits.
    var l = layoutOf(48, 48, .{}, made.directory);
    l.bits = 12;
    const out = try arena.alloc(u16, px.len);
    try crx.decode(testing.allocator, testing.io, l, made.data, out, null);
    for (px, out) |a, b| try testing.expectEqual(std.math.clamp(@as(i32, a) - 0x2000 + 0x800, 0, 0xFFF), b);
}

fn headerOf(changes: []const struct { usize, u8 }) [36]u8 {
    var b: [36]u8 = @splat(0);
    std.mem.writeInt(u16, b[4..6], 0x100, .big);
    for ([_]u32{ 64, 48, 64, 48 }, 0..) |v, k| std.mem.writeInt(u32, b[8 + 4 * k ..][0..4], v, .big);
    b[24] = 14;
    b[25] = 0x41;
    b[26] = 3;
    b[31] = 200;
    for (changes) |c| b[c[0]] = c[1];
    return b;
}

test "the header, and what is refused in it" {
    const l = try crx.Layout.parse(&headerOf(&.{}), null);
    try testing.expectEqual(layoutOf(64, 48, .{ .levels = 3 }, 200).directory, l.directory);
    try testing.expectEqual(1, l.cfa.at(0, 0));
    try testing.expectEqual(0, l.cfa.at(1, 0));
    const cases = [_]struct { usize, u8, anyerror }{
        .{ 4, 3, error.Unsupported }, // version
        .{ 11, 65, error.InvalidData }, // odd
        .{ 11, 20, error.InvalidData }, // narrow, and its tile wider
        .{ 9, 0xFF, error.InvalidData }, // huge
        .{ 19, 62, error.InvalidData }, // a second tile of 2
        .{ 19, 0, error.InvalidData }, // no width
        .{ 23, 24, error.Unsupported }, // two rows of tiles
        .{ 24, 15, error.Unsupported }, // depth
        .{ 25, 0x10, error.Unsupported }, // planes
        .{ 25, 0x44, error.Unsupported }, // pattern
        .{ 26, 0x33, error.Unsupported }, // colour space
        .{ 26, 4, error.InvalidData }, // levels
    };
    for (cases) |c| try testing.expectError(c[2], crx.Layout.parse(&headerOf(&.{.{ c[0], c[1] }}), null));
    try testing.expectError(error.InvalidData, crx.Layout.parse(headerOf(&.{})[0..31], null));
}

/// A layout in the first bytes, the data after it.
fn any(gpa: Allocator, bytes: []const u8) !void {
    if (bytes.len < 3) return;
    const o: raw_testing.CrxOptions = .{ .levels = @truncate(bytes[0]), .by_place = bytes[0] & 4 != 0, .tile_width = if (bytes[0] & 8 != 0) 48 else null };
    const l = layoutOf(96, 48, o, std.mem.readInt(u16, bytes[1..3], .little));
    var out: [96 * 48]u16 = undefined;
    crx.decode(gpa, core.testing.fuzz_io, l, bytes[3..], &out, null) catch |err| return err;
    for (out) |v| try testing.expect(v < 1 << 14);
}

test "damaged data: cut anywhere, a byte changed, allocation failure, fuzz" {
    var state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer state.deinit();
    const arena = state.allocator();
    const flat = try arena.alloc(u16, 96 * 48);
    @memset(flat, 0x2000);
    for (0..12) |k| flat[k * 379] = 0x2100;
    var seeds: [4][]const u8 = undefined;
    for (&seeds, [_]u8{ 0, 3, 4 | 3, 8 | 2 }) |*s, first| {
        const o: raw_testing.CrxOptions = .{ .levels = @truncate(first), .by_place = first & 4 != 0, .tile_width = if (first & 8 != 0) 48 else null };
        const made = try raw_testing.crxCompress(arena, flat, 96, o);
        s.* = try std.mem.concat(arena, u8, &.{ &.{ first, @truncate(made.directory), @truncate(made.directory >> 8) }, made.data });
        try any(testing.allocator, s.*);
        for (0..s.len / 7) |n| any(testing.allocator, s.*[0 .. n * 7]) catch {};
        const broken = try arena.dupe(u8, s.*);
        for (0..broken.len) |n| {
            broken[n] ^= 0x55;
            any(testing.allocator, broken) catch {};
            broken[n] ^= 0x55;
        }
        try core.testing.expectAllocationFailureSafe(any, s.*);
    }
    try core.testing.fuzzParserUpTo(4096, any, &seeds);
}
