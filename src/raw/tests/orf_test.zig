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
    try orf.decompress(stream[7..], width, height, out);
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
        try testing.expectError(error.Truncated, orf.decompress(stream[7..cut], w, h, out));
    }
    var prng: std.Random.DefaultPrng = .init(3);
    const junk = try gpa.alloc(u8, stream.len);
    defer gpa.free(junk);
    for (0..200) |_| {
        prng.random().bytes(junk);
        orf.decompress(junk, w, h, out) catch {};
    }
    @memset(junk, 0xFF);
    try testing.expectError(error.OutOfRange, orf.decompress(junk, w, h, out));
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
            try orf.decompress(bytes[2..], w, h, out[0 .. w * h]);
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
