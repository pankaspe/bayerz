//! `bayerz render`: develops a RAW file to a PNG, TIFF, JPEG or WebP with the default look: white
//! balance as shot, demosaic, camera colour to linear Rec.2020, AgX to sRGB. The CPU
//! reference chain; the file is decoded in the sandboxed helper like every other command.

const std = @import("std");
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const gpu = @import("bz_gpu");
const modules = @import("bz_modules");
const sidecars = @import("../sidecar.zig");
const developing = @import("../developing.zig");
const batch = @import("../batch.zig");
const profiles = @import("../profiles.zig");
const exporting = @import("bz_export");
const metadata = exporting.metadata;
const cli = @import("../root.zig");

/// The `render` command.
pub const command: cli.commands.Command = .{
    .name = "render",
    .summary = "develop RAW files to PNG, TIFF, JPEG or WebP, one or many",
    .usage = usage,
    .description = "Develops the picture the camera meant (its crop) with the default look: " ++
        "white balance as shot, demosaic, camera colour to linear Rec.2020, AgX tone mapping " ++
        "to sRGB. Files with no colour matrix and patterns that are neither " ++
        "Bayer nor X-Trans are not supported yet.\n" ++
        "\n" ++
        "Output:\n" ++
        "  The format follows OUT's extension (.png, .tif, .tiff, .jpg, .jpeg, .webp) unless --format " ++
        "says otherwise. --depth is 8 or 16 bits (16 by default for TIFF, and for PNG in prophoto or rec2020; " ++
        "else 8; JPEG and WebP are always 8: in those wide spaces a note says it may band). WebP holds 16383 pixels a side at most. --quality is JPEG's, 90 by default, and WebP's: without it a WebP is lossless. OUT is replaced only once it is complete; " ++
        "it may not be FILE itself.\n" ++
        "  --profile is the colour space the picture is written in, sRGB by default: srgb, " ++
        "display-p3, adobe-rgb (compatible with Adobe RGB (1998)), prophoto (ROMM RGB) or rec2020, " ++
        "each with Bayerz's own ICC profile embedded (PNG marks sRGB with its own chunk instead); " ++
        "or cmyk, a generic coated offset press (Bayerz's own model and profile: 300 % ink at most, " ++
        "grey replaced by black as a medium GCR does; TIFF and JPEG only); " ++
        "or an ICC profile file, embedded as it is: an RGB space made of a matrix and curves (most " ++
        "display and working-space profiles), or an RGB or CMYK one made of lookup tables (a print " ++
        "shop's profile, say). In a space of matrix and curves the tone mapping ends there and " ++
        "colours it cannot hold are clipped; one of tables gets the picture through its perceptual " ++
        "table, with black point compensation (the picture's black on the darkest it prints).\n" ++
        "  The edit's crop (module crop) cuts and straightens the picture first. --region " ++
        "X,Y,W,H develops only that part of it, upright (the same pixels as in the whole one); --size N makes the longest side N pixels (never larger than the " ++
        "picture), the light of each pixel the mean of the area it covers.\n" ++
        "  --sharpen-for screen|print[:low|standard|high] sharpens the result at its final " ++
        "size, after --size: what a picture made smaller needs (sharpening at full size is mostly " ++
        "lost in the resize). For a screen the finest detail; for print (about 300 pixels per " ++
        "inch) a wider radius and more of it; standard unless said. Luminance only, light halos " ++
        "kept in check.\n" ++
        "  --export-preset NAME takes size, format, quality, bits, colour space, sharpening and " ++
        "metadata from an export preset, as the darkroom's export window has them: web (2048 " ++
        "pixels, JPEG), instagram (within 1080 × 1350), full (JPEG 95), print (TIFF 16-bit, " ++
        "sharpened for print), or one saved in the window (by its title, from " ++
        "export-presets.zon in Bayerz's folder). An option given beside it wins; -o's extension " ++
        "wins over the preset's format. Where the window would use Settings' colour profile, " ++
        "sRGB is used unless --profile.\n" ++
        "  What the RAW says about itself goes along: camera, lens, owner, date and shooting " ++
        "data (EXIF; PNG's eXIf chunk), with \"" ++ metadata.software ++ "\" as the software and " ++
        "the orientation upright. Where the photo was taken (GPS) is left out unless --gps; " ++
        "--no-metadata writes none of it.\n" ++
        "\n" ++
        "Edit:\n" ++
        "  The edit kept next to FILE (FILE.bz, its sidecar) is used when there is one; --edit " ++
        "SIDECAR uses another, --no-sidecar none; of its variants, the current one unless " ++
        "--variant names another.\n" ++
        "  --set sets a module's parameter, MODULE.PARAM=VALUE or, for one more instance of a " ++
        "module that can repeat, MODULE:NAME.PARAM=VALUE (exposure:sky.ev=-0.5); instances of a " ++
        "module apply in the order they are named. --ev STOPS is --set exposure.ev=STOPS: the " ++
        "picture's exposure in stops (-10 to 10; without it, the camera's own: +0.37 on the " ++
        "OM-1), before tone mapping. --set and --ev " ++
        "change the edit for this render only.\n" ++
        "\n" ++
        "Many files:\n" ++
        "  With several FILEs, or when OUT is a directory (or ends in /), each picture goes into " ++
        "OUT as its name with the format's extension (JPEG unless --format says), each with its " ++
        "own sidecar (or --edit's, or none). Files are decoded, developed and written side by " ++
        "side, as many at once as the machine allows (said in the first line; --jobs N " ++
        "decoders, --memory-limit SIZE such as 4G, half the free memory by default).\n" ++
        "  A file that fails does not stop the others; Ctrl-C stops starting new ones, keeps " ++
        "the finished files (each written whole or not at all) and lists the rest; a second " ++
        "Ctrl-C ends at once.\n" ++
        "\n" ++
        "Timing:\n" ++
        "  --timings (one file) prints to stderr the time of each phase: the edit, reading and " ++
        "decoding, setting up the GPU, each part of the chain, encoding and writing, freeing.\n" ++
        "\n" ++ developing.description,
    .run = run,
};

/// The options of `render` and `preview`.
pub const usage = "FILE... -o OUT [--export-preset NAME] [--format png|tiff|jpeg|webp] [--depth 8|16] [--quality 1-100] [--profile NAME|FILE] [--size N] [--sharpen-for screen|print[:low|standard|high]] [--no-metadata | --gps] [--region X,Y,W,H] [--ev STOPS] [--set KEY=VALUE]... [--edit SIDECAR | --no-sidecar] [--variant NAME] [--backend auto|gpu|cpu] [--device N] [--jobs N] [--memory-limit SIZE] [--timings]";

pub const Format = exporting.Format;

const Backend = developing.Backend;

/// A change from the command line: `--set KEY=VALUE` (`arg` is the whole of it) or `--ev`.
pub const Change = struct { key: []const u8, value: []const u8, arg: ?[]const u8 };

/// `screen` or `print`, then `:low`, `:standard` or `:high` (standard when left out).
pub fn parseSharpenFor(text: []const u8) ?kernels.unsharp.Settings {
    const colon = std.mem.indexOfScalar(u8, text, ':');
    const medium = std.meta.stringToEnum(kernels.unsharp.Medium, text[0 .. colon orelse text.len]) orelse return null;
    const strength = if (colon) |c| std.meta.stringToEnum(kernels.unsharp.Strength, text[c + 1 ..]) orelse return null else .standard;
    return kernels.unsharp.output(medium, strength);
}

test parseSharpenFor {
    try std.testing.expectEqual(kernels.unsharp.output(.screen, .standard), parseSharpenFor("screen").?);
    try std.testing.expectEqual(kernels.unsharp.output(.print, .high), parseSharpenFor("print:high").?);
    try std.testing.expectEqual(null, parseSharpenFor("web"));
    try std.testing.expectEqual(null, parseSharpenFor("screen:max"));
    try std.testing.expectEqual(null, parseSharpenFor("screen:"));
    try std.testing.expectEqual(null, parseSharpenFor(""));
}

/// The bits `format` is written with when none are asked: 16 for TIFF, and for PNG in a wide
/// space (ProPhoto, Rec. 2020); else 8 (JPEG and WebP have no other).
fn defaultBits(format: Format, space: *const profiles.Output) codec.Raster.Depth {
    return switch (format) {
        .tiff => .@"16",
        .png => if (space.wide()) .@"16" else .@"8",
        .jpeg, .webp => .@"8",
    };
}

/// Says that 8 bits in a wide space may band, and how to keep more.
fn noteBanding(ctx: *const cli.Context, bits: codec.Raster.Depth, space: *const profiles.Output) std.Io.Writer.Error!void {
    if (bits != .@"8" or !space.wide()) return;
    try ctx.err.print("bayerz: note: 8 bits in {s} may band smooth gradients (skies); PNG or TIFF at 16 bits keep them smooth\n", .{space.name()});
}

fn formatOfExtension(path: []const u8) ?Format {
    return Format.ofExtension(path);
}

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    return runAs(ctx, "render", .{});
}

/// What differs between `render` and `preview`.
pub const Defaults = struct {
    long_side: u32 = 0,
    quality: u8 = 90,
};

/// The quality `format` is written with when none is asked: null for a lossless WebP.
fn defaultQuality(format: Format, defaults: Defaults) ?u8 {
    return if (format == .jpeg) defaults.quality else null;
}

/// The command, as `name`, with `defaults`.
pub fn runAs(ctx: *const cli.Context, comptime name: []const u8, defaults: Defaults) cli.Error!cli.ExitCode {
    var frame: developing.Frame = .{ .long_side = defaults.long_side };
    var files: std.ArrayList([]const u8) = .empty;
    defer files.deinit(ctx.gpa);
    var jobs: ?u16 = null;
    var memory_limit: ?u64 = null;
    var out_path: ?[]const u8 = null;
    var format: ?Format = null;
    var depth: ?codec.Raster.Depth = null;
    var quality: ?u8 = null;
    var edit: modules.Edit = .{};
    defer edit.deinit(ctx.gpa);
    // --set and --ev, applied over the sidecar once it is read.
    var sets: std.ArrayList(Change) = .empty;
    defer sets.deinit(ctx.gpa);
    var sidecar_path: ?[]const u8 = null;
    var no_sidecar = false;
    var variant: ?[]const u8 = null;
    var backend: Backend = .auto;
    var device: ?usize = null;
    var timings = false;
    var sharpen_for: ?kernels.unsharp.Settings = null;
    var profile_arg: ?[]const u8 = null;
    var meta: metadata.Choice = .{};
    var preset_name: ?[]const u8 = null;
    var given: struct { sharpen: bool = false, metadata: bool = false } = .{};
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "-o") or std.mem.eql(u8, arg, "--format") or std.mem.eql(u8, arg, "--depth") or
            std.mem.eql(u8, arg, "--quality") or std.mem.eql(u8, arg, "--ev") or std.mem.eql(u8, arg, "--set") or
            std.mem.eql(u8, arg, "--backend") or std.mem.eql(u8, arg, "--device") or std.mem.eql(u8, arg, "--edit") or
            std.mem.eql(u8, arg, "--variant") or std.mem.eql(u8, arg, "--region") or std.mem.eql(u8, arg, "--size") or
            std.mem.eql(u8, arg, "--jobs") or std.mem.eql(u8, arg, "--memory-limit") or std.mem.eql(u8, arg, "--sharpen-for") or
            std.mem.eql(u8, arg, "--profile") or std.mem.eql(u8, arg, "--export-preset"))
        {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, name ++ ": {s} needs a value", .{arg});
            const value = ctx.args[k];
            if (std.mem.eql(u8, arg, "-o")) {
                out_path = value;
            } else if (std.mem.eql(u8, arg, "--format")) {
                format = std.meta.stringToEnum(Format, value) orelse
                    return ctx.fail(.usage, name ++ ": --format is png, tiff, jpeg or webp, not '{f}'", .{cli.text(value)});
            } else if (std.mem.eql(u8, arg, "--depth")) {
                depth = if (std.mem.eql(u8, value, "8")) .@"8" else if (std.mem.eql(u8, value, "16")) .@"16" else return ctx.fail(.usage, name ++ ": --depth is 8 or 16, not '{f}'", .{cli.text(value)});
            } else if (std.mem.eql(u8, arg, "--quality")) {
                quality = std.fmt.parseInt(u8, value, 10) catch 0;
                if (quality.? < 1 or quality.? > 100) return ctx.fail(.usage, name ++ ": --quality is 1 to 100, not '{f}'", .{cli.text(value)});
            } else if (std.mem.eql(u8, arg, "--backend")) {
                backend = std.meta.stringToEnum(Backend, value) orelse
                    return ctx.fail(.usage, name ++ ": --backend is auto, gpu or cpu, not '{f}'", .{cli.text(value)});
            } else if (std.mem.eql(u8, arg, "--device")) {
                device = std.fmt.parseInt(usize, value, 10) catch
                    return ctx.fail(.usage, name ++ ": --device is a number (0 is the first), not '{f}'", .{cli.text(value)});
            } else if (std.mem.eql(u8, arg, "--edit")) {
                sidecar_path = value;
            } else if (std.mem.eql(u8, arg, "--variant")) {
                variant = value;
            } else if (std.mem.eql(u8, arg, "--jobs")) {
                const n = std.fmt.parseInt(u16, value, 10) catch 0;
                if (n == 0 or n > 64) return ctx.fail(.usage, name ++ ": --jobs is 1 to 64, not '{f}'", .{cli.text(value)});
                jobs = n;
            } else if (std.mem.eql(u8, arg, "--memory-limit")) {
                memory_limit = batch.parseSize(value) orelse
                    return ctx.fail(.usage, name ++ ": --memory-limit is a size (4G, 512M), not '{f}'", .{cli.text(value)});
            } else if (std.mem.eql(u8, arg, "--region")) {
                frame.region = developing.parseRect(value) orelse
                    return ctx.fail(.usage, name ++ ": --region is X,Y,W,H in pixels, not '{f}'", .{cli.text(value)});
            } else if (std.mem.eql(u8, arg, "--profile")) {
                profile_arg = value;
            } else if (std.mem.eql(u8, arg, "--export-preset")) {
                preset_name = value;
            } else if (std.mem.eql(u8, arg, "--sharpen-for")) {
                sharpen_for = parseSharpenFor(value) orelse
                    return ctx.fail(.usage, name ++ ": --sharpen-for is screen or print, then :low, :standard or :high, not '{f}'", .{cli.text(value)});
                given.sharpen = true;
            } else if (std.mem.eql(u8, arg, "--size")) {
                frame.long_side = std.fmt.parseInt(u32, value, 10) catch 0;
                if (frame.long_side == 0 or frame.long_side > core.limits.max_dimension)
                    return ctx.fail(.usage, name ++ ": --size is the longest side in pixels, not '{f}'", .{cli.text(value)});
            } else {
                if (std.mem.eql(u8, arg, "--ev")) {
                    try sets.append(ctx.gpa, .{ .key = "exposure.ev", .value = value, .arg = null });
                } else {
                    const eq = std.mem.indexOfScalar(u8, value, '=') orelse
                        return ctx.fail(.usage, name ++ ": --set takes KEY=VALUE, not '{f}'", .{cli.text(value)});
                    try sets.append(ctx.gpa, .{ .key = value[0..eq], .value = value[eq + 1 ..], .arg = value });
                }
            }
        } else if (std.mem.eql(u8, arg, "--no-sidecar")) {
            no_sidecar = true;
        } else if (std.mem.eql(u8, arg, "--timings")) {
            timings = true;
        } else if (std.mem.eql(u8, arg, "--no-metadata")) {
            meta.write = false;
            given.metadata = true;
        } else if (std.mem.eql(u8, arg, "--gps")) {
            meta.gps = true;
            given.metadata = true;
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, name ++ ": unknown option '{s}'", .{arg});
        } else try files.append(ctx.gpa, arg);
    }
    if (files.items.len == 0) return ctx.fail(.usage, name ++ ": missing FILE", .{});
    const out = out_path orelse return ctx.fail(.usage, name ++ ": missing -o OUT", .{});
    if (no_sidecar and sidecar_path != null) return ctx.fail(.usage, name ++ ": --edit and --no-sidecar together", .{});
    if (no_sidecar and variant != null) return ctx.fail(.usage, name ++ ": --variant and --no-sidecar together", .{});
    if (!meta.write and meta.gps) return ctx.fail(.usage, name ++ ": --gps and --no-metadata together", .{});
    if (preset_name) |pn| {
        if (!frame.region.isEmpty()) return ctx.fail(.usage, name ++ ": --export-preset and --region together", .{});
        const recipe = (try findPreset(ctx, pn)) orelse
            return ctx.fail(.usage, name ++ ": no export preset '{f}' (web, instagram, full, print, or one saved in the darkroom)", .{cli.text(pn)});
        if (frame.long_side == 0) frame.sized = recipe;
        if (format == null and (files.items.len > 1 or Format.ofExtension(out_path orelse "") == null)) format = recipe.format;
        // A preset's depth (16 for TIFF, or stale from a format switched away) never makes
        // a JPEG or a WebP fail: they keep their own 8 bits.
        const lands = format orelse Format.ofExtension(out) orelse recipe.format;
        if (depth == null and lands.holds16()) depth = recipe.depth;
        if (quality == null) {
            var written = recipe;
            written.format = lands;
            quality = written.lossy();
        }
        if (profile_arg == null) if (recipe.space) |sp| {
            profile_arg = sp.word();
        };
        if (!given.sharpen) sharpen_for = recipe.sharpening();
        if (!given.metadata) meta = recipe.metadataChoice();
    }
    var space = if (profile_arg) |a| switch (try profiles.load(ctx, name, a)) {
        .output => |o| o,
        .failed => |code| return code,
    } else try profiles.Output.srgb(ctx.gpa);
    defer space.deinit(ctx.gpa);

    // Many files, or a directory to write into: a batch.
    if (files.items.len > 1 or std.mem.endsWith(u8, out, "/") or isDirectory(ctx, out)) {
        if (!frame.region.isEmpty()) return ctx.fail(.usage, name ++ ": --region is for one file", .{});
        if (timings) return ctx.fail(.usage, name ++ ": --timings is for one file", .{});
        const batch_format = format orelse .jpeg;
        if (!batch_format.holdsCmyk() and space.channels == .cmyk) return ctx.fail(.usage, name ++ ": {s} holds no CMYK: write TIFF or JPEG", .{batch_format.word()});
        if (!batch_format.holds16() and depth != null and depth.? == .@"16") return ctx.fail(.usage, name ++ ": {s} has 8 bits only", .{batch_format.word()});
        try noteBanding(ctx, depth orelse defaultBits(batch_format, &space), &space);
        return batch.run(ctx, .{
            .files = files.items,
            .out_dir = std.mem.trimEnd(u8, out, "/"),
            .format = batch_format,
            .bits = depth orelse defaultBits(batch_format, &space),
            .quality = quality orelse defaultQuality(batch_format, defaults),
            .long_side = frame.long_side,
            .sized = frame.sized,
            .output = sharpen_for,
            .profile = &space,
            .metadata = meta,
            .changes = sets.items,
            .sidecar = if (no_sidecar) .none else if (sidecar_path) |p| .{ .path = p } else .own,
            .variant = variant,
            .backend = backend,
            .device = device,
            .jobs = jobs,
            .memory_limit = memory_limit,
        });
    }
    if (jobs != null or memory_limit != null) return ctx.fail(.usage, name ++ ": --jobs and --memory-limit are for many files", .{});
    const file = files.items[0];
    const fmt = format orelse formatOfExtension(out) orelse
        return ctx.fail(.usage, name ++ ": cannot tell the format from '{f}': name it with --format", .{cli.text(out)});
    if (!fmt.holds16() and depth != null and depth.? == .@"16") return ctx.fail(.usage, name ++ ": {s} has 8 bits only", .{fmt.word()});
    if (!fmt.holdsCmyk() and space.channels == .cmyk) return ctx.fail(.usage, name ++ ": {s} holds no CMYK: write TIFF or JPEG", .{fmt.word()});
    const bits: codec.Raster.Depth = depth orelse defaultBits(fmt, &space);
    try noteBanding(ctx, bits, &space);
    var phases: core.Phases = .start(ctx.io);
    const recorder: ?*core.Phases = if (timings) &phases else null;
    // Printed last, after everything below is freed.
    defer if (recorder) |r| {
        r.mark("free");
        printPhases(ctx, r);
    };
    // The edit: the sidecar's, then the command line's changes.
    var default_path: ?[]u8 = null;
    defer if (default_path) |d| ctx.gpa.free(d);
    if (!no_sidecar and sidecar_path == null) {
        default_path = try sidecars.pathFor(ctx.gpa, file);
    }
    var used_sidecar: ?[]const u8 = null;
    var variant_buf: [32]u8 = undefined;
    var used_variant: []const u8 = "";
    if (!no_sidecar) {
        const at = sidecar_path orelse default_path.?;
        switch (try sidecars.load(ctx, at, sidecar_path != null)) {
            .none => if (variant) |v| return ctx.fail(.usage, name ++ ": no sidecar ({f}), so no variant '{f}'", .{ cli.text(at), cli.text(v) }),
            .sidecar => |loaded| {
                var sc = loaded;
                defer sc.deinit(ctx.gpa);
                const i = if (variant) |v| sc.find(v) orelse
                    return ctx.fail(.usage, name ++ ": {f} has no variant '{f}'", .{ cli.text(at), cli.text(v) }) else sc.current;
                const chosen = &sc.variants.items[i];
                std.mem.swap(modules.Edit, &edit, &chosen.variant.edit);
                @memcpy(variant_buf[0..chosen.name.len], chosen.name);
                used_variant = variant_buf[0..chosen.name.len];
                used_sidecar = at;
            },
            .failed => |code| return code,
        }
    }
    if (try applyChanges(ctx, name, &edit, sets.items)) |code| return code;
    var plan = try modules.plan.make(ctx.gpa, &edit);
    defer plan.deinit();
    var options = plan.options;
    options.output = sharpen_for;
    options.target = space.table;
    options.device = space.cube;
    if (recorder) |r| r.mark("edit (sidecar, plan)");

    if (try sameFile(ctx, file, out)) return ctx.fail(.usage, name ++ ": OUT is FILE itself", .{});
    var session = switch (try developing.openWith(ctx, file, backend, device, .{ .summary = !meta.none() })) {
        .session => |opened| opened,
        .failed => |code| return code,
    };
    defer session.deinit();
    if (recorder) |r| r.mark("read and decode (helper)");
    session.phases = recorder;
    session.channels = space.channels;
    const view = developing.viewOf(session.decoded.image, options.crop, frame) catch {
        const size = kernels.develop.framedSize(session.decoded.image, options.crop);
        return ctx.fail(.usage, name ++ ": --region {d},{d},{d},{d} is outside the {d} × {d} picture", .{ frame.region.x, frame.region.y, frame.region.width, frame.region.height, size[0], size[1] });
    };
    var picture = switch (try session.developView(view, options, bits)) {
        .picture => |p| p,
        .failed => |code| return code,
    };
    defer picture.deinit(ctx.gpa);
    if (recorder) |r| r.skip();
    const used = session.used;
    const fallback = session.fallback;

    const raster = picture.raster();
    var arena: std.heap.ArenaAllocator = .init(ctx.gpa);
    defer arena.deinit();
    const fields = try metadata.fields(arena.allocator(), session.summary, meta, space.builtin == .srgb);
    const size = switch (try writePicture(ctx, out, fmt, raster, quality orelse defaultQuality(fmt, defaults), space.color(fmt == .png), if (fields) |*f| f else null)) {
        .bytes => |n| n,
        .failed => |code| return code,
    };
    if (recorder) |r| r.mark("encode and write");

    const format_name = @tagName(fmt);
    if (ctx.json) {
        try std.json.Stringify.value(.{ .output = cli.text(out), .written = .{
            .kind = "render",
            .format = format_name,
            .width = raster.width,
            .height = raster.height,
            .bits = @backingInt(bits),
            .profile = cli.text(space.name()),
            .metadata = fields != null,
            .location = fields != null and fields.?.gps != null,
            .bytes = size,
            .backend = @tagName(used),
            .device = if (used == .gpu) cli.text(session.deviceName()) else null,
            .fallback = fallback,
            .sidecar = if (used_sidecar) |u| cli.text(u) else null,
            .variant = if (used_sidecar != null) cli.text(used_variant) else null,
        } }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else {
        try ctx.out.print("{f}: {s}, {d} × {d}, {d}-bit, {f}, {d} bytes ({s}", .{ cli.text(out), format_name, raster.width, raster.height, @backingInt(bits), cli.text(space.name()), size, @tagName(used) });
        if (used == .gpu) try ctx.out.print(": {f}", .{cli.text(session.deviceName())});
        try ctx.out.writeByte(')');
        if (used_sidecar) |u| try ctx.out.print(", edit from {f} ({s})", .{ cli.text(u), used_variant });
        try ctx.out.writeByte('\n');
    }
    return .ok;
}

/// The export preset titled `title`: built in, or saved in Bayerz's folder.
fn findPreset(ctx: *const cli.Context, title: []const u8) cli.Error!?exporting.Recipe {
    var saved: []exporting.Recipe.Preset = &.{};
    defer ctx.gpa.free(saved);
    if (ctx.config_dir) |dir| {
        const path = try std.fs.path.join(ctx.gpa, &.{ dir, exporting.presets.file_name });
        defer ctx.gpa.free(path);
        switch (try exporting.presets.load(ctx.gpa, ctx.io, std.Io.Dir.cwd(), path)) {
            .none => {},
            .read => |r| saved = r.presets,
            .failed => |f| try ctx.err.print("bayerz: warning: {f}: {s} ({t}); only the built-in export presets\n", .{ cli.text(path), f.why.reason, f.err }),
        }
    }
    const p = exporting.Recipe.find(saved, title) orelse return null;
    return p.recipe;
}

/// `--set` and `--ev` over `edit`; the code of a usage failure reported, or null.
pub fn applyChanges(ctx: *const cli.Context, comptime name: []const u8, edit: *modules.Edit, changes: []const Change) cli.Error!?cli.ExitCode {
    for (changes) |c| {
        var why: core.Diagnostic = .{ .reason = "invalid" };
        edit.set(ctx.gpa, c.key, c.value, &why) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => if (c.arg) |a|
                return try ctx.fail(.usage, name ++ ": --set {f}: {s}", .{ cli.text(a), why.reason })
            else
                return try ctx.fail(.usage, name ++ ": --ev is -10 to 10 stops, not '{f}'", .{cli.text(c.value)}),
        };
    }
    return null;
}

pub const Writing = union(enum) {
    bytes: u64,
    failed: cli.ExitCode,
};

/// Encodes `raster` as `fmt` into `out`, replaced only once complete: its size, or the code of
/// the failure reported.
pub fn writePicture(ctx: *const cli.Context, out: []const u8, fmt: Format, raster: codec.Raster, quality: ?u8, color: codec.Color, meta: ?*const codec.exif.Fields) cli.Error!Writing {
    var why: exporting.write.Failure = .{};
    const size = exporting.write.file(ctx.gpa, ctx.io, std.Io.Dir.cwd(), out, raster, .{ .format = fmt, .quality = quality, .color = color, .metadata = meta }, &why) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Failed => if (why.err == error.SideTooLong) return .{ .failed = try ctx.fail(.failure, "{f}: {d} × {d} is too large: {s} holds {d} pixels a side at most (--size makes it smaller)", .{ cli.text(out), raster.width, raster.height, fmt.word(), fmt.maxSide() }) } else return .{ .failed = try ctx.fail(.failure, "{f}: cannot {s} ({t})", .{ cli.text(out), @tagName(why.step), why.err }) },
    };
    return .{ .bytes = size };
}

/// The phases of one render, one per line, on stderr (stdout keeps the result, JSON or not).
fn printPhases(ctx: *const cli.Context, p: *const core.Phases) void {
    const w = ctx.err;
    write: {
        w.writeAll("timings:\n") catch break :write;
        for (p.list()) |e| w.print("  {s:<40} {d:>9.1} ms\n", .{ e.name, nsToMs(e.ns) }) catch break :write;
        if (p.rest > 0) w.print("  {s:<40} {d:>9.1} ms\n", .{ "(more)", nsToMs(p.rest) }) catch break :write;
        w.print("  {s:<40} {d:>9.1} ms\n", .{ "total", nsToMs(p.total()) }) catch break :write;
        w.flush() catch {};
    }
}

fn nsToMs(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / 1e6;
}

/// Whether `path` is an existing directory.
fn isDirectory(ctx: *const cli.Context, path: []const u8) bool {
    const st = std.Io.Dir.cwd().statFile(ctx.io, path, .{}) catch return false;
    return st.kind == .directory;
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
const runWith = cli_testing.runWith;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;
const T = raw.Tiff.tag;

const developableDng = cli_testing.developableDng;
const sibling = cli_testing.sibling;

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
        .{ .name = "a.webp", .magic = "RIFF", .line = ": webp, 24 × 16, 8-bit, " },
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

test "render: a WebP is lossless unless a quality is asked" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "w.webp");
    // JPEG's preset says nothing of a WebP: lossless too.
    const cases = [_]struct { args: []const []const u8, chunk: []const u8 }{
        .{ .args = &.{}, .chunk = "VP8L" },
        .{ .args = &.{ "--quality", "80" }, .chunk = "VP8 " },
        .{ .args = &.{ "--export-preset", "full" }, .chunk = "VP8L" },
        .{ .args = &.{ "--export-preset", "full", "--quality", "80" }, .chunk = "VP8 " },
    };
    for (cases) |c| {
        var args: [10][]const u8 = undefined;
        args[0..5].* = .{ "render", f.path, "-o", out, "--no-metadata" };
        @memcpy(args[5..][0..c.args.len], c.args);
        var r = try runCli(args[0 .. 5 + c.args.len]);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, "w.webp", gpa, .unlimited);
        defer gpa.free(bytes);
        try testing.expect(std.mem.indexOf(u8, bytes[0..@min(bytes.len, 8192)], c.chunk) != null);
    }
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
    const linear = try developableDng(gpa, true, 2, null);
    defer gpa.free(linear);
    var h: Fixture = .{ .tmp = undefined };
    try h.init("two.dng", linear);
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
        .{ .args = &.{ "render", f.path, "-o", out, "--format", "bmp" }, .code = .usage, .says = "--format is png, tiff, jpeg or webp" },
        .{ .args = &.{ "render", f.path, "-o", out, "--depth", "12" }, .code = .usage, .says = "--depth is 8 or 16" },
        .{ .args = &.{ "render", f.path, "-o", out, "--format", "\x1b[31mpng" }, .code = .usage, .says = "--format is png, tiff, jpeg or webp" },
        .{ .args = &.{ "render", f.path, "-o", out, "--quality", "0" }, .code = .usage, .says = "--quality is 1 to 100" },
        .{ .args = &.{ "render", f.path, "-o", out, "--ev", "nan" }, .code = .usage, .says = "--ev is -10 to 10" },
        .{ .args = &.{ "render", f.path, "-o", out, "--ev", "11" }, .code = .usage, .says = "--ev is -10 to 10" },
        .{ .args = &.{ "render", f.path, "-o", out, "--set", "exposure.ev" }, .code = .usage, .says = "--set takes KEY=VALUE" },
        .{ .args = &.{ "render", f.path, "-o", out, "--set", "exposur.ev=1" }, .code = .usage, .says = "unknown module" },
        .{ .args = &.{ "render", f.path, "-o", out, "--set", "exposure.stops=1" }, .code = .usage, .says = "unknown parameter" },
        .{ .args = &.{ "render", f.path, "-o", out, "--set", "exposure:sky.ev=12" }, .code = .usage, .says = "out of range" },
        .{ .args = &.{ "render", f.path, "-o", out, "--set", "agx:x.ev=1" }, .code = .usage, .says = "one instance only" },
        .{ .args = &.{ "render", f.path, "-o", out, "--backend", "vulkan" }, .code = .usage, .says = "--backend is auto, gpu or cpu" },
        .{ .args = &.{ "render", f.path, "-o", out, "--device", "-1" }, .code = .usage, .says = "--device is a number" },
        .{ .args = &.{ "render", f.path, "-o", "x.jpg", "--depth", "16" }, .code = .usage, .says = "JPEG has 8 bits only" },
        .{ .args = &.{ "render", g.path, "-o", out }, .code = .unsupported, .says = "no colour matrix" },
        .{ .args = &.{ "render", h.path, "-o", out }, .code = .unsupported, .says = "linear raw" },
        .{ .args = &.{ "render", "build.zig", "-o", out }, .code = .unsupported, .says = "not supported yet" },
        .{ .args = &.{ "render", "/nonexistent.orf", "-o", out }, .code = .failure, .says = "no such file" },
        .{ .args = &.{ "render", f.path, g.path, "-o", out, "--timings" }, .code = .usage, .says = "--timings is for one file" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
        // What was typed is shown escaped, never as raw control bytes.
        try testing.expect(std.mem.indexOfScalar(u8, r.err.written(), 0x1b) == null);
    }
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "out.png", .{}));
}

test "render: --timings lists the phases on stderr, the result line unchanged" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "a.png");
    var r = try runCli(&.{ "render", f.path, "-o", out, "--backend", "cpu", "--timings" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), ": png, 24 × 16, 8-bit, ");
    try testing.expect(std.mem.indexOf(u8, r.out.written(), "timings") == null);
    const err = r.err.written();
    try testing.expect(std.mem.startsWith(u8, err, "timings:\n"));
    const order = [_][]const u8{ "edit (sidecar, plan)", "read and decode (helper)", "cpu: develop", "cpu: quantize", "encode and write", "free", "total" };
    var at: usize = 0;
    for (order) |name| {
        const i = std.mem.indexOfPos(u8, err, at, name) orelse return error.TestExpectedPhase;
        at = i + name.len;
    }
}

test "render: --ev, --set and instances that add up to it give the same file" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const ways = [_][]const []const u8{
        &.{ "--ev", "0.5" },
        &.{ "--set", "exposure.ev=0.5" },
        &.{ "--set", "exposure:a.ev=0.25", "--set", "exposure:b.ev=0.25" },
        &.{ "--ev", "3", "--set", "exposure.ev=1", "--set", "exposure:x.ev=-0.5" },
    };
    var first: ?[]u8 = null;
    defer if (first) |b| gpa.free(b);
    for (ways) |extra| {
        const out = try sibling(&f, &buf, "w.png");
        var args: std.ArrayList([]const u8) = .empty;
        defer args.deinit(gpa);
        try args.appendSlice(gpa, &.{ "render", f.path, "-o", out, "--backend", "cpu" });
        try args.appendSlice(gpa, extra);
        var r = try runCli(args.items);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, "w.png", gpa, .unlimited);
        if (first) |a| {
            defer gpa.free(bytes);
            try testing.expectEqualSlices(u8, a, bytes);
        } else first = bytes;
    }
}

test "render: --sharpen-for sharpens the result at its size; a wrong value is refused" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "s.png");
    var plain = try runCli(&.{ "render", f.path, "-o", out, "--backend", "cpu", "--size", "12" });
    defer plain.deinit();
    try testing.expectEqual(.ok, plain.code);
    const a = try f.tmp.dir.readFileAlloc(testing.io, "s.png", gpa, .unlimited);
    defer gpa.free(a);
    var sharp = try runCli(&.{ "render", f.path, "-o", out, "--backend", "cpu", "--size", "12", "--sharpen-for", "screen:high" });
    defer sharp.deinit();
    try testing.expectEqual(.ok, sharp.code);
    const b = try f.tmp.dir.readFileAlloc(testing.io, "s.png", gpa, .unlimited);
    defer gpa.free(b);
    try testing.expect(!std.mem.eql(u8, a, b));
    var bad = try runCli(&.{ "render", f.path, "-o", out, "--sharpen-for", "web" });
    defer bad.deinit();
    try testing.expectEqual(.usage, bad.code);
    try expectContains(bad.err.written(), "--sharpen-for is screen or print");
}

test "render: --profile writes the space, its profile embedded; files read, bad ones refused" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;

    const p3 = try codec.icc.write(gpa, .ofBuiltin(.display_p3));
    defer gpa.free(p3);
    const srgb = try codec.icc.write(gpa, .ofBuiltin(.srgb));
    defer gpa.free(srgb);
    // TIFF and JPEG carry the profile itself, PNG it too under its name.
    for ([_][]const u8{ "p.tif", "p.jpg", "p.png", "p.webp" }) |name| {
        const out = try sibling(&f, &buf, name);
        var r = try runCli(&.{ "render", f.path, "-o", out, "--backend", "cpu", "--profile", "display-p3" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "-bit, display-p3, ");
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, name, gpa, .unlimited);
        defer gpa.free(bytes);
        if (std.mem.endsWith(u8, name, ".png")) {
            try expectContains(bytes, "iCCPBayerz Display P3\x00");
        } else try expectContains(bytes, p3);
    }
    // sRGB by default: its profile in a TIFF, PNG's own chunk (and no profile) in a PNG.
    const tif = try sibling(&f, &buf, "d.tif");
    var d = try runCli(&.{ "render", f.path, "-o", tif, "--backend", "cpu" });
    defer d.deinit();
    try testing.expectEqual(.ok, d.code);
    const dt = try f.tmp.dir.readFileAlloc(testing.io, "d.tif", gpa, .unlimited);
    defer gpa.free(dt);
    try expectContains(dt, srgb);
    const png = try sibling(&f, &buf, "d.png");
    var dp = try runCli(&.{ "render", f.path, "-o", png, "--backend", "cpu", "--json" });
    defer dp.deinit();
    try expectContains(dp.out.written(), "\"profile\":\"srgb\"");
    const pb = try f.tmp.dir.readFileAlloc(testing.io, "d.png", gpa, .unlimited);
    defer gpa.free(pb);
    try expectContains(pb, "sRGB");
    try testing.expect(std.mem.indexOf(u8, pb, "iCCP") == null);

    // A profile file: written in its space, embedded as it is; the same as the built-in one.
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "p3.icc", .data = p3 });
    const icc_path = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}/p3.icc", .{&f.tmp.sub_path});
    defer gpa.free(icc_path);
    const a = try sibling(&f, &buf, "a.tif");
    var built = try runCli(&.{ "render", f.path, "-o", a, "--backend", "cpu", "--profile", "display-p3" });
    defer built.deinit();
    const ab = try f.tmp.dir.readFileAlloc(testing.io, "a.tif", gpa, .unlimited);
    defer gpa.free(ab);
    const b = try sibling(&f, &buf, "b.tif");
    var file = try runCli(&.{ "render", f.path, "-o", b, "--backend", "cpu", "--profile", icc_path });
    defer file.deinit();
    try testing.expectEqual(.ok, file.code);
    try expectContains(file.out.written(), "-bit, Bayerz Display P3, ");
    const bb = try f.tmp.dir.readFileAlloc(testing.io, "b.tif", gpa, .unlimited);
    defer gpa.free(bb);
    try testing.expectEqualSlices(u8, ab, bb);

    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "bad.icc", .data = "not a profile at all " ++ "not a profile at all " ++ "not a profile at all " ++ "not a profile at all " ++ "not a profile at all " ++ "not a profile at all " ++ "not a profile at all " });
    const bad_path = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}/bad.icc", .{&f.tmp.sub_path});
    defer gpa.free(bad_path);
    var bad = try runCli(&.{ "render", f.path, "-o", b, "--profile", bad_path });
    defer bad.deinit();
    try testing.expectEqual(.failure, bad.code);
    try expectContains(bad.err.written(), "not an ICC profile Bayerz can read");
    var unknown = try runCli(&.{ "render", f.path, "-o", b, "--profile", "cmy" });
    defer unknown.deinit();
    try testing.expectEqual(.usage, unknown.code);
    try expectContains(unknown.err.written(), "--profile is srgb, display-p3, adobe-rgb, prophoto, rec2020, cmyk or an ICC file, not 'cmy'");
}

test "render: PNG in a wide space is 16-bit unless asked; 8 bits there get a note" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const png = try sibling(&f, &buf, "w.png");
    var a = try runCli(&.{ "render", f.path, "-o", png, "--backend", "cpu", "--profile", "prophoto" });
    defer a.deinit();
    try testing.expectEqual(.ok, a.code);
    try expectContains(a.out.written(), "16-bit, prophoto, ");
    try testing.expect(std.mem.indexOf(u8, a.err.written(), "may band") == null);
    var b = try runCli(&.{ "render", f.path, "-o", png, "--backend", "cpu", "--profile", "adobe-rgb" });
    defer b.deinit();
    try expectContains(b.out.written(), "8-bit, adobe-rgb, ");
    try testing.expect(std.mem.indexOf(u8, b.err.written(), "may band") == null);
    var buf2: [256]u8 = undefined;
    const jpg = try sibling(&f, &buf2, "w.jpg");
    var c = try runCli(&.{ "render", f.path, "-o", jpg, "--backend", "cpu", "--profile", "rec2020" });
    defer c.deinit();
    try testing.expectEqual(.ok, c.code);
    try expectContains(c.out.written(), "8-bit, rec2020, ");
    try expectContains(c.err.written(), "note: 8 bits in rec2020 may band");
}

test "render: --profile cmyk writes CMYK TIFF and JPEG with the press's profile; PNG refused; its file reads the same" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;

    const tif = try sibling(&f, &buf, "c.tif");
    var t = try runCli(&.{ "render", f.path, "-o", tif, "--backend", "cpu", "--profile", "cmyk", "--depth", "8" });
    defer t.deinit();
    try testing.expectEqual(.ok, t.code);
    try expectContains(t.out.written(), "8-bit, cmyk, ");
    const tb = try f.tmp.dir.readFileAlloc(testing.io, "c.tif", gpa, .unlimited);
    defer gpa.free(tb);
    // The profile inside: a CMYK printer profile, its name.
    const at = (std.mem.indexOf(u8, tb, "acsp") orelse return error.NoProfile) - 36;
    const icc = tb[at..][0..std.mem.readInt(u32, tb[at..][0..4], .big)];
    try testing.expectEqualStrings("prtrCMYKLab ", icc[12..24]);

    const jpg = try sibling(&f, &buf, "c.jpg");
    var j = try runCli(&.{ "render", f.path, "-o", jpg, "--backend", "cpu", "--profile", "cmyk", "--json" });
    defer j.deinit();
    try testing.expectEqual(.ok, j.code);
    try expectContains(j.out.written(), "\"profile\":\"cmyk\"");
    const jb = try f.tmp.dir.readFileAlloc(testing.io, "c.jpg", gpa, .unlimited);
    defer gpa.free(jb);
    try expectContains(jb, "Adobe");

    const png = try sibling(&f, &buf, "c.png");
    var p = try runCli(&.{ "render", f.path, "-o", png, "--profile", "cmyk" });
    defer p.deinit();
    try testing.expectEqual(.usage, p.code);
    try expectContains(p.err.written(), "PNG holds no CMYK");

    // The same profile as a file: the same picture, named by its description.
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "press.icc", .data = icc });
    const icc_path = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}/press.icc", .{&f.tmp.sub_path});
    defer gpa.free(icc_path);
    const other = try sibling(&f, &buf, "d.tif");
    var d = try runCli(&.{ "render", f.path, "-o", other, "--backend", "cpu", "--profile", icc_path, "--depth", "8" });
    defer d.deinit();
    try testing.expectEqual(.ok, d.code);
    try expectContains(d.out.written(), "8-bit, Bayerz Generic Coated (CMYK), ");
    const db = try f.tmp.dir.readFileAlloc(testing.io, "d.tif", gpa, .unlimited);
    defer gpa.free(db);
    try testing.expectEqualSlices(u8, tb, db);
}

test "render: an edit made with edit renders as --set does, and undone as none" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "e.png");
    const Way = struct { edit: []const []const u8, render: []const []const u8 };
    const ways = [_]Way{
        // Two instances made by edit, against one stop and a half by --set.
        .{ .edit = &.{ "set", "exposure.ev=1", "exposure:sky.ev", "=", "0.5" }, .render = &.{} },
        .{ .edit = &.{}, .render = &.{ "--no-sidecar", "--set", "exposure.ev=1.5" } },
        // Undone, the edit renders as no edit at all.
        .{ .edit = &.{ "undo", "2" }, .render = &.{} },
        .{ .edit = &.{}, .render = &.{"--no-sidecar"} },
    };
    var pngs: [ways.len][]u8 = undefined;
    var made: usize = 0;
    defer for (pngs[0..made]) |p| gpa.free(p);
    for (ways) |w| {
        if (w.edit.len != 0) {
            var args: std.ArrayList([]const u8) = .empty;
            defer args.deinit(gpa);
            try args.appendSlice(gpa, &.{ "edit", f.path });
            try args.appendSlice(gpa, w.edit);
            var r = try runCli(args.items);
            defer r.deinit();
            try testing.expectEqual(.ok, r.code);
        }
        var args: std.ArrayList([]const u8) = .empty;
        defer args.deinit(gpa);
        try args.appendSlice(gpa, &.{ "render", f.path, "-o", out, "--backend", "cpu" });
        try args.appendSlice(gpa, w.render);
        var r = try runCli(args.items);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        pngs[made] = try f.tmp.dir.readFileAlloc(testing.io, "e.png", gpa, .unlimited);
        made += 1;
    }
    try testing.expectEqualSlices(u8, pngs[1], pngs[0]);
    try testing.expectEqualSlices(u8, pngs[3], pngs[2]);
    try testing.expect(!std.mem.eql(u8, pngs[0], pngs[2]));
}

test "render: a gradient acts on the upright picture's top half only, however the camera was held" {
    const gpa = testing.allocator;
    // Normal (24 × 16 upright) and turned a quarter (16 × 24 upright).
    const cases = [_]struct { orientation: ?u16, top: []const u8, bottom: []const u8 }{
        .{ .orientation = null, .top = "0,0,24,7", .bottom = "0,9,24,7" },
        .{ .orientation = 6, .top = "0,0,16,11", .bottom = "0,13,16,11" },
    };
    for (cases) |c| {
        const dng = try developableDng(gpa, true, 1, c.orientation);
        defer gpa.free(dng);
        var f: Fixture = .{ .tmp = undefined };
        try f.init("shot.dng", dng);
        defer f.deinit();
        {
            var r = try runCli(&.{ "edit", f.path, "mask", "exposure:top", "add", "gradient", "0.5", "0.5", "0.5", "0" });
            defer r.deinit();
            try testing.expectEqual(.ok, r.code);
            var s2 = try runCli(&.{ "edit", f.path, "set", "exposure:top.ev=2" });
            defer s2.deinit();
            try testing.expectEqual(.ok, s2.code);
        }
        var buf: [256]u8 = undefined;
        const out = try sibling(&f, &buf, "part.png");
        var files: [4][]u8 = undefined;
        var made: usize = 0;
        defer for (files[0..made]) |b| gpa.free(b);
        for ([_][]const u8{ c.top, c.bottom }) |region| for ([_]bool{ true, false }) |edited| {
            var args: std.ArrayList([]const u8) = .empty;
            defer args.deinit(gpa);
            try args.appendSlice(gpa, &.{ "render", f.path, "-o", out, "--backend", "cpu", "--region", region });
            if (!edited) try args.append(gpa, "--no-sidecar");
            var r = try runCli(args.items);
            defer r.deinit();
            try testing.expectEqual(.ok, r.code);
            files[made] = try f.tmp.dir.readFileAlloc(testing.io, "part.png", gpa, .unlimited);
            made += 1;
        };
        try testing.expect(!std.mem.eql(u8, files[0], files[1]));
        try testing.expectEqualSlices(u8, files[3], files[2]);
    }
}

test "render: the sidecar next to the file is used, --set changes it, --edit and --no-sidecar" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    var other_buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "s.png");
    const other = try sibling(&f, &other_buf, "other.bz");
    var missing_buf: [256]u8 = undefined;
    const missing_path = try sibling(&f, &missing_buf, "none.bz");
    const half = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 0.5 } } } } }";
    const two = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 2 } } } } }";

    const Render = struct {
        fn bytes(fx: *Fixture, args: []const []const u8, says: ?[]const u8) ![]u8 {
            var all: std.ArrayList([]const u8) = .empty;
            defer all.deinit(testing.allocator);
            try all.appendSlice(testing.allocator, &.{ "render", fx.path, "-o" });
            try all.appendSlice(testing.allocator, args);
            try all.appendSlice(testing.allocator, &.{ "--backend", "cpu" });
            var r = try runCli(all.items);
            defer r.deinit();
            try testing.expectEqual(.ok, r.code);
            if (says) |text| try expectContains(r.out.written(), text) else try testing.expect(std.mem.indexOf(u8, r.out.written(), "edit from") == null);
            return fx.tmp.dir.readFileAlloc(testing.io, "s.png", testing.allocator, .unlimited);
        }
    };
    // Without a sidecar: the default look, and with half a stop.
    const plain = try Render.bytes(&f, &.{out}, null);
    defer gpa.free(plain);
    const brighter = try Render.bytes(&f, &.{ out, "--ev", "0.5" }, null);
    defer gpa.free(brighter);
    try testing.expect(!std.mem.eql(u8, plain, brighter));

    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.dng.bz", .data = half });
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "other.bz", .data = two });
    const cases = [_]struct { args: []const []const u8, want: []const u8, says: ?[]const u8 }{
        .{ .args = &.{out}, .want = brighter, .says = "), edit from .zig-cache/tmp/" },
        .{ .args = &.{ out, "--set", "exposure.ev=0" }, .want = plain, .says = "shot.dng.bz (default)\n" },
        .{ .args = &.{ out, "--no-sidecar" }, .want = plain, .says = null },
        .{ .args = &.{ out, "--edit", other, "--ev", "0.5" }, .want = brighter, .says = "other.bz (default)\n" },
    };
    for (cases) |c| {
        const got = try Render.bytes(&f, c.args, c.says);
        defer gpa.free(got);
        try testing.expectEqualSlices(u8, c.want, got);
    }

    // Variants: the current one, or the one named.
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.dng.bz", .data =
        \\.{ .schema = 2, .current = "natural", .variants = .{
        \\    .{ .name = "punchy", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 0.5 } } } } },
        \\    .{ .name = "natural", .edit = .{} },
        \\} }
    });
    const variants = [_]struct { args: []const []const u8, want: []const u8, says: []const u8 }{
        .{ .args = &.{out}, .want = plain, .says = "shot.dng.bz (natural)\n" },
        .{ .args = &.{ out, "--variant", "punchy" }, .want = brighter, .says = "shot.dng.bz (punchy)\n" },
    };
    for (variants) |c| {
        const got = try Render.bytes(&f, c.args, c.says);
        defer gpa.free(got);
        try testing.expectEqualSlices(u8, c.want, got);
    }
    const refused = [_]struct { args: []const []const u8, says: []const u8 }{
        .{ .args = &.{ "render", f.path, "-o", out, "--variant", "vivid" }, .says = "has no variant 'vivid'" },
        .{ .args = &.{ "render", f.path, "-o", out, "--variant", "punchy", "--no-sidecar" }, .says = "--variant and --no-sidecar together" },
        .{ .args = &.{ "render", f.path, "-o", out, "--variant", "punchy", "--edit", missing_path }, .says = "no such file" },
    };
    for (refused) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expect(r.code != .ok);
        try expectContains(r.err.written(), c.says);
    }
    try f.tmp.dir.deleteFile(testing.io, "shot.dng.bz");
    {
        var r = try runCli(&.{ "render", f.path, "-o", out, "--variant", "punchy" });
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), "no sidecar");
    }
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.dng.bz", .data = half });

    // --json names it.
    var r = try runCli(&.{ "--json", "render", f.path, "-o", out, "--backend", "cpu" });
    defer r.deinit();
    const parsed = try std.json.parseFromSlice(std.json.Value, gpa, r.out.written(), .{});
    defer parsed.deinit();
    try testing.expect(std.mem.endsWith(u8, parsed.value.object.get("written").?.object.get("sidecar").?.string, "/shot.dng.bz"));
}

test "render: sidecars that cannot be used" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    var missing_buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "s.png");
    const missing = try sibling(&f, &missing_buf, "none.bz");
    const cases = [_]struct { sidecar: []const u8, args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .sidecar = ".{\n    .schema = 1,\n    .edit = .{ .colour = 1 },\n}", .args = &.{}, .code = .invalid_input, .says = "shot.dng.bz:3:16: unknown field" },
        .{ .sidecar = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 20 } } } } }", .args = &.{}, .code = .invalid_input, .says = ":1:87: out of range" },
        .{ .sidecar = ".{ .schema = 17, .edit = .{} }", .args = &.{}, .code = .unsupported, .says = "written by a newer Bayerz (format 17; this one reads up to " ++ std.fmt.comptimePrint("{d}", .{@import("bz_edit").Sidecar.schema}) ++ ")" },
        .{ .sidecar = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"a\", .mask = .{ .{ .op = .add, .gradient = .{ .from = .{ 0, 1 }, .to = .{ 0, 1 } } } } } } } }", .args = &.{}, .code = .invalid_input, .says = "a gradient needs two different points" },
        .{ .sidecar = "", .args = &.{ "--edit", missing }, .code = .failure, .says = "none.bz: no such file" },
        .{ .sidecar = "", .args = &.{ "--edit", missing, "--no-sidecar" }, .code = .usage, .says = "--edit and --no-sidecar together" },
    };
    for (cases) |c| {
        try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.dng.bz", .data = c.sidecar });
        var args: std.ArrayList([]const u8) = .empty;
        defer args.deinit(gpa);
        try args.appendSlice(gpa, &.{ "render", f.path, "-o", out, "--backend", "cpu" });
        try args.appendSlice(gpa, c.args);
        var r = try runCli(args.items);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "s.png", .{}));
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
        .{ .name = "g.png", .crc = 0x4d5d0dc4 },
        .{ .name = "g.tif", .crc = 0x4fb59119 },
        .{ .name = "g.jpg", .crc = 0xd83e4aff },
    };
    for (cases) |c| {
        const out = try sibling(&f, &buf, c.name);
        var r = try runCli(&.{ "render", f.path, "-o", out, "--ev", "0.5", "--backend", "cpu", "--no-metadata" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, c.name, gpa, .unlimited);
        defer gpa.free(bytes);
        try testing.expectEqual(c.crc, std.hash.Crc32.hash(bytes));
    }
}

/// The EXIF stream of a file `render` wrote: JPEG's APP1, PNG's eXIf, a TIFF itself; null
/// when it has none.
fn exifOf(bytes: []const u8) ?[]const u8 {
    if (std.mem.startsWith(u8, bytes, "II*\x00")) return bytes;
    if (std.mem.startsWith(u8, bytes, "\xff\xd8")) {
        var at: usize = 2;
        while (at + 4 <= bytes.len and bytes[at] == 0xff and bytes[at + 1] != 0xdb) {
            const len = std.mem.readInt(u16, bytes[at + 2 ..][0..2], .big);
            if (bytes[at + 1] == 0xe1 and std.mem.startsWith(u8, bytes[at + 4 ..], "Exif\x00\x00")) return bytes[at + 10 .. at + 2 + len];
            at += 2 + len;
        }
        return null;
    }
    if (std.mem.startsWith(u8, bytes, "RIFF")) {
        var at: usize = 12;
        while (at + 8 <= bytes.len) {
            const len = std.mem.readInt(u32, bytes[at + 4 ..][0..4], .little);
            if (std.mem.eql(u8, bytes[at..][0..4], "EXIF")) return bytes[at + 8 ..][0..len];
            at += 8 + len + len % 2;
        }
        return null;
    }
    var at: usize = 8; // PNG
    while (at + 8 <= bytes.len) {
        const len = std.mem.readInt(u32, bytes[at..][0..4], .big);
        if (std.mem.eql(u8, bytes[at + 4 ..][0..4], "eXIf")) return bytes[at + 8 ..][0..len];
        at += 12 + len;
    }
    return null;
}

test "render: the RAW's metadata goes along, upright, the place only with --gps" {
    const gpa = testing.allocator;
    const dng = try cli_testing.describedDng(gpa);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    for ([_][]const u8{ "m.jpg", "m.png", "m.tif", "m.webp" }) |name| for ([_]bool{ false, true }) |gps| {
        const out = try sibling(&f, &buf, name);
        var r = try runCli(if (gps) &.{ "render", f.path, "-o", out, "--gps" } else &.{ "render", f.path, "-o", out });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, name, gpa, .unlimited);
        defer gpa.free(bytes);
        const m = try raw.Metadata.read(.init(exifOf(bytes).?), null);
        const e = m.exif;
        try testing.expectEqualStrings("Bayerz", e.make.?);
        try testing.expectEqualStrings("OM-1", e.model.?);
        try testing.expectEqualStrings("Bayerz " ++ core.version, e.software.?);
        try testing.expectEqualStrings("(c) Ada", e.copyright.?);
        try testing.expectEqual(1, e.orientation.?); // written upright: the camera's 6 is done
        try testing.expectEqualStrings("2024:06:01 09:05:30", e.date_time_original.?);
        try testing.expectEqual(raw.Tiff.Fraction{ .numerator = 1, .denominator = 250 }, e.exposure_time.?);
        try testing.expectEqual(raw.Tiff.Fraction{ .numerator = -1, .denominator = 3 }, e.exposure_bias.?);
        try testing.expectEqual(800, e.iso.?);
        try testing.expectEqualStrings("M.25mm F1.8", e.lens_model.?);
        const x = e.exif_ifd.?;
        if (std.mem.endsWith(u8, name, ".tif")) {
            try testing.expectEqual(null, x.int(raw.Exif.tag.pixel_x_dimension)); // TIFF's own tags say it
        } else {
            try testing.expectEqual(16, x.int(raw.Exif.tag.pixel_x_dimension).?); // turned: 16 × 24
            try testing.expectEqual(24, x.int(raw.Exif.tag.pixel_y_dimension).?);
        }
        try testing.expectEqual(1, x.int(raw.Exif.tag.color_space).?);
        if (gps) {
            const g = e.gps.?;
            try testing.expectApproxEqAbs(41.18962, raw.Exif.Gps.degrees(g.latitude, g.latitude_ref), 1e-5);
        } else try testing.expectEqual(null, e.gps);
    };

    // None of it: the golden files are these.
    for ([_][]const u8{ "n.jpg", "n.png", "n.webp" }) |name| {
        const out = try sibling(&f, &buf, name);
        var r = try runCli(&.{ "render", f.path, "-o", out, "--no-metadata" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, name, gpa, .unlimited);
        defer gpa.free(bytes);
        try testing.expectEqual(null, exifOf(bytes));
    }
    const out = try sibling(&f, &buf, "n.tif");
    var r = try runCli(&.{ "render", f.path, "-o", out, "--no-metadata", "--gps" });
    defer r.deinit();
    try testing.expectEqual(.usage, r.code);
    try expectContains(r.err.written(), "--gps and --no-metadata together");
}

test "render: a batch writes each file's metadata, in a wide space uncalibrated" {
    const gpa = testing.allocator;
    const dng = try cli_testing.describedDng(gpa);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const dir = try sibling(&f, &buf, "out/");
    try f.tmp.dir.createDirPath(testing.io, "out");
    var r = try runCli(&.{ "render", f.path, "-o", dir, "--profile", "adobe-rgb", "--gps" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    const bytes = try f.tmp.dir.readFileAlloc(testing.io, "out/shot.jpg", gpa, .unlimited);
    defer gpa.free(bytes);
    const m = try raw.Metadata.read(.init(exifOf(bytes).?), null);
    try testing.expectEqualStrings("Ada", m.exif.artist.?);
    try testing.expect(m.exif.gps != null);
    try testing.expectEqual(0xFFFF, m.exif.exif_ifd.?.int(raw.Exif.tag.color_space).?);
}

// Also golden: the CRC of each is the file of that orientation, and the first is the unturned render above.
test "golden: render: the picture comes out upright, whatever way the camera was held" {
    const gpa = testing.allocator;
    // Orientations 5 to 8 swap the sides of the 24 x 16 sensor image; 1 to 4 keep them.
    const cases = [_]struct { tag: u16, width: i64, height: i64, crc: u32 }{
        .{ .tag = 1, .width = 24, .height = 16, .crc = 0x4d5d0dc4 },
        .{ .tag = 3, .width = 24, .height = 16, .crc = 0xd0c42208 },
        .{ .tag = 6, .width = 16, .height = 24, .crc = 0x9b0f3fba },
        .{ .tag = 8, .width = 16, .height = 24, .crc = 0x24c81c13 },
    };
    for (cases) |c| {
        const dng = try developableDng(gpa, true, 1, c.tag);
        defer gpa.free(dng);
        var f: Fixture = .{ .tmp = undefined };
        try f.init("shot.dng", dng);
        defer f.deinit();
        var buf: [256]u8 = undefined;
        const out = try sibling(&f, &buf, "o.png");
        var r = try runCli(&.{ "--json", "render", f.path, "-o", out, "--ev", "0.5", "--backend", "cpu", "--no-metadata" });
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

/// Whether this machine has a GPU Bayerz can use.
fn gpuPresent() bool {
    var c = gpu.Context.init(testing.allocator, .{ .validation = false }) catch return false;
    c.deinit();
    return true;
}

test "render: the backend is chosen, said, and falls back" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try sibling(&f, &buf, "b.png");

    // The CPU, asked for: said so, and the GPU not touched.
    {
        var r = try runCli(&.{ "render", f.path, "-o", out, "--backend", "cpu" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), " bytes (cpu)\n");
    }
    // A device that does not exist: `gpu` refuses, `auto` develops on the CPU and says why.
    {
        var r = try runCli(&.{ "render", f.path, "-o", out, "--backend", "gpu", "--device", "99" });
        defer r.deinit();
        try testing.expectEqual(.failure, r.code);
        try expectContains(r.err.written(), "the GPU cannot develop it");
    }
    {
        var r = try runCli(&.{ "--json", "render", f.path, "-o", out, "--device", "99" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, gpa, r.out.written(), .{});
        defer parsed.deinit();
        const written = parsed.value.object.get("written").?.object;
        try testing.expectEqualStrings("cpu", written.get("backend").?.string);
        // The reason is named: NoDevice here, LoaderNotFound or IncompatibleDriver on a machine
        // with no Vulkan or no driver.
        try testing.expect(written.get("fallback").?.string.len > 0);
        if (gpuPresent()) try testing.expectEqualStrings("NoDevice", written.get("fallback").?.string);
    }
    if (!gpuPresent()) return error.SkipZigTest;
    // The GPU: the same picture's size and format, the device named.
    {
        var r = try runCli(&.{ "--json", "render", f.path, "-o", out, "--backend", "gpu" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, gpa, r.out.written(), .{});
        defer parsed.deinit();
        const written = parsed.value.object.get("written").?.object;
        try testing.expectEqualStrings("gpu", written.get("backend").?.string);
        try testing.expect(written.get("device").?.string.len > 0);
        try testing.expectEqual(24, written.get("width").?.integer);
        try testing.expectEqual(16, written.get("height").?.integer);
        try testing.expectEqual(.null, written.get("fallback").?);
        const bytes = try f.tmp.dir.readFileAlloc(testing.io, "b.png", gpa, .unlimited);
        defer gpa.free(bytes);
        try testing.expectEqualStrings("\x89PNG", bytes[0..4]);
    }
    // Auto, with a device present, uses it; and a file that cannot be developed is refused the
    // same way on either backend.
    {
        var r = try runCli(&.{ "render", f.path, "-o", out });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), " bytes (gpu: ");
    }
    const plain = try developableDng(gpa, false, 1, null);
    defer gpa.free(plain);
    var g: Fixture = .{ .tmp = undefined };
    try g.init("plain.dng", plain);
    defer g.deinit();
    inline for (.{ "gpu", "auto", "cpu" }) |name| {
        var r = try runCli(&.{ "render", g.path, "-o", out, "--backend", name });
        defer r.deinit();
        try testing.expectEqual(.unsupported, r.code);
        try expectContains(r.err.written(), "no colour matrix");
    }
}

test "render: --export-preset, built in or saved; options beside it win" {
    const gpa = testing.allocator;
    const dng = try developableDng(gpa, true, 1, null);
    defer gpa.free(dng);
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.dng", dng);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    var conf_buf: [256]u8 = undefined;
    const conf = try sibling(&f, &conf_buf, "conf");
    const exporting_ = @import("bz_export");
    const saved = [_]exporting_.Recipe.Preset{.{ .title = .of("Tiny"), .recipe = .{ .size = .box, .width = 12, .height = 100, .linked = true, .typed = .width, .format = .png, .space = .display_p3 } }};
    try exporting_.presets.save(gpa, testing.io, std.Io.Dir.cwd(), try std.fmt.bufPrint(&buf, "{s}/{s}", .{ conf, exporting_.presets.file_name }), &saved, null);

    // Print: TIFF, 16 bits, the whole picture; an OUT without a known extension.
    const out = try sibling(&f, &buf, "a.out");
    var r = try runWith(.{ .decoder = .in_process, .config_dir = conf }, &.{ "render", f.path, "-o", out, "--export-preset", "print" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), ": tiff, 24 × 16, 16-bit, srgb, ");
    // A saved one: width 12 linked, so 12 × 8; PNG in Display P3; -o's extension wins.
    const out2 = try sibling(&f, &buf, "b.jpg");
    var s = try runWith(.{ .decoder = .in_process, .config_dir = conf }, &.{ "render", f.path, "-o", out2, "--export-preset", "tiny" });
    defer s.deinit();
    try testing.expectEqual(.ok, s.code);
    try expectContains(s.out.written(), ": jpeg, 12 × 8, 8-bit, display-p3, ");
    // --size beside it wins over its box.
    var t = try runWith(.{ .decoder = .in_process, .config_dir = conf }, &.{ "render", f.path, "-o", out2, "--export-preset", "Tiny", "--size", "6" });
    defer t.deinit();
    try expectContains(t.out.written(), ": jpeg, 6 × 4, ");
    var u = try runWith(.{ .decoder = .in_process, .config_dir = conf }, &.{ "render", f.path, "-o", out2, "--export-preset", "nope" });
    defer u.deinit();
    try testing.expectEqual(.usage, u.code);
    try expectContains(u.err.written(), "no export preset 'nope'");
    // A 16-bit preset into a JPEG: 8 bits, no usage error. So too a stale depth on a JPEG preset.
    var v = try runWith(.{ .decoder = .in_process, .config_dir = conf }, &.{ "render", f.path, "-o", out2, "--export-preset", "print" });
    defer v.deinit();
    try testing.expectEqual(.ok, v.code);
    try expectContains(v.out.written(), ": jpeg, 24 × 16, 8-bit, ");
    var stale_buf: [256]u8 = undefined;
    const stale = [_]exporting_.Recipe.Preset{.{ .title = .of("Stale"), .recipe = .{ .format = .jpeg, .depth = .@"16" } }};
    try exporting_.presets.save(gpa, testing.io, std.Io.Dir.cwd(), try std.fmt.bufPrint(&stale_buf, "{s}/{s}", .{ conf, exporting_.presets.file_name }), &stale, null);
    const out3 = try sibling(&f, &buf, "c.out");
    var w = try runWith(.{ .decoder = .in_process, .config_dir = conf }, &.{ "render", f.path, "-o", out3, "--export-preset", "stale" });
    defer w.deinit();
    try testing.expectEqual(.ok, w.code);
    try expectContains(w.out.written(), ": jpeg, 24 × 16, 8-bit, ");
}
