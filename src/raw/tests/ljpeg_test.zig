//! Tests of the lossless JPEG decoder, on streams of the independent test encoder.
//! (Checked once against libjpeg-turbo 3.1.4's cjpeg/djpeg too; see the 0.1.5 changelog.)

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const ljpeg = @import("../ljpeg.zig");
const raw_testing = @import("../testing.zig");

/// Noise over the whole range (every difference size) with a smooth band (small ones).
fn source(gpa: Allocator, width: u16, height: u16, components: u8, bits: u8, seed: u64) ![]u16 {
    const v = try gpa.alloc(u16, @as(usize, width) * height * components);
    var prng: std.Random.DefaultPrng = .init(seed);
    const max: u32 = (@as(u32, 1) << @intCast(bits)) - 1;
    for (v, 0..) |*x, i| {
        const y = i / (@as(usize, width) * components);
        x.* = @intCast(if (y >= height / 3 and y < height * 2 / 3)
            (i * 37) % (max + 1)
        else
            prng.random().uintAtMost(u32, max));
    }
    return v;
}

fn roundTrip(values: []const u16, o: raw_testing.LjpegOptions) !void {
    const gpa = testing.allocator;
    const jpeg = try raw_testing.losslessJpeg(gpa, values, o);
    defer gpa.free(jpeg);
    const d = try ljpeg.Decoder.init(jpeg, null);
    try testing.expectEqual(o.width, d.frame.width);
    try testing.expectEqual(o.height, d.frame.height);
    try testing.expectEqual(o.components, d.frame.components);
    const out = try gpa.alloc(u16, d.frame.samples());
    defer gpa.free(out);
    try d.decode(out, null);
    for (values, out) |v, got| try testing.expectEqual(v << o.point_transform, got);
}

test "every predictor, 1 to 4 components, precisions 2 to 16, restarts, point transform" {
    const gpa = testing.allocator;
    for ([_]u8{ 1, 2, 3, 4 }) |comps| for ([_]u8{ 2, 8, 12, 14, 16 }) |bits| {
        const v = try source(gpa, 37, 29, comps, bits, @as(u64, comps) * 100 + bits);
        defer gpa.free(v);
        for (1..8) |p| {
            try roundTrip(v, .{ .width = 37, .height = 29, .components = comps, .precision = bits, .predictor = @intCast(p) });
            try roundTrip(v, .{ .width = 37, .height = 29, .components = comps, .precision = bits, .predictor = @intCast(p), .restart_lines = 5 });
        }
    };
    const v = try source(gpa, 37, 29, 1, 10, 7); // 10 bits stored at 12 with a point transform of 2
    defer gpa.free(v);
    try roundTrip(v, .{ .width = 37, .height = 29, .precision = 12, .point_transform = 2 });
    try roundTrip(v, .{ .width = 37, .height = 29, .precision = 12, .point_transform = 2, .predictor = 6, .restart_lines = 1 });
    const one = [_]u16{4095};
    try roundTrip(&one, .{ .width = 1, .height = 1, .precision = 12 });
}

test "shared colours: both samplings, both orders" {
    const gpa = testing.allocator;
    for ([_]u8{ 0x21, 0x22 }) |factors| for ([_]bool{ false, true }) |stream| for ([_]u8{ 12, 15 }) |bits| {
        const n: u8 = if (factors == 0x22) 6 else 4;
        // Units of a picture 38 x 24.
        const lines: u16 = if (factors == 0x22) 12 else 24;
        const v = try source(gpa, 19, lines, n, bits, bits + factors);
        defer gpa.free(v);
        const jpeg = try raw_testing.subsampledJpeg(gpa, v, .{ .width = 38, .height = 24, .components = 3, .precision = bits, .factors = factors, .stream = stream });
        defer gpa.free(jpeg);
        const d = try ljpeg.Decoder.initSubsampled(jpeg, null);
        try testing.expectEqual(v.len, d.frame.samples());
        try testing.expectEqual(19 * @as(usize, n), d.unitLineLen());
        const out = try gpa.alloc(u16, v.len);
        defer gpa.free(out);
        var it = d.units(if (stream) .stream else .place);
        for (0..lines) |y| {
            const row = out[y * d.unitLineLen() ..][0..d.unitLineLen()];
            try it.next(row, if (y == 0) &.{} else out[(y - 1) * d.unitLineLen() ..][0..d.unitLineLen()], null);
        }
        try testing.expectEqualSlices(u16, v, out);
        // Who does not ask for it is told.
        var why: Diagnostic = .{ .reason = "" };
        try testing.expectError(error.Unsupported, ljpeg.Decoder.init(jpeg, &why));
        try testing.expectEqualStrings("subsampled lossless jpeg", why.reason);
        // A stream that ends early, one with another predictor.
        const cut = try ljpeg.Decoder.initSubsampled(jpeg[0 .. jpeg.len / 2], null);
        it = cut.units(if (stream) .stream else .place);
        const failed = for (0..lines) |y| {
            it.next(out[(y % 2) * d.unitLineLen() ..][0..d.unitLineLen()], out[(1 - y % 2) * d.unitLineLen() ..][0..d.unitLineLen()], null) catch break true;
        } else false;
        try testing.expect(failed);
        const scan = std.mem.find(u8, jpeg, &.{ 0xFF, 0xDA }).?;
        jpeg[scan + 11] = 4;
        try testing.expectError(error.Unsupported, ljpeg.Decoder.initSubsampled(jpeg, &why));
        try testing.expectEqualStrings("subsampled lossless jpeg with restarts or another predictor", why.reason);
    };
}

test "headers: what is refused, and why" {
    const gpa = testing.allocator;
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidData, ljpeg.Decoder.init(&.{ 0xFF, 0xD8 }, &d));
    try testing.expectError(error.InvalidData, ljpeg.Decoder.init(&.{ 1, 2, 3, 4, 5 }, &d));
    try testing.expectEqualStrings("not a jpeg", d.reason);
    // A baseline JPEG (SOF0) is not lossless.
    try testing.expectError(error.Unsupported, ljpeg.Decoder.init(&.{ 0xFF, 0xD8, 0xFF, 0xC0, 0, 11, 8, 0, 1, 0, 1, 1, 1, 0x11, 0 }, &d));
    try testing.expectEqualStrings("jpeg that is not lossless", d.reason);

    const v = try source(gpa, 37, 29, 1, 16, 1);
    defer gpa.free(v);
    const good = try raw_testing.losslessJpeg(gpa, v, .{ .width = 37, .height = 29 });
    defer gpa.free(good);
    const sof = std.mem.indexOf(u8, good, &.{ 0xFF, 0xC3 }).?;

    // A frame of 65535 × 65535 claimed by a few bytes: refused before decoding.
    const huge = try gpa.dupe(u8, good);
    defer gpa.free(huge);
    @memcpy(huge[sof + 5 ..][0..4], &[_]u8{ 0xFF, 0xFF, 0xFF, 0xFF });
    try testing.expectError(error.InvalidData, ljpeg.Decoder.init(huge, &d));
    try testing.expectEqualStrings("lossless jpeg too short for its frame", d.reason);

    // Subsampling, and a predictor that does not exist.
    const bent = try gpa.dupe(u8, good);
    defer gpa.free(bent);
    bent[sof + 11] = 0x21;
    try testing.expectError(error.Unsupported, ljpeg.Decoder.init(bent, &d));
    bent[sof + 11] = 0x11;
    const sos = std.mem.indexOf(u8, bent, &.{ 0xFF, 0xDA }).?;
    bent[sos + 7] = 0;
    try testing.expectError(error.Unsupported, ljpeg.Decoder.init(bent, &d));
    try testing.expectEqualStrings("unknown lossless jpeg predictor", d.reason);
}

/// Headers and decode of any bytes: never a crash, every line of the frame's width.
fn decodeAny(gpa: Allocator, bytes: []const u8) !void {
    const d = ljpeg.Decoder.init(bytes, null) catch return;
    const out = try gpa.alloc(u16, d.frame.samples());
    defer gpa.free(out);
    d.decode(out, null) catch {};
}

test "a stream cut anywhere, or with any byte changed: refused or decoded, never further" {
    const gpa = testing.allocator;
    const v = try source(gpa, 37, 29, 2, 14, 3);
    defer gpa.free(v);
    const good = try raw_testing.losslessJpeg(gpa, v, .{ .width = 37, .height = 29, .components = 2, .precision = 14, .predictor = 6, .restart_lines = 7 });
    defer gpa.free(good);
    const out = try gpa.alloc(u16, v.len);
    defer gpa.free(out);
    for (0..good.len) |cut| {
        // Refused in the headers (or as too short for its frame), or, cut inside the
        // entropy-coded data, an error: never zeros taken for data.
        const d = ljpeg.Decoder.init(good[0..cut], null) catch continue;
        if (cut < good.len - 4) try testing.expectError(error.InvalidData, d.decode(out, null));
    }
    const bent = try gpa.dupe(u8, good);
    defer gpa.free(bent);
    for (0..good.len) |i| {
        bent[i] ^= 0x5A;
        try decodeAny(gpa, bent);
        bent[i] = good[i];
    }
}

test "more tables than any stream uses" {
    const gpa = testing.allocator;
    const v = try source(gpa, 8, 4, 1, 12, 5);
    defer gpa.free(v);
    const jpeg = try raw_testing.losslessJpeg(gpa, v, .{ .width = 8, .height = 4, .precision = 12 });
    defer gpa.free(jpeg);
    const table = "\xff\xc4\x00\x14\x00\x01" ++ @as([16]u8, @splat(0));
    for ([_]usize{ 14, 17 }) |n| {
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(gpa);
        try out.appendSlice(gpa, jpeg[0..2]);
        for (0..n) |_| try out.appendSlice(gpa, table);
        try out.appendSlice(gpa, jpeg[2..]);
        var why: Diagnostic = .{ .reason = "" };
        if (n == 14) {
            _ = try ljpeg.Decoder.init(out.items, null);
        } else {
            try testing.expectError(error.InvalidData, ljpeg.Decoder.init(out.items, &why));
            try testing.expectEqualStrings("too many huffman tables", why.reason);
        }
    }
}

fn unitsAny(gpa: Allocator, bytes: []const u8) !void {
    const d = try ljpeg.Decoder.initSubsampled(bytes, null);
    if (d.frame.sampling == .full) return;
    const line = d.unitLineLen();
    const two = try gpa.alloc(u16, 2 * line);
    defer gpa.free(two);
    for ([_]ljpeg.Order{ .place, .stream }) |order| {
        var it = d.units(order);
        for (0..d.frame.height / d.frame.sampling.rows()) |y| {
            it.next(two[y % 2 * line ..][0..line], two[(1 - y % 2) * line ..][0..line], null) catch break;
        }
    }
}

test "fuzz: shared colours" {
    const gpa = testing.allocator;
    var seeds: [2][]const u8 = undefined;
    var made: usize = 0;
    defer for (seeds[0..made]) |s| gpa.free(s);
    for ([_]u8{ 0x21, 0x22 }, &seeds) |factors, *s| {
        const v = try source(gpa, 5, 4, if (factors == 0x22) 6 else 4, 12, 8);
        defer gpa.free(v);
        s.* = try raw_testing.subsampledJpeg(gpa, v, .{ .width = 10, .height = if (factors == 0x22) 8 else 4, .components = 3, .precision = 12, .factors = factors });
        made += 1;
        try core.testing.expectAllocationFailureSafe(unitsAny, s.*);
    }
    try core.testing.fuzzParser(unitsAny, &seeds);
}

test "allocation failure" {
    const gpa = testing.allocator;
    const v = try source(gpa, 8, 4, 1, 12, 5);
    defer gpa.free(v);
    const jpeg = try raw_testing.losslessJpeg(gpa, v, .{ .width = 8, .height = 4, .precision = 12 });
    defer gpa.free(jpeg);
    try core.testing.expectAllocationFailureSafe(decodeAny, jpeg);
}

test "fuzz: lossless JPEG" {
    const gpa = testing.allocator;
    const v = try source(gpa, 9, 7, 2, 12, 6);
    defer gpa.free(v);
    const seed1 = try raw_testing.losslessJpeg(gpa, v, .{ .width = 9, .height = 7, .components = 2, .precision = 12, .predictor = 4, .restart_lines = 2 });
    defer gpa.free(seed1);
    const seed2 = try raw_testing.losslessJpeg(gpa, v, .{ .width = 18, .height = 7, .precision = 12 });
    defer gpa.free(seed2);
    try core.testing.fuzzParser(decodeAny, &.{ seed1, seed2 });
}
