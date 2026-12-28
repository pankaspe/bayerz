//! Tests of the CR2 reader, on small files of `testing.cr2File`.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const canon = @import("../canon.zig");
const loader = @import("../load.zig");
const CameraDb = @import("../CameraDb.zig");
const Metadata = @import("../Metadata.zig");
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

test "slices: none, equal, a last one wider or narrower, 2 and 4 components" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 0x3FFF, 1);
    defer gpa.free(px);
    const cases = [_]struct { slices: ?[3]u16, components: u8 = 2 }{
        .{ .slices = null },
        .{ .slices = .{ 0, 0, 48 } },
        .{ .slices = .{ 1, 24, 24 } },
        .{ .slices = .{ 1, 22, 26 } },
        .{ .slices = .{ 2, 17, 14 }, .components = 4 },
        .{ .slices = .{ 2, 15, 18 }, .components = 4 },
        .{ .slices = .{ 47, 1, 1 }, .components = 1 },
    };
    for (cases) |c| {
        const file = try raw_testing.cr2File(gpa, px, 48, .{ .slices = c.slices, .components = c.components });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqual(48, image.width);
        try testing.expectEqual(10, image.height);
        try testing.expectEqualSlices(u16, px, image.pixels);
    }
    // As two PowerShots do: one slice, not the sensor's width.
    const file = try raw_testing.cr2File(gpa, px, 48, .{ .raw = &.{.{ .tag = 0xC640, .value = .{ .shorts = &.{ 0, 0, 47 } } }} });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, px, image.pixels);
}

/// A colour table of `n` words, `values` at their places.
fn table(comptime n: usize, comptime version: i16, comptime values: []const struct { u16, []const u16 }) [n]u16 {
    var out: [n]u16 = @splat(0);
    out[0] = @bitCast(version);
    for (values) |v| @memcpy(out[v[0]..][0..v[1].len], v[1]);
    return out;
}

/// Sensor 64 × 40, the picture 24 columns and 8 rows in.
const sensor = [_]u16{ 34, 64, 40, 1, 1, 24, 8, 61, 37, 0, 0, 0, 0, 0, 0, 0, 0 };

test "borders, levels, white balance, presets and the camera's own values" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 64 * 40, 0x3FFF, 2);
    defer gpa.free(px);
    const colors = comptime table(1313, 10, &.{
        .{ 0x3F, &.{ 2048, 1024, 1024, 1536 } },
        .{ 0x80, &.{ 2000, 1000, 1000, 1500 } }, // daylight
        .{ 0x85, &.{ 2100, 1000, 1000, 1400 } }, // shade
        .{ 0x8A, &.{ 2200, 1000, 1000, 1300 } }, // cloudy
        .{ 0x9E, &.{ 2300, 1000, 1000, 1200 } }, // flash
        .{ 0x1F8, &.{ 2047, 2048, 2049, 2050 } },
        .{ 0x1FD, &.{12277} },
    });
    const file = try raw_testing.cr2File(gpa, px, 64, .{ .slices = .{ 1, 32, 32 }, .note = &.{
        .{ .tag = 0x95, .value = .{ .ascii = "EF50mm f/1.4 USM\x00" } },
        .{ .tag = 0xE0, .value = .{ .shorts = &sensor } },
        .{ .tag = 0x4001, .value = .{ .shorts = &colors } },
        .{ .tag = 0x4018, .value = .{ .longs = &.{ 20, 1, 0, 1, 0 } } },
    } });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    const want: core.Rect = .{ .x = 24, .y = 8, .width = 38, .height = 30 };
    try testing.expectEqual(want, image.active_area);
    try testing.expectEqual(want, image.crop);
    try testing.expectEqualSlices(f32, &.{ 2047, 2048, 2049, 2050 }, image.black.levels);
    try testing.expectEqual(12277, image.white[0]);
    try testing.expectEqual([3]f64{ 0.5, 1, 1024.0 / 1536.0 }, image.color.as_shot_neutral.?);
    try testing.expectEqual([2]f32{ 0.5, 1000.0 / 1500.0 }, image.color.white_presets[0].?);
    try testing.expectEqual([2]f32{ 1000.0 / 2200.0, 1000.0 / 1300.0 }, image.color.white_presets[1].?);
    try testing.expectEqual([2]f32{ 1000.0 / 2100.0, 1000.0 / 1400.0 }, image.color.white_presets[2].?);
    try testing.expectEqual(null, image.color.white_presets[3]);
    try testing.expectEqual([2]f32{ 1000.0 / 2300.0, 1000.0 / 1200.0 }, image.color.white_presets[5].?);
    try testing.expectEqual(.database, image.color.source);
    // The model's exposure is at a white of 15000; Highlight Tone Priority adds a stop.
    try testing.expectApproxEqAbs(0.25 + @log2((12277.0 - 2048.5) / (15000.0 - 2048.5)) + 1, image.color.baseline_exposure, 1e-6);
    const m = try Metadata.read(.init(file), null);
    try testing.expectEqualStrings("EF50mm f/1.4 USM", m.exif.lens_model.?);
}

test "a black that is not stated is the covered columns'" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 64 * 40, 0xFFF, 3);
    defer gpa.free(px);
    // Sites 128 to 131 by position under the cover; light from 12 columns before the picture.
    for (px, 0..) |*v, i| if (i % 64 < 48) {
        v.* = @intCast(128 + i % 2 + (i / 64 % 2) * 2);
    };
    var borders = sensor;
    borders[5] = 60;
    borders[7] = 63;
    borders[6] = 7; // odd: the pattern of the picture starts on a blue row
    const colors = comptime table(582, 0, &.{.{ 0x19, &.{ 2000, 1000, 1000, 1500 } }});
    const note = [_]Field{
        .{ .tag = 0xE0, .value = .{ .shorts = &borders } },
        .{ .tag = 0x4001, .value = .{ .shorts = &colors } },
    };
    const file = try raw_testing.cr2File(gpa, px, 64, .{ .model = "Canon EOS 20D\x00", .precision = 12, .note = &note });
    defer gpa.free(file);
    var image = try load(file);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(f32, &.{ 130, 131, 128, 129 }, image.black.levels);
    try testing.expectEqual(4095, image.white[0]);
    // Too narrow a cover: no black rather than a wrong one.
    borders[5] = 20;
    const narrow = try raw_testing.cr2File(gpa, px, 64, .{ .model = "Canon EOS 20D\x00", .precision = 12, .note = &note });
    defer gpa.free(narrow);
    var other = try load(narrow);
    defer other.deinit(gpa);
    try testing.expectEqualSlices(f32, &.{ 0, 0, 0, 0 }, other.black.levels);
}

test "an aspect ratio set in the camera is the crop, one that does not fit is not" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 64 * 40, 0x3FFF, 4);
    defer gpa.free(px);
    const cases = [_]struct { aspect: [5]u32, whole: bool = false, crop: core.Rect }{
        .{ .aspect = .{ 1, 30, 30, 4, 0 }, .crop = .{ .x = 28, .y = 8, .width = 30, .height = 30 } },
        // The camera's own picture is the whole one.
        .{ .aspect = .{ 1, 30, 30, 4, 0 }, .whole = true, .crop = .{ .x = 24, .y = 8, .width = 38, .height = 30 } },
        .{ .aspect = .{ 1, 30, 30, 10, 0 }, .crop = .{ .x = 24, .y = 8, .width = 38, .height = 30 } },
        .{ .aspect = .{ 1, 0, 30, 0, 0 }, .crop = .{ .x = 24, .y = 8, .width = 38, .height = 30 } },
        .{ .aspect = .{ 1, 30, 0xFFFFFFFF, 0, 0xFFFFFFFF }, .crop = .{ .x = 24, .y = 8, .width = 38, .height = 30 } },
    };
    for (cases) |c| {
        const file = try raw_testing.cr2File(gpa, px, 64, .{ .size = if (c.whole) .{ 38, 30 } else .{ c.aspect[1], c.aspect[2] }, .note = &.{
            .{ .tag = 0x9A, .value = .{ .longs = &c.aspect } },
            .{ .tag = 0xE0, .value = .{ .shorts = &sensor } },
        } });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqual(c.crop, image.crop);
    }
}

test "a table that counts in 14 bits beside samples of 12, the lowest white wins" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 64 * 10, 0xFFF, 5);
    defer gpa.free(px);
    const colors = comptime table(1227, 5, &.{ .{ 0x3F, &.{ 2000, 1000, 1000, 1500 } }, .{ 0x2B4, &.{ 1024, 1024, 1020, 1020 } }, .{ 0x2B9, &.{15120} } });
    const cases = [_]struct { iso: u16, white: f32 }{ .{ .iso = 100, .white = 3600 }, .{ .iso = 400, .white = 3780 } };
    for (cases) |c| {
        const file = try raw_testing.cr2File(gpa, px, 64, .{ .model = "Canon EOS Kiss F\x00", .precision = 12, .iso = c.iso, .note = &.{
            .{ .tag = 0x4001, .value = .{ .shorts = &colors } },
        } });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqualSlices(f32, &.{ 256, 256, 255, 255 }, image.black.levels);
        try testing.expectEqual(c.white, image.white[0]);
    }
}

test "the G9's own white balances, by the camera's setting" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 64 * 10, 0xFFF, 6);
    defer gpa.free(px);
    var lights: [0x50]u32 = @splat(0);
    // Green, red, blue, green.
    @memcpy(lights[2..6], &[_]u32{ 100, 200, 150, 100 });
    @memcpy(lights[10..14], &[_]u32{ 100, 220, 140, 100 });
    @memcpy(lights[50..54], &[_]u32{ 100, 250, 130, 100 });
    const cases = [_]struct { setting: u16, red: f64 }{ .{ .setting = 0, .red = 0.5 }, .{ .setting = 1, .red = 100.0 / 220.0 }, .{ .setting = 5, .red = 0.4 }, .{ .setting = 99, .red = 0.5 } };
    for (cases) |c| {
        var shot: [10]u16 = @splat(0);
        shot[7] = c.setting;
        const file = try raw_testing.cr2File(gpa, px, 64, .{ .model = "Canon PowerShot G9\x00", .precision = 12, .note = &.{
            .{ .tag = 0x04, .value = .{ .shorts = &shot } },
            .{ .tag = 0x29, .value = .{ .longs = &lights } },
        } });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectApproxEqAbs(c.red, image.color.as_shot_neutral.?[0], 1e-9);
        try testing.expect(image.color.white_presets[0] != null and image.color.white_presets[2] == null);
    }
}

test "whites by sensitivity" {
    const m3 = CameraDb.find("Canon", "Canon EOS M3").?;
    for ([_]?u32{ null, 100, 200, 400, 800, 1600, 12800 }) |iso| try testing.expectEqual(16000, canon.whiteOf(m3, iso).?);
    for ([_]u32{ 160, 320, 640, 1250, 2500, 5000, 10000, 20000 }) |iso| try testing.expectEqual(13200, canon.whiteOf(m3, iso).?);
    const b500 = CameraDb.find("Canon", "Canon EOS Rebel T1i").?;
    try testing.expectEqual(13200, canon.whiteOf(b500, 100).?);
    try testing.expectEqual(15600, canon.whiteOf(b500, 160).?);
}

test "an EOS at ISO 50 opens a stop darker, a PowerShot does not" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 64 * 40, 0x3FFF, 2);
    defer gpa.free(px);
    for ([_][]const u8{ "Canon EOS 5D Mark III\x00", "Canon PowerShot G16\x00" }, [_]f64{ 1, 0 }) |model, stops| {
        var e: [2]f64 = undefined;
        for (&e, [_]u16{ 50, 100 }) |*o, iso| {
            const file = try raw_testing.cr2File(gpa, px, 64, .{ .model = model, .iso = iso });
            defer gpa.free(file);
            var image = try load(file);
            defer image.deinit(gpa);
            o.* = image.color.baseline_exposure;
        }
        try testing.expectApproxEqAbs(stops, e[1] - e[0], 1e-9);
    }
}

/// A small raw's units, all of one pair of colours, their brightness `level` of its place.
fn smallUnits(gpa: Allocator, width: usize, height: usize, rows: usize, colours: [2]u16) ![]u16 {
    const n = 2 * rows + 2;
    const out = try gpa.alloc(u16, width * height / (2 * rows) * n);
    for (0..height / rows) |v| for (0..width / 2) |u| {
        const o = out[(v * width / 2 + u) * n ..][0..n];
        for (0..2 * rows) |i| o[i] = level(u * 2 + i % 2, v * rows + i / 2);
        o[n - 2 ..][0..2].* = colours;
    };
    return out;
}

fn level(x: usize, y: usize) u16 {
    return @intCast(3000 + x * 7 + y * 131);
}

/// `units` of a picture `width` wide in the order of a stream of vertical slices.
fn sliced(gpa: Allocator, units: []const u16, width: usize, rows: usize, slices: [3]u16) ![]u16 {
    const n = 2 * rows + 2;
    const line = width / 2 * n;
    const out = try gpa.alloc(u16, units.len);
    var at: usize = 0;
    for (0..slices[0] + 1) |k| {
        const wide: usize = if (k < slices[0]) slices[1] else slices[2];
        for (0..units.len / line) |v| {
            @memcpy(out[at..][0..wide], units[v * line + k * slices[1] ..][0..wide]);
            at += wide;
        }
    }
    return out;
}

const small_colors = table(1313, 10, &.{
    .{ 0x3F, &.{ 2048, 1024, 1024, 1536 } },
    .{ 0x7B, &.{ 512, 1280, 1280, 2048 } },
    .{ 0x80, &.{ 2000, 1000, 1000, 1500 } },
    .{ 0x1F8, &.{ 2048, 2048, 2048, 2048 } },
    .{ 0x1FD, &.{12288} },
});

test "small raws: slices of units, sides from the maker note, levels and balance" {
    const gpa = testing.allocator;
    const Case = struct { rows: usize, factors: u8, slices: ?[3]u16, stated: [2]u16, jpeg: [2]u16 };
    const cases = [_]Case{
        .{ .rows = 1, .factors = 0x21, .slices = null, .stated = .{ 64, 12 }, .jpeg = .{ 64, 12 } },
        .{ .rows = 1, .factors = 0x21, .slices = .{ 2, 40, 48 }, .stated = .{ 64, 12 }, .jpeg = .{ 64, 12 } },
        .{ .rows = 2, .factors = 0x22, .slices = .{ 1, 60, 132 }, .stated = .{ 64, 12 }, .jpeg = .{ 48, 16 } },
        .{ .rows = 2, .factors = 0x22, .slices = .{ 3, 48, 48 }, .stated = .{ 64, 12 }, .jpeg = .{ 64, 12 } },
    };
    for (cases) |c| {
        const units = try smallUnits(gpa, 64, 12, c.rows, .{ 16384 + 100, 16384 - 200 });
        defer gpa.free(units);
        const stream = try sliced(gpa, units, 64, c.rows, c.slices orelse .{ 0, 0, @intCast(32 * (2 * c.rows + 2)) });
        defer gpa.free(stream);
        const jpeg = try raw_testing.subsampledJpeg(gpa, stream, .{ .width = c.jpeg[0], .height = c.jpeg[1], .components = 3, .precision = 15, .factors = c.factors, .stream = true });
        defer gpa.free(jpeg);
        const file = try raw_testing.cr2File(gpa, &.{ 0, 0 }, 2, .{ .jpeg = jpeg, .slices = c.slices, .components = 1, .note = &.{
            .{ .tag = 0x10, .value = .{ .longs = &.{0x8000_0325} } },
            .{ .tag = 0xE0, .value = .{ .shorts = &.{ 34, c.stated[0], c.stated[1], 1, 1, 4, 2, 59, 9 } } },
            .{ .tag = 0x4001, .value = .{ .shorts = &small_colors } },
        } });
        defer gpa.free(file);
        var image = try load(file);
        defer image.deinit(gpa);
        try testing.expectEqual(64, image.width);
        try testing.expectEqual(12, image.height);
        try testing.expectEqual(3, image.channels);
        try testing.expectEqual(null, image.cfa);
        try testing.expectEqual(core.Rect{ .x = 4, .y = 2, .width = 56, .height = 8 }, image.crop);
        for (0..12) |y| for (0..64) |x| {
            const v = level(x, y);
            // Green: (-778 * 100 + 2048 * 200) >> 12.
            try testing.expectEqualSlices(u16, &.{ v - 200, v + 81, v + 100 }, image.pixels[(y * 64 + x) * 3 ..][0..3]);
        };
        // Multiplied by 1024 / {512, 1280, 2048}: what green was goes to the white.
        try testing.expectApproxEqAbs((12288.0 - 2048.0) * 1024.0 / 1280.0, image.white[0], 0.01);
        try testing.expectEqual(0, image.black.max());
        for ([3]f64{ 2.5, 1, 0.625 }, image.color.analog_balance) |want, got| try testing.expectApproxEqAbs(want, got, 1e-9);
        for ([3]f64{ 0.5 * 2.5, 1, 1024.0 / 1536.0 * 0.625 }, image.color.as_shot_neutral.?) |want, got| try testing.expectApproxEqAbs(want, got, 1e-9);
        const day = image.color.white_presets[0].?;
        try testing.expectApproxEqAbs(0.5 * 2.5, day[0], 1e-6);
        try testing.expectApproxEqAbs(1000.0 / 1500.0 * 0.625, day[1], 1e-6);
    }
}

test "small raws: the bodies' own colours" {
    const Small = canon.Small;
    // The first ones' brightness starts above zero.
    try testing.expectEqual([3]u16{ 488, 488, 488 }, Small.of(0x8000_0190, "", .half).rgb(1000, 16384, 16384));
    try testing.expectEqual([3]u16{ 1000, 1000, 1000 }, Small.of(0x8000_0382, "", .half).rgb(1000, 16384, 16384));
    try testing.expectEqual([3]u16{ 0, 0, 0 }, Small.of(0x8000_0190, "", .half).rgb(100, 16384, 16384));
    // The zero of the coarse ones, by body, firmware and sampling.
    const zeros = [_]struct { id: u32, firmware: []const u8 = "", half: i32, quarter: i32 }{
        .{ .id = 0x8000_0218, .firmware = "Firmware Version 1.0.6\x00", .half = 8, .quarter = 16 },
        .{ .id = 0x8000_0218, .firmware = "Firmware Version 1.0.7\x00", .half = 2, .quarter = 6 },
        .{ .id = 0x8000_0218, .firmware = "Firmware Version 2.1.2\x00", .half = 2, .quarter = 6 },
        .{ .id = 0x8000_0218, .firmware = "Firmware", .half = 8, .quarter = 16 },
        .{ .id = 0x8000_0250, .half = 2, .quarter = 6 },
        .{ .id = 0x8000_0261, .half = 2, .quarter = 6 },
        .{ .id = 0x8000_0281, .half = 2, .quarter = 6 },
        .{ .id = 0x8000_0287, .half = 2, .quarter = 6 },
    };
    for (zeros) |z| {
        try testing.expectEqual(z.half, Small.of(z.id, z.firmware, .half).coarse.?);
        try testing.expectEqual(z.quarter, Small.of(z.id, z.firmware, .quarter).coarse.?);
    }
    // 22929 / 16384 of four times red's colour, and so on.
    const s: Small = .{ .coarse = 0 };
    try testing.expectEqual([3]u16{ 5000 + 559, 5000 - 287, 5000 - 3 }, s.rgb(5000, 16384, 16484));
    try testing.expectEqual([3]u16{ 5000 + 1, 5000 - 138, 5000 + 708 }, s.rgb(5000, 16484, 16384));
    // Any value a corrupt stream has.
    _ = s.rgb(0xFFFF, 0xFFFF, 0xFFFF);
    _ = s.rgb(0, 0, 0);
}

test "small raws: what is refused, and why" {
    const gpa = testing.allocator;
    const units = try smallUnits(gpa, 64, 12, 2, .{ 16384, 16384 });
    defer gpa.free(units);
    const jpeg = try raw_testing.subsampledJpeg(gpa, units, .{ .width = 64, .height = 12, .components = 3, .precision = 15, .factors = 0x22, .stream = true });
    defer gpa.free(jpeg);
    const colors: Field = .{ .tag = 0x4001, .value = .{ .shorts = &small_colors } };
    const cases = [_]struct { note: []const Field = &.{colors}, slices: ?[3]u16 = null, err: anyerror = error.InvalidData, reason: []const u8 }{
        .{ .note = &.{.{ .tag = 0x10, .value = .{ .longs = &.{0x8000_0325} } }}, .err = error.Unsupported, .reason = "canon small raw without its white balance" },
        .{ .slices = .{ 1, 50, 142 }, .reason = "cr2 slices do not fit the sensor data" },
        .{ .slices = .{ 1, 60, 130 }, .reason = "cr2 slices do not fit the sensor data" },
        .{ .slices = .{ 1, 0, 192 }, .reason = "cr2 slices do not fit the sensor data" },
        .{ .note = &.{ colors, .{ .tag = 0xE0, .value = .{ .shorts = &.{ 34, 256, 3 } } } }, .reason = "canon small raw not of whole units" },
    };
    for (cases) |c| {
        const file = try raw_testing.cr2File(gpa, &.{ 0, 0 }, 2, .{ .jpeg = jpeg, .slices = c.slices, .components = 1, .note = c.note });
        defer gpa.free(file);
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, loader.load(gpa, testing.io, .init(file), &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
}

test "what is refused, and why" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 48 * 10, 0x3FFF, 7);
    defer gpa.free(px);
    const slices = struct {
        fn of(comptime v: [3]u16) Field {
            return .{ .tag = 0xC640, .value = .{ .shorts = &v } };
        }
    }.of;
    const cases = [_]struct { o: raw_testing.Cr2Options, err: anyerror, reason: []const u8 }{
        .{ .o = .{ .components = 3 }, .err = error.Unsupported, .reason = "cr2 of three whole colours" },
        .{ .o = .{ .raw = &.{.{ .tag = 0xC5E0, .value = .{ .longs = &.{9} } }} }, .err = error.Unsupported, .reason = "cr2 colour filter pattern not bayer" },
        .{ .o = .{ .raw = &.{slices(.{ 2, 17, 15 })} }, .err = error.InvalidData, .reason = "cr2 slices do not fit the sensor data" },
        .{ .o = .{ .raw = &.{slices(.{ 48, 1, 0 })} }, .err = error.InvalidData, .reason = "cr2 slices do not fit the sensor data" },
        .{ .o = .{ .raw = &.{slices(.{ 3, 0, 48 })} }, .err = error.InvalidData, .reason = "cr2 slices do not fit the sensor data" },
        .{ .o = .{ .raw = &.{slices(.{ 65535, 65535, 65535 })} }, .err = error.InvalidData, .reason = "sensor size out of limits" },
        .{ .o = .{ .raw = &.{.{ .tag = 256, .value = .{ .shorts = &.{50} } }} }, .err = error.InvalidData, .reason = "cr2 slices do not add up to its width" },
    };
    for (cases) |c| {
        const file = try raw_testing.cr2File(gpa, px, 48, c.o);
        defer gpa.free(file);
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, loader.load(gpa, testing.io, .init(file), &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
    // 64-bit slices, and a 64-bit aspect ratio, that go round when added.
    const units = try smallUnits(gpa, 64, 12, 1, .{ 16384, 16384 });
    defer gpa.free(units);
    const jpeg = try raw_testing.subsampledJpeg(gpa, units, .{ .width = 64, .height = 12, .components = 3, .precision = 15, .factors = 0x21, .stream = true });
    defer gpa.free(jpeg);
    for ([_][3]u64{ .{ 2, 1 << 63, 128 }, .{ 1, 64, std.math.maxInt(u64) } }) |v| {
        const small = try raw_testing.cr2File(gpa, &.{ 0, 0 }, 2, .{ .jpeg = jpeg, .components = 1, .raw = &.{.{ .tag = 0xC640, .value = .{ .long8s = &v } }}, .note = &.{.{ .tag = 0x4001, .value = .{ .shorts = &small_colors } }} });
        defer gpa.free(small);
        var why: Diagnostic = .{ .reason = "" };
        try testing.expectError(error.InvalidData, loader.load(gpa, testing.io, .init(small), &why));
        try testing.expectEqualStrings("cr2 slices do not fit the sensor data", why.reason);
    }
    {
        const max = std.math.maxInt(u64);
        const wide = try noise(gpa, 64 * 40, 0x3FFF, 4);
        defer gpa.free(wide);
        const turned = try raw_testing.cr2File(gpa, wide, 64, .{ .size = .{ 30, 30 }, .note = &.{
            .{ .tag = 0x9A, .value = .{ .long8s = &.{ 1, 30, 30, max, max } } },
            .{ .tag = 0xE0, .value = .{ .shorts = &sensor } },
        } });
        defer gpa.free(turned);
        var image = try load(turned);
        defer image.deinit(gpa);
        try testing.expectEqual(core.Rect{ .x = 24, .y = 8, .width = 38, .height = 30 }, image.crop);
    }
    // Without Canon's mark it is some TIFF.
    const file = try raw_testing.cr2File(gpa, px, 48, .{});
    defer gpa.free(file);
    file[8] = 'X';
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.Unsupported, loader.load(gpa, testing.io, .init(file), &d));
    try testing.expectEqualStrings(loader.not_read_yet, d.reason);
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
    const px = try noise(gpa, 32 * 6, 0xFFF, 8);
    defer gpa.free(px);
    const borders = [_]u16{ 34, 32, 6, 1, 1, 28, 1, 31, 5 };
    const files = [_][]const u8{
        try raw_testing.cr2File(gpa, px, 32, .{ .slices = .{ 2, 10, 12 }, .precision = 12, .size = .{ 2, 2 }, .note = &.{
            .{ .tag = 0x9A, .value = .{ .longs = &.{ 1, 2, 2, 1, 1 } } },
            .{ .tag = 0xE0, .value = .{ .shorts = &borders } },
            .{ .tag = 0x4018, .value = .{ .longs = &.{ 16, 1, 0, 1 } } },
        } }),
        try raw_testing.cr2File(gpa, px, 32, .{ .components = 4, .note = &.{
            .{ .tag = 0x04, .value = .{ .shorts = &.{ 0, 0, 0, 0, 0, 0, 0, 1 } } },
            .{ .tag = 0x29, .value = .{ .longs = &.{ 0, 0, 9, 9, 9, 9, 0, 0, 0, 0, 8, 7, 6, 5 } } },
        } }),
    };
    defer for (files) |f| gpa.free(f);
    for (files) |f| {
        try testing.expect(f.len <= core.testing.max_fuzz_input);
        try core.testing.expectAllocationFailureSafe(loadAny, f);
        for (0..f.len) |cut| try loadAny(gpa, f[0..cut]);
    }
    try core.testing.fuzzParser(loadAny, &files);
}

test "small raws: allocation failure, a file cut anywhere, bytes changed, fuzz" {
    const gpa = testing.allocator;
    var files: [2][]const u8 = undefined;
    var made: usize = 0;
    defer for (files[0..made]) |f| gpa.free(f);
    // The shortest table with multipliers.
    var colors: [692]u16 = @splat(0);
    colors[0x4E..][0..4].* = .{ 512, 1024, 1024, 2048 };
    for ([_]usize{ 1, 2 }, &files) |rows, *f| {
        const units = try smallUnits(gpa, 8, 4, rows, .{ 16400, 16300 });
        defer gpa.free(units);
        const jpeg = try raw_testing.subsampledJpeg(gpa, units, .{ .width = 8, .height = 4, .components = 3, .precision = 15, .factors = if (rows == 2) 0x22 else 0x21, .stream = true });
        defer gpa.free(jpeg);
        f.* = try raw_testing.cr2File(gpa, &.{ 0, 0 }, 2, .{ .jpeg = jpeg, .components = 1, .note = &.{
            .{ .tag = 0x10, .value = .{ .longs = &.{0x8000_0250} } },
            .{ .tag = 0x4001, .value = .{ .shorts = &colors } },
        } });
        made += 1;
        var image = try load(f.*);
        image.deinit(gpa);
        try core.testing.expectAllocationFailureSafe(loadAny, f.*);
        for (0..f.len) |cut| try loadAny(gpa, f.*[0..cut]);
    }
    // Any byte changed, too: files this long are slow to fuzz.
    const copy = try gpa.dupe(u8, files[1]);
    defer gpa.free(copy);
    var prng: std.Random.DefaultPrng = .init(11);
    const r = prng.random();
    for (0..20000) |_| {
        const at = [_]usize{ r.uintLessThan(usize, copy.len), r.uintLessThan(usize, 400) };
        for (at) |k| copy[k] = r.int(u8);
        try loadAny(gpa, copy);
        @memcpy(copy, files[1]);
    }
    try core.testing.fuzzParserUpTo(4096, loadAny, &files);
}

test "colour tables of every version, cut anywhere" {
    const gpa = testing.allocator;
    const px = try noise(gpa, 32 * 4, 0xFFF, 9);
    defer gpa.free(px);
    var words: [5120]u16 = @splat(700);
    for ([_]usize{ 1, 500, 582, 653, 674, 692, 702, 796, 1227, 1250, 1251, 1273, 1275, 1312, 1313, 1316, 1337, 1338, 1346, 1353, 1506, 1560, 1592, 1602, 5120 }) |n| {
        for ([_]i16{ -4, -3, 1, 4, 6, 9, 10, 11, 13, 14 }) |version| {
            words[0] = @bitCast(version);
            const file = try raw_testing.cr2File(gpa, px, 32, .{ .note = &.{.{ .tag = 0x4001, .value = .{ .shorts = words[0..n] } }} });
            defer gpa.free(file);
            var image = try load(file);
            defer image.deinit(gpa);
            // A known length says its white balance; the others say nothing.
            try testing.expectEqual(n > 500, image.color.as_shot_neutral != null);
        }
    }
}
