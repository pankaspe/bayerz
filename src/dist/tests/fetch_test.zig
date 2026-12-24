const std = @import("std");
const builtin = @import("builtin");
const fetch = @import("../fetch.zig");
const testing = std.testing;
const io = testing.io;

test "a server that accepts and then says nothing is given up on" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    // The kernel completes the connection; nobody ever answers the TLS handshake.
    const any: std.Io.net.IpAddress = try .parseIp4("127.0.0.1", 0);
    var server = try any.listen(io, .{});
    defer server.deinit(io);
    var url_buf: [64]u8 = undefined;
    const url = try std.fmt.bufPrint(&url_buf, "https://127.0.0.1:{d}/SHA256SUMS", .{server.socket.address.getPort()});

    var https: fetch.Https = .init(testing.allocator, io);
    defer https.deinit();
    https.idle = .fromMilliseconds(300);
    const start = std.Io.Timestamp.now(io, .awake);
    const got = https.fetcher().fetch(testing.allocator, url, 1024);
    if (got) |bytes| {
        testing.allocator.free(bytes);
        return error.TestUnexpectedResult;
    } else |e| switch (e) {
        error.Certificates => return error.SkipZigTest, // no system bundle here
        else => try testing.expectEqual(error.TimedOut, e),
    }
    const took = start.durationTo(std.Io.Timestamp.now(io, .awake));
    try testing.expect(took.toMilliseconds() < 5000);
}

test "only https is fetched" {
    var https: fetch.Https = .init(testing.allocator, io);
    defer https.deinit();
    try testing.expectError(error.NotHttps, https.fetcher().fetch(testing.allocator, "http://example.org/x", 10));
}

test "a download is stopped when asked" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const any: std.Io.net.IpAddress = try .parseIp4("127.0.0.1", 0);
    var server = try any.listen(io, .{});
    defer server.deinit(io);
    var url_buf: [64]u8 = undefined;
    const url = try std.fmt.bufPrint(&url_buf, "https://127.0.0.1:{d}/x", .{server.socket.address.getPort()});
    var meter: fetch.Meter = .{ .stop = .init(true) };
    var https: fetch.Https = .init(testing.allocator, io);
    defer https.deinit();
    https.meter = &meter;
    const start = std.Io.Timestamp.now(io, .awake);
    if (https.fetcher().fetch(testing.allocator, url, 1024)) |bytes| {
        testing.allocator.free(bytes);
        return error.TestUnexpectedResult;
    } else |e| switch (e) {
        error.Certificates => return error.SkipZigTest,
        else => try testing.expectEqual(error.Stopped, e),
    }
    try testing.expect(start.durationTo(std.Io.Timestamp.now(io, .awake)).toMilliseconds() < 5000);
}
