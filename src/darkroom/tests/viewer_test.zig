const std = @import("std");
const darkroom = @import("../root.zig");
const Library = darkroom.Library;
const Viewer = @import("../viewer.zig");
const testing = std.testing;
const io = testing.io;

fn listed(names: []const struct { []const u8, bool }) !Library {
    var lib: Library = .init(testing.allocator, io);
    errdefer lib.deinit();
    for (names) |n| try lib.entries.append(testing.allocator, .{ .name = n[0], .folder = n[1] });
    return lib;
}

test "neighbours: the photos before and after, folders skipped" {
    var lib = try listed(&.{ .{ "Alps", true }, .{ "trip", true }, .{ "a.ORF", false }, .{ "b.ORF", false }, .{ "c.ORF", false } });
    defer lib.deinit();
    var n = Viewer.neighbours(&lib, 2);
    try testing.expectEqual(@as(?usize, 3), n.next);
    try testing.expectEqual(@as(?usize, null), n.previous);
    n = Viewer.neighbours(&lib, 3);
    try testing.expectEqual(@as(?usize, 4), n.next);
    try testing.expectEqual(@as(?usize, 2), n.previous);
    n = Viewer.neighbours(&lib, 4);
    try testing.expectEqual(@as(?usize, null), n.next);
    try testing.expectEqual(@as(?usize, 2), Viewer.end(&lib, false));
    try testing.expectEqual(@as(?usize, 4), Viewer.end(&lib, true));
}

test "neighbours: a folder of folders has no photos" {
    var lib = try listed(&.{ .{ "Alps", true }, .{ "trip", true } });
    defer lib.deinit();
    try testing.expectEqual(@as(?usize, null), Viewer.end(&lib, false));
    try testing.expectEqual(@as(?usize, null), Viewer.end(&lib, true));
    try testing.expectEqual(@as(?usize, null), Viewer.neighbours(&lib, 0).next);
}

test "bilinear: flat stays flat, a ramp is filled in between" {
    const flat: [4]u32 = @splat(0xff336699);
    var out: [36]u32 = undefined;
    Viewer.bilinear(&flat, 2, 2, &out, 6, 6);
    for (out) |x| try testing.expectEqual(@as(u32, 0xff336699), x);
    // Black to white over two pixels made four: the ends kept, the middle between.
    const ramp = [_]u32{ 0xff000000, 0xffffffff };
    var wide: [4]u32 = undefined;
    Viewer.bilinear(&ramp, 2, 1, &wide, 4, 1);
    try testing.expectEqual(@as(u32, 0xff000000), wide[0]);
    try testing.expectEqual(@as(u32, 0xffffffff), wide[3]);
    const mid = wide[1] & 0xff;
    try testing.expect(mid > 0x30 and mid < 0x80);
    try testing.expectEqual(mid, wide[1] >> 16 & 0xff);
    // Made smaller works too.
    var one: [1]u32 = undefined;
    Viewer.bilinear(&ramp, 2, 1, &one, 1, 1);
    try testing.expect(one[0] & 0xff > 0x60 and one[0] & 0xff < 0xa0);
}
