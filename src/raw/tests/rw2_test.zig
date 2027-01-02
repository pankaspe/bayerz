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
    // Format 6 at 14 bits steps from a base of 512: values above it.
    if (layout == .format6_14) for (px) |*p| {
        p.* += 400;
    };
    const data = try raw_testing.rw2Data(gpa, layout, px, width);
    defer gpa.free(data);
    const out = try gpa.alloc(u16, px.len);
    defer gpa.free(out);
    switch (layout) {
        .format4 => rw2.decodeCoded(data, width, out),
        .format5_12 => rw2.unpackPlain(.plain12, data, out),
        .format5_14 => rw2.unpackPlain(.plain14, data, out),
        .format6_12 => rw2.decodeStepped(.stepped12, data, out),
        .format6_14 => rw2.decodeStepped(.stepped14, data, out),
        .format7_12 => rw2.unpackPlain(.rows12, data, out),
        .format7_14 => rw2.unpackPlain(.rows14, data, out),
        .format8, .old_words, .old_chunks => unreachable, // tested in whole files
    }
    try testing.expectEqualSlices(u16, px, out);
}

test "formats 5, 6 and 7 decoded concurrently match the one-thread decode" {
    const gpa = testing.allocator;
    const layouts = [_]rw2.Layout{ .plain12, .plain14, .stepped12, .stepped14, .rows12, .rows14 };
    for (layouts, 0..) |l, i| {
        // Whole chunks of every layout (9, 10, 11, 14 samples): 17 to 27 blocks, runs of eight
        // a task, the last block partly used.
        const n = 6930 * 36;
        const data = try gpa.alloc(u8, @intCast(rw2.dataSize(l, n, 1)));
        defer gpa.free(data);
        var prng: std.Random.DefaultPrng = .init(i);
        prng.random().bytes(data);
        const one = try gpa.alloc(u16, n);
        defer gpa.free(one);
        const many = try gpa.alloc(u16, n);
        defer gpa.free(many);
        switch (l) {
            .stepped12, .stepped14 => rw2.decodeStepped(l, data, one),
            else => rw2.unpackPlain(l, data, one),
        }
        try rw2.unpackConcurrent(testing.io, l, data, many);
        try testing.expectEqualSlices(u16, one, many);
    }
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
    try roundTrip(.format6_14, 11, 1, 30);
    try roundTrip(.format6_14, 1100, 40, 31);
    try roundTrip(.format7_12, 10, 3, 32);
    try roundTrip(.format7_12, 1000, 40, 33);
    try roundTrip(.format7_14, 9, 2, 34);
    try roundTrip(.format7_14, 990, 40, 35);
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
    rw2.decodeStepped(.stepped12, &data, &out);
    try testing.expectEqual(0, out[0]); // 10 − 15
    try testing.expectEqual(4080, out[1]);
    // An even site after a first value of 10 (not above the base): the step alone, 200.
    try testing.expectEqual(200 - 15, out[2]);
    try testing.expectEqual(0xFFF, out[3]); // 4095 + 200 − 128 − 15, clamped
}

test "format 6 at 14 bits: 11 samples a chunk, wider fields, clamped to 16 bits" {
    // First values 16383 and 600; then steps of 1023 at scale 16 (code 3) for the first group:
    // above the compare value, so not added to the last: 1023 × 16 − 15 = 16353, three times.
    // Then 1000 at scale 1 (base 0x200): added to the last less 512.
    var w: u128 = 0;
    var left: u8 = 128;
    const put = struct {
        fn f(v: *u128, l: *u8, value: u32, bits: u7) void {
            l.* -= bits;
            v.* |= @as(u128, value) << @intCast(l.*);
        }
    }.f;
    put(&w, &left, 16383, 14);
    put(&w, &left, 600, 14);
    for (2..11) |i| {
        if (i % 3 == 2) put(&w, &left, if (i == 2) 3 else 0, 2);
        put(&w, &left, if (i < 5) 1023 else 1000, 10);
    }
    try testing.expectEqual(4, left);
    var data: [16]u8 = undefined;
    std.mem.writeInt(u128, &data, w, .little);
    var out: [11]u16 = undefined;
    rw2.decodeStepped(.stepped14, &data, &out);
    try testing.expectEqual(16383 - 15, out[0]);
    try testing.expectEqual(600 - 15, out[1]);
    try testing.expectEqualSlices(u16, &.{ 16353, 16353, 16353 }, out[2..5]);
    // 16368 + 1000 − 512 − 15, then onward from there.
    try testing.expectEqual(16841, out[5]);
    try testing.expectEqual(16368 + 488 + 488 - 15, out[7]);
    // Above 14 bits, as the S1R's brightest sites: kept. Scale 4 (code 2) every group, steps
    // of 1023: each adds 4092 − 2048 to its parity's last value.
    w = 0;
    left = 128;
    put(&w, &left, 16383, 14);
    put(&w, &left, 16383, 14);
    for (2..11) |i| {
        if (i % 3 == 2) put(&w, &left, 2, 2);
        put(&w, &left, 1023, 10);
    }
    std.mem.writeInt(u128, &data, w, .little);
    rw2.decodeStepped(.stepped14, &data, &out);
    try testing.expectEqual(16383 + 5 * 2044 - 15, out[10]);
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
                rw2.decodeStepped(.stepped12, &block, &out);
                for (out) |v| try testing.expect(v <= 0xFFF);
                var wide: [11 * 64]u16 = undefined;
                rw2.decodeStepped(.stepped14, &block, &wide);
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
    var image = try rw2.decode(gpa, testing.io, m, null);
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
    try testing.expectError(error.InvalidData, rw2.decode(gpa, testing.io, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings("sensor data outside the file", d.reason);
    std.mem.writeInt(u32, file[oat..][0..4], was, .little);

    // Format 9 and others: not read yet.
    const format = m.ifd0.find(rw2.tag.raw_format).?;
    const at: usize = @intCast(@intFromPtr(format.field.ptr) - @intFromPtr(file.ptr));
    const keep = file[at];
    file[at] = 9;
    try testing.expectError(error.Unsupported, rw2.decode(gpa, testing.io, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings(rw2.unread_format, d.reason);
    try testing.expectEqual(9, d.value.?);
    file[at] = keep;

    // A size over the limits: refused before any allocation.
    const width = m.ifd0.find(rw2.tag.sensor_width).?;
    const wat: usize = @intCast(@intFromPtr(width.field.ptr) - @intFromPtr(file.ptr));
    std.mem.writeInt(u16, file[wat..][0..2], 0, .little);
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    try testing.expectError(error.InvalidData, rw2.decode(failing.allocator(), testing.io, try Metadata.read(.init(file), null), &d));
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
    try testing.expectError(error.Unsupported, rw2.decode(gpa, testing.io, try Metadata.read(.init(file), null), &d));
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

    // Format 6 at 14 bits and format 7: levels as written, 14 bits.
    for ([_]raw_testing.Rw2Layout{ .format6_14, .format7_12, .format7_14 }, [_]u32{ 22, 20, 18 }, [_]f32{ 16383, 4095, 16383 }) |l, w, white| {
        const p = try smooth(gpa, w, 4, 14);
        defer gpa.free(p);
        for (p) |*v| v.* += 400;
        const f = try raw_testing.rw2File(gpa, p, w, .{ .layout = l });
        defer gpa.free(f);
        var img = try loader.load(gpa, testing.io, .init(f), null);
        defer img.deinit(gpa);
        try testing.expectEqualSlices(u16, p, img.pixels);
        try testing.expectEqualSlices(f32, &.{ 128, 129, 129, 130 }, img.black.levels);
        try testing.expectEqual(@as([4]f32, @splat(white)), img.white);
    }
}

test "load: under the sensor's own sensitivity, the model's low white and exposure" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 28, 4, 12);
    defer gpa.free(px);
    for ([_]struct { model: []const u8 = "DMC-GX85", iso: u16, white: f32, exposure: f64 }{
        .{ .iso = 100, .white = 2095, .exposure = -1 },
        .{ .iso = 160, .white = 2095, .exposure = -1 },
        .{ .iso = 200, .white = 4095, .exposure = 0 },
        // Under half the depth.
        .{ .model = "DC-TZ200", .iso = 80, .white = 2000, .exposure = -0.4 },
        .{ .model = "DC-ZS200", .iso = 100, .white = 3500, .exposure = 0.1 },
        .{ .model = "DC-ZS200", .iso = 125, .white = 4095, .exposure = 0.1 },
    }) |case| {
        const file = try raw_testing.rw2File(gpa, px, 28, .{ .layout = .format6_12, .model = case.model, .iso = case.iso });
        defer gpa.free(file);
        var image = try loader.load(gpa, testing.io, .init(file), null);
        defer image.deinit(gpa);
        try testing.expectEqual(@as([4]f32, @splat(case.white)), image.white);
        try testing.expectEqual(case.exposure, image.color.baseline_exposure);
    }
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
    var image = loader.load(gpa, core.testing.fuzz_io, .init(bytes), null) catch |err| switch (err) {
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
    const v8 = try raw_testing.rw2File(gpa, px, 28, .{ .layout = .format8, .stripes = &.{ 12, 16 } });
    defer gpa.free(v8);
    try testing.expect(v8.len <= core.testing.max_fuzz_input);
    for ([_][]const u8{ small, v4, v8 }) |f| try core.testing.expectAllocationFailureSafe(loadAny, f);
    for ([_][]const u8{ small, v8 }) |f| for (0..f.len) |cut| try loadAny(gpa, f[0..cut]);
    try core.testing.fuzzParser(loadAny, &.{ small, v8 });
}

/// Any 16-bit samples, steps of every size: smooth areas, noise, both extremes.
fn wild(gpa: Allocator, width: u32, height: u32, seed: u64) ![]u16 {
    const px = try gpa.alloc(u16, @as(usize, width) * height);
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    for (px, 0..) |*p, k| p.* = switch (r.uintLessThan(u8, 5)) {
        0 => 0,
        1 => 0xFFFF,
        2 => r.int(u16),
        else => @intCast(2048 + (k % width) * 7 + r.uintLessThan(u32, 64)),
    };
    return px;
}

fn roundTrip8(width: u32, height: u32, stripes: []const u32, initial: [4]u16, seed: u64) !void {
    const gpa = testing.allocator;
    const px = try wild(gpa, width, height, seed);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, width, .{ .layout = .format8, .stripes = stripes, .initial = initial });
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    var image = try rw2.decode(gpa, testing.io, m, null);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, px, image.pixels);
}

test "format 8: round trips, one stripe and several, any first predictions" {
    try roundTrip8(2, 2, &.{}, @splat(0), 20);
    try roundTrip8(8, 4, &.{}, .{ 100, 65535, 0, 7 }, 21);
    try roundTrip8(60, 10, &.{ 24, 36 }, @splat(2048), 22);
    try roundTrip8(300, 40, &.{ 100, 98, 102 }, @splat(0), 23);
    // As many stripes as the tags hold.
    try roundTrip8(48, 6, &@as([12]u32, @splat(4)), @splat(9), 24);
}

test "format 8: the tone curve, as Panasonic's reference computes it" {
    var h: rw2.Huffman = .{ .range = 0xFFFF, .lengths = undefined, .codes = undefined, .stripe_count = 0 };
    // Shift codes 0x10000 (the cameras'): nothing changes.
    h.curve_shifts = @splat(0x10000);
    try testing.expect(h.flat());
    // Segments from 0, 100, 200, 300, 400 and 500: halved with rounding, kept, 15 (zero),
    // shifted up by 2, then 31 (the range) in the last segment.
    h.curve_starts = .{ 0, 100, 200, 300, 400, 500 };
    h.curve_shifts = .{ 1, 0, 15, 0x12, 0, 31 };
    try testing.expect(!h.flat());
    try testing.expectEqual(50, h.curve(99)); // (99 + 1) / 2
    try testing.expectEqual(5, h.curve(105)); // 105 − 100
    try testing.expectEqual(0, h.curve(250));
    try testing.expectEqual(4 * 50, h.curve(350));
    try testing.expectEqual(0xFFFF, h.curve(600));
    // 31 before the last segment: zero; results never above the range.
    h.curve_shifts[3] = 31;
    try testing.expectEqual(0, h.curve(350));
    h.range = 100;
    h.curve_shifts[4] = 0x14;
    try testing.expectEqual(100, h.curve(450));

    // Through a file: every value halved with rounding.
    const gpa = testing.allocator;
    const px = try wild(gpa, 10, 4, 25);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, 10, .{ .layout = .format8, .curve = .{ @splat(1), @splat(0) } });
    defer gpa.free(file);
    var image = try rw2.decode(gpa, testing.io, try Metadata.read(.init(file), null), null);
    defer image.deinit(gpa);
    for (px, image.pixels) |a, b| try testing.expectEqual(@min((@as(u32, a) + 1) >> 1, 0xFFFF), b);
}

test "format 8: values clamped to the range" {
    const gpa = testing.allocator;
    const px: [16]u16 = .{ 10, 5000, 3000, 70, 2999, 1, 0, 4000, 10, 5000, 3000, 70, 2999, 1, 0, 4000 };
    const file = try raw_testing.rw2File(gpa, &px, 8, .{ .layout = .format8, .range = 3000 });
    defer gpa.free(file);
    var image = try rw2.decode(gpa, testing.io, try Metadata.read(.init(file), null), null);
    defer image.deinit(gpa);
    // A site above the range comes out at the range; later quads, predicted from the clamped
    // value, differ from the samples but stay within it.
    try testing.expectEqual(10, image.pixels[0]);
    try testing.expectEqual(3000, image.pixels[1]);
    for (image.pixels) |v| try testing.expect(v <= 3000);
}

/// The offset of `t`'s value field in `file`, as `m` read it.
fn fieldAt(file: []u8, m: Metadata, t: u16) usize {
    const e = m.ifd0.find(t).?;
    return @intCast(@intFromPtr(e.field.ptr) - @intFromPtr(file.ptr));
}

/// The offset of `t`'s values in `file` (out of line).
fn valuesAt(m: Metadata, t: u16) usize {
    return @intCast(m.ifd0.find(t).?.offset);
}

fn expectRefused(file: []u8, err: anyerror, reason: []const u8) !void {
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(err, rw2.decode(testing.allocator, testing.io, try Metadata.read(.init(file), null), &d));
    try testing.expectEqualStrings(reason, d.reason);
}

test "format 8: tags missing or inconsistent, a code not in the table" {
    const gpa = testing.allocator;
    const px = try wild(gpa, 12, 4, 26);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, 12, .{ .layout = .format8, .stripes = &.{ 4, 8 } });
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);

    // Tag numbers changed to one nobody reads: the tag is gone.
    const gone = struct {
        fn f(bytes: []u8, mm: Metadata, t: u16, err: anyerror, reason: []const u8) !void {
            const at = fieldAt(bytes, mm, t) - 8;
            std.mem.writeInt(u16, bytes[at..][0..2], 0xFFF0, .little);
            defer std.mem.writeInt(u16, bytes[at..][0..2], t, .little);
            try expectRefused(bytes, err, reason);
        }
    }.f;
    try gone(file, m, rw2.tag.range, error.InvalidData, "rw2 format 8 without its range");
    try gone(file, m, rw2.tag.codes, error.InvalidData, "rw2 format 8 without its code table");
    try gone(file, m, rw2.tag.stripe_count, error.InvalidData, "rw2 format 8 without stripes");
    try gone(file, m, rw2.tag.stripe_widths, error.InvalidData, "rw2 format 8 stripe tags missing");

    const codes = valuesAt(m, rw2.tag.codes);
    std.mem.writeInt(u16, file[codes..][0..2], 16, .little);
    try expectRefused(file, error.InvalidData, "rw2 format 8 code table incomplete");
    std.mem.writeInt(u16, file[codes..][0..2], 17, .little);
    std.mem.writeInt(u16, file[codes + 2 ..][0..2], 0, .little);
    try expectRefused(file, error.InvalidData, "rw2 format 8 code length out of range");
    std.mem.writeInt(u16, file[codes + 2 ..][0..2], 10, .little);

    const shifts = valuesAt(m, rw2.tag.code_shifts);
    file[shifts + 2 + 2 * 5] = 1;
    try expectRefused(file, error.Unsupported, "rw2 format 8 with shifted codes not read yet");
    file[shifts + 2 + 2 * 5] = 0;

    const count = fieldAt(file, m, rw2.tag.stripe_count);
    for ([_]u8{ 0, 13 }) |n| {
        file[count] = n;
        try expectRefused(file, error.InvalidData, "rw2 format 8 stripe count out of range");
    }
    // One stripe of the two: it does not reach the right edge.
    file[count] = 1;
    try expectRefused(file, error.InvalidData, "rw2 format 8 stripes do not tile the sensor");
    file[count] = 3;
    try expectRefused(file, error.InvalidData, "rw2 format 8 stripe tags missing");
    file[count] = 2;

    const lefts = valuesAt(m, rw2.tag.stripe_lefts);
    file[lefts + 6] = 5;
    try expectRefused(file, error.InvalidData, "rw2 format 8 stripes do not tile the sensor");
    file[lefts + 6] = 4;
    const heights = valuesAt(m, rw2.tag.stripe_heights);
    file[heights + 4] = 2;
    try expectRefused(file, error.InvalidData, "rw2 format 8 stripes do not tile the sensor");
    file[heights + 4] = 4;
    const widths = valuesAt(m, rw2.tag.stripe_widths);
    file[widths + 2] = 3;
    try expectRefused(file, error.InvalidData, "rw2 format 8 stripes do not tile the sensor");
    file[widths + 2] = 4;

    const offsets = valuesAt(m, rw2.tag.stripe_offsets);
    const was = std.mem.readInt(u32, file[offsets + 6 ..][0..4], .little);
    std.mem.writeInt(u32, file[offsets + 6 ..][0..4], @intCast(file.len), .little);
    try expectRefused(file, error.InvalidData, "rw2 format 8 stripe outside the file");
    std.mem.writeInt(u32, file[offsets + 6 ..][0..4], was, .little);

    // The cameras' code is complete: with the last symbol's code the same as the one before,
    // 0xFFF begins none. The second stripe starts with it.
    std.mem.writeInt(u16, file[codes + 4 + 4 * 16 ..][0..2], 0xFFE, .little);
    var table: [0x10000]u8 = undefined;
    const h = try rw2.huffmanParams(m.ifd0, 12, 4, null);
    rw2.huffmanTable(h, &table);
    const free = std.mem.indexOfScalar(u8, &table, rw2.huffman_symbols).?;
    for (0..16) |k| {
        const bit = (free >> @intCast(15 - k)) & 1;
        const byte = &file[was + k / 8];
        byte.* = (byte.* & ~(@as(u8, 1) << @intCast(k % 8))) | @as(u8, @intCast(bit)) << @intCast(k % 8);
    }
    try expectRefused(file, error.InvalidData, "rw2 format 8 code not in its table");
}

test "fuzz: a format 8 stripe on any bytes" {
    const gpa = testing.allocator;
    const px = try wild(gpa, 8, 4, 27);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, 8, .{ .layout = .format8 });
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    const h = try rw2.huffmanParams(m.ifd0, 8, 4, null);
    const seed = try m.tiff.src.slice(h.stripes[0].offset, (h.stripes[0].bits + 7) / 8);
    try core.testing.fuzzParser(struct {
        fn parse(_: Allocator, bytes: []const u8) !void {
            var hh: rw2.Huffman = .{ .range = 40000, .lengths = undefined, .codes = undefined, .stripe_count = 1 };
            for (&hh.lengths, &hh.codes, raw_testing.rw2_huffman_lengths, raw_testing.rw2_huffman_codes) |*l, *c, ll, cc| {
                l.* = @intCast(ll);
                c.* = cc;
            }
            var table: [0x10000]u8 = undefined;
            rw2.huffmanTable(hh, &table);
            var out: [16 * 8]u16 = undefined;
            const st: rw2.Huffman.Stripe = .{ .offset = 0, .bits = bytes.len * 8, .left = 0, .width = 16 };
            rw2.decodeStripe(hh, &table, bytes, st, false, &out, 16) catch return;
            for (out) |v| try testing.expect(v <= 40000);
        }
    }.parse, &.{seed});
}

test "load: format 8 levels as written, 16 bits" {
    const gpa = testing.allocator;
    const px = try wild(gpa, 12, 4, 28);
    defer gpa.free(px);
    // Zeros are dead sites, filled by the loader.
    for (px) |*p| p.* = @max(p.*, 1);
    const file = try raw_testing.rw2File(gpa, px, 12, .{ .layout = .format8, .model = "DC-GH6", .black = .{ 2048, 2048, 2048 } });
    defer gpa.free(file);
    var image = try loader.load(gpa, testing.io, .init(file), null);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, px, image.pixels);
    try testing.expectEqualSlices(f32, &@as([4]f32, @splat(2048)), image.black.levels);
    try testing.expectEqual(@as([4]f32, @splat(65535)), image.white);
    try testing.expectEqual(.database, image.color.source);
}

test "load: format 8 clips where the depth the file states says" {
    const gpa = testing.allocator;
    const px = try wild(gpa, 12, 4, 29);
    defer gpa.free(px);
    // 12 bits: the S9, bursts. 14: the S1 II, the S5 II. Anything out of a sensor's: all 16.
    for ([_]u16{ 12, 14, 16, 0, 40 }, [_]f32{ 4095, 16383, 65535, 65535, 65535 }) |bits, white| {
        const file = try raw_testing.rw2File(gpa, px, 12, .{ .layout = .format8, .bits = bits });
        defer gpa.free(file);
        var image = try loader.load(gpa, testing.io, .init(file), null);
        defer image.deinit(gpa);
        try testing.expectEqual(@as([4]f32, @splat(white)), image.white);
    }
}

test "load: dead sites (zeros) in the active area become the mean of their colour around them" {
    const gpa = testing.allocator;
    const width = 20;
    const px = try smooth(gpa, width, 8, 40);
    defer gpa.free(px);
    // Borders: a column on the left outside the active area.
    const dead = [_]usize{ 3 * width + 5, 7 * width + 13 };
    for (dead) |k| px[k] = 0;
    px[2 * width] = 0; // outside: kept
    var want = try gpa.dupe(u16, px);
    defer gpa.free(want);
    // Same colour within two sites, inside the active area, not dead: by hand.
    for (dead) |k| {
        const x: i64 = @intCast(k % width);
        const y: i64 = @intCast(k / width);
        var sum: u64 = 0;
        var n: u64 = 0;
        var dy: i64 = -2;
        while (dy <= 2) : (dy += 2) {
            var dx: i64 = -2;
            while (dx <= 2) : (dx += 2) {
                const nx = x + dx;
                const ny = y + dy;
                if ((dx == 0 and dy == 0) or nx < 1 or ny < 0 or nx >= width or ny >= 8) continue;
                const v = px[@intCast(ny * width + nx)];
                if (v == 0) continue;
                sum += v;
                n += 1;
            }
        }
        want[k] = @intCast((sum + n / 2) / n);
    }
    // Format 5 stores any value as it is.
    const file = try raw_testing.rw2File(gpa, px, width, .{ .layout = .format5_12, .borders = .{ 1, 0, width, 8 } });
    defer gpa.free(file);
    var image = try loader.load(gpa, testing.io, .init(file), null);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, want, image.pixels);
}

/// Where `lens` puts the recorded point of corrected point (`x`, `y`) of a `w` × `h` crop.
fn lensSource(l: SensorImage.Lens, w: f64, h: f64, x: f64, y: f64) [2]f64 {
    const d = l.distortion.?;
    const cx = w * (0.5 + l.centre[0]);
    const cy = h * (0.5 + l.centre[1]);
    const dx = @max(cx, w - cx);
    const dy = @max(cy, h - cy);
    const unit = @sqrt(dx * dx + dy * dy);
    const r = @sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy)) / unit;
    const t = d[3] * r;
    const t2 = t * t;
    const k = d[3] * (1 + t2 * (d[0] + t2 * (d[1] + t2 * d[2])));
    return .{ cx + (x - cx) * k, cy + (y - cy) * k };
}

test "distortion: tag 0x119 read, inverted within a tenth of a pixel over the crop" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 28, 4, 41);
    defer gpa.free(px);
    const file = try raw_testing.rw2File(gpa, px, 28, .{ .distortion = raw_testing.gh5_distortion });
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    const d = rw2.distortion(m.ifd0).?;
    try testing.expectApproxEqAbs(86.0 / 32768.0, d.a, 1e-12);
    try testing.expectApproxEqAbs(-312.0 / 32768.0, d.b, 1e-12);
    try testing.expectApproxEqAbs(107.0 / 32768.0, d.c, 1e-12);
    try testing.expectApproxEqAbs(1.0 / (1.0 - 160.0 / 32768.0), d.scale, 1e-12);
    try testing.expectEqual(3240, d.unit);
    for ([_]f64{ 0, 0.1, 0.5, 1, 1.2 }) |u| try testing.expectApproxEqAbs(u, d.inverse(d.forward(u)).?, 1e-9);

    // The GH5's own geometry: borders 12..5196 × 8..3896, a 1:1 crop off-centre to the left.
    for ([_]core.Rect{ .{ .x = 12, .y = 8, .width = 5184, .height = 3888 }, .{ .x = 600, .y = 8, .width = 3888, .height = 3888 } }) |crop| {
        const active: core.Rect = .{ .x = 12, .y = 8, .width = 5184, .height = 3888 };
        const l = rw2.lensOf(d, active, crop);
        try testing.expect(l.valid());
        const w: f64 = @floatFromInt(crop.width);
        const h: f64 = @floatFromInt(crop.height);
        // The optical centre: the borders' centre, 2604 and 1952, in the crop.
        try testing.expectApproxEqAbs(2604 - @as(f64, @floatFromInt(crop.x)), w * (0.5 + l.centre[0]), 1e-3);
        try testing.expectApproxEqAbs(1952 - 8, h * (0.5 + l.centre[1]), 1e-3);
        var worst: f64 = 0;
        for (0..21) |j| for (0..21) |i| {
            const x = @as(f64, @floatFromInt(i)) / 20 * w;
            const y = @as(f64, @floatFromInt(j)) / 20 * h;
            const got = lensSource(l, w, h, x, y);
            // Exact: the recorded radius whose corrected radius is this point's.
            const ox = 2604 - @as(f64, @floatFromInt(crop.x));
            const oy: f64 = 1952 - 8;
            const v = @sqrt((x - ox) * (x - ox) + (y - oy) * (y - oy)) / d.unit;
            const u = d.inverse(v).?;
            const k = if (v == 0) 1 / d.scale else u / v;
            worst = @max(worst, @abs(got[0] - (ox + (x - ox) * k)), @abs(got[1] - (oy + (y - oy) * k)));
        };
        try testing.expect(worst < 0.1);
    }

    // Through the loader: the RW2's lens comes with the picture.
    var image = try loader.load(gpa, testing.io, .init(file), null);
    defer image.deinit(gpa);
    try testing.expect(image.lens.distortion != null);
}

test "distortion: off, all zero, or a model folding back: none" {
    const gpa = testing.allocator;
    const px = try smooth(gpa, 28, 4, 42);
    defer gpa.free(px);
    var words = raw_testing.gh5_distortion;
    words[7] = 0x10; // low bits 0: off
    const off = try raw_testing.rw2File(gpa, px, 28, .{ .distortion = words });
    defer gpa.free(off);
    try testing.expectEqual(null, rw2.distortion((try Metadata.read(.init(off), null)).ifd0));
    var image = try loader.load(gpa, testing.io, .init(off), null);
    defer image.deinit(gpa);
    try testing.expect(!image.lens.any());

    // The GH1's: on in name only, every term zero.
    const zero = [16]i16{ 24216, 0, 0, 0, 0, 0, 0, 1, 0, 0, 598, 0, 2500, 0, -5597, -25832 };
    const z = try raw_testing.rw2File(gpa, px, 28, .{ .distortion = zero });
    defer gpa.free(z);
    try testing.expectEqual(null, rw2.distortion((try Metadata.read(.init(z), null)).ifd0));

    // A strongly negative u⁶ term: the corrected radius turns back before the corner.
    const folding: rw2.Distortion = .{ .a = 0, .b = 0, .c = -0.9, .scale = 1, .unit = 100 };
    try testing.expectEqual(null, folding.inverse(1));
    try testing.expect(!rw2.lensOf(folding, .{ .x = 0, .y = 0, .width = 160, .height = 120 }, .{ .x = 0, .y = 0, .width = 160, .height = 120 }).any());
}

test "the first bodies: words and chunks without a format's number, no black" {
    const gpa = testing.allocator;
    for ([_]raw_testing.Rw2Layout{ .old_words, .old_chunks }) |l| {
        const px = try gpa.alloc(u16, 40 * 8);
        defer gpa.free(px);
        for (px, 0..) |*v, k| v.* = @intCast(1 + k * 37 % 4095);
        const file = try raw_testing.rw2File(gpa, px, 40, .{ .layout = l, .make = "LEICA", .model = "D-LUX 9", .black = .{ 0, 0, 0 } });
        defer gpa.free(file);
        var image = try loader.load(gpa, testing.io, .init(file), null);
        defer image.deinit(gpa);
        try testing.expectEqualSlices(u16, px, image.pixels);
        try testing.expectEqual(0, image.black.levels[0]);
        try testing.expectEqual(4095, image.white[0]);
    }
}
