//! A client's connection to the session bus over its Unix socket, without libdbus: the
//! EXTERNAL authentication, `Hello`, calls that wait for their reply, and signals kept for
//! later. Blocking, meant for a thread of its own; `cancel` (from any thread) ends whatever
//! it waits for. What the bus sends is untrusted: a message that cannot be read ends the
//! connection.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = @import("bz_core").linux;
const wire = @import("wire.zig");
const address = @import("address.zig");

const Connection = @This();

gpa: Allocator,
fd: linux.fd_t,
serial: u32 = 0,
/// Our name on the bus, from `Hello`.
unique_len: u8 = 0,
unique_bytes: [wire.max_name]u8 = undefined,
/// Bytes read and not yet taken.
in: std.ArrayList(u8) = .empty,
/// Signals met while waiting for a reply, oldest first.
pending: std.ArrayList(Received) = .empty,
broken: bool = false,

/// Signals kept while a call waits; older ones are dropped beyond this.
pub const max_pending = 32;
/// An authentication line, at most.
const max_line = 512;

pub const Error = error{
    /// Nothing listens at the bus's address.
    NoBus,
    /// The bus refused our credentials, or spoke no protocol we know.
    AuthFailed,
    /// The bus closed the connection, or `cancel` was called.
    Disconnected,
    /// Nothing came in time.
    Timeout,
    /// A message from the bus that cannot be read.
    BadMessage,
    SystemResources,
    OutOfMemory,
};

/// A message from the bus with what it points into.
pub const Received = struct {
    arena: std.heap.ArenaAllocator,
    message: wire.Message,

    pub fn deinit(r: *Received) void {
        r.arena.deinit();
        r.* = undefined;
    }
};

/// Connects to the bus at `socket`, authenticates and says `Hello`.
pub fn open(gpa: Allocator, socket: address.Socket, timeout_ms: u32) Error!Connection {
    return dial(gpa, try newSocket(), socket, timeout_ms);
}

/// A stream socket not yet connected, for `dial`: shut down from another thread, it ends
/// `dial`'s waits.
pub fn newSocket() Error!linux.fd_t {
    const rc = linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0);
    if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
    return @intCast(rc);
}

/// Takes `fd` from `newSocket`, always (closed on error): connects it to `socket` (waiting at
/// most `timeout_ms` for a full backlog), authenticates and says `Hello`.
pub fn dial(gpa: Allocator, fd: linux.fd_t, socket: address.Socket, timeout_ms: u32) Error!Connection {
    const tv: linux.timeval = .{ .sec = timeout_ms / 1000, .usec = (timeout_ms % 1000) * 1000 };
    _ = linux.setsockopt(fd, linux.SOL.SOCKET, linux.SO.SNDTIMEO, std.mem.asBytes(&tv), @sizeOf(linux.timeval));
    var addr: linux.sockaddr.un = .{ .path = @splat(0) };
    const p = socket.path();
    // Abstract: a leading NUL and no trailing one, the length saying where the name ends.
    const at: usize = @intFromBool(socket.abstract);
    @memcpy(addr.path[at..][0..p.len], p);
    const len: linux.socklen_t = @intCast(@offsetOf(linux.sockaddr.un, "path") + at + p.len + @intFromBool(!socket.abstract));
    while (true) {
        switch (linux.errno(linux.connect(fd, &addr, len))) {
            .SUCCESS => break,
            .INTR => continue,
            .NOENT, .CONNREFUSED, .NOTDIR, .ACCES => {
                _ = linux.close(fd);
                return error.NoBus;
            },
            .AGAIN, .TIMEDOUT => {
                _ = linux.close(fd);
                return error.Timeout;
            },
            else => {
                _ = linux.close(fd);
                return error.SystemResources;
            },
        }
    }
    return fromFd(gpa, fd, linux.getuid(), timeout_ms);
}

/// Takes `fd`, a connected stream socket, always (closed on error); authenticates as `uid`.
pub fn fromFd(gpa: Allocator, fd: linux.fd_t, uid: u32, timeout_ms: u32) Error!Connection {
    var c: Connection = .{ .gpa = gpa, .fd = fd };
    errdefer c.deinit();
    try c.authenticate(uid, timeout_ms);
    var reply = try c.call(.{
        .serial = 0,
        .destination = "org.freedesktop.DBus",
        .path = "/org/freedesktop/DBus",
        .interface = "org.freedesktop.DBus",
        .member = "Hello",
    }, timeout_ms);
    defer reply.deinit();
    if (reply.message.type != .method_return) return error.AuthFailed;
    const name = reply.message.firstString() orelse return error.BadMessage;
    if (!validUnique(name)) return error.BadMessage;
    @memcpy(c.unique_bytes[0..name.len], name);
    c.unique_len = @intCast(name.len);
    return c;
}

pub fn deinit(c: *Connection) void {
    _ = linux.close(c.fd);
    c.in.deinit(c.gpa);
    for (c.pending.items) |*r| r.deinit();
    c.pending.deinit(c.gpa);
    c.* = undefined;
}

/// Our unique name (`:1.42`).
pub fn unique(c: *const Connection) []const u8 {
    return c.unique_bytes[0..c.unique_len];
}

/// Ends any wait on the connection, now and later. Safe from any thread.
pub fn cancel(c: *Connection) void {
    _ = linux.shutdown(c.fd, linux.SHUT.RDWR);
}

/// A unique connection name: `:` then `.`-separated elements of `[A-Za-z0-9_-]`.
pub fn validUnique(name: []const u8) bool {
    if (name.len < 2 or name.len > wire.max_name or name[0] != ':') return false;
    var prev: u8 = '.';
    for (name[1..]) |ch| {
        if (ch == '.') {
            if (prev == '.') return false;
        } else if (!(std.ascii.isAlphanumeric(ch) or ch == '_' or ch == '-')) return false;
        prev = ch;
    }
    return prev != '.';
}

fn authenticate(c: *Connection, uid: u32, timeout_ms: u32) Error!void {
    var digits: [10]u8 = undefined;
    const id = std.fmt.bufPrint(&digits, "{d}", .{uid}) catch unreachable;
    var line: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&line);
    w.writeAll("\x00AUTH EXTERNAL ") catch unreachable;
    for (id) |d| w.print("{x:0>2}", .{d}) catch unreachable;
    w.writeAll("\r\n") catch unreachable;
    try c.writeAll(w.buffered());
    const deadline = deadlineOf(timeout_ms);
    const reply = try c.readLine(deadline);
    if (!std.mem.startsWith(u8, reply, "OK ")) return error.AuthFailed;
    c.consume(reply.len + 2);
    try c.writeAll("BEGIN\r\n");
}

/// The next `\r\n`-ended line (without it), still in `in`.
fn readLine(c: *Connection, deadline: u64) Error![]const u8 {
    while (true) {
        if (std.mem.indexOf(u8, c.in.items, "\r\n")) |end| return c.in.items[0..end];
        if (c.in.items.len > max_line) return error.AuthFailed;
        try c.fill(deadline);
    }
}

fn consume(c: *Connection, n: usize) void {
    const rest = c.in.items.len - n;
    std.mem.copyForwards(u8, c.in.items[0..rest], c.in.items[n..]);
    c.in.shrinkRetainingCapacity(rest);
}

fn writeAll(c: *Connection, bytes: []const u8) Error!void {
    if (c.broken) return error.Disconnected;
    var sent: usize = 0;
    while (sent < bytes.len) {
        const rc = linux.sendto(c.fd, bytes[sent..].ptr, bytes.len - sent, linux.MSG.NOSIGNAL, null, 0);
        switch (linux.errno(rc)) {
            .SUCCESS => sent += rc,
            .INTR => continue,
            .PIPE, .CONNRESET => {
                c.broken = true;
                return error.Disconnected;
            },
            else => {
                c.broken = true;
                return error.SystemResources;
            },
        }
    }
}

fn now() u64 {
    var ts: linux.timespec = undefined;
    _ = linux.clock_gettime(.MONOTONIC, &ts);
    return @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
}

/// Null: no deadline.
fn deadlineOf(timeout_ms: ?u32) u64 {
    const ms = timeout_ms orelse return std.math.maxInt(u64);
    return now() + @as(u64, ms) * std.time.ns_per_ms;
}

/// Reads what the bus sent, waiting until `deadline`. A timeout leaves the connection as it
/// was; any other failure ends it.
fn fill(c: *Connection, deadline: u64) Error!void {
    if (c.broken) return error.Disconnected;
    c.fillOnce(deadline) catch |err| {
        if (err != error.Timeout) c.broken = true;
        return err;
    };
}

fn fillOnce(c: *Connection, deadline: u64) Error!void {
    while (true) {
        var ts: linux.timespec = undefined;
        if (deadline != std.math.maxInt(u64)) {
            const t = now();
            if (t >= deadline) return error.Timeout;
            const left = deadline - t;
            ts = .{ .sec = @intCast(left / std.time.ns_per_s), .nsec = @intCast(left % std.time.ns_per_s) };
        }
        var fds = [1]linux.pollfd{.{ .fd = c.fd, .events = linux.POLL.IN, .revents = 0 }};
        const rc = linux.ppoll(&fds, 1, if (deadline != std.math.maxInt(u64)) &ts else null, null);
        switch (linux.errno(rc)) {
            .SUCCESS => if (rc == 0) continue,
            .INTR => continue,
            else => return error.SystemResources,
        }
        var buf: [16 * 1024]u8 = undefined;
        const got = linux.recvfrom(c.fd, &buf, buf.len, linux.MSG.DONTWAIT, null, null);
        switch (linux.errno(got)) {
            .SUCCESS => {},
            .INTR, .AGAIN => continue,
            .CONNRESET => return error.Disconnected,
            else => return error.SystemResources,
        }
        if (got == 0) return error.Disconnected;
        try c.in.appendSlice(c.gpa, buf[0..got]);
        return;
    }
}

/// Sends `m` with the next serial (its `serial` ignored); returns the serial.
pub fn send(c: *Connection, m: wire.Outgoing) Error!u32 {
    c.serial +%= 1;
    if (c.serial == 0) c.serial = 1;
    var out = m;
    out.serial = c.serial;
    const bytes = wire.encode(c.gpa, out) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        // Our own messages are made right.
        else => unreachable,
    };
    defer c.gpa.free(bytes);
    try c.writeAll(bytes);
    return c.serial;
}

/// The next message (a kept signal first), waiting at most `timeout_ms` (null: forever).
pub fn receive(c: *Connection, timeout_ms: ?u32) Error!Received {
    if (c.pending.items.len > 0) return c.pending.orderedRemove(0);
    return c.next(deadlineOf(timeout_ms));
}

fn next(c: *Connection, deadline: u64) Error!Received {
    while (true) {
        if (c.in.items.len >= wire.head_size) {
            const total = wire.frameLength(c.in.items[0..wire.head_size]) catch {
                c.broken = true;
                return error.BadMessage;
            };
            if (c.in.items.len >= total) {
                var r: Received = .{ .arena = .init(c.gpa), .message = undefined };
                errdefer r.arena.deinit();
                const a = r.arena.allocator();
                const bytes = try a.dupe(u8, c.in.items[0..total]);
                c.consume(total);
                r.message = wire.decode(a, bytes) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => {
                        c.broken = true;
                        return error.BadMessage;
                    },
                };
                // A message type we do not know is ignored.
                if (@backingInt(r.message.type) == 0 or @backingInt(r.message.type) > 4) {
                    r.arena.deinit();
                    continue;
                }
                return r;
            }
        }
        try c.fill(deadline);
    }
}

/// Sends a method call and waits for its reply (a return or an error), at most
/// `timeout_ms`. Signals met meanwhile are kept for `receive`; calls to us are ignored.
pub fn call(c: *Connection, m: wire.Outgoing, timeout_ms: ?u32) Error!Received {
    const serial = try c.send(m);
    const deadline = deadlineOf(timeout_ms);
    while (true) {
        var r = try c.next(deadline);
        const msg = &r.message;
        switch (msg.type) {
            .method_return, .@"error" => if (msg.reply_serial.? == serial) return r,
            .signal => {
                if (c.pending.items.len >= max_pending) {
                    var old = c.pending.orderedRemove(0);
                    old.deinit();
                }
                c.pending.append(c.gpa, r) catch |err| {
                    r.deinit();
                    return err;
                };
                continue;
            },
            else => {},
        }
        r.deinit();
    }
}

/// Asks the bus to route signals matching `rule` to us.
pub fn addMatch(c: *Connection, rule: []const u8, timeout_ms: ?u32) Error!void {
    var reply = try c.call(.{
        .serial = 0,
        .destination = "org.freedesktop.DBus",
        .path = "/org/freedesktop/DBus",
        .interface = "org.freedesktop.DBus",
        .member = "AddMatch",
        .signature = "s",
        .body = &.{.{ .string = rule }},
    }, timeout_ms);
    defer reply.deinit();
    if (reply.message.type != .method_return) return error.BadMessage;
}
