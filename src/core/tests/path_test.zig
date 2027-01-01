const std = @import("std");
const testing = std.testing;
const path = @import("../path.zig");

test "where a path starts" {
    const Case = struct { []const u8, usize, usize };
    for ([_]Case{
        .{ "", 0, 0 },
        .{ "a/b", 0, 0 },
        .{ "/", 1, 1 },
        .{ "/a/b", 1, 1 },
        .{ "C:/", 0, 3 },
        .{ "c:\\Photos", 0, 3 },
        .{ "C:", 0, 0 },
        .{ "C:a", 0, 0 },
        .{ "1:/a", 0, 0 },
        .{ "//server/share", 1, 14 },
        .{ "//server/share/a", 1, 15 },
        .{ "\\\\server\\share\\a", 0, 15 },
        .{ "//server", 1, 0 },
        .{ "//server/", 1, 0 },
        .{ "///share", 1, 0 },
    }) |c| {
        errdefer std.debug.print("{s}\n", .{c[0]});
        try testing.expectEqual(c[1], path.topLen(.posix, c[0]));
        try testing.expectEqual(c[2], path.topLen(.windows, c[0]));
    }
}

test "absolute paths as they are kept, on each system" {
    for ([_][]const u8{ "/", "/a", "/run/media/me/DATA" }) |p| {
        try testing.expect(path.validAbsolute(.posix, p));
        try testing.expect(path.validAbsolute(.windows, p));
    }
    for ([_][]const u8{ "", "a", "/a/", "/a//b", "/a/../b", "/./a", "/a\x00b" }) |p| {
        try testing.expect(!path.validAbsolute(.posix, p));
        try testing.expect(!path.validAbsolute(.windows, p));
    }
    for ([_][]const u8{ "C:/", "C:/Photos/2026", "//server/share", "//server/share/Alpi" }) |p| {
        errdefer std.debug.print("{s}\n", .{p});
        try testing.expect(!path.validAbsolute(.posix, p));
        try testing.expect(path.validAbsolute(.windows, p));
    }
    for ([_][]const u8{ "C:", "C:\\Photos", "C:/a\\..\\..\\b", "C:/Photos/", "C:/../a", "C:/a/D:/b", "C:/a:b", "//server", "//server/../a", "//server/share/", "//server//a" }) |p| {
        errdefer std.debug.print("{s}\n", .{p});
        try testing.expect(!path.validAbsolute(.windows, p));
    }
    // Names a Linux file may have.
    try testing.expect(path.validAbsolute(.posix, "/a\\b/10:30"));
}

test "a path inside a folder" {
    const eql = testing.expectEqualDeep;
    const none: ?[]const u8 = null;
    try eql(@as(?[]const u8, "b/c"), path.within("/a", "/a/b/c"));
    try eql(@as(?[]const u8, ""), path.within("/a", "/a"));
    try eql(none, path.within("/a", "/ab"));
    try eql(none, path.within("/a/b", "/a"));
    try eql(@as(?[]const u8, "a"), path.within("/", "/a"));
    try eql(@as(?[]const u8, ""), path.within("/", "/"));
    try eql(@as(?[]const u8, "a/b"), path.within("C:/", "C:/a/b"));
    try eql(@as(?[]const u8, "b"), path.within("C:/a", "C:/a/b"));
    try eql(none, path.within("C:/", "D:/a"));
    try eql(@as(?[]const u8, "a"), path.within("//server/share", "//server/share/a"));
}

test "the end trimmed, a start kept" {
    const eql = testing.expectEqualStrings;
    try eql("/a", path.trimEnd(.posix, "/a//"));
    try eql("/", path.trimEnd(.posix, "/"));
    try eql("C:/", path.trimEnd(.windows, "C:/"));
    try eql("C:/a", path.trimEnd(.windows, "C:/a/"));
}

test "joined, and the real path of a folder: '/' between names on every system" {
    const gpa = testing.allocator;
    const joined = try path.join(gpa, &.{ "/a", "b", "c" });
    defer gpa.free(joined);
    try testing.expectEqualStrings("/a/b/c", joined);

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(testing.io, "x/y");
    const real = try path.realIn(tmp.dir, testing.io, "x/y", gpa);
    defer gpa.free(real);
    try testing.expect(path.validAbsolute(path.here, real));
    try testing.expect(std.mem.endsWith(u8, real, "/x/y"));
}
