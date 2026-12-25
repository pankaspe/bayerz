//! `bayerz info`: what a RAW file says about itself, without decoding pixels. `--structure`
//! shows the IFD tree instead: every IFD and entry with offsets, and the anomalies found.

const std = @import("std");
const raw = @import("bz_raw");
const describe = @import("bz_describe");
const cli = @import("../root.zig");
const reading = @import("../reading.zig");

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

    const handle = std.Io.Dir.cwd().openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return ctx.fail(.failure, "{s}: no such file", .{file}),
        else => return ctx.fail(.failure, "{s}: cannot open ({t})", .{ file, err }),
    };
    defer handle.close(ctx.io);

    // The helper parses the file and writes the description; it arrives checked.
    var report: reading.Report = .{};
    var doc = reading.describe(ctx, handle, .{ .structure = structure, .json = ctx.json }, &report) catch |err|
        return reading.fail(ctx, file, err, report.diagnostic);
    defer doc.deinit(ctx.gpa);
    // The file's name is ours to add: the helper never sees it.
    if (structure) {
        try ctx.out.writeAll(doc.bytes);
    } else if (ctx.json) {
        try describe.withFile(ctx.out, file, doc.bytes);
    } else {
        try describe.fileRow(ctx.out, file);
        try ctx.out.writeAll(doc.bytes);
    }
    return .ok;
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const Tiff = raw.Tiff;

const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;
const om1File = cli_testing.om1File;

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
    try expectContains(out, "Previews       JPEG 3200 × 2400, ");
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
    const preview = root.get("previews").?.array.items[0].object;
    try testing.expectEqual(3200, preview.get("width").?.integer);
    try testing.expectEqual(2400, preview.get("height").?.integer);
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
    const cm = ip.get("entries").?.array.items[6].object;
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
    var tiff: raw.testing.TiffBuilder = try .init(testing.allocator, .big, false);
    defer tiff.deinit();
    tiff.setFirstIfd(try tiff.ifd(&.{
        .{ .tag = Tiff.tag.make, .value = .{ .ascii = "Minolta Co., Ltd.\x00" } },
        .{ .tag = Tiff.tag.model, .value = .{ .ascii = "DiMAGE 7\x00" } },
    }));
    const inner = try tiff.finish();
    defer testing.allocator.free(inner);
    const mrw = try std.mem.concat(testing.allocator, u8, &.{ "\x00MRM\x00\x00\x00\x00\x00TTW\x00\x00\x00", &.{@intCast(inner.len)}, inner });
    defer testing.allocator.free(mrw);
    try f.init("photo.mrw", mrw);
    defer f.deinit();
    // What it is, though not read yet; its tree cannot be shown.
    var r = try runCli(&.{ "info", f.path });
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), "\nCamera         Minolta Co., Ltd. DiMAGE 7\nWarning        format not read yet (ORF, RW2, ARW, CR2, CR3, NEF, PEF, SRW, RAF and DNG are)\n");
    r.deinit();
    r = try runCli(&.{ "--json", "info", f.path });
    try expectContains(r.out.written(), "\"camera\":{\"make\":\"Minolta Co., Ltd.\",\"model\":\"DiMAGE 7\"}");
    r.deinit();
    r = try runCli(&.{ "info", "--structure", f.path });
    try testing.expectEqual(.unsupported, r.code);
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
        const code = try cli.run(failing.allocator(), testing.io, .{ .decoder = .in_process }, &.{ "info", f.path }, &out.writer, &err.writer);
        if (!failing.has_induced_failure) {
            try testing.expectEqual(.ok, code);
            break;
        }
        try testing.expectEqual(.failure, code);
        try testing.expectEqualStrings("bayerz: out of memory\n", err.written());
    }
}
