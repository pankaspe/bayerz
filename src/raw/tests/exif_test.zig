//! Tests of `Exif` and `Metadata`.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const Tiff = @import("../Tiff.zig");
const Exif = @import("../Exif.zig");
const Metadata = @import("../Metadata.zig");
const raw_testing = @import("../testing.zig");
const Builder = raw_testing.TiffBuilder;
const om1 = raw_testing.om1;

test "an OM-1 file: camera, shooting data, maker note" {
    const file = try raw_testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(file);
    const m = try Metadata.read(.init(file), null);
    try testing.expectEqual(.orf, m.tiff.kind);
    const e = m.exif;
    try testing.expectEqualStrings(om1.make, e.make.?);
    try testing.expectEqualStrings(om1.model, e.model.?);
    try testing.expectEqualStrings(om1.software, e.software.?);
    try testing.expectEqual(8, e.orientation.?);
    try testing.expectEqualStrings(om1.date_time_original, e.date_time_original.?);
    try testing.expectEqualStrings(om1.offset_time_original, e.offset_time_original.?);
    try testing.expectEqual(Tiff.Fraction{ .numerator = 1, .denominator = 2000 }, e.exposure_time.?);
    try testing.expectEqual(5.6, e.f_number.?.value());
    try testing.expectEqual(200, e.iso.?);
    try testing.expectEqual(Tiff.Fraction{ .numerator = 7, .denominator = 10 }, e.exposure_bias.?);
    try testing.expectEqual(25.0, e.focal_length.?.value());
    try testing.expectEqual(3, e.exposure_program.?);
    try testing.expectEqual(3, e.metering_mode.?);
    try testing.expectEqual(16, e.flash.?);
    try testing.expectEqual(1, e.white_balance.?);
    try testing.expectEqual(0xFFFF, e.color_space.?);
    try testing.expectEqualStrings(om1.lens_model, e.lens_model.?);
    try testing.expectEqual(null, e.artist);
    try testing.expectEqual(null, e.focal_length_35mm);
    try testing.expect(e.maker_note.?.src.startsWith("OM SYSTEM"));
    try testing.expect(m.olympus_note != null);
    try testing.expectEqual(null, m.maker_note_problem);
}

test "texts: up to the first NUL, trailing spaces dropped, empty is absent" {
    var b: Builder = try .init(testing.allocator, .big, false);
    defer b.deinit();
    const at = try b.ifd(&.{
        .{ .tag = Tiff.tag.make, .value = .{ .ascii = "Maker  \x00junk" } },
        .{ .tag = Tiff.tag.model, .value = .{ .ascii = "   \x00" } },
        .{ .tag = Tiff.tag.software, .value = .{ .ascii = "no terminator" } },
        .{ .tag = Tiff.tag.artist, .value = .{ .shorts = &.{65} } }, // not text
        .{ .tag = Tiff.tag.copyright, .value = .{ .ascii = &(@as([Exif.max_text + 1]u8, @splat('x'))) } },
    });
    b.setFirstIfd(at);
    const file = try b.finish();
    defer testing.allocator.free(file);
    const t = try Tiff.open(.init(file), .{}, null);
    const e = Exif.read(t, try t.ifd(at, null));
    try testing.expectEqualStrings("Maker", e.make.?);
    try testing.expectEqual(null, e.model);
    try testing.expectEqualStrings("no terminator", e.software.?);
    try testing.expectEqual(null, e.artist);
    try testing.expectEqual(null, e.copyright); // longer than max_text
    try testing.expectEqual(null, e.exif_ifd);
}

test "a broken EXIF pointer loses only the EXIF fields; odd value types" {
    var b: Builder = try .init(testing.allocator, .little, false);
    defer b.deinit();
    const exif = try b.ifd(&.{
        .{ .tag = Exif.tag.iso, .value = .{ .longs = &.{70000} } },
        .{ .tag = Exif.tag.exposure_time, .value = .{ .shorts = &.{2} } }, // integer: 2/1
        .{ .tag = Exif.tag.f_number, .value = .{ .ascii = "f/2\x00" } }, // not a number
        .{ .tag = Exif.tag.exposure_bias, .value = .{ .srationals = &.{.{ -1, 0 }} } }, // kept as stored
        .{ .tag = Exif.tag.flash, .value = .{ .longs = &.{70000} } }, // over u16: dropped
        .{ .tag = Exif.tag.maker_note, .value = .{ .undef = "tiny" } }, // inline: not a maker note
    });
    const ifd0 = try b.ifd(&.{
        .{ .tag = Tiff.tag.model, .value = .{ .ascii = "M\x00" } },
        .{ .tag = Tiff.tag.exif_ifd, .value = .{ .longs = &.{@intCast(exif)} } },
    });
    b.setFirstIfd(ifd0);
    const file = try b.finish();
    defer testing.allocator.free(file);

    const m = try Metadata.read(.init(file), null);
    try testing.expectEqual(70000, m.exif.iso.?);
    try testing.expectEqual(Tiff.Fraction{ .numerator = 2, .denominator = 1 }, m.exif.exposure_time.?);
    try testing.expectEqual(null, m.exif.f_number);
    try testing.expectEqual(Tiff.Fraction{ .numerator = -1, .denominator = 0 }, m.exif.exposure_bias.?);
    try testing.expectEqual(0, m.exif.exposure_bias.?.value());
    try testing.expectEqual(null, m.exif.flash);
    try testing.expectEqual(null, m.exif.maker_note);
    try testing.expectEqual(null, m.olympus_note);

    // The EXIF pointer into the void.
    const t = try Tiff.open(.init(file), .{}, null);
    const e = (try t.ifd(ifd0, null)).find(Tiff.tag.exif_ifd).?;
    const field: usize = @intCast(@intFromPtr(e.field.ptr) - @intFromPtr(file.ptr));
    std.mem.writeInt(u32, file[field..][0..4], 0xFFFF_0000, .little);
    const broken = try Metadata.read(.init(file), null);
    try testing.expectEqualStrings("M", broken.exif.model.?);
    try testing.expectEqual(null, broken.exif.exif_ifd);
    try testing.expectEqual(null, broken.exif.iso);
}

test "not a container, or a damaged first IFD" {
    var d: core.Diagnostic = .{ .reason = "" };
    try testing.expectError(error.NotTiff, Metadata.read(.init("FUJIFILMCCD-RAW 0201"), &d));
    try testing.expectError(error.InvalidIfd, Metadata.read(.init("IIRO\x08\x00\x00\x00\x00\x00"), &d));
    try testing.expectEqualStrings("ifd has no entries", d.reason);
}

test "tag names come from the tag namespaces" {
    try testing.expectEqualStrings("lens_model", Tiff.tagName(Exif.tag, 0xA434).?);
    try testing.expectEqualStrings("exif_ifd", Tiff.tagName(Tiff.tag, 0x8769).?);
    try testing.expectEqual(null, Tiff.tagName(Exif.tag, 0x1234));
}

test "CFA pattern: sizes in either byte order, then one colour per site" {
    const rggb = Exif.parseCfa("\x02\x00\x02\x00\x00\x01\x01\x02", .little).?;
    try testing.expectEqual(2, rggb.width);
    try testing.expectEqualSlices(u8, &.{ 0, 1, 1, 2 }, rggb.colors[0..4]);
    // Big-endian sizes in a little-endian file, as some cameras write them.
    const swapped = Exif.parseCfa("\x00\x02\x00\x02\x01\x02\x00\x01", .little).?;
    try testing.expectEqualSlices(u8, &.{ 1, 2, 0, 1 }, swapped.colors[0..4]);
    const wide = Exif.parseCfa("\x00\x03\x00\x01\x00\x01\x02", .big).?;
    try testing.expectEqual(3, wide.width);
    try testing.expectEqual(1, wide.height);
    try testing.expectEqual(null, Exif.parseCfa("\x02\x00\x02\x00\x00\x01\x01", .little)); // short
    try testing.expectEqual(null, Exif.parseCfa("\x02\x00\x02\x00\x00\x01\x01\x07", .little)); // colour 7
    try testing.expectEqual(null, Exif.parseCfa("\x00\x00\x02\x00\x00\x01", .little)); // no columns
    const nine: [4 + 81]u8 = .{ 9, 0, 9, 0 } ++ @as([81]u8, @splat(0));
    try testing.expectEqual(null, Exif.parseCfa(&nine, .little)); // too many sites
    try testing.expectEqual(null, Exif.parseCfa("", .little));
}

test "an OM-1 file's CFA pattern" {
    const file = try raw_testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(file);
    const m = try Metadata.read(.init(file), null);
    try testing.expectEqualSlices(u8, &.{ 0, 1, 1, 2 }, m.exif.cfa_pattern.?.colors[0..4]);
}

test "GPS: position, altitude, time; broken coordinates drop the whole" {
    const gpa = testing.allocator;
    const cases = [_]struct { lat: Builder.Value, lat_ref: []const u8, has: bool }{
        .{ .lat = .{ .rationals = &.{ .{ 41, 1 }, .{ 11, 1 }, .{ 2262, 100 } } }, .lat_ref = "N\x00", .has = true },
        .{ .lat = .{ .rationals = &.{ .{ 41, 1 }, .{ 11, 0 }, .{ 2262, 100 } } }, .lat_ref = "N\x00", .has = false },
        .{ .lat = .{ .rationals = &.{ .{ 41, 1 }, .{ 11, 1 } } }, .lat_ref = "N\x00", .has = false },
        .{ .lat = .{ .rationals = &.{ .{ 41, 1 }, .{ 11, 1 }, .{ 2262, 100 } } }, .lat_ref = "X\x00", .has = false },
    };
    for (cases) |c| {
        var b: Builder = try .init(gpa, .big, false);
        defer b.deinit();
        const gps = try b.ifd(&.{
            .{ .tag = Exif.gps_tag.version_id, .value = .{ .bytes = &.{ 2, 3, 0, 0 } } },
            .{ .tag = Exif.gps_tag.latitude_ref, .value = .{ .ascii = c.lat_ref } },
            .{ .tag = Exif.gps_tag.latitude, .value = c.lat },
            .{ .tag = Exif.gps_tag.longitude_ref, .value = .{ .ascii = "w\x00" } },
            .{ .tag = Exif.gps_tag.longitude, .value = .{ .rationals = &.{ .{ 2, 1 }, .{ 30, 1 }, .{ 0, 1 } } } },
            .{ .tag = Exif.gps_tag.altitude_ref, .value = .{ .bytes = &.{1} } },
            .{ .tag = Exif.gps_tag.altitude, .value = .{ .rationals = &.{.{ 125, 10 }} } },
            .{ .tag = Exif.gps_tag.time_stamp, .value = .{ .rationals = &.{ .{ 9, 1 }, .{ 5, 1 }, .{ 30, 1 } } } },
            .{ .tag = Exif.gps_tag.date_stamp, .value = .{ .ascii = "2024:06:01\x00" } },
        });
        const at = try b.ifd(&.{.{ .tag = Tiff.tag.gps_ifd, .value = .{ .longs = &.{@intCast(gps)} } }});
        b.setFirstIfd(at);
        const file = try b.finish();
        defer gpa.free(file);
        const t = try Tiff.open(.init(file), .{}, null);
        const e = Exif.read(t, try t.ifd(at, null));
        if (!c.has) {
            try testing.expectEqual(null, e.gps);
            continue;
        }
        const g = e.gps.?;
        try testing.expectEqual('N', g.latitude_ref);
        try testing.expectEqual('W', g.longitude_ref);
        try testing.expectApproxEqAbs(41.18962, Exif.Gps.degrees(g.latitude, g.latitude_ref), 1e-5);
        try testing.expectEqual(-2.5, Exif.Gps.degrees(g.longitude, g.longitude_ref));
        try testing.expectEqual(Tiff.Fraction{ .numerator = 125, .denominator = 10 }, g.altitude.?);
        try testing.expect(g.below_sea_level);
        try testing.expectEqual(30, g.time.?[2].numerator);
        try testing.expectEqualStrings("2024:06:01", g.date.?);
    }
}

test "RW2: the ISO from Panasonic's IFD0 field, the EXIF IFD's first" {
    const gpa = testing.allocator;
    for ([_]bool{ false, true }) |with_exif| {
        var b: raw_testing.TiffBuilder = try .initMagic(gpa, .little, "IIU\x00");
        defer b.deinit();
        const x = try b.ifd(&.{.{ .tag = 0x8827, .value = .{ .shorts = &.{800} } }});
        const ifd0 = try b.ifd(if (with_exif) &.{
            .{ .tag = 0x17, .value = .{ .shorts = &.{200} } },
            .{ .tag = 0x8769, .value = .{ .longs = &.{@intCast(x)} } },
        } else &.{.{ .tag = 0x17, .value = .{ .shorts = &.{200} } }});
        b.setFirstIfd(ifd0);
        const file = try b.finish();
        defer gpa.free(file);
        const m = try Metadata.read(.init(file), null);
        try testing.expectEqual(@as(u32, if (with_exif) 800 else 200), m.exif.iso.?);
        // In any other container the field is not the ISO.
        file[2] = 42;
        const plain = try Metadata.read(.init(file), null);
        try testing.expectEqual(if (with_exif) @as(?u32, 800) else null, plain.exif.iso);
    }
}

test "a sensitivity past 16 bits, a lens of dashes" {
    const cases = [_]struct { iso: u16, rei: u32, lens: []const u8, want_iso: u32, want_lens: ?[]const u8 }{
        .{ .iso = 65535, .rei = 102400, .lens = "----\x00", .want_iso = 102400, .want_lens = null },
        .{ .iso = 400, .rei = 800, .lens = "E 20mm F2.8\x00", .want_iso = 400, .want_lens = "E 20mm F2.8" },
    };
    for (cases) |c| {
        const px: [4]u16 = @splat(0);
        const file = try raw_testing.arwFile(testing.allocator, &px, 2, .{ .exif = &.{
            .{ .tag = 0x8827, .value = .{ .shorts = &.{c.iso} } },
            .{ .tag = 0x8832, .value = .{ .longs = &.{c.rei} } },
            .{ .tag = 0xA434, .value = .{ .ascii = c.lens } },
        } });
        defer testing.allocator.free(file);
        const e = (try Metadata.read(.init(file), null)).exif;
        try testing.expectEqual(c.want_iso, e.iso.?);
        if (c.want_lens) |l| try testing.expectEqualStrings(l, e.lens_model.?) else try testing.expectEqual(null, e.lens_model);
    }
}
