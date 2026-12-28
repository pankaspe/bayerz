//! Tests of the PEF reader, on small files of `testing.pefFile`.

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

test "every layout, both notes, both byte orders" {
    const gpa = testing.allocator;
    for ([_]raw_testing.PefOptions{ .{}, .{ .bits = 14 }, .{ .layout = .words, .bits = 16 }, .{ .layout = .packed12 } }) |base| {
        for ([_]std.builtin.Endian{ .big, .little }) |endian| for ([_]@FieldType(raw_testing.PefOptions, "style"){ .aoc, .pentax }) |style| {
            const px = try noise(gpa, 48 * 12, if (base.bits == 14) 16383 else 4095, 1);
            defer gpa.free(px);
            var o = base;
            o.endian = endian;
            o.style = style;
            const file = try raw_testing.pefFile(gpa, px, 48, o);
            defer gpa.free(file);
            var image = try load(file);
            defer image.deinit(gpa);
            try testing.expectEqualSlices(u16, px, image.pixels);
            try testing.expectEqual(@as(f32, if (base.bits == 14) 16383 else 4095), image.white[0]);
            try testing.expectEqual(core.Rect.sized(48, 12), image.crop);
        };
    }
}

test "levels, borders, white balance, saved highlights" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 12, 4095, 2);
    defer gpa.free(px);
    const note = [_]Field{
        .{ .tag = 0x38, .value = .{ .shorts = &.{ 4, 2 } } },
        .{ .tag = 0x39, .value = .{ .shorts = &.{ 40, 8 } } },
        .{ .tag = 0x69, .value = .{ .bytes = &.{ 1, 0, 0, 0 } } },
        .{ .tag = 0x7E, .value = .{ .longs = &.{3900} } },
        .{ .tag = 0x200, .value = .{ .shorts = &.{ 1, 10, 11, 2 } } },
        .{ .tag = 0x201, .value = .{ .shorts = &.{ 16384, 8192, 8192, 10240 } } },
    };
    // Black goes by place, whatever the pattern; white balance by colour.
    for ([_][4]u8{ .{ 0, 1, 1, 2 }, .{ 2, 1, 1, 0 }, .{ 1, 0, 2, 1 }, .{ 1, 2, 0, 1 } }) |cfa| for ([_]bool{ true, false }) |saved| {
        var n = note;
        if (!saved) n[2].value = .{ .bytes = &.{ 0, 2, 0, 0 } };
        const file = try raw_testing.pefFile(gpa, px, 48, .{ .cfa = cfa, .note = &n });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqualSlices(f32, &.{ 1, 10, 11, 2 }, image.black.levels);
        try testing.expectEqual(3900, image.white[0]);
        try testing.expectEqual([3]f64{ 0.5, 1, 0.8 }, image.color.as_shot_neutral.?);
        try testing.expectEqual(core.Rect{ .x = 4, .y = 2, .width = 40, .height = 8 }, image.crop);
        try testing.expectEqual(@as(f64, if (saved) 1 else 0), image.color.baseline_exposure);
    };
}

test "a Samsung with Pentax's insides" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 12, 4095, 2);
    defer gpa.free(px);
    const file = try raw_testing.pefFile(gpa, px, 48, .{ .make = "SAMSUNG TECHWIN\x00", .model = "GX-1L\x00", .layout = .packed12, .style = .aoc });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, px, image.pixels);
}

test "a monochrome sensor: one value a pixel, grey" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 12, 4095, 2);
    defer gpa.free(px);
    const file = try raw_testing.pefFile(gpa, px, 48, .{ .cfa = null });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expect(image.isGrey());
    try testing.expectEqualSlices(u16, px, image.pixels);
    try testing.expectEqual([3]f64{ 1, 1, 1 }, image.color.as_shot_neutral.?);
    try testing.expectEqual(.file, image.color.source);
}

test "what is refused, and why" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 12, 4095, 6);
    defer gpa.free(px);
    const table = try raw_testing.pefTable(gpa, .big, 13);
    defer gpa.free(table);
    // Two codes on the same bits; one too long.
    const twice = try gpa.dupe(u8, table);
    defer gpa.free(twice);
    @memset(twice[14..40], 0);
    const long = try gpa.dupe(u8, table);
    defer gpa.free(long);
    long[40] = 13;
    const cases = [_]struct { o: raw_testing.PefOptions, err: anyerror = error.Unsupported, reason: []const u8 }{
        .{ .o = .{ .cfa = .{ 0, 0, 1, 2 } }, .reason = "pef colour filter pattern not bayer" },
        .{ .o = .{ .bits = 10 }, .reason = "pef bits per sample not 12, 14 or 16" },
        .{ .o = .{ .code = 7 }, .reason = "pef compression not read yet" },
        .{ .o = .{ .layout = .words, .code = 65535 }, .reason = "pef without a code table" },
        .{ .o = .{ .layout = .packed12, .data = table }, .reason = "pef packing not known" },
        .{ .o = .{ .table = table[0..20] }, .err = error.InvalidData, .reason = "pef code table too short" },
        .{ .o = .{ .table = twice }, .err = error.InvalidData, .reason = "pef code table corrupt" },
        .{ .o = .{ .table = long }, .err = error.InvalidData, .reason = "pef code table corrupt" },
        .{ .o = .{ .data = table }, .err = error.InvalidData, .reason = "sensor data too short for its size" },
        .{ .o = .{ .data = &@as([200]u8, @splat(0x55)) }, .err = error.InvalidData, .reason = "compressed sensor data corrupt" },
        .{ .o = .{ .note = &.{.{ .tag = 0x200, .value = .{ .shorts = &.{ 4095, 0, 0, 0 } } }} }, .err = error.InvalidData, .reason = "black level not below white" },
    };
    for (cases) |c| {
        const file = try raw_testing.pefFile(gpa, px, 48, c.o);
        defer gpa.free(file);
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, loader.load(gpa, testing.io, .init(file), &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
}

test "allocation failure, a file cut anywhere, fuzz" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 16 * 6, 4095, 8);
    defer gpa.free(px);
    const files = [_][]const u8{
        try raw_testing.pefFile(gpa, px, 16, .{ .note = &.{ .{ .tag = 0x200, .value = .{ .shorts = &.{ 1, 2, 3, 4 } } }, .{ .tag = 0x201, .value = .{ .shorts = &.{ 9, 8, 8, 7 } } } } }),
        try raw_testing.pefFile(gpa, px, 16, .{ .style = .aoc, .endian = .little, .note = &.{ .{ .tag = 0x38, .value = .{ .shorts = &.{ 2, 2 } } }, .{ .tag = 0x39, .value = .{ .shorts = &.{ 12, 2 } } } } }),
        try raw_testing.pefFile(gpa, px, 16, .{ .layout = .words, .bits = 16 }),
        try raw_testing.pefFile(gpa, px, 16, .{ .layout = .packed12 }),
    };
    defer for (files) |f| gpa.free(f);
    try hammer(&files);
}
