//! Helpers for the CLI's tests: run `bayerz` in-process, files in a temporary directory.
//! Only referenced from tests.

const std = @import("std");
const testing = std.testing;
const raw = @import("bz_raw");
const cli = @import("root.zig");

/// The output of one `bayerz` run.
pub const Run = struct {
    code: cli.ExitCode,
    out: std.Io.Writer.Allocating,
    err: std.Io.Writer.Allocating,

    pub fn deinit(r: *Run) void {
        r.out.deinit();
        r.err.deinit();
    }
};

pub fn runCli(args: []const []const u8) !Run {
    return runWith(.{ .decoder = .in_process }, args);
}

/// As `runCli`, with the output taken for a terminal.
pub fn runCliOnTerminal(args: []const []const u8) !Run {
    return runWith(.{ .decoder = .in_process, .terminal = true }, args);
}

pub fn runWith(setup: cli.Setup, args: []const []const u8) !Run {
    var r: Run = .{ .code = .ok, .out = .init(testing.allocator), .err = .init(testing.allocator) };
    errdefer r.deinit();
    r.code = try cli.run(testing.allocator, testing.io, setup, args, &r.out.writer, &r.err.writer);
    return r;
}

/// A temporary directory with `name` holding `bytes`; `path` is relative to the cwd.
pub const Fixture = struct {
    tmp: testing.TmpDir,
    path_buf: [128]u8 = undefined,
    path: []const u8 = "",

    pub fn init(f: *Fixture, name: []const u8, bytes: []const u8) !void {
        f.tmp = testing.tmpDir(.{});
        errdefer f.tmp.cleanup();
        try f.tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = bytes });
        f.path = try std.fmt.bufPrint(&f.path_buf, ".zig-cache/tmp/{s}/{s}", .{ &f.tmp.sub_path, name });
    }

    pub fn deinit(f: *Fixture) void {
        f.tmp.cleanup();
    }
};

pub fn om1File(f: *Fixture) !void {
    const bytes = try raw.testing.omSystemOrf(testing.allocator);
    defer testing.allocator.free(bytes);
    try f.init("om1.orf", bytes);
}

pub fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.indexOf(u8, haystack, needle) == null) {
        std.debug.print("missing: \"{s}\"\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedSubstring;
    }
}

const T = raw.Tiff.tag;

const cm_d65 = [9][2]i32{ .{ 9488, 10000 }, .{ -3984, 10000 }, .{ -714, 10000 }, .{ -2887, 10000 }, .{ 10945, 10000 }, .{ 2229, 10000 }, .{ -137, 10000 }, .{ 960, 10000 }, .{ 5786, 10000 } };

/// A 24 × 16 RGGB DNG with a colour matrix and a neutral: everything `render` needs.
pub fn developableDng(gpa: std.mem.Allocator, with_color: bool, samples: u8, orientation: ?u16) ![]u8 {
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

/// `developableDng` (with colour, one sample) that says who made it, with what, and where.
pub fn describedDng(gpa: std.mem.Allocator) ![]u8 {
    const v = try gpa.alloc(u16, @as(usize, 24) * 16);
    defer gpa.free(v);
    for (v, 0..) |*x, k| x.* = @intCast(300 + (k * 37) % 2500);
    const G = raw.Exif.gps_tag;
    const X = raw.Exif.tag;
    return raw.testing.dngFile(gpa, v, .{
        .width = 24,
        .height = 16,
        .bits = 12,
        .ifd0_extra = &.{
            .{ .tag = T.color_matrix1, .value = .{ .srationals = &cm_d65 } },
            .{ .tag = T.calibration_illuminant1, .value = .{ .shorts = &.{21} } },
            .{ .tag = T.as_shot_neutral, .value = .{ .rationals = &.{ .{ 5, 10 }, .{ 1, 1 }, .{ 7, 10 } } } },
            .{ .tag = T.model, .value = .{ .ascii = "OM-1\x00" } },
            .{ .tag = T.orientation, .value = .{ .shorts = &.{6} } },
            .{ .tag = T.artist, .value = .{ .ascii = "Ada\x00" } },
            .{ .tag = T.copyright, .value = .{ .ascii = "(c) Ada\x00" } },
        },
        .extra = &.{.{ .tag = T.white_level, .value = .{ .shorts = &.{4095} } }},
        .exif = &.{
            .{ .tag = X.exposure_time, .value = .{ .rationals = &.{.{ 1, 250 }} } },
            .{ .tag = X.f_number, .value = .{ .rationals = &.{.{ 28, 10 }} } },
            .{ .tag = X.iso, .value = .{ .shorts = &.{800} } },
            .{ .tag = X.date_time_original, .value = .{ .ascii = "2024:06:01 09:05:30\x00" } },
            .{ .tag = X.exposure_bias, .value = .{ .srationals = &.{.{ -1, 3 }} } },
            .{ .tag = X.focal_length, .value = .{ .rationals = &.{.{ 25, 1 }} } },
            .{ .tag = X.lens_model, .value = .{ .ascii = "M.25mm F1.8\x00" } },
        },
        .gps = &.{
            .{ .tag = G.latitude_ref, .value = .{ .ascii = "N\x00" } },
            .{ .tag = G.latitude, .value = .{ .rationals = &.{ .{ 41, 1 }, .{ 11, 1 }, .{ 2262, 100 } } } },
            .{ .tag = G.longitude_ref, .value = .{ .ascii = "E\x00" } },
            .{ .tag = G.longitude, .value = .{ .rationals = &.{ .{ 2, 1 }, .{ 30, 1 }, .{ 0, 1 } } } },
        },
    });
}

/// `developableDng` (with colour, one sample) whose camera brightens its pictures by
/// `stops[0] / stops[1]` (the DNG's BaselineExposure).
pub fn brightenedDng(gpa: std.mem.Allocator, stops: [2]i32) ![]u8 {
    const v = try gpa.alloc(u16, @as(usize, 24) * 16);
    defer gpa.free(v);
    for (v, 0..) |*x, k| x.* = @intCast(300 + (k * 37) % 2500);
    const ifd0 = [_]raw.testing.TiffBuilder.Field{
        .{ .tag = T.color_matrix1, .value = .{ .srationals = &cm_d65 } },
        .{ .tag = T.calibration_illuminant1, .value = .{ .shorts = &.{21} } },
        .{ .tag = T.as_shot_neutral, .value = .{ .rationals = &.{ .{ 5, 10 }, .{ 1, 1 }, .{ 7, 10 } } } },
        .{ .tag = T.baseline_exposure, .value = .{ .srationals = &.{stops} } },
    };
    return raw.testing.dngFile(gpa, v, .{
        .width = 24,
        .height = 16,
        .bits = 12,
        .samples = 1,
        .ifd0_extra = &ifd0,
        .extra = &.{.{ .tag = T.white_level, .value = .{ .shorts = &.{4095} } }},
    });
}

pub fn sibling(f: *const Fixture, buf: []u8, name: []const u8) ![]const u8 {
    const dir = std.Io.Dir.path.dirname(f.path).?;
    return std.fmt.bufPrint(buf, "{s}/{s}", .{ dir, name });
}

/// `f` holding a developable DNG, `shot.dng`.
pub fn developableFile(f: *Fixture) !void {
    const dng = try developableDng(testing.allocator, true, 1, null);
    defer testing.allocator.free(dng);
    try f.init("shot.dng", dng);
}

/// What `get` prints, before the exposures, for what runs without an edit naming it.
pub const implied_lines = "hot_pixels.threshold = 2\nhighlights.method = reconstruct\nchromatic_aberration.lateral = true\nchromatic_aberration.fringe = low\ndemosaic.false_colour = low\nlens.distortion = true\nlens.vignetting = true\ncrop.angle = 0\ncrop.aspect = original\ncrop.x = 50\ncrop.y = 50\ncrop.width = 100\ncrop.height = 100\nwhite_balance.preset = as_shot\nwhite_balance.adaptation = 100\ncapture_sharpening.amount = 100\ncapture_sharpening.radius = 0.7\ncapture_sharpening.auto_radius = true\ncapture_sharpening.iterations = 10\ncapture_sharpening.threshold = 1\n";

/// What `get` prints for AgX at its defaults.
pub const agx_lines = "agx.white = 6.5\nagx.black = -10\nagx.range_scaling = 0\nagx.contrast = 0\nagx.pivot = 0\nagx.toe = 2.65\nagx.shoulder = 2.54\nagx.pivot_output = 0\nagx.toe_start = 0\nagx.shoulder_start = 0\nagx.target_black = 0\nagx.target_white = 100\nagx.saturation = 0\nagx.brightness = 0\nagx.preserve_hue = 0\n";
