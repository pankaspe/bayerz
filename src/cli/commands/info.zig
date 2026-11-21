//! `bayerz info`: what a RAW file says about itself, without decoding pixels. `--structure`
//! shows the IFD tree instead: every IFD and entry with offsets, and the anomalies found.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const cli = @import("../root.zig");
const Writer = std.Io.Writer;
const Tiff = raw.Tiff;
const Fraction = Tiff.Fraction;
const olympus = raw.olympus;

/// The `info` command.
pub const command: cli.commands.Command = .{
    .name = "info",
    .summary = "show what a RAW file says about itself",
    .usage = "FILE [--structure]",
    .description = "Camera, lens, exposure, as-shot white balance and the maker note's values. " ++
        "--structure lists every IFD and entry with its offset, and the anomalies found " ++
        "(loops, broken links): a tool to inspect a file, not to judge its safety.",
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var path: ?[]const u8 = null;
    var structure = false;
    for (ctx.args) |arg| {
        if (std.mem.eql(u8, arg, "--structure")) {
            structure = true;
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "info: unknown option '{s}'", .{arg});
        } else if (path == null) {
            path = arg;
        } else return ctx.fail(.usage, "info takes one file", .{});
    }
    const file = path orelse return ctx.fail(.usage, "info: missing FILE", .{});

    // Only the parts of the file the metadata lives in are read.
    const handle = std.Io.Dir.cwd().openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return ctx.fail(.failure, "{s}: no such file", .{file}),
        else => return ctx.fail(.failure, "{s}: cannot open ({t})", .{ file, err }),
    };
    defer handle.close(ctx.io);
    var paged = raw.PagedFile.init(ctx.gpa, ctx.io, handle) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileTooLarge => return ctx.fail(.unsupported, "{s}: larger than {d} MiB", .{ file, core.limits.max_file_size >> 20 }),
        else => return ctx.fail(.failure, "{s}: cannot read ({t})", .{ file, err }),
    };
    defer paged.deinit(ctx.gpa);
    const src = paged.source();

    var diag: core.Diagnostic = .{ .reason = "" };
    const m = raw.Metadata.read(src, &diag) catch |err| {
        if (paged.read_failed) return ctx.fail(.failure, "{s}: read error", .{file});
        return switch (err) {
            error.NotTiff => ctx.fail(.unsupported, "{s}: not a format Bayerz reads yet: {f}", .{ file, diag }),
            error.InvalidIfd => ctx.fail(.invalid_input, "{s}: damaged: {f}", .{ file, diag }),
        };
    };
    // Values are read while the output is written: it is kept until it is known that every
    // read succeeded, so a read error never leaves half an answer (or two JSON documents).
    var buf: Writer.Allocating = .init(ctx.gpa);
    defer buf.deinit();
    const w = &buf.writer;
    const written = if (structure)
        (if (ctx.json) structureJson(w, m) else structureText(w, m))
    else
        (if (ctx.json) summaryJson(w, file, src.len(), m) else summaryText(w, file, src.len(), m));
    written catch return error.OutOfMemory; // the only way writing to memory fails
    if (paged.read_failed) return ctx.fail(.failure, "{s}: read error", .{file});
    try ctx.out.writeAll(buf.written());
    return .ok;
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

fn summaryText(w: *Writer, file: []const u8, size: u64, m: raw.Metadata) Writer.Error!void {
    const e = m.exif;
    const s: olympus.Summary = if (m.olympus_note) |n| n.summary() else .{};
    try row(w, "File", "{f}", .{text(file)});
    try row(w, "Format", "{s}, {s}-endian, {d} bytes", .{ containerName(m.tiff.kind), @tagName(m.tiff.endian), size });
    if (e.make != null or e.model != null) {
        try w.print("{s:<15}", .{"Camera"});
        if (e.make) |v| try w.print("{f}", .{text(v)});
        if (e.model) |v| try w.print("{s}{f}", .{ if (e.make != null) " " else "", text(v) });
        if (s.serial_number orelse e.body_serial_number) |v| try w.print(", serial {f}", .{text(v)});
        try w.writeByte('\n');
    }
    if (e.software) |v| try row(w, "Software", "{f}", .{text(v)});
    if (s.lens_model orelse e.lens_model) |v| {
        try w.print("{s:<15}{f}", .{ "Lens", text(v) });
        if (s.lens_serial_number orelse e.lens_serial_number) |sn| try w.print(", serial {f}", .{text(sn)});
        try w.writeByte('\n');
    }
    if (e.date_time_original) |v| {
        try w.print("{s:<15}{f}", .{ "Taken", text(v) });
        if (e.offset_time_original) |o| try w.print(" {f}", .{text(o)});
        try w.writeByte('\n');
    }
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
    if (e.orientation) |v| try row(w, "Orientation", "{s}", .{label(&orientations, v) orelse "unknown"});
    if (s.black_levels) |b| try row(w, "Black levels", "{d} {d} {d} {d}", .{ b[0], b[1], b[2], b[3] });
    if (s.crop) |c| try row(w, "Image area", "{d} × {d} at ({d}, {d})", .{ c.width, c.height, c.left, c.top });
    if (s.color_matrix) |c| try row(w, "Colour matrix", "{d} {d} {d} / {d} {d} {d} / {d} {d} {d} (÷256)", .{ c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8] });
    if (s.preview) |p| try row(w, "Preview", "JPEG, {d} bytes at 0x{x}", .{ p.length, p.offset });
    if (m.maker_note_problem) |d| try row(w, "Warning", "maker note unreadable: {f}", .{d});
}

fn row(w: *Writer, name: []const u8, comptime fmt: []const u8, args: anytype) Writer.Error!void {
    try w.print("{s:<15}" ++ fmt ++ "\n", .{name} ++ args);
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
const Seconds = struct {
    f: Fraction,
    pub fn format(s: Seconds, w: *Writer) Writer.Error!void {
        const n = s.f.numerator;
        const d = s.f.denominator;
        if (n <= 0 or d <= 0) return w.print("{d}/{d}", .{ n, d });
        if (@rem(d, n) == 0) {
            const q = @divExact(d, n);
            return if (q == 1) w.writeAll("1 s") else w.print("1/{d} s", .{q});
        }
        return w.print("{d} s", .{s.f.value()});
    }
};

/// "+0.7 EV", "0 EV".
const Ev = struct {
    f: Fraction,
    pub fn format(e: Ev, w: *Writer) Writer.Error!void {
        const v = e.f.value();
        if (v == 0) return w.writeAll("0 EV");
        return w.print("{s}{d:.1} EV", .{ if (v > 0) "+" else "", v });
    }
};

/// "25 mm", "12.5 mm".
const Millimetres = struct {
    f: Fraction,
    pub fn format(m: Millimetres, w: *Writer) Writer.Error!void {
        const v = m.f.value();
        if (v == @round(v)) return w.print("{d:.0} mm", .{v});
        return w.print("{d:.1} mm", .{v});
    }
};

fn summaryJson(out: *Writer, file: []const u8, size: u64, m: raw.Metadata) Writer.Error!void {
    const e = m.exif;
    const s: olympus.Summary = if (m.olympus_note) |n| n.summary() else .{};
    var j: std.json.Stringify = .{ .writer = out, .options = .{ .emit_nonportable_numbers_as_strings = true, .emit_null_optional_fields = false } };
    try j.beginObject();
    try field(&j, "file", text(file));
    try j.objectField("format");
    try j.write(.{ .container = containerName(m.tiff.kind), .byte_order = @tagName(m.tiff.endian), .size = size });

    try j.objectField("camera");
    try j.beginObject();
    try optText(&j, "make", e.make);
    try optText(&j, "model", e.model);
    try optText(&j, "serial_number", s.serial_number orelse e.body_serial_number);
    try optText(&j, "software", e.software);
    try j.endObject();

    try j.objectField("lens");
    try j.beginObject();
    try optText(&j, "make", e.lens_make);
    try optText(&j, "model", s.lens_model orelse e.lens_model);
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
    if (e.orientation) |v| try coded(&j, "orientation", v, label(&orientations, v));
    try j.endObject();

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
        if (s.preview) |p| try field(&j, "preview_jpeg", p);
        try j.endObject();
    }
    if (m.maker_note_problem) |d| {
        try j.objectField("warnings");
        try j.beginArray();
        try j.write(.{ .what = "maker note unreadable", .diagnostic = d });
        try j.endArray();
    }
    try j.endObject();
    try out.writeByte('\n');
}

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

fn coded(j: *std.json.Stringify, name: []const u8, code: u16, n: ?[]const u8) Writer.Error!void {
    try j.objectField(name);
    try j.beginObject();
    try field(j, "code", code);
    if (n) |v| try field(j, "name", v);
    try j.endObject();
}

// --- Text from the file -------------------------------------------------------------------

/// Bytes from a file or the command line, written as valid UTF-8 without control characters
/// (U+FFFD instead): a crafted file must not drive the terminal, nor break the JSON.
const Text = struct {
    bytes: []const u8,

    pub fn format(t: Text, w: *Writer) Writer.Error!void {
        var i: usize = 0;
        while (i < t.bytes.len) {
            const len = std.unicode.utf8ByteSequenceLength(t.bytes[i]) catch 0;
            const ok = len != 0 and i + len <= t.bytes.len;
            const cp: u21 = if (ok) std.unicode.utf8Decode(t.bytes[i..][0..len]) catch 0xFFFD else 0xFFFD;
            const control = cp < 0x20 or cp == 0x7F or (cp >= 0x80 and cp < 0xA0);
            if (ok and cp != 0xFFFD and !control) try w.writeAll(t.bytes[i..][0..len]) else try w.writeAll("\u{FFFD}");
            i += if (ok and cp != 0xFFFD) len else 1;
        }
    }

    /// As a JSON string.
    pub fn jsonStringify(t: Text, j: *std.json.Stringify) Writer.Error!void {
        var buf: [3 * 1024]u8 = undefined;
        var fixed: Writer = .fixed(&buf);
        // Longer texts are cut; texts from files are at most `Exif.max_text` bytes anyway.
        t.format(&fixed) catch {};
        var clean = fixed.buffered();
        while (clean.len > 0 and !std.unicode.utf8ValidateSlice(clean)) clean = clean[0 .. clean.len - 1];
        try j.write(clean);
    }
};

fn text(bytes: []const u8) Text {
    return .{ .bytes = bytes };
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
        else => noNames,
    };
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
    return .{ .tiff = m.tiff, .base = 0, .prefix = "", .names = mainNames, .pointer_names = namesOf(Tiff.tag), .options = .{} };
}

fn noteTree(note: olympus.MakerNote) Tree {
    return .{ .tiff = note.tiff, .base = note.base, .prefix = "maker_note/", .names = makerNames, .pointer_names = namesOf(olympus.tag.main), .options = .{ .child_tags = &olympus.child_tags } };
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

fn structureText(w: *Writer, m: raw.Metadata) Writer.Error!void {
    try w.print("{s}, {s}-endian, first IFD at 0x{x}\n", .{ containerName(m.tiff.kind), @tagName(m.tiff.endian), m.tiff.first_ifd });
    var first: core.Diagnostic = .{ .reason = "" };
    var total: Tiff.WalkResult = try textTree(w, fileTree(m), &first);
    if (m.olympus_note) |note| {
        try w.print("\nmaker_note: {s}, at 0x{x}, {s}-endian\n", .{ @tagName(note.style), note.base, @tagName(note.tiff.endian) });
        const r = try textTree(w, noteTree(note), if (total.clean()) &first else null);
        total.visited += r.visited;
        total.revisits += r.revisits;
        total.invalid += r.invalid;
        total.cut += r.cut;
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
                if (!e.isInline() and e.byteLen() != null) try p.w.print("  @0x{x}", .{p.tree.base + e.offset});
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

fn structureJson(out: *Writer, m: raw.Metadata) Writer.Error!void {
    var j: std.json.Stringify = .{ .writer = out, .options = .{ .emit_nonportable_numbers_as_strings = true, .emit_null_optional_fields = false } };
    try j.beginObject();
    try j.objectField("container");
    try j.write(.{ .kind = containerName(m.tiff.kind), .byte_order = @tagName(m.tiff.endian), .first_ifd = m.tiff.first_ifd });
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
        total.visited += r.visited;
        total.revisits += r.revisits;
        total.invalid += r.invalid;
        total.cut += r.cut;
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
            try field(j, "next", if (ifd.next == 0) 0 else p.tree.base + ifd.next);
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
                    if (!e.isInline()) try field(j, "offset", p.tree.base + e.offset);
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

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;

/// The output of one `bayerz` run.
const Run = struct {
    code: cli.ExitCode,
    out: std.Io.Writer.Allocating,
    err: std.Io.Writer.Allocating,

    fn deinit(r: *Run) void {
        r.out.deinit();
        r.err.deinit();
    }
};

fn runCli(args: []const []const u8) !Run {
    var r: Run = .{ .code = .ok, .out = .init(testing.allocator), .err = .init(testing.allocator) };
    errdefer r.deinit();
    r.code = try cli.run(testing.allocator, testing.io, args, &r.out.writer, &r.err.writer);
    return r;
}

/// A temporary directory with `name` holding `bytes`; `path` is relative to the cwd.
const Fixture = struct {
    tmp: testing.TmpDir,
    path_buf: [128]u8 = undefined,
    path: []const u8 = "",

    fn init(f: *Fixture, name: []const u8, bytes: []const u8) !void {
        f.tmp = testing.tmpDir(.{});
        errdefer f.tmp.cleanup();
        try f.tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = bytes });
        f.path = try std.fmt.bufPrint(&f.path_buf, ".zig-cache/tmp/{s}/{s}", .{ &f.tmp.sub_path, name });
    }

    fn deinit(f: *Fixture) void {
        f.tmp.cleanup();
    }
};

fn om1File(f: *Fixture) !void {
    const bytes = try raw.testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(bytes);
    try f.init("om1.orf", bytes);
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.indexOf(u8, haystack, needle) == null) {
        std.debug.print("missing: \"{s}\"\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedSubstring;
    }
}

test "info: the summary of an OM-1 file, as text" {
    var f: Fixture = .{ .tmp = undefined };
    try om1File(&f);
    defer f.deinit();
    var r = try runCli(&.{ "info", f.path });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    const out = r.out.written();
    try expectContains(out, "Format         ORF, little-endian, ");
    try expectContains(out, "Camera         OM Digital Solutions OM-1, serial BJM000001\n");
    try expectContains(out, "Lens           OLYMPUS M.12-100mm F4.0, serial ACC000001\n");
    try expectContains(out, "Taken          2026:08:31 16:34:10 +01:00\n");
    try expectContains(out, "Exposure       1/2000 s, f/5.6, ISO 200, +0.7 EV, 25 mm\n");
    try expectContains(out, "Program        aperture priority\n");
    try expectContains(out, "Metering       spot\n");
    try expectContains(out, "Flash          did not fire\n");
    try expectContains(out, "White balance  manual; as shot: red ×2.195, blue ×1.844\n");
    try expectContains(out, "Orientation    rotated 270° CW\n");
    try expectContains(out, "Black levels   255 254 254 255\n");
    try expectContains(out, "Image area     5184 × 3888 at (12, 12)\n");
    try expectContains(out, "Colour matrix  380 -96 -28 / -40 344 -48 / 4 -64 316 (÷256)\n");
    try expectContains(out, "Preview        JPEG, ");
    try testing.expectEqualStrings("", r.err.written());
}

test "info: the summary as JSON" {
    var f: Fixture = .{ .tmp = undefined };
    try om1File(&f);
    defer f.deinit();
    var r = try runCli(&.{ "--json", "info", f.path });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    try testing.expectEqualStrings("ORF", root.get("format").?.object.get("container").?.string);
    try testing.expectEqualStrings("OM-1", root.get("camera").?.object.get("model").?.string);
    const capture = root.get("capture").?.object;
    try testing.expectEqual(2000, capture.get("exposure_time_s").?.object.get("denominator").?.integer);
    try testing.expectEqual(200, capture.get("iso").?.integer);
    try testing.expectEqualStrings("spot", capture.get("metering_mode").?.object.get("name").?.string);
    const o = root.get("olympus").?.object;
    try testing.expectEqual(562, o.get("wb_rb_levels").?.array.items[0].integer);
    try testing.expectEqual(-96, o.get("color_matrix_x256").?.array.items[1].integer);
    try testing.expectEqual(5184, o.get("image_area").?.object.get("width").?.integer);
    try testing.expectEqual(null, root.get("warnings"));
    try testing.expectEqualStrings("", r.err.written());
}

test "info --structure: every IFD of the file and of the maker note" {
    var f: Fixture = .{ .tmp = undefined };
    try om1File(&f);
    defer f.deinit();
    var r = try runCli(&.{ "info", "--structure", f.path });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    const out = r.out.written();
    try expectContains(out, "ORF, little-endian, first IFD at 0x");
    try expectContains(out, "\nIFD0 at 0x");
    try expectContains(out, "\nIFD0/exif_ifd at 0x");
    try expectContains(out, "  0x010f make                         ASCII          21  \"OM Digital Solutions\"  @0x");
    try expectContains(out, "\nmaker_note: om_system, at 0x");
    try expectContains(out, "\nmaker_note/IFD0/image_processing at 0x");
    try expectContains(out, "  0x0100 wb_rb_levels                 SHORT           4  562 472 256 256  @0x");
    try expectContains(out, "\n6 IFDs, no anomalies\n");

    var j = try runCli(&.{ "info", "--structure", "--json", f.path });
    defer j.deinit();
    try testing.expectEqual(.ok, j.code);
    const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, j.out.written(), .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    try testing.expectEqual(2, root.get("ifds").?.array.items.len);
    const note = root.get("maker_note").?.object;
    try testing.expectEqual(4, note.get("ifds").?.array.items.len);
    const ip = note.get("ifds").?.array.items[3].object;
    try testing.expectEqualStrings("maker_note/IFD0/image_processing", ip.get("path").?.string);
    const cm = ip.get("entries").?.array.items[1].object;
    try testing.expectEqualStrings("color_matrix", cm.get("name").?.string);
    try testing.expectEqual(65440, cm.get("values").?.array.items[1].integer); // as stored
    try testing.expectEqual(0, root.get("anomalies").?.object.get("invalid").?.integer);
}

test "info: anomalies in the structure are counted and described" {
    // IFD0 whose next link points back at itself.
    var b: raw.testing.TiffBuilder = try .init(testing.allocator, .little, false);
    defer b.deinit();
    const at = try b.ifd(&.{.{ .tag = Tiff.tag.model, .value = .{ .ascii = "X\x00" } }});
    b.setNext(at, at);
    b.setFirstIfd(at);
    const bytes = try b.finish();
    defer testing.allocator.free(bytes);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("loop.tif", bytes);
    defer f.deinit();
    var r = try runCli(&.{ "info", "--structure", f.path });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), "1 IFDs; anomalies: 1 reached twice, 0 invalid, 0 cut by limits; first: ifd reached twice (at offset 0x8)\n");
}

test "info: errors and their exit codes" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("photo.raf", "FUJIFILMCCD-RAW 0201FF383501");
    defer f.deinit();
    var r = try runCli(&.{ "info", f.path });
    try testing.expectEqual(.unsupported, r.code);
    try expectContains(r.err.written(), "not a format Bayerz reads yet: no tiff byte order mark (at offset 0x0)");
    r.deinit();

    var damaged: Fixture = .{ .tmp = undefined };
    try damaged.init("damaged.orf", "IIRO\x08\x00\x00\x00\x00\x00");
    defer damaged.deinit();
    r = try runCli(&.{ "--json", "info", damaged.path });
    try testing.expectEqual(.invalid_input, r.code);
    try expectContains(r.out.written(), "\"code\":\"invalid_input\"");
    try expectContains(r.out.written(), "ifd has no entries");
    try testing.expectEqualStrings("", r.err.written());
    r.deinit();

    r = try runCli(&.{ "info", "/nonexistent/x.orf" });
    try testing.expectEqual(.failure, r.code);
    try expectContains(r.err.written(), "no such file");
    r.deinit();

    for ([_][]const []const u8{ &.{"info"}, &.{ "info", "a", "b" }, &.{ "info", "--bogus", "a" } }) |args| {
        r = try runCli(args);
        try testing.expectEqual(.usage, r.code);
        r.deinit();
    }
}

test "info: text from the file cannot drive the terminal or break the JSON" {
    var b: raw.testing.TiffBuilder = try .init(testing.allocator, .little, false);
    defer b.deinit();
    const at = try b.ifd(&.{
        .{ .tag = Tiff.tag.make, .value = .{ .ascii = "\x1b[31mRed\x9b\xff\xc3\x00" } },
        .{ .tag = Tiff.tag.model, .value = .{ .ascii = "\xc2\x9b2J\x7f\x00" } }, // U+009B is a CSI
    });
    b.setFirstIfd(at);
    const bytes = try b.finish();
    defer testing.allocator.free(bytes);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("evil.tif", bytes);
    defer f.deinit();

    var r = try runCli(&.{ "info", f.path });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), "Camera         \u{FFFD}[31mRed\u{FFFD}\u{FFFD}\u{FFFD} \u{FFFD}2J\u{FFFD}\n");
    try testing.expect(std.mem.indexOfAny(u8, r.out.written(), "\x1b\x7f") == null);

    var j = try runCli(&.{ "--json", "info", "--structure", f.path });
    defer j.deinit();
    try testing.expect(std.unicode.utf8ValidateSlice(j.out.written()));
    const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, j.out.written(), .{});
    parsed.deinit();
    var s = try runCli(&.{ "--json", "info", f.path });
    defer s.deinit();
    const p2 = try std.json.parseFromSlice(std.json.Value, testing.allocator, s.out.written(), .{});
    defer p2.deinit();
    try testing.expectEqualStrings("\u{FFFD}[31mRed\u{FFFD}\u{FFFD}\u{FFFD}", p2.value.object.get("camera").?.object.get("make").?.string);
}

test "info: out of memory at any point is reported, nothing leaks" {
    var f: Fixture = .{ .tmp = undefined };
    try om1File(&f);
    defer f.deinit();
    var fail_index: usize = 0;
    while (true) : (fail_index += 1) {
        var failing: std.testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = fail_index });
        var out: std.Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        var err: std.Io.Writer.Allocating = .init(testing.allocator);
        defer err.deinit();
        const code = try cli.run(failing.allocator(), testing.io, &.{ "info", f.path }, &out.writer, &err.writer);
        if (!failing.has_induced_failure) {
            try testing.expectEqual(.ok, code);
            break;
        }
        try testing.expectEqual(.failure, code);
        try testing.expectEqualStrings("bayerz: out of memory\n", err.written());
    }
}
