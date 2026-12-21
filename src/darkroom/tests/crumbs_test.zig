const std = @import("std");
const builtin = @import("builtin");
const crumbs = @import("../crumbs.zig");
const testing = std.testing;

fn names(cs: []const crumbs.Crumb, buf: []u8) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    for (cs, 0..) |c, i| {
        if (i > 0) w.writeAll("|") catch unreachable;
        w.writeAll(if (c.name.len == 0) "…" else c.name) catch unreachable;
    }
    return w.buffered();
}

test "within Folders the path starts at the folder added" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var buf: [256]u8 = undefined;
    const cs = try crumbs.of(arena.allocator(), "/run/media/x/DATA/fotografia/piramide vincent", "/run/media/x/DATA/fotografia");
    try testing.expectEqualStrings("fotografia|piramide vincent", names(cs, &buf));
    try testing.expectEqualStrings("/run/media/x/DATA/fotografia", cs[0].path);
    try testing.expectEqualStrings("/run/media/x/DATA/fotografia/piramide vincent", cs[1].path);
    // The folder added itself: one part.
    const one = try crumbs.of(arena.allocator(), "/data/foto", "/data/foto");
    try testing.expectEqualStrings("foto", names(one, &buf));
}

test "outside Folders the start is left out past a few parts" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var buf: [256]u8 = undefined;
    const short = try crumbs.of(arena.allocator(), "/home/me/foto", null);
    try testing.expectEqualStrings("home|me|foto", names(short, &buf));
    const long = try crumbs.of(arena.allocator(), "/run/media/x/DATA/fotografia/piramide vincent", null);
    try testing.expectEqualStrings("…|x|DATA|fotografia|piramide vincent", names(long, &buf));
    // The ellipsis goes to the last part left out.
    try testing.expectEqualStrings("/run/media", long[0].path);
    // A root that does not hold the folder is not used; the file system's root shows nothing.
    const other = try crumbs.of(arena.allocator(), "/a/b", "/c");
    try testing.expectEqualStrings("a|b", names(other, &buf));
    try testing.expectEqual(@as(usize, 0), (try crumbs.of(arena.allocator(), "/", null)).len);
}
