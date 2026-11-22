//! Writes synthetic files of `raw.testing` for the memcheck step: the OM-1 ORF (metadata and
//! preview, no sensor data) to the first path, a small ORF with sensor data to the second, a
//! small DNG with the colour data `render` needs to the third.

const std = @import("std");
const raw = @import("bz_raw");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 4) return error.Usage;
    const gpa = init.gpa;
    const om1 = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(om1);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[1], .data = om1 });
    const px = try raw.testing.sensorPattern(gpa, 64, 48, 1);
    defer gpa.free(px);
    const sensor = try raw.testing.compressedOrf(gpa, px, 64, 48);
    defer gpa.free(sensor);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[2], .data = sensor });
    const T = raw.Tiff.tag;
    const values = try gpa.alloc(u16, 96 * 64);
    defer gpa.free(values);
    for (values, 0..) |*v, k| v.* = @intCast(300 + (k * 37) % 2500);
    const dng = try raw.testing.dngFile(gpa, values, .{
        .width = 96,
        .height = 64,
        .bits = 12,
        .ifd0_extra = &.{
            .{ .tag = T.color_matrix1, .value = .{ .srationals = &.{ .{ 9488, 10000 }, .{ -3984, 10000 }, .{ -714, 10000 }, .{ -2887, 10000 }, .{ 10945, 10000 }, .{ 2229, 10000 }, .{ -137, 10000 }, .{ 960, 10000 }, .{ 5786, 10000 } } } },
            .{ .tag = T.calibration_illuminant1, .value = .{ .shorts = &.{21} } },
            .{ .tag = T.as_shot_neutral, .value = .{ .rationals = &.{ .{ 5, 10 }, .{ 1, 1 }, .{ 7, 10 } } } },
        },
        .extra = &.{.{ .tag = T.white_level, .value = .{ .shorts = &.{4095} } }},
    });
    defer gpa.free(dng);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[3], .data = dng });
}
