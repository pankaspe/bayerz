//! Tests of the DNG reader, ported from the author's earlier C++ implementation's, on files
//! built by `testing.dngFile`.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const Tiff = @import("../Tiff.zig");
const dng = @import("../dng.zig");
const raw_testing = @import("../testing.zig");
const Builder = raw_testing.TiffBuilder;
const T = Tiff.tag;

/// What a sensor might record at (x, y, c), within `bits`.
fn site(x: usize, y: usize, c: usize, bits: u5) u16 {
    return @truncate((x * 7919 + y * 104729 + x * y + c * 31) & ((@as(usize, 1) << bits) - 1));
}

fn sites(gpa: Allocator, w: u32, h: u32, samples: u8, bits: u5) ![]u16 {
    const v = try gpa.alloc(u16, @as(usize, w) * h * samples);
    for (0..h) |y| for (0..w) |x| for (0..samples) |c| {
        v[(y * w + x) * samples + c] = site(x, y, c, bits);
    };
    return v;
}

fn openFile(file: []const u8, diag: ?*Diagnostic) dng.Error!dng.Raw {
    const t = Tiff.open(.init(file), .{}, null) catch unreachable;
    return dng.open(t, diag);
}

fn expectDecodes(file: []const u8, want: []const u16) !dng.Raw {
    const raw = try openFile(file, null);
    var image = try dng.decode(testing.allocator, testing.io, raw, null);
    defer image.deinit(testing.allocator);
    try testing.expectEqualSlices(u16, want, image.pixels);
    return raw;
}

test "uncompressed CFA data at 8, 10, 12, 14 and 16 bits, strips of 5 rows, both byte orders" {
    const gpa = testing.allocator;
    const w = 37;
    const h = 29;
    for ([_]u5{ 8, 10, 12, 14, 16 }) |bits| for ([_]std.builtin.Endian{ .little, .big }) |endian| {
        const v = try sites(gpa, w, h, 1, bits);
        defer gpa.free(v);
        const file = try raw_testing.dngFile(gpa, v, .{ .width = w, .height = h, .bits = bits, .rows_per_strip = 5, .endian = endian });
        defer gpa.free(file);
        const raw = try expectDecodes(file, v);
        try testing.expectEqual(w, raw.width);
        try testing.expectEqual(h, raw.height);
        try testing.expectEqual(1, raw.samples);
        const cfa = raw.cfa.?;
        try testing.expectEqual(2, cfa.width);
        try testing.expectEqual(2, cfa.height);
        try testing.expectEqual(0, cfa.at(0, 0));
        try testing.expectEqual(1, cfa.at(1, 0));
        try testing.expectEqual(2, cfa.at(1, 1));
        try testing.expectEqual(2, cfa.at(3, 5));
        try testing.expectEqual(@as(f64, @floatFromInt((@as(u32, 1) << bits) - 1)), raw.white[0]);
        try testing.expectEqual(dng.Area{ .top = 0, .left = 0, .bottom = h, .right = w }, raw.active);
        try testing.expectEqual(6, raw.chunks.down);
    };
}

test "uncompressed: one strip of many rows, strips, tiles overhanging and linear raw, read on every core" {
    const gpa = testing.allocator;
    // Odd widths: a 12-bit row ends on half a pair.
    const w = 61;
    const h = 301;
    const Case = struct { samples: u8, rows: ?u32 = null, tile: ?[2]u32 = null };
    const cases = [_]Case{ .{ .samples = 1 }, .{ .samples = 1, .rows = 70 }, .{ .samples = 1, .tile = .{ 32, 48 } }, .{ .samples = 3, .rows = 100 } };
    for (cases) |cs| for ([_]u5{ 12, 14, 16 }) |bits| for ([_]std.builtin.Endian{ .little, .big }) |endian| {
        const v = try sites(gpa, w, h, cs.samples, bits);
        defer gpa.free(v);
        const file = try raw_testing.dngFile(gpa, v, .{ .width = w, .height = h, .bits = bits, .samples = cs.samples, .rows_per_strip = cs.rows, .tile = cs.tile, .endian = endian });
        defer gpa.free(file);
        _ = try expectDecodes(file, v);
    };
}

test "levels, areas and the linearization table" {
    const gpa = testing.allocator;
    const w = 20;
    const h = 10;
    var table: [256]u16 = undefined;
    for (&table, 0..) |*t, i| t.* = @intCast(i * 4 + 1);
    const v = try gpa.alloc(u16, w * h);
    defer gpa.free(v);
    for (v, 0..) |*x, i| x.* = @intCast(i % 256);
    const file = try raw_testing.dngFile(gpa, v, .{ .width = w, .height = h, .bits = 8, .extra = &.{
        .{ .tag = T.linearization_table, .value = .{ .shorts = &table } },
        .{ .tag = T.black_level_repeat_dim, .value = .{ .shorts = &.{ 2, 2 } } },
        .{ .tag = T.black_level, .value = .{ .rationals = &.{ .{ 64, 1 }, .{ 129, 2 }, .{ 65, 1 }, .{ 66, 1 } } } },
        .{ .tag = T.white_level, .value = .{ .shorts = &.{1000} } },
        .{ .tag = T.active_area, .value = .{ .shorts = &.{ 1, 2, 9, 18 } } },
        .{ .tag = T.default_crop_origin, .value = .{ .rationals = &.{ .{ 1, 1 }, .{ 1, 2 } } } },
        .{ .tag = T.default_crop_size, .value = .{ .rationals = &.{ .{ 14, 1 }, .{ 7, 1 } } } },
    } });
    defer gpa.free(file);
    const want = try gpa.alloc(u16, w * h);
    defer gpa.free(want);
    for (want, 0..) |*x, i| x.* = @intCast((i % 256) * 4 + 1);
    const raw = try expectDecodes(file, want);
    try testing.expectEqual(2, raw.black.rows);
    try testing.expectEqual(2, raw.black.columns);
    try testing.expectEqual(64.0, raw.black.level(0, 0, 0, 1));
    try testing.expectEqual(64.5, raw.black.level(0, 1, 0, 1));
    try testing.expectEqual(66.0, raw.black.level(3, 3, 0, 1));
    try testing.expectEqual(1000.0, raw.white[0]);
    try testing.expectEqual(dng.Area{ .top = 1, .left = 2, .bottom = 9, .right = 18 }, raw.active);
    try testing.expectEqual(dng.Crop{ .x = 1.0, .y = 0.5, .width = 14.0, .height = 7.0 }, raw.crop);
}

test "bad levels and areas fall back to the defaults" {
    const gpa = testing.allocator;
    const v = try sites(gpa, 8, 6, 1, 12);
    defer gpa.free(v);
    const file = try raw_testing.dngFile(gpa, v, .{
        .width = 8,
        .height = 6,
        .bits = 12,
        .extra = &.{
            .{ .tag = T.black_level, .value = .{ .srationals = &.{.{ -5, 1 }} } }, // negative
            .{ .tag = T.white_level, .value = .{ .longs = &.{70000} } }, // over 16 bits
            .{ .tag = T.active_area, .value = .{ .shorts = &.{ 4, 0, 2, 8 } } }, // upside down
            .{ .tag = T.default_crop_size, .value = .{ .rationals = &.{ .{ 9, 1 }, .{ 6, 1 } } } }, // too wide
        },
    });
    defer gpa.free(file);
    const raw = try expectDecodes(file, v);
    try testing.expectEqual(null, raw.black.levels);
    try testing.expectEqual(0.0, raw.black.level(0, 0, 0, 1));
    try testing.expectEqual(4095.0, raw.white[0]);
    try testing.expectEqual(dng.Area{ .top = 0, .left = 0, .bottom = 6, .right = 8 }, raw.active);
    try testing.expectEqual(dng.Crop{ .x = 0.0, .y = 0.0, .width = 8.0, .height = 6.0 }, raw.crop);
}

test "lossless JPEG: tiles overhanging the image, strips, split lines, linear raw" {
    const gpa = testing.allocator;
    {
        // 2×2 tiles of 37×29 over 60×50: the right and bottom ones cut.
        const v = try sites(gpa, 60, 50, 1, 16);
        defer gpa.free(v);
        const file = try raw_testing.dngFile(gpa, v, .{ .width = 60, .height = 50, .compression = .lossless_jpeg, .tile = .{ 37, 29 } });
        defer gpa.free(file);
        const raw = try expectDecodes(file, v);
        try testing.expect(raw.chunks.tiled);
        try testing.expectEqual(4, raw.chunks.count());
    }
    {
        // Many tiles: decoded in parallel, assembled in place.
        const v = try sites(gpa, 200, 120, 1, 14);
        defer gpa.free(v);
        const file = try raw_testing.dngFile(gpa, v, .{ .width = 200, .height = 120, .bits = 14, .compression = .lossless_jpeg, .tile = .{ 16, 16 } });
        defer gpa.free(file);
        _ = try expectDecodes(file, v);
    }
    {
        // Strips of 7 rows, lines split into two components of half the width.
        const v = try sites(gpa, 64, 30, 1, 12);
        defer gpa.free(v);
        const file = try raw_testing.dngFile(gpa, v, .{ .width = 64, .height = 30, .bits = 12, .compression = .lossless_jpeg, .rows_per_strip = 7, .split_lines = true });
        defer gpa.free(file);
        _ = try expectDecodes(file, v);
    }
    {
        // Linear raw: three samples a pixel, two strips.
        const v = try sites(gpa, 37, 58, 3, 14);
        defer gpa.free(v);
        const file = try raw_testing.dngFile(gpa, v, .{ .width = 37, .height = 58, .bits = 14, .samples = 3, .compression = .lossless_jpeg, .rows_per_strip = 29 });
        defer gpa.free(file);
        const raw = try expectDecodes(file, v);
        try testing.expectEqual(null, raw.cfa);
        try testing.expectEqual(3, raw.samples);
        try testing.expectEqual(16383.0, raw.white[2]);
    }
}

test "what is not read, and damage" {
    const gpa = testing.allocator;
    var d: Diagnostic = .{ .reason = "" };
    const v = try sites(gpa, 37, 29, 1, 16);
    defer gpa.free(v);

    // A TIFF that is not a DNG.
    {
        var b: Builder = try .init(gpa, .little, false);
        defer b.deinit();
        b.setFirstIfd(try b.ifd(&.{.{ .tag = T.image_width, .value = .{ .shorts = &.{37} } }}));
        const file = try b.finish();
        defer gpa.free(file);
        try testing.expectError(error.Unsupported, openFile(file, &d));
        try testing.expectEqualStrings("not a dng", d.reason);
    }
    // A compression not read (Deflate), a CFA without its pattern.
    {
        const file = try raw_testing.dngFile(gpa, v, .{ .width = 37, .height = 29 });
        defer gpa.free(file);
        const raw = try openFile(file, null);
        const at: usize = @intCast(@intFromPtr(raw.ifd.find(T.compression).?.field.ptr) - @intFromPtr(file.ptr));
        file[at] = 8;
        try testing.expectError(error.Unsupported, openFile(file, &d));
        try testing.expectEqualStrings("dng compression not read here", d.reason);
        file[at] = 1;
        const pattern: usize = @intCast(@intFromPtr(raw.ifd.find(T.cfa_pattern).?.field.ptr) - @intFromPtr(file.ptr));
        file[pattern] = 9; // colour index 9: no such plane
        try testing.expectError(error.InvalidData, openFile(file, &d));
        try testing.expectEqualStrings("dng cfa colour unknown", d.reason);
    }
    // A strip shorter than its rows; a lossless JPEG too small for what it claims.
    for ([_]@FieldType(raw_testing.DngOptions, "compression"){ .none, .lossless_jpeg }) |compression| {
        const file = try raw_testing.dngFile(gpa, v, .{ .width = 37, .height = 29, .compression = compression });
        defer gpa.free(file);
        const raw = try openFile(file, null);
        const at: usize = @intCast(@intFromPtr(raw.ifd.find(T.strip_byte_counts).?.field.ptr) - @intFromPtr(file.ptr));
        std.mem.writeInt(u32, file[at..][0..4], 100, .little);
        try testing.expectError(error.InvalidData, openFile(file, &d));
        try testing.expectEqualStrings("dng strip or tile too short", d.reason);
    }
    // A size beyond the limits is refused before anything is allocated.
    {
        const file = try raw_testing.dngFile(gpa, v, .{ .width = 37, .height = 29 });
        defer gpa.free(file);
        const raw = try openFile(file, null);
        const at: usize = @intCast(@intFromPtr(raw.ifd.find(T.image_width).?.field.ptr) - @intFromPtr(file.ptr));
        std.mem.writeInt(u32, file[at..][0..4], 1 << 24, .little);
        try testing.expectError(error.InvalidData, openFile(file, &d));
        try testing.expectEqualStrings("dng raw size out of limits", d.reason);
        std.mem.writeInt(u32, file[at..][0..4], 60000, .little); // within limits, but the strip is short
        try testing.expectError(error.InvalidData, openFile(file, &d));
        try testing.expectEqualStrings("dng strip or tile too short", d.reason);
    }
}

/// Opens and decodes any bytes: the fuzz, mutation and allocation-failure tests run it.
fn decodeAny(gpa: Allocator, bytes: []const u8) !void {
    const t = Tiff.open(.init(bytes), .{}, null) catch return;
    const raw = dng.open(t, null) catch return;
    var image = dng.decode(gpa, core.testing.fuzz_io, raw, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    image.deinit(gpa);
}

fn smallFiles(gpa: Allocator) ![3][]u8 {
    const v = try sites(gpa, 12, 8, 1, 12);
    defer gpa.free(v);
    const a = try raw_testing.dngFile(gpa, v, .{ .width = 12, .height = 8, .bits = 12, .rows_per_strip = 3 });
    errdefer gpa.free(a);
    const b = try raw_testing.dngFile(gpa, v, .{ .width = 12, .height = 8, .bits = 12, .compression = .lossless_jpeg, .tile = .{ 8, 8 } });
    errdefer gpa.free(b);
    const lin = try sites(gpa, 4, 4, 3, 10);
    defer gpa.free(lin);
    const c = try raw_testing.dngFile(gpa, lin, .{ .width = 4, .height = 4, .bits = 10, .samples = 3, .endian = .big, .extra = &.{
        .{ .tag = T.linearization_table, .value = .{ .shorts = &.{ 0, 10, 20 } } },
    } });
    return .{ a, b, c };
}

test "a file cut anywhere, or with any byte set to 0xFF: refused or read, never further" {
    const gpa = testing.allocator;
    const files = try smallFiles(gpa);
    defer for (files) |f| gpa.free(f);
    for (files) |file| {
        for (0..file.len) |cut| try decodeAny(gpa, file[0..cut]);
        const bent = try gpa.dupe(u8, file);
        defer gpa.free(bent);
        for (0..file.len) |i| {
            bent[i] = 0xFF;
            try decodeAny(gpa, bent);
            bent[i] = file[i];
        }
    }
}

test "allocation failure" {
    const gpa = testing.allocator;
    const files = try smallFiles(gpa);
    defer for (files) |f| gpa.free(f);
    for (files) |file| try core.testing.expectAllocationFailureSafe(decodeAny, file);
}

test "fuzz: DNG" {
    const gpa = testing.allocator;
    const files = try smallFiles(gpa);
    defer for (files) |f| gpa.free(f);
    try core.testing.fuzzParserUpTo(4096, decodeAny, &.{ files[0], files[1], files[2] });
}

test "64-bit sizes (LONG8) are refused, never multiplied past 64 bits" {
    const gpa = testing.allocator;
    const huge: u64 = 1 << 40;
    const Case = struct { dims: []const u64, pattern_dim: []const u64, reason: []const u8 };
    const cases = [_]Case{
        .{ .dims = &.{ huge, huge }, .pattern_dim = &.{ 2, 2 }, .reason = "dng raw size out of limits" },
        .{ .dims = &.{ 16, 16 }, .pattern_dim = &.{ 1 << 33, 1 << 33 }, .reason = "dng cfa pattern size out of limits" },
    };
    for (cases) |c| {
        var b: Builder = try .init(gpa, .little, false);
        defer b.deinit();
        const strip = try b.blob(&(@as([512]u8, @splat(0))));
        b.setFirstIfd(try b.ifd(&.{
            .{ .tag = T.new_subfile_type, .value = .{ .longs = &.{0} } },
            .{ .tag = T.image_width, .value = .{ .long8s = c.dims[0..1] } },
            .{ .tag = T.image_length, .value = .{ .long8s = c.dims[1..2] } },
            .{ .tag = T.bits_per_sample, .value = .{ .shorts = &.{16} } },
            .{ .tag = T.photometric, .value = .{ .shorts = &.{dng.photometric_cfa} } },
            .{ .tag = T.strip_offsets, .value = .{ .longs = &.{@intCast(strip)} } },
            .{ .tag = T.strip_byte_counts, .value = .{ .longs = &.{512} } },
            .{ .tag = T.cfa_repeat_pattern_dim, .value = .{ .long8s = c.pattern_dim } },
            .{ .tag = T.cfa_pattern, .value = .{ .bytes = &.{ 0, 1, 1, 2 } } },
            .{ .tag = T.dng_version, .value = .{ .bytes = &.{ 1, 4, 0, 0 } } },
        }));
        const file = try b.finish();
        defer gpa.free(file);
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(error.InvalidData, openFile(file, &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
}

test "lossless JPEG tiles overhanging nearly twice: scratch stays within the image, samples right" {
    const gpa = testing.allocator;
    // 17 × 17 in 16 × 16 tiles: 4 tiles of 256 samples cover 32 × 32 for 289 samples.
    const want = try sites(gpa, 17, 17, 1, 12);
    defer gpa.free(want);
    const file = try raw_testing.dngFile(gpa, want, .{ .width = 17, .height = 17, .bits = 12, .compression = .lossless_jpeg, .tile = .{ 16, 16 } });
    defer gpa.free(file);
    _ = try expectDecodes(file, want);
}
