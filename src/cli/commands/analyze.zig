//! `bayerz analyze`: what the sensor clipped, and the tones of the picture as developed with its
//! edit: clipped highlights and shadows, lightness, histograms.

const std = @import("std");
const modules = @import("bz_modules");
const kernels = @import("bz_kernels");
const analysis = @import("bz_analysis");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const developing = @import("../developing.zig");
const Tones = analysis.tones.Tones;

/// The `analyze` command.
pub const command: cli.commands.Command = .{
    .name = "analyze",
    .summary = "measure clipping and tones of a picture as developed",
    .usage = "FILE [--variant NAME] [--set KEY=VALUE]... [--no-sidecar] " ++ developing.usage,
    .description = "Three measures:\n" ++
        "  The sensor\n" ++
        "      The share of the photosites of the camera's picture at the white level, per " ++
        "colour: light lost whatever the edit.\n" ++
        "  The capture\n" ++
        "      The blur the lens and the sensor gave the picture, as a radius in pixels (what " ++
        "capture sharpening's auto radius uses), read from the sharpest small points of light; " ++
        "not read when the photo has too few of them.\n" ++
        "  The picture\n" ++
        "      Developed with its edit (FILE.bz's current variant, --variant NAME, or none with " ++
        "--no-sidecar; --set changes it for this run only): the pixels with a channel near white " ++
        "(over 98 % of the scale: highlights) or near black (under 2 %: shadows), and those with " ++
        "all three; lightness (CIE L*, 0 black, 100 white, about 50 a mid grey): mean, median, " ++
        "and the levels 1 % of the pixels are under and over; the share of pixels in each tenth " ++
        "of L*.\n" ++
        "\n" ++
        "--json adds the histograms of R, G, B (encoded values) and L*, 256 bins each.\n" ++
        "\n" ++ developing.description,
    .run = run,
};

const max_sets = 256;

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var file: ?[]const u8 = null;
    var variant: ?[]const u8 = null;
    var sets: [max_sets][]const u8 = undefined;
    var set_count: usize = 0;
    var no_sidecar = false;
    var backend: developing.Backend = .auto;
    var device: ?usize = null;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (try developing.option(ctx, "analyze", &k, &backend, &device)) |o| switch (o) {
            .taken => continue,
            .failed => |code| return code,
        };
        if (std.mem.eql(u8, arg, "--variant") or std.mem.eql(u8, arg, "--set")) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "analyze: {s} needs a value", .{arg});
            if (arg[2] == 'v') variant = ctx.args[k] else {
                if (set_count == max_sets) return ctx.fail(.usage, "analyze: {d} --set at most", .{max_sets});
                sets[set_count] = ctx.args[k];
                set_count += 1;
            }
        } else if (std.mem.eql(u8, arg, "--no-sidecar")) {
            no_sidecar = true;
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "analyze: unknown option '{f}'", .{cli.text(arg)});
        } else if (file == null) {
            file = arg;
        } else return ctx.fail(.usage, "analyze takes one file", .{});
    }
    const path = file orelse return ctx.fail(.usage, "analyze: missing FILE", .{});
    if (no_sidecar and variant != null) return ctx.fail(.usage, "analyze: --variant and --no-sidecar together", .{});

    var opened = switch (try sidecars.open(ctx, path)) {
        .opened => |o| o,
        .failed => |code| return code,
    };
    defer opened.deinit(ctx.gpa);
    const s: ?*const edit.Sidecar = if (opened.exists and !no_sidecar) &opened.sidecar else null;
    var chosen = switch (try sidecars.chooseEdit(ctx, "analyze", s, variant, sets[0..set_count])) {
        .edit => |e| e,
        .failed => |code| return code,
    };
    defer chosen.deinit(ctx.gpa);
    const variant_name: ?[]const u8 = if (s) |sc| sc.variants.items[sc.find(variant orelse sc.currentName()).?].name else null;
    var plan = try modules.plan.make(ctx.gpa, &chosen);
    defer plan.deinit();
    const options = plan.options;

    var session = switch (try developing.open(ctx, path, backend, device)) {
        .session => |o| o,
        .failed => |code| return code,
    };
    defer session.deinit();
    const sensor = analysis.sensor.clipping(session.decoded.image) catch |err| return developing.failure(ctx, path, err);
    const blur = kernels.capture_blur.estimate(ctx.gpa, ctx.io, session.decoded.image) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Canceled => return ctx.fail(.failure, "{f}: canceled", .{cli.text(path)}),
    };
    const ca = kernels.chromatic.estimate(ctx.gpa, ctx.io, session.decoded.image) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Canceled => return ctx.fail(.failure, "{f}: canceled", .{cli.text(path)}),
    };
    const optics = Optics.of(session.decoded.image);
    var picture = switch (try session.develop(options, .@"16")) {
        .picture => |p| p,
        .failed => |code| return code,
    };
    defer picture.deinit(ctx.gpa);
    const tones = analysis.tones.measure(ctx.gpa, ctx.io, picture.raster()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return ctx.fail(.failure, "{f}: cannot measure ({t})", .{ cli.text(path), err }),
    };

    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = ctx.out };
        try jw.beginObject();
        try jw.objectField("file");
        try jw.write(cli.text(path));
        try jw.objectField("sidecar");
        try jw.write(if (s != null) cli.text(opened.path) else null);
        try jw.objectField("variant");
        try jw.write(variant_name);
        try jw.objectField("backend");
        try jw.write(@tagName(session.used));
        try jw.objectField("device");
        try jw.write(if (session.used == .gpu) cli.text(session.deviceName()) else null);
        try jw.objectField("width");
        try jw.write(picture.width);
        try jw.objectField("height");
        try jw.write(picture.height);
        try jw.objectField("sensor");
        try jw.write(.{
            .white = sensor.white,
            .sites = .{ .red = sensor.sites[0], .green = sensor.sites[1], .blue = sensor.sites[2] },
            .clipped = .{ .red = sensor.clipped[0], .green = sensor.clipped[1], .blue = sensor.clipped[2] },
            .share = sensor.total(),
        });
        try jw.objectField("capture_blur");
        try jw.write(.{ .points = blur.points, .radius = blur.sigma });
        try jw.objectField("chromatic_aberration");
        try jw.write(.{ .tiles = ca.tiles, .kept = ca.kept, .largest = ca.largest, .red = if (ca.model) |m| m.red else null, .blue = if (ca.model) |m| m.blue else null });
        try jw.objectField("lens");
        try jw.write(.{ .distortion = session.decoded.image.lens.distortion, .corner_shift = optics.shift, .vignetting = session.decoded.image.lens.vignetting, .corner_gain = optics.gain });
        try jw.objectField("picture");
        try jw.write(.{
            .pixels = tones.pixels,
            .highlights = clipJson(tones, tones.highlights, tones.highlights_any, tones.white),
            .shadows = clipJson(tones, tones.shadows, tones.shadows_any, tones.black),
            .lightness = .{ .mean = tones.mean, .median = tones.median, .p1 = tones.p1, .p99 = tones.p99 },
            .histogram = .{ .red = tones.red, .green = tones.green, .blue = tones.blue, .lightness = tones.lightness },
        });
        try jw.endObject();
        try ctx.out.writeByte('\n');
        return .ok;
    }

    const w = ctx.out;
    try w.print("{f}", .{cli.text(path)});
    if (variant_name) |n| try w.print(" ({s})", .{n});
    try w.print(", {d} × {d}, developed on the {s}", .{ picture.width, picture.height, if (session.used == .gpu) "GPU" else "CPU" });
    if (session.used == .gpu) try w.print(" ({f})", .{cli.text(session.deviceName())});
    try w.writeAll("\n");
    try w.print("sensor:     {f} of photosites clipped (red {f}, green {f}, blue {f})\n", .{
        percent(sensor.total()), percent(sensor.share(0)), percent(sensor.share(1)), percent(sensor.share(2)),
    });
    if (blur.sigma) |sigma| {
        try w.print("capture:    blur radius {d:.2} px, read from {d} points\n", .{ sigma, blur.points });
    } else try w.print("capture:    blur radius not read (only {d} sharp points)\n", .{blur.points});
    if (ca.model != null) {
        try w.print("lens:       red and blue shifted by {d:.2} px at most, read from {d} of {d} tiles\n", .{ ca.largest, ca.kept, ca.tiles });
    } else try w.print("lens:       no colour shift corrected ({d} of {d} tiles agree, {d:.2} px at most)\n", .{ ca.kept, ca.tiles, ca.largest });
    if (optics.shift) |px| {
        try w.print("distortion: {s}, corners moved {d:.1} px by the correction\n", .{ if (optics.barrel) "barrel" else "pincushion", px });
    } else try w.writeAll("distortion: none recorded in the file\n");
    if (optics.gain) |g| {
        try w.print("falloff:    corners raised {d:.2} EV by the correction\n", .{std.math.log2(g)});
    } else try w.writeAll("falloff:    none to undo (not recorded, or undone by the camera)\n");
    try w.print("highlights: {f} of pixels with a channel near white, {f} all three\n", .{ percent(tones.share(tones.highlights_any)), percent(tones.share(tones.white)) });
    try w.print("shadows:    {f} of pixels with a channel near black, {f} all three\n", .{ percent(tones.share(tones.shadows_any)), percent(tones.share(tones.black)) });
    try w.print("lightness:  L* mean {d:.1}, median {d:.1}; 1 % under {d:.1}, 1 % over {d:.1}\n", .{ tones.mean, tones.median, tones.p1, tones.p99 });
    // A tenth of L* per line: where the tones lie.
    var bands: [10]u64 = @splat(0);
    for (tones.lightness, 0..) |c, bin| bands[@min(9, bin * 10 / analysis.tones.bins)] += c;
    for (bands, 0..) |c, b| {
        const share = tones.share(c);
        try w.print("  L* {d:>2}-{d:<3} {f}", .{ b * 10, b * 10 + 10, percent(share) });
        if (ctx.terminal) {
            try w.writeByte(' ');
            try w.splatByteAll('#', @intFromFloat(@round(share * 60)));
        }
        try w.writeByte('\n');
    }
    return .ok;
}

const edit = @import("bz_edit");

/// What the lens corrections recorded in the file do at the crop's corners.
const Optics = struct {
    /// How far a corner of the corrected picture lies from where it was recorded (pixels).
    shift: ?f64 = null,
    barrel: bool = false,
    /// The light's gain at the corners.
    gain: ?f64 = null,

    fn of(image: @import("bz_raw").SensorImage) Optics {
        var o: Optics = .{};
        const crop = image.crop;
        if (kernels.lens.Model.init(image.lens, .{ .vignetting = false }, crop.width, crop.height)) |m| {
            const d = m.distortion.?;
            o.shift = m.unit * @abs(1 - m.ratio(1));
            o.barrel = m.ratio(1) < d[3];
        }
        if (image.lens.vignetting) |v| o.gain = v[v.len - 1];
        return o;
    }
};

fn clipJson(t: Tones, per: [3]u64, any: u64, all: u64) struct { share: f64, any: u64, all: u64, red: u64, green: u64, blue: u64 } {
    return .{ .share = t.share(any), .any = any, .all = all, .red = per[0], .green = per[1], .blue = per[2] };
}

/// A share as a percentage for people: two decimals under 10 %, one above.
pub fn percent(share: f64) Percent {
    return .{ .share = share };
}

pub const Percent = struct {
    share: f64,

    pub fn format(p: Percent, w: *std.Io.Writer) std.Io.Writer.Error!void {
        const v = p.share * 100;
        if (v < 10) try w.print("{d:.2} %", .{v}) else try w.print("{d:.1} %", .{v});
    }
};

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;

test "analyze: the sensor, the picture, and what an edit changes" {
    var f: Fixture = .{ .tmp = undefined };
    try cli_testing.developableFile(&f);
    defer f.deinit();
    var plain = try runCli(&.{ "analyze", f.path, "--backend", "cpu" });
    defer plain.deinit();
    try testing.expectEqual(.ok, plain.code);
    try expectContains(plain.out.written(), "developed on the CPU\nsensor:     ");
    try expectContains(plain.out.written(), "\ncapture:    blur radius not read (only ");
    try expectContains(plain.out.written(), "\ndistortion: none recorded in the file\nfalloff:    none to undo");
    try expectContains(plain.out.written(), "\nlightness:  L* mean ");
    try expectContains(plain.out.written(), "  L* 90-100 ");

    // Ten stops up: everything white.
    var bright = try runCli(&.{ "--json", "analyze", f.path, "--backend", "cpu", "--set", "exposure.ev=10" });
    defer bright.deinit();
    try testing.expectEqual(.ok, bright.code);
    const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, bright.out.written(), .{});
    defer parsed.deinit();
    const blur = parsed.value.object.get("capture_blur").?.object;
    try testing.expect(blur.get("radius").? == .null and blur.get("points").? == .integer);
    const picture = parsed.value.object.get("picture").?.object;
    const highlights = picture.get("highlights").?.object;
    const share = highlights.get("share").?;
    try testing.expect((if (share == .integer) @as(f64, @floatFromInt(share.integer)) else share.float) > 0.5);
    try testing.expectEqual(256, picture.get("histogram").?.object.get("lightness").?.array.items.len);
    try testing.expectEqualStrings("cpu", parsed.value.object.get("backend").?.string);
    try testing.expect(parsed.value.object.get("sidecar").? == .null);
    try testing.expect(parsed.value.object.get("lens").?.object.get("distortion").? == .null);
}

test "analyze: what is refused" {
    var f: Fixture = .{ .tmp = undefined };
    try cli_testing.developableFile(&f);
    defer f.deinit();
    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{"analyze"}, .code = .usage, .says = "analyze: missing FILE" },
        .{ .args = &.{ "analyze", f.path, "x" }, .code = .usage, .says = "takes one file" },
        .{ .args = &.{ "analyze", f.path, "--set", "exposure.ev" }, .code = .usage, .says = "--set takes KEY=VALUE" },
        .{ .args = &.{ "analyze", f.path, "--set", "exposure.ev=11" }, .code = .usage, .says = "out of range" },
        .{ .args = &.{ "analyze", f.path, "--variant", "a" }, .code = .usage, .says = "no sidecar, so no variant 'a'" },
        .{ .args = &.{ "analyze", f.path, "--variant", "a", "--no-sidecar" }, .code = .usage, .says = "together" },
        .{ .args = &.{ "analyze", f.path, "--backend", "tpu" }, .code = .usage, .says = "--backend is auto, gpu or cpu" },
        .{ .args = &.{ "analyze", f.path, "--device" }, .code = .usage, .says = "--device needs a value" },
        .{ .args = &.{ "analyze", f.path, "--fast" }, .code = .usage, .says = "unknown option" },
        .{ .args = &.{ "analyze", "/nonexistent.dng" }, .code = .failure, .says = "no such file" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
}

test percent {
    var buf: [32]u8 = undefined;
    try testing.expectEqualStrings("0.12 %", try std.fmt.bufPrint(&buf, "{f}", .{percent(0.0012)}));
    try testing.expectEqualStrings("42.5 %", try std.fmt.bufPrint(&buf, "{f}", .{percent(0.425)}));
}
