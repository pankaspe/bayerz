//! Writes synthetic files of `raw.testing` for the memcheck step: the OM-1 ORF (metadata and
//! preview, no sensor data) to the first path, a small ORF with sensor data to the second.

const std = @import("std");
const raw = @import("bz_raw");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return error.Usage;
    const gpa = init.gpa;
    const om1 = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(om1);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[1], .data = om1 });
    const px = try raw.testing.sensorPattern(gpa, 64, 48, 1);
    defer gpa.free(px);
    const sensor = try raw.testing.compressedOrf(gpa, px, 64, 48);
    defer gpa.free(sensor);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[2], .data = sensor });
}
