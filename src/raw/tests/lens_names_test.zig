//! Tests of the lenses told by a number.

const std = @import("std");
const testing = std.testing;
const lens_names = @import("../lens_names.zig");
const Metadata = @import("../Metadata.zig");
const raw_testing = @import("../testing.zig");

test "numbers in order, each once, every name a name" {
    inline for (.{ lens_names.pentax_names, lens_names.samsung_names }) |names| {
        for (names[1..], names[0 .. names.len - 1]) |b, a| try testing.expect(a[0] < b[0]);
        for (names) |n| {
            try testing.expect(n[1].len >= 5 and n[1].len < 80);
            for (n[1]) |c| try testing.expect(c >= ' ' and c < 127);
        }
    }
}

test "a number found, one shared by several lenses or unknown not named" {
    try testing.expectEqualStrings("smc PENTAX-DA* 50-135mm F2.8 ED [IF] SDM", lens_names.pentax(8, 241).?);
    try testing.expectEqualStrings("K or M lens", lens_names.pentax(1, 0).?);
    try testing.expectEqual(null, lens_names.pentax(8, 255));
    try testing.expectEqual(null, lens_names.pentax(0, 0));
    try testing.expectEqualStrings("Samsung NX 300mm F2.8 ED OIS", lens_names.samsung(21).?);
    try testing.expectEqual(null, lens_names.samsung(0));
    try testing.expectEqual(null, lens_names.samsung(999));
}

test "the lens of a file, by its maker's number" {
    const gpa = testing.allocator;
    const px: [48 * 10]u16 = @splat(100);
    const Case = struct { make: []const u8 = "PENTAX\x00", lens: []const u8, name: ?[]const u8 };
    for ([_]Case{
        .{ .lens = &.{ 4, 252 }, .name = "smc PENTAX-DA 18-55mm F3.5-5.6 AL" },
        .{ .lens = &.{ 7, 223 }, .make = "SAMSUNG\x00", .name = "Samsung/Schneider D-XENON 18-55mm F3.5-5.6 II" },
        .{ .lens = &.{ 3, 44 }, .name = null },
        .{ .lens = &.{4}, .name = null },
    }) |c| for ([_]@FieldType(raw_testing.PefOptions, "style"){ .aoc, .pentax }) |style| {
        const file = try raw_testing.pefFile(gpa, &px, 48, .{ .make = c.make, .style = style, .note = &.{.{ .tag = 0x3F, .value = .{ .bytes = c.lens } }} });
        defer gpa.free(file);
        try expectLens(c.name, file);
    };
    for ([_][]const u8{ "SAMSUNG\x00", "RICOH\x00", "RICOHX\x00" }, [_]bool{ true, true, false }) |head, known| {
        const file = try raw_testing.pefFile(gpa, &px, 48, .{ .make = "RICOH\x00", .head = head, .note = &.{.{ .tag = 0x3F, .value = .{ .bytes = &.{ 31, 1 } } }} });
        defer gpa.free(file);
        try expectLens(if (known) "18.3mm F2.8" else null, file);
    }
    for ([_]u32{ 8, 0, 70000 }, [_]?[]const u8{ "Samsung NX 16mm F2.4 Pancake", null, null }) |number, name| {
        const file = try raw_testing.srwFile(gpa, &px, 48, .{ .note = &.{.{ .tag = 0xA003, .value = .{ .longs = &.{number} } }} });
        defer gpa.free(file);
        try expectLens(name, file);
    }
}

fn expectLens(name: ?[]const u8, file: []const u8) !void {
    const m = try Metadata.read(.init(file), null);
    var buf: [64]u8 = undefined;
    const got = m.lensName(&buf);
    if (name) |n| try testing.expectEqualStrings(n, got orelse return error.NoName) else try testing.expectEqual(null, got);
}
