//! A helper that misbehaves on demand, for the pool's tests: it serves like `bayerz-decode
//! --serve`, except for files whose first five bytes say otherwise:
//! - `CRASH`: enters the sandbox and makes a forbidden call (the kernel kills it);
//! - `HANG!`: never answers;
//! - `GARBG`: answers with bytes that are no reply.
//! Never installed.

const std = @import("std");
const linux = std.os.linux;
const isolate = @import("bz_isolate");
const helper = isolate.helper;

pub fn main(init: std.process.Init) !u8 {
    const channel: isolate.Channel = .{ .fd = 0 };
    var payloads: helper.Payloads = .{};
    defer payloads.deinit();
    var buf: [isolate.protocol.Request.size + 1]u8 = undefined;
    while (true) {
        const packet = channel.receive(&buf) catch return 0;
        const fd = packet.fd orelse return 1;
        defer _ = linux.close(fd);
        var head: [5]u8 = @splat(0);
        _ = linux.pread(fd, &head, head.len, 0);
        if (std.mem.eql(u8, &head, "CRASH")) {
            _ = isolate.sandbox.enter(.{}) catch return 3;
            _ = linux.openat(linux.AT.FDCWD, "/etc/passwd", .{}, 0);
            return 4; // not reached
        }
        if (std.mem.eql(u8, &head, "HANG!")) {
            while (true) _ = linux.pause();
        }
        if (std.mem.eql(u8, &head, "GARBG")) {
            var junk: [isolate.protocol.Reply.size]u8 = @splat(0xa5);
            channel.send(&junk, null) catch return 1;
            continue;
        }
        const file: std.Io.File = .{ .handle = fd, .flags = .{ .nonblocking = false } };
        const answer = helper.handle(init.gpa, init.io, packet.bytes, file, .{ .shared = &payloads });
        const out: ?linux.fd_t = if (answer.payload) |p| p.shared else null;
        defer if (out) |o| {
            _ = linux.close(o);
        };
        channel.send(answer.reply(), out) catch return 1;
    }
}
