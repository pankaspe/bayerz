//! Raises the version word of a SPIR-V module Zig wrote to 1.3.
//!
//! Zig's SPIR-V backend writes version 1.0 but uses the `StorageBuffer` storage class, which
//! 1.0 only allows with an extension the module does not declare: `spirv-val` and the Khronos
//! validation layer refuse it (the drivers let it pass). The class is core in 1.3, which every
//! Vulkan 1.2 device accepts; nothing else in the module changes.
//!
//! Usage: spirv-fix IN.spv OUT.spv

const std = @import("std");

const magic: u32 = 0x07230203;
const version_1_3: u32 = 0x00010300;

/// The module with its version word raised to 1.3 (never lowered).
pub fn raise(gpa: std.mem.Allocator, module: []const u8) error{ NotSpirv, OutOfMemory }![]u8 {
    if (module.len < 20 or module.len % 4 != 0) return error.NotSpirv;
    if (std.mem.readInt(u32, module[0..4], .little) != magic) return error.NotSpirv;
    const out = try gpa.dupe(u8, module);
    if (std.mem.readInt(u32, out[4..8], .little) < version_1_3) std.mem.writeInt(u32, out[4..8], version_1_3, .little);
    return out;
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [256]u8 = undefined;
    var stderr: std.Io.File.Writer = .init(.stderr(), io, &buf);
    const err = &stderr.interface;
    defer err.flush() catch {};
    if (args.len != 3) {
        try err.writeAll("Usage: spirv-fix IN.spv OUT.spv\n");
        return 2;
    }
    const cwd = std.Io.Dir.cwd();
    const module = try cwd.readFileAlloc(io, args[1], gpa, .limited64(64 << 20));
    defer gpa.free(module);
    const fixed = raise(gpa, module) catch |e| {
        try err.print("spirv-fix: {s} is not a SPIR-V module ({t})\n", .{ args[1], e });
        return 1;
    };
    defer gpa.free(fixed);
    try cwd.writeFile(io, .{ .sub_path = args[2], .data = fixed });
    return 0;
}

test "the version is raised, never lowered, and only that word changes" {
    const gpa = std.testing.allocator;
    var module: [24]u8 = @splat(0xAB);
    std.mem.writeInt(u32, module[0..4], magic, .little);
    std.mem.writeInt(u32, module[4..8], 0x00010000, .little);
    const fixed = try raise(gpa, &module);
    defer gpa.free(fixed);
    try std.testing.expectEqual(version_1_3, std.mem.readInt(u32, fixed[4..8], .little));
    try std.testing.expectEqualSlices(u8, module[8..], fixed[8..]);
    std.mem.writeInt(u32, module[4..8], 0x00010500, .little);
    const kept = try raise(gpa, &module);
    defer gpa.free(kept);
    try std.testing.expectEqual(@as(u32, 0x00010500), std.mem.readInt(u32, kept[4..8], .little));
}

test "what is not a module is refused" {
    const gpa = std.testing.allocator;
    try std.testing.expectError(error.NotSpirv, raise(gpa, "short"));
    try std.testing.expectError(error.NotSpirv, raise(gpa, &@as([24]u8, @splat(0))));
    var odd: [21]u8 = @splat(0);
    std.mem.writeInt(u32, odd[0..4], magic, .little);
    try std.testing.expectError(error.NotSpirv, raise(gpa, &odd));
}
