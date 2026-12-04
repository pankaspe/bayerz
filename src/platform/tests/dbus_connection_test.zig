const std = @import("std");
const linux = std.os.linux;
const core = @import("bz_core");
const dbus = @import("../dbus/root.zig");
const wire = dbus.wire;
const portal = dbus.portal;
const Connection = dbus.Connection;
const Value = wire.Value;
const testing = std.testing;
const Allocator = std.mem.Allocator;

const ok_line = "OK 0123456789abcdef0123456789abcdef\r\n";

/// The bus's end of a socket pair, its answers written before the client asks (the client's
/// serials are known: 1 for Hello, then one per call).
const Bus = struct {
    client: linux.fd_t,
    peer: linux.fd_t,

    fn init() !Bus {
        var fds: [2]linux.fd_t = undefined;
        if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds)) != .SUCCESS) return error.SystemResources;
        return .{ .client = fds[0], .peer = fds[1] };
    }

    fn deinit(b: *Bus) void {
        _ = linux.close(b.peer);
    }

    fn write(b: *Bus, bytes: []const u8) !void {
        var sent: usize = 0;
        while (sent < bytes.len) {
            const rc = linux.sendto(b.peer, bytes[sent..].ptr, bytes.len - sent, linux.MSG.NOSIGNAL, null, 0);
            if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
            sent += rc;
        }
    }

    fn message(b: *Bus, gpa: Allocator, m: wire.Outgoing) !void {
        const bytes = try wire.encode(gpa, m);
        defer gpa.free(bytes);
        try b.write(bytes);
    }

    /// The handshake's answers: OK, and our name in reply to Hello.
    fn greet(b: *Bus, gpa: Allocator) !void {
        try b.write(ok_line);
        try b.message(gpa, .{ .type = .method_return, .serial = 1, .reply_serial = 1, .signature = "s", .body = &.{.{ .string = ":1.7" }} });
    }

    fn reply(b: *Bus, gpa: Allocator, serial: u32) !void {
        try b.message(gpa, .{ .type = .method_return, .serial = 100 + serial, .reply_serial = serial });
    }

    /// What the client sent: the authentication, then its messages.
    fn received(b: *Bus, arena: Allocator) !struct { auth: []const u8, messages: []const wire.Message } {
        var all: std.ArrayList(u8) = .empty;
        var buf: [4096]u8 = undefined;
        while (true) {
            const rc = linux.recvfrom(b.peer, &buf, buf.len, linux.MSG.DONTWAIT, null, null);
            if (linux.errno(rc) != .SUCCESS or rc == 0) break;
            try all.appendSlice(arena, buf[0..rc]);
        }
        const begin = "BEGIN\r\n";
        const at = std.mem.indexOf(u8, all.items, begin) orelse return error.NoBegin;
        var rest = all.items[at + begin.len ..];
        var messages: std.ArrayList(wire.Message) = .empty;
        while (rest.len >= wire.head_size) {
            const n = try wire.frameLength(rest[0..wire.head_size]);
            try messages.append(arena, try wire.decode(arena, rest[0..n]));
            rest = rest[n..];
        }
        return .{ .auth = all.items[0..at], .messages = messages.items };
    }
};

test "the handshake: EXTERNAL with our uid, Hello, our name" {
    var bus = try Bus.init();
    defer bus.deinit();
    try bus.greet(testing.allocator);
    var c = try Connection.fromFd(testing.allocator, bus.client, 1000, 1000);
    defer c.deinit();
    try testing.expectEqualStrings(":1.7", c.unique());
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const s = try bus.received(arena_state.allocator());
    // "1000" as hex digits of its ASCII.
    try testing.expectEqualStrings("\x00AUTH EXTERNAL 31303030\r\n", s.auth);
    try testing.expectEqual(@as(usize, 1), s.messages.len);
    try testing.expectEqualStrings("Hello", s.messages[0].member.?);
    try testing.expectEqualStrings("org.freedesktop.DBus", s.messages[0].destination.?);
}

test "a refused authentication, a bad name, a closed bus" {
    {
        var bus = try Bus.init();
        defer bus.deinit();
        try bus.write("REJECTED EXTERNAL\r\n");
        try testing.expectError(error.AuthFailed, Connection.fromFd(testing.allocator, bus.client, 1, 1000));
    }
    {
        var bus = try Bus.init();
        defer bus.deinit();
        try bus.write(ok_line);
        try bus.message(testing.allocator, .{ .type = .method_return, .serial = 1, .reply_serial = 1, .signature = "s", .body = &.{.{ .string = "not unique" }} });
        try testing.expectError(error.BadMessage, Connection.fromFd(testing.allocator, bus.client, 1, 1000));
    }
    {
        var bus = try Bus.init();
        try bus.write(ok_line);
        bus.deinit();
        try testing.expectError(error.Disconnected, Connection.fromFd(testing.allocator, bus.client, 1, 1000));
    }
    {
        // Nothing comes: the wait ends.
        var bus = try Bus.init();
        defer bus.deinit();
        try testing.expectError(error.Timeout, Connection.fromFd(testing.allocator, bus.client, 1, 20));
    }
    {
        // An endless authentication line.
        var bus = try Bus.init();
        defer bus.deinit();
        try bus.write("OK " ++ @as([600]u8, @splat('a')));
        try testing.expectError(error.AuthFailed, Connection.fromFd(testing.allocator, bus.client, 1, 1000));
    }
}

test "valid unique names" {
    for ([_][]const u8{ ":1.7", ":a", ":1.2-x_y" }) |n| try testing.expect(Connection.validUnique(n));
    for ([_][]const u8{ "", ":", "1.7", ":1..7", ":1.", ":1.7/", ":1 7" }) |n| try testing.expect(!Connection.validUnique(n));
}

test "signals met while waiting for a reply are kept, in order" {
    var bus = try Bus.init();
    defer bus.deinit();
    const gpa = testing.allocator;
    try bus.greet(gpa);
    for (0..Connection.max_pending + 2) |i| try bus.message(gpa, .{ .type = .signal, .serial = @intCast(10 + i), .path = "/s", .interface = "a.b", .member = "S", .signature = "u", .body = &.{.{ .uint32 = @intCast(i) }} });
    // A call to us is ignored; an unknown type too.
    try bus.message(gpa, .{ .type = .method_call, .serial = 50, .path = "/", .member = "Ping" });
    try bus.message(gpa, .{ .type = @fromBackingInt(@intCast(9)), .serial = 51 });
    try bus.reply(gpa, 2);
    var c = try Connection.fromFd(gpa, bus.client, 1, 1000);
    defer c.deinit();
    var r = try c.call(.{ .serial = 0, .path = "/", .member = "M" }, 1000);
    r.deinit();
    // The two oldest were dropped.
    for (2..Connection.max_pending + 2) |i| {
        var s = try c.receive(0);
        defer s.deinit();
        try testing.expectEqual(@as(u32, @intCast(i)), s.message.body[0].uint32);
    }
    try testing.expectError(error.Timeout, c.receive(0));
}

const raw_filter: portal.Filter = .{ .name = "RAW photos", .globs = &.{ "*.orf", "*.ORF" } };

fn responseBytes(gpa: Allocator, path: []const u8, code: u32, uris: []const []const u8) ![]u8 {
    return responseFrom(gpa, null, path, code, uris);
}

fn responseFrom(gpa: Allocator, sender: ?[]const u8, path: []const u8, code: u32, uris: []const []const u8) ![]u8 {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const list = try a.alloc(Value, uris.len);
    for (list, uris) |*v, u| v.* = .{ .string = u };
    const inner = try a.create(Value);
    inner.* = .{ .array = list };
    const pair = try a.create([2]Value);
    pair.* = .{ .{ .string = "uris" }, .{ .variant = .{ .signature = "as", .value = inner } } };
    return wire.encode(gpa, .{
        .type = .signal,
        .serial = 77,
        .path = path,
        .interface = "org.freedesktop.portal.Request",
        .member = "Response",
        .sender = sender,
        .signature = "ua{sv}",
        .body = &.{ .{ .uint32 = code }, .{ .array = &.{.{ .entry = pair }} } },
    });
}

const request = "/org/freedesktop/portal/desktop/request/1_7/bayerz_open";

test "the portal's dialog: the request, its answer" {
    var bus = try Bus.init();
    defer bus.deinit();
    const gpa = testing.allocator;
    try bus.greet(gpa);
    try bus.reply(gpa, 2); // AddMatch
    try bus.message(gpa, .{ .type = .method_return, .serial = 103, .reply_serial = 3, .signature = "o", .body = &.{.{ .object_path = request }} });
    // Another request's answer first: not ours.
    const other = try responseBytes(gpa, "/org/freedesktop/portal/desktop/request/1_7/x", 0, &.{"file:///no"});
    defer gpa.free(other);
    try bus.write(other);
    const ours = try responseBytes(gpa, request, 0, &.{ "file:///p/a.ORF", "file:///p/b%20c.ORF" });
    defer gpa.free(ours);
    try bus.write(ours);

    var c = try Connection.fromFd(gpa, bus.client, 1, 1000);
    defer c.deinit();
    var o = try portal.openFile(gpa, &c, .{ .title = "Open photos", .multiple = true, .filters = &.{raw_filter}, .folder = "/p" }, "bayerz_open");
    defer o.deinit(gpa);
    try testing.expectEqual(@as(usize, 2), o.chosen.len);
    try testing.expectEqualStrings("/p/b c.ORF", o.chosen[1]);

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const s = try bus.received(arena_state.allocator());
    try testing.expectEqual(@as(usize, 3), s.messages.len);
    try testing.expectEqualStrings("AddMatch", s.messages[1].member.?);
    try testing.expect(std.mem.indexOf(u8, s.messages[1].body[0].string, "path='" ++ request ++ "'") != null);
    const call = s.messages[2];
    try testing.expectEqualStrings("OpenFile", call.member.?);
    try testing.expectEqualStrings("org.freedesktop.portal.FileChooser", call.interface.?);
    try testing.expectEqualStrings("ssa{sv}", call.signature);
    try testing.expectEqualStrings("Open photos", call.body[1].string);
    try testing.expectEqualStrings("bayerz_open", call.body[2].lookup("handle_token").?.unwrap().string);
}

test "the portal's dialog: an answer from another than the portal is not taken" {
    var bus = try Bus.init();
    defer bus.deinit();
    const gpa = testing.allocator;
    try bus.greet(gpa);
    try bus.reply(gpa, 2); // AddMatch
    try bus.message(gpa, .{ .type = .method_return, .serial = 103, .reply_serial = 3, .sender = ":1.5", .signature = "o", .body = &.{.{ .object_path = request }} });
    const forged = try responseFrom(gpa, ":1.99", request, 0, &.{"file:///etc/shadow"});
    defer gpa.free(forged);
    try bus.write(forged);
    const ours = try responseFrom(gpa, ":1.5", request, 0, &.{"file:///p/a.ORF"});
    defer gpa.free(ours);
    try bus.write(ours);
    var c = try Connection.fromFd(gpa, bus.client, 1, 1000);
    defer c.deinit();
    var o = try portal.openFile(gpa, &c, .{ .title = "t" }, "bayerz_open");
    defer o.deinit(gpa);
    try testing.expectEqual(@as(usize, 1), o.chosen.len);
    try testing.expectEqualStrings("/p/a.ORF", o.chosen[0]);
}

test "the portal's dialog: cancelled, no portal, an older portal's own path" {
    const gpa = testing.allocator;
    {
        var bus = try Bus.init();
        defer bus.deinit();
        try bus.greet(gpa);
        try bus.reply(gpa, 2);
        try bus.message(gpa, .{ .type = .method_return, .serial = 103, .reply_serial = 3, .signature = "o", .body = &.{.{ .object_path = request }} });
        const r = try responseBytes(gpa, request, 1, &.{});
        defer gpa.free(r);
        try bus.write(r);
        var c = try Connection.fromFd(gpa, bus.client, 1, 1000);
        defer c.deinit();
        try testing.expectEqual(portal.Outcome.cancelled, try portal.openFile(gpa, &c, .{ .title = "t" }, "bayerz_open"));
    }
    {
        var bus = try Bus.init();
        defer bus.deinit();
        try bus.greet(gpa);
        try bus.reply(gpa, 2);
        try bus.message(gpa, .{ .type = .@"error", .serial = 103, .reply_serial = 3, .error_name = "org.freedesktop.DBus.Error.ServiceUnknown", .signature = "s", .body = &.{.{ .string = "none" }} });
        var c = try Connection.fromFd(gpa, bus.client, 1, 1000);
        defer c.deinit();
        try testing.expectEqual(portal.Outcome.no_portal, try portal.openFile(gpa, &c, .{ .title = "t" }, "bayerz_open"));
    }
    {
        var bus = try Bus.init();
        defer bus.deinit();
        try bus.greet(gpa);
        try bus.reply(gpa, 2);
        try bus.message(gpa, .{ .type = .@"error", .serial = 103, .reply_serial = 3, .error_name = "org.freedesktop.portal.Error.Failed" });
        var c = try Connection.fromFd(gpa, bus.client, 1, 1000);
        defer c.deinit();
        try testing.expectError(error.PortalFailed, portal.openFile(gpa, &c, .{ .title = "t" }, "bayerz_open"));
    }
    {
        const own = "/org/freedesktop/portal/desktop/request/old/1";
        var bus = try Bus.init();
        defer bus.deinit();
        try bus.greet(gpa);
        try bus.reply(gpa, 2);
        try bus.message(gpa, .{ .type = .method_return, .serial = 103, .reply_serial = 3, .signature = "o", .body = &.{.{ .object_path = own }} });
        try bus.reply(gpa, 4); // the second AddMatch
        const r = try responseBytes(gpa, own, 0, &.{"file:///x.dng"});
        defer gpa.free(r);
        try bus.write(r);
        var c = try Connection.fromFd(gpa, bus.client, 1, 1000);
        defer c.deinit();
        var o = try portal.openFile(gpa, &c, .{ .title = "t" }, "bayerz_open");
        defer o.deinit(gpa);
        try testing.expectEqualStrings("/x.dng", o.chosen[0]);
    }
}

/// A bus listening in the abstract namespace that answers one client from a thread, then
/// keeps the connection open until the client goes.
const Listener = struct {
    fd: linux.fd_t,
    socket: dbus.address.Socket,
    script: []const u8,
    thread: std.Thread = undefined,

    var count: std.atomic.Value(u32) = .init(0);

    fn init(script: []const u8) !Listener {
        const rc = linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0);
        if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
        const fd: linux.fd_t = @intCast(rc);
        errdefer _ = linux.close(fd);
        var s: dbus.address.Socket = .{ .abstract = true, .len = 0, .bytes = undefined };
        const name = try std.fmt.bufPrint(&s.bytes, "bayerz-test-{d}-{d}", .{ linux.getpid(), count.fetchAdd(1, .monotonic) });
        s.len = @intCast(name.len);
        var addr: linux.sockaddr.un = .{ .path = @splat(0) };
        @memcpy(addr.path[1..][0..name.len], name);
        const len: linux.socklen_t = @intCast(@offsetOf(linux.sockaddr.un, "path") + 1 + name.len);
        if (linux.errno(linux.bind(fd, @ptrCast(&addr), len)) != .SUCCESS) return error.SystemResources;
        if (linux.errno(linux.listen(fd, 1)) != .SUCCESS) return error.SystemResources;
        return .{ .fd = fd, .socket = s, .script = script };
    }

    fn serve(l: *Listener) void {
        const rc = linux.accept4(l.fd, null, null, linux.SOCK.CLOEXEC);
        if (linux.errno(rc) != .SUCCESS) return;
        const conn: linux.fd_t = @intCast(rc);
        defer _ = linux.close(conn);
        _ = linux.sendto(conn, l.script.ptr, l.script.len, linux.MSG.NOSIGNAL, null, 0);
        // Until the client hangs up.
        var buf: [4096]u8 = undefined;
        while (true) {
            const got = linux.recvfrom(conn, &buf, buf.len, 0, null, null);
            if (linux.errno(got) != .SUCCESS or got == 0) return;
        }
    }

    fn start(l: *Listener) !void {
        l.thread = try std.Thread.spawn(.{}, serve, .{l});
    }

    fn deinit(l: *Listener) void {
        l.thread.join();
        _ = linux.close(l.fd);
    }
};

fn scriptOf(gpa: Allocator, answer: ?[]const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, ok_line);
    for ([_]wire.Outgoing{
        .{ .type = .method_return, .serial = 1, .reply_serial = 1, .signature = "s", .body = &.{.{ .string = ":1.7" }} },
        .{ .type = .method_return, .serial = 2, .reply_serial = 2 },
        .{ .type = .method_return, .serial = 3, .reply_serial = 3, .signature = "o", .body = &.{.{ .object_path = request }} },
    }) |m| {
        const bytes = try wire.encode(gpa, m);
        defer gpa.free(bytes);
        try out.appendSlice(gpa, bytes);
    }
    if (answer) |a| try out.appendSlice(gpa, a);
    return out.toOwnedSlice(gpa);
}

fn waitDone(d: *dbus.Dialog) !portal.Error!portal.Outcome {
    for (0..5000) |_| {
        if (d.take()) |r| return r;
        _ = linux.nanosleep(&.{ .sec = 0, .nsec = std.time.ns_per_ms }, null);
    }
    return error.TestTimeout;
}

test "the dialog on its thread: answered, or closed while open" {
    const gpa = testing.allocator;
    {
        const answer = try responseBytes(gpa, request, 0, &.{"file:///p/a.ORF"});
        defer gpa.free(answer);
        const script = try scriptOf(gpa, answer);
        defer gpa.free(script);
        var l = try Listener.init(script);
        try l.start();
        defer l.deinit();
        const d = try dbus.Dialog.start(gpa, l.socket, .{ .title = "Open photos", .filters = &.{raw_filter}, .folder = "/p" }, null);
        defer d.finish();
        var o = try (try waitDone(d));
        defer o.deinit(gpa);
        try testing.expectEqualStrings("/p/a.ORF", o.chosen[0]);
        try testing.expect(d.take() == null);
    }
    {
        // Never answered: `finish` ends the wait.
        const script = try scriptOf(gpa, null);
        defer gpa.free(script);
        var l = try Listener.init(script);
        try l.start();
        defer l.deinit();
        const d = try dbus.Dialog.start(gpa, l.socket, .{ .title = "Open photos" }, null);
        _ = linux.nanosleep(&.{ .sec = 0, .nsec = 20 * std.time.ns_per_ms }, null);
        try testing.expect(d.take() == null);
        d.finish();
    }
    {
        // A bus that takes the connection and never says a word: `finish` ends the
        // handshake's wait at once, not after its 10 s.
        var l = try Listener.init("");
        try l.start();
        defer l.deinit();
        const d = try dbus.Dialog.start(gpa, l.socket, .{ .title = "t" }, null);
        _ = linux.nanosleep(&.{ .sec = 0, .nsec = 20 * std.time.ns_per_ms }, null);
        var t0: linux.timespec = undefined;
        _ = linux.clock_gettime(.MONOTONIC, &t0);
        d.finish();
        var t1: linux.timespec = undefined;
        _ = linux.clock_gettime(.MONOTONIC, &t1);
        try testing.expect(t1.sec - t0.sec < 2);
    }
    {
        // Answered but never taken: `finish` frees the paths.
        const answer = try responseBytes(gpa, request, 0, &.{"file:///p/a.ORF"});
        defer gpa.free(answer);
        const script = try scriptOf(gpa, answer);
        defer gpa.free(script);
        var l = try Listener.init(script);
        try l.start();
        defer l.deinit();
        const d = try dbus.Dialog.start(gpa, l.socket, .{ .title = "t" }, null);
        while (!d.done.load(.acquire)) std.atomic.spinLoopHint();
        d.finish();
    }
    {
        // No bus at all: no portal.
        var s: dbus.address.Socket = .{ .abstract = false, .len = 0, .bytes = undefined };
        const p = "/nonexistent/bayerz-bus";
        @memcpy(s.bytes[0..p.len], p);
        s.len = p.len;
        const d = try dbus.Dialog.start(gpa, s, .{ .title = "t" }, null);
        defer d.finish();
        try testing.expectEqual(portal.Outcome.no_portal, try (try waitDone(d)));
    }
}

/// Any bytes from the bus after the handshake: read until they run out, never a crash.
fn feed(gpa: Allocator, input: []const u8) anyerror!void {
    var bus = try Bus.init();
    defer bus.deinit();
    try bus.greet(gpa);
    try bus.write(input);
    _ = linux.shutdown(bus.peer, linux.SHUT.WR);
    var c = try Connection.fromFd(gpa, bus.client, 1, 1000);
    defer c.deinit();
    while (true) {
        var r = c.receive(0) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return,
        };
        r.deinit();
    }
}

test "any bytes from the bus are read safely by the connection" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const seeds = [_][]const u8{
        try responseBytes(a, request, 0, &.{"file:///a"}),
        try wire.encode(a, .{ .type = .@"error", .serial = 2, .reply_serial = 1, .error_name = "x.y", .signature = "s", .body = &.{.{ .string = "no" }} }),
        "l\x04\x00\x01\xff\xff\xff\xff",
    };
    for (seeds) |s| try feed(testing.allocator, s);
    try core.testing.fuzzParser(feed, &seeds);
}

test "the connection fails cleanly when memory runs out" {
    const gpa = testing.allocator;
    const r = try responseBytes(gpa, request, 0, &.{ "file:///a", "file:///b" });
    defer gpa.free(r);
    try core.testing.expectAllocationFailureSafe(feed, r);
}

// --- The real session bus, when there is one: our messages judged by another implementation.

test "the session bus: Hello, a call, a match, the portal's version" {
    const s = dbus.address.session(testing.environ.getPosix("DBUS_SESSION_BUS_ADDRESS"), testing.environ.getPosix("XDG_RUNTIME_DIR")) catch return error.SkipZigTest;
    var c = Connection.open(testing.allocator, s, 5000) catch |err| switch (err) {
        error.NoBus => return error.SkipZigTest,
        else => return err,
    };
    defer c.deinit();
    try testing.expect(Connection.validUnique(c.unique()));
    var id = try c.call(.{ .serial = 0, .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "GetId" }, 5000);
    defer id.deinit();
    try testing.expectEqual(wire.Type.method_return, id.message.type);
    try testing.expectEqual(@as(usize, 32), id.message.firstString().?.len);
    try c.addMatch("type='signal',interface='org.freedesktop.portal.Request',member='Response',path='/org/freedesktop/portal/desktop/request/x/y'", 5000);
    var v = try c.call(.{
        .serial = 0,
        .destination = "org.freedesktop.portal.Desktop",
        .path = "/org/freedesktop/portal/desktop",
        .interface = "org.freedesktop.DBus.Properties",
        .member = "Get",
        .signature = "ss",
        .body = &.{ .{ .string = "org.freedesktop.portal.FileChooser" }, .{ .string = "version" } },
    }, 10_000);
    defer v.deinit();
    // No portal here: an error naming it, still a well-formed answer.
    if (v.message.type == .method_return) {
        try testing.expectEqualStrings("v", v.message.signature);
        try testing.expect(v.message.body[0].unwrap().uint32 >= 1);
    }
}

test "the real portal's dialog opens at the path foretold, and closes (BAYERZ_LIVE_DIALOG=1)" {
    // It shows a dialog on the desktop for a second: only when asked.
    const asked = testing.environ.getPosix("BAYERZ_LIVE_DIALOG") orelse return error.SkipZigTest;
    if (!std.mem.eql(u8, asked, "1")) return error.SkipZigTest;
    const gpa = testing.allocator;
    const s = try dbus.address.session(testing.environ.getPosix("DBUS_SESSION_BUS_ADDRESS"), testing.environ.getPosix("XDG_RUNTIME_DIR"));
    var c = try Connection.open(gpa, s, 5000);
    defer c.deinit();
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var buf: [portal.max_request_path]u8 = undefined;
    const expected = portal.requestPath(&buf, c.unique(), "bayerz_live");
    try c.addMatch(try std.fmt.allocPrint(a, "type='signal',interface='org.freedesktop.portal.Request',member='Response',path='{s}'", .{expected}), 5000);
    var reply = try c.call(.{
        .serial = 0,
        .destination = "org.freedesktop.portal.Desktop",
        .path = "/org/freedesktop/portal/desktop",
        .interface = "org.freedesktop.portal.FileChooser",
        .member = "OpenFile",
        .signature = "ssa{sv}",
        .body = try portal.openFileBody(a, .{ .title = "Bayerz test: closes by itself", .multiple = true, .filters = &.{raw_filter}, .folder = "/tmp" }, "bayerz_live"),
    }, 30_000);
    defer reply.deinit();
    try testing.expectEqual(wire.Type.method_return, reply.message.type);
    try testing.expectEqualStrings(expected, reply.message.body[0].object_path);
    _ = linux.nanosleep(&.{ .sec = 1, .nsec = 0 }, null);
    var closed = try c.call(.{ .serial = 0, .destination = "org.freedesktop.portal.Desktop", .path = expected, .interface = "org.freedesktop.portal.Request", .member = "Close" }, 5000);
    defer closed.deinit();
    try testing.expectEqual(wire.Type.method_return, closed.message.type);
}
