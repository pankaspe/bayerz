//! Tests of `bz_describe`: what the documents look like, what `check` refuses, and that a
//! summary with its file name added is still one valid JSON document.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const describe = @import("../root.zig");

fn written(gpa: std.mem.Allocator, options: describe.Options, file: []const u8) ![]u8 {
    const m = try raw.Metadata.read(.init(file), null);
    var w: std.Io.Writer.Allocating = .init(gpa);
    errdefer w.deinit();
    try describe.write(&w.writer, options, file.len, m);
    return w.toOwnedSlice();
}

test "every kind of document passes its own check" {
    const gpa = testing.allocator;
    const file = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(file);
    for ([_]describe.Options{ .{}, .{ .json = true }, .{ .structure = true }, .{ .structure = true, .json = true } }) |o| {
        const doc = try written(gpa, o, file);
        defer gpa.free(doc);
        try describe.check(gpa, doc, o.json);
        // The summary has no file name: the caller adds it.
        if (!o.structure) try testing.expect(std.mem.indexOf(u8, doc, "File") == null and std.mem.indexOf(u8, doc, "\"file\"") == null);
    }
}

test "a CR3: its own format, and the structure of each of its parts" {
    const gpa = testing.allocator;
    const file = try raw.testing.cr3File(gpa, &@as([48 * 48]u16, @splat(0x2000)), 48, .{
        .note = &.{.{ .tag = 0x95, .value = .{ .ascii = "RF24-70mm\x00" } }},
        .colors = &.{.{ .tag = 0x4001, .value = .{ .shorts = &.{ 1, 2, 3 } } }},
    });
    defer gpa.free(file);
    for ([_]describe.Options{ .{}, .{ .json = true }, .{ .structure = true }, .{ .structure = true, .json = true } }) |o| {
        const doc = try written(gpa, o, file);
        defer gpa.free(doc);
        try describe.check(gpa, doc, o.json);
        try testing.expect(std.mem.indexOf(u8, doc, "CR3") != null);
        if (o.structure) for ([_][]const u8{ "exif", "maker_note", "color_table", "0x4001" }) |part| {
            try testing.expect(std.mem.indexOf(u8, doc, if (o.json and part[0] == '0') "16385" else part) != null);
        };
        if (o.structure and !o.json) try testing.expect(std.mem.indexOf(u8, doc, "no anomalies") != null);
    }
}

test "a RAF: its own format, the structure of its EXIF and of its sensor data" {
    const gpa = testing.allocator;
    var px: [16 * 16]u16 = @splat(300);
    const file = try raw.testing.rafFile(gpa, &px, 16, .{});
    defer gpa.free(file);
    for ([_]describe.Options{ .{}, .{ .json = true }, .{ .structure = true }, .{ .structure = true, .json = true } }) |o| {
        const doc = try written(gpa, o, file);
        defer gpa.free(doc);
        try describe.check(gpa, doc, o.json);
        try testing.expect(std.mem.indexOf(u8, doc, "RAF") != null);
        if (o.structure) for ([_][]const u8{ "model", "sensor_data", "black" }) |part| {
            try testing.expect(std.mem.indexOf(u8, doc, part) != null);
        };
        if (o.structure and !o.json) try testing.expect(std.mem.indexOf(u8, doc, "no anomalies") != null);
    }
}

test "a summary with its file name is one valid JSON document, the name first" {
    const gpa = testing.allocator;
    const file = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(file);
    const doc = try written(gpa, .{ .json = true }, file);
    defer gpa.free(doc);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    // A name a terminal would act on, and bytes that are no UTF-8.
    try describe.withFile(&out.writer, "a\x1b[2J\xff.orf", doc);
    const parsed = try std.json.parseFromSlice(std.json.Value, gpa, out.written(), .{});
    defer parsed.deinit();
    try testing.expectEqualStrings("a\u{FFFD}[2J\u{FFFD}.orf", parsed.value.object.get("file").?.string);
    try testing.expect(std.mem.startsWith(u8, out.written(), "{\"file\":"));
    try testing.expect(parsed.value.object.get("camera") != null);

    // An empty object gets no stray comma.
    out.clearRetainingCapacity();
    try describe.withFile(&out.writer, "x", "{}\n");
    try testing.expectEqualStrings("{\"file\":\"x\"}\n", out.written());
}

test "check refuses what no honest helper writes" {
    const gpa = testing.allocator;
    const bad_text = [_][]const u8{
        "Camera \x1b[31mred\n", // escape sequence
        "tab\there\n", // control character
        "carriage\r\n",
        "csi \xc2\x9b2J\n", // U+009B, a one-character escape
        "\xff\xfe\n", // not UTF-8
        "del\x7f\n",
        "Model \u{202E}1-MO\n", // right-to-left override: reorders what is shown
        "isolate \u{2066}x\u{2069}\n",
        "mark \u{200F}\n",
        "arabic mark \u{061C}\n",
        "line\u{2028}sep\n",
    };
    for (bad_text) |t| try testing.expectError(error.InvalidDocument, describe.check(gpa, t, false));
    try describe.check(gpa, "Camera  OM-1 × 2 ÷ 3 \u{FFFD}\n", false);

    const bad_json = [_][]const u8{
        "{\"a\":1", // not JSON
        "{\"a\":1}{\"b\":2}", // two documents
        "{\"a\":\"\\u001b[2J\"}", // an escaped control character
        "{\"a\":\"\\u009b\"}",
        "{\"a\":\"\\u202e\"}", // an escaped override
        "{\"a\":\"x\\ny\"}", // \n escape: never written
        "{\"a\":\"x\\ty\"}",
    };
    for (bad_json) |j| try testing.expectError(error.InvalidDocument, describe.check(gpa, j, true));
    try describe.check(gpa, "{\"a\":\"\\\"quoted\\\" \\\\ \\/ \\u00e9\",\"b\":[1,2.5,null,true]}\n", true);

    // Too large.
    const huge = try gpa.alloc(u8, describe.max_document + 1);
    defer gpa.free(huge);
    @memset(huge, 'x');
    try testing.expectError(error.InvalidDocument, describe.check(gpa, huge, false));
}

fn checkFuzz(gpa: std.mem.Allocator, bytes: []const u8) !void {
    const json = bytes.len > 0 and bytes[0] & 1 == 1;
    const doc = if (bytes.len > 0) bytes[1..] else bytes;
    describe.check(gpa, doc, json) catch |err| return err;
    // What passes shows no control character, and a JSON object stays valid with a name.
    var it: std.unicode.Utf8Iterator = .{ .bytes = doc, .i = 0 };
    while (it.nextCodepoint()) |cp| try testing.expect(cp == '\n' or !(cp < 0x20 or cp == 0x7F or (cp >= 0x80 and cp < 0xA0)));
    if (json and doc.len >= 2 and doc[0] == '{') {
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        // Writing to memory fails only for want of memory.
        describe.withFile(&out.writer, "f", doc) catch return error.OutOfMemory;
        try testing.expect(try std.json.validate(gpa, out.written()));
    }
}

test "check: allocation failures are clean" {
    try core.testing.expectAllocationFailureSafe(checkFuzz, "\x01{\"a\":[1,{\"b\":\"c\"}]}");
}

test "fuzz check" {
    try core.testing.fuzzParser(checkFuzz, &.{ "\x01{\"a\":1}", "\x00Camera  OM-1\n", "\x01{}\n" });
}

test "text from a file loses what reorders or drives a terminal" {
    var buf: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try w.print("{f}", .{describe.text("OM\u{202E}-1\x1b\u{2028}\u{061C}é")});
    try testing.expectEqualStrings("OM\u{FFFD}-1\u{FFFD}\u{FFFD}\u{FFFD}é", w.buffered());
}

test "a text's own U+FFFD is written once, as any other character" {
    var buf: [32]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try w.print("{f}", .{describe.text("a\u{FFFD}b\x1b\xffc")});
    try testing.expectEqualStrings("a\u{FFFD}b\u{FFFD}\u{FFFD}c", w.buffered());
}

/// A TIFF with an owner and a GPS position: what `info` and the exports carry.
pub fn locatedFile(gpa: std.mem.Allocator) ![]u8 {
    const B = raw.testing.TiffBuilder;
    const G = raw.Exif.gps_tag;
    var b: B = try .init(gpa, .little, false);
    defer b.deinit();
    const gps = try b.ifd(&.{
        .{ .tag = G.latitude_ref, .value = .{ .ascii = "N\x00" } },
        .{ .tag = G.latitude, .value = .{ .rationals = &.{ .{ 41, 1 }, .{ 11, 1 }, .{ 2262, 100 } } } },
        .{ .tag = G.longitude_ref, .value = .{ .ascii = "E\x00" } },
        .{ .tag = G.longitude, .value = .{ .rationals = &.{ .{ 2, 1 }, .{ 30, 1 }, .{ 0, 1 } } } },
        .{ .tag = G.altitude_ref, .value = .{ .bytes = &.{0} } },
        .{ .tag = G.altitude, .value = .{ .rationals = &.{.{ 1205, 10 }} } },
        .{ .tag = G.time_stamp, .value = .{ .rationals = &.{ .{ 9, 1 }, .{ 5, 1 }, .{ 30, 1 } } } },
        .{ .tag = G.date_stamp, .value = .{ .ascii = "2024:06:01\x00" } },
    });
    const at = try b.ifd(&.{
        .{ .tag = raw.Tiff.tag.make, .value = .{ .ascii = "Maker\x00" } },
        .{ .tag = raw.Tiff.tag.artist, .value = .{ .ascii = "Ada\x00" } },
        .{ .tag = raw.Tiff.tag.copyright, .value = .{ .ascii = "(c) Ada\x00" } },
        .{ .tag = raw.Tiff.tag.gps_ifd, .value = .{ .longs = &.{@intCast(gps)} } },
    });
    b.setFirstIfd(at);
    return b.finish();
}

test "summary: owner and location, as text and JSON" {
    const gpa = testing.allocator;
    const file = try locatedFile(gpa);
    defer gpa.free(file);
    const txt = try written(gpa, .{}, file);
    defer gpa.free(txt);
    try testing.expect(std.mem.indexOf(u8, txt, "Artist         Ada\n") != null);
    try testing.expect(std.mem.indexOf(u8, txt, "Copyright      (c) Ada\n") != null);
    try testing.expect(std.mem.indexOf(u8, txt, "Location       41.18962° N, 2.50000° E, 120.5 m\n") != null);
    const doc = try written(gpa, .{ .json = true }, file);
    defer gpa.free(doc);
    try describe.check(gpa, doc, true);
    const parsed = try std.json.parseFromSlice(std.json.Value, gpa, doc, .{});
    defer parsed.deinit();
    try testing.expectEqualStrings("(c) Ada", parsed.value.object.get("camera").?.object.get("copyright").?.string);
    const loc = parsed.value.object.get("location").?.object;
    try testing.expectEqualStrings("N", loc.get("latitude_ref").?.string);
    try testing.expectEqual(2262, loc.get("latitude_dms").?.array.items[2].object.get("numerator").?.integer);
    try testing.expectEqual(false, loc.get("below_sea_level").?.bool);
    try testing.expectEqualStrings("2024:06:01", loc.get("date_utc").?.string);
}

test "summary: the camera's mode and series, as text rows and JSON" {
    const gpa = testing.allocator;
    const file = try raw.testing.orfWith(gpa, 16, 16, .{ .drive_mode = &.{ 5, 4, 1, 0, 4, 0x21 }, .stacked = .{ 11, 12 } });
    defer gpa.free(file);
    const m = try raw.Metadata.read(.init(file), null);
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    try describe.write(&w.writer, .{}, file.len, m);
    try testing.expect(std.mem.indexOf(u8, w.written(), "Mode           Hand-held High Res\n") != null);
    try testing.expect(std.mem.indexOf(u8, w.written(), "Series         Exposure bracket, frame 4\n") != null);
    w.clearRetainingCapacity();
    try describe.write(&w.writer, .{ .json = true }, file.len, m);
    try testing.expect(std.mem.indexOf(u8, w.written(),
        \\"mode":{"stack":{"kind":"high_res_handheld"},"series":{"kind":"bracket","varies":["exposure"],"shot":4}}
    ) != null);
    try describe.check(gpa, w.written(), true);
}

fn describeAll(gpa: std.mem.Allocator, bytes: []const u8) !void {
    const m = try raw.Metadata.read(.init(bytes), null);
    for ([_]describe.Options{ .{}, .{ .json = true }, .{ .structure = true }, .{ .structure = true, .json = true } }) |o| {
        var w: std.Io.Writer.Allocating = .init(gpa);
        defer w.deinit();
        describe.write(&w.writer, o, bytes.len, m) catch return error.OutOfMemory;
    }
}

test "every document of a RAF and a CR3: 64-bit offsets that go round, fuzz" {
    const gpa = testing.allocator;
    var px: [16 * 8]u16 = @splat(300);
    const raf = try raw.testing.rafFile(gpa, &px, 16, .{ .packing = .low12, .fuji = .{ .bits = 12 } });
    defer gpa.free(raf);
    const cr3 = try raw.testing.cr3File(gpa, &@as([44 * 44]u16, @splat(0x2000)), 44, .{ .crx = .{ .levels = 1 } });
    defer gpa.free(cr3);
    // The EXIF of the RAF exchanged for a BigTIFF: an entry's value and the next IFD past any file.
    const m = try raw.Metadata.read(.init(raf), null);
    const at: usize = @intCast(m.raf.?.offsetOf(m.tiff.src));
    const bent = try std.mem.concat(gpa, u8, &.{ raf, &@as([64]u8, @splat(0)) });
    defer gpa.free(bent);
    var b: raw.testing.TiffBuilder = try .init(gpa, .little, true);
    defer b.deinit();
    const ifd = try b.ifd(&.{.{ .tag = 271, .value = .{ .raw = .{ .type = 2, .count = 100, .data = &(@as([100]u8, @splat('A'))) } } }});
    b.setFirstIfd(ifd);
    b.setNext(ifd, std.math.maxInt(u64));
    b.setField(ifd, 0, std.math.maxInt(u64));
    @memcpy(bent[at..][0..52], b.out.items[0..52]);
    try testing.expect((try raw.Metadata.read(.init(bent), null)).tiff.big);
    try describeAll(gpa, bent);
    try core.testing.fuzzParserUpTo(2 * core.testing.max_fuzz_input, describeAll, &.{ raf, cr3, bent });
}
