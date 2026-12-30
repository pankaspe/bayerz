const std = @import("std");
const testing = std.testing;
const cli_testing = @import("../../testing.zig");
const rate = @import("../rate.zig");

test "rating words as typed" {
    try testing.expectEqual(.three, rate.parse("3").?);
    try testing.expectEqual(.none, rate.parse("0").?);
    try testing.expectEqual(.none, rate.parse("none").?);
    try testing.expectEqual(.rejected, rate.parse("reject").?);
    try testing.expect(rate.parse("6") == null);
    try testing.expect(rate.parse("33") == null);
    try testing.expect(rate.parse("") == null);
}

test "rate shows, sets and takes away a rating" {
    var f: cli_testing.Fixture = .{ .tmp = undefined };
    try f.init("p.orf", "raw");
    defer f.deinit();
    {
        var r = try cli_testing.runCli(&.{ "rate", f.path });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try testing.expect(std.mem.endsWith(u8, r.out.written(), ": not rated\n"));
    }
    {
        var r = try cli_testing.runCli(&.{ "rate", f.path, "4" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try testing.expect(std.mem.endsWith(u8, r.out.written(), ": 4 stars\n"));
    }
    {
        var r = try cli_testing.runCli(&.{ "--json", "rate", f.path, "reject" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try testing.expect(std.mem.indexOf(u8, r.out.written(), "\"stars\":0,\"rejected\":true") != null);
    }
    {
        var r = try cli_testing.runCli(&.{ "rate", f.path, "none" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    // Nothing left in it: the sidecar is gone.
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "p.orf.bz", .{}));
    {
        var r = try cli_testing.runCli(&.{ "rate", f.path, "7" });
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
    }
    {
        var r = try cli_testing.runCli(&.{ "rate", "no-such.orf", "3" });
        defer r.deinit();
        try testing.expectEqual(.failure, r.code);
    }
    {
        var r = try cli_testing.runCli(&.{ "rate", "no-such.orf" });
        defer r.deinit();
        try testing.expectEqual(.failure, r.code);
    }
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "p.orf.bz", .data = ".{ .schema = 99 }" });
    {
        var r = try cli_testing.runCli(&.{ "rate", f.path, "3" });
        defer r.deinit();
        try testing.expectEqual(.unsupported, r.code);
    }
}
