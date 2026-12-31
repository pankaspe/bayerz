//! One end of a private connection between Bayerz and a helper: a Unix `SOCK_SEQPACKET`
//! socket pair, so every send is one whole packet, received whole or not at all, in order.
//! A packet may carry one file descriptor.
//!
//! The receiving end trusts nothing: a packet larger than expected, or with more than one
//! descriptor, is refused, and every descriptor that came with a refused packet is closed.

const std = @import("std");
const linux = @import("bz_core").linux;
const Channel = @This();

fd: linux.fd_t,

pub const Error = error{
    /// The other end closed its side (or died).
    Closed,
    /// A packet that is not one this protocol sends: too large, or with more than one
    /// descriptor, or descriptors of another kind.
    InvalidPacket,
    SystemResources,
};

/// A connected pair; each end is the caller's to `close`. Descriptors are close-on-exec: one
/// end is handed to a helper on purpose, never by accident.
pub fn pair() error{SystemResources}![2]Channel {
    var fds: [2]linux.fd_t = undefined;
    const rc = linux.socketpair(linux.AF.UNIX, linux.SOCK.SEQPACKET | linux.SOCK.CLOEXEC, 0, &fds);
    if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
    return .{ .{ .fd = fds[0] }, .{ .fd = fds[1] } };
}

pub fn close(c: Channel) void {
    _ = linux.close(c.fd);
}

/// Sends `bytes` as one packet, with `fd` when given (the caller keeps its copy).
pub fn send(c: Channel, bytes: []const u8, fd: ?linux.fd_t) Error!void {
    var control: Control = .{};
    const iov = [1]std.posix.iovec_const{.{ .base = bytes.ptr, .len = bytes.len }};
    var msg: linux.msghdr_const = .{
        .name = null,
        .namelen = 0,
        .iov = &iov,
        .iovlen = 1,
        .control = null,
        .controllen = 0,
        .flags = 0,
    };
    if (fd) |f| {
        control.header = .{ .len = Control.lengthFor(1), .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
        control.fds[0] = f;
        msg.control = &control;
        msg.controllen = Control.spaceFor(1);
    }
    while (true) {
        const rc = linux.sendmsg(c.fd, &msg, linux.MSG.NOSIGNAL);
        switch (linux.errno(rc)) {
            .SUCCESS => {
                // A packet socket sends all of it or nothing.
                if (rc != bytes.len) return error.SystemResources;
                return;
            },
            .INTR => continue,
            .PIPE, .CONNRESET => return error.Closed,
            else => return error.SystemResources,
        }
    }
}

/// A packet received.
pub const Packet = struct {
    bytes: []u8,
    /// The descriptor that came with it, now the caller's to close.
    fd: ?linux.fd_t,
};

/// Receives one packet into `buf`; `buf` should be one byte longer than the longest packet
/// expected, so a longer one shows. Blocks until a packet arrives.
pub fn receive(c: Channel, buf: []u8) Error!Packet {
    return c.receiveWithin(buf, null) catch |err| switch (err) {
        error.TimedOut => unreachable, // no timeout
        else => |e| e,
    };
}

/// `receive`, giving up after `timeout_ms` milliseconds (never, when null).
pub fn receiveWithin(c: Channel, buf: []u8, timeout_ms: ?u32) (Error || error{TimedOut})!Packet {
    if (timeout_ms) |ms| try c.wait(ms);
    var control: Control = .{};
    var iov = [1]std.posix.iovec{.{ .base = buf.ptr, .len = buf.len }};
    var msg: linux.msghdr = .{
        .name = null,
        .namelen = 0,
        .iov = &iov,
        .iovlen = 1,
        .control = &control,
        .controllen = @sizeOf(Control),
        .flags = 0,
    };
    const rc = while (true) {
        const rc = linux.recvmsg(c.fd, &msg, linux.MSG.CMSG_CLOEXEC);
        switch (linux.errno(rc)) {
            .SUCCESS => break rc,
            .INTR => continue,
            .CONNRESET => return error.Closed,
            else => return error.SystemResources,
        }
    };
    const fds = control.received(msg.controllen);
    const truncated = msg.flags & (linux.MSG.TRUNC | linux.MSG.CTRUNC) != 0;
    if (truncated or fds.len > 1 or !control.onlyRights(msg.controllen)) {
        for (fds) |f| _ = linux.close(f);
        return error.InvalidPacket;
    }
    // An empty packet with nothing attached is how a closed socket reads.
    if (rc == 0 and fds.len == 0) return error.Closed;
    return .{ .bytes = buf[0..rc], .fd = if (fds.len == 1) fds[0] else null };
}

/// Waits until a packet (or the end) can be read, for at most `ms` milliseconds.
fn wait(c: Channel, ms: u32) (Error || error{TimedOut})!void {
    var ts: linux.timespec = .{ .sec = @intCast(ms / 1000), .nsec = @intCast(@as(u64, ms % 1000) * std.time.ns_per_ms) };
    var fds = [1]linux.pollfd{.{ .fd = c.fd, .events = linux.POLL.IN }};
    while (true) {
        // ppoll leaves the time not spent in `ts` when a signal interrupts it.
        const rc = linux.ppoll(&fds, 1, &ts, null);
        switch (linux.errno(rc)) {
            .SUCCESS => return if (rc == 0) error.TimedOut else {},
            .INTR => continue,
            else => return error.SystemResources,
        }
    }
}

/// Room for one control message of up to `max_fds` descriptors. Received descriptors beyond
/// it are closed by the kernel (and the packet then flagged truncated).
const Control = extern struct {
    header: linux.cmsghdr = .{ .len = 0, .level = 0, .type = 0 },
    fds: [max_fds]linux.fd_t = @splat(-1),

    /// More than one is refused; room for a few shows they were sent.
    const max_fds = 4;

    comptime {
        // The descriptors start right after the header, as CMSG_DATA places them.
        std.debug.assert(@offsetOf(Control, "fds") == std.mem.alignForward(usize, @sizeOf(linux.cmsghdr), linux.cmsg_align));
    }

    fn lengthFor(n: usize) usize {
        return @offsetOf(Control, "fds") + n * @sizeOf(linux.fd_t);
    }

    fn spaceFor(n: usize) usize {
        return std.mem.alignForward(usize, lengthFor(n), linux.cmsg_align);
    }

    /// The descriptors the kernel placed, from the first control message.
    fn received(ctl: *const Control, controllen: usize) []const linux.fd_t {
        if (controllen < @sizeOf(linux.cmsghdr)) return &.{};
        const h = ctl.header;
        if (h.level != linux.SOL.SOCKET or h.type != linux.SCM.RIGHTS) return &.{};
        if (h.len < lengthFor(0) or h.len > @min(controllen, @sizeOf(Control))) return &.{};
        return ctl.fds[0 .. (h.len - lengthFor(0)) / @sizeOf(linux.fd_t)];
    }

    /// Whether the control data is at most one message of descriptors. Other kinds
    /// (credentials, for one) are never sent by either end.
    fn onlyRights(ctl: *const Control, controllen: usize) bool {
        if (controllen == 0) return true;
        if (controllen < @sizeOf(linux.cmsghdr)) return false;
        const h = ctl.header;
        return h.level == linux.SOL.SOCKET and h.type == linux.SCM.RIGHTS and
            spaceFor((h.len -| lengthFor(0)) / @sizeOf(linux.fd_t)) == controllen;
    }
};

const testing = std.testing;

fn memfd() !linux.fd_t {
    const rc = linux.memfd_create("t", linux.MFD.CLOEXEC);
    if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
    return @intCast(rc);
}

test "packets keep their bounds and carry a descriptor" {
    const ends = try pair();
    defer for (ends) |e| e.close();
    const f = try memfd();
    defer _ = linux.close(f);
    _ = linux.ftruncate(f, 1234);

    try ends[0].send("first", f);
    try ends[0].send("second packet", null);
    var buf: [64]u8 = undefined;
    const a = try ends[1].receive(&buf);
    try testing.expectEqualStrings("first", a.bytes);
    const got = a.fd.?;
    defer _ = linux.close(got);
    try testing.expect(got != f);
    try testing.expectEqual(@as(u64, 1234), linux.lseek(got, 0, linux.SEEK.END));
    // Received descriptors are close-on-exec.
    try testing.expectEqual(@as(usize, linux.FD_CLOEXEC), linux.fcntl(got, linux.F.GETFD, 0));
    const b = try ends[1].receive(&buf);
    try testing.expectEqualStrings("second packet", b.bytes);
    try testing.expectEqual(null, b.fd);
}

test "a packet larger than the buffer is refused" {
    const ends = try pair();
    defer for (ends) |e| e.close();
    try ends[0].send("0123456789", null);
    var buf: [10]u8 = undefined;
    _ = try ends[1].receive(&buf); // exactly fits
    try ends[0].send("0123456789A", null);
    try testing.expectError(error.InvalidPacket, ends[1].receive(&buf));
}

test "more than one descriptor is refused, and none leaks" {
    const ends = try pair();
    defer for (ends) |e| e.close();
    const f = try memfd();
    defer _ = linux.close(f);

    // Two descriptors in one message, as a hostile helper could send.
    var control: Control = .{};
    control.header = .{ .len = Control.lengthFor(2), .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
    control.fds[0] = f;
    control.fds[1] = f;
    const iov = [1]std.posix.iovec_const{.{ .base = "x", .len = 1 }};
    const msg: linux.msghdr_const = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = &control, .controllen = Control.spaceFor(2), .flags = 0 };
    try testing.expectEqual(linux.E.SUCCESS, linux.errno(linux.sendmsg(ends[0].fd, &msg, 0)));

    const before = openDescriptors();
    var buf: [8]u8 = undefined;
    try testing.expectError(error.InvalidPacket, ends[1].receive(&buf));
    try testing.expectEqual(before, openDescriptors());
}

test "a receive gives up after its timeout" {
    const ends = try pair();
    defer for (ends) |e| e.close();
    var buf: [8]u8 = undefined;
    try testing.expectError(error.TimedOut, ends[1].receiveWithin(&buf, 20));
    try ends[0].send("late", null);
    try testing.expectEqualStrings("late", (try ends[1].receiveWithin(&buf, 1000)).bytes);
}

test "a closed end reads as closed" {
    const ends = try pair();
    defer ends[1].close();
    ends[0].close();
    var buf: [8]u8 = undefined;
    try testing.expectError(error.Closed, ends[1].receive(&buf));
    try testing.expectError(error.Closed, ends[1].send("x", null));
}

/// How many descriptors this process has open.
fn openDescriptors() usize {
    var n: usize = 0;
    var fd: linux.fd_t = 0;
    while (fd < 1024) : (fd += 1) {
        if (linux.errno(linux.fcntl(fd, linux.F.GETFD, 0)) == .SUCCESS) n += 1;
    }
    return n;
}
