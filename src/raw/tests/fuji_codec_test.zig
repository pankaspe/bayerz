//! Tests of Fujifilm's compression, on data of `testing.fujiCompress`: Bayer and X-Trans, with and
//! without loss, every depth; headers and data that are damaged.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const codec = @import("../fuji_codec.zig");
const raw_testing = @import("../testing.zig");

const Content = enum { noise, smooth, flat };

fn samples(arena: Allocator, width: usize, height: usize, bits: u5, content: Content) ![]u16 {
    const out = try arena.alloc(u16, width * height);
    var prng: std.Random.DefaultPrng = .init(width * 31 + height + bits);
    const r = prng.random();
    const top: u16 = @intCast((@as(u32, 1) << bits) - 1);
    for (out, 0..) |*v, i| v.* = switch (content) {
        .noise => r.uintAtMost(u16, top),
        // Steep and gentle: every level of a slope.
        .smooth => @intCast(@min(top, 900 + i % width * 3 + i / width * 9 + r.uintAtMost(u16, 12) + if (i % 97 < 20) @as(usize, 700) else 0)),
        .flat => if (r.uintLessThan(u16, 200) == 0) r.uintAtMost(u16, top) else 512,
    };
    return out;
}

fn decoded(gpa: Allocator, arena: Allocator, data: []const u8, o: raw_testing.FujiOptions, n: usize) ![]u16 {
    const out = try arena.alloc(u16, n);
    const l: codec.Layout = try .parse(data[0..16], null);
    try codec.decode(gpa, testing.io, l, o.cfa, data[16..], out, null);
    return out;
}

test "what was coded comes back: patterns, depths, strips, loss" {
    var state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer state.deinit();
    const arena = state.allocator();
    // The step stays, grows and shrinks from group to group.
    const steps = [_]u8{ 1, 1, 3, 12, 2, 0, 40, 5 };
    for (std.enums.values(Content)) |content| for ([_]u5{ 12, 14, 16 }) |bits| for ([_]?[]const u8{ null, &steps }) |s| {
        for ([_]@TypeOf(raw_testing.xtrans){ .bayer("RGGB"), .bayer("GBRG"), raw_testing.xtrans }) |cfa| {
            // One strip not whole, then two and a bit.
            for ([_][2]usize{ .{ 48, 48 }, .{ 768 * 2 + 24, 18 } }) |size| {
                const px = try samples(arena, size[0], size[1], bits, content);
                const was = try arena.dupe(u16, px);
                const o: raw_testing.FujiOptions = .{ .bits = bits, .steps = s, .cfa = cfa };
                const data = try raw_testing.fujiCompress(arena, px, size[0], o);
                try testing.expectEqualSlices(u16, px, try decoded(testing.allocator, arena, data, o, px.len));
                if (s == null) {
                    try testing.expectEqualSlices(u16, was, px);
                } else for (px, was) |a, b| try testing.expect(@abs(@as(i32, a) - b) <= 40);
                _ = state.reset(.retain_capacity);
            }
        }
    };
}

/// A header that adds up, with these bytes changed.
fn headerOf(changes: []const struct { usize, u8 }) [16]u8 {
    var h: [16]u8 = "IS\x01\x00\x0e\x00\x30\x03\x00\x00\x30\x03\x00\x01\x00\x08".*;
    for (changes) |c| h[c[0]] = c[1];
    return h;
}

test "a header refused, and why" {
    const l: codec.Layout = try .parse(&headerOf(&.{}), null);
    try testing.expectEqual(codec.Layout{ .width = 48, .height = 48, .bits = 14, .lossless = true, .xtrans = false }, l);
    const cases = [_]struct { usize, u8, anyerror }{
        .{ 0, 'X', error.Unsupported },
        .{ 2, 2, error.Unsupported }, // lossless or not
        .{ 3, 1, error.Unsupported }, // pattern
        .{ 4, 10, error.Unsupported }, // depth
        .{ 6, 0x31, error.InvalidData }, // height
        .{ 8, 1, error.InvalidData }, // rounded width
        .{ 10, 0x31, error.InvalidData }, // width
        .{ 10, 0, error.InvalidData },
        .{ 12, 1, error.Unsupported }, // strip's width
        .{ 13, 2, error.InvalidData }, // strips
        .{ 15, 9, error.InvalidData }, // groups
    };
    for (cases) |c| try testing.expectError(c[2], codec.Layout.parse(&headerOf(&.{.{ c[0], c[1] }}), null));
}

test "a pattern that is not the compression's" {
    var out: [48 * 48]u16 = undefined;
    const data: [64]u8 = @splat(0);
    const l: codec.Layout = try .parse(&headerOf(&.{}), null);
    try testing.expectError(error.InvalidData, codec.decode(testing.allocator, testing.io, l, raw_testing.xtrans, &data, &out, null));
    const x: codec.Layout = try .parse(&headerOf(&.{.{ 3, 16 }}), null);
    try testing.expectError(error.InvalidData, codec.decode(testing.allocator, testing.io, x, .bayer("RGGB"), &data, &out, null));
}

const small = [2]u32{ 24, 6 };

/// Which kind in the first byte, the data after the header.
fn any(gpa: Allocator, bytes: []const u8) !void {
    if (bytes.len < 1) return;
    const l: codec.Layout = .{ .width = small[0], .height = small[1], .bits = if (bytes[0] & 4 != 0) 16 else 12, .lossless = bytes[0] & 1 != 0, .xtrans = bytes[0] & 2 != 0 };
    var out: [small[0] * small[1]]u16 = undefined;
    try codec.decode(gpa, core.testing.fuzz_io, l, if (l.xtrans) raw_testing.xtrans else .bayer("RGGB"), bytes[1..], &out, null);
    for (out) |v| try testing.expect(v >> @min(15, l.bits) <= 1);
}

test "damaged data: cut anywhere, a byte changed, allocation failure, fuzz" {
    var state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer state.deinit();
    const arena = state.allocator();
    var seeds: [4][]const u8 = undefined;
    for (&seeds, [_]u8{ 0, 1, 2, 3 }) |*s, first| {
        const px = try arena.alloc(u16, small[0] * small[1]);
        @memset(px, 7);
        const o: raw_testing.FujiOptions = .{ .bits = if (first & 4 != 0) 16 else 12, .steps = if (first & 1 != 0) null else &.{2}, .cfa = if (first & 2 != 0) raw_testing.xtrans else .bayer("RGGB") };
        const made = try raw_testing.fujiCompress(arena, px, small[0], o);
        s.* = try std.mem.concat(arena, u8, &.{ &.{first}, made[16..] });
        try any(testing.allocator, s.*);
        // Every cut loses bits that count, but the padding of the last byte.
        for (0..s.len - 1) |n| if (n > 0) try testing.expectError(error.InvalidData, any(testing.allocator, s.*[0..n]));
        const broken = try arena.dupe(u8, s.*);
        for (0..broken.len) |n| for ([_]u8{ 0x55, 0xFF }) |flip| {
            broken[n] ^= flip;
            any(testing.allocator, broken) catch {};
            broken[n] ^= flip;
        };
        try core.testing.expectAllocationFailureSafe(any, s.*);
    }
    for (&seeds) |*s| s.* = s.*[0..@min(s.len, core.testing.max_fuzz_input)];
    try core.testing.fuzzParser(any, &seeds);
}
