//! Prints the camera database entry (`src/raw/cameras.zon`) of the camera that took a DNG:
//! make, model, the white level, the default exposure and the colour matrices of each
//! calibration illuminant,
//! with the program that wrote it as the source. Meant for DNGs written by a converter from a camera's own RAW files.
//! Left out: camera calibrations (they belong to one unit, not to the model) and forward
//! matrices (part of the converter's own profile).
//!
//! Usage: camera-entry FILE.dng
//! Exit code: 0 printed, 1 the file has no usable calibration, 2 usage error.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const Writer = std.Io.Writer;
const SensorImage = raw.SensorImage;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buf);
    const out = &stdout.interface;
    defer out.flush() catch {};
    if (args.len != 2) {
        try out.writeAll("Usage: camera-entry FILE.dng\n");
        return 2;
    }
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, args[1], gpa, .limited64(core.limits.max_file_size));
    defer gpa.free(bytes);
    var diag: core.Diagnostic = .{ .reason = "" };
    const m = raw.Metadata.read(.init(bytes), &diag) catch |err| {
        try out.print("{s}: {t}: {f}\n", .{ args[1], err, diag });
        return 1;
    };
    if (m.ifd0.find(raw.Tiff.tag.dng_version) == null) {
        try out.print("{s}: not a DNG\n", .{args[1]});
        return 1;
    }
    const color = raw.loader.dngColor(m.ifd0);
    if (color.source == .none) {
        try out.print("{s}: no usable colour matrix\n", .{args[1]});
        return 1;
    }
    const make = m.exif.make orelse return missing(out, args[1], "make");
    const model = m.exif.model orelse return missing(out, args[1], "model");
    // Where the converter takes the sensor to clip; the loader uses it only when below what
    // the camera's own file states.
    var image = raw.loader.fromMetadata(gpa, io, m, null) catch |err| {
        try out.print("{s}: sensor data not read: {t}\n", .{ args[1], err });
        return 1;
    };
    defer image.deinit(gpa);
    const white: ?f32 = if (std.mem.allEqual(f32, &image.white, image.white[0])) image.white[0] else null;
    try entry(out, make, model, std.mem.trim(u8, m.exif.software orelse "unknown software", " "), white, color);
    return 0;
}

fn missing(out: *Writer, path: []const u8, what: []const u8) !u8 {
    try out.print("{s}: no camera {s}\n", .{ path, what });
    return 1;
}

/// The ZON of one entry.
fn entry(w: *Writer, make: []const u8, model: []const u8, software: []const u8, white: ?f32, color: SensorImage.Color) !void {
    try w.print("    .{{\n        .make = \"{f}\",\n        .model = \"{f}\",\n", .{ std.zig.fmtString(make), std.zig.fmtString(model) });
    try w.print("        .source = \"{f}\",\n", .{std.zig.fmtString(software)});
    if (white) |v| try w.print("        .white = {d},\n", .{v});
    if (color.baseline_exposure != 0) try w.print("        .baseline_exposure = {d},\n", .{color.baseline_exposure});
    try w.writeAll("        .calibrations = .{\n");
    for (color.calibrations) |maybe| {
        const cal = maybe orelse continue;
        const name = std.enums.tagName(SensorImage.Illuminant, cal.illuminant) orelse return error.UnnamedIlluminant;
        try w.print("            .{{\n                .illuminant = .{s},\n", .{name});
        try matrix(w, "color_matrix", cal.color_matrix);
        try w.writeAll("            },\n");
    }
    try w.writeAll("        },\n    },\n");
}

fn matrix(w: *Writer, name: []const u8, m: SensorImage.Matrix) !void {
    try w.print("                .{s} = .{{ ", .{name});
    for (m, 0..) |v, k| try w.print("{d}{s}", .{ v, if (k < 8) ", " else "" });
    try w.writeAll(" },\n");
}

test entry {
    var out: Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    var color: SensorImage.Color = .{ .source = .file, .baseline_exposure = 0.37 };
    color.calibrations[1] = .{ .illuminant = .d65, .color_matrix = .{ 0.9488, -0.3984, -0.0714, -0.2887, 1.0945, 0.2229, -0.0137, 0.096, 0.5786 }, .forward_matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 } };
    try entry(&out.writer, "OM Digital Solutions", "OM-\"1\"", "Converter 1.0", 4000, color);
    try std.testing.expectEqualStrings(
        \\    .{
        \\        .make = "OM Digital Solutions",
        \\        .model = "OM-\"1\"",
        \\        .source = "Converter 1.0",
        \\        .white = 4000,
        \\        .baseline_exposure = 0.37,
        \\        .calibrations = .{
        \\            .{
        \\                .illuminant = .d65,
        \\                .color_matrix = .{ 0.9488, -0.3984, -0.0714, -0.2887, 1.0945, 0.2229, -0.0137, 0.096, 0.5786 },
        \\            },
        \\        },
        \\    },
        \\
    , out.written());
}
