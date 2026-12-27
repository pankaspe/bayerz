//! Tests of the ARW decoder. Pixel-exactness on real files is checked by the corpus and
//! cameras tools against LibRaw; here the data is produced by an independent test encoder.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const sony = @import("../sony.zig");
const radial = @import("../radial.zig");
const loader = @import("../load.zig");
const CameraDb = @import("../CameraDb.zig");
const Metadata = @import("../Metadata.zig");
const SensorImage = @import("../SensorImage.zig");
const raw_testing = @import("../testing.zig");

/// Samples up to `max`, every kind of step: smooth, noise, both extremes.
fn wild(gpa: Allocator, width: u32, height: u32, max: u16, seed: u64) ![]u16 {
    const px = try gpa.alloc(u16, @as(usize, width) * height);
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    for (px, 0..) |*p, k| p.* = switch (r.uintLessThan(u8, 6)) {
        0 => 0,
        1 => max,
        2 => r.uintAtMost(u16, max),
        else => @intCast((max / 2 + (k % width) * 7 + r.uintLessThan(u32, 64)) % max),
    };
    return px;
}

/// 11-bit samples whose blocks are exact: in each run of 32, values a step apart from a lowest.
fn blocky(gpa: Allocator, width: u32, height: u32, seed: u64) ![]u16 {
    const px = try gpa.alloc(u16, @as(usize, width) * height);
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    for (0..px.len / 32) |b| for (0..2) |parity| {
        const shift = r.uintLessThan(u4, 5);
        const step = @as(u16, 1) << shift;
        const low = r.uintAtMost(u16, 0x7FF -| 127 * step);
        for (0..16) |i| px[b * 32 + i * 2 + parity] = low + step * switch (i) {
            0 => @as(u16, 127),
            1 => 0,
            else => r.uintAtMost(u16, 127),
        };
    };
    return px;
}

fn openAndDecode(gpa: Allocator, file: []const u8) !SensorImage {
    const m = try Metadata.read(.init(file), null);
    try testing.expect(sony.isArw(m));
    return sony.decode(gpa, gpa, testing.io, try sony.open(m, null), null);
}

test "round trip: the exact layouts" {
    const gpa = testing.allocator;
    const cases = [_]struct { layout: raw_testing.ArwLayout, width: u32, height: u32, max: u16 }{
        .{ .layout = .plain16, .width = 6, .height = 4, .max = 0x3FFF },
        .{ .layout = .plain16, .width = 100, .height = 130, .max = 0x3FFF },
        .{ .layout = .packed12, .width = 6, .height = 4, .max = 0xFFF },
        .{ .layout = .packed12, .width = 100, .height = 130, .max = 0xFFF },
        .{ .layout = .tiles, .width = 16, .height = 16, .max = 0x3FFF },
        .{ .layout = .tiles, .width = 96, .height = 32, .max = 0x3FFF },
        .{ .layout = .columns, .width = 6, .height = 12, .max = 0xFFF },
        .{ .layout = .columns, .width = 60, .height = 48, .max = 0xFFF },
    };
    for (cases, 0..) |c, seed| {
        const px = try wild(gpa, c.width, c.height, c.max, seed);
        defer gpa.free(px);
        const file = try raw_testing.arwFile(gpa, px, c.width, .{ .layout = c.layout });
        defer gpa.free(file);
        var image = try openAndDecode(gpa, file);
        defer image.deinit(gpa);
        try testing.expectEqual(c.width, image.width);
        try testing.expectEqual(c.height, image.height);
        try testing.expectEqualSlices(u16, px, image.pixels);
    }
}

test "round trip: the lossy blocks, then the tone curve" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 32, 1 }, .{ 64, 3 }, .{ 320, 150 } }, 0..) |size, seed| {
        const px = try blocky(gpa, size[0], size[1], seed);
        defer gpa.free(px);
        const file = try raw_testing.arwFile(gpa, px, size[0], .{ .layout = .blocks });
        defer gpa.free(file);
        var image = try openAndDecode(gpa, file);
        defer image.deinit(gpa);
        const curve = sony.curveOf(.{ 2000, 2600, 3225, 3525 });
        for (px, image.pixels) |v, got| try testing.expectEqual(curve[v], got);
    }
}

test "the tone curve: slopes 1, 2, 4, 8, 16 between the bends" {
    const c = sony.curveOf(.{ 2000, 2600, 3225, 3525 });
    try testing.expectEqual(0, c[0]);
    try testing.expectEqual(2000, c[1000]);
    try testing.expectEqual(2000 + 600 * 2, c[1300]);
    // Index 3226 is one step past the third bend (3225), of 8.
    try testing.expectEqual(2000 + 600 * 2 + 625 * 4 + 8, c[1613]);
    try testing.expectEqual(2000 + 600 * 2 + 625 * 4 + 300 * 8 + (4094 - 3525) * 16, c[2047]);
    // No bend at all (what lossless files write): steps of 16 from the start.
    const steep = sony.curveOf(.{ 0, 0, 0, 0 });
    try testing.expectEqual(4094 * 16, steep[2047]);
}

test "a block with both marks on one sample reads nothing past its end" {
    var in: [32]u8 = @splat(0xFF);
    // Highest and lowest both at place 0: fifteen steps for fourteen places.
    std.mem.writeInt(u32, in[0..4], 0x7FF, .little);
    var out: [32]u16 = undefined;
    const curve = sony.curveOf(.{ 0xFFF, 0xFFF, 0xFFF, 0xFFF });
    sony.unpackBlocks(&in, &curve, &out);
    try testing.expectEqual(curve[0x7FF], out[0]);
    try testing.expectEqual(curve[0], out[30]);
}

test "the R1 writes its words the other way round" {
    const gpa = testing.allocator;
    const px = [_]u16{ 0x0102, 0x0304, 0x0506, 0x0708 };
    const file = try raw_testing.arwFile(gpa, &px, 2, .{ .model = "DSC-R1\x00" });
    defer gpa.free(file);
    var image = try openAndDecode(gpa, file);
    defer image.deinit(gpa);
    for (px, image.pixels) |a, b| try testing.expectEqual(@byteSwap(a), b);
}

/// A file with everything Sony's private part says: a 64 × 48 sensor, the picture 56 × 36 at (4, 6).
fn full(gpa: Allocator, layout: raw_testing.ArwLayout, extra: []const raw_testing.TiffBuilder.Field, exif: []const raw_testing.TiffBuilder.Field) ![]u8 {
    const px = if (layout == .blocks) try blocky(gpa, 64, 48, 5) else try wild(gpa, 64, 48, 0xFFF, 5);
    defer gpa.free(px);
    return raw_testing.arwFile(gpa, px, 64, .{
        .layout = layout,
        .extra = extra,
        .exif = exif,
        .private = &.{
            .{ .tag = 0x7310, .value = .{ .shorts = &.{ 512, 513, 514, 515 } } },
            .{ .tag = 0x7313, .value = .{ .sshorts = &.{ 2048, 1024, 1024, 1536 } } },
            .{ .tag = 0x74C3, .value = .{ .longs = &.{ 4, 6, 60, 42 } } },
            .{ .tag = 0x7820, .value = .{ .shorts = &.{ 2000, 1000, 1600 } } },
            .{ .tag = 0x7822, .value = .{ .shorts = &.{ 1250, 1000, 0 } } },
        },
    });
}

test "load: levels, white balance, areas from the ciphered part" {
    const gpa = testing.allocator;
    const file = try full(gpa, .plain16, &.{}, &.{});
    defer gpa.free(file);
    var image = try loader.load(gpa, testing.io, .init(file), null);
    defer image.deinit(gpa);
    // RGGB from the corner: red, green on red rows, green on blue rows, blue.
    try testing.expectEqualSlices(f32, &.{ 512, 513, 514, 515 }, image.black.levels);
    try testing.expectEqual(16383, image.white[0]);
    try testing.expectEqual([3]f64{ 0.5, 1, 1024.0 / 1536.0 }, image.color.as_shot_neutral.?);
    try testing.expectEqual([3]f64{ 0.5, 1, 0.625 }, image.color.whitePreset(.daylight).?);
    // A zero among its values: no preset; one not written: none either.
    try testing.expectEqual(null, image.color.whitePreset(.tungsten));
    try testing.expectEqual(null, image.color.whitePreset(.shade));
    try testing.expectEqual(core.Rect{ .x = 4, .y = 6, .width = 56, .height = 36 }, image.crop);
    try testing.expectEqual(core.Rect{ .x = 0, .y = 0, .width = 64, .height = 48 }, image.active_area);
    try testing.expect(!image.lens.any());
}

test "load: sensitivities under the sensor's own open darker, each model by its own" {
    const gpa = testing.allocator;
    const px = try wild(gpa, 64, 48, 0xFFF, 5);
    defer gpa.free(px);
    const Case = struct { []const u8, u16, f64 };
    for ([_]Case{ .{ "ILCE-7R\x00", 50, 1 }, .{ "ILCE-7R\x00", 100, 0 }, .{ "DSLR-A900\x00", 160, 0.7 }, .{ "DSLR-A900\x00", 200, 0 }, .{ "ILCE-6000\x00", 50, 0 } }) |c| {
        const file = try raw_testing.arwFile(gpa, px, 64, .{ .model = c[0], .exif = &.{.{ .tag = 0x8827, .value = .{ .shorts = &.{c[1]} } }} });
        defer gpa.free(file);
        var image = try loader.load(gpa, testing.io, .init(file), null);
        defer image.deinit(gpa);
        const own = CameraDb.find("SONY", c[0][0 .. c[0].len - 1]).?.baseline_exposure orelse 0;
        try testing.expectApproxEqAbs(own - c[2], image.color.baseline_exposure, 1e-9);
    }
}

test "load: 12-bit layouts take the levels to their depth" {
    const gpa = testing.allocator;
    const packed_file = try full(gpa, .packed12, &.{}, &.{});
    defer gpa.free(packed_file);
    var a = try loader.load(gpa, testing.io, .init(packed_file), null);
    defer a.deinit(gpa);
    try testing.expectEqualSlices(f32, &.{ 128, 128, 129, 129 }, a.black.levels);
    try testing.expectEqual(4095, a.white[0]);

    const columns = try full(gpa, .columns, &.{}, &.{});
    defer gpa.free(columns);
    var b = try loader.load(gpa, testing.io, .init(columns), null);
    defer b.deinit(gpa);
    try testing.expectEqualSlices(f32, &.{ 0, 0, 0, 0 }, b.black.levels);
    try testing.expectEqual(4095, b.white[0]);
}

test "load: the raw ifd's own levels and crop win, an aspect ratio cuts the crop" {
    const gpa = testing.allocator;
    const file = try full(gpa, .plain16, &.{
        .{ .tag = 0x7310, .value = .{ .shorts = &.{ 800, 800, 800, 800 } } },
        .{ .tag = 0x7313, .value = .{ .sshorts = &.{ 1024, 1024, 1024, 1024 } } },
        .{ .tag = 50719, .value = .{ .longs = &.{ 2, 4 } } },
        .{ .tag = 50720, .value = .{ .longs = &.{ 54, 36 } } },
    }, &.{
        .{ .tag = 0xA002, .value = .{ .longs = &.{54} } },
        .{ .tag = 0xA003, .value = .{ .longs = &.{30} } },
    });
    defer gpa.free(file);
    var image = try loader.load(gpa, testing.io, .init(file), null);
    defer image.deinit(gpa);
    try testing.expectEqual(800, image.black.levels[0]);
    try testing.expectEqual([3]f64{ 1, 1, 1 }, image.color.as_shot_neutral.?);
    // 54 × 36 cut to 30 rows, two of the six above.
    try testing.expectEqual(core.Rect{ .x = 2, .y = 6, .width = 54, .height = 30 }, image.crop);
    // As wide a margin after the picture as before it.
    try testing.expectEqual(core.Rect{ .x = 0, .y = 0, .width = 58, .height = 44 }, image.active_area);
}

test "load: black not below white, a crop outside the sensor" {
    const gpa = testing.allocator;
    const dark = try full(gpa, .plain16, &.{.{ .tag = 0x7310, .value = .{ .longs = &.{ 512, 512, 20000, 512 } } }}, &.{});
    defer gpa.free(dark);
    try expectRefused(dark, error.InvalidData, "arw black level not below white");
    const out = try full(gpa, .plain16, &.{
        .{ .tag = 50719, .value = .{ .longs = &.{ 40, 4 } } },
        .{ .tag = 50720, .value = .{ .longs = &.{ 54, 36 } } },
    }, &.{});
    defer gpa.free(out);
    var image = try loader.load(gpa, testing.io, .init(out), null);
    defer image.deinit(gpa);
    try testing.expectEqual(core.Rect{ .x = 0, .y = 0, .width = 64, .height = 48 }, image.crop);
}

test "the cipher is its own inverse and handles any length" {
    var data: [1024]u8 = undefined;
    for (&data, 0..) |*b, k| b.* = @truncate(k * 7);
    var once: [1024]u8 = undefined;
    var twice: [1024]u8 = undefined;
    for ([_]usize{ 0, 4, 508, 512, 1024 }) |n| {
        sony.decipher(data[0..n], 0x12345678, once[0..n]);
        if (n >= 4) try testing.expect(!std.mem.eql(u8, data[0..n], once[0..n]));
        sony.decipher(once[0..n], 0x12345678, twice[0..n]);
        try testing.expectEqualSlices(u8, data[0..n], twice[0..n]);
    }
}

/// How far, in parts of a half-diagonal, the fit is from the enlarged table at radius `r`.
fn fitError(table: radial.Table, short: f64, r: f64, d: [4]f32) f64 {
    const s = table.scale(short);
    const want = s * r * table.at(s * r);
    const t = d[3] * r;
    const t2 = t * t;
    return @abs(t * (1 + t2 * (d[0] + t2 * (d[1] + t2 * d[2]))) - want);
}

test "distortion: the fit follows the table, the picture fills its frame" {
    // Tables of real lenses: barrel (E PZ 16-50), pincushion (FE 24-105), an RX100's.
    const tables = [_][]const i32{
        &.{ 7, 0, -29, -65, -119, -180, -262, -349, -449, -553, -676, -798, -931, -1060, -1193, -1330 },
        &.{ 2, 2, 4, 9, 18, 31, 45, 63, 84, 111, 146, 185, 232, 288, 352, 429 },
        &.{ -649, -645, -629, -601, -561, -508, -442, -360, -258, -136, 0 },
    };
    const short = 2.0 / @sqrt(13.0); // 3:2, the middle of the long sides
    for (tables) |knots| {
        var values: [16]f64 = undefined;
        for (knots, values[0..knots.len]) |k, *v| v.* = 1 + @as(f64, @floatFromInt(k)) / 16384;
        const table: radial.Table = .{ .values = values[0..knots.len] };
        const d = radial.fit(table, short).?;
        try testing.expect((SensorImage.Lens{ .distortion = d }).valid());
        var i: f64 = 1;
        while (i <= 32) : (i += 1) {
            // Under a pixel and a half of a 24 MP picture's 3600.
            try testing.expect(fitError(table, short, i / 32, d) < 1.5 / 3600.0);
        }
        // Nowhere on the border is a point asked for from outside the recorded picture, and
        // somewhere the border is reached.
        const s = table.scale(short);
        var reached: f64 = 0;
        i = 0;
        while (i <= 32) : (i += 1) {
            const r = short + (1 - short) * i / 32;
            reached = @max(reached, s * table.at(s * r));
        }
        try testing.expectApproxEqAbs(1, reached, 1e-4);
    }
}

test "distortion: only when the camera used it, never from a broken table" {
    const gpa = testing.allocator;
    const good = [_]i16{ 11, 0, -20, -40, -60, -80, -100, -120, -140, -160, -180, -200 };
    const cases = [_]struct { setting: u16, table: []const i16, on: bool }{
        .{ .setting = 17, .table = &good, .on = true },
        .{ .setting = 1, .table = &good, .on = true },
        .{ .setting = 0, .table = &good, .on = false },
        .{ .setting = 255, .table = &good, .on = false },
        .{ .setting = 17, .table = good[0..8], .on = false },
        .{ .setting = 17, .table = &.{ 17, 0, 0, 0 }, .on = false },
        .{ .setting = 17, .table = &.{ -4, 0, 0, 0, 0 }, .on = false },
        .{ .setting = 17, .table = &.{ 4, 0, 0, 0, -32768 }, .on = false },
    };
    for (cases) |c| {
        const file = try full(gpa, .plain16, &.{
            .{ .tag = 0x7036, .value = .{ .shorts = &.{c.setting} } },
            .{ .tag = 0x7037, .value = .{ .sshorts = c.table } },
        }, &.{});
        defer gpa.free(file);
        var image = try loader.load(gpa, testing.io, .init(file), null);
        defer image.deinit(gpa);
        try testing.expectEqual(c.on, image.lens.any());
    }
}

fn expectRefused(file: []const u8, err: anyerror, reason: []const u8) !void {
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(err, loader.load(testing.allocator, testing.io, .init(file), &d));
    try testing.expectEqualStrings(reason, d.reason);
}

test "what is not read says so" {
    const gpa = testing.allocator;
    const px: [64]u16 = @splat(100);
    const cases = [_]struct { o: raw_testing.ArwOptions, reason: []const u8 }{
        .{ .o = .{ .compression = 32766 }, .reason = "sony's newer lossy raw not read yet" },
        .{ .o = .{ .samples = 3 }, .reason = "sony's reduced-size lossless raw not read yet (already demosaiced)" },
        .{ .o = .{ .compression = 5 }, .reason = "arw compression not read yet" },
    };
    for (cases) |c| {
        const file = try raw_testing.arwFile(gpa, &px, 8, c.o);
        defer gpa.free(file);
        try expectRefused(file, error.Unsupported, c.reason);
    }
    // A Sony picture without the private data is no ARW.
    const file = try raw_testing.arwFile(gpa, &px, 8, .{});
    defer gpa.free(file);
    const at = std.mem.lastIndexOf(u8, file, "\x34\xC6").?;
    file[at] = 0x35;
    try expectRefused(file, error.Unsupported, loader.not_read_yet);
}

test "corrupt columns: a sample out of its 12 bits, a stream that ends" {
    var out: [16]u16 = undefined;
    // Code 11, bit 0: one below zero.
    try testing.expectError(error.Corrupt, sony.decodeColumns(&.{ 0b1100_0000, 0, 0, 0 }, 2, 8, &out));
    // Differences of 0 (011), then nothing left.
    try testing.expectError(error.Corrupt, sony.decodeColumns(&.{ 0b0110_1101, 0b1011_0110 }, 2, 8, &out));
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
    var files: [5][]const u8 = undefined;
    var made: usize = 0;
    defer for (files[0..made]) |f| gpa.free(f);
    for (std.enums.values(raw_testing.ArwLayout)) |layout| {
        const px = if (layout == .blocks) try blocky(gpa, 32, 2, 9) else try wild(gpa, 16, if (layout == .columns) 12 else 16, 0xFFF, 9);
        defer gpa.free(px);
        files[made] = try raw_testing.arwFile(gpa, px, if (layout == .blocks) 32 else 16, .{
            .layout = layout,
            .private = &.{
                .{ .tag = 0x7310, .value = .{ .shorts = &.{ 512, 512, 512, 512 } } },
                .{ .tag = 0x74C3, .value = .{ .shorts = &.{ 2, 2, 14, 14 } } },
            },
            .extra = &.{
                .{ .tag = 0x7036, .value = .{ .shorts = &.{17} } },
                .{ .tag = 0x7037, .value = .{ .sshorts = &.{ 4, 0, -10, -20, -30 } } },
            },
        });
        made += 1;
        const f = files[made - 1];
        try testing.expect(f.len <= core.testing.max_fuzz_input);
        try core.testing.expectAllocationFailureSafe(loadAny, f);
        for (0..f.len) |cut| try loadAny(gpa, f[0..cut]);
    }
    try core.testing.fuzzParser(loadAny, &files);
}
