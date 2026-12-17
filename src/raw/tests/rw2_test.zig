//! Tests of the RW2 decoder. Pixel-exactness on real files is checked by the corpus tool
//! against LibRaw; here the data is produced by an independent test encoder.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const rw2 = @import("../rw2.zig");
const loader = @import("../load.zig");
const Metadata = @import("../Metadata.zig");
const SensorImage = @import("../SensorImage.zig");
const raw_testing = @import("../testing.zig");

/// Smooth samples every layout can code exactly: a triangle wave in x and y (steps of at
/// most 60 between sites two apart) plus a little grain, from 200 to 3200.
fn smooth(gpa: Allocator, width: u32, height: u32, seed: u64) ![]u16 {
    const px = try gpa.alloc(u16, @as(usize, width) * height);
    var prng: std.Random.DefaultPrng = .init(seed);
    for (px, 0..) |*p, k| {
        const x: i64 = @intCast(k % width);
        const y: i64 = @intCast(k / width);
        const tx = @abs(@mod(x, 80) - 40); // 0 to 40
        const ty = @abs(@mod(y, 60) - 30);
        p.* = @intCast(200 + tx * 25 + ty * 30 + @as(u64, @intCast(x & 1)) * 300 + prng.random().uintLessThan(u32, 20));
    }
    return px;
}

fn roundTrip(layout: raw_testing.Rw2Layout, width: u32, height: u32, seed: u64) !void {
    const gpa = testing.allocator;
    const px = try smooth(gpa, width, height, seed);
    defer gpa.free(px);
    const data = try raw_testing.rw2Data(gpa, layout, px, width);
    defer gpa.free(data);
    const out = try gpa.alloc(u16, px.len);
    defer gpa.free(out);
    switch (layout) {
        .format4 => rw2.decodeCoded(data, width, out),
        .format5_12 => rw2.unpackPlain(.plain12, data, out),
        .format5_14 => rw2.unpackPlain(.plain14, data, out),
        .format6_12 => rw2.decodeStepped(data, out),
    }
    try testing.expectEqualSlices(u16, px, out);
}

test "round trip: every layout, one block and several" {
    for ([_]raw_testing.Rw2Layout{ .format4, .format6_12 }) |l| {
        try roundTrip(l, 14, 1, 1);
        try roundTrip(l, 28, 6, 2);
        // 1400 × 40 samples: 4000 chunks, several blocks, the last one partly used.
        try roundTrip(l, 1400, 40, 3);
    }
    try roundTrip(.format5_12, 10, 1, 4);
    try roundTrip(.format5_12, 1000, 40, 5);
    try roundTrip(.format5_14, 9, 3, 6);
    try roundTrip(.format5_14, 990, 40, 7);
}

test "format 5: the extremes of each bit depth" {
    const gpa = testing.allocator;
    var px: [90]u16 = undefined;
    for (&px, 0..) |*p, k| p.* = if (k % 2 == 0) 0x3FFF else @intCast(k);
    const data = try raw_testing.rw2Data(gpa, .format5_14, &px, 9);
    defer gpa.free(data);
    var out: [90]u16 = undefined;
    rw2.unpackPlain(.plain14, data, &out);
    try testing.expectEqualSlices(u16, &px, &out);
}

test "format 6: results lose an offset of 15, clamped to 12 bits" {
    // A chunk of fields from the top: first values 10 and 4095, then steps of +200 (both
    // parities at scale 1, base 0x80); even sites: 10 → 0 clamped; odd: 4095 + 72 → 0xFFF.
    var w: u128 = 0;
    var left: u8 = 128;
    const put = struct {
        fn f(v: *u128, l: *u8, value: u32, bits: u7) void {
            l.* -= bits;
            v.* |= @as(u128, value) << @intCast(l.*);
        }
    }.f;
    put(&w, &left, 10, 12);
    put(&w, &left, 4095, 12);
    for (2..14) |i| {
        if (i % 3 == 2) put(&w, &left, 0, 2);
        put(&w, &left, 200, 8);
    }
    var data: [16]u8 = undefined;
    std.mem.writeInt(u128, &data, w, .little);
    var out: [14]u16 = undefined;
    rw2.decodeStepped(&data, &out);
    try testing.expectEqual(0, out[0]); // 10 − 15
    try testing.expectEqual(4080, out[1]);
    // An even site after a first value of 10 (not above the base): the step alone, 200.
    try testing.expectEqual(200 - 15, out[2]);
    try testing.expectEqual(0xFFF, out[3]); // 4095 + 200 − 128 − 15, clamped
}

test "format 4: the scale codes, a group that starts at zero, a stream past the data" {
    // Hand-made bits through the test encoder's chunk order: one chunk of 14 samples.
    const gpa = testing.allocator;
    const px: [14]u16 = .{ 1000, 2000, 1000, 2000, 1000, 2000, 1000, 2000, 1000, 2000, 1000, 2000, 1000, 2000 };
    const data = try raw_testing.rw2Data(gpa, .format4, &px, 14);
    defer gpa.free(data);
    var out: [28]u16 = undefined;
    // Two rows asked of one row's data: the second reads the zeros that pad the block.
    rw2.decodeCoded(data, 14, &out);
    try testing.expectEqualSlices(u16, &px, out[0..14]);
    // A group of zero bits: first values read as 0 until the 12th site, which takes 12 bits.
    try testing.expectEqualSlices(u16, &@as([14]u16, @splat(0)), out[14..]);
    // Beyond the data entirely: zeros, never a read outside it.
    var many: [14 * 2000]u16 = undefined;
    rw2.decodeCoded(data, 14, &many);
    try testing.expectEqual(0, many[many.len - 1]);
}

test "fuzz: the format 4 and 6 decoders on any bytes" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 28, 2, 8);
    defer gpa.free(px);
    const v4 = try raw_testing.rw2Data(gpa, .format4, px, 28);
    defer gpa.free(v4);
    const v6 = try raw_testing.rw2Data(gpa, .format6_12, px, 28);
    defer gpa.free(v6);
    // The first byte picks the layout and the width; the rest is the data, padded to a block.
    const seed4 = try std.mem.concat(gpa, u8, &.{ &.{0}, v4[0x1FF8..][0..64] });
    defer gpa.free(seed4);
    const seed6 = try std.mem.concat(gpa, u8, &.{ &.{1}, v6 });
    defer gpa.free(seed6);
    try core.testing.fuzzParser(struct {
        fn parse(_: Allocator, bytes: []const u8) !void {
            if (bytes.len < 1) return;
            var block: [rw2.block]u8 = @splat(0);
            const in = bytes[1..@min(bytes.len, 1 + rw2.block)];
            // Into the part of the block read first.
            @memcpy(block[0x1FF8..][0..@min(in.len, rw2.block - 0x1FF8)], in[0..@min(in.len, rw2.block - 0x1FF8)]);
            var out: [14 * 64]u16 = undefined;
            const width: u32 = 14 * (1 + @as(u32, bytes[0] >> 1) % 4);
            if (bytes[0] & 1 == 0) {
                rw2.decodeCoded(&block, width, out[0 .. width * 16]);
            } else {
                @memcpy(block[0..in.len], in);
                rw2.decodeStepped(&block, &out);
                for (out) |v| try testing.expect(v <= 0xFFF);
            }
        }
    }.parse, &.{ seed4, seed6 });
}

test "decode: an RW2 file, its size, its errors and their reasons" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 56, 20, 9);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, 56, .{});
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    try testing.expectEqual(.rw2, m.tiff.kind);
    var image = try rw2.decode(gpa, m, null);
    defer image.deinit(gpa);
    try testing.expectEqual(56, image.width);
    try testing.expectEqual(20, image.height);
    try testing.expectEqualSlices(u16, px, image.pixels);

    var d: Diagnostic = .{ .reason = "" };
    // Data that would end past the file: the block it needs is not all there.
    const offset = m.ifd0.find(rw2.tag.raw_data_offset).?;
    const oat: usize = @intCast(@intFromPtr(offset.field.ptr) - @intFromPtr(file.ptr));
    const was = std.mem.readInt(u32, file[oat..][0..4], .little);
    std.mem.writeInt(u32, file[oat..][0..4], @intCast(file.len - rw2.block + 1), .little);
    try testing.expectError(error.InvalidData, rw2.decode(gpa, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("sensor data outside the file", d.reason);
    std.mem.writeInt(u32, file[oat..][0..4], was, .little);

    // Format 8 and others: not read yet.
    const format = m.ifd0.find(rw2.tag.raw_format).?;
    const at: usize = @intCast(@intFromPtr(format.field.ptr) - @intFromPtr(file.ptr));
    const keep = file[at];
    file[at] = 8;
    try testing.expectError(error.Unsupported, rw2.decode(gpa, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("rw2 raw format not read yet (4 and 5 are)", d.reason);
    try testing.expectEqual(8, d.value.?);
    file[at] = keep;

    // A size over the limits: refused before any allocation.
    const width = m.ifd0.find(rw2.tag.sensor_width).?;
    const wat: usize = @intCast(@intFromPtr(width.field.ptr) - @intFromPtr(file.ptr));
    std.mem.writeInt(u16, file[wat..][0..2], 0, .little);
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    try testing.expectError(error.InvalidData, rw2.decode(failing.allocator(), try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("sensor size out of limits", d.reason);
    try testing.expect(!failing.has_induced_failure);
}

test "format 5: a width not of whole chunks is not read" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 20, 4, 10);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, 20, .{ .layout = .format5_12 });
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    const width = m.ifd0.find(rw2.tag.sensor_width).?;
    const at: usize = @intCast(@intFromPtr(width.field.ptr) - @intFromPtr(file.ptr));
    std.mem.writeInt(u16, file[at..][0..2], 15, .little);
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.Unsupported, rw2.decode(gpa, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("rw2 width not whole chunks", d.reason);
}

test "load: levels, borders, crop, pattern and white balance from Panasonic's tags" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 28, 12, 11);
    defer gpa.free(px);
    // Borders 1 in from the left (odd: the pattern seen from there is GRBG), crop within.
    const file = try raw_testing.rw2File(gpa, px, 28, .{
        .borders = .{ 1, 2, 27, 12 },
        .crop = .{ 3, 2, 25, 10 },
        .black = .{ 100, 110, 120 },
        .wb = .{ 512, 256, 384 },
    });
    defer gpa.free(file);
    var image = try loader.load(gpa, testing.io, .init(file), null);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, px, image.pixels);
    try testing.expectEqual(SensorImage.Cfa.bayer("RGGB"), image.cfa.?);
    try testing.expectEqual(core.Rect{ .x = 1, .y = 2, .width = 26, .height = 10 }, image.active_area);
    try testing.expectEqual(core.Rect{ .x = 3, .y = 2, .width = 22, .height = 8 }, image.crop);
    // Format 4 writes the levels 15 low; by position from the active area's corner (G R / B G).
    try testing.expectEqualSlices(f32, &.{ 125, 115, 135, 125 }, image.black.levels);
    try testing.expectEqual(@as([4]f32, @splat(4095)), image.white);
    try testing.expectEqual([3]f64{ 0.5, 1, 256.0 / 384.0 }, image.color.as_shot_neutral.?);
    try testing.expectEqual(.none, image.color.source);
}

test "load: format 5 and 6 levels as written, 14 bits, a known camera, borders outside ignored" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 18, 4, 12);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, 18, .{
        .layout = .format5_14,
        .model = "DC-GH5S",
        .cfa = 4,
        .borders = .{ 0, 0, 40, 4 },
        .wb = null,
    });
    defer gpa.free(file);
    var image = try loader.load(gpa, testing.io, .init(file), null);
    defer image.deinit(gpa);
    try testing.expectEqual(SensorImage.Cfa.bayer("BGGR"), image.cfa.?);
    try testing.expectEqual(core.Rect.sized(18, 4), image.active_area);
    try testing.expectEqual(image.active_area, image.crop);
    try testing.expectEqualSlices(f32, &.{ 130, 129, 129, 128 }, image.black.levels);
    // The database's colour; its file's own white (the model has none of its own).
    try testing.expectEqual(.database, image.color.source);
    try testing.expectEqual(@as([4]f32, @splat(16383)), image.white);
    try testing.expectEqual(null, image.color.as_shot_neutral);

    const px6 = try smooth(gpa, 28, 4, 13);
    defer gpa.free(px6);
    const gh5m2 = try raw_testing.rw2File(gpa, px6, 28, .{ .layout = .format6_12, .model = "DC-GH5M2" });
    defer gpa.free(gh5m2);
    var six = try loader.load(gpa, testing.io, .init(gh5m2), null);
    defer six.deinit(gpa);
    try testing.expectEqualSlices(u16, px6, six.pixels);
    try testing.expectEqualSlices(f32, &.{ 128, 129, 129, 130 }, six.black.levels);
    // Where this model's sites clip, below the file's 12 bits.
    try testing.expectEqual(@as([4]f32, @splat(4070)), six.white);
}

test "load: black levels at or above white are refused" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 14, 2, 14);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, 14, .{ .black = .{ 100, 4081, 100 } });
    defer gpa.free(file);
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidData, loader.load(gpa, testing.io, .init(file), &d));
    try testing.expectEqualStrings("rw2 black level not below white", d.reason);
}

fn loadAny(gpa: Allocator, bytes: []const u8) !void {
    var image = loader.load(gpa, testing.io, .init(bytes), null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    image.deinit(gpa);
}

test "allocation failure, a file cut anywhere, fuzz" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 28, 2, 15);
    defer gpa.free(px);
    // Format 6 has no blocks: a whole file fits the fuzzer's inputs.
    const small = try raw_testing.rw2File(gpa, px, 28, .{ .layout = .format6_12, .borders = .{ 2, 0, 26, 2 }, .crop = .{ 2, 0, 24, 2 } });
    defer gpa.free(small);
    try testing.expect(small.len <= core.testing.max_fuzz_input);
    const v4 = try raw_testing.rw2File(gpa, px, 28, .{});
    defer gpa.free(v4);
    for ([_][]const u8{ small, v4 }) |f| try core.testing.expectAllocationFailureSafe(loadAny, f);
    for (0..small.len) |cut| try loadAny(gpa, small[0..cut]);
    try core.testing.fuzzParser(loadAny, &.{small});
}
