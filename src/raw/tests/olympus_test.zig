//! Tests of the Olympus / OM System maker note.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const Tiff = @import("../Tiff.zig");
const Exif = @import("../Exif.zig");
const Metadata = @import("../Metadata.zig");
const olympus = @import("../olympus.zig");
const SensorImage = @import("../SensorImage.zig");
const raw_testing = @import("../testing.zig");
const Builder = raw_testing.TiffBuilder;
const om1 = raw_testing.om1;

fn expectOm1(s: olympus.Summary) !void {
    try testing.expectEqualStrings(om1.serial_number, s.serial_number.?);
    try testing.expectEqualStrings(om1.lens_model, s.lens_model.?);
    try testing.expectEqualStrings(om1.lens_serial_number, s.lens_serial_number.?);
    try testing.expectEqual([2]u64{ 562, 472 }, s.wb_rb_levels.?);
    try testing.expectEqual([2]u64{ 562, 472 }, s.wb_presets[@backingInt(SensorImage.WhitePreset.daylight)].?);
    try testing.expectEqual([2]u64{ 338, 862 }, s.wb_presets[@backingInt(SensorImage.WhitePreset.tungsten)].?);
    try testing.expectEqual([2]u64{ 536, 698 }, s.wb_presets[@backingInt(SensorImage.WhitePreset.fluorescent)].?);
    try testing.expectEqual([2]u64{ 658, 376 }, s.wb_presets[@backingInt(SensorImage.WhitePreset.shade)].?);
    // The OM-1 records no flash preset.
    try testing.expectEqual(null, s.wb_presets[@backingInt(SensorImage.WhitePreset.flash)]);
    try testing.expectEqual([4]u64{ 255, 254, 254, 255 }, s.black_levels.?);
    try testing.expectEqual(om1.color_matrix, s.color_matrix.?);
    try testing.expectEqual(12, s.crop.?.left);
    try testing.expectEqual(12, s.crop.?.top);
    try testing.expectEqual(5184, s.crop.?.width);
    try testing.expectEqual(3888, s.crop.?.height);
    const lens = s.lens();
    try testing.expectEqual(om1.distortion, lens.distortion.?);
    try testing.expectApproxEqAbs(@as(f32, 29785.0 / 8192.0), lens.vignetting.?[15], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 8195.0 / 8192.0), lens.vignetting.?[0], 1e-6);
}

test "an OM-1 file: the maker note's values, the preview located in the file" {
    const file = try raw_testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(file);
    const m = try Metadata.read(.init(file), null);
    const note = m.olympus_note.?;
    try testing.expectEqual(.om_system, note.style);
    try testing.expectEqual(m.exif.maker_note.?.offset, note.base);
    const s = note.summary();
    try expectOm1(s);
    const p = s.preview.?;
    try testing.expectEqualStrings(om1.preview, file[@intCast(p.offset)..][0..@intCast(p.length)]);
}

test "both header styles, both byte orders" {
    inline for (.{ std.builtin.Endian.little, std.builtin.Endian.big }) |endian| {
        for ([_]olympus.Style{ .om_system, .olympus }) |style| {
            const note = try raw_testing.olympusNote(testing.allocator, endian, switch (style) {
                .om_system => .om_system,
                else => .olympus,
            });
            defer testing.allocator.free(note);
            const dummy: Tiff = .headless(.init(""), .little, 0);
            const m = try olympus.open(dummy, .{ .offset = 1000, .src = .init(note) }, null);
            try testing.expectEqual(style, m.style);
            try testing.expectEqual(endian, m.tiff.endian);
            try testing.expectEqual(1000, m.base);
            const s = m.summary();
            try expectOm1(s);
            try testing.expect(s.preview.?.offset > 1000); // in the file, not in the note
        }
    }
}

test "the old layout: offsets from the file's TIFF header" {
    var b: Builder = try .init(testing.allocator, .big, false);
    defer b.deinit();
    const note_at = try b.blob("OLYMP\x00\x01\x00");
    const main = try b.ifd(&.{
        .{ .tag = olympus.tag.main.equipment, .value = .{ .longs = &.{0} } },
    });
    try testing.expectEqual(note_at + 8, main);
    const equipment = try b.ifd(&.{
        .{ .tag = olympus.tag.equipment.lens_model, .value = .{ .ascii = "ZUIKO DIGITAL 14-54mm\x00" } },
    });
    b.setField(main, 0, equipment);
    const note_len = b.len() - note_at;
    var pointer: [4]u8 = undefined;
    std.mem.writeInt(u32, &pointer, @intCast(note_at), .big);
    const exif = try b.ifd(&.{
        .{ .tag = Exif.tag.maker_note, .value = .{ .raw = .{ .type = 7, .count = note_len, .data = &pointer } } },
    });
    b.setFirstIfd(try b.ifd(&.{.{ .tag = Tiff.tag.exif_ifd, .value = .{ .longs = &.{@intCast(exif)} } }}));
    const file = try b.finish();
    defer testing.allocator.free(file);

    const m = try Metadata.read(.init(file), null);
    const note = m.olympus_note.?;
    try testing.expectEqual(.olympus_old, note.style);
    try testing.expectEqual(0, note.base);
    try testing.expectEqualStrings("ZUIKO DIGITAL 14-54mm", note.summary().lens_model.?);
}

test "the old layout: sub-IFDs stored as UNDEFINED, values in the main IFD (E-1, E-10, E-20)" {
    // ImageProcessing written as an UNDEFINED blob that is itself an IFD, as on the E-1; with
    // it or without it, the main IFD's black levels, white balance and depth.
    for ([_]bool{ true, false }) |with_processing| {
        var b: Builder = try .init(testing.allocator, .big, false);
        defer b.deinit();
        const note_at = try b.blob("OLYMP\x00\x01\x00");
        var pointer: [4]u8 = @splat(0);
        const T = olympus.tag.main;
        const main = try b.ifd(&.{
            .{ .tag = T.black_level, .value = .{ .shorts = &.{ 32, 33, 34, 35 } } },
            .{ .tag = T.red_balance, .value = .{ .shorts = &.{ 384, 64 } } },
            .{ .tag = T.blue_balance, .value = .{ .shorts = &.{ 406, 64 } } },
            .{ .tag = T.valid_bits, .value = .{ .shorts = &.{ 10, 0 } } },
            .{ .tag = T.image_processing, .value = .{ .raw = .{ .type = 7, .count = 2 + 3 * 12 + 4, .data = &pointer } } },
        });
        if (with_processing) {
            const P = olympus.tag.image_processing;
            const processing = try b.ifd(&.{
                .{ .tag = P.black_level2, .value = .{ .shorts = &.{ 65, 65, 66, 66 } } },
                .{ .tag = P.black_level_14bit, .value = .{ .shorts = &.{ 260, 260, 264, 264 } } },
                .{ .tag = P.raw_stream_header, .value = .{ .shorts = &.{6} } },
            });
            b.setField(main, 4, processing);
        }
        const note_len = b.len() - note_at;
        std.mem.writeInt(u32, &pointer, @intCast(note_at), .big);
        const exif = try b.ifd(&.{
            .{ .tag = Exif.tag.maker_note, .value = .{ .raw = .{ .type = 7, .count = note_len, .data = &pointer } } },
        });
        b.setFirstIfd(try b.ifd(&.{.{ .tag = Tiff.tag.exif_ifd, .value = .{ .longs = &.{@intCast(exif)} } }}));
        const file = try b.finish();
        defer testing.allocator.free(file);

        const m = try Metadata.read(.init(file), null);
        const note = m.olympus_note.?;
        const s = note.summary();
        try testing.expectEqual([2]u64{ 384, 406 }, s.wb_rb_levels.?);
        try testing.expectEqual(10, s.valid_bits.?);
        if (with_processing) {
            try testing.expectEqual([4]u64{ 65, 65, 66, 66 }, s.black_levels.?); // ImageProcessing wins
            try testing.expectEqual([4]u64{ 260, 260, 264, 264 }, s.black_levels_14bit.?);
            try testing.expectEqual(8, s.stream_header.?); // the count, the 1, two zero bytes
            var reader: struct {
                n: u32 = 0,
                pub fn visit(r: *@This(), _: Tiff.Ifd, _: Tiff.Place) void {
                    r.n += 1;
                }
            } = .{};
            const walked = note.tiff.walk(&reader, .{ .child_tags = &olympus.child_tags }, null);
            try testing.expect(walked.clean());
            try testing.expectEqual(2, reader.n);
        } else {
            try testing.expectEqual([4]u64{ 32, 33, 34, 35 }, s.black_levels.?);
            try testing.expectEqual(null, s.stream_header);
        }
    }
}

test "the stream header: a zero count is taken as not given" {
    var b: Builder = try .init(testing.allocator, .little, false);
    defer b.deinit();
    const P = olympus.tag.image_processing;
    b.setFirstIfd(try b.ifd(&.{
        .{ .tag = 0x0001, .value = .{ .shorts = &.{0} } },
    }));
    const processing = try b.ifd(&.{.{ .tag = P.raw_stream_header, .value = .{ .shorts = &.{0} } }});
    const main = try b.ifd(&.{.{ .tag = olympus.tag.main.image_processing, .value = .{ .ifds = &.{processing} } }});
    const file = try b.finish();
    defer testing.allocator.free(file);
    const t: Tiff = .headless(.init(file), .little, main);
    const note: olympus.MakerNote = .{ .style = .olympus_old, .tiff = t, .base = 0, .main = try t.ifd(main, null) };
    try testing.expectEqual(null, note.summary().stream_header);
}

test "not Olympus, broken headers, broken IFDs, values out of range" {
    const dummy: Tiff = .headless(.init(""), .little, 0);
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.NotOlympus, olympus.open(dummy, .{ .offset = 0, .src = .init("Nikon\x00\x02\x10\x00\x00") }, &d));
    try testing.expectError(error.InvalidMakerNote, olympus.open(dummy, .{ .offset = 0, .src = .init("OM SYSTEM\x00\x00\x00II") }, &d));
    try testing.expectEqualStrings("maker note shorter than its header", d.reason);
    try testing.expectError(error.InvalidMakerNote, olympus.open(dummy, .{ .offset = 0, .src = .init("OLYMPUS\x00XX\x03\x00\x00\x00\x00\x00") }, &d));
    try testing.expectEqualStrings("no byte order mark in maker note", d.reason);
    try testing.expectError(error.InvalidIfd, olympus.open(dummy, .{ .offset = 0, .src = .init("OLYMPUS\x00II\x03\x00\x00\x00") }, &d));

    // A good note with its preview pointing past its end, and the Equipment pointer broken.
    const note = try raw_testing.olympusNote(testing.allocator, .little, .om_system);
    defer testing.allocator.free(note);
    var m = try olympus.open(dummy, .{ .offset = 0, .src = .init(note) }, null);
    const settings = m.sub(olympus.tag.main.camera_settings).?;
    const start = settings.find(olympus.tag.camera_settings.preview_image_length).?;
    const field: usize = @intCast(@intFromPtr(start.field.ptr) - @intFromPtr(note.ptr));
    std.mem.writeInt(u32, note[field..][0..4], @intCast(note.len), .little);
    const eq = m.main.find(olympus.tag.main.equipment).?;
    const eq_field: usize = @intCast(@intFromPtr(eq.field.ptr) - @intFromPtr(note.ptr));
    std.mem.writeInt(u32, note[eq_field..][0..4], 0xFFFF, .little);
    m = try olympus.open(dummy, .{ .offset = 0, .src = .init(note) }, null);
    const s = m.summary();
    try testing.expectEqual(null, s.preview);
    try testing.expectEqual(null, s.serial_number);
    try testing.expectEqual(om1.color_matrix, s.color_matrix.?); // the rest still read
}

test "a damaged maker note is reported, the rest of the metadata kept" {
    const file = try raw_testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(file);
    const good = try Metadata.read(.init(file), null);
    const at: usize = @intCast(good.exif.maker_note.?.offset);
    file[at + 16] = 0; // main IFD entry count: 0
    file[at + 17] = 0;
    const m = try Metadata.read(.init(file), null);
    try testing.expectEqual(null, m.olympus_note);
    try testing.expectEqualStrings("ifd has no entries", m.maker_note_problem.?.reason);
    try testing.expectEqualStrings(om1.model, m.exif.model.?);
}

/// Everything `bayerz info` reads, on any bytes.
fn exercise(_: Allocator, bytes: []const u8) !void {
    const m = Metadata.read(.init(bytes), null) catch return;
    var count: Counter = .{};
    _ = m.tiff.walk(&count, .{}, null);
    if (m.olympus_note) |note| {
        const s = note.summary();
        if (s.preview) |p| _ = try m.tiff.src.slice(p.offset, p.length);
        _ = note.tiff.walk(&count, .{ .child_tags = &olympus.child_tags }, null);
    }
}

const Counter = struct {
    n: u32 = 0,
    pub fn visit(c: *Counter, _: Tiff.Ifd, _: Tiff.Place) void {
        c.n += 1;
    }
};

test "every byte set to 0xFF, and every truncation, of an OM-1 file" {
    const file = try raw_testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(file);
    const bent = try testing.allocator.dupe(u8, file);
    defer testing.allocator.free(bent);
    for (0..file.len) |k| {
        bent[k] = 0xFF;
        try exercise(testing.allocator, bent);
        bent[k] = file[k];
    }
    for (0..file.len) |cut| try exercise(testing.allocator, file[0..cut]);
}

test "fuzz: metadata and maker note" {
    const file = try raw_testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(file);
    try core.testing.fuzzParser(exercise, &.{file});
}

test "lens data: out of range dropped, the falloff dropped when the camera undid it" {
    var s: olympus.Summary = .{ .distortion = om1.distortion, .vignetting = @splat(1.5) };
    try testing.expect(s.lens().distortion != null and s.lens().vignetting != null);
    s.shading_compensated = true;
    try testing.expectEqual(null, s.lens().vignetting);
    try testing.expect(s.lens().distortion != null);
    s.distortion.?[3] = 0; // a scale of nothing
    s.vignetting.?[3] = 100;
    s.shading_compensated = false;
    try testing.expectEqual(SensorImage.Lens{}, s.lens());
    s.distortion = .{ std.math.nan(f32), 0, 0, 1 };
    try testing.expectEqual(null, s.lens().distortion);
}
