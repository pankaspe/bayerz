//! Tests of `load`: ORF and DNG files built by `testing`, values from the file, from the
//! camera database, and what is refused.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const Tiff = @import("../Tiff.zig");
const Metadata = @import("../Metadata.zig");
const SensorImage = @import("../SensorImage.zig");
const CameraDb = @import("../CameraDb.zig");
const olympus = @import("../olympus.zig");
const loader = @import("../load.zig");
const PagedFile = @import("../PagedFile.zig");
const raw_testing = @import("../testing.zig");
const om1 = raw_testing.om1;
const T = Tiff.tag;

fn load(gpa: Allocator, file: []const u8, diag: ?*Diagnostic) loader.Error!SensorImage {
    return loader.load(gpa, testing.io, .init(file), diag);
}

/// Where in `file` the value field of `ifd`'s entry `t` is.
fn fieldAt(file: []const u8, ifd: Tiff.Ifd, t: u16) usize {
    const e = ifd.find(t).?;
    return @intFromPtr(e.field.ptr) - @intFromPtr(file.ptr);
}

fn imageProcessing(file: []const u8) Tiff.Ifd {
    const m = Metadata.read(.init(file), null) catch unreachable;
    return m.olympus_note.?.sub(olympus.tag.main.image_processing).?;
}

test "an ORF's own default exposure wins over the model's" {
    const gpa = testing.allocator;
    const w = 64;
    const h = 48;
    const px = try raw_testing.sensorPattern(gpa, w, h, 7);
    defer gpa.free(px);
    const stream = try raw_testing.olympusCompress(gpa, px, w, h);
    defer gpa.free(stream);
    // The numbers of real bodies (E-M1 Mark II, OM-1, OM-5), then two that no body writes: the
    // database's OM-1.
    for ([_]struct { u16, f64 }{ .{ 206, 0.81 }, .{ 281, 0.37 }, .{ 290, 0.32 }, .{ 512, -0.5 }, .{ 0, 0.37 }, .{ 65535, 0.37 } }) |case| {
        const file = try raw_testing.orfWith(gpa, w, h, .{ .strips = &.{stream}, .crop = .{ 2, 2, w - 4, h - 4 }, .sensor_calibration = .{ 4095, case[0] } });
        defer gpa.free(file);
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqual(case[1], image.color.baseline_exposure);
    }
}

test "an OM-1 ORF: levels, areas, pattern and white balance from the file" {
    const gpa = testing.allocator;
    const w = 64;
    const h = 48;
    const px = try raw_testing.sensorPattern(gpa, w, h, 7);
    defer gpa.free(px);
    const file = try raw_testing.compressedOrf(gpa, px, w, h);
    defer gpa.free(file);

    var image = try load(gpa, file, null);
    defer image.deinit(gpa);
    try testing.expectEqualSlices(u16, px, image.pixels);
    try testing.expect(image.cfa.?.isBayer());
    try testing.expectEqualSlices(u8, &.{ 0, 1, 1, 2 }, image.cfa.?.colors[0..4]);
    // R, G, G, B by position, as the camera lists them by colour for RGGB.
    try testing.expectEqualSlices(f32, &.{ 255, 254, 254, 255 }, image.black.levels);
    // 12 bits, but the OM-1 clips from 4080 (the camera database).
    try testing.expectEqual(@as(f32, 4080), image.white[0]);
    // An ORF states no default exposure: the model's.
    try testing.expectEqual(0.37, image.color.baseline_exposure);
    try testing.expectEqual(core.Rect.sized(w, h), image.active_area);
    try testing.expectEqual(core.Rect{ .x = 2, .y = 2, .width = w - 4, .height = h - 4 }, image.crop);
    const n = image.color.as_shot_neutral.?;
    try testing.expectApproxEqRel(256.0 / 562.0, n[0], 1e-12);
    try testing.expectEqual(1, n[1]);
    try testing.expectApproxEqRel(256.0 / 472.0, n[2], 1e-12);
    const cloudy = image.color.whitePreset(.cloudy).?;
    try testing.expectApproxEqRel(256.0 / 602.0, cloudy[0], 1e-7);
    try testing.expectApproxEqRel(256.0 / 424.0, cloudy[2], 1e-7);
    try testing.expectEqual(null, image.color.whitePreset(.flash));
    const known = CameraDb.find(om1.make, om1.model).?.calibrations.len != 0;
    try testing.expectEqual(@as(SensorImage.Color.Source, if (known) .database else .none), image.color.source);
}

test "ORF: black levels follow the pattern's colours" {
    const gpa = testing.allocator;
    const px = try raw_testing.sensorPattern(gpa, 16, 8, 8);
    defer gpa.free(px);
    const file = try raw_testing.compressedOrf(gpa, px, 16, 8);
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    const cfa_at = fieldAt(file, m.exif.exif_ifd.?, 0xA302);
    const at: usize = std.mem.readInt(u32, file[cfa_at..][0..4], .little);
    // Levels R 255, Gr 254, Gb 254, B 255 made distinct: R 1, Gr 2, Gb 3, B 4.
    const black_at: usize = std.mem.readInt(u32, file[fieldAt(file, imageProcessing(file), olympus.tag.image_processing.black_level2)..][0..4], .little) +
        @as(usize, @intCast(m.olympus_note.?.base));
    for (0..4) |k| std.mem.writeInt(u16, file[black_at + 2 * k ..][0..2], @intCast(k + 1), .little);

    const cases = [_]struct { pattern: [4]u8, want: [4]f32 }{
        .{ .pattern = .{ 0, 1, 1, 2 }, .want = .{ 1, 2, 3, 4 } }, // RGGB
        .{ .pattern = .{ 2, 1, 1, 0 }, .want = .{ 4, 3, 2, 1 } }, // BGGR
        .{ .pattern = .{ 1, 0, 2, 1 }, .want = .{ 2, 1, 4, 3 } }, // GRBG
        .{ .pattern = .{ 1, 2, 0, 1 }, .want = .{ 3, 4, 1, 2 } }, // GBRG
    };
    for (cases) |c| {
        @memcpy(file[at + 4 ..][0..4], &c.pattern);
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqualSlices(f32, &c.want, image.black.levels);
    }
}

test "ORF: a 14-bit body: black levels at 14-bit scale, the database's 12-bit white not used" {
    const gpa = testing.allocator;
    const w = 16;
    const h = 8;
    const px = try raw_testing.sensorPattern(gpa, w, h, 14);
    defer gpa.free(px);
    for (px) |*p| p.* = p.* * 4 + 1100;
    const stream = try raw_testing.olympusCompress(gpa, px, w, h);
    defer gpa.free(stream);
    for ([_]?[4]u16{ .{ 1019, 1018, 1017, 1016 }, null }) |fine| {
        const file = try raw_testing.orfWith(gpa, w, h, .{ .strips = &.{stream}, .valid_bits = 14, .black_levels_14bit = fine });
        defer gpa.free(file);
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqualSlices(u16, px, image.pixels);
        // The OM-1's database white (4080) is at 12-bit scale.
        try testing.expectEqual(@as(f32, 16383), image.white[0]);
        const want: [4]f32 = if (fine) |v| .{ @floatFromInt(v[0]), @floatFromInt(v[1]), @floatFromInt(v[2]), @floatFromInt(v[3]) } else .{ 1020, 1016, 1016, 1020 };
        try testing.expectEqualSlices(f32, &want, image.black.levels);
    }
}

test "ORF: what is refused, and why" {
    const gpa = testing.allocator;
    const px = try raw_testing.sensorPattern(gpa, 4, 4, 9);
    defer gpa.free(px);
    const file = try raw_testing.compressedOrf(gpa, px, 4, 4);
    defer gpa.free(file);
    var d: Diagnostic = .{ .reason = "" };

    // Too small for the OM-1's image area: the whole sensor instead.
    {
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqual(core.Rect.sized(4, 4), image.crop);
    }
    // Fewer valid bits: a lower white, and black levels at or over it are refused.
    const bits_at = fieldAt(file, imageProcessing(file), olympus.tag.image_processing.valid_bits);
    std.mem.writeInt(u16, file[bits_at..][0..2], 9, .little);
    {
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqual(@as(f32, 511), image.white[3]);
    }
    std.mem.writeInt(u16, file[bits_at..][0..2], 8, .little);
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    try testing.expectError(error.InvalidData, load(failing.allocator(), file, &d));
    try testing.expectEqualStrings("orf black level not below white", d.reason);
    try testing.expect(!failing.has_induced_failure); // refused before allocating
    std.mem.writeInt(u16, file[bits_at..][0..2], 0, .little); // nonsense: 12
    {
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqual(@as(f32, 4080), image.white[0]);
    }

    // A pattern that is not Bayer, then none.
    const m = try Metadata.read(.init(file), null);
    const cfa_field = fieldAt(file, m.exif.exif_ifd.?, 0xA302);
    const cfa_at: usize = std.mem.readInt(u32, file[cfa_field..][0..4], .little);
    file[cfa_at + 4] = 1;
    try testing.expectError(error.Unsupported, load(gpa, file, &d));
    try testing.expectEqualStrings("orf colour filter pattern not bayer", d.reason);
    file[cfa_at] = 9; // sizes that do not add up
    try testing.expectError(error.Unsupported, load(gpa, file, &d));
    try testing.expectEqualStrings("orf without a colour filter pattern", d.reason);
}

test "ORF: no maker note, not a RAW file" {
    const gpa = testing.allocator;
    var d: Diagnostic = .{ .reason = "" };
    var b: raw_testing.TiffBuilder = try .initMagic(gpa, .little, "IIRO");
    defer b.deinit();
    b.setFirstIfd(try b.ifd(&.{.{ .tag = T.image_width, .value = .{ .longs = &.{8} } }}));
    const bare = try b.finish();
    defer gpa.free(bare);
    try testing.expectError(error.Unsupported, load(gpa, bare, &d));
    try testing.expectEqualStrings("orf without an olympus maker note", d.reason);

    var p: raw_testing.TiffBuilder = try .init(gpa, .big, false);
    defer p.deinit();
    p.setFirstIfd(try p.ifd(&.{.{ .tag = T.image_width, .value = .{ .longs = &.{8} } }}));
    const plain = try p.finish();
    defer gpa.free(plain);
    try testing.expectError(error.Unsupported, load(gpa, plain, &d));
    try testing.expectEqualStrings("format not read yet (ORF, RW2, ARW, CR2, CR3, NEF, PEF, SRW, RAF and DNG are)", d.reason);
    try testing.expectError(error.Unsupported, load(gpa, "not a raw file", null));
}

const cm1 = [9][2]i32{ .{ 9488, 10000 }, .{ -3984, 10000 }, .{ -714, 10000 }, .{ -2887, 10000 }, .{ 10945, 10000 }, .{ 2229, 10000 }, .{ -137, 10000 }, .{ 960, 10000 }, .{ 5786, 10000 } };
const cm2 = [9][2]i32{ .{ 1, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 2, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 3, 1 } };
const fm1 = [9][2]i32{ .{ 7, 10 }, .{ 2, 10 }, .{ 1, 10 }, .{ 3, 10 }, .{ 6, 10 }, .{ 1, 10 }, .{ 0, 1 }, .{ 1, 10 }, .{ 7, 10 } };

fn values(gpa: Allocator, w: u32, h: u32) ![]u16 {
    const v = try gpa.alloc(u16, @as(usize, w) * h);
    for (v, 0..) |*x, k| x.* = @intCast(1000 + k % 3000);
    return v;
}

fn colourDng(gpa: Allocator, ifd0: []const raw_testing.TiffBuilder.Field) ![]u8 {
    const v = try values(gpa, 12, 10);
    defer gpa.free(v);
    return raw_testing.dngFile(gpa, v, .{ .width = 12, .height = 10, .bits = 14, .ifd0_extra = ifd0, .extra = &.{
        .{ .tag = T.black_level_repeat_dim, .value = .{ .shorts = &.{ 2, 2 } } },
        .{ .tag = T.black_level, .value = .{ .shorts = &.{ 510, 512, 511, 513 } } },
        .{ .tag = T.black_level_delta_h, .value = .{ .srationals = &.{ .{ 1, 2 }, .{ -1, 2 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 } } } },
        .{ .tag = T.white_level, .value = .{ .shorts = &.{15000} } },
        .{ .tag = T.active_area, .value = .{ .longs = &.{ 1, 2, 9, 10 } } },
        .{ .tag = T.default_crop_origin, .value = .{ .rationals = &.{ .{ 3, 2 }, .{ 1, 1 } } } },
        .{ .tag = T.default_crop_size, .value = .{ .rationals = &.{ .{ 13, 2 }, .{ 6, 1 } } } },
    } });
}

test "DNG: levels, areas and colour from the file" {
    const gpa = testing.allocator;
    const file = try colourDng(gpa, &.{
        .{ .tag = T.model, .value = .{ .ascii = "Test\x00" } },
        .{ .tag = T.color_matrix1, .value = .{ .srationals = &cm1 } },
        .{ .tag = T.color_matrix2, .value = .{ .srationals = &cm2 } },
        .{ .tag = T.analog_balance, .value = .{ .rationals = &.{ .{ 1, 1 }, .{ 1, 1 }, .{ 11, 10 } } } },
        .{ .tag = T.as_shot_neutral, .value = .{ .rationals = &.{ .{ 4, 10 }, .{ 1, 1 }, .{ 6, 10 } } } },
        .{ .tag = T.baseline_exposure, .value = .{ .srationals = &.{.{ -1, 2 }} } },
        .{ .tag = T.calibration_illuminant1, .value = .{ .shorts = &.{17} } },
        .{ .tag = T.calibration_illuminant2, .value = .{ .shorts = &.{21} } },
        .{ .tag = T.forward_matrix1, .value = .{ .srationals = &fm1 } },
        .{ .tag = T.baseline_exposure_offset, .value = .{ .srationals = &.{.{ 1, 4 }} } },
    });
    defer gpa.free(file);
    var image = try load(gpa, file, null);
    defer image.deinit(gpa);

    // RGGB from the active area's corner, one row down.
    try testing.expectEqualSlices(u8, &.{ 1, 2, 0, 1 }, image.cfa.?.colors[0..4]);
    try testing.expectEqual(2, image.black.rows);
    try testing.expectEqualSlices(f32, &.{ 510, 512, 511, 513 }, image.black.levels);
    try testing.expectEqual(8, image.black.delta_h.len);
    try testing.expectEqual(@as(f32, 510.5), image.black.at(0, 0, 0, 1));
    try testing.expectEqual(@as(f32, 511.5), image.black.at(1, 0, 0, 1));
    try testing.expectEqual(@as(f32, 15000), image.white[0]);
    try testing.expectEqual(core.Rect{ .x = 2, .y = 1, .width = 8, .height = 8 }, image.active_area);
    // Origin 1.5 → 2, size 6.5 → 7: clipped to the 6 columns left in the active area.
    try testing.expectEqual(core.Rect{ .x = 4, .y = 2, .width = 6, .height = 6 }, image.crop);

    const c = image.color;
    try testing.expectEqual(.file, c.source);
    const a = c.calibrations[0].?;
    try testing.expectEqual(.standard_a, a.illuminant);
    try testing.expectEqual(0.9488, a.color_matrix[0]);
    try testing.expectEqual(-0.0714, a.color_matrix[2]);
    try testing.expectEqual(0.7, a.forward_matrix.?[0]);
    try testing.expectEqual(null, a.camera_calibration);
    const d65 = c.calibrations[1].?;
    try testing.expectEqual(.d65, d65.illuminant);
    try testing.expectEqual(3, d65.color_matrix[8]);
    try testing.expectEqual(null, d65.forward_matrix);
    try testing.expectEqual([3]f64{ 1, 1, 1.1 }, c.analog_balance);
    try testing.expectEqual([3]f64{ 0.4, 1, 0.6 }, c.as_shot_neutral.?);
    try testing.expectEqual(null, c.as_shot_white_xy);
    try testing.expectEqual(-0.25, c.baseline_exposure);
}

test "DNG: a monochrome sensor is grey, its default exposure kept; linear raw keeps the file's colours" {
    const gpa = testing.allocator;
    const v = try values(gpa, 12, 10);
    defer gpa.free(v);
    const ifd0 = [_]raw_testing.TiffBuilder.Field{
        .{ .tag = T.color_matrix1, .value = .{ .srationals = &cm1 } },
        .{ .tag = T.as_shot_neutral, .value = .{ .rationals = &.{ .{ 4, 10 }, .{ 1, 1 }, .{ 6, 10 } } } },
        .{ .tag = T.baseline_exposure, .value = .{ .srationals = &.{.{ -1, 2 }} } },
    };
    const grey = try raw_testing.dngFile(gpa, v, .{ .width = 12, .height = 10, .bits = 14, .grey = true, .ifd0_extra = &ifd0 });
    defer gpa.free(grey);
    var image = try load(gpa, grey, null);
    defer image.deinit(gpa);
    try testing.expect(image.isGrey());
    try testing.expectEqualSlices(u16, v, image.pixels);
    try testing.expectEqual([3]f64{ 1, 1, 1 }, image.color.as_shot_neutral.?);
    try testing.expectEqual(-0.5, image.color.baseline_exposure);

    const three = try raw_testing.dngFile(gpa, v, .{ .width = 4, .height = 10, .bits = 14, .samples = 3, .ifd0_extra = &ifd0 });
    defer gpa.free(three);
    var linear = try load(gpa, three, null);
    defer linear.deinit(gpa);
    try testing.expect(!linear.isGrey() and linear.cfa == null);
    try testing.expectEqual(3, linear.channels);
    try testing.expectEqual([3]f64{ 0.4, 1, 0.6 }, linear.color.as_shot_neutral.?);
}

test "DNG: the file's default exposure, even for a camera the database knows" {
    const gpa = testing.allocator;
    const camera = [_]raw_testing.TiffBuilder.Field{
        .{ .tag = T.make, .value = .{ .ascii = om1.make ++ "\x00" } },
        .{ .tag = T.model, .value = .{ .ascii = om1.model ++ "\x00" } },
        .{ .tag = T.color_matrix1, .value = .{ .srationals = &cm1 } },
    };
    for ([_]struct { stated: bool, want: f64 }{ .{ .stated = false, .want = 0 }, .{ .stated = true, .want = 1.5 } }) |case| {
        const file = try colourDng(gpa, if (case.stated) &(camera ++ [_]raw_testing.TiffBuilder.Field{
            .{ .tag = T.baseline_exposure, .value = .{ .srationals = &.{.{ 3, 2 }} } },
        }) else &camera);
        defer gpa.free(file);
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        // A DNG without the tag means 0, by the specification.
        try testing.expectEqual(case.want, image.color.baseline_exposure);
    }
}

test "DNG: samples that pile up just under the white stated are clipped there" {
    const gpa = testing.allocator;
    const side = 64;
    var prng: std.Random.DefaultPrng = .init(11);
    const rng = prng.random();
    // Light up to the white, spread evenly; then as a case says.
    const Case = struct { pile: u16 = 0, sites: usize = 0, over: usize = 0, step: u16 = 1, want: f32 = 15000 };
    for ([_]Case{
        .{}, // no pile
        .{ .pile = 14990, .sites = 800, .want = 14990 },
        .{ .pile = 14990, .sites = 60 }, // a few sites say nothing
        .{ .pile = 14990, .sites = 800, .over = 300 }, // light above it: not where it clips
        .{ .pile = 12000, .sites = 800 }, // too far down
        .{ .pile = 15000, .sites = 800 }, // the white itself
        .{ .pile = 14848, .sites = 800, .step = 128, .want = 14848 }, // an 8-bit file's steps
    }) |c| {
        const px = try gpa.alloc(u16, side * side);
        defer gpa.free(px);
        for (px, 0..) |*v, k| v.* = if (k < c.sites) c.pile else if (k < c.sites + c.over) 14995 else rng.uintLessThan(u16, 14900) / c.step * c.step;
        for (px[c.sites + c.over ..]) |*v| if (c.pile != 0 and v.* > c.pile) {
            v.* = 0;
        };
        const file = try raw_testing.dngFile(gpa, px, .{ .width = side, .height = side, .bits = 14, .extra = &.{
            .{ .tag = T.white_level, .value = .{ .shorts = &.{15000} } },
        } });
        defer gpa.free(file);
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqual(c.want, image.white[0]);
        try testing.expectEqualSlices(u16, px, image.pixels);
    }
}

test "DNG: a white of a few levels only has nothing under it to look at" {
    const gpa = testing.allocator;
    const px: [32 * 32]u16 = @splat(1);
    for ([_]u16{ 1, 2, 9, 10, 11, 20 }) |white| {
        const file = try raw_testing.dngFile(gpa, &px, .{ .width = 32, .height = 32, .bits = 14, .extra = &.{
            .{ .tag = T.white_level, .value = .{ .shorts = &.{white} } },
        } });
        defer gpa.free(file);
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqual(@as(f32, @floatFromInt(white)), image.white[0]);
    }
}

test "DNG: implausible colour values are dropped" {
    const gpa = testing.allocator;
    var singular = cm2;
    singular[8] = .{ 0, 1 };
    const file = try colourDng(gpa, &.{
        .{ .tag = T.color_matrix1, .value = .{ .srationals = &singular } },
        .{ .tag = T.color_matrix2, .value = .{ .srationals = cm2[0..8] } }, // 8 values
        .{ .tag = T.analog_balance, .value = .{ .rationals = &.{ .{ 1, 1 }, .{ 0, 1 }, .{ 1, 1 } } } },
        .{ .tag = T.as_shot_neutral, .value = .{ .rationals = &.{ .{ 4, 10 }, .{ 1, 1 } } } },
        .{ .tag = T.as_shot_white_xy, .value = .{ .rationals = &.{ .{ 3127, 10000 }, .{ 3290, 10000 } } } },
        .{ .tag = T.baseline_exposure, .value = .{ .srationals = &.{.{ 100, 1 }} } },
    });
    defer gpa.free(file);
    var image = try load(gpa, file, null);
    defer image.deinit(gpa);
    const c = image.color;
    try testing.expectEqual(.none, c.source);
    try testing.expectEqual(null, c.calibrations[0]);
    try testing.expectEqual([3]f64{ 1, 1, 1 }, c.analog_balance);
    try testing.expectEqual(null, c.as_shot_neutral);
    try testing.expectEqual([2]f64{ 0.3127, 0.329 }, c.as_shot_white_xy.?);
    try testing.expectEqual(0, c.baseline_exposure);
}

test "DNG: a black level at or over white is refused before allocating" {
    const gpa = testing.allocator;
    const v = try values(gpa, 4, 4);
    defer gpa.free(v);
    const file = try raw_testing.dngFile(gpa, v, .{ .width = 4, .height = 4, .bits = 12, .extra = &.{
        .{ .tag = T.black_level, .value = .{ .shorts = &.{4095} } },
    } });
    defer gpa.free(file);
    var d: Diagnostic = .{ .reason = "" };
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    try testing.expectError(error.InvalidData, load(failing.allocator(), file, &d));
    try testing.expectEqualStrings("dng black level not below white", d.reason);
    try testing.expect(!failing.has_induced_failure);
}

test "camera database: fills calibrations only when the file has none" {
    const cal: SensorImage.Calibration = .{ .illuminant = .d65, .color_matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 } };
    const camera: CameraDb.Camera = .{ .make = "M", .model = "X", .source = "test", .calibrations = &.{cal} };
    var c: SensorImage.Color = .{};
    loader.fillFrom(&c, &camera);
    try testing.expectEqual(.database, c.source);
    try testing.expectEqual(cal, c.calibrations[0].?);
    try testing.expectEqual(null, c.calibrations[1]);

    var from_file: SensorImage.Color = .{ .source = .file };
    from_file.calibrations[0] = .{ .illuminant = .standard_a, .color_matrix = cal.color_matrix };
    loader.fillFrom(&from_file, &camera);
    try testing.expectEqual(.file, from_file.source);
    try testing.expectEqual(.standard_a, from_file.calibrations[0].?.illuminant);

    var none: SensorImage.Color = .{};
    loader.fillFrom(&none, &.{ .make = "M", .model = "Y", .source = "test" });
    try testing.expectEqual(.none, none.source);
}

fn loadAny(gpa: Allocator, bytes: []const u8) !void {
    var image = loader.load(gpa, core.testing.fuzz_io, .init(bytes), null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    image.deinit(gpa);
}

fn smallFiles(gpa: Allocator) ![2][]u8 {
    const px = try raw_testing.sensorPattern(gpa, 8, 6, 10);
    defer gpa.free(px);
    const orf_file = try raw_testing.compressedOrf(gpa, px, 8, 6);
    errdefer gpa.free(orf_file);
    const dng_file = try colourDng(gpa, &.{.{ .tag = T.color_matrix1, .value = .{ .srationals = &cm1 } }});
    return .{ orf_file, dng_file };
}

test "allocation failure" {
    const gpa = testing.allocator;
    const files = try smallFiles(gpa);
    defer for (files) |f| gpa.free(f);
    for (files) |f| try core.testing.expectAllocationFailureSafe(loadAny, f);
}

test "a file cut anywhere: refused or read, never further" {
    const gpa = testing.allocator;
    const files = try smallFiles(gpa);
    defer for (files) |f| gpa.free(f);
    for (files) |f| for (0..f.len) |cut| try loadAny(gpa, f[0..cut]);
}

test "fuzz: load" {
    const gpa = testing.allocator;
    const files = try smallFiles(gpa);
    defer for (files) |f| gpa.free(f);
    try core.testing.fuzzParserUpTo(4096, loadAny, &.{ files[0], files[1] });
}

test "DNG: the CFA pattern and the black levels start at the active area's corner" {
    const gpa = testing.allocator;
    const v = try values(gpa, 6, 6);
    defer gpa.free(v);
    // An active area at an odd origin (1, 1).
    const file = try raw_testing.dngFile(gpa, v, .{ .width = 6, .height = 6, .bits = 14, .extra = &.{
        .{ .tag = T.active_area, .value = .{ .longs = &.{ 1, 1, 5, 5 } } },
        .{ .tag = T.black_level_repeat_dim, .value = .{ .shorts = &.{ 2, 2 } } },
        .{ .tag = T.black_level, .value = .{ .shorts = &.{ 10, 20, 30, 40 } } },
    } });
    defer gpa.free(file);
    var image = try load(gpa, file, null);
    defer image.deinit(gpa);
    // Stored RGGB, as Adobe's converter does for the Pentax 645D (active area from row 29): red at
    // the active area's corner, so blue at the sensor's.
    try testing.expectEqual(@as(u8, 2), image.cfa.?.at(0, 0));
    try testing.expectEqual(@as(u8, 0), image.cfa.?.at(image.active_area.x, image.active_area.y));
    // Black levels count from the active area's corner.
    try testing.expectEqual(@as(f32, 10), image.black.at(0, 0, 0, 1));
}

test "loadInto: the samples come from their own allocator, everything else from gpa" {
    const gpa = testing.allocator;
    const w = 32;
    const h = 24;
    const px = try raw_testing.sensorPattern(gpa, w, h, 4);
    defer gpa.free(px);
    const orf = try raw_testing.compressedOrf(gpa, px, w, h);
    defer gpa.free(orf);
    const dng = try colourDng(gpa, &.{});
    defer gpa.free(dng);

    for ([_][]const u8{ orf, dng }) |file| {
        var buf: [w * h * 2 + 64]u8 align(16) = undefined;
        var fixed: std.heap.FixedBufferAllocator = .init(&buf);
        var image = try loader.loadInto(gpa, fixed.allocator(), testing.io, .init(file), null);
        defer image.deinitTables(gpa);
        const start = @intFromPtr(&buf);
        try testing.expect(@intFromPtr(image.pixels.ptr) >= start and @intFromPtr(image.pixels.ptr) < start + buf.len);
    }
}

test "DNG: the orientation of the file, upright when absent or not 1 to 8" {
    const gpa = testing.allocator;
    const cases = [_]struct { tag_value: ?u16, want: core.Orientation }{
        .{ .tag_value = null, .want = .normal },
        .{ .tag_value = 1, .want = .normal },
        .{ .tag_value = 6, .want = .rotate_90_cw },
        .{ .tag_value = 8, .want = .rotate_270_cw },
        .{ .tag_value = 0, .want = .normal },
        .{ .tag_value = 9, .want = .normal },
    };
    for (cases) |c| {
        const file = try colourDng(gpa, if (c.tag_value) |v| &.{.{ .tag = T.orientation, .value = .{ .shorts = &.{v} } }} else &.{});
        defer gpa.free(file);
        var image = try load(gpa, file, null);
        defer image.deinit(gpa);
        try testing.expectEqual(c.want, image.orientation);
    }
}

test "a file that got shorter while it was read: an error, whatever the format" {
    const gpa = testing.allocator;
    const px = try gpa.alloc(u16, 512 * 512);
    defer gpa.free(px);
    @memset(px, 300);
    const files = [_][]const u8{
        try raw_testing.orfWith(gpa, 512, 512, .{ .strips = &.{std.mem.sliceAsBytes(px)} }),
        try raw_testing.rafFile(gpa, px, 512, .{ .packing = null }),
    };
    defer for (files) |f| gpa.free(f);
    for (files) |f| {
        var tmp = testing.tmpDir(.{});
        defer tmp.cleanup();
        try tmp.dir.writeFile(testing.io, .{ .sub_path = "a", .data = f });
        const handle = try tmp.dir.openFile(testing.io, "a", .{ .mode = .read_write });
        defer handle.close(testing.io);
        var paged: PagedFile = try .init(gpa, testing.io, handle);
        defer paged.deinit(gpa);
        const m = try Metadata.read(paged.source(), null);
        // The fields may be after the samples: only those are missing.
        try paged.load(f.len - 1000, 1000);
        try handle.setLength(testing.io, 1);
        try testing.expectError(error.InvalidData, loader.fromMetadata(gpa, testing.io, m, null));
        try testing.expect(paged.read_failed);
    }
}

test "a finished picture is said to be one, not a RAW with a damaged header" {
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.Unsupported, load(testing.allocator, @embedFile("jpeg/rgb.jpg"), &d));
    try testing.expectEqualStrings("a finished JPEG, not a RAW file", d.reason);
    try testing.expectError(error.Unsupported, load(testing.allocator, @embedFile("png/grey2.png"), &d));
    try testing.expectEqualStrings("a finished PNG, not a RAW file", d.reason);
    try testing.expectError(error.Unsupported, load(testing.allocator, @embedFile("webp/simple.webp"), &d));
    try testing.expectEqualStrings("a finished WebP, not a RAW file", d.reason);
}
