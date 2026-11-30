const std = @import("std");
const builtin = @import("builtin");
const linux = std.os.linux;
const core = @import("bz_core");
const wayland = @import("../wayland/root.zig");
const wire = wayland.wire;
const protocol = wayland.protocol;
const testing = std.testing;
const Allocator = std.mem.Allocator;

const native = builtin.cpu.arch.endian();

// A protocol of our own beside the core, to reach what the core's events never carry:
// descriptors, objects and new ids in events.
const factory = struct {
    pub const name = "test_factory";
    pub const version = 3;
    pub const Request = union(enum) {
        make: struct { id: wire.NewId(child) },
        give: struct { fd: wire.Fd, size: u32 },
    };
    pub const Event = union(enum) {
        created: struct { id: wire.NewId(child) },
        fd: struct { fd: wire.Fd, size: u32 },
        two: struct { a: wire.Fd, label: wire.String, b: wire.Fd },
        ref: struct { child: wire.Id(child), maybe: ?wire.Id(child) },
    };
    pub const destructors = .{};
};

const child = struct {
    pub const name = "test_child";
    pub const version = 3;
    pub const Request = union(enum) {
        destroy: struct {},
    };
    pub const Event = union(enum) {
        ping: struct { n: u32 },
        fd: struct { fd: wire.Fd },
    };
    pub const destructors = .{.destroy};
};

const P = protocol.Protocol(.{ protocol.wl_display, protocol.wl_registry, protocol.wl_callback, factory, child });
const Test = wayland.Connection(P);

/// A client connection and the compositor's end of its socket.
fn Pair(comptime C: type) type {
    return struct {
        const Self = @This();
        c: C,
        peer: linux.fd_t,

        fn init(gpa: Allocator) !Self {
            var fds: [2]linux.fd_t = undefined;
            const rc = linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds);
            if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
            errdefer _ = linux.close(fds[1]);
            return .{ .c = try C.fromFd(gpa, fds[0]), .peer = fds[1] };
        }

        fn deinit(p: *Self) void {
            p.c.deinit();
            if (p.peer >= 0) _ = linux.close(p.peer);
        }

        fn closePeer(p: *Self) void {
            _ = linux.close(p.peer);
            p.peer = -1;
        }

        /// Sends `bytes` from the compositor's side, with `fds` (copies).
        fn send(p: *Self, bytes: []const u8, fds: []const linux.fd_t) !void {
            try sendRaw(p.peer, bytes, fds);
        }

        /// An event from the compositor.
        fn event(p: *Self, comptime I: type, object: u32, comptime tag: std.meta.Tag(I.Event), args: @FieldType(I.Event, @tagName(tag))) !void {
            const Args = @TypeOf(args);
            var buf: [wire.max_message]u8 = undefined;
            const size = try wire.encodedSize(Args, args);
            var fds: [wire.fdCount(Args)]linux.fd_t = undefined;
            try wire.encode(Args, buf[0..size], object, @backingInt(tag), args, &fds);
            try p.send(buf[0..size], &fds);
        }

        /// What the client flushed, and the descriptors that came with it.
        fn receive(p: *Self, buf: []u8, fds: *std.ArrayList(linux.fd_t)) ![]u8 {
            var control: [256]u8 align(@alignOf(linux.cmsghdr)) = undefined;
            var iov = [1]std.posix.iovec{.{ .base = buf.ptr, .len = buf.len }};
            var msg: linux.msghdr = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = &control, .controllen = control.len, .flags = 0 };
            const rc = linux.recvmsg(p.peer, &msg, linux.MSG.DONTWAIT | linux.MSG.CMSG_CLOEXEC);
            if (linux.errno(rc) != .SUCCESS) return error.NothingSent;
            if (msg.controllen >= @sizeOf(linux.cmsghdr)) {
                const h: *const linux.cmsghdr = @ptrCast(&control);
                const data: [*]const linux.fd_t = @ptrCast(@alignCast(control[@sizeOf(linux.cmsghdr)..].ptr));
                const n = (h.len - @sizeOf(linux.cmsghdr)) / @sizeOf(linux.fd_t);
                try fds.appendSlice(testing.allocator, data[0..n]);
            }
            return buf[0..rc];
        }

        /// The next event, reading whatever is waiting; null when nothing more is.
        fn pump(p: *Self) !?C.Message {
            if (try p.c.next()) |m| return m;
            while (try p.c.read()) {
                if (try p.c.next()) |m| return m;
            }
            return null;
        }
    };
}

fn sendRaw(fd: linux.fd_t, bytes: []const u8, fds: []const linux.fd_t) !void {
    var control: [256]u8 align(@alignOf(linux.cmsghdr)) = undefined;
    const iov = [1]std.posix.iovec_const{.{ .base = bytes.ptr, .len = bytes.len }};
    var msg: linux.msghdr_const = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = null, .controllen = 0, .flags = 0 };
    if (fds.len > 0) {
        const h: *linux.cmsghdr = @ptrCast(&control);
        h.* = .{ .len = @sizeOf(linux.cmsghdr) + fds.len * @sizeOf(linux.fd_t), .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
        @memcpy(control[@sizeOf(linux.cmsghdr)..][0 .. fds.len * @sizeOf(linux.fd_t)], std.mem.sliceAsBytes(fds));
        msg.control = &control;
        msg.controllen = std.mem.alignForward(usize, h.len, linux.cmsg_align);
    }
    const rc = linux.sendmsg(fd, &msg, linux.MSG.NOSIGNAL);
    if (linux.errno(rc) != .SUCCESS or rc != bytes.len) return error.SendFailed;
}

fn memfd(size: u64) !linux.fd_t {
    const rc = linux.memfd_create("t", linux.MFD.CLOEXEC);
    if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
    const fd: linux.fd_t = @intCast(rc);
    _ = linux.ftruncate(fd, @intCast(size));
    return fd;
}

fn fileSize(fd: linux.fd_t) u64 {
    return linux.lseek(fd, 0, linux.SEEK.END);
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

fn readWords(comptime n: usize, bytes: []const u8) [n]u32 {
    var out: [n]u32 = undefined;
    for (&out, 0..) |*w, i| w.* = std.mem.readInt(u32, bytes[i * 4 ..][0..4], native);
    return out;
}

fn wordBytes(comptime ws: []const u32) [ws.len * 4]u8 {
    var out: [ws.len * 4]u8 = undefined;
    for (ws, 0..) |w, i| std.mem.writeInt(u32, out[i * 4 ..][0..4], w, native);
    return out;
}

test "the socket's path follows libwayland's rules" {
    var buf: [107]u8 = undefined;
    try testing.expectEqualStrings("/run/user/1000/wayland-1", try wayland.socketPath(.{ .wayland_display = "wayland-1", .xdg_runtime_dir = "/run/user/1000/" }, &buf));
    try testing.expectEqualStrings("/run/user/1000/wayland-0", try wayland.socketPath(.{ .xdg_runtime_dir = "/run/user/1000" }, &buf));
    try testing.expectEqualStrings("/tmp/w", try wayland.socketPath(.{ .wayland_display = "/tmp/w" }, &buf));
    try testing.expectError(error.NoRuntimeDir, wayland.socketPath(.{ .wayland_display = "wayland-0" }, &buf));
    try testing.expectError(error.NoRuntimeDir, wayland.socketPath(.{ .xdg_runtime_dir = "run/user" }, &buf));
    const long: [120]u8 = @splat('a');
    try testing.expectError(error.BadSocketPath, wayland.socketPath(.{ .wayland_display = &long, .xdg_runtime_dir = "/r" }, &buf));
    try testing.expectError(error.BadSocketPath, wayland.socketPath(.{ .wayland_display = "/a\x00b" }, &buf));
}

test "nothing listening is no compositor" {
    try testing.expectError(error.NoCompositor, wayland.Core.connect(testing.allocator, .{ .wayland_display = "/nonexistent/bayerz-wayland" }));
}

test "requests go out as the protocol says, events come back typed" {
    var p = try Pair(wayland.Core).init(testing.allocator);
    defer p.deinit();
    const c = &p.c;
    const registry = try c.create(protocol.wl_registry, 1);
    try c.request(wayland.Core.display, .get_registry, .{ .registry = registry });
    const done = try c.create(protocol.wl_callback, 1);
    try c.request(wayland.Core.display, .sync, .{ .callback = done });
    const shm = try c.bind(registry.id, protocol.wl_shm, 7, 9);
    try testing.expectEqual(@as(u32, 2), c.versionOf(shm));
    try c.flush();

    var buf: [256]u8 = undefined;
    var fds: std.ArrayList(linux.fd_t) = .empty;
    defer fds.deinit(testing.allocator);
    const sent = try p.receive(&buf, &fds);
    const expected = [_]u32{
        1, 12 << 16 | 1, 2, // get_registry, new id 2
        1, 12 << 16 | 0, 3, // sync, new id 3
        2, 32 << 16 | 0, 7, 7, std.mem.readInt(u32, "wl_s", native), std.mem.readInt(u32, "hm\x00\x00", native), 2, 4, // bind
    };
    try testing.expectEqualSlices(u32, &expected, &readWords(expected.len, sent));
    try testing.expectEqual(@as(usize, 0), fds.items.len);

    try p.event(protocol.wl_registry, 2, .global, .{ .name = 1, .interface = "wl_compositor", .version = 6 });
    try p.event(protocol.wl_registry, 2, .global_remove, .{ .name = 1 });
    try p.event(protocol.wl_shm, 4, .format, .{ .format = 1 });
    try p.event(protocol.wl_callback, 3, .done, .{ .callback_data = 77 });
    try p.event(protocol.wl_display, 1, .delete_id, .{ .id = 3 });

    const g = (try p.pump()).?;
    try testing.expectEqual(@as(u32, 2), g.object);
    try testing.expectEqualStrings("wl_compositor", g.event.wl_registry.global.interface);
    try testing.expectEqual(@as(u32, 6), g.event.wl_registry.global.version);
    try testing.expectEqual(@as(u32, 1), (try p.pump()).?.event.wl_registry.global_remove.name);
    try testing.expectEqual(@as(u32, 1), (try p.pump()).?.event.wl_shm.format.format);
    try testing.expectEqual(@as(u32, 77), (try p.pump()).?.event.wl_callback.done.callback_data);
    // delete_id is handled inside: nothing more to see, and id 3 is free again.
    try testing.expectEqual(null, try p.pump());
    try testing.expectEqual(@as(u32, 3), (try c.create(protocol.wl_callback, 1)).id.raw());
}

test "a message split across reads arrives whole" {
    var p = try Pair(wayland.Core).init(testing.allocator);
    defer p.deinit();
    const registry = try p.c.create(protocol.wl_registry, 1);
    var buf: [64]u8 = undefined;
    const Args = @FieldType(protocol.wl_registry.Event, "global");
    const args: Args = .{ .name = 5, .interface = "wl_output", .version = 4 };
    const size = try wire.encodedSize(Args, args);
    try wire.encode(Args, buf[0..size], registry.id.raw(), 0, args, &.{});
    for (0..size - 1) |i| {
        try p.send(buf[i .. i + 1], &.{});
        try testing.expectEqual(null, try p.pump());
    }
    try p.send(buf[size - 1 .. size], &.{});
    try testing.expectEqualStrings("wl_output", (try p.pump()).?.event.wl_registry.global.interface);
}

test "many requests flush on their own when the buffer fills" {
    var p = try Pair(wayland.Core).init(testing.allocator);
    defer p.deinit();
    var ids: [1000]u32 = undefined;
    for (&ids) |*id| {
        const cb = try p.c.create(protocol.wl_callback, 1);
        try p.c.request(wayland.Core.display, .sync, .{ .callback = cb });
        id.* = cb.id.raw();
    }
    try p.c.flush();
    var buf: [16 * 1024]u8 = undefined;
    var fds: std.ArrayList(linux.fd_t) = .empty;
    defer fds.deinit(testing.allocator);
    var got: usize = 0;
    while (p.receive(buf[got..], &fds)) |bytes| got += bytes.len else |_| {}
    try testing.expectEqual(@as(usize, 12 * ids.len), got);
    for (ids, 0..) |id, i| try testing.expectEqual(id, readWords(3, buf[i * 12 ..][0..12])[2]);
}

test "a descriptor sent goes as a copy, the caller keeps theirs" {
    var p = try Pair(Test).init(testing.allocator);
    defer p.deinit();
    const f = try p.c.create(factory, 3);
    const fd = try memfd(4096);
    defer _ = linux.close(fd);
    const before = openDescriptors();
    try p.c.request(f.id, .give, .{ .fd = .{ .raw = fd }, .size = 4096 });
    try testing.expectEqual(before + 1, openDescriptors()); // the copy, queued
    try p.c.flush();
    try testing.expectEqual(before, openDescriptors());

    var buf: [64]u8 = undefined;
    var fds: std.ArrayList(linux.fd_t) = .empty;
    defer fds.deinit(testing.allocator);
    const sent = try p.receive(&buf, &fds);
    defer for (fds.items) |x| {
        _ = linux.close(x);
    };
    try testing.expectEqualSlices(u32, &.{ 2, 12 << 16 | 1, 4096 }, &readWords(3, sent));
    try testing.expectEqual(@as(usize, 1), fds.items.len);
    try testing.expectEqual(@as(u64, 4096), fileSize(fds.items[0]));
    try testing.expectEqual(@as(u64, 4096), fileSize(fd));
}

test "descriptors received go to their events, in order" {
    var p = try Pair(Test).init(testing.allocator);
    defer p.deinit();
    const f = try p.c.create(factory, 3);
    const a = try memfd(100);
    defer _ = linux.close(a);
    const b = try memfd(200);
    defer _ = linux.close(b);
    const c3 = try memfd(300);
    defer _ = linux.close(c3);
    const before = openDescriptors();
    try p.event(factory, f.id.raw(), .fd, .{ .fd = .{ .raw = a }, .size = 100 });
    // Two descriptors and a string between them, the descriptors sent ahead of the bytes.
    var buf: [64]u8 = undefined;
    const Args = @FieldType(factory.Event, "two");
    const args: Args = .{ .a = .{ .raw = b }, .label = "pair", .b = .{ .raw = c3 } };
    const size = try wire.encodedSize(Args, args);
    var fds: [2]linux.fd_t = undefined;
    try wire.encode(Args, buf[0..size], f.id.raw(), 2, args, &fds);
    try p.send(buf[0..4], &fds);
    try p.send(buf[4..size], &.{});

    const one = (try p.pump()).?.event.test_factory.fd;
    try testing.expectEqual(@as(u64, 100), fileSize(one.fd.raw));
    _ = linux.close(one.fd.raw);
    const two = (try p.pump()).?.event.test_factory.two;
    try testing.expectEqualStrings("pair", two.label);
    try testing.expectEqual(@as(u64, 200), fileSize(two.a.raw));
    try testing.expectEqual(@as(u64, 300), fileSize(two.b.raw));
    _ = linux.close(two.a.raw);
    _ = linux.close(two.b.raw);
    try testing.expectEqual(before, openDescriptors());
}

test "the compositor's objects come with their events" {
    var p = try Pair(Test).init(testing.allocator);
    defer p.deinit();
    const f = try p.c.create(factory, 2);
    try p.event(factory, f.id.raw(), .created, .{ .id = .{ .id = @fromBackingInt(@intCast(wire.server_id_start)) } });
    try p.event(child, wire.server_id_start, .ping, .{ .n = 9 });
    try p.event(factory, f.id.raw(), .ref, .{ .child = @fromBackingInt(@intCast(wire.server_id_start)), .maybe = null });
    const made = (try p.pump()).?.event.test_factory.created;
    const kid = made.id.id;
    // A new object takes its parent's version.
    try testing.expectEqual(@as(u32, 2), p.c.versionOf(kid));
    try testing.expectEqual(@as(u32, 9), (try p.pump()).?.event.test_child.ping.n);
    try testing.expectEqual(kid, (try p.pump()).?.event.test_factory.ref.child);
    // Destroyed, the compositor's object drops the events still on their way; its id may
    // come again.
    try p.c.request(kid, .destroy, .{});
    try p.event(child, wire.server_id_start, .ping, .{ .n = 10 });
    try p.event(factory, f.id.raw(), .created, .{ .id = .{ .id = @fromBackingInt(@intCast(wire.server_id_start)) } });
    _ = (try p.pump()).?.event.test_factory.created;
    // Out of order is refused.
    try p.event(factory, f.id.raw(), .created, .{ .id = .{ .id = @fromBackingInt(@intCast(wire.server_id_start + 5)) } });
    try testing.expectError(error.BadNewId, p.pump());
}

test "events to a destroyed object are dropped, their descriptors closed" {
    var p = try Pair(Test).init(testing.allocator);
    defer p.deinit();
    const f = try p.c.create(factory, 3);
    const k = try p.c.create(child, 3);
    try p.c.request(f.id, .make, .{ .id = k });
    try p.c.request(k.id, .destroy, .{});
    try p.c.flush();
    const fd = try memfd(1);
    defer _ = linux.close(fd);
    const before = openDescriptors();
    // In flight when it was destroyed.
    try p.event(child, k.id.raw(), .ping, .{ .n = 1 });
    try p.event(child, k.id.raw(), .fd, .{ .fd = .{ .raw = fd } });
    try p.event(protocol.wl_display, 1, .delete_id, .{ .id = k.id.raw() });
    try p.event(factory, f.id.raw(), .fd, .{ .fd = .{ .raw = fd }, .size = 1 });
    const m = (try p.pump()).?;
    try testing.expectEqual(f.id.raw(), m.object);
    Test.closeEventFds(m.event);
    try testing.expectEqual(before, openDescriptors());
    // Its id is gone now: an event to it is an error.
    try p.event(child, k.id.raw(), .ping, .{ .n = 2 });
    try testing.expectError(error.UnknownObject, p.pump());
}

test "the compositor's error ends the connection, its message made printable" {
    var p = try Pair(wayland.Core).init(testing.allocator);
    defer p.deinit();
    try p.event(protocol.wl_display, 1, .@"error", .{ .object_id = 1, .code = 1, .message = "bad\x1b[31m request \xc3\xa8" });
    try testing.expectError(error.ProtocolError, p.pump());
    const f = p.c.failure.?;
    try testing.expectEqual(@as(u32, 1), f.code);
    try testing.expectEqualStrings("bad?[31m request ??", f.message());
    try testing.expectError(error.Disconnected, p.pump());
    try testing.expectError(error.Disconnected, p.c.flush());
}

test "a closed socket is a disconnection" {
    var p = try Pair(wayland.Core).init(testing.allocator);
    defer p.deinit();
    p.closePeer();
    try testing.expectError(error.Disconnected, p.pump());
}

/// What `bytes` sent as events to a fresh connection make it say.
fn expectRefused(expected: anyerror, bytes: []const u8, fds: []const linux.fd_t) !void {
    var p = try Pair(Test).init(testing.allocator);
    defer p.deinit();
    _ = try p.c.create(factory, 3); // id 2
    _ = try p.c.create(child, 3); // id 3
    _ = try p.c.create(protocol.wl_callback, 1); // id 4
    try p.send(bytes, fds);
    const before = openDescriptors();
    const got: anyerror = while (true) {
        const m = (p.pump() catch |err| break err) orelse break error.NoError;
        Test.closeEventFds(m.event);
    };
    try testing.expectEqual(expected, got);
    // Broken for good.
    try testing.expectError(error.Disconnected, p.pump());
    p.c.deinit();
    p.c = try Test.fromFd(testing.allocator, try memfd(0));
    // Every descriptor received was closed, those queued with the connection's end too.
    try testing.expect(openDescriptors() <= before);
}

test "messages the compositor may not send are refused" {
    const fd = try memfd(1);
    defer _ = linux.close(fd);
    const s = std.mem.readInt(u32, "ab\x00\x00", native);
    try expectRefused(error.BadHeader, &wordBytes(&.{ 2, 4 << 16 }), &.{});
    try expectRefused(error.BadHeader, &wordBytes(&.{ 2, 10 << 16, 0 }), &.{});
    try expectRefused(error.BadHeader, &wordBytes(&.{ 2, 0xfffc << 16 }), &.{});
    try expectRefused(error.UnknownObject, &wordBytes(&.{ 99, 12 << 16, 0 }), &.{});
    try expectRefused(error.UnknownObject, &wordBytes(&.{ 0, 12 << 16, 0 }), &.{});
    try expectRefused(error.UnknownOpcode, &wordBytes(&.{ 2, 8 << 16 | 4 }), &.{});
    try expectRefused(error.UnknownOpcode, &wordBytes(&.{ 1, 8 << 16 | 2 }), &.{});
    // Arguments: too few, too many, a string past its message, a required object of 0.
    try expectRefused(error.BadLength, &wordBytes(&.{ 3, 8 << 16 }), &.{});
    try expectRefused(error.BadLength, &wordBytes(&.{ 3, 16 << 16, 1, 2 }), &.{});
    try expectRefused(error.BadLength, &wordBytes(&.{ 2, 16 << 16 | 2, 40, s }), &.{ fd, fd });
    try expectRefused(error.NullObject, &wordBytes(&.{ 2, 16 << 16 | 3, 0, 0 }), &.{});
    try expectRefused(error.NullObject, &wordBytes(&.{ 2, 12 << 16, 0 }), &.{});
    // An object of another interface, or none, where a test_child is due.
    try expectRefused(error.WrongInterface, &wordBytes(&.{ 2, 16 << 16 | 3, 4, 0 }), &.{});
    try expectRefused(error.UnknownObject, &wordBytes(&.{ 2, 16 << 16 | 3, 3, 50 }), &.{});
    // A descriptor the message needs never came; descriptors no message claims.
    try expectRefused(error.MissingFd, &wordBytes(&.{ 2, 12 << 16 | 1, 1 }), &.{});
    try expectRefused(error.BadNewId, &wordBytes(&.{ 2, 12 << 16, 5 }), &.{});
    try expectRefused(error.BadString, &wordBytes(&.{ 1, 20 << 16, 1, 1, 0 }), &.{});
    try expectRefused(error.UnknownObject, &wordBytes(&.{ 1, 12 << 16 | 1, 1 }), &.{});
    try expectRefused(error.UnknownObject, &wordBytes(&.{ 1, 12 << 16 | 1, 77 }), &.{});
    // delete_id of a live object of ours (a callback before its done, a child never
    // destroyed): its id would be handed out again while still in use.
    try expectRefused(error.UnknownObject, &wordBytes(&.{ 1, 12 << 16 | 1, 4 }), &.{});
    try expectRefused(error.UnknownObject, &wordBytes(&.{ 1, 12 << 16 | 1, 3 }), &.{});
}

test "descriptors beyond what any message claims are refused" {
    var p = try Pair(Test).init(testing.allocator);
    defer p.deinit();
    const fd = try memfd(1);
    defer _ = linux.close(fd);
    const before = openDescriptors();
    var many: [wire.max_fds]linux.fd_t = @splat(fd);
    // A message that never completes, descriptors arriving with each piece of it.
    try p.send(&wordBytes(&.{ 2, 4092 << 16 }), &.{});
    var refused = false;
    for (0..8) |_| {
        try p.send(&wordBytes(&.{0}), &many);
        _ = p.pump() catch |err| {
            try testing.expectEqual(error.TooManyFds, err);
            refused = true;
            break;
        };
    }
    try testing.expect(refused);
    p.c.deinit();
    p.c = try Test.fromFd(testing.allocator, try memfd(0));
    p.closePeer();
    try testing.expect(openDescriptors() <= before);
}

// --- Untrusted input: every byte stream from the compositor, with descriptors.

fn feed(gpa: Allocator, input: []const u8) !void {
    var p = try Pair(Test).init(gpa);
    defer p.deinit();
    _ = try p.c.create(factory, 3);
    _ = try p.c.create(child, 3);
    _ = try p.c.create(protocol.wl_registry, 1);
    const k = try p.c.create(child, 3);
    try p.c.request(k.id, .destroy, .{}); // a zombie, id 5
    if (input.len == 0) return;
    // The first byte: how many descriptors come with the bytes.
    var fds: [3]linux.fd_t = undefined;
    const n = input[0] % 4;
    for (fds[0..n], 0..) |*f, i| f.* = try memfd(i);
    defer for (fds[0..n]) |f| {
        _ = linux.close(f);
    };
    try sendRaw(p.peer, input[1..], fds[0..n]);
    while (try p.pump()) |m| Test.closeEventFds(m.event);
}

fn feedChecked(gpa: Allocator, input: []const u8) anyerror!void {
    const before = openDescriptors();
    defer if (openDescriptors() != before) @panic("a descriptor leaked");
    return feed(gpa, input);
}

const seeds = [_][]const u8{
    "\x00" ++ wordBytes(&.{ 2, 12 << 16, 0xff00_0000, 0xff00_0000, 8 << 16 | 0, 3, 16 << 16 | 3, 0xff00_0000, 0 }),
    "\x01" ++ wordBytes(&.{ 2, 16 << 16 | 1, 7, 2, 3, 12 << 16, 1 }),
    "\x02" ++ wordBytes(&.{ 2, 20 << 16 | 2, 3, std.mem.readInt(u32, "ab\x00\x00", native), 5, 12 << 16 | 1 }),
    "\x00" ++ wordBytes(&.{ 4, 28 << 16, 1, 4, std.mem.readInt(u32, "wl_\x00", native), 1, 1, 12 << 16 | 1, 3 }),
    "\x00" ++ wordBytes(&.{ 1, 28 << 16, 2, 0, 8, std.mem.readInt(u32, "bad ", native), std.mem.readInt(u32, "msg\x00", native) }),
};

test "any bytes from the compositor are read safely" {
    for (seeds) |s| feedChecked(testing.allocator, s) catch {};
    try core.testing.fuzzParser(feedChecked, &seeds);
}

test "events that allocate fail cleanly when memory runs out" {
    for (seeds) |s| try core.testing.expectAllocationFailureSafe(feed, s);
}

// --- The real compositor, when there is one: our bytes judged by another implementation.

test "a session with the compositor: registry, shared memory, a descriptor passed" {
    var c = (try liveConnection()) orelse return error.SkipZigTest;
    defer c.deinit();
    const registry = try c.create(protocol.wl_registry, 1);
    try c.request(wayland.Core.display, .get_registry, .{ .registry = registry });
    var shm: ?wire.Id(protocol.wl_shm) = null;
    var compositor = false;
    try roundtrip(&c, struct {
        fn on(cc: *wayland.Core, m: wayland.Core.Message, ctx: anytype) !void {
            switch (m.event) {
                .wl_registry => |e| switch (e) {
                    .global => |g| {
                        if (std.mem.eql(u8, g.interface, "wl_compositor")) ctx.compositor.* = true;
                        if (std.mem.eql(u8, g.interface, "wl_shm")) ctx.shm.* = try cc.bind(ctx.registry, protocol.wl_shm, g.name, g.version);
                    },
                    else => {},
                },
                else => {},
            }
        }
    }, .{ .compositor = &compositor, .shm = &shm, .registry = registry.id });
    try testing.expect(compositor);

    var formats: [2]bool = .{ false, false };
    try roundtrip(&c, struct {
        fn on(_: *wayland.Core, m: wayland.Core.Message, ctx: anytype) !void {
            if (m.event == .wl_shm) {
                const f = m.event.wl_shm.format.format;
                if (f < 2) ctx.formats[f] = true;
            }
        }
    }, .{ .formats = &formats });
    try testing.expectEqual([2]bool{ true, true }, formats);

    // A pool over a memfd, a buffer in it, everything destroyed: the compositor checks it all.
    const fd = try memfd(64 * 64 * 4);
    defer _ = linux.close(fd);
    const pool = try c.create(protocol.wl_shm_pool, c.versionOf(shm.?));
    try c.request(shm.?, .create_pool, .{ .id = pool, .fd = .{ .raw = fd }, .size = 64 * 64 * 4 });
    const buffer = try c.create(protocol.wl_buffer, 1);
    try c.request(pool.id, .create_buffer, .{ .id = buffer, .offset = 0, .width = 64, .height = 64, .stride = 256, .format = 0 });
    try c.request(buffer.id, .destroy, .{});
    try c.request(pool.id, .destroy, .{});
    if (c.versionOf(shm.?) >= 2) try c.request(shm.?, .release, .{});
    try roundtrip(&c, struct {
        fn on(_: *wayland.Core, _: wayland.Core.Message, _: anytype) !void {}
    }, .{});
    try testing.expectEqual(null, c.failure);
}

test "the compositor's own error reaches us whole" {
    var c = (try liveConnection()) orelse return error.SkipZigTest;
    defer c.deinit();
    const registry = try c.create(protocol.wl_registry, 1);
    try c.request(wayland.Core.display, .get_registry, .{ .registry = registry });
    var shm: ?wire.Id(protocol.wl_shm) = null;
    try roundtrip(&c, struct {
        fn on(cc: *wayland.Core, m: wayland.Core.Message, ctx: anytype) !void {
            if (m.event == .wl_registry and m.event.wl_registry == .global) {
                const g = m.event.wl_registry.global;
                if (std.mem.eql(u8, g.interface, "wl_shm")) ctx.shm.* = try cc.bind(ctx.registry, protocol.wl_shm, g.name, g.version);
            }
        }
    }, .{ .shm = &shm, .registry = registry.id });
    // A buffer larger than its pool: the compositor must refuse it, naming the pool.
    const fd = try memfd(4096);
    defer _ = linux.close(fd);
    const pool = try c.create(protocol.wl_shm_pool, c.versionOf(shm.?));
    try c.request(shm.?, .create_pool, .{ .id = pool, .fd = .{ .raw = fd }, .size = 4096 });
    const buffer = try c.create(protocol.wl_buffer, 1);
    try c.request(pool.id, .create_buffer, .{ .id = buffer, .offset = 0, .width = 64, .height = 64, .stride = 256, .format = 0 });
    const done = try c.create(protocol.wl_callback, 1);
    try c.request(wayland.Core.display, .sync, .{ .callback = done });
    while (true) {
        const m = c.nextWait() catch |err| {
            try testing.expectEqual(error.ProtocolError, err);
            break;
        };
        if (m.object == done.id.raw()) return error.TestUnexpectedResult;
    }
    const f = c.failure.?;
    try testing.expectEqual(pool.id.raw(), f.object);
    try testing.expect(f.message().len > 0);
}

fn liveConnection() !?wayland.Core {
    const env: wayland.Env = .{
        .wayland_display = testing.environ.getPosix("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = testing.environ.getPosix("XDG_RUNTIME_DIR"),
    };
    if (env.wayland_display == null) return null;
    return wayland.Core.connect(testing.allocator, env) catch |err| switch (err) {
        error.NoCompositor => null,
        else => err,
    };
}

/// Sends a sync and hands every event before its answer to `Handler.on`.
fn roundtrip(c: *wayland.Core, comptime Handler: type, ctx: anytype) !void {
    const done = try c.create(protocol.wl_callback, 1);
    try c.request(wayland.Core.display, .sync, .{ .callback = done });
    while (true) {
        const m = c.nextWait() catch |err| {
            if (c.failure) |f| std.log.err("compositor: {s}", .{f.message()});
            return err;
        };
        if (m.object == done.id.raw()) return;
        try Handler.on(c, m, ctx);
    }
}

test "our clipboard offered to a compositor gone is freed once" {
    const Clipboard = @import("../wayland/clipboard.zig").Clipboard;
    var p = try Pair(wayland.Core).init(testing.allocator);
    defer p.deinit();
    const c = &p.c;
    const manager = try c.create(protocol.wl_data_device_manager, 3);
    const device = try c.create(protocol.wl_data_device, 3);
    var cb: Clipboard = .{ .device = device.id };
    defer cb.deinit(testing.allocator);
    try cb.offer(testing.allocator, c, manager.id, "first", 1);
    p.closePeer();
    try testing.expectError(error.Disconnected, cb.offer(testing.allocator, c, manager.id, "second", 2));
    try testing.expectEqualStrings("second", cb.owned.?);
}
