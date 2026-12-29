//! bz_describe: what a RAW file says about itself, as text and JSON for people and programs
//! (`bayerz info`). Written by the helper, which parses the file; checked by Bayerz before it
//! shows a byte of it (`check`).

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const Writer = std.Io.Writer;
const Tiff = raw.Tiff;
const Fraction = Tiff.Fraction;
const olympus = raw.olympus;
const modes = raw.modes;

pub const Facts = @import("Facts.zig");

/// What to describe, and how.
pub const Options = struct {
    /// The IFD tree instead of the summary.
    structure: bool = false,
    json: bool = false,
};

/// Largest document written or accepted (a hostile tree of 256 IFDs of 4096 entries would
/// take more; real files take kilobytes).
pub const max_document = 32 << 20;

/// Writes the description of `m` (a file of `size` bytes) to `w`. The summary has no file
/// name: the caller, who knows it, adds it (`fileRow`, `withFile`).
pub fn write(w: *Writer, options: Options, size: u64, m: raw.Metadata) Writer.Error!void {
    if (options.structure) {
        return if (options.json) structureJson(w, m) else structureText(w, m);
    }
    return if (options.json) summaryJson(w, null, size, m) else summaryText(w, null, size, m);
}

/// The summary of a RAW file of `size` bytes in a container that is not read yet: its format
/// and the camera, and that nothing more is known.
pub fn writeIdentity(w: *Writer, json: bool, size: u64, i: raw.identify.Identity) Writer.Error!void {
    if (json) {
        var j: std.json.Stringify = .{ .writer = w };
        try j.beginObject();
        try j.objectField("format");
        try j.write(.{ .container = i.format.name(), .size = size });
        try j.objectField("camera");
        try j.beginObject();
        try optText(&j, "make", i.make);
        try optText(&j, "model", i.model);
        try j.endObject();
        try j.objectField("warnings");
        try j.write(.{.{ .what = raw.loader.not_read_yet }});
        try j.endObject();
        return w.writeByte('\n');
    }
    try row(w, "Format", "{s}, {d} bytes", .{ i.format.name(), size });
    if (i.make != null or i.model != null) try row(w, "Camera", "{f}{s}{f}", .{
        text(i.make orelse ""), if (i.make != null and i.model != null) " " else "", text(i.model orelse ""),
    });
    try row(w, "Warning", "{s}", .{raw.loader.not_read_yet});
}

pub const CheckError = error{InvalidDocument} || std.mem.Allocator.Error;

/// Checks a document received from the helper before it is shown: at most `max_document`
/// bytes of valid UTF-8, no control character but newlines (no terminal escape can pass), and
/// with `json`, one valid JSON value whose escapes encode no control character either.
pub fn check(gpa: std.mem.Allocator, bytes: []const u8, json: bool) CheckError!void {
    if (bytes.len > max_document or !std.unicode.utf8ValidateSlice(bytes)) return error.InvalidDocument;
    var it: std.unicode.Utf8Iterator = .{ .bytes = bytes, .i = 0 };
    while (it.nextCodepoint()) |cp| {
        if (cp != '\n' and isControl(cp)) return error.InvalidDocument;
    }
    if (!json) return;
    if (!try std.json.validate(gpa, bytes)) return error.InvalidDocument;
    // Escapes: only quote, backslash, slash, and \u of a character that is no control.
    var k: usize = 0;
    while (std.mem.indexOfScalarPos(u8, bytes, k, '\\')) |at| {
        if (at + 1 >= bytes.len) return error.InvalidDocument;
        switch (bytes[at + 1]) {
            '"', '\\', '/' => k = at + 2,
            'u' => {
                if (at + 6 > bytes.len) return error.InvalidDocument;
                const cp = std.fmt.parseInt(u16, bytes[at + 2 .. at + 6], 16) catch return error.InvalidDocument;
                if (isControl(cp)) return error.InvalidDocument;
                k = at + 6;
            },
            else => return error.InvalidDocument,
        }
    }
}

/// A character no honest description holds: C0, DEL, C1, and those that reorder or break
/// displayed text (bidirectional marks and overrides, line and paragraph separators).
fn isControl(cp: u21) bool {
    return cp < 0x20 or cp == 0x7F or (cp >= 0x80 and cp < 0xA0) or cp == 0x061C or
        cp == 0x200E or cp == 0x200F or (cp >= 0x2028 and cp <= 0x202E) or (cp >= 0x2066 and cp <= 0x2069);
}

/// A checked JSON summary (an object) with `"file"` added as its first field, written to `w`.
pub fn withFile(w: *Writer, file: []const u8, summary: []const u8) Writer.Error!void {
    std.debug.assert(summary.len >= 2 and summary[0] == '{');
    try w.writeAll("{\"file\":");
    try std.json.Stringify.value(text(file), .{}, w);
    const rest = std.mem.trimStart(u8, summary[1..], " \n");
    if (rest.len == 0 or rest[0] != '}') try w.writeByte(',');
    try w.writeAll(summary[1..]);
}

/// Bytes from a file or the command line, written as valid UTF-8 without control characters
/// (U+FFFD instead): a crafted file must not drive the terminal, nor break the JSON.
pub const Text = struct {
    bytes: []const u8,

    pub fn format(t: Text, w: *Writer) Writer.Error!void {
        var i: usize = 0;
        while (i < t.bytes.len) {
            const len = std.unicode.utf8ByteSequenceLength(t.bytes[i]) catch 0;
            const cp: ?u21 = if (len != 0 and i + len <= t.bytes.len) std.unicode.utf8Decode(t.bytes[i..][0..len]) catch null else null;
            if (cp != null and !isControl(cp.?)) try w.writeAll(t.bytes[i..][0..len]) else try w.writeAll("\u{FFFD}");
            i += if (cp != null) len else 1;
        }
    }

    /// As a JSON string.
    pub fn jsonStringify(t: Text, j: *std.json.Stringify) Writer.Error!void {
        var buf: [3 * 1024]u8 = undefined;
        var fixed: Writer = .fixed(&buf);
        // Longer texts are cut; texts from files are at most 256 bytes, paths 1 KiB.
        t.format(&fixed) catch {};
        var clean = fixed.buffered();
        while (clean.len > 0 and !std.unicode.utf8ValidateSlice(clean)) clean = clean[0 .. clean.len - 1];
        try j.write(clean);
    }
};

/// `bytes` as a `Text`.
pub fn text(bytes: []const u8) Text {
    return .{ .bytes = bytes };
}

// --- Labels: one table per coded EXIF field, shared by text and JSON. ---------------------

const Label = struct { code: u16, name: []const u8 };

const exposure_programs = [_]Label{
    .{ .code = 0, .name = "not defined" },      .{ .code = 1, .name = "manual" },
    .{ .code = 2, .name = "program" },          .{ .code = 3, .name = "aperture priority" },
    .{ .code = 4, .name = "shutter priority" }, .{ .code = 5, .name = "creative" },
    .{ .code = 6, .name = "action" },           .{ .code = 7, .name = "portrait" },
    .{ .code = 8, .name = "landscape" },
};
const metering_modes = [_]Label{
    .{ .code = 0, .name = "unknown" },                 .{ .code = 1, .name = "average" },
    .{ .code = 2, .name = "centre-weighted average" }, .{ .code = 3, .name = "spot" },
    .{ .code = 4, .name = "multi-spot" },              .{ .code = 5, .name = "multi-segment" },
    .{ .code = 6, .name = "partial" },                 .{ .code = 255, .name = "other" },
};
const white_balances = [_]Label{ .{ .code = 0, .name = "auto" }, .{ .code = 1, .name = "manual" } };
/// Uncalibrated is how cameras mark Adobe RGB (the only other space they offer).
const color_spaces = [_]Label{ .{ .code = 1, .name = "sRGB" }, .{ .code = 0xFFFF, .name = "Adobe RGB" } };
const orientations = [_]Label{
    .{ .code = 1, .name = "normal" },
    .{ .code = 2, .name = "mirrored horizontally" },
    .{ .code = 3, .name = "rotated 180°" },
    .{ .code = 4, .name = "mirrored vertically" },
    .{ .code = 5, .name = "mirrored horizontally, rotated 270° CW" },
    .{ .code = 6, .name = "rotated 90° CW" },
    .{ .code = 7, .name = "mirrored horizontally, rotated 90° CW" },
    .{ .code = 8, .name = "rotated 270° CW" },
};

fn label(table: []const Label, code: u16) ?[]const u8 {
    for (table) |l| if (l.code == code) return l.name;
    return null;
}

fn flashName(code: u16) []const u8 {
    if (code & 0x20 != 0) return "no flash function";
    return if (code & 1 != 0) "fired" else "did not fire";
}

// --- Summary ----------------------------------------------------------------------------

/// The summary as text, one row per line; `file` is the first row when given.
pub fn summaryText(w: *Writer, file: ?[]const u8, size: u64, m: raw.Metadata) Writer.Error!void {
    const e = m.exif;
    const s: olympus.Summary = if (m.olympus_note) |n| n.summary() else .{};
    if (file) |f| try fileRow(w, f);
    try row(w, "Format", "{s}, {s}-endian, {d} bytes", .{ formatName(m), @tagName(m.tiff.endian), size });
    if (e.make != null or e.model != null) {
        try w.print("{s:<15}", .{"Camera"});
        if (e.make) |v| try w.print("{f}", .{text(v)});
        if (e.model) |v| try w.print("{s}{f}", .{ if (e.make != null) " " else "", text(v) });
        if (s.serial_number orelse e.body_serial_number) |v| try w.print(", serial {f}", .{text(v)});
        try w.writeByte('\n');
    }
    if (e.software) |v| try row(w, "Software", "{f}", .{text(v)});
    if (e.artist) |v| try row(w, "Artist", "{f}", .{text(v)});
    if (e.copyright) |v| try row(w, "Copyright", "{f}", .{text(v)});
    var lens_buf: [64]u8 = undefined;
    if (m.lensName(&lens_buf)) |v| {
        try w.print("{s:<15}{f}", .{ "Lens", text(v) });
        if (s.lens_serial_number orelse e.lens_serial_number) |sn| try w.print(", serial {f}", .{text(sn)});
        try w.writeByte('\n');
    }
    if (e.date_time_original) |v| {
        try w.print("{s:<15}{f}", .{ "Taken", text(v) });
        if (e.offset_time_original) |o| try w.print(" {f}", .{text(o)});
        try w.writeByte('\n');
    }
    const mode = modes.of(m);
    if (mode.stack) |v| try row(w, "Mode", "{f}", .{StackText{ .s = v }});
    if (mode.series) |v| try row(w, "Series", "{f}", .{SeriesText{ .s = v }});
    if (e.exposure_time != null or e.f_number != null or e.iso != null) {
        try w.print("{s:<15}", .{"Exposure"});
        var sep: []const u8 = "";
        if (e.exposure_time) |v| {
            try w.print("{f}", .{Seconds{ .f = v }});
            sep = ", ";
        }
        if (e.f_number) |v| {
            try w.print("{s}f/{d:.1}", .{ sep, v.value() });
            sep = ", ";
        }
        if (e.iso) |v| {
            try w.print("{s}ISO {d}", .{ sep, v });
            sep = ", ";
        }
        if (e.exposure_bias) |v| {
            try w.print("{s}{f}", .{ sep, Ev{ .f = v } });
            sep = ", ";
        }
        if (e.focal_length) |v| try w.print("{s}{f}", .{ sep, Millimetres{ .f = v } });
        try w.writeByte('\n');
    }
    if (e.exposure_program) |v| try row(w, "Program", "{s}", .{label(&exposure_programs, v) orelse "unknown"});
    if (e.metering_mode) |v| try row(w, "Metering", "{s}", .{label(&metering_modes, v) orelse "unknown"});
    if (e.flash) |v| try row(w, "Flash", "{s}", .{flashName(v)});
    if (e.white_balance != null or s.wb_rb_levels != null) {
        try w.print("{s:<15}", .{"White balance"});
        if (e.white_balance) |v| try w.print("{s}", .{label(&white_balances, v) orelse "unknown"});
        if (s.wb_rb_levels) |l| try w.print("{s}as shot: red ×{d:.3}, blue ×{d:.3}", .{
            if (e.white_balance != null) "; " else "", asMultiplier(l[0]), asMultiplier(l[1]),
        });
        try w.writeByte('\n');
    }
    if (e.color_space) |v| try row(w, "Colour space", "{s} (the camera's JPEG)", .{label(&color_spaces, v) orelse "unknown"});
    if (e.orientation) |v| try row(w, "Orientation", "{s}", .{label(&orientations, v) orelse "unknown"});
    if (e.gps) |g| {
        const lat = raw.Exif.Gps.degrees(g.latitude, g.latitude_ref);
        const lon = raw.Exif.Gps.degrees(g.longitude, g.longitude_ref);
        try w.print("{s:<15}{d:.5}° {c}, {d:.5}° {c}", .{ "Location", @abs(lat), g.latitude_ref, @abs(lon), g.longitude_ref });
        if (g.altitude) |a| try w.print(", {d:.1} m{s}", .{ a.value(), if (g.below_sea_level) " below sea level" else "" });
        try w.writeByte('\n');
    }
    // The rest is of the sensor: nothing a finished picture has.
    if (m.picture != null) return;
    if (s.black_levels) |b| try row(w, "Black levels", "{d} {d} {d} {d}", .{ b[0], b[1], b[2], b[3] });
    if (s.crop) |c| try row(w, "Image area", "{d} × {d} at ({d}, {d})", .{ c.width, c.height, c.left, c.top });
    if (s.color_matrix) |c| try row(w, "Colour matrix", "{d} {d} {d} / {d} {d} {d} / {d} {d} {d} (÷256)", .{ c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8] });
    const list = raw.previews.find(m);
    for (list.slice(), 0..) |p, k| {
        try row(w, if (k == 0) "Previews" else "", "JPEG {d} × {d}, {d} bytes at 0x{x}", .{ p.width, p.height, p.length, p.offset });
    }
    if (m.maker_note_problem) |d| try row(w, "Warning", "maker note unreadable: {f}", .{d});
}

/// The row naming the file, the first of a summary.
pub fn fileRow(w: *Writer, file: []const u8) Writer.Error!void {
    try row(w, "File", "{f}", .{text(file)});
}

/// The summary of a picture that says nothing but its format (`JPEG`).
pub fn writePicture(w: *Writer, json: bool, size: u64, format: []const u8) Writer.Error!void {
    if (!json) return row(w, "Format", "{s}, {d} bytes", .{ format, size });
    var j: std.json.Stringify = .{ .writer = w };
    try j.beginObject();
    try j.objectField("format");
    try j.write(.{ .container = format, .size = size });
    try j.endObject();
    return w.writeByte('\n');
}

fn row(w: *Writer, name: []const u8, comptime fmt: []const u8, args: anytype) Writer.Error!void {
    try w.print("{s:<15}" ++ fmt ++ "\n", .{name} ++ args);
}

/// The RAW format, or the container's name when it is not one with its own.
fn formatName(m: raw.Metadata) []const u8 {
    if (m.picture) |p| return p;
    return if (raw.sony.isArw(m)) "ARW" else if (raw.canon.isCr2(m)) "CR2" else if (m.cr3 != null) "CR3" else if (m.raf != null) "RAF" else if (raw.nikon.isNef(m)) (if (raw.nikon.isCoolpix(m)) "NRW" else "NEF") else if (raw.samsung.isSrw(m)) "SRW" else if (m.ifd0.find(Tiff.tag.dng_version) == null and raw.pentax.isPef(m)) "PEF" else containerName(m.tiff.kind);
}

fn containerName(kind: Tiff.Kind) []const u8 {
    return switch (kind) {
        .tiff => "TIFF",
        .big_tiff => "BigTIFF",
        .orf => "ORF",
        .rw2 => "RW2",
        .headless => "TIFF",
    };
}

fn asMultiplier(level: u64) f64 {
    return @as(f64, @floatFromInt(level)) / 256.0;
}

/// "1/2000 s", "2.5 s"; the stored fraction when it is not a duration.
pub const Seconds = struct {
    f: Fraction,
    pub fn format(s: Seconds, w: *Writer) Writer.Error!void {
        const n = s.f.numerator;
        const d = s.f.denominator;
        if (n <= 0 or d <= 0) return w.print("{d}/{d}", .{ n, d });
        if (@rem(d, n) == 0) {
            const q = @divExact(d, n);
            return if (q == 1) w.writeAll("1 s") else w.print("1/{d} s", .{q});
        }
        // Phones write the speed as a long decimal: the fraction it stands for.
        const v = s.f.value();
        const q = @round(1 / v);
        if (q >= 4 and @abs(q * v - 1) < 0.005) return w.print("1/{d} s", .{q});
        return w.print("{d} s", .{if (v >= 0.01) @round(v * 1000) / 1000 else v});
    }
};

test "seconds: fractions as cameras show them, a phone's long decimals too" {
    var buf: [32]u8 = undefined;
    for ([_]struct { Fraction, []const u8 }{
        .{ .{ .numerator = 1, .denominator = 125 }, "1/125 s" },
        .{ .{ .numerator = 10, .denominator = 1250 }, "1/125 s" },
        .{ .{ .numerator = 8333333, .denominator = 1000000000 }, "1/120 s" },
        .{ .{ .numerator = 4, .denominator = 10 }, "0.4 s" },
        .{ .{ .numerator = 13, .denominator = 10 }, "1.3 s" },
        .{ .{ .numerator = 60, .denominator = 1 }, "60 s" },
        .{ .{ .numerator = 33333333, .denominator = 100000000 }, "0.333 s" },
    }) |c| try std.testing.expectEqualStrings(c[1], try std.fmt.bufPrint(&buf, "{f}", .{Seconds{ .f = c[0] }}));
}

/// "+0.7 EV", "0 EV".
pub const Ev = struct {
    f: Fraction,
    pub fn format(e: Ev, w: *Writer) Writer.Error!void {
        const v = e.f.value();
        if (v == 0) return w.writeAll("0 EV");
        return w.print("{s}{d:.1} EV", .{ if (v > 0) "+" else "", v });
    }
};

/// "25 mm", "12.5 mm".
pub const Millimetres = struct {
    f: Fraction,
    pub fn format(m: Millimetres, w: *Writer) Writer.Error!void {
        const v = m.f.value();
        if (v == @round(v)) return w.print("{d:.0} mm", .{v});
        return w.print("{d:.1} mm", .{v});
    }
};

/// The summary as one JSON object and a newline; `"file"` is its first field when given.
pub fn summaryJson(out: *Writer, file: ?[]const u8, size: u64, m: raw.Metadata) Writer.Error!void {
    const e = m.exif;
    const s: olympus.Summary = if (m.olympus_note) |n| n.summary() else .{};
    var j: std.json.Stringify = .{ .writer = out, .options = .{ .emit_nonportable_numbers_as_strings = true, .emit_null_optional_fields = false } };
    try j.beginObject();
    if (file) |f| try field(&j, "file", text(f));
    try j.objectField("format");
    try j.write(.{ .container = formatName(m), .byte_order = @tagName(m.tiff.endian), .size = size });

    try j.objectField("camera");
    try j.beginObject();
    try optText(&j, "make", e.make);
    try optText(&j, "model", e.model);
    try optText(&j, "serial_number", s.serial_number orelse e.body_serial_number);
    try optText(&j, "software", e.software);
    try optText(&j, "artist", e.artist);
    try optText(&j, "copyright", e.copyright);
    try j.endObject();

    try j.objectField("lens");
    try j.beginObject();
    try optText(&j, "make", e.lens_make);
    var lens_buf: [64]u8 = undefined;
    try optText(&j, "model", m.lensName(&lens_buf));
    try optText(&j, "serial_number", s.lens_serial_number orelse e.lens_serial_number);
    try j.endObject();

    try j.objectField("capture");
    try j.beginObject();
    try optText(&j, "date_time_original", e.date_time_original);
    try optText(&j, "offset_time_original", e.offset_time_original);
    if (e.exposure_time) |v| try fractionField(&j, "exposure_time_s", v);
    if (e.f_number) |v| try fractionField(&j, "f_number", v);
    if (e.iso) |v| try field(&j, "iso", v);
    if (e.exposure_bias) |v| try fractionField(&j, "exposure_bias_ev", v);
    if (e.focal_length) |v| try fractionField(&j, "focal_length_mm", v);
    if (e.focal_length_35mm) |v| try field(&j, "focal_length_35mm", v);
    if (e.exposure_program) |v| try coded(&j, "exposure_program", v, label(&exposure_programs, v));
    if (e.metering_mode) |v| try coded(&j, "metering_mode", v, label(&metering_modes, v));
    if (e.flash) |v| {
        try j.objectField("flash");
        try j.write(.{ .code = v, .fired = v & 1 != 0, .name = flashName(v) });
    }
    if (e.white_balance) |v| try coded(&j, "white_balance", v, label(&white_balances, v));
    if (e.color_space) |v| try coded(&j, "color_space", v, label(&color_spaces, v));
    if (e.orientation) |v| try coded(&j, "orientation", v, label(&orientations, v));
    try j.endObject();

    const mode = modes.of(m);
    if (mode.any()) {
        try j.objectField("mode");
        try modeJson(&j, mode);
    }

    if (e.gps) |g| {
        try j.objectField("location");
        try j.beginObject();
        try field(&j, "latitude", raw.Exif.Gps.degrees(g.latitude, g.latitude_ref));
        try field(&j, "longitude", raw.Exif.Gps.degrees(g.longitude, g.longitude_ref));
        try field(&j, "latitude_ref", &[1]u8{g.latitude_ref});
        try fractions(&j, "latitude_dms", g.latitude);
        try field(&j, "longitude_ref", &[1]u8{g.longitude_ref});
        try fractions(&j, "longitude_dms", g.longitude);
        if (g.altitude) |a| {
            try fractionField(&j, "altitude_m", a);
            try field(&j, "below_sea_level", g.below_sea_level);
        }
        if (g.time) |t| try fractions(&j, "time_utc", t);
        try optText(&j, "date_utc", g.date);
        try j.endObject();
    }

    if (m.olympus_note) |note| {
        try j.objectField("olympus");
        try j.beginObject();
        try field(&j, "style", @tagName(note.style));
        if (s.wb_rb_levels) |l| {
            try field(&j, "wb_rb_levels", l);
            try j.objectField("as_shot_multipliers");
            try j.write(.{ .red = asMultiplier(l[0]), .green = 1.0, .blue = asMultiplier(l[1]) });
        }
        if (s.black_levels) |b| try field(&j, "black_levels", b);
        if (s.color_matrix) |c| try field(&j, "color_matrix_x256", c);
        if (s.crop) |c| try field(&j, "image_area", c);
        try j.endObject();
    }
    // A picture's own thumbnail is counted from its EXIF, not the file: left out.
    const list = raw.previews.find(m);
    if (list.len != 0 and m.picture == null) try field(&j, "previews", list.slice());
    if (m.maker_note_problem) |d| {
        try j.objectField("warnings");
        try j.beginArray();
        try j.write(.{ .what = "maker note unreadable", .diagnostic = d });
        try j.endArray();
    }
    try j.endObject();
    try out.writeByte('\n');
}

/// `{"stack":{"kind":"live_nd","stops":6},"series":{"kind":"bracket","varies":["exposure"],"shot":6,"of":7}}`,
/// what is known of each.
pub fn modeJson(j: *std.json.Stringify, mode: modes.Mode) Writer.Error!void {
    try j.beginObject();
    if (mode.stack) |st| {
        try j.objectField("stack");
        try j.beginObject();
        try field(j, "kind", @tagName(st.kind));
        if (st.stops) |v| try field(j, "stops", v);
        if (st.frames) |v| try field(j, "frames", v);
        if (st.variant) |v| try field(j, "variant", v);
        try j.endObject();
    }
    if (mode.series) |se| {
        try j.objectField("series");
        try j.beginObject();
        try field(j, "kind", @tagName(se.kind));
        try j.objectField("varies");
        try j.beginArray();
        var it = se.varies.iterator();
        while (it.next()) |v| try j.write(@tagName(v));
        try j.endArray();
        if (se.shot) |v| try field(j, "shot", v);
        if (se.of) |v| try field(j, "of", v);
        try j.endObject();
    }
    try j.endObject();
}

/// What the camera made of several exposures: "Tripod High Res", "Live ND64 (6 EV)", …
pub const StackText = struct {
    s: modes.Stack,

    pub fn format(t: StackText, w: *Writer) Writer.Error!void {
        const s = t.s;
        switch (s.kind) {
            .high_res => try w.writeAll("High Res"),
            .high_res_tripod => try w.writeAll("Tripod High Res"),
            .high_res_handheld => try w.writeAll("Hand-held High Res"),
            .live_nd, .live_gnd => {
                try w.writeAll(if (s.kind == .live_nd) "Live ND" else "Live GND");
                if (s.stops) |v| try w.print("{d} ({d} EV)", .{ @as(u64, 1) << @intCast(@min(v, 32)), v });
            },
            .live_composite, .live_time => {
                try w.writeAll(if (s.kind == .live_composite) "Live Composite" else "Live Time");
                if (s.frames) |n| try w.print(", {d} frames", .{n});
            },
            .hdr => {
                try w.writeAll("HDR");
                if (s.variant) |v| try w.print("{d}", .{v}) else if (s.stops) |v| try w.print(", {d} EV", .{v});
                try w.writeAll(" (merged in camera)");
            },
            .focus_stack => {
                try w.writeAll("Focus stacked in camera");
                if (s.frames) |n| try w.print(", {d} frames", .{n});
            },
            .multiple_exposure => try w.writeAll("Multiple exposure"),
            .pixel_shift => try w.writeAll("Pixel Shift, the first of 4 frames developed"),
            .two_frames => try w.writeAll("Two frames, the first developed"),
        }
    }
};

/// A file's place in its series: "Exposure bracket, frame 6 of 7", "Burst, frame 4", …
pub const SeriesText = struct {
    s: modes.Series,

    pub fn format(t: SeriesText, w: *Writer) Writer.Error!void {
        const s = t.s;
        switch (s.kind) {
            .bracket => {
                var it = s.varies.iterator();
                var first = true;
                while (it.next()) |v| {
                    const name = settingName(v);
                    if (first) {
                        try w.print("{c}{s}", .{ std.ascii.toUpper(name[0]), name[1..] });
                    } else try w.print(" + {s}", .{name});
                    first = false;
                }
                try w.writeAll(if (first) "Bracket" else " bracket");
            },
            .burst => try w.writeAll("Burst"),
            .pro_capture => try w.writeAll("Pro Capture burst"),
        }
        if (s.shot) |n| {
            try w.print(", frame {d}", .{n});
            if (s.of) |o| try w.print(" of {d}", .{o});
        }
    }
};

fn settingName(s: modes.Setting) []const u8 {
    return switch (s) {
        .exposure => "exposure",
        .white_balance => "white balance",
        .flash => "flash",
        .focus => "focus",
        .iso => "ISO",
        .aperture => "aperture",
    };
}

/// A few characters for a mark on the photo: "HR", "ND64", "Bkt 6/7", …; the stack first.
pub const Badge = struct {
    m: modes.Mode,

    pub fn format(b: Badge, w: *Writer) Writer.Error!void {
        if (b.m.stack) |s| {
            switch (s.kind) {
                .high_res, .high_res_tripod, .high_res_handheld => try w.writeAll("HR"),
                .live_nd, .live_gnd => {
                    try w.writeAll(if (s.kind == .live_nd) "ND" else "GND");
                    if (s.stops) |v| try w.print("{d}", .{@as(u64, 1) << @intCast(@min(v, 32))});
                },
                .live_composite => try w.writeAll("Comp"),
                .live_time => try w.writeAll("Live"),
                .hdr => try w.writeAll("HDR"),
                .focus_stack => try w.writeAll("Stack"),
                .multiple_exposure => try w.writeAll("Multi"),
                .pixel_shift => try w.writeAll("Shift"),
                .two_frames => try w.writeAll("1 of 2"),
            }
            return;
        }
        const s = b.m.series orelse return;
        try w.writeAll(switch (s.kind) {
            .bracket => "Bkt",
            .burst => "Burst",
            .pro_capture => "ProCap",
        });
        if (s.shot) |n| {
            try w.print(" {d}", .{n});
            if (s.of) |o| try w.print("/{d}", .{o});
        }
    }
};

fn field(j: *std.json.Stringify, name: []const u8, v: anytype) Writer.Error!void {
    try j.objectField(name);
    try j.write(v);
}

fn optText(j: *std.json.Stringify, name: []const u8, v: ?[]const u8) Writer.Error!void {
    if (v) |t| try field(j, name, text(t));
}

/// A fraction as `{"value":0.0005,"numerator":1,"denominator":2000}`: exact and convenient.
fn fractionField(j: *std.json.Stringify, name: []const u8, f: Fraction) Writer.Error!void {
    try j.objectField(name);
    try j.write(.{ .value = f.value(), .numerator = f.numerator, .denominator = f.denominator });
}

fn fractions(j: *std.json.Stringify, name: []const u8, fs: [3]Fraction) Writer.Error!void {
    try j.objectField(name);
    try j.beginArray();
    for (fs) |f| try j.write(.{ .value = f.value(), .numerator = f.numerator, .denominator = f.denominator });
    try j.endArray();
}

fn coded(j: *std.json.Stringify, name: []const u8, code: u16, n: ?[]const u8) Writer.Error!void {
    try j.objectField(name);
    try j.beginObject();
    try field(j, "code", code);
    if (n) |v| try field(j, "name", v);
    try j.endObject();
}

// --- Structure ------------------------------------------------------------------------------

/// Tag names for the entries of one IFD.
const Names = *const fn (u16) ?[]const u8;

fn namesOf(comptime Tags: type) Names {
    return struct {
        fn f(t: u16) ?[]const u8 {
            return Tiff.tagName(Tags, t);
        }
    }.f;
}

fn exifNames(t: u16) ?[]const u8 {
    return Tiff.tagName(raw.Exif.tag, t) orelse Tiff.tagName(Tiff.tag, t);
}

fn noNames(_: u16) ?[]const u8 {
    return null;
}

/// Which names an IFD's entries have, from the tag that led to it.
fn mainNames(via: u16) Names {
    return switch (via) {
        0, Tiff.tag.sub_ifds => namesOf(Tiff.tag),
        Tiff.tag.exif_ifd => exifNames,
        Tiff.tag.gps_ifd => namesOf(raw.Exif.gps_tag),
        else => noNames,
    };
}

/// Those of a RAF's sensor data.
fn sensorNames(_: u16) Names {
    return namesOf(raw.Raf.tag);
}

fn makerNames(via: u16) Names {
    const T = olympus.tag;
    return switch (via) {
        0 => namesOf(T.main),
        T.main.equipment => namesOf(T.equipment),
        T.main.camera_settings => namesOf(T.camera_settings),
        T.main.raw_development, T.main.raw_development2 => namesOf(T.raw_development),
        T.main.image_processing => namesOf(T.image_processing),
        T.main.focus_info => namesOf(T.focus_info),
        else => noNames,
    };
}

/// One tree of IFDs to print: the file's, or a maker note's.
const Tree = struct {
    tiff: Tiff,
    /// Added to offsets so that they are offsets in the file.
    base: u64,
    /// Path prefix ("" or "maker_note/").
    prefix: []const u8,
    names: *const fn (u16) Names,
    /// Names of the pointer tags of the parent IFDs.
    pointer_names: Names,
    options: Tiff.WalkOptions,
};

fn fileTree(m: raw.Metadata) Tree {
    return .{ .tiff = m.tiff, .base = if (m.cr3) |c| c.offsetOf(m.tiff.src) else if (m.raf) |r| r.offsetOf(m.tiff.src) else 0, .prefix = "", .names = mainNames, .pointer_names = namesOf(Tiff.tag), .options = .{} };
}

fn noteTree(note: olympus.MakerNote) Tree {
    return .{ .tiff = note.tiff, .base = note.base, .prefix = "maker_note/", .names = makerNames, .pointer_names = namesOf(olympus.tag.main), .options = .{ .child_tags = &olympus.child_tags } };
}

/// The container's name in the structure.
fn ownContainer(m: raw.Metadata) []const u8 {
    return if (m.cr3 != null) "CR3" else if (m.raf != null) "RAF" else containerName(m.tiff.kind);
}

/// A part of a CR3 or of a RAF that is a TIFF of its own, besides the main one.
const Part = struct { name: []const u8, tree: Tree };

fn partsOf(m: raw.Metadata, buf: *[4]Part) []const Part {
    if (m.raf) |r| {
        const f = r.frame orelse return &.{};
        buf[0] = .{ .name = "sensor_data", .tree = .{ .tiff = f.tiff, .base = r.offsetOf(f.tiff.src), .prefix = "", .names = sensorNames, .pointer_names = namesOf(raw.Raf.tag), .options = .{ .child_tags = &.{raw.Raf.tag.directory}, .follow_next = false } } };
        return buf[0..1];
    }
    const c = m.cr3 orelse return &.{};
    const of = struct {
        fn exif(_: u16) Names {
            return mainNames(Tiff.tag.exif_ifd);
        }
        fn gps(_: u16) Names {
            return mainNames(Tiff.tag.gps_ifd);
        }
        fn none(_: u16) Names {
            return noNames;
        }
    };
    var n: usize = 0;
    for ([4]?Tiff.Ifd{ c.exif, c.note, c.gps, c.colors }, [4][]const u8{ "exif", "maker_note", "gps", "color_table" }, [4]*const fn (u16) Names{ &of.exif, &of.none, &of.gps, &of.none }) |maybe, name, names| if (maybe) |ifd| {
        buf[n] = .{ .name = name, .tree = .{ .tiff = ifd.tiff, .base = c.offsetOf(ifd.tiff.src), .prefix = "", .names = names, .pointer_names = namesOf(Tiff.tag), .options = .{ .follow_next = false } } };
        n += 1;
    };
    return buf[0..n];
}

fn add(total: *Tiff.WalkResult, r: Tiff.WalkResult) void {
    total.visited +|= r.visited;
    total.revisits +|= r.revisits;
    total.invalid +|= r.invalid;
    total.cut +|= r.cut;
}

/// The path of an IFD ("IFD0/exif_ifd", "IFD0/sub_ifds[1]", "IFD1"), built as the walk goes
/// down: `walk` visits depth-first, so the labels of the ancestors are those last set.
const Path = struct {
    labels: [core.limits.max_ifd_depth + 1][40]u8 = undefined,
    lens: [core.limits.max_ifd_depth + 1]usize = @splat(0),

    fn set(p: *Path, tree: Tree, place: Tiff.Place) void {
        var w: Writer = .fixed(&p.labels[place.depth]);
        if (place.via == 0) {
            w.print("IFD{d}", .{place.index}) catch {};
        } else {
            if (tree.pointer_names(place.via)) |n| w.writeAll(n) catch {} else w.print("0x{x:0>4}", .{place.via}) catch {};
            if (place.via == Tiff.tag.sub_ifds and tree.prefix.len == 0) w.print("[{d}]", .{place.pointer}) catch {};
            if (place.index > 0) w.print(".next{d}", .{place.index}) catch {};
        }
        p.lens[place.depth] = w.end;
    }

    fn write(p: *const Path, w: *Writer, prefix: []const u8, depth: u8) Writer.Error!void {
        try w.writeAll(prefix);
        for (0..@as(usize, depth) + 1) |d| {
            if (d > 0) try w.writeByte('/');
            try w.writeAll(p.labels[d][0..p.lens[d]]);
        }
    }
};

/// Every IFD and entry, with offsets and the anomalies found, as text.
pub fn structureText(w: *Writer, m: raw.Metadata) Writer.Error!void {
    try w.print("{s}, {s}-endian, first IFD at 0x{x}\n", .{ ownContainer(m), @tagName(m.tiff.endian), fileTree(m).base + m.tiff.first_ifd });
    var first: core.Diagnostic = .{ .reason = "" };
    var total: Tiff.WalkResult = try textTree(w, fileTree(m), &first);
    if (m.olympus_note) |note| {
        try w.print("\nmaker_note: {s}, at 0x{x}, {s}-endian\n", .{ @tagName(note.style), note.base, @tagName(note.tiff.endian) });
        const r = try textTree(w, noteTree(note), if (total.clean()) &first else null);
        add(&total, r);
    }
    var parts: [4]Part = undefined;
    for (partsOf(m, &parts)) |p| {
        try w.print("\n{s}: at 0x{x}, {s}-endian\n", .{ p.name, p.tree.base, @tagName(p.tree.tiff.endian) });
        add(&total, try textTree(w, p.tree, if (total.clean()) &first else null));
    }
    if (m.maker_note_problem) |d| try w.print("\nmaker note unreadable: {f}\n", .{d});
    if (total.clean()) {
        try w.print("\n{d} IFDs, no anomalies\n", .{total.visited});
    } else {
        try w.print("\n{d} IFDs; anomalies: {d} reached twice, {d} invalid, {d} cut by limits; first: {f}\n", .{ total.visited, total.revisits, total.invalid, total.cut, first });
    }
}

fn textTree(w: *Writer, tree: Tree, diag: ?*core.Diagnostic) Writer.Error!Tiff.WalkResult {
    const Printer = struct {
        w: *Writer,
        tree: Tree,
        path: Path = .{},
        failed: ?Writer.Error = null,

        pub fn visit(p: *@This(), ifd: Tiff.Ifd, place: Tiff.Place) void {
            p.print(ifd, place) catch |err| {
                p.failed = err;
            };
        }

        fn print(p: *@This(), ifd: Tiff.Ifd, place: Tiff.Place) Writer.Error!void {
            if (p.failed != null) return;
            p.path.set(p.tree, place);
            try p.path.write(p.w, p.tree.prefix, place.depth);
            try p.w.print(" at 0x{x}: {d} {s}", .{ p.tree.base + ifd.offset, ifd.len(), if (ifd.len() == 1) "entry" else "entries" });
            if (ifd.next_cut) try p.w.writeAll(", data ends before the next-IFD link");
            try p.w.writeByte('\n');
            const names = p.tree.names(place.via);
            for (0..ifd.len()) |k| {
                const e = ifd.entry(@intCast(k));
                try p.w.print("  0x{x:0>4} {s:<28} {s:<9} {d:>7}  ", .{ e.tag, names(e.tag) orelse "", Tiff.typeName(e.type) orelse "?", e.count });
                try writeValueText(p.w, ifd, e);
                if (!e.isInline() and e.byteLen() != null) try p.w.print("  @0x{x}", .{p.tree.base +| e.offset});
                try p.w.writeByte('\n');
            }
        }
    };
    var printer: Printer = .{ .w = w, .tree = tree };
    const r = tree.tiff.walk(&printer, tree.options, diag);
    if (printer.failed) |err| return err;
    return r;
}

/// How many values an entry shows.
const shown_values = 8;
/// How many characters of a text an entry shows.
const shown_text = 48;

fn writeValueText(w: *Writer, ifd: Tiff.Ifd, e: Tiff.Entry) Writer.Error!void {
    if (e.type.size() == 0) return w.writeAll("(unknown type)");
    // Only what is shown is read: an entry may hold megabytes.
    const shown_bytes: u64 = if (e.type == .ascii) shown_text + 1 else shown_values * e.type.size();
    const data = ifd.prefix(e, shown_bytes) orelse return w.writeAll("(data outside the file)");
    switch (e.type) {
        .ascii => {
            const end = std.mem.indexOfScalar(u8, data, 0) orelse data.len;
            const cut = @min(end, shown_text);
            return w.print("\"{f}{s}\"", .{ text(data[0..cut]), if (cut < end) "…" else "" });
        },
        .undef, .byte => if (e.count > shown_values) return w.print("{d} bytes", .{e.count}),
        else => {},
    }
    const n: usize = @intCast(@min(e.count, shown_values));
    for (0..n) |k| {
        if (k > 0) try w.writeByte(' ');
        try writeOne(w, ifd.tiff.endian, e.type, data, k);
    }
    if (e.count > shown_values) try w.writeAll(" …");
}

fn writeOne(w: *Writer, endian: std.builtin.Endian, t: Tiff.Type, data: []const u8, k: usize) Writer.Error!void {
    const size = t.size();
    const one = data[k * size ..][0..size];
    switch (t) {
        .rational => try w.print("{d}/{d}", .{ std.mem.readInt(u32, one[0..4], endian), std.mem.readInt(u32, one[4..8], endian) }),
        .srational => try w.print("{d}/{d}", .{ std.mem.readInt(i32, one[0..4], endian), std.mem.readInt(i32, one[4..8], endian) }),
        .float => try w.print("{d}", .{@as(f32, @bitCast(std.mem.readInt(u32, one[0..4], endian)))}),
        .double => try w.print("{d}", .{@as(f64, @bitCast(std.mem.readInt(u64, one[0..8], endian)))}),
        .sbyte => try w.print("{d}", .{@as(i8, @bitCast(one[0]))}),
        .sshort => try w.print("{d}", .{std.mem.readInt(i16, one[0..2], endian)}),
        .slong => try w.print("{d}", .{std.mem.readInt(i32, one[0..4], endian)}),
        .slong8 => try w.print("{d}", .{std.mem.readInt(i64, one[0..8], endian)}),
        else => try w.print("{d}", .{switch (size) {
            1 => @as(u64, one[0]),
            2 => std.mem.readInt(u16, one[0..2], endian),
            4 => std.mem.readInt(u32, one[0..4], endian),
            else => std.mem.readInt(u64, one[0..8], endian),
        }}),
    }
}

/// `structureText` as one JSON object and a newline.
pub fn structureJson(out: *Writer, m: raw.Metadata) Writer.Error!void {
    var j: std.json.Stringify = .{ .writer = out, .options = .{ .emit_nonportable_numbers_as_strings = true, .emit_null_optional_fields = false } };
    try j.beginObject();
    try j.objectField("container");
    try j.write(.{ .kind = ownContainer(m), .byte_order = @tagName(m.tiff.endian), .first_ifd = fileTree(m).base + m.tiff.first_ifd });
    var first: core.Diagnostic = .{ .reason = "" };
    try j.objectField("ifds");
    var total = try jsonTree(&j, fileTree(m), &first);
    if (m.olympus_note) |note| {
        try j.objectField("maker_note");
        try j.beginObject();
        try field(&j, "style", @tagName(note.style));
        try field(&j, "offset", note.base);
        try field(&j, "byte_order", @tagName(note.tiff.endian));
        try j.objectField("ifds");
        const r = try jsonTree(&j, noteTree(note), if (total.clean()) &first else null);
        try j.endObject();
        add(&total, r);
    }
    var parts: [4]Part = undefined;
    for (partsOf(m, &parts)) |p| {
        try j.objectField(p.name);
        try j.beginObject();
        try field(&j, "offset", p.tree.base);
        try field(&j, "byte_order", @tagName(p.tree.tiff.endian));
        try j.objectField("ifds");
        add(&total, try jsonTree(&j, p.tree, if (total.clean()) &first else null));
        try j.endObject();
    }
    if (m.maker_note_problem) |d| try field(&j, "maker_note_problem", d);
    try j.objectField("anomalies");
    try j.beginObject();
    try field(&j, "reached_twice", total.revisits);
    try field(&j, "invalid", total.invalid);
    try field(&j, "cut_by_limits", total.cut);
    if (!total.clean()) try field(&j, "first", first);
    try j.endObject();
    try j.endObject();
    try out.writeByte('\n');
}

fn jsonTree(out: *std.json.Stringify, tree: Tree, diag: ?*core.Diagnostic) Writer.Error!Tiff.WalkResult {
    const Printer = struct {
        j: *std.json.Stringify,
        tree: Tree,
        path: Path = .{},
        failed: ?Writer.Error = null,

        pub fn visit(p: *@This(), ifd: Tiff.Ifd, place: Tiff.Place) void {
            p.print(ifd, place) catch |err| {
                p.failed = err;
            };
        }

        fn print(p: *@This(), ifd: Tiff.Ifd, place: Tiff.Place) Writer.Error!void {
            if (p.failed != null) return;
            const j = p.j;
            p.path.set(p.tree, place);
            var buf: [256]u8 = undefined;
            var pw: Writer = .fixed(&buf);
            p.path.write(&pw, p.tree.prefix, place.depth) catch {};
            try j.beginObject();
            try field(j, "path", pw.buffered());
            try field(j, "offset", p.tree.base + ifd.offset);
            try field(j, "next", if (ifd.next == 0) 0 else p.tree.base +| ifd.next);
            if (ifd.next_cut) try field(j, "next_cut", true);
            try j.objectField("entries");
            try j.beginArray();
            const names = p.tree.names(place.via);
            for (0..ifd.len()) |k| {
                const e = ifd.entry(@intCast(k));
                try j.beginObject();
                try field(j, "tag", e.tag);
                if (names(e.tag)) |n| try field(j, "name", n);
                try field(j, "type", Tiff.typeName(e.type) orelse "unknown");
                if (Tiff.typeName(e.type) == null) try field(j, "type_code", @backingInt(e.type));
                try field(j, "count", e.count);
                if (e.byteLen()) |n| {
                    try field(j, "size", n);
                    if (!e.isInline()) try field(j, "offset", p.tree.base +| e.offset);
                }
                try writeValueJson(j, ifd, e);
                try j.endObject();
            }
            try j.endArray();
            try j.endObject();
        }
    };
    try out.beginArray();
    var printer: Printer = .{ .j = out, .tree = tree };
    const r = tree.tiff.walk(&printer, tree.options, diag);
    if (printer.failed) |err| return err;
    try out.endArray();
    return r;
}

/// JSON values of an entry: `text` for ASCII, `values` (at most 16) for numbers, nothing
/// for bytes, or `outside_file`.
fn writeValueJson(j: *std.json.Stringify, ifd: Tiff.Ifd, e: Tiff.Entry) Writer.Error!void {
    if (e.type.size() == 0) return;
    const max_text = 1024;
    const max_values = 16;
    const data = ifd.prefix(e, if (e.type == .ascii) max_text else max_values * e.type.size()) orelse return field(j, "outside_file", true);
    switch (e.type) {
        .ascii => {
            const end = std.mem.indexOfScalar(u8, data, 0) orelse data.len;
            return field(j, "text", text(data[0..end]));
        },
        .undef, .byte => if (e.count > max_values) return,
        else => {},
    }
    try j.objectField("values");
    try j.beginArray();
    const reals: Tiff.Reals = .{ .data = data, .type = e.type, .endian = ifd.tiff.endian };
    for (0..@intCast(@min(e.count, max_values))) |k| {
        if (e.type == .rational or e.type == .srational or e.type == .float or e.type == .double) {
            const v = reals.get(k);
            if (std.math.isFinite(v)) try j.write(v) else try j.write(null);
        } else {
            var buf: [24]u8 = undefined;
            var w: Writer = .fixed(&buf);
            writeOne(&w, ifd.tiff.endian, e.type, data, k) catch unreachable;
            try j.print("{s}", .{w.buffered()});
        }
    }
    try j.endArray();
}

test {
    _ = @import("tests/describe_test.zig");
    _ = Facts;
}
