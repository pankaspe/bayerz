const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const webp = @import("../webp.zig");
const exif = @import("../exif.zig");
const color = @import("../color.zig");
const Raster = @import("../Raster.zig");
const reader = @import("vp8l_reader.zig");
const lossy_reader = @import("vp8_reader.zig");

const pixels = [_]u8{ 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160, 170, 180 };
const raster: Raster = .{ .width = 3, .height = 2, .channels = .rgb, .samples = .{ .@"8" = &pixels } };

/// The chunks of a file: each kind and its data, sizes and padding checked.
const Chunks = struct {
    kinds: [4][4]u8 = undefined,
    data: [4][]const u8 = undefined,
    n: usize = 0,

    fn of(file: []const u8) !Chunks {
        var c: Chunks = .{};
        try testing.expectEqualStrings("RIFF", file[0..4]);
        try testing.expectEqual(file.len - 8, std.mem.readInt(u32, file[4..8], .little));
        try testing.expectEqualStrings("WEBP", file[8..12]);
        var at: usize = 12;
        while (at < file.len) {
            const len = std.mem.readInt(u32, file[at + 4 ..][0..4], .little);
            c.kinds[c.n] = file[at..][0..4].*;
            c.data[c.n] = file[at + 8 ..][0..len];
            c.n += 1;
            at += 8 + len;
            if (len % 2 == 1) {
                try testing.expectEqual(0, file[at]);
                at += 1;
            }
        }
        try testing.expectEqual(file.len, at);
        return c;
    }
};

fn write(gpa: Allocator, r: Raster, options: webp.Options) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    // The only way an allocating writer fails is by running out of memory.
    webp.encode(gpa, testing.io, &out.writer, r, options) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
        else => |e| return e,
    };
    return out.toOwnedSlice();
}

test "a picture alone is a simple file" {
    const gpa = testing.allocator;
    const file = try write(gpa, raster, .{ .color = .srgb });
    defer gpa.free(file);
    const c = try Chunks.of(file);
    try testing.expectEqual(1, c.n);
    try testing.expectEqualStrings("VP8L", &c.kinds[0]);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const got = try reader.read(arena.allocator(), c.data[0]);
    for (got.pixels, 0..) |p, i| try testing.expectEqual(0xff000000 | @as(u32, pixels[i * 3]) << 16 | @as(u32, pixels[i * 3 + 1]) << 8 | pixels[i * 3 + 2], p);
}

test "with a quality the picture is lossy, in the same container" {
    const gpa = testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const fields: exif.Fields = .{ .model = "OM-1" };
    const file = try write(gpa, raster, .{ .quality = 90, .metadata = &fields });
    defer gpa.free(file);
    const c = try Chunks.of(file);
    try testing.expectEqual(3, c.n);
    for ([_][]const u8{ "VP8X", "VP8 ", "EXIF" }, c.kinds[0..3]) |want, *got| try testing.expectEqualStrings(want, got);
    const got = try lossy_reader.read(arena.allocator(), c.data[1]);
    try testing.expectEqual(3, got.width);
    try testing.expectEqual(2, got.height);
    for ([_]u8{ 0, 101 }) |q| try testing.expectError(error.InvalidQuality, write(gpa, raster, .{ .quality = q }));
}

test "a profile and EXIF come around the picture, announced first" {
    const gpa = testing.allocator;
    var buf: [128]u8 = undefined;
    const profile = color.testProfile(&buf);
    const fields: exif.Fields = .{ .make = "OM Digital Solutions", .model = "OM-1" };
    const file = try write(gpa, raster, .{ .color = .{ .icc = .{ .data = profile } }, .metadata = &fields });
    defer gpa.free(file);
    const c = try Chunks.of(file);
    try testing.expectEqual(4, c.n);
    for ([_][]const u8{ "VP8X", "ICCP", "VP8L", "EXIF" }, &c.kinds) |want, *got| try testing.expectEqualStrings(want, got);
    try testing.expectEqualSlices(u8, &.{ 0x28, 0, 0, 0, 2, 0, 0, 1, 0, 0 }, c.data[0]);
    try testing.expectEqualSlices(u8, profile, c.data[1]);
    try testing.expectEqualStrings("II\x2a\x00", c.data[3][0..4]);
    try testing.expect(std.mem.indexOf(u8, c.data[3], "OM-1") != null);

    const bare = try write(gpa, raster, .{ .metadata = &fields });
    defer gpa.free(bare);
    const b = try Chunks.of(bare);
    try testing.expectEqual(3, b.n);
    try testing.expectEqual(0x08, b.data[0][0]);
}

test "what a WebP cannot hold is refused" {
    const gpa = testing.allocator;
    const wide = try gpa.alloc(u8, webp.max_side + 1);
    defer gpa.free(wide);
    @memset(wide, 9);
    const deep = [_]u16{ 1, 2, 3 };
    try testing.expectError(error.SideTooLong, write(gpa, .{ .width = webp.max_side + 1, .height = 1, .channels = .grey, .samples = .{ .@"8" = wide } }, .{}));
    try testing.expectError(error.SideTooLong, write(gpa, .{ .width = 1, .height = webp.max_side + 1, .channels = .grey, .samples = .{ .@"8" = wide } }, .{}));
    try testing.expectError(error.CmykUnsupported, write(gpa, .{ .width = 1, .height = 1, .channels = .cmyk, .samples = .{ .@"8" = wide[0..4] } }, .{}));
    try testing.expectError(error.DepthUnsupported, write(gpa, .{ .width = 1, .height = 1, .channels = .rgb, .samples = .{ .@"16" = &deep } }, .{}));
    try testing.expectError(error.InvalidRaster, write(gpa, .{ .width = 2, .height = 2, .channels = .rgb, .samples = .{ .@"8" = wide[0..3] } }, .{}));
    // The longest side there is.
    const most = try write(gpa, .{ .width = webp.max_side, .height = 1, .channels = .grey, .samples = .{ .@"8" = wide[0..webp.max_side] } }, .{});
    gpa.free(most);
}

fn writeAndFree(gpa: Allocator, r: Raster, quality: ?u8) !void {
    var buf: [128]u8 = undefined;
    const fields: exif.Fields = .{ .model = "OM-1" };
    const file = try write(gpa, r, .{ .quality = quality, .color = .{ .icc = .{ .data = color.testProfile(&buf) } }, .metadata = &fields, .threads = 2 });
    gpa.free(file);
}

test "failing allocations end cleanly" {
    var px: [70 * 40]u8 = undefined;
    for (&px, 0..) |*v, i| v.* = @truncate(i * i / 7);
    for ([_]?u8{ null, 80 }) |quality| try testing.checkAllAllocationFailures(testing.allocator, writeAndFree, .{ Raster{ .width = 70, .height = 40, .channels = .grey, .samples = .{ .@"8" = &px } }, quality });
}
