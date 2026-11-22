//! `bayerz render`: develops a RAW file to a PNG, TIFF or JPEG with the default look: white
//! balance as shot, demosaic, camera colour to linear Rec.2020, AgX to sRGB. The CPU
//! reference chain; the file is decoded in the sandboxed helper like every other command.

const std = @import("std");
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const reading = @import("../reading.zig");
const cli = @import("../root.zig");

/// The `render` command.
pub const command: cli.commands.Command = .{
    .name = "render",
    .summary = "develop a RAW file to a PNG, TIFF or JPEG",
    .usage = "FILE -o OUT [--format png|tiff|jpeg] [--depth 8|16] [--quality 1-100] [--ev STOPS]",
    .description = "Develops the picture the camera meant (its crop) with the default look: " ++
        "white balance as shot, demosaic, camera colour to linear Rec.2020, AgX tone mapping " ++
        "to sRGB. The format follows OUT's extension (.png, .tif, .tiff, .jpg, .jpeg) unless " ++
        "--format says otherwise. --depth is 8 or 16 bits (16 by default for TIFF, else 8; " ++
        "JPEG is always 8). --quality is JPEG's, 90 by default. --ev changes the exposure by " ++
        "that many stops (-10 to 10) before tone mapping. The result is marked sRGB where the " ++
        "format has a way to say so (PNG). OUT is replaced only once it is complete; it may " ++
        "not be FILE itself. Files with no colour matrix, linear raw and patterns that are " ++
        "not Bayer are not supported yet.",
    .run = run,
};

const Format = enum { png, tiff, jpeg };

fn formatOfExtension(path: []const u8) ?Format {
    const ext = std.fs.path.extension(path);
    inline for (.{ .{ ".png", Format.png }, .{ ".tif", Format.tiff }, .{ ".tiff", Format.tiff }, .{ ".jpg", Format.jpeg }, .{ ".jpeg", Format.jpeg } }) |e| {
        if (std.ascii.eqlIgnoreCase(ext, e[0])) return e[1];
    }
    return null;
}

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var path: ?[]const u8 = null;
    var out_path: ?[]const u8 = null;
    var format: ?Format = null;
    var depth: ?codec.Raster.Depth = null;
    var quality: u8 = 90;
    var ev: f32 = 0;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "-o") or std.mem.eql(u8, arg, "--format") or std.mem.eql(u8, arg, "--depth") or
            std.mem.eql(u8, arg, "--quality") or std.mem.eql(u8, arg, "--ev"))
        {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "render: {s} needs a value", .{arg});
            const value = ctx.args[k];
            if (std.mem.eql(u8, arg, "-o")) {
                out_path = value;
            } else if (std.mem.eql(u8, arg, "--format")) {
                format = std.meta.stringToEnum(Format, value) orelse
                    return ctx.fail(.usage, "render: --format is png, tiff or jpeg, not '{s}'", .{value});
            } else if (std.mem.eql(u8, arg, "--depth")) {
                depth = if (std.mem.eql(u8, value, "8")) .@"8" else if (std.mem.eql(u8, value, "16")) .@"16" else return ctx.fail(.usage, "render: --depth is 8 or 16, not '{s}'", .{value});
            } else if (std.mem.eql(u8, arg, "--quality")) {
                quality = std.fmt.parseInt(u8, value, 10) catch 0;
                if (quality < 1 or quality > 100) return ctx.fail(.usage, "render: --quality is 1 to 100, not '{s}'", .{value});
            } else {
                ev = std.fmt.parseFloat(f32, value) catch std.math.nan(f32);
                if (!(ev >= -10 and ev <= 10)) return ctx.fail(.usage, "render: --ev is -10 to 10 stops, not '{s}'", .{value});
            }
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "render: unknown option '{s}'", .{arg});
        } else if (path == null) {
            path = arg;
        } else return ctx.fail(.usage, "render takes one file", .{});
    }
    const file = path orelse return ctx.fail(.usage, "render: missing FILE", .{});
    const out = out_path orelse return ctx.fail(.usage, "render: missing -o OUT", .{});
    const fmt = format orelse formatOfExtension(out) orelse
        return ctx.fail(.usage, "render: cannot tell the format from '{f}': name it with --format", .{cli.text(out)});
    if (fmt == .jpeg and depth != null and depth.? == .@"16") return ctx.fail(.usage, "render: JPEG has 8 bits only", .{});
    const bits: codec.Raster.Depth = depth orelse if (fmt == .tiff) .@"16" else .@"8";

    const cwd = std.Io.Dir.cwd();
    const handle = cwd.openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return ctx.fail(.failure, "{s}: no such file", .{file}),
        else => return ctx.fail(.failure, "{s}: cannot open ({t})", .{ file, err }),
    };
    defer handle.close(ctx.io);
    if (try sameFile(ctx, file, out)) return ctx.fail(.usage, "render: OUT is FILE itself", .{});

    var why: reading.Report = .{};
    var decoded = reading.decode(ctx, handle, &why) catch |err| return reading.fail(ctx, file, err, why.diagnostic);
    defer decoded.deinit(ctx.gpa);

    var developed = kernels.develop.develop(ctx.gpa, ctx.io, decoded.image, .{ .ev = ev }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.NotMosaic => return ctx.fail(.unsupported, "{s}: linear raw is not supported yet", .{file}),
        error.NotBayer => return ctx.fail(.unsupported, "{s}: the colour filter pattern is not Bayer", .{file}),
        error.NoCalibration => return ctx.fail(.unsupported, "{s}: no colour matrix for this camera", .{file}),
        error.NoWhitePoint, error.Singular => return ctx.fail(.unsupported, "{s}: the colour data cannot be used ({t})", .{ file, err }),
        else => return ctx.fail(.failure, "{s}: cannot develop ({t})", .{ file, err }),
    };
    defer developed.deinit(ctx.gpa);
    var picture = codec.Raster.quantize(ctx.gpa, ctx.io, developed, bits, .rgb, decoded.image.orientation) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return ctx.fail(.failure, "{s}: cannot develop ({t})", .{ file, err }),
    };
    defer picture.deinit(ctx.gpa);

    var atomic = cwd.createFileAtomic(ctx.io, out, .{ .replace = true }) catch |err|
        return ctx.fail(.failure, "{s}: cannot create ({t})", .{ out, err });
    defer atomic.deinit(ctx.io);
    var buf: [64 * 1024]u8 = undefined;
    var fw = atomic.file.writer(ctx.io, &buf);
    const w = &fw.interface;
    const raster = picture.raster();
    const encoded = switch (fmt) {
        .png => codec.png.encode(ctx.gpa, ctx.io, w, raster, .{ .color = .srgb }),
        .tiff => codec.tiff.encode(ctx.gpa, ctx.io, w, raster, .{}),
        .jpeg => codec.jpeg.encode(ctx.gpa, ctx.io, w, raster, .{ .quality = quality }),
    };
    encoded catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.WriteFailed => return ctx.fail(.failure, "{s}: cannot write ({t})", .{ out, fw.err orelse error.WriteFailed }),
        else => return ctx.fail(.failure, "{s}: cannot encode ({t})", .{ out, err }),
    };
    w.flush() catch return ctx.fail(.failure, "{s}: cannot write ({t})", .{ out, fw.err orelse error.WriteFailed });
    const size = fw.pos;
    atomic.replace(ctx.io) catch |err| return ctx.fail(.failure, "{s}: cannot replace ({t})", .{ out, err });

    const name = @tagName(fmt);
    if (ctx.json) {
        try std.json.Stringify.value(.{ .output = cli.text(out), .written = .{
            .kind = "render",
            .format = name,
            .width = raster.width,
            .height = raster.height,
            .bits = @backingInt(bits),
            .bytes = size,
        } }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else {
        try ctx.out.print("{f}: {s}, {d} × {d}, {d}-bit, {d} bytes\n", .{ cli.text(out), name, raster.width, raster.height, @backingInt(bits), size });
    }
    return .ok;
}

/// Whether `out` names the file `file` (when `out` exists).
fn sameFile(ctx: *const cli.Context, file: []const u8, out: []const u8) cli.Error!bool {
    const cwd = std.Io.Dir.cwd();
    const a = cwd.realPathFileAlloc(ctx.io, file, ctx.gpa) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return false,
    };
    defer ctx.gpa.free(a);
    const b = cwd.realPathFileAlloc(ctx.io, out, ctx.gpa) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return false, // does not exist yet
    };
    defer ctx.gpa.free(b);
    return std.mem.eql(u8, a, b);
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const raw = @import("bz_raw");
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;
const T = raw.Tiff.tag;

const cm_d65 = [9][2]i32{ .{ 9488, 10000 }, .{ -3984, 10000 }, .{ -714, 10000 }, .{ -2887, 10000 }, .{ 10945, 10000 }, .{ 2229, 10000 }, .{ -137, 10000 }, .{ 960, 10000 }, .{ 5786, 10000 } };

/// A 24 × 16 RGGB DNG with a colour matrix and a neutral: everything `render` needs.
fn developableDng(gpa: std.mem.Allocator, with_color: bool, samples: u8, orientation: ?u16) ![]u8 {
    const v = try gpa.alloc(u16, @as(usize, 24) * 16 * samples);
    defer gpa.free(v);
    for (v, 0..) |*x, k| x.* = @intCast(300 + (k * 37) % 2500);
    const turn = [_]raw.testing.TiffBuilder.Field{.{ .tag = T.orientation, .value = .{ .shorts = &.{orientation orelse 1} } }};
    const color = [_]raw.testing.TiffBuilder.Field{
        .{ .tag = T.color_matrix1, .value = .{ .srationals = &cm_d65 } },
        .{ .tag = T.calibration_illuminant1, .value = .{ .shorts = &.{21} } },
        .{ .tag = T.as_shot_neutral, .value = .{ .rationals = &.{ .{ 5, 10 }, .{ 1, 1 }, .{ 7, 10 } } } },
    };
    return raw.testing.dngFile(gpa, v, .{
        .width = 24,
        .height = 16,
        .bits = 12,
        .samples = samples,
        .ifd0_extra = if (with_color) (if (orientation != null) &(color ++ turn) else &color) else &.{},
        .extra = &.{.{ .tag = T.white_level, .value = .{ .shorts = &.{4095} } }},
    });
}

fn sibling(f: *const Fixture, buf: []u8, name: []const u8) ![]const u8 {
    const dir = std.Io.Dir.path.dirname(f.path).?;
    return std.fmt.bufPrint(buf, "{s}/{s}", .{ dir, name });
}

test "render: PNG, TIFF and JPEG from a DNG, by extension; --json" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;

    const cases = [_]struct { name: []const u8, magic: []const u8, line: []const u8 }{
        .{ .name = "a.png", .magic = "\x89PNG", .line = ": png, 24 × 16, 8-bit, " },
        .{ .name = "a.TIFF", .magic = "II*\x00", .line = ": tiff, 24 × 16, 16-bit, " },
        .{ .name = "a.jpg", .magic = "\xff\xd8\xff", .line = ": jpeg, 24 × 16, 8-bit, " },
    };
    for (cases) |c| {
        const out = try sibling(&f, &buf, c.name);
        var r = try runCli(&.{ "render", f.path, "-o", out });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), c.line);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, c.name, gpa, .unlimited);
        defer gpa.free(bytes);
        try testing.expectEqualStrings(c.magic, bytes[0..c.magic.len]);
    }

    // Options: the format by name, the depth, the exposure; the JSON document.
    const out = try sibling(&f, &buf, "b.dat");
    var r = try runCli(&.{ "--json", "render", f.path, "-o", out, "--format", "png", "--depth", "16", "--ev", "1.5" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    const parsed = try std.json.parseFromSlice(std.json.Value, gpa, r.out.written(), .{});
    defer parsed.deinit();
    const written = parsed.value.object.get("written").?.object;
    try testing.expectEqualStrings("png", written.get("format").?.string);
    try testing.expectEqual(16, written.get("bits").?.integer);
    try testing.expectEqual(24, written.get("width").?.integer);
    try testing.expectEqual(@as(i64, @intCast((try f.tmp.dir.statFile(testing.io, "b.dat", .{})).size)), written.get("bytes").?.integer);
}

test "render: what is refused, and nothing is left behind" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    const plain = try developableDng(gpa, false, 1, null);
    defer gpa.free(plain);
    var g: Fixture = .{ .tmp = undefined };
    try g.init("plain.dng", plain);
    defer g.deinit();
    const linear = try developableDng(gpa, true, 3, null);
    defer gpa.free(linear);
    var h: Fixture = .{ .tmp = undefined };
    try h.init("linear.dng", linear);
    defer h.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "out.png");

    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{ "render", f.path }, .code = .usage, .says = "missing -o OUT" },
        .{ .args = &.{ "render", "-o", out }, .code = .usage, .says = "missing FILE" },
        .{ .args = &.{ "render", f.path, "-o" }, .code = .usage, .says = "-o needs a value" },
        .{ .args = &.{ "render", f.path, "-o", out, "--bogus" }, .code = .usage, .says = "unknown option" },
        .{ .args = &.{ "render", f.path, "-o", f.path, "--format", "png" }, .code = .usage, .says = "OUT is FILE itself" },
        .{ .args = &.{ "render", f.path, "-o", "out.xyz" }, .code = .usage, .says = "cannot tell the format" },
        .{ .args = &.{ "render", f.path, "-o", out, "--format", "bmp" }, .code = .usage, .says = "--format is png, tiff or jpeg" },
        .{ .args = &.{ "render", f.path, "-o", out, "--depth", "12" }, .code = .usage, .says = "--depth is 8 or 16" },
        .{ .args = &.{ "render", f.path, "-o", out, "--quality", "0" }, .code = .usage, .says = "--quality is 1 to 100" },
        .{ .args = &.{ "render", f.path, "-o", out, "--ev", "nan" }, .code = .usage, .says = "--ev is -10 to 10" },
        .{ .args = &.{ "render", f.path, "-o", out, "--ev", "11" }, .code = .usage, .says = "--ev is -10 to 10" },
        .{ .args = &.{ "render", f.path, "-o", "x.jpg", "--depth", "16" }, .code = .usage, .says = "JPEG has 8 bits only" },
        .{ .args = &.{ "render", g.path, "-o", out }, .code = .unsupported, .says = "no colour matrix" },
        .{ .args = &.{ "render", h.path, "-o", out }, .code = .unsupported, .says = "linear raw" },
        .{ .args = &.{ "render", "build.zig", "-o", out }, .code = .unsupported, .says = "not supported yet" },
        .{ .args = &.{ "render", "/nonexistent.orf", "-o", out }, .code = .failure, .says = "no such file" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "out.png", .{}));
}

// The files of a fixed render, by CRC-32. They change when a stage of the pipeline or an
// encoder changes what it computes: then the new files are looked at, and these updated.
test "golden: the render of a fixed DNG is the same bytes in every build" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const cases = [_]struct { name: []const u8, crc: u32 }{
        .{ .name = "g.png", .crc = 0x5e841065 },
        .{ .name = "g.tif", .crc = 0xaba1298f },
        .{ .name = "g.jpg", .crc = 0x605b4e21 },
    };
    for (cases) |c| {
        const out = try sibling(&f, &buf, c.name);
        var r = try runCli(&.{ "render", f.path, "-o", out, "--ev", "0.5" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, c.name, gpa, .unlimited);
        defer gpa.free(bytes);
        try testing.expectEqual(c.crc, std.hash.Crc32.hash(bytes));
    }
}

// Also golden: the CRC of each is the file of that orientation, and the first is the unturned render above.
test "golden: render: the picture comes out upright, whatever way the camera was held" {
    const gpa = testing.allocator;
    // Orientations 5 to 8 swap the sides of the 24 x 16 sensor image; 1 to 4 keep them.
    const cases = [_]struct { tag: u16, width: i64, height: i64, crc: u32 }{
        .{ .tag = 1, .width = 24, .height = 16, .crc = 0x5e841065 },
        .{ .tag = 3, .width = 24, .height = 16, .crc = 0xa7560c25 },
        .{ .tag = 6, .width = 16, .height = 24, .crc = 0x77c13dae },
        .{ .tag = 8, .width = 16, .height = 24, .crc = 0x407832a7 },
    };
    for (cases) |c| {
        const dng = try developableDng(gpa, true, 1, c.tag);
        defer gpa.free(dng);
        var f: Fixture = .{ .tmp = undefined };
        try f.init("shot.dng", dng);
        defer f.deinit();
        var buf: [256]u8 = undefined;
        const out = try sibling(&f, &buf, "o.png");
        var r = try runCli(&.{ "--json", "render", f.path, "-o", out, "--ev", "0.5" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, gpa, r.out.written(), .{});
        defer parsed.deinit();
        const written = parsed.value.object.get("written").?.object;
        try testing.expectEqual(c.width, written.get("width").?.integer);
        try testing.expectEqual(c.height, written.get("height").?.integer);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, "o.png", gpa, .unlimited);
        defer gpa.free(bytes);
        try testing.expectEqual(c.crc, std.hash.Crc32.hash(bytes));
    }
}
