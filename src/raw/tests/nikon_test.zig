//! Tests of the NEF reader, on small files of `testing.nefFile`.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const nikon = @import("../nikon.zig");
const loader = @import("../load.zig");
const Metadata = @import("../Metadata.zig");
const PagedFile = @import("../PagedFile.zig");
const SensorImage = @import("../SensorImage.zig");
const raw_testing = @import("../testing.zig");
const Field = raw_testing.TiffBuilder.Field;

fn noise(gpa: Allocator, n: usize, max: u16, seed: u64) ![]u16 {
    const out = try gpa.alloc(u16, n);
    var prng: std.Random.DefaultPrng = .init(seed);
    for (out) |*v| v.* = prng.random().uintAtMost(u16, max);
    return out;
}

fn load(file: []const u8) !SensorImage {
    return loader.load(testing.allocator, testing.io, .init(file), null);
}

const first_values = [_]u8{ 0, 8, 0, 8, 0, 8, 0, 8 };

/// The linearization table of lossless files: the first values, no curve.
const lossless_table = [_]u8{ 0x46, 0x30 } ++ first_values ++ [_]u8{ 0, 32 };
const lossless: Field = .{ .tag = 0x96, .value = .{ .undef = &lossless_table } };

/// A table of `points`, big-endian, after the first values (8 each).
fn curveTable(gpa: Allocator, kind: [2]u8, points: []const u16, split: ?u16) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, &kind);
    try out.appendSlice(gpa, &first_values);
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, @intCast(points.len), .big);
    try out.appendSlice(gpa, &b);
    for (points) |p| {
        std.mem.writeInt(u16, &b, p, .big);
        try out.appendSlice(gpa, &b);
    }
    if (split) |s| {
        try out.appendNTimes(gpa, 0, 562 - out.items.len);
        std.mem.writeInt(u16, &b, s, .big);
        try out.appendSlice(gpa, &b);
    }
    return out.toOwnedSlice(gpa);
}

test "every packing, one strip and many, both byte orders" {
    const gpa = testing.allocator;
    const Case = struct { layout: raw_testing.NefLayout, bits: u16 = 12, model: []const u8 = "NIKON D7\x00" };
    for ([_]Case{
        .{ .layout = .words, .bits = 14 },
        .{ .layout = .words, .model = "COOLPIX X\x00" },
        .{ .layout = .high_words, .model = "COOLPIX P3\x00" },
        .{ .layout = .packed12 },
        .{ .layout = .padded12 },
        .{ .layout = .swapped12, .model = "COOLPIX B7\x00" },
        .{ .layout = .low12 },
        .{ .layout = .low14, .bits = 14 },
        .{ .layout = .compressed },
        .{ .layout = .compressed, .bits = 14 },
    }) |c| for ([_]std.builtin.Endian{ .big, .little }) |endian| for ([_]u32{ 0, 3 }) |rows| {
        if (rows != 0 and c.layout == .compressed) continue;
        // Little-endian notes keep their first values in that order too.
        var table = lossless_table;
        if (endian == .little) for (0..5) |k| std.mem.swap(u8, &table[2 + k * 2], &table[3 + k * 2]);
        const px = try noise(gpa, 64 * 10, (@as(u16, 1) << @intCast(c.bits)) - 1, 1);
        defer gpa.free(px);
        const file = try raw_testing.nefFile(gpa, px, 64, .{ .layout = c.layout, .bits = c.bits, .model = c.model, .endian = endian, .rows_per_strip = rows, .note = &.{.{ .tag = 0x96, .value = .{ .undef = &table } }} });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        // Ten samples in sixteen bytes: the row's last ones are read too.
        try testing.expectEqual(@as(u32, if (c.layout == .padded12) 70 else 64), image.width);
        for (0..10) |y| try testing.expectEqualSlices(u16, px[y * 64 ..][0..64], image.pixels[y * image.width ..][0..64]);
        try testing.expectEqual(@as(f32, if (c.bits == 14) 16383 else 4095), image.white[0]);
    };
}

test "lossy: a curve of points apart, a second table after the split, a point a level" {
    const gpa = testing.allocator;
    // 5 points over 4096 levels, 1024 apart; the last is past them all.
    const points = [_]u16{ 0, 100, 400, 1600, 3900 };
    const expect = struct {
        fn at(v: u16, step: u32) u16 {
            const i = v / step;
            const f = v % step;
            const next = points[@min(i + 1, points.len - 1)];
            return @intCast((points[@min(i, points.len - 1)] * (step - f) + next * f) / step);
        }
    }.at;
    // Rows change slowly after the split: the second table has short differences only.
    var coded: [48 * 10]u16 = undefined;
    var prng: std.Random.DefaultPrng = .init(5);
    for (&coded, 0..) |*v, i| {
        const y = i / 48;
        v.* = if (y < 6) prng.random().uintAtMost(u16, 1023) else if (i % 48 < 2) coded[i - 96] else @intCast(std.math.clamp(@as(i32, coded[i - 2]) + prng.random().intRangeAtMost(i32, -31, 31), 0, 1023));
    }
    for ([_]struct { kind: u8, split: u16, step: u32 }{ .{ .kind = 0x20, .split = 0, .step = 1024 }, .{ .kind = 0x20, .split = 6, .step = 1024 }, .{ .kind = 0x40, .split = 0, .step = 256 } }) |c| {
        const table = try curveTable(gpa, .{ 0x44, c.kind }, &points, c.split);
        defer gpa.free(table);
        const data = try raw_testing.nefCompress(gpa, &coded, 48, 0, c.split, .{ 8, 8, 8, 8 });
        defer gpa.free(data);
        const file = try raw_testing.nefFile(gpa, &coded, 48, .{ .bits = 12, .data = data, .note = &.{ .{ .tag = 0x93, .value = .{ .shorts = &.{4} } }, .{ .tag = 0x96, .value = .{ .undef = table } } } });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        for (coded, image.pixels) |v, got| try testing.expectEqual(expect(v, c.step), got);
        try testing.expectEqual(3900, image.white[0]);
    }
    // The first bodies': the curve ends before the bits do.
    var steps: [683]u16 = undefined;
    for (&steps, 0..) |*s, k| s.* = @intCast(k * k * 4095 / (682 * 682));
    for (&coded) |*v| v.* %= 683;
    const table = try curveTable(gpa, .{ 0x44, 0x10 }, &steps, null);
    defer gpa.free(table);
    const data = try raw_testing.nefCompress(gpa, &coded, 48, 0, 0, .{ 8, 8, 8, 8 });
    defer gpa.free(data);
    const file = try raw_testing.nefFile(gpa, &coded, 48, .{ .bits = 12, .data = data, .note = &.{ .{ .tag = 0x93, .value = .{ .shorts = &.{4} } }, .{ .tag = 0x96, .value = .{ .undef = table } } } });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    for (coded, image.pixels) |v, got| try testing.expectEqual(steps[v], got);
}

test "differences with their lowest bits left out" {
    // Eleven bits of which three are left out: eight written, the value in the middle of the eight.
    try testing.expectEqual(1028, nikon.difference(0x3B, 0x80));
    try testing.expectEqual(2044, nikon.difference(0x3B, 0xFF));
    try testing.expectEqual(-2044, nikon.difference(0x3B, 0x00));
    try testing.expectEqual(-1028, nikon.difference(0x3B, 0x7F));
    // None left out: lossless JPEG's.
    try testing.expectEqual(0, nikon.difference(0, 0));
    try testing.expectEqual(-1, nikon.difference(1, 0));
    try testing.expectEqual(1, nikon.difference(1, 1));
    try testing.expectEqual(-31, nikon.difference(5, 0));
    try testing.expectEqual(16383, nikon.difference(14, 16383));
}

test "levels, borders and white balance, the three kinds of note" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 4095, 2);
    defer gpa.free(px);
    const note = [_]Field{
        .{ .tag = 0x0C, .value = .{ .rationals = &.{ .{ 512, 256 }, .{ 384, 256 }, .{ 1, 1 }, .{ 1, 1 } } } },
        .{ .tag = 0x3D, .value = .{ .shorts = &.{ 1008, 1012, 1016, 1020 } } },
        .{ .tag = 0x45, .value = .{ .shorts = &.{ 4, 2, 40, 6 } } },
    };
    for ([_]@FieldType(raw_testing.NefOptions, "style"){ .tiff, .after, .bare }) |style| {
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .note = &note, .style = style, .cfa = &.{ 0, 0, 0, 0, 1, 0, 2, 1 } });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqual(core.Rect{ .x = 4, .y = 2, .width = 40, .height = 6 }, image.crop);
        try testing.expectEqual(core.Rect.sized(48, 10), image.active_area);
        // In 12 bits; green, red, blue, green.
        try testing.expectEqualSlices(f32, &.{ 253, 252, 255, 254 }, image.black.levels);
        try testing.expectEqual([3]f64{ 0.5, 1, 1.0 / 1.5 }, image.color.as_shot_neutral.?);
    }
    // Borders that do not fit are no borders.
    const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .note = &.{.{ .tag = 0x45, .value = .{ .shorts = &.{ 10, 2, 40, 6 } } }} });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqual(core.Rect.sized(48, 10), image.crop);
}

test "white balance of the bodies before the tag for it" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 4095, 3);
    defer gpa.free(px);
    const Case = struct { version: *const [4]u8, at: usize, values: [4]u16 };
    for ([_]Case{
        .{ .version = "0100", .at = 72, .values = .{ 500, 400, 250, 251 } },
        .{ .version = "0102", .at = 10, .values = .{ 500, 250, 251, 400 } },
        .{ .version = "0103", .at = 20, .values = .{ 500, 250, 400, 251 } },
    }) |c| {
        var table: [140]u8 = @splat(0);
        table[0..4].* = c.version.*;
        for (c.values, 0..) |v, k| std.mem.writeInt(u16, table[c.at + k * 2 ..][0..2], v, .big);
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .note = &.{.{ .tag = 0x97, .value = .{ .undef = &table } }} });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqual([3]f64{ 0.5, 1, 0.625 }, image.color.as_shot_neutral.?);
    }
    var first: [2560]u8 = @splat(0);
    std.mem.writeInt(u16, first[1248..1250], 512, .big);
    std.mem.writeInt(u16, first[1250..1252], 320, .big);
    const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .note = &.{.{ .tag = 0x14, .value = .{ .undef = &first } }} });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqual([3]f64{ 0.5, 1, 0.8 }, image.color.as_shot_neutral.?);
}

test "the D50's ciphered white balance" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 4095, 3);
    defer gpa.free(px);
    var table: [140]u8 = @splat(0);
    table[0..4].* = "0205".*;
    // 500, 250, 251, 400 after 74565 shots.
    table[18..26].* = .{ 0x44, 0x12, 0x76, 0x0F, 0x63, 0x3B, 0x0D, 0xD7 };
    for ([_]bool{ true, false }) |counted| {
        const note = [_]Field{ .{ .tag = 0x97, .value = .{ .undef = &table } }, .{ .tag = 0xA7, .value = .{ .longs = &.{0x12345} } } };
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .note = if (counted) &note else note[0..1] });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        if (counted) try testing.expectEqual([3]f64{ 0.5, 1, 0.625 }, image.color.as_shot_neutral.?) else try testing.expectEqual(null, image.color.as_shot_neutral);
    }
}

test "what the database adds: white at the file's bits, black, colours, borders by size" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 4095, 4);
    defer gpa.free(px);
    const Case = struct { model: []const u8, layout: raw_testing.NefLayout = .packed12, bits: u16 = 12, white: f32, black: f32 = 0 };
    for ([_]Case{
        .{ .model = "NIKON D7100\x00", .white = 3973 },
        .{ .model = "NIKON D7100\x00", .layout = .words, .bits = 14, .white = 15892 },
        .{ .model = "NIKON D90\x00", .white = 3767 },
        .{ .model = "COOLPIX B700\x00", .layout = .words, .white = 4000, .black = 200 },
    }) |c| {
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = c.layout, .bits = c.bits, .model = c.model });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqual(c.white, image.white[0]);
        try testing.expectEqual(c.black, image.black.levels[0]);
        try testing.expectEqual(.database, image.color.source);
    }
    const whole = try noise(gpa, 2012 * 1324, 4095, 5);
    defer gpa.free(whole);
    const file = try raw_testing.nefFile(gpa, whole, 2012, .{ .layout = .packed12, .bits = 12, .model = "NIKON D1H\x00" });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqual(core.Rect{ .x = 6, .y = 6, .width = 2000, .height = 1312 }, image.crop);
}

test "the sensitivity the Exif leaves out" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 4095, 6);
    defer gpa.free(px);
    for ([_]bool{ true, false }) |in_exif| for ([_][2]u16{ .{ 0, 400 }, .{ 0, 0 } }) |v| {
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .exif_iso = in_exif, .note = &.{.{ .tag = 2, .value = .{ .shorts = &v } }} });
        defer gpa.free(file);
        const m = try Metadata.read(.init(file), null);
        try testing.expectEqual(@as(?u32, if (in_exif) 200 else if (v[1] != 0) 400 else null), m.exif.iso);
    };
}

test "sensitivities under the sensor's own: the exposure less what the camera gave more" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 4095, 6);
    defer gpa.free(px);
    // ISO, how it was made, some more; the D800 written at Lo 1, at its own, at Hi 1; cut short.
    for ([_][]const u8{ "\x30\x01\x0c\x00\x02\x04\x30\x01", "\x30\x01\x0c\x00\x02\x01\x30\x01", "\x30\x01\x0c\x00\x00\x00\x30\x01", "\x30\x01\x0c\x00\x01\x04\x30\x01", "\x30\x01\x0c\x00\x02" }, [_]f64{ 1, 1.0 / 3.0, 0, 0, 0 }) |info, stops| {
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .note = &.{.{ .tag = 0x25, .value = .{ .undef = info } }} });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectApproxEqAbs(-stops, image.color.baseline_exposure, 1e-9);
    }
}

test "a lens without a name: its range" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 4095, 6);
    defer gpa.free(px);
    var buf: [64]u8 = undefined;
    const Case = struct { v: [4][2]u32, name: ?[]const u8 };
    for ([_]Case{
        .{ .v = .{ .{ 180, 10 }, .{ 550, 10 }, .{ 35, 10 }, .{ 56, 10 } }, .name = "18-55mm f/3.5-5.6" },
        .{ .v = .{ .{ 50, 1 }, .{ 50, 1 }, .{ 18, 10 }, .{ 18, 10 } }, .name = "50mm f/1.8" },
        .{ .v = .{ .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 } }, .name = null },
        .{ .v = .{ .{ 50, 1 }, .{ 50, 0 }, .{ 2, 1 }, .{ 2, 1 } }, .name = null },
    }) |c| {
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .note = &.{.{ .tag = 0x84, .value = .{ .rationals = &c.v } }} });
        defer gpa.free(file);
        const m = try Metadata.read(.init(file), null);
        if (c.name) |n| try testing.expectEqualStrings(n, m.lensName(&buf).?) else try testing.expectEqual(null, m.lensName(&buf));
    }
}

/// The raw IFD's distortion: the setting, then three coefficients in 2^-20.
fn distortion(setting: u8, k: [3]f64) [84]u8 {
    var out: [84]u8 = @splat(0);
    out[0..5].* = "0100".* ++ .{setting};
    for (k, 0..) |v, i| {
        std.mem.writeInt(i32, out[0x14 + i * 8 ..][0..4], @intFromFloat(@round(v * 1048576)), .big);
        std.mem.writeInt(i32, out[0x18 + i * 8 ..][0..4], 1048576, .big);
    }
    return out;
}

test "a lens's distortion, when the camera corrected it" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 32, 4095, 4);
    defer gpa.free(px);
    // A 14-30 mm at 14.
    const k = [3]f64{ 0.007648, -0.006517, 0.051937 };
    for (0..4) |setting| {
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .raw_note = &.{.{ .tag = 5, .value = .{ .undef = &distortion(@intCast(setting), k) } }} });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        const d = image.lens.distortion orelse {
            try testing.expect(setting == 0 or setting == 2);
            continue;
        };
        try testing.expect(setting == 1 or setting == 3);
        for (1..21) |i| {
            const r = @as(f64, @floatFromInt(i)) / 20;
            const s: f64 = d[3];
            const x = s * r;
            const ours = x * (1 + d[0] * std.math.pow(f64, x, 2) + d[1] * std.math.pow(f64, x, 4) + d[2] * std.math.pow(f64, x, 6));
            const camera = x * (1 + k[2] * x * x + k[1] * x * x * x + k[0] * x * x * x * x);
            // Of a half-diagonal of 5000: half a pixel.
            try testing.expectApproxEqAbs(camera, ours, 1e-4);
        }
    }
}

/// A Coolpix's curve: per cent at the sixteenths of the way to the corner.
fn curve(per_cent: [17]f64) [148]u8 {
    var out: [148]u8 = @splat(0);
    out[0..8].* = "0100".* ++ .{ 3, 2, 17, 1 };
    for (per_cent, 0..) |v, k| {
        std.mem.writeInt(i32, out[8 + k * 8 ..][0..4], @intFromFloat(@round(v * 100000)), .big);
        // Zeros past the last point, one of them with its scale.
        std.mem.writeInt(i32, out[12 + k * 8 ..][0..4], if (v == 0 and k == 16) 0 else 100000, .big);
    }
    return out;
}

test "a Coolpix's distortion: a curve by the radius recorded, when the camera corrected it" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 32, 4095, 4);
    defer gpa.free(px);
    for ([_]f64{ 3, -25 }) |k| for ([_]u8{ 0, 1 }) |on| {
        var v: [17]f64 = undefined;
        for (&v, 0..) |*o, i| o.* = k * std.math.pow(f64, @as(f64, @floatFromInt(i)) / 16, 2);
        // What no corrected point is read from is left out.
        if (k < 0) v[15..17].* = .{ 0, 0 };
        const file = try raw_testing.nefFile(gpa, px, 48, .{ .layout = .packed12, .bits = 12, .note = &.{.{ .tag = 0x2B, .value = .{ .undef = &("0100".* ++ .{on} ++ @as([11]u8, @splat(0))) } }}, .raw_note = &.{.{ .tag = 2, .value = .{ .undef = &curve(v) } }} });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        const d = image.lens.distortion orelse {
            try testing.expect(on == 0);
            continue;
        };
        try testing.expect(on == 1);
        const scale: f64 = d[3];
        // A cushion is made smaller until its corner is the recorded one; a barrel is not enlarged.
        try testing.expectApproxEqAbs(@as(f64, if (k > 0) 1.0 / 1.03 else 1), scale, 2e-3);
        for (1..21) |i| {
            const r = @as(f64, @floatFromInt(i)) / 20;
            const x = scale * r;
            const at = x * (1 + x * x * (d[0] + x * x * (d[1] + x * x * d[2])));
            try testing.expectApproxEqAbs(x * (1 + k / 100 * at * at), at, 1.5e-3);
        }
    };
}

/// Two pixels of a small raw.
fn smallPair(y1: u12, y2: u12, blue: u12, red: u12) [6]u8 {
    var out: [6]u8 = undefined;
    std.mem.writeInt(u48, &out, @as(u48, red) << 36 | @as(u48, blue) << 24 | @as(u48, y2) << 12 | y1, .little);
    return out;
}

test "small raw: the curve, the colours, the balance" {
    const gpa = testing.allocator;
    const rows = [_][2][6]u8{
        .{ smallPair(0, 64, 2048, 2048), smallPair(1024, 2048, 2048, 2048) },
        .{ smallPair(801, 801, 2348, 2048), smallPair(801, 801, 2348, 2048) },
        .{ smallPair(801, 801, 2048, 2348), smallPair(801, 4095, 2048, 2348) },
        .{ smallPair(0, 0, 0, 0), smallPair(4095, 4095, 4095, 4095) },
    };
    const px: [4 * 4]u16 = @splat(0);
    const file = try raw_testing.nefFile(gpa, &px, 4, .{ .model = "NIKON D810\x00", .bits = 12, .data = std.mem.asBytes(&rows), .note = &.{
        .{ .tag = 0x0C, .value = .{ .rationals = &.{ .{ 2, 1 }, .{ 5, 4 }, .{ 1, 1 } } } },
        .{ .tag = 0x3D, .value = .{ .shorts = &.{ 600, 600, 600, 600 } } },
    } });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqual(3, image.channels);
    try testing.expectEqual(null, image.cfa);
    try testing.expectEqual(65535, image.white[0]);
    try testing.expectEqual(0, image.black.max());
    try testing.expectEqual([3]f64{ 2, 1, 1.25 }, image.color.analog_balance);
    try testing.expectEqual([3]f64{ 1, 1, 1 }, image.color.as_shot_neutral.?);
    for ([4]u16{ 0, 353, 14870, 65535 }, 0..) |v, x| {
        try testing.expectEqualSlices(u16, &.{ v, v, v }, image.pixels[x * 3 ..][0..3]);
    }
    // As measured on a file with these very values.
    for ([_][3]f32{ .{ 9231, 7121, 25452 }, .{ 21268, 5176, 9110 } }, 1..) |want, y| {
        for (want, image.pixels[y * 12 ..][0..3]) |a, b| try testing.expectApproxEqRel(a, @as(f32, @floatFromInt(b)), 0.005);
    }
}

test "what is refused, and why" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 4095, 6);
    defer gpa.free(px);
    const small = try gpa.alloc(u8, 48 * 10 * 3);
    defer gpa.free(small);
    @memset(small, 7);
    const odd: Field = .{ .tag = 0x96, .value = .{ .undef = &([_]u8{ 0x51, 0x30 } ++ @as([20]u8, @splat(0))) } };
    const short: Field = .{ .tag = 0x96, .value = .{ .undef = "\x44\x20\x00\x08\x00" } };
    const none: Field = .{ .tag = 0x96, .value = .{ .undef = &([_]u8{ 0x44, 0x20 } ++ @as([20]u8, @splat(0))) } };
    const cut: Field = .{ .tag = 0x96, .value = .{ .undef = &([_]u8{ 0x44, 0x20 } ++ @as([20]u8, @splat(1))) } };
    const cases = [_]struct { o: raw_testing.NefOptions, err: anyerror = error.Unsupported, reason: []const u8 }{
        .{ .o = .{ .note = &.{.{ .tag = 0x93, .value = .{ .shorts = &.{13} } }} }, .reason = "nikon high efficiency raw not read yet" },
        .{ .o = .{ .bits = 12, .data = small, .rows_per_strip = 5 }, .reason = "nikon's small raw in an unknown layout" },
        .{ .o = .{ .code = 7 }, .reason = "nef compression not read yet" },
        .{ .o = .{ .note = &.{odd} }, .reason = "nef compression not read yet" },
        .{ .o = .{ .note = &.{short} }, .err = error.InvalidData, .reason = "nef linearization table too short" },
        .{ .o = .{ .note = &.{none} }, .err = error.InvalidData, .reason = "nef curve without points" },
        .{ .o = .{ .note = &.{cut} }, .err = error.InvalidData, .reason = "nef linearization table too short" },
        .{ .o = .{ .note = &.{lossless}, .data = small[0..100] }, .err = error.InvalidData, .reason = "sensor data too short for its size" },
        .{ .o = .{ .note = &.{lossless}, .bits = 14, .data = small[0..130] }, .err = error.InvalidData, .reason = "compressed sensor data corrupt" },
        .{ .o = .{ .layout = .packed12, .bits = 12, .cfa = &.{ 5, 3, 1, 4 } }, .reason = "nef colour filter pattern not bayer" },
        .{ .o = .{ .layout = .packed12, .bits = 10 }, .reason = "nef bits per sample not 12 or 14" },
        .{ .o = .{ .layout = .packed12, .bits = 12, .data = small[0..333] }, .reason = "nef packing not known" },
        .{ .o = .{ .layout = .packed12, .bits = 12, .model = "NIKON D1X\x00" }, .reason = "nikon D1X's oblong photosites not developed yet" },
        .{ .o = .{ .layout = .packed12, .bits = 12, .note = &.{.{ .tag = 0x3D, .value = .{ .shorts = &.{ 16384, 0, 0, 0 } } }} }, .err = error.InvalidData, .reason = "nef black level not below white" },
    };
    for (cases) |c| {
        const file = try raw_testing.nefFile(gpa, px, 48, c.o);
        defer gpa.free(file);
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, loader.load(gpa, testing.io, .init(file), &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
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
    const px = try noise(gpa, 16 * 6, 1023, 8);
    defer gpa.free(px);
    const table = try curveTable(gpa, .{ 0x44, 0x20 }, &.{ 0, 100, 400, 1600, 3900 }, 3);
    defer gpa.free(table);
    const data = try raw_testing.nefCompress(gpa, px, 16, 0, 0, .{ 8, 8, 8, 8 });
    defer gpa.free(data);
    var small: [16 * 6 * 3]u8 = undefined;
    for (&small, 0..) |*b, i| b.* = @truncate(i * 37);
    const files = [_][]const u8{
        try raw_testing.nefFile(gpa, px, 16, .{ .bits = 12, .data = data, .note = &.{ .{ .tag = 0x93, .value = .{ .shorts = &.{4} } }, .{ .tag = 0x96, .value = .{ .undef = table } } } }),
        try raw_testing.nefFile(gpa, px, 16, .{
            .note = &.{ lossless, .{ .tag = 0x45, .value = .{ .shorts = &.{ 2, 2, 12, 2 } } }, .{ .tag = 0x3D, .value = .{ .shorts = &.{ 400, 400, 400, 400 } } } },
            .raw_note = &.{.{ .tag = 5, .value = .{ .undef = &distortion(1, .{ 0.01, -0.02, 0.05 }) } }},
        }),
        try raw_testing.nefFile(gpa, px, 16, .{ .layout = .padded12, .bits = 12, .rows_per_strip = 2, .style = .bare, .note = &.{.{ .tag = 0x0C, .value = .{ .rationals = &.{ .{ 2, 1 }, .{ 3, 2 }, .{ 1, 1 } } } }} }),
        try raw_testing.nefFile(gpa, px, 16, .{ .layout = .low12, .bits = 12, .style = .after }),
        try raw_testing.nefFile(gpa, px, 16, .{ .layout = .swapped12, .bits = 12, .model = "COOLPIX B7\x00" }),
        try raw_testing.nefFile(gpa, px, 16, .{ .bits = 12, .data = &small }),
    };
    defer for (files) |f| gpa.free(f);
    for (files) |f| {
        try testing.expect(f.len <= core.testing.max_fuzz_input);
        try core.testing.expectAllocationFailureSafe(loadAny, f);
        for (0..f.len) |n| try loadAny(gpa, f[0..n]);
    }
    try core.testing.fuzzParser(loadAny, &files);
}

test "read block by block: all of it before the rows are shared out, an error when the file got shorter" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 512 * 400, 4095, 12);
    defer gpa.free(px);
    const small = try gpa.alloc(u8, 256 * 400 * 3);
    defer gpa.free(small);
    @memset(small, 0x55);
    for ([_]raw_testing.NefOptions{ .{ .layout = .packed12, .bits = 12, .rows_per_strip = 100 }, .{ .bits = 12, .data = small } }) |o| {
        const width: u32 = if (o.data == null) 512 else 256;
        const file = try raw_testing.nefFile(gpa, px[0 .. width * 400], width, o);
        defer gpa.free(file);
        // The small raw says its balance; without one it is refused before or after, all the same here.
        for ([_]bool{ false, true }) |cut| {
            var tmp = testing.tmpDir(.{});
            defer tmp.cleanup();
            try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.NEF", .data = file });
            const handle = try tmp.dir.openFile(testing.io, "a.NEF", .{ .mode = .read_write });
            defer handle.close(testing.io);
            var paged: PagedFile = try .init(gpa, testing.io, handle);
            defer paged.deinit(gpa);
            const m = try Metadata.read(paged.source(), null);
            if (cut) {
                try handle.setLength(testing.io, PagedFile.block_size);
                try testing.expectError(error.InvalidData, nikon.open(m, null, null));
                try testing.expect(paged.read_failed);
            } else {
                const r = try nikon.open(m, null, null);
                const reads = paged.reads;
                const image = try nikon.decode(gpa, gpa, testing.io, r, null);
                defer gpa.free(image.pixels);
                try testing.expectEqual(reads, paged.reads);
                if (o.data == null) try testing.expectEqualSlices(u16, px, image.pixels);
            }
        }
    }
}
