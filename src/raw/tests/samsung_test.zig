//! Tests of the SRW reader, on small files of `testing.srwFile`.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const loader = @import("../load.zig");
const SensorImage = @import("../SensorImage.zig");
const raw_testing = @import("../testing.zig");
const Field = raw_testing.TiffBuilder.Field;

/// Samples near one another, some far.
fn noise(gpa: Allocator, n: usize, max: u16, seed: u64) ![]u16 {
    const out = try gpa.alloc(u16, n);
    var prng: std.Random.DefaultPrng = .init(seed);
    const random = prng.random();
    for (out, 0..) |*v, k| v.* = if (k % 37 == 0) random.uintAtMost(u16, max) else max / 2 + random.uintAtMost(u16, 60);
    return out;
}

fn load(file: []const u8) !SensorImage {
    return loader.load(testing.allocator, testing.io, .init(file), null);
}

fn loadAny(gpa: Allocator, bytes: []const u8) !void {
    var image = loader.load(gpa, core.testing.fuzz_io, .init(bytes), null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    image.deinit(gpa);
}

fn hammer(files: []const []const u8) !void {
    for (files) |f| {
        try testing.expect(f.len <= core.testing.max_fuzz_input);
        try core.testing.expectAllocationFailureSafe(loadAny, f);
        for (0..f.len) |n| try loadAny(testing.allocator, f[0..n]);
    }
    try core.testing.fuzzParser(loadAny, files);
}

/// The key of every camera seen, and `v` with it added.
const key: Field = .{ .tag = 0xA020, .value = .{ .longs = &.{ 305, 72, 737, 456, 282, 307, 519, 724, 13, 505, 193 } } };

test "every layout, both byte orders" {
    const gpa = testing.allocator;
    const Case = struct { o: raw_testing.SrwOptions, width: u32 = 96 };
    for ([_]Case{
        .{ .o = .{ .layout = .words } },
        .{ .o = .{ .layout = .packed12 } },
        .{ .o = .{} },
        .{ .o = .{}, .width = 90 }, // a row ends within a block
        .{ .o = .{ .layout = .huffman } },
        .{ .o = .{ .layout = .blocks } },
        .{ .o = .{ .layout = .blocks, .bits = 14 } },
        .{ .o = .{ .layout = .blocks, .options = 1 } },
        .{ .o = .{ .layout = .blocks, .options = 2 } },
        .{ .o = .{ .layout = .blocks, .options = 7 } },
    }) |c| for ([_]std.builtin.Endian{ .big, .little }) |endian| {
        const px = try noise(gpa, c.width * 12, if (c.o.bits == 14) 16383 else 4095, 1);
        defer gpa.free(px);
        var o = c.o;
        o.endian = endian;
        const file = try raw_testing.srwFile(gpa, px, c.width, o);
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqualSlices(u16, px, image.pixels);
        try testing.expectEqual(@as(f32, if (c.o.bits == 14) 16383 else 4095), image.white[0]);
    };
}

/// A distortion field of 32 bytes: one, a·10^-12, b·10^-20, zero, the key from `from` taken off.
fn distortion(from: usize, a: i32, b: i32) [32]u8 {
    var out: [32]u8 = undefined;
    for ([8]i32{ 1, 0, a, -12, b, -20, 0, 0 }, 0..) |v, k| std.mem.writeInt(i32, out[k * 4 ..][0..4], v - @as(i32, @intCast(key.value.longs[(from + k) % 11])), .big);
    return out;
}

test "a lens's distortion, when the camera corrected it" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 96 * 64, 4095, 2);
    defer gpa.free(px);
    // Strong, for so small a picture: half a diagonal of 57.7 pixels.
    const a = -20_000_000;
    const yes = distortion(0, a, 900_000);
    const made = distortion(2, a, 900_000);
    const no = distortion(0, 0, 0);
    const not_made = distortion(2, 0, 0);
    const Case = struct { lens: []const u8, corrected: ?[]const u8, on: bool };
    for ([_]Case{
        .{ .lens = &yes, .corrected = &made, .on = true },
        .{ .lens = &yes, .corrected = null, .on = true },
        .{ .lens = &yes, .corrected = &not_made, .on = false },
        .{ .lens = &no, .corrected = null, .on = false },
        .{ .lens = yes[0..28], .corrected = null, .on = false },
    }) |c| {
        const fields = [_]Field{ key, .{ .tag = 0xA050, .value = .{ .undef = c.lens } }, .{ .tag = 0xA057, .value = .{ .undef = c.corrected orelse "" } } };
        const file = try raw_testing.srwFile(gpa, px, 96, .{ .note = fields[0..if (c.corrected == null) 2 else 3] });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        const d = image.lens.distortion orelse {
            try testing.expect(!c.on);
            continue;
        };
        try testing.expect(c.on);
        // A barrel keeps its centre as large as it was.
        try testing.expectApproxEqAbs(1, d[3], 1e-3);
        const r2: f64 = 48 * 48 + 32 * 32;
        const q: f64 = d[3];
        const at = q * (1 + q * q * (d[0] + q * q * (d[1] + q * q * d[2])));
        try testing.expectApproxEqAbs(1 + a * 1e-12 * r2 + 900_000e-20 * r2 * r2, at, 1e-4);
    }
}

test "words are signed: noise below black is black" {
    const gpa = testing.allocator;
    var px = [_]u16{ 0, 1, 4095, 65535, 65000, 7, 8, 9 };
    const file = try raw_testing.srwFile(gpa, &px, 4, .{ .layout = .words });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, &.{ 0, 1, 4095, 0, 0, 7, 8, 9 }, image.pixels);
}

test "blocks with loss: the scale of the differences, a sample past the top" {
    const gpa = testing.allocator;
    // One row of sixteen: the scale raised to 2, sizes of 3 bits, then 1 for each sample.
    var file_bits: [16 + 32]u8 = @splat(0);
    file_bits[9] = 0;
    std.mem.writeInt(u16, file_bits[12..14], 4085, .little);
    var bits: u128 = 0;
    var n: u8 = 0;
    const put = struct {
        fn put(b: *u128, at: *u8, v: u128, len: u8) void {
            at.* += len;
            b.* |= v << @intCast(128 - at.*);
        }
    }.put;
    put(&bits, &n, 2, 2); // scale + 2
    put(&bits, &n, 1, 1); // from the left
    put(&bits, &n, 0, 1); // sizes follow
    put(&bits, &n, 0xFF, 8);
    for (0..4) |_| put(&bits, &n, 3, 4);
    for (0..16) |k| put(&bits, &n, if (k == 0) 0 else 1, 3);
    for (0..4) |k| std.mem.writeInt(u32, file_bits[16 + k * 4 ..][0..4], @truncate(bits >> @intCast(96 - k * 32)), .little);
    const px: [16]u16 = @splat(0);
    const file = try raw_testing.srwFile(gpa, &px, 16, .{ .layout = .blocks, .data = &file_bits });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    // 4085 + d · 5 + 2, at most 4095.
    try testing.expectEqual(4087, image.pixels[0]);
    for (image.pixels[1..]) |v| try testing.expectEqual(4092, v);
}

test "levels, borders, white balance, Smart Range" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 12, 4095, 2);
    defer gpa.free(px);
    const note = [_]Field{
        .{ .tag = 0xA010, .value = .{ .longs = &.{ 0, 0, 48, 12, 4, 2, 44, 10 } } },
        .{ .tag = 0xA012, .value = .{ .shorts = &.{1} } },
        key,
        .{ .tag = 0xA021, .value = .{ .longs = &.{ 8192 + 305, 4096 + 72, 4096 + 737, 5120 + 456 } } },
        .{ .tag = 0xA028, .value = .{ .longs = &.{ 32 + 305, 33 + 72, 34 + 737, 35 + 456 } } },
    };
    const file = try raw_testing.srwFile(gpa, px, 48, .{ .note = &note });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    // Green, red, blue, green.
    try testing.expectEqualSlices(f32, &.{ 33, 32, 35, 34 }, image.black.levels);
    try testing.expectEqual([3]f64{ 0.5, 1, 0.8 }, image.color.as_shot_neutral.?);
    try testing.expectEqual(core.Rect{ .x = 4, .y = 2, .width = 40, .height = 8 }, image.crop);
    try testing.expectEqual(1, image.color.baseline_exposure);
}

test "bodies known by their sensor's size: packing, pattern, borders" {
    const gpa = testing.allocator;
    const w = 4704;
    const h = 3124;
    const bytes = try gpa.alloc(u8, w * h / 2 * 3);
    defer gpa.free(bytes);
    for (0..w * h / 2) |k| bytes[k * 3 ..][0..3].* = .{ 0x12, 0x34, 0x56 };
    const none = try gpa.alloc(u16, w * h);
    defer gpa.free(none);
    const file = try raw_testing.srwFile(gpa, none, w, .{ .layout = .packed12, .data = bytes, .model = "NX10\x00" });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, &.{ 0x123, 0x456, 0x123 }, image.pixels[0..3]);
    try testing.expectEqual(core.Rect{ .x = 20, .y = 12, .width = 4592, .height = 3056 }, image.crop);
    try testing.expectEqual(3750, image.white[0]);
    try testing.expectEqual(.database, image.color.source);
}

test "what is refused, and why" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 12, 4095, 6);
    defer gpa.free(px);
    const some: [80]u8 = @splat(0x55);
    const cases = [_]struct { o: raw_testing.SrwOptions, err: anyerror = error.Unsupported, reason: []const u8 }{
        .{ .o = .{ .cfa = &.{ 0, 0, 1, 2 } }, .reason = "srw colour filter pattern not bayer" },
        .{ .o = .{ .bits = 10 }, .reason = "srw bits per sample not 12 or 14" },
        .{ .o = .{ .layout = .words, .data = &some }, .reason = "srw packing not known" },
        .{ .o = .{ .layout = .packed12, .data = &some }, .reason = "srw packing not known" },
        .{ .o = .{ .layout = .huffman, .data = some[0..20] }, .err = error.InvalidData, .reason = "sensor data too short for its size" },
        .{ .o = .{ .layout = .huffman, .data = &some }, .err = error.InvalidData, .reason = "compressed sensor data corrupt" },
        .{ .o = .{ .layout = .blocks, .data = &some }, .err = error.InvalidData, .reason = "compressed sensor data corrupt" },
    };
    for (cases) |c| {
        const file = try raw_testing.srwFile(gpa, px, 48, c.o);
        defer gpa.free(file);
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, loader.load(gpa, testing.io, .init(file), &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
}

test "allocation failure, a file cut anywhere, fuzz" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 32 * 5, 4095, 8);
    defer gpa.free(px);
    const files = [_][]const u8{
        try raw_testing.srwFile(gpa, px, 32, .{ .note = &.{ key, .{ .tag = 0xA028, .value = .{ .longs = &.{ 337, 104, 769, 488 } } } } }),
        try raw_testing.srwFile(gpa, px, 32, .{ .layout = .huffman }),
        try raw_testing.srwFile(gpa, px, 32, .{ .layout = .blocks, .note = &.{.{ .tag = 0xA010, .value = .{ .longs = &.{ 0, 0, 32, 5, 2, 2, 30, 4 } } }} }),
        try raw_testing.srwFile(gpa, px, 32, .{ .layout = .packed12, .endian = .little }),
    };
    defer for (files) |f| gpa.free(f);
    try hammer(&files);
}
