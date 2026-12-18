//! Tests of the ORF decoder. Pixel-exactness on real files is checked by the corpus tool
//! against LibRaw; here the stream is produced by an independent test encoder.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const orf = @import("../orf.zig");
const Metadata = @import("../Metadata.zig");
const raw_testing = @import("../testing.zig");

fn roundTrip(pixels: []const u16, width: u32, height: u32) !void {
    const stream = try raw_testing.olympusCompress(testing.allocator, pixels, width, height);
    defer testing.allocator.free(stream);
    const out = try testing.allocator.alloc(u16, pixels.len);
    defer testing.allocator.free(out);
    try orf.decompress(stream[7..], width, height, 0xFFF, out);
    try testing.expectEqualSlices(u16, pixels, out);
}

test "round trip: sizes from 1×1, smooth, random, extreme values" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 1, 1 }, .{ 2, 2 }, .{ 3, 5 }, .{ 5, 3 }, .{ 64, 48 }, .{ 131, 7 } }) |size| {
        const w, const h = size;
        const smooth = try raw_testing.sensorPattern(gpa, w, h, 1);
        defer gpa.free(smooth);
        try roundTrip(smooth, w, h);

        const noise = try gpa.alloc(u16, @as(usize, w) * h);
        defer gpa.free(noise);
        var prng: std.Random.DefaultPrng = .init(w * 31 + h);
        for (noise) |*p| p.* = prng.random().uintAtMost(u16, 4095);
        try roundTrip(noise, w, h);

        for (noise, 0..) |*p, k| p.* = if (k % 3 == 0) 4095 else 0; // the largest jumps
        try roundTrip(noise, w, h);
    }
}

test "a stream cut anywhere is refused; garbage never crashes" {
    const gpa = testing.allocator;
    const w = 40;
    const h = 12;
    const px = try raw_testing.sensorPattern(gpa, w, h, 2);
    defer gpa.free(px);
    const stream = try raw_testing.olympusCompress(gpa, px, w, h);
    defer gpa.free(stream);
    const out = try gpa.alloc(u16, px.len);
    defer gpa.free(out);
    // The last bytes may hold only padding bits; cut where real bits are lost.
    for (7..stream.len - 2) |cut| {
        try testing.expectError(error.Truncated, orf.decompress(stream[7..cut], w, h, 0xFFF, out));
    }
    var prng: std.Random.DefaultPrng = .init(3);
    const junk = try gpa.alloc(u8, stream.len);
    defer gpa.free(junk);
    for (0..200) |_| {
        prng.random().bytes(junk);
        orf.decompress(junk, w, h, 0xFFF, out) catch {};
    }
    @memset(junk, 0xFF);
    try testing.expectError(error.OutOfRange, orf.decompress(junk, w, h, 0xFFF, out));
}

test "decode: an ORF file, its errors and their reasons" {
    const gpa = testing.allocator;
    const w = 64;
    const h = 48;
    const px = try raw_testing.sensorPattern(gpa, w, h, 4);
    defer gpa.free(px);
    const file = try raw_testing.compressedOrf(gpa, px, w, h);
    defer gpa.free(file);

    const m = try Metadata.read(.init(file), null);
    var image = try orf.decode(gpa, m, null);
    defer image.deinit(gpa);
    try testing.expectEqual(w, image.width);
    try testing.expectEqual(h, image.height);
    try testing.expectEqualSlices(u16, px, image.pixels);
    try testing.expectEqualSlices(u16, px[w..][0..w], image.row(1));

    var d: Diagnostic = .{ .reason = "" };
    // A strip longer than the file.
    const count = m.ifd0.find(0x0117).?;
    const at: usize = @intCast(@intFromPtr(count.field.ptr) - @intFromPtr(file.ptr));
    std.mem.writeInt(u32, file[at..][0..4], @intCast(file.len), .little);
    try testing.expectError(error.InvalidData, orf.decode(gpa, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("sensor data outside the file", d.reason);

    // A metadata-only file (no strip): not a layout we decode.
    const om1 = try raw_testing.omSystemOrf(gpa);
    defer gpa.free(om1);
    try testing.expectError(error.Unsupported, orf.decode(gpa, try Metadata.read(.init(om1), null), &d));
}

test "decode refuses sizes over the limits and data too short, before allocating" {
    const gpa = testing.allocator;
    const px = try raw_testing.sensorPattern(gpa, 8, 8, 5);
    defer gpa.free(px);
    const file = try raw_testing.compressedOrf(gpa, px, 8, 8);
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    const width_entry = m.ifd0.find(0x0100).?;
    const at: usize = @intCast(@intFromPtr(width_entry.field.ptr) - @intFromPtr(file.ptr));

    var d: Diagnostic = .{ .reason = "" };
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 }); // any allocation fails the test
    std.mem.writeInt(u32, file[at..][0..4], 70_000, .little);
    try testing.expectError(error.InvalidData, orf.decode(failing.allocator(), try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("sensor size out of limits", d.reason);
    // 4000 × 8 samples need at least 24 000 bytes; the strip has far fewer.
    std.mem.writeInt(u32, file[at..][0..4], 4000, .little);
    try testing.expectError(error.InvalidData, orf.decode(failing.allocator(), try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("sensor data too short for its size", d.reason);
    try testing.expect(!failing.has_induced_failure);
}

fn decodeAny(gpa: Allocator, bytes: []const u8) !void {
    const m = Metadata.read(.init(bytes), null) catch return;
    var image = orf.decode(gpa, m, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    image.deinit(gpa);
}

test "allocation failure" {
    const gpa = testing.allocator;
    const px = try raw_testing.sensorPattern(gpa, 16, 8, 6);
    defer gpa.free(px);
    const file = try raw_testing.compressedOrf(gpa, px, 16, 8);
    defer gpa.free(file);
    try core.testing.expectAllocationFailureSafe(decodeAny, file);
}

test "fuzz: the decompressor on any stream" {
    const gpa = testing.allocator;
    const px = try raw_testing.sensorPattern(gpa, 16, 8, 7);
    defer gpa.free(px);
    const stream = try raw_testing.olympusCompress(gpa, px, 16, 8);
    defer gpa.free(stream);
    const seed = try std.mem.concat(gpa, u8, &.{ &.{ 16, 8 }, stream[7..] });
    defer gpa.free(seed);
    try core.testing.fuzzParser(struct {
        fn parse(_: Allocator, bytes: []const u8) !void {
            if (bytes.len < 2) return;
            const w: u32 = @max(1, bytes[0] % 64);
            const h: u32 = @max(1, bytes[1] % 64);
            var out: [64 * 64]u16 = undefined;
            try orf.decompress(bytes[2..], w, h, 0xFFF, out[0 .. w * h]);
        }
    }.parse, &.{seed});
}

test "64-bit sizes (LONG8) are refused, never multiplied past 64 bits" {
    const gpa = testing.allocator;
    var b: raw_testing.TiffBuilder = try .initMagic(gpa, .little, "IIRO");
    defer b.deinit();
    const huge = [_]u64{1 << 40};
    b.setFirstIfd(try b.ifd(&.{
        .{ .tag = 0x0100, .value = .{ .long8s = &huge } },
        .{ .tag = 0x0101, .value = .{ .long8s = &huge } },
    }));
    const file = try b.finish();
    defer gpa.free(file);
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidData, orf.decode(gpa, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("sensor size out of limits", d.reason);
    try testing.expectEqual(std.math.maxInt(u64), d.value.?);
}

/// The 12-bit packed layout, written independently of `orf.unpack12`: per ten samples five
/// little-endian triples (low twelve bits first), then a zero pad byte.
fn pack12(gpa: Allocator, pixels: []const u16) ![]u8 {
    const out = try gpa.alloc(u8, pixels.len / 10 * 16);
    for (0..pixels.len / 10) |g| {
        const o = out[g * 16 ..][0..16];
        for (0..5) |k| {
            const v = @as(u32, pixels[g * 10 + k * 2]) | @as(u32, pixels[g * 10 + k * 2 + 1]) << 12;
            o[k * 3] = @truncate(v);
            o[k * 3 + 1] = @truncate(v >> 8);
            o[k * 3 + 2] = @truncate(v >> 16);
        }
        o[15] = 0;
    }
    return out;
}

fn randomPixels(gpa: Allocator, n: usize, max: u16, seed: u64) ![]u16 {
    const px = try gpa.alloc(u16, n);
    var prng: std.Random.DefaultPrng = .init(seed);
    for (px) |*p| p.* = prng.random().uintAtMost(u16, max);
    return px;
}

test "12-bit packed with a pad byte every ten samples (E-M5 II High Res)" {
    const gpa = testing.allocator;
    const w = 20;
    const h = 3;
    const px = try randomPixels(gpa, w * h, 4095, 11);
    defer gpa.free(px);
    const data = try pack12(gpa, px);
    defer gpa.free(data);
    const file = try raw_testing.orfWith(gpa, w, h, .{ .strips = &.{data}, .crop = .{ 0, 0, w, h } });
    defer gpa.free(file);
    var image = try orf.decode(gpa, try Metadata.read(.init(file), null), null);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, px, image.pixels);
}

test "plain 16-bit samples in several strips, the data in the top bits (E-1, E-10, E-20)" {
    const gpa = testing.allocator;
    const w = 6;
    const h = 5;
    for ([_]u16{ 10, 12 }) |bits| {
        const px = try randomPixels(gpa, w * h, (@as(u16, 1) << @intCast(bits)) - 1, bits);
        defer gpa.free(px);
        const bytes = try gpa.alloc(u8, px.len * 2);
        defer gpa.free(bytes);
        for (px, 0..) |p, k| std.mem.writeInt(u16, bytes[k * 2 ..][0..2], p << @intCast(16 - bits), .little);
        // Strips of two rows, the last one short.
        const row = w * 2;
        const strips = [_][]const u8{ bytes[0 .. 2 * row], bytes[2 * row .. 4 * row], bytes[4 * row ..] };
        const file = try raw_testing.orfWith(gpa, w, h, .{ .strips = &strips, .valid_bits = bits });
        defer gpa.free(file);
        var image = try orf.decode(gpa, try Metadata.read(.init(file), null), null);
        defer image.deinit(gpa);
        try testing.expectEqualSlices(u16, px, image.pixels);
    }
}

test "14-bit compressed data after a header of the maker note's length (OM-3)" {
    const gpa = testing.allocator;
    const w = 32;
    const h = 8;
    const px = try raw_testing.sensorPattern(gpa, w, h, 12);
    defer gpa.free(px);
    for (px) |*p| p.* = p.* * 4 + 8000; // over 12 bits
    const stream = try raw_testing.olympusCompress(gpa, px, w, h);
    defer gpa.free(stream);
    const longer = try std.mem.concat(gpa, u8, &.{ "\x00", stream }); // 8 header bytes
    defer gpa.free(longer);
    const file = try raw_testing.orfWith(gpa, w, h, .{ .strips = &.{longer}, .valid_bits = 14, .stream_header = 6 });
    defer gpa.free(file);
    var image = try orf.decode(gpa, try Metadata.read(.init(file), null), null);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, px, image.pixels);

    // Read as 12 bits, the same stream is out of range.
    const as12 = try raw_testing.orfWith(gpa, w, h, .{ .strips = &.{longer}, .stream_header = 6 });
    defer gpa.free(as12);
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidData, orf.decode(gpa, try Metadata.read(.init(as12), null), &d));
    try testing.expectEqualStrings("compressed sensor data decodes out of its bit depth", d.reason);
    // A header longer than any camera writes.
    const long = try raw_testing.orfWith(gpa, w, h, .{ .strips = &.{longer}, .valid_bits = 14, .stream_header = 40 });
    defer gpa.free(long);
    try testing.expectError(error.Unsupported, orf.decode(gpa, try Metadata.read(.init(long), null), &d));
    try testing.expectEqualStrings("orf stream header not understood", d.reason);
}

test "strips: counts that match no layout, a strip outside the file" {
    const gpa = testing.allocator;
    var d: Diagnostic = .{ .reason = "" };
    const data: [40]u8 = @splat(0);
    // Two strips holding fewer bytes than plain samples need.
    const two = try raw_testing.orfWith(gpa, 4, 4, .{ .strips = &.{ data[0..10], data[10..20] } });
    defer gpa.free(two);
    try testing.expectError(error.Unsupported, orf.decode(gpa, try Metadata.read(.init(two), null), &d));
    try testing.expectEqualStrings("orf layout not supported yet", d.reason);
    // More bytes than plain samples need.
    const many = try raw_testing.orfWith(gpa, 4, 4, .{ .strips = &.{&data} });
    defer gpa.free(many);
    try testing.expectError(error.Unsupported, orf.decode(gpa, try Metadata.read(.init(many), null), &d));
    // Odd strips (3 and 1 bytes) adding up to a 2 × 1 picture's bytes but one sample short.
    const odd = try raw_testing.orfWith(gpa, 2, 1, .{ .strips = &.{ data[0..3], data[3..4] } });
    defer gpa.free(odd);
    try testing.expectError(error.InvalidData, orf.decode(gpa, try Metadata.read(.init(odd), null), &d));
    try testing.expectEqualStrings("sensor strips end mid-sample", d.reason);
    // The second strip's count runs past the end of the file.
    const file = try raw_testing.orfWith(gpa, 4, 4, .{ .strips = &.{ data[0..16], data[16..32] } });
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    const counts = m.ifd0.find(0x0117).?;
    const at: usize = @intCast(counts.offset + 4);
    std.mem.writeInt(u32, file[at..][0..4], @intCast(file.len), .little);
    try testing.expectError(error.InvalidData, orf.decode(gpa, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("sensor data outside the file", d.reason);
}

test "allocation failure and fuzz: the packed and plain layouts" {
    const gpa = testing.allocator;
    const px = try randomPixels(gpa, 20 * 2, 4095, 13);
    defer gpa.free(px);
    const data = try pack12(gpa, px);
    defer gpa.free(data);
    const packed_file = try raw_testing.orfWith(gpa, 20, 2, .{ .strips = &.{data} });
    defer gpa.free(packed_file);
    try core.testing.expectAllocationFailureSafe(decodeAny, packed_file);
    const plain_file = try raw_testing.orfWith(gpa, 4, 2, .{ .strips = &.{ data[0..8], data[8..16] } });
    defer gpa.free(plain_file);
    try core.testing.expectAllocationFailureSafe(decodeAny, plain_file);
    try core.testing.fuzzParser(decodeAny, &.{ packed_file, plain_file });
}
