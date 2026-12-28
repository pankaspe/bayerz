//! Tests of what a RAF says of its samples: how they are packed, levels, areas, exposure, lens.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const SensorImage = @import("../SensorImage.zig");
const loader = @import("../load.zig");
const Metadata = @import("../Metadata.zig");
const Raf = @import("../Raf.zig");
const raw_testing = @import("../testing.zig");

fn load(px: []u16, width: u32, o: raw_testing.RafOptions) !SensorImage {
    const file = try raw_testing.rafFile(testing.allocator, px, width, o);
    defer testing.allocator.free(file);
    return loader.load(testing.allocator, testing.io, .init(file), null);
}

fn noise(px: []u16, top: u16) void {
    var prng: std.Random.DefaultPrng = .init(px.len);
    for (px) |*v| v.* = prng.random().uintAtMost(u16, top);
}

test "every way the samples are packed" {
    var px: [48 * 24]u16 = undefined;
    noise(&px, 4095);
    const was = px;
    for ([_]raw_testing.RafOptions{
        .{ .packing = .words },
        .{ .packing = null },
        .{ .packing = .low12, .fuji = .{ .bits = 12 } },
        .{ .packing = .high12, .fuji = .{ .bits = 12 } },
        .{ .packing = .high14 },
        .{ .packing = .compressed },
        .{ .packing = .compressed, .fuji = .{ .cfa = raw_testing.xtrans }, .black = &@as([36]u32, @splat(64)) },
    }) |o| {
        var image = try load(&px, 48, o);
        defer image.deinit(testing.allocator);
        try testing.expectEqualSlices(u16, &was, image.pixels);
        try testing.expectEqual(48, image.width);
        try testing.expect(if (o.fuji.cfa.width == 6) std.meta.eql(raw_testing.xtrans, image.cfa.?) else image.cfa.?.isBayer());
    }
}

test "pattern, black, white, neutral, borders" {
    var px: [40 * 40]u16 = undefined;
    noise(&px, 4000);
    var image = try load(&px, 40, .{ .fuji = .{ .bits = 12 }, .crop = .{ 7, 9, 20, 24 }, .black = &.{ 10, 11, 12, 13 }, .layout = .{ 0x08, 0x09, 0x0B, 0x0A } });
    defer image.deinit(testing.allocator);
    try testing.expectEqual(SensorImage.Cfa.bayer("BGGR"), image.cfa.?);
    try testing.expectEqual(core.Rect{ .x = 9, .y = 7, .width = 24, .height = 20 }, image.crop);
    try testing.expectEqual(core.Rect{ .x = 3, .y = 1, .width = 36, .height = 32 }, image.active_area);
    // Told from the sensor's corner, kept from the active area's.
    try testing.expectEqualSlices(f32, &.{ 13, 12, 11, 10 }, image.black.levels);
    try testing.expectEqual(4080, image.white[0]);
    try testing.expectEqual([3]f64{ 0.5, 1, 302.0 / 453.0 }, image.color.as_shot_neutral.?);
    try testing.expectEqual(core.Orientation.fromTag(6).?, image.orientation);
}

test "the S5500's pattern, whatever its record says" {
    const px = try testing.allocator.alloc(u16, 2304 * 1740);
    defer testing.allocator.free(px);
    @memset(px, 500);
    var image = try load(px, 2304, .{ .packing = null, .layout = .{ 0x08, 0x09, 0x0B, 0x0A } });
    defer image.deinit(testing.allocator);
    try testing.expectEqual(SensorImage.Cfa.bayer("RGGB"), image.cfa.?);
}

test "the exposure of a photo taken darker, a stop or two" {
    var px: [16 * 16]u16 = @splat(300);
    var base: f64 = undefined;
    for ([_][2]i16{ .{ -72, 100 }, .{ -172, 100 }, .{ -272, 100 }, .{ 0, 100 }, .{ 50, 100 }, .{ -100, 100 }, .{ -1024, 1024 }, .{ -5, 0 } }, [_]f64{ 0, 1, 2, 0, 0, 1, 1, 0 }) |bias, stops| {
        var image = try load(&px, 16, .{ .fuji = .{ .bits = 12 }, .bias = bias });
        defer image.deinit(testing.allocator);
        if (bias[0] == -72) base = image.color.baseline_exposure;
        try testing.expectApproxEqAbs(base + stops, image.color.baseline_exposure, 1e-9);
    }
}

test "the exposure of an X-Trans body: hundredths of a stop, lighter ones too" {
    var px: [48 * 24]u16 = @splat(300);
    var base: f64 = undefined;
    // This sensor is a small one: its zero is 0.58.
    for ([_]i16{ -58, -57, -68, -158, -225, 42 }, [_]f64{ 0, 0, 0.1, 1, 1.67, -1 }) |bias, stops| {
        var image = try load(&px, 48, .{ .model = "X-T4\x00", .packing = .compressed, .fuji = .{ .cfa = raw_testing.xtrans }, .black = &@as([36]u32, @splat(64)), .bias = .{ bias, 100 } });
        defer image.deinit(testing.allocator);
        if (bias == -58) base = image.color.baseline_exposure;
        try testing.expectApproxEqAbs(base + stops, image.color.baseline_exposure, 1e-9);
        try testing.expect(image.color.source != .none);
        try testing.expectEqual(16370, image.white[0]);
    }
}

test "the lens's tables" {
    var px: [600 * 400]u16 = @splat(300);
    var image = try load(&px, 600, .{ .distortion = &raw_testing.fuji_curve, .vignetting = &raw_testing.fuji_light });
    defer image.deinit(testing.allocator);
    const d = image.lens.distortion.?;
    // A point of the corrected picture, at radius r, was recorded at c with c = r·(1 + t(c) / 100),
    // t = -10·c² in the table; enlarged by s to fill the frame.
    const s = d[3];
    try testing.expect(s > 1);
    for (1..10) |k| {
        const r = @as(f32, @floatFromInt(k)) / 10;
        const x = (s * r) * (s * r);
        const c = s * r * (1 + d[0] * x + d[1] * x * x + d[2] * x * x * x);
        try testing.expectApproxEqAbs(s * r * (1 - 0.1 * c * c), c, 1e-3);
    }
    const v = image.lens.vignetting.?;
    try testing.expectApproxEqAbs(1, v[0], 1e-6);
    try testing.expectApproxEqAbs(2, v[15], 1e-3);

    // All zeros: nothing to undo.
    var none = raw_testing.fuji_curve;
    for (none[12..]) |*x| x.* = .{ 0, 100 };
    var plain = try load(&px, 600, .{ .distortion = &none });
    defer plain.deinit(testing.allocator);
    try testing.expect(!plain.lens.any());
}

test "compressed samples too few for the size stated" {
    const gpa = testing.allocator;
    var px: [96 * 12]u16 = @splat(300);
    const file = try raw_testing.rafFile(gpa, &px, 96, .{ .packing = .compressed });
    defer gpa.free(file);
    var image = try loader.load(gpa, testing.io, .init(file), null);
    image.deinit(gpa);
    const m = try Metadata.read(.init(file), null);
    const f = m.raf.?.frame.?;
    const at = m.raf.?.data.bytes.ptr - file.ptr + @as(usize, @intCast(f.int(Raf.tag.offset).?));
    // A thousand times as high.
    std.mem.writeInt(u16, file[at + 5 ..][0..2], 12000, .big);
    std.mem.writeInt(u16, file[at + 14 ..][0..2], 2000, .big);
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidData, loader.load(gpa, testing.io, .init(file), &d));
    try testing.expectEqualStrings("sensor data too short for its size", d.reason);
}

test "refused, and why" {
    var px: [16 * 16]u16 = @splat(300);
    const cases = [_]struct { raw_testing.RafOptions, anyerror, []const u8 }{
        .{ .{ .layout = .{ 0, 1, 2, 1 } }, error.Unsupported, "super ccd sensors are not read yet" },
        .{ .{ .layout = .{ 0x0A, 0x0A, 0x09, 0x08 } }, error.Unsupported, "raf colour filter pattern not known" },
        .{ .{ .fuji = .{ .bits = 13 } }, error.Unsupported, "raf bit depth not known" },
        .{ .{ .black = &.{ 0, 0, 0, 16383 } }, error.InvalidData, "raf black level not below white" },
    };
    for (cases) |c| {
        const file = try raw_testing.rafFile(testing.allocator, &px, 16, c[0]);
        defer testing.allocator.free(file);
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c[1], loader.load(testing.allocator, testing.io, .init(file), &d));
        try testing.expectEqualStrings(c[2], d.reason);
    }
}
