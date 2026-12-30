const std = @import("std");
const testing = std.testing;
const cli_testing = @import("../../testing.zig");

test "tag shows, adds and takes away tags" {
    var f: cli_testing.Fixture = .{ .tmp = undefined };
    try f.init("p.orf", "raw");
    defer f.deinit();
    const Case = struct { args: []const []const u8, code: @import("../../root.zig").ExitCode = .ok, out: []const u8 = "" };
    for ([_]Case{
        .{ .args = &.{ "tag", f.path }, .out = ": no tags\n" },
        .{ .args = &.{ "tag", f.path, "add", "Monte Rosa", "alba", "ALBA" }, .out = "alba\nMonte Rosa\n" },
        .{ .args = &.{ "--json", "tag", f.path, "remove", "monte rosa" }, .out = "\"tags\":[\"alba\"]}\n" },
        .{ .args = &.{ "tag", f.path, "add", "a,b" }, .code = .usage },
        .{ .args = &.{ "tag", f.path, "add" }, .code = .usage },
        .{ .args = &.{ "tag", f.path, "give", "x" }, .code = .usage },
        .{ .args = &.{ "tag", f.path, "clear", "x" }, .code = .usage },
        .{ .args = &.{"tag"}, .code = .usage },
        .{ .args = &.{ "tag", f.path, "clear" }, .out = ": no tags\n" },
        .{ .args = &.{ "tag", "no-such.orf", "add", "x" }, .code = .failure },
        .{ .args = &.{ "tag", "no-such.orf" }, .code = .failure },
    }) |c| {
        var r = try cli_testing.runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try testing.expect(std.mem.endsWith(u8, r.out.written(), c.out));
    }
    // Nothing left in it: the sidecar is gone.
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "p.orf.bz", .{}));
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "p.orf.bz", .data = ".{ .schema = 99 }" });
    var r = try cli_testing.runCli(&.{ "tag", f.path, "add", "x" });
    defer r.deinit();
    try testing.expectEqual(.unsupported, r.code);
}
