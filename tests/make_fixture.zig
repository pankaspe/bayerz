//! Writes the synthetic OM-1 ORF of `raw.testing` to the path given, for the memcheck step.

const std = @import("std");
const raw = @import("bz_raw");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.Usage;
    const bytes = try raw.testing.omSystemOrf(init.gpa);
    defer init.gpa.free(bytes);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[1], .data = bytes });
}
