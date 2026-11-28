const std = @import("std");
const builtin = @import("builtin");
const linux = std.os.linux;
const core = @import("bz_core");
const wayland = @import("../wayland/root.zig");
const Platform = @import("../Platform.zig");
const conformance = @import("../conformance.zig");
const event = @import("../event.zig");
const wire = wayland.wire;
const protocol = wayland.protocol;
const Window = wayland.Window;
const testing = std.testing;
const Allocator = std.mem.Allocator;

const native = builtin.cpu.arch.endian();
const P = protocol.core;
const Mode = protocol.zxdg_toplevel_decoration_v1.Mode;

/// Any request of any interface of the core.
const Request = blk: {
    const list = P.interfaces;
    var names: [list.len][:0]const u8 = undefined;
    var types: [list.len]type = undefined;
    for (list, 0..) |I, i| {
        names[i] = I.name;
        types[i] = I.Request;
    }
    const attrs: [list.len]std.builtin.Type.Union.FieldAttributes = @splat(.{});
    break :blk @Union(.auto, P.Kind, &names, &types, &attrs);
};

/// What the fake compositor offers and answers.
const Behaviour = struct {
    xdg_shell: bool = true,
    argb8888: bool = true,
    compositor_version: u32 = 5,
    /// The mode it answers with; null: no decoration manager at all.
    decoration: ?Mode = .server_side,
    width: i32 = 800,
    height: i32 = 600,
    bounds: ?[2]i32 = null,
    /// Never sends the first configure.
    silent: bool = false,
};

/// A compositor in a test: it decodes the client's requests, keeps what they made, and
/// answers enough of them for a window to open.
const Fake = struct {
    gpa: Allocator,
    peer: linux.fd_t,
    b: Behaviour,
    kinds: std.AutoHashMapUnmanaged(u32, P.Kind) = .empty,
    log: std.ArrayList(Logged) = .empty,
    in: [1 << 16]u8 = undefined,
    in_len: usize = 0,
    fds: wire.FdQueue = .{},
    maps: std.ArrayList([]align(std.heap.page_size_min) u8) = .empty,
    pools: std.AutoHashMapUnmanaged(u32, []const u8) = .empty,
    buffers: std.AutoHashMapUnmanaged(u32, Buf) = .empty,
    serial: u32 = 100,
    configured: bool = false,
    acked: ?u32 = null,
    attached: ?u32 = null,
    shown: ?u32 = null,
    frame: ?u32 = null,
    title: std.ArrayList(u8) = .empty,
    app_id: std.ArrayList(u8) = .empty,
    min_size: [2]i32 = .{ 0, 0 },
    mode_asked: ?u32 = null,
    pongs: std.ArrayList(u32) = .empty,
    ids: struct { registry: u32 = 0, xdg_surface: u32 = 0, toplevel: u32 = 0, decoration: u32 = 0, wm_base: u32 = 0 } = .{},

    const Logged = struct { kind: P.Kind, opcode: u16 };
    const Buf = struct { bytes: []const u8, width: u32, height: u32, stride: u32 };

    fn deinit(f: *Fake) void {
        const gpa = f.gpa;
        f.kinds.deinit(gpa);
        f.log.deinit(gpa);
        f.fds.closeAll();
        for (f.maps.items) |m| _ = linux.munmap(m.ptr, m.len);
        f.maps.deinit(gpa);
        f.pools.deinit(gpa);
        f.buffers.deinit(gpa);
        f.title.deinit(gpa);
        f.app_id.deinit(gpa);
        f.pongs.deinit(gpa);
        if (f.peer >= 0) _ = linux.close(f.peer);
    }

    /// Answers until the first configure is acked or the client goes away.
    fn serve(f: *Fake) void {
        while (f.acked == null) {
            var pfd = [1]linux.pollfd{.{ .fd = f.peer, .events = linux.POLL.IN, .revents = 0 }};
            var ts: linux.timespec = .{ .sec = 5, .nsec = 0 };
            if (linux.ppoll(&pfd, 1, &ts, null) == 0) return;
            const more = f.receive(0) catch return;
            if (!more) return;
            f.process() catch return;
        }
    }

    /// What the client sent since, without waiting.
    fn drain(f: *Fake) !void {
        while (try f.receive(linux.MSG.DONTWAIT)) {}
        try f.process();
    }

    /// False when the client closed, or (not waiting) nothing was there.
    fn receive(f: *Fake, flags: u32) !bool {
        var control: [512]u8 align(@alignOf(linux.cmsghdr)) = undefined;
        var iov = [1]std.posix.iovec{.{ .base = f.in[f.in_len..].ptr, .len = f.in.len - f.in_len }};
        var msg: linux.msghdr = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = &control, .controllen = control.len, .flags = 0 };
        const rc = linux.recvmsg(f.peer, &msg, flags | linux.MSG.CMSG_CLOEXEC);
        switch (linux.errno(rc)) {
            .SUCCESS => {},
            .AGAIN => return false,
            else => return error.ReceiveFailed,
        }
        if (msg.controllen >= @sizeOf(linux.cmsghdr)) {
            const h: *const linux.cmsghdr = @ptrCast(&control);
            const data: [*]const linux.fd_t = @ptrCast(@alignCast(control[@sizeOf(linux.cmsghdr)..].ptr));
            for (data[0 .. (h.len - @sizeOf(linux.cmsghdr)) / @sizeOf(linux.fd_t)]) |fd| f.fds.push(fd);
        }
        f.in_len += rc;
        return rc > 0;
    }

    fn process(f: *Fake) !void {
        var at: usize = 0;
        while (f.in_len - at >= wire.header_size) {
            const h = wire.Header.read(f.in[at..][0..wire.header_size]);
            if (f.in_len - at < h.size) break;
            const kind: P.Kind = if (h.object == 1) .wl_display else f.kinds.get(h.object) orelse return error.UnknownObject;
            const req = try decodeRequest(kind, h.opcode, f.in[at + wire.header_size .. at + h.size], &f.fds);
            try f.log.append(f.gpa, .{ .kind = kind, .opcode = h.opcode });
            try f.track(h.object, req);
            try f.handle(h.object, req);
            at += h.size;
        }
        std.mem.copyForwards(u8, f.in[0 .. f.in_len - at], f.in[at..f.in_len]);
        f.in_len -= at;
    }

    fn decodeRequest(kind: P.Kind, opcode: u16, body: []const u8, fds: *wire.FdQueue) !Request {
        switch (kind) {
            inline else => |k| {
                const R = P.Interface(k).Request;
                inline for (@typeInfo(R).@"union".field_names, @typeInfo(R).@"union".field_types, 0..) |n, t, i| {
                    if (opcode == i) return @unionInit(Request, @tagName(k), @unionInit(R, n, try wire.decode(t, body, fds)));
                }
                return error.UnknownOpcode;
            },
        }
    }

    /// New ids become objects; destructors end them (and the client hears `delete_id`).
    fn track(f: *Fake, object: u32, req: Request) !void {
        switch (req) {
            inline else => |r, k| switch (r) {
                inline else => |args, tag| {
                    inline for (@typeInfo(@TypeOf(args)).@"struct".field_names, @typeInfo(@TypeOf(args)).@"struct".field_types) |n, t| {
                        switch (comptime wire.argKind(t)) {
                            .new_id => if (comptime P.contains(t.Interface)) try f.kinds.put(f.gpa, @field(args, n).id.raw(), P.kindOf(t.Interface)),
                            .untyped_new_id => {
                                const u = @field(args, n);
                                inline for (P.interfaces) |I| {
                                    if (std.mem.eql(u8, u.interface, I.name)) try f.kinds.put(f.gpa, u.id, P.kindOf(I));
                                }
                            },
                            else => {},
                        }
                    }
                    if (comptime P.isDestructor(P.Interface(k), tag)) {
                        _ = f.kinds.remove(object);
                        try f.event(protocol.wl_display, 1, .delete_id, .{ .id = object });
                    }
                },
            },
        }
    }

    fn handle(f: *Fake, object: u32, req: Request) !void {
        switch (req) {
            .wl_display => |r| switch (r) {
                .get_registry => |a| {
                    f.ids.registry = a.registry.id.raw();
                    const reg = f.ids.registry;
                    try f.event(protocol.wl_registry, reg, .global, .{ .name = 1, .interface = "wl_compositor", .version = f.b.compositor_version });
                    try f.event(protocol.wl_registry, reg, .global, .{ .name = 2, .interface = "wl_shm", .version = 2 });
                    if (f.b.xdg_shell) try f.event(protocol.wl_registry, reg, .global, .{ .name = 3, .interface = "xdg_wm_base", .version = 6 });
                    if (f.b.decoration != null) try f.event(protocol.wl_registry, reg, .global, .{ .name = 4, .interface = "zxdg_decoration_manager_v1", .version = 1 });
                    try f.event(protocol.wl_registry, reg, .global, .{ .name = 5, .interface = "wl_seat", .version = 9 });
                },
                .sync => |a| {
                    try f.event(protocol.wl_callback, a.callback.id.raw(), .done, .{ .callback_data = 0 });
                    try f.event(protocol.wl_display, 1, .delete_id, .{ .id = a.callback.id.raw() });
                },
            },
            .wl_registry => |r| {
                const id = r.bind.id;
                if (std.mem.eql(u8, id.interface, "wl_shm")) {
                    if (f.b.argb8888) try f.event(protocol.wl_shm, id.id, .format, .{ .format = 0 });
                    try f.event(protocol.wl_shm, id.id, .format, .{ .format = 1 });
                }
                if (std.mem.eql(u8, id.interface, "xdg_wm_base")) f.ids.wm_base = id.id;
            },
            .wl_shm => |r| switch (r) {
                .create_pool => |a| {
                    defer _ = linux.close(a.fd.raw);
                    const size: usize = @intCast(a.size);
                    const addr = linux.mmap(null, size, .{ .READ = true }, .{ .TYPE = .SHARED }, a.fd.raw, 0);
                    if (linux.errno(addr) != .SUCCESS) return error.MapFailed;
                    const m = @as([*]align(std.heap.page_size_min) u8, @ptrFromInt(addr))[0..size];
                    try f.maps.append(f.gpa, m);
                    try f.pools.put(f.gpa, a.id.id.raw(), m);
                },
                .release => {},
            },
            .wl_shm_pool => |r| switch (r) {
                .create_buffer => |a| {
                    const pool = f.pools.get(object).?;
                    const start: usize = @intCast(a.offset);
                    const len: usize = @intCast(a.stride * a.height);
                    try f.buffers.put(f.gpa, a.id.id.raw(), .{ .bytes = pool[start..][0..len], .width = @intCast(a.width), .height = @intCast(a.height), .stride = @intCast(a.stride) });
                },
                else => {},
            },
            .wl_buffer => _ = f.buffers.remove(object),
            .wl_surface => |r| switch (r) {
                .attach => |a| f.attached = if (a.buffer) |b| b.raw() else null,
                .frame => |a| f.frame = a.callback.id.raw(),
                .commit => {
                    if (!f.configured) {
                        f.configured = true;
                        if (!f.b.silent) try f.configure(f.b.width, f.b.height, &.{.activated});
                    } else f.shown = f.attached;
                },
                else => {},
            },
            .xdg_wm_base => |r| switch (r) {
                .get_xdg_surface => |a| f.ids.xdg_surface = a.id.id.raw(),
                .pong => |a| try f.pongs.append(f.gpa, a.serial),
                else => {},
            },
            .xdg_surface => |r| switch (r) {
                .get_toplevel => |a| f.ids.toplevel = a.id.id.raw(),
                .ack_configure => |a| f.acked = a.serial,
                else => {},
            },
            .xdg_toplevel => |r| switch (r) {
                .set_title => |a| {
                    f.title.clearRetainingCapacity();
                    try f.title.appendSlice(f.gpa, a.title);
                },
                .set_app_id => |a| {
                    f.app_id.clearRetainingCapacity();
                    try f.app_id.appendSlice(f.gpa, a.app_id);
                },
                .set_min_size => |a| f.min_size = .{ a.width, a.height },
                else => {},
            },
            .zxdg_decoration_manager_v1 => |r| switch (r) {
                .get_toplevel_decoration => |a| f.ids.decoration = a.id.id.raw(),
                else => {},
            },
            .zxdg_toplevel_decoration_v1 => |r| switch (r) {
                .set_mode => |a| f.mode_asked = a.mode,
                else => {},
            },
            else => {},
        }
    }

    /// A configure sequence: decoration mode, bounds, size and states, then the serial.
    fn configure(f: *Fake, width: i32, height: i32, states: []const protocol.xdg_toplevel.State) !void {
        if (f.ids.decoration != 0) if (f.b.decoration) |m| try f.event(protocol.zxdg_toplevel_decoration_v1, f.ids.decoration, .configure, .{ .mode = @backingInt(m) });
        if (f.b.bounds) |b| try f.event(protocol.xdg_toplevel, f.ids.toplevel, .configure_bounds, .{ .width = b[0], .height = b[1] });
        var words: [16]u8 = undefined;
        for (states, 0..) |s, i| std.mem.writeInt(u32, words[i * 4 ..][0..4], @backingInt(s), native);
        try f.event(protocol.xdg_toplevel, f.ids.toplevel, .configure, .{ .width = width, .height = height, .states = words[0 .. states.len * 4] });
        f.serial += 1;
        try f.event(protocol.xdg_surface, f.ids.xdg_surface, .configure, .{ .serial = f.serial });
    }

    fn event(f: *Fake, comptime I: type, object: u32, comptime tag: std.meta.Tag(I.Event), args: @FieldType(I.Event, @tagName(tag))) !void {
        const Args = @TypeOf(args);
        var buf: [wire.max_message]u8 = undefined;
        const size = try wire.encodedSize(Args, args);
        var fds: [wire.fdCount(Args)]linux.fd_t = undefined;
        try wire.encode(Args, buf[0..size], object, @backingInt(tag), args, &fds);
        try f.raw(buf[0..size]);
    }

    fn raw(f: *Fake, bytes: []const u8) !void {
        const rc = linux.sendto(f.peer, bytes.ptr, bytes.len, linux.MSG.NOSIGNAL, null, 0);
        switch (linux.errno(rc)) {
            .SUCCESS => if (rc != bytes.len) return error.SendFailed,
            // The client has gone: what it would have heard no longer matters.
            .PIPE, .CONNRESET => {},
            else => return error.SendFailed,
        }
    }

    /// The pending frame callback fires, as when the compositor has shown the frame.
    fn frameDone(f: *Fake) !void {
        const cb = f.frame.?;
        f.frame = null;
        try f.event(protocol.wl_callback, cb, .done, .{ .callback_data = 0 });
        _ = f.kinds.remove(cb);
        try f.event(protocol.wl_display, 1, .delete_id, .{ .id = cb });
    }

    fn release(f: *Fake, buffer: u32) !void {
        try f.event(protocol.wl_buffer, buffer, .release, .{});
    }

    fn count(f: *const Fake, comptime I: type, comptime tag: std.meta.Tag(I.Request)) usize {
        var n: usize = 0;
        for (f.log.items) |l| {
            if (l.kind == P.kindOf(I) and l.opcode == @backingInt(tag)) n += 1;
        }
        return n;
    }

    /// The pixel at (x, y) of the buffer last shown.
    fn shownPixel(f: *const Fake, x: u32, y: u32) u32 {
        const b = f.buffers.get(f.shown.?).?;
        return std.mem.readInt(u32, b.bytes[y * b.stride + x * 4 ..][0..4], native);
    }

    fn shownSize(f: *const Fake) [2]u32 {
        const b = f.buffers.get(f.shown.?).?;
        return .{ b.width, b.height };
    }
};

/// The fake always lives on the testing allocator: a failing `gpa` reaches only the window.
const Setup = struct {
    f: *Fake,
    w: *Window,

    fn p(s: *Setup) Platform {
        return s.w.platform();
    }

    fn deinit(s: *Setup) void {
        s.w.deinit();
        s.f.deinit();
        testing.allocator.destroy(s.f);
    }
};

fn openWith(gpa: Allocator, b: Behaviour, options: Window.Options) !Setup {
    var fds: [2]linux.fd_t = undefined;
    if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds)) != .SUCCESS) return error.SystemResources;
    const f = testing.allocator.create(Fake) catch |err| {
        _ = linux.close(fds[0]);
        _ = linux.close(fds[1]);
        return err;
    };
    f.* = .{ .gpa = testing.allocator, .peer = fds[1], .b = b };
    errdefer {
        f.deinit();
        testing.allocator.destroy(f);
    }
    const t = std.Thread.spawn(.{}, Fake.serve, .{f}) catch |err| {
        _ = linux.close(fds[0]);
        return err;
    };
    const conn = wayland.Core.fromFd(gpa, fds[0]) catch |err| {
        _ = linux.shutdown(fds[1], linux.SHUT.RDWR);
        t.join();
        return err;
    };
    const w = Window.fromConnection(gpa, conn, options) catch |err| {
        t.join();
        return err;
    };
    t.join();
    return .{ .f = f, .w = w };
}

fn open(b: Behaviour) !Setup {
    return openWith(testing.allocator, b, .{});
}

/// Events ready now, after the fake's last words.
fn poll(s: *Setup, buf: []event.Event) ![]event.Event {
    const batch = try s.p().wait(buf, 0);
    try s.f.drain();
    return batch.events;
}

fn solid(gpa: Allocator, w: u32, h: u32, colour: u32) ![]u32 {
    const px = try gpa.alloc(u32, @as(usize, w) * h);
    @memset(px, colour);
    return px;
}

fn frameOf(px: []const u32, w: u32, h: u32) Platform.Frame {
    return .{ .width = w, .height = h, .stride = w, .pixels = px };
}

test "a window opens, decorated by the compositor when it offers to" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    const g = s.p().windowGeometry();
    try testing.expectEqual(800, g.physical.w);
    try testing.expectEqual(600, g.physical.h);
    try testing.expectEqual(Window.Decorations.server, s.w.decorations);
    try testing.expectEqual(@backingInt(Mode.server_side), s.f.mode_asked.?);
    try testing.expectEqualStrings("Bayerz", s.f.title.items);
    try testing.expectEqualStrings("bayerz", s.f.app_id.items);
    try testing.expectEqual([2]i32{ Window.min_width, Window.min_height }, s.f.min_size);
    try testing.expectEqual(s.f.serial, s.f.acked.?);
    try testing.expect(s.w.state.activated);
    // The surface is never shown before a frame.
    try testing.expectEqual(null, s.f.shown);
}

test "without the compositor's decorations the window draws its own title bar" {
    var s = try open(.{ .decoration = null });
    defer s.deinit();
    try testing.expectEqual(Window.Decorations.client, s.w.decorations);
    const g = s.p().windowGeometry();
    try testing.expectEqual(800, g.physical.w);
    try testing.expectEqual(600 - Window.title_bar, g.physical.h);
    try testing.expectEqual([2]i32{ Window.min_width, Window.min_height + Window.title_bar }, s.f.min_size);

    const px = try solid(testing.allocator, g.physical.w, g.physical.h, 0xff336699);
    defer testing.allocator.free(px);
    try s.p().present(frameOf(px, g.physical.w, g.physical.h));
    try s.f.drain();
    try testing.expectEqual([2]u32{ 800, 600 }, s.f.shownSize());
    // The bar's grey above, its edge, then the frame as given.
    try testing.expectEqual(0xff2d2d2d, s.f.shownPixel(10, 5));
    try testing.expectEqual(0xff1a1a1a, s.f.shownPixel(10, Window.title_bar - 1));
    try testing.expectEqual(0xff336699, s.f.shownPixel(10, Window.title_bar));
    try testing.expectEqual(0xff336699, s.f.shownPixel(799, 599));
    // The close glyph's centre, at the right, in the active grey.
    try testing.expectEqual(0xffc8c8c8, s.f.shownPixel(800 - Window.title_bar / 2, Window.title_bar / 2));
}

test "the compositor may ask for client-side decorations" {
    var s = try open(.{ .decoration = .client_side });
    defer s.deinit();
    try testing.expectEqual(@backingInt(Mode.server_side), s.f.mode_asked.?);
    try testing.expectEqual(Window.Decorations.client, s.w.decorations);
    try testing.expectEqual(600 - Window.title_bar, s.p().windowGeometry().physical.h);
}

test "a size left to the window is the one asked for, within the bounds" {
    {
        var s = try open(.{ .width = 0, .height = 0 });
        defer s.deinit();
        const g = s.p().windowGeometry();
        try testing.expectEqual(1280, g.physical.w);
        try testing.expectEqual(800, g.physical.h);
    }
    {
        var s = try open(.{ .width = 0, .height = 0, .bounds = .{ 1000, 700 } });
        defer s.deinit();
        const g = s.p().windowGeometry();
        try testing.expectEqual(1000, g.physical.w);
        try testing.expectEqual(700, g.physical.h);
    }
}

test "frames wait for the compositor's frame callback, buffers are reused once released" {
    var s = try open(.{});
    defer s.deinit();
    const px = try solid(testing.allocator, 800, 600, 0xff000000);
    defer testing.allocator.free(px);
    const frame = frameOf(px, 800, 600);
    var buf: [8]event.Event = undefined;

    try s.p().present(frame);
    try testing.expectError(error.FrameNotReady, s.p().present(frame));
    try s.f.drain();
    const first = s.f.shown.?;
    try testing.expectEqual(0, (try poll(&s, &buf)).len);

    try s.f.frameDone();
    const events = try poll(&s, &buf);
    try testing.expectEqual(1, events.len);
    try testing.expectEqual(.frame_ready, std.meta.activeTag(events[0].kind));

    // The first buffer is still the compositor's: a second one is made.
    try s.p().present(frame);
    try s.f.drain();
    const second = s.f.shown.?;
    try testing.expect(second != first);
    try s.f.release(first);
    try s.f.frameDone();
    _ = try poll(&s, &buf);
    try s.p().present(frame);
    try s.f.drain();
    try testing.expectEqual(first, s.f.shown.?);
    try testing.expectEqual(2, s.f.count(protocol.wl_shm_pool, .create_buffer));
    try testing.expectEqual(3, s.f.count(protocol.wl_surface, .damage_buffer));
}

test "every buffer still the compositor's is a frame not ready" {
    var s = try open(.{});
    defer s.deinit();
    const px = try solid(testing.allocator, 800, 600, 0xff000000);
    defer testing.allocator.free(px);
    var buf: [8]event.Event = undefined;
    for (0..Window.max_buffers) |_| {
        try s.p().present(frameOf(px, 800, 600));
        try s.f.drain();
        try s.f.frameDone();
        _ = try poll(&s, &buf);
    }
    try testing.expectError(error.FrameNotReady, s.p().present(frameOf(px, 800, 600)));
}

test "a new size from the compositor is a resize; frames of the old size are refused" {
    var s = try open(.{});
    defer s.deinit();
    const old = try solid(testing.allocator, 800, 600, 0xff000000);
    defer testing.allocator.free(old);
    var buf: [8]event.Event = undefined;
    try s.p().present(frameOf(old, 800, 600));
    try s.f.drain();
    const first = s.f.shown.?;
    try s.f.frameDone();
    try s.f.release(first);
    try s.f.configure(640, 480, &.{});
    const events = try poll(&s, &buf);
    try testing.expectEqual(2, events.len);
    try testing.expectEqual(.frame_ready, std.meta.activeTag(events[0].kind));
    const g = events[1].kind.resize;
    try testing.expectEqual(640, g.physical.w);
    try testing.expectEqual(480, g.physical.h);
    try testing.expectEqual(s.f.serial, s.f.acked.?);
    try testing.expect(!s.w.state.activated);

    try testing.expectError(error.FrameSize, s.p().present(frameOf(old, 800, 600)));
    const new = try solid(testing.allocator, 640, 480, 0xff000000);
    defer testing.allocator.free(new);
    try s.p().present(frameOf(new, 640, 480));
    try s.f.drain();
    try testing.expectEqual([2]u32{ 640, 480 }, s.f.shownSize());
    // The free buffer of the old size went.
    try testing.expectEqual(1, s.f.count(protocol.wl_buffer, .destroy));

    // The same size again is no resize.
    try s.f.configure(640, 480, &.{.activated});
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
}

test "fullscreen hides our title bar, its size the whole screen" {
    var s = try open(.{ .decoration = null });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.configure(1920, 1080, &.{ .fullscreen, .activated });
    const events = try poll(&s, &buf);
    try testing.expectEqual(1080, events[0].kind.resize.physical.h);
    try testing.expectEqual(Window.min_height, s.f.min_size[1]);
}

test "a ping is answered, a close is the UI's to decide" {
    var s = try open(.{});
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.event(protocol.xdg_wm_base, s.f.ids.wm_base, .ping, .{ .serial = 77 });
    try s.f.event(protocol.xdg_toplevel, s.f.ids.toplevel, .close, .{});
    const events = try poll(&s, &buf);
    try testing.expectEqual(1, events.len);
    try testing.expectEqual(.close, std.meta.activeTag(events[0].kind));
    try testing.expectEqualSlices(u32, &.{77}, s.f.pongs.items);
    // The window stays until the UI closes it.
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
}

test "a wake from another thread ends a wait" {
    var s = try open(.{});
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    const t = try std.Thread.spawn(.{}, Platform.wake, .{s.p()});
    const batch = try s.p().wait(&buf, 10 * std.time.ns_per_s);
    t.join();
    try testing.expect(batch.woken);
    // A timeout with nothing to give returns empty once it has passed.
    const before = s.p().now();
    const timed = try s.p().wait(&buf, 20 * std.time.ns_per_ms);
    try testing.expectEqual(0, timed.events.len);
    try testing.expect(s.p().now() >= before + 20 * std.time.ns_per_ms);
}

test "titles are sent whole, or cut at a character" {
    var s = try open(.{});
    defer s.deinit();
    try s.p().setTitle("Bayerz — _8310007.ORF");
    try s.f.drain();
    try testing.expectEqualStrings("Bayerz — _8310007.ORF", s.f.title.items);
    try testing.expectError(error.InvalidText, s.p().setTitle("bad \xff"));

    const long = comptime blk: {
        var a: [1200]u8 = undefined;
        for (0..600) |i| a[i * 2 ..][0..2].* = "é".*;
        break :blk a;
    };
    try s.p().setTitle(&long);
    try s.f.drain();
    try testing.expect(s.f.title.items.len <= Window.max_title);
    try testing.expect(std.unicode.utf8ValidateSlice(s.f.title.items));
    try testing.expectEqual(Window.max_title, s.f.title.items.len);
}

test "no clipboard yet, said so" {
    var s = try open(.{});
    defer s.deinit();
    try testing.expectError(error.NoClipboard, s.p().setClipboard("text"));
    try testing.expectError(error.InvalidText, s.p().setClipboard("\xc0"));
    try testing.expectError(error.NoClipboard, s.p().readClipboard(testing.allocator));
}

test "a compositor without what a window needs is named" {
    try testing.expectError(error.NoXdgShell, open(.{ .xdg_shell = false }));
    try testing.expectError(error.NoPixelFormat, open(.{ .argb8888 = false }));
    try testing.expectError(error.NoWlCompositor, open(.{ .compositor_version = 3 }));
    try testing.expectError(error.NoAnswer, openWith(testing.allocator, .{ .silent = true }, .{ .patience = 50 * std.time.ns_per_ms }));
}

test "a configure the protocol forbids ends the window" {
    var s = try open(.{});
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.event(protocol.xdg_toplevel, s.f.ids.toplevel, .configure, .{ .width = -1, .height = 10, .states = &.{} });
    try testing.expectError(error.Disconnected, s.p().wait(&buf, 0));
    try testing.expectEqual(error.BadSize, s.w.last_error.?);
    // Gone for good.
    try testing.expectError(error.Disconnected, s.p().wait(&buf, 0));
    const px = try solid(testing.allocator, 800, 600, 0);
    defer testing.allocator.free(px);
    try testing.expectError(error.Disconnected, s.p().present(frameOf(px, 800, 600)));

    var t = try open(.{});
    defer t.deinit();
    try t.f.event(protocol.xdg_toplevel, t.f.ids.toplevel, .configure, .{ .width = 10, .height = 10, .states = "abc" });
    try testing.expectError(error.Disconnected, t.p().wait(&buf, 0));
    try testing.expectEqual(error.BadStates, t.w.last_error.?);

    var u = try open(.{});
    defer u.deinit();
    try u.f.event(protocol.zxdg_toplevel_decoration_v1, u.f.ids.decoration, .configure, .{ .mode = 7 });
    try testing.expectError(error.Disconnected, u.p().wait(&buf, 0));
    try testing.expectEqual(error.BadDecorationMode, u.w.last_error.?);
}

test "a closed window leaves nothing behind" {
    const before = openDescriptors();
    var s = try open(.{ .decoration = null });
    const px = try solid(testing.allocator, 800, 568, 0);
    defer testing.allocator.free(px);
    try s.p().present(frameOf(px, 800, 568));
    s.w.deinit();
    // Children before parents: the decoration's object, the toplevel, its surfaces.
    try s.f.drain();
    try testing.expectEqual(1, s.f.count(protocol.xdg_toplevel, .destroy));
    try testing.expectEqual(1, s.f.count(protocol.wl_surface, .destroy));
    try testing.expectEqual(1, s.f.count(protocol.wl_buffer, .destroy));
    s.f.deinit();
    testing.allocator.destroy(s.f);
    try testing.expectEqual(before, openDescriptors());
}

fn openDescriptors() usize {
    var n: usize = 0;
    var fd: linux.fd_t = 0;
    while (fd < 1024) : (fd += 1) {
        if (linux.errno(linux.fcntl(fd, linux.F.GETFD, 0)) == .SUCCESS) n += 1;
    }
    return n;
}

/// Opens a window, then hands it `bytes` as the compositor's: it must work on or end cleanly.
fn hostileEvents(gpa: Allocator, bytes: []const u8) !void {
    var s = try openWith(gpa, .{}, .{});
    defer s.deinit();
    try s.f.raw(bytes);
    _ = linux.shutdown(s.f.peer, linux.SHUT.WR);
    var buf: [4]event.Event = undefined;
    var i: usize = 0;
    while (i < 64) : (i += 1) {
        const batch = s.p().wait(&buf, 0) catch return;
        if (batch.events.len == 0) break;
    }
    const g = s.p().windowGeometry();
    const px = try gpa.alloc(u32, @as(usize, g.physical.w) * g.physical.h);
    defer gpa.free(px);
    @memset(px, 0xff000000);
    s.p().present(frameOf(px, g.physical.w, g.physical.h)) catch {};
}

fn eventBytes(comptime I: type, object: u32, comptime tag: std.meta.Tag(I.Event), args: @FieldType(I.Event, @tagName(tag))) []const u8 {
    const Args = @TypeOf(args);
    const size = wire.encodedSize(Args, args) catch unreachable;
    var buf: [size]u8 = undefined;
    var fds: [0]linux.fd_t = .{};
    wire.encode(Args, &buf, object, @backingInt(tag), args, &fds) catch unreachable;
    const out = buf;
    return &out;
}

test "any bytes from the compositor after the window opened are handled safely" {
    // Seeds only: the ids are near those of the toplevel and its objects.
    const corpus = [_][]const u8{
        comptime eventBytes(protocol.xdg_toplevel, 7, .configure, .{ .width = 300, .height = 300, .states = &.{ 4, 0, 0, 0 } }),
        comptime eventBytes(protocol.xdg_surface, 6, .configure, .{ .serial = 9 }),
        comptime eventBytes(protocol.xdg_toplevel, 7, .close, .{}),
        comptime eventBytes(protocol.zxdg_toplevel_decoration_v1, 8, .configure, .{ .mode = 1 }),
    };
    for (corpus) |c| try hostileEvents(testing.allocator, c);
    try core.testing.fuzzParser(hostileEvents, &corpus);
}

test "opening fails cleanly when memory runs out" {
    try core.testing.expectAllocationFailureSafe(struct {
        fn run(gpa: Allocator, _: []const u8) !void {
            var s = try openWith(gpa, .{ .decoration = null }, .{});
            defer s.deinit();
            const px = try gpa.alloc(u32, 800 * 568);
            defer gpa.free(px);
            try s.p().present(frameOf(px, 800, 568));
        }
    }.run, "");
}

// --- The real compositor: a window on the author's screen, so only when asked
// (`BAYERZ_LIVE_WINDOW=1`).

test "a window on the real compositor keeps the platform contract" {
    if (testing.environ.getPosix("BAYERZ_LIVE_WINDOW") == null) return error.SkipZigTest;
    const env: wayland.Env = .{
        .wayland_display = testing.environ.getPosix("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = testing.environ.getPosix("XDG_RUNTIME_DIR"),
    };
    const w = Window.open(testing.allocator, env, .{ .title = "Bayerz — window test" }) catch |err| switch (err) {
        error.NoCompositor => return error.SkipZigTest,
        else => return err,
    };
    defer w.deinit();
    var report: conformance.Report = .{};
    conformance.check(testing.allocator, w.platform(), &report) catch |err| {
        std.log.err("conformance: {s} ({?})", .{ report.what, w.last_error });
        return err;
    };
    try testing.expect(!report.clipboard);
}
