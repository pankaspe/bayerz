//! `bayerz dump`: a RAW file's sensor data as a 16-bit PGM (PPM for linear raw), or with
//! `--preview` its largest embedded JPEG, copied as it is. For inspection and debugging.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const codec = @import("bz_codec");
const cli = @import("../root.zig");
const Writer = std.Io.Writer;

/// The `dump` command.
pub const command: cli.commands.Command = .{
    .name = "dump",
    .summary = "write a RAW file's sensor data or embedded preview to a file",
    .usage = "FILE -o OUT [--preview]",
    .description = "Writes the sensor's samples as recorded, the whole sensor area with no " ++
        "processing, as a 16-bit PGM (PPM for linear raw DNG); full scale is the smallest " ++
        "2^k - 1 that holds every sample. --preview writes the largest JPEG the camera " ++
        "embedded instead, byte for byte. OUT is replaced only once it is complete; it may " ++
        "not be FILE itself.",
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var path: ?[]const u8 = null;
    var out_path: ?[]const u8 = null;
    var preview = false;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "--preview")) {
            preview = true;
        } else if (std.mem.eql(u8, arg, "-o")) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "dump: -o needs a file name", .{});
            out_path = ctx.args[k];
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "dump: unknown option '{s}'", .{arg});
        } else if (path == null) {
            path = arg;
        } else return ctx.fail(.usage, "dump takes one file", .{});
    }
    const file = path orelse return ctx.fail(.usage, "dump: missing FILE", .{});
    const out = out_path orelse return ctx.fail(.usage, "dump: missing -o OUT", .{});

    const cwd = std.Io.Dir.cwd();
    const handle = cwd.openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return ctx.fail(.failure, "{s}: no such file", .{file}),
        else => return ctx.fail(.failure, "{s}: cannot open ({t})", .{ file, err }),
    };
    defer handle.close(ctx.io);
    if (try sameFile(ctx, file, out)) return ctx.fail(.usage, "dump: OUT is FILE itself", .{});
    var paged = raw.PagedFile.init(ctx.gpa, ctx.io, handle) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileTooLarge => return ctx.fail(.unsupported, "{s}: larger than {d} MiB", .{ file, core.limits.max_file_size >> 20 }),
        else => return ctx.fail(.failure, "{s}: cannot read ({t})", .{ file, err }),
    };
    defer paged.deinit(ctx.gpa);
    const src = paged.source();

    var diag: core.Diagnostic = .{ .reason = "" };
    if (preview) {
        const m = raw.Metadata.read(src, &diag) catch |err| return readFailure(ctx, &paged, file, err, diag);
        const p = raw.previews.find(m).largest() orelse {
            if (paged.read_failed) return ctx.fail(.failure, "{s}: read error", .{file});
            return ctx.fail(.unsupported, "{s}: no embedded JPEG preview", .{file});
        };
        const bytes = src.slice(p.offset, p.length) catch return ctx.fail(.failure, "{s}: read error", .{file});
        if (try writeOut(ctx, out, .{ .bytes = bytes })) |code| return code;
        return report(ctx, out, .{ .kind = "preview", .format = "JPEG", .width = p.width, .height = p.height, .bytes = p.length });
    }

    var image = raw.load(ctx.gpa, ctx.io, src, &diag) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Canceled => return ctx.fail(.failure, "{s}: canceled", .{file}),
        else => |e| return readFailure(ctx, &paged, file, e, diag),
    };
    defer image.deinit(ctx.gpa);
    if (image.channels != 1 and image.channels != 3) {
        return ctx.fail(.unsupported, "{s}: {d} values per site; dump writes 1 or 3", .{ file, image.channels });
    }
    const maxval = codec.pnm.maxvalFor(std.mem.max(u16, image.pixels));
    if (try writeOut(ctx, out, .{ .image = .{ .image = &image, .maxval = maxval } })) |code| return code;
    return report(ctx, out, .{
        .kind = "sensor",
        .format = if (image.channels == 1) "PGM" else "PPM",
        .width = image.width,
        .height = image.height,
        .channels = image.channels,
        .maxval = maxval,
    });
}

/// Why the input could not be read: an I/O failure, or what the parser said.
fn readFailure(ctx: *const cli.Context, paged: *const raw.PagedFile, file: []const u8, err: anyerror, diag: core.Diagnostic) cli.Error!cli.ExitCode {
    if (paged.read_failed) return ctx.fail(.failure, "{s}: read error", .{file});
    return switch (err) {
        error.NotTiff, error.Unsupported => ctx.fail(.unsupported, "{s}: not supported yet: {f}", .{ file, diag }),
        else => ctx.fail(.invalid_input, "{s}: damaged: {f}", .{ file, diag }),
    };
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

/// What `dump` writes.
const Content = union(enum) {
    bytes: []const u8,
    image: struct { image: *const raw.SensorImage, maxval: u16 },
};

/// Writes `content` to a temporary file that replaces `out` once complete; null on success,
/// else the exit code of the reported failure.
fn writeOut(ctx: *const cli.Context, out: []const u8, c: Content) cli.Error!?cli.ExitCode {
    var atomic = std.Io.Dir.cwd().createFileAtomic(ctx.io, out, .{ .replace = true }) catch |err|
        return try ctx.fail(.failure, "{s}: cannot create ({t})", .{ out, err });
    defer atomic.deinit(ctx.io);
    var buf: [64 * 1024]u8 = undefined;
    var fw = atomic.file.writer(ctx.io, &buf);
    const w = &fw.interface;
    const written = switch (c) {
        .bytes => |b| w.writeAll(b),
        .image => |i| codec.pnm.write(w, i.image.width, i.image.height, i.image.channels, i.maxval, i.image.pixels) catch |err| switch (err) {
            error.WriteFailed => error.WriteFailed,
            error.Unsupported, error.SampleTooLarge => unreachable, // channels and maxval chosen above
        },
    };
    written catch return try ctx.fail(.failure, "{s}: cannot write ({t})", .{ out, fw.err orelse error.WriteFailed });
    w.flush() catch return try ctx.fail(.failure, "{s}: cannot write ({t})", .{ out, fw.err orelse error.WriteFailed });
    atomic.replace(ctx.io) catch |err| return try ctx.fail(.failure, "{s}: cannot replace ({t})", .{ out, err });
    return null;
}

/// One line, or with `--json` one JSON document, saying what was written.
fn report(ctx: *const cli.Context, out: []const u8, what: anytype) cli.Error!cli.ExitCode {
    if (ctx.json) {
        try std.json.Stringify.value(.{ .output = out, .written = what }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
        return .ok;
    }
    try ctx.out.print("{s}: {s}, {d} × {d}", .{ out, what.format, what.width, what.height });
    if (@hasField(@TypeOf(what), "maxval")) {
        try ctx.out.print(", {d} channel{s}, 16-bit, full scale {d}\n", .{ what.channels, if (what.channels == 1) "" else "s", what.maxval });
    } else {
        try ctx.out.print(", {d} bytes\n", .{what.bytes});
    }
    return .ok;
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;

/// The path of `name` next to the fixture's file.
fn sibling(f: *const Fixture, buf: []u8, name: []const u8) ![]const u8 {
    const dir = std.Io.Dir.path.dirname(f.path).?;
    return std.fmt.bufPrint(buf, "{s}/{s}", .{ dir, name });
}

fn readBack(f: *const Fixture, name: []const u8) ![]u8 {
    return f.tmp.dir.readFileAlloc(testing.io, name, testing.allocator, .unlimited);
}

test "dump: the sensor of an ORF as a 16-bit PGM, every sample" {
    const gpa = testing.allocator;
    const px = try raw.testing.sensorPattern(gpa, 24, 16, 3);
    defer gpa.free(px);
    const orf = try raw.testing.compressedOrf(gpa, px, 24, 16);
    defer gpa.free(orf);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("small.orf", orf);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "small.pgm");

    var r = try runCli(&.{ "dump", f.path, "-o", out });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    const maxval = codec.pnm.maxvalFor(std.mem.max(u16, px));
    var line_buf: [64]u8 = undefined;
    try expectContains(r.out.written(), try std.fmt.bufPrint(&line_buf, ": PGM, 24 × 16, 1 channel, 16-bit, full scale {d}\n", .{maxval}));
    const pgm = try readBack(&f, "small.pgm");
    defer gpa.free(pgm);
    var header_buf: [32]u8 = undefined;
    const header = try std.fmt.bufPrint(&header_buf, "P5\n24 16\n{d}\n", .{maxval});
    try testing.expectEqualStrings(header, pgm[0..header.len]);
    const body = pgm[header.len..];
    try testing.expectEqual(px.len * 2, body.len);
    for (px, 0..) |v, k| try testing.expectEqual(v, std.mem.readInt(u16, body[k * 2 ..][0..2], .big));
}

test "dump --preview: the embedded JPEG, byte for byte; --json" {
    const gpa = testing.allocator;
    var f: Fixture = .{ .tmp = undefined };
    try cli_testing.om1File(&f);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "preview.jpg");

    var r = try runCli(&.{ "--json", "dump", f.path, "--preview", "-o", out });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    const parsed = try std.json.parseFromSlice(std.json.Value, gpa, r.out.written(), .{});
    defer parsed.deinit();
    const written = parsed.value.object.get("written").?.object;
    try testing.expectEqualStrings("preview", written.get("kind").?.string);
    try testing.expectEqual(3200, written.get("width").?.integer);
    try testing.expectEqualStrings("", r.err.written());
    const jpeg = try readBack(&f, "preview.jpg");
    defer gpa.free(jpeg);
    try testing.expectEqualStrings(raw.testing.om1.preview, jpeg);
}

test "dump: what is refused, and nothing is left behind" {
    const gpa = testing.allocator;
    var f: Fixture = .{ .tmp = undefined };
    try cli_testing.om1File(&f);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "out.pgm");

    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{ "dump", f.path }, .code = .usage, .says = "missing -o OUT" },
        .{ .args = &.{ "dump", "-o" }, .code = .usage, .says = "-o needs a file name" },
        .{ .args = &.{ "dump", f.path, "-o", out, "--bogus" }, .code = .usage, .says = "unknown option" },
        .{ .args = &.{ "dump", f.path, "-o", f.path }, .code = .usage, .says = "OUT is FILE itself" },
        // The OM-1 fixture has metadata but no sensor data.
        .{ .args = &.{ "dump", f.path, "-o", out }, .code = .unsupported, .says = "not supported yet" },
        .{ .args = &.{ "dump", "build.zig", "-o", out }, .code = .unsupported, .says = "not supported yet" },
        .{ .args = &.{ "dump", "/nonexistent.orf", "-o", out }, .code = .failure, .says = "no such file" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "out.pgm", .{}));

    // A DNG without an embedded JPEG.
    const v: [16]u16 = @splat(100);
    const dng = try raw.testing.dngFile(gpa, &v, .{ .width = 4, .height = 4, .bits = 12 });
    defer gpa.free(dng);
    var g: Fixture = .{ .tmp = undefined };
    try g.init("plain.dng", dng);
    defer g.deinit();
    var r = try runCli(&.{ "dump", g.path, "--preview", "-o", out });
    defer r.deinit();
    try testing.expectEqual(.unsupported, r.code);
    try expectContains(r.err.written(), "no embedded JPEG preview");
}
