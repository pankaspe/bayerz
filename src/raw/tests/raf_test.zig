//! Tests of the RAF container, on small files of `testing.rafFile`: its parts found, damaged files.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const loader = @import("../load.zig");
const Raf = @import("../Raf.zig");
const Metadata = @import("../Metadata.zig");
const previews = @import("../previews.zig");
const PagedFile = @import("../PagedFile.zig");
const raw_testing = @import("../testing.zig");

test "the EXIF, the records and the JPEG, each from its part" {
    const gpa = testing.allocator;
    var px: [16 * 16]u16 = @splat(100);
    const file = try raw_testing.rafFile(gpa, &px, 16, .{ .crop = .{ 2, 4, 12, 8 }, .bias = .{ -172, 100 } });
    defer gpa.free(file);
    const m = try Metadata.read(.init(file), null);
    try testing.expectEqualStrings("FUJIFILM", m.exif.make.?);
    try testing.expectEqualStrings("X-A2", m.exif.model.?);
    try testing.expectEqual(200, m.exif.iso.?);
    try testing.expectEqual(6, m.exif.orientation.?);
    const r = m.raf.?;
    try testing.expectEqual([2]u16{ 2, 4 }, r.words(Raf.id.crop_origin, 2).?);
    try testing.expectEqual(null, r.words(Raf.id.crop_origin, 3));
    try testing.expectEqual(null, r.record(Raf.id.xtrans, 36));
    try testing.expectEqual(16, r.frame.?.int(Raf.tag.width).?);
    try testing.expectEqualStrings("II*\x00", file[r.offsetOf(m.tiff.src)..][0..4]);

    const found = previews.find(m);
    try testing.expectEqual(1, found.len);
    try testing.expectEqual(148, found.slice()[0].offset);
    try testing.expectEqual(96, found.slice()[0].width);

    // Read block by block, the same.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.RAF", .data = file });
    const handle = try tmp.dir.openFile(testing.io, "a.RAF", .{});
    defer handle.close(testing.io);
    var paged: PagedFile = try .init(gpa, testing.io, handle);
    defer paged.deinit(gpa);
    try testing.expectEqual(found.slice()[0], previews.find(try Metadata.read(paged.source(), null)).slice()[0]);
}

test "without its parts" {
    const gpa = testing.allocator;
    var px: [16 * 16]u16 = @splat(100);
    const file = try raw_testing.rafFile(gpa, &px, 16, .{});
    defer gpa.free(file);
    const cases = [_]struct { usize, anyerror, []const u8 }{
        .{ 84, error.InvalidData, "raf without its jpeg" },
        .{ 92, error.Unsupported, "raf without a colour filter pattern" },
        .{ 100, error.Unsupported, "raf without its sizes" },
    };
    for (cases) |c| {
        const broken = try gpa.dupe(u8, file);
        defer gpa.free(broken);
        @memset(broken[c[0]..][0..4], 0xFF);
        // No directory and no size to go by.
        if (c[0] == 100) broken[std.mem.indexOf(u8, broken, "\x01\x00\x00\x04").?] = 0x7F;
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c[1], loader.load(gpa, testing.io, .init(broken), &d));
        try testing.expectEqualStrings(c[2], d.reason);
    }
    try testing.expectError(error.InvalidIfd, Metadata.read(.init("FUJIFILMCCD-RAW 0201"), null));
}

/// Four radii, the last past the corner, and their values.
const curve = [_][2]i32{ .{ 300, 1 }, .{ 0, 1 }, .{ 1, 3 }, .{ 2, 3 }, .{ 1, 1 }, .{ 99, 1 }, .{ 98, 1 }, .{ 96, 1 }, .{ 90, 1 } };

fn loadAny(gpa: Allocator, bytes: []const u8) !void {
    var image = loader.load(gpa, core.testing.fuzz_io, .init(bytes), null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    image.deinit(gpa);
}

fn describe(_: Allocator, bytes: []const u8) !void {
    const m = try Metadata.read(.init(bytes), null);
    std.mem.doNotOptimizeAway(previews.find(m).len);
}

test "damaged: cut anywhere, a byte changed, allocation failure, fuzz" {
    const gpa = testing.allocator;
    var flat: [16 * 8]u16 = @splat(300);
    const file = try raw_testing.rafFile(gpa, &flat, 16, .{
        .model = "M\x00",
        .packing = .low12,
        .fuji = .{ .bits = 12 },
        .distortion = &curve,
        .vignetting = &curve,
    });
    defer gpa.free(file);
    try testing.expect(file.len <= core.testing.max_fuzz_input);
    var whole = try loader.load(gpa, testing.io, .init(file), null);
    whole.deinit(gpa);

    try core.testing.expectAllocationFailureSafe(loadAny, file);
    for (0..file.len) |n| try loadAny(gpa, file[0..n]);
    const broken = try gpa.dupe(u8, file);
    defer gpa.free(broken);
    for (broken) |*b| for ([_]u8{ 0x00, 0x01, 0xFF }) |v| {
        const was = b.*;
        b.* = v;
        try loadAny(gpa, broken);
        describe(gpa, broken) catch {};
        b.* = was;
    };
    try core.testing.fuzzParser(loadAny, &.{file});
}
