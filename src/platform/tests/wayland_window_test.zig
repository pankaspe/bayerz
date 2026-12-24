const std = @import("std");
const corners = @import("bz_kernels").window;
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
const dmabuf = @import("../wayland/dmabuf.zig");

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
    /// The seat's capabilities; null: no seat at all.
    seat: ?u32 = 3,
    seat_version: u32 = 9,
    /// The data device manager, cursor shapes and pointer gestures.
    extras: bool = true,
    /// What another program has on the clipboard, written when the window asks.
    paste: []const u8 = "",
    /// The screens' scales, each a `wl_output` (registry names from 20).
    outputs: []const i32 = &.{1},
    output_version: u32 = 4,
    /// The scale fractional-scale-v1 asks for as the window opens, in 120ths; null: not spoken.
    fractional: ?u32 = null,
    /// wp_viewporter, which a fraction needs.
    viewporter: bool = true,
    /// linux-dmabuf; null: none.
    dmabuf: ?FakeDmabuf = null,
};

/// What the fake says of dma-buf: one tranche, on `device`, of the table's entries `formats`.
const FakeDmabuf = struct {
    version: u32 = 4,
    device: u64 = fake_device,
    /// (format, modifier) pairs.
    table: []const [2]u64 = &.{ .{ dmabuf.argb8888 + 1, 0 }, .{ dmabuf.argb8888, 0x0100_0000_0000_0001 }, .{ dmabuf.argb8888, 0 } },
    formats: []const u16 = &.{ 0, 1, 2 },
    /// Answers `failed` to every buffer.
    refuse: bool = false,
};

const fake_device: u64 = 0xe280;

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
    window_geometry: [4]i32 = .{ 0, 0, 0, 0 },
    mode_asked: ?u32 = null,
    pongs: std.ArrayList(u32) = .empty,
    ids: struct {
        registry: u32 = 0,
        xdg_surface: u32 = 0,
        toplevel: u32 = 0,
        decoration: u32 = 0,
        wm_base: u32 = 0,
        surface: u32 = 0,
        seat: u32 = 0,
        pointer: u32 = 0,
        keyboard: u32 = 0,
        shape_device: u32 = 0,
        pinch: u32 = 0,
        hold: u32 = 0,
        data_device: u32 = 0,
        source: u32 = 0,
        fractional: u32 = 0,
    } = .{},
    shape: ?u32 = null,
    shape_serial: u32 = 0,
    hidden: usize = 0,
    move_serial: ?u32 = null,
    resize_edges: ?u32 = null,
    menu_at: ?[2]i32 = null,
    selection: ?struct { source: ?u32, serial: u32 } = null,
    mimes: usize = 0,
    answered: bool = false,
    outputs: [4]u32 = @splat(0),
    buffer_scale: i32 = 1,
    destination: ?[2]i32 = null,
    feedback: u32 = 0,
    /// The plane of the params being made: its descriptor and layout.
    plane: ?struct { fd: linux.fd_t, offset: u32, stride: u32 } = null,
    next_server_id: u32 = wire.server_id_start,
    /// Answers to dma-buf buffers given, created or failed.
    imports: usize = 0,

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
        if (f.plane) |pl| _ = linux.close(pl.fd);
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
                        // Only the client's ids are given back.
                        if (object < wire.server_id_start) try f.event(protocol.wl_display, 1, .delete_id, .{ .id = object });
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
                    if (f.b.seat != null) try f.event(protocol.wl_registry, reg, .global, .{ .name = 5, .interface = "wl_seat", .version = f.b.seat_version });
                    if (f.b.extras) {
                        try f.event(protocol.wl_registry, reg, .global, .{ .name = 6, .interface = "wl_data_device_manager", .version = 3 });
                        try f.event(protocol.wl_registry, reg, .global, .{ .name = 7, .interface = "wp_cursor_shape_manager_v1", .version = 2 });
                        try f.event(protocol.wl_registry, reg, .global, .{ .name = 8, .interface = "zwp_pointer_gestures_v1", .version = 3 });
                    }
                    for (f.b.outputs, 0..) |_, i| try f.event(protocol.wl_registry, reg, .global, .{ .name = @intCast(20 + i), .interface = "wl_output", .version = f.b.output_version });
                    if (f.b.fractional != null) {
                        try f.event(protocol.wl_registry, reg, .global, .{ .name = 10, .interface = "wp_fractional_scale_manager_v1", .version = 1 });
                        if (f.b.viewporter) try f.event(protocol.wl_registry, reg, .global, .{ .name = 11, .interface = "wp_viewporter", .version = 1 });
                    }
                    if (f.b.dmabuf) |d| try f.event(protocol.wl_registry, reg, .global, .{ .name = 9, .interface = "zwp_linux_dmabuf_v1", .version = d.version });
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
                if (std.mem.eql(u8, id.interface, "wl_output")) {
                    const i = r.bind.name - 20;
                    f.outputs[i] = id.id;
                    if (id.version >= 2) {
                        try f.event(protocol.wl_output, id.id, .scale, .{ .factor = f.b.outputs[i] });
                        try f.event(protocol.wl_output, id.id, .done, .{});
                    }
                }
                if (std.mem.eql(u8, id.interface, "wl_seat")) {
                    f.ids.seat = id.id;
                    try f.event(protocol.wl_seat, id.id, .capabilities, .{ .capabilities = f.b.seat.? });
                    try f.event(protocol.wl_seat, id.id, .name, .{ .name = "seat0" });
                }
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
                .set_buffer_scale => |a| f.buffer_scale = a.scale,
                .frame => |a| f.frame = a.callback.id.raw(),
                .commit => {
                    if (!f.configured) {
                        f.configured = true;
                        if (!f.b.silent) try f.configure(f.b.width, f.b.height, &.{.activated});
                    } else f.shown = f.attached;
                },
                else => {},
            },
            .wp_fractional_scale_manager_v1 => |r| switch (r) {
                .get_fractional_scale => |a| {
                    f.ids.fractional = a.id.id.raw();
                    try f.event(protocol.wp_fractional_scale_v1, f.ids.fractional, .preferred_scale, .{ .scale = f.b.fractional.? });
                },
                else => {},
            },
            .wp_viewport => |r| switch (r) {
                .set_destination => |a| f.destination = .{ a.width, a.height },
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
                .set_window_geometry => |a| f.window_geometry = .{ a.x, a.y, a.width, a.height },
                else => {},
            },
            .wl_compositor => |r| switch (r) {
                .create_surface => |a| f.ids.surface = a.id.id.raw(),
                else => {},
            },
            .wl_seat => |r| switch (r) {
                .get_pointer => |a| f.ids.pointer = a.id.id.raw(),
                .get_keyboard => |a| f.ids.keyboard = a.id.id.raw(),
                else => {},
            },
            .wl_pointer => |r| switch (r) {
                .set_cursor => |a| if (a.surface == null) {
                    f.hidden += 1;
                },
                else => {},
            },
            .wp_cursor_shape_manager_v1 => |r| switch (r) {
                .get_pointer => |a| f.ids.shape_device = a.id.id.raw(),
                else => {},
            },
            .wp_cursor_shape_device_v1 => |r| switch (r) {
                .set_shape => |a| {
                    f.shape = a.shape;
                    f.shape_serial = a.serial;
                },
                else => {},
            },
            .zwp_pointer_gestures_v1 => |r| switch (r) {
                .get_pinch_gesture => |a| f.ids.pinch = a.id.id.raw(),
                .get_hold_gesture => |a| f.ids.hold = a.id.id.raw(),
                else => {},
            },
            .wl_data_device_manager => |r| switch (r) {
                .get_data_device => |a| f.ids.data_device = a.id.id.raw(),
                .create_data_source => |a| f.ids.source = a.id.id.raw(),
            },
            .wl_data_source => |r| switch (r) {
                .offer => f.mimes += 1,
                else => {},
            },
            .wl_data_device => |r| switch (r) {
                .set_selection => |a| f.selection = .{ .source = if (a.source) |x| x.raw() else null, .serial = a.serial },
                else => {},
            },
            .wl_data_offer => |r| switch (r) {
                .receive => |a| {
                    _ = linux.write(a.fd.raw, f.b.paste.ptr, f.b.paste.len);
                    _ = linux.close(a.fd.raw);
                    f.answered = true;
                },
                else => {},
            },
            .xdg_toplevel => |r| switch (r) {
                .move => |a| f.move_serial = a.serial,
                .resize => |a| f.resize_edges = a.edges,
                .show_window_menu => |a| f.menu_at = .{ a.x, a.y },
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
            .zwp_linux_dmabuf_v1 => |r| switch (r) {
                .get_default_feedback => |a| {
                    f.feedback = a.id.id.raw();
                    try f.sendFeedback(f.b.dmabuf.?);
                },
                else => {},
            },
            .zwp_linux_buffer_params_v1 => |r| switch (r) {
                .add => |a| {
                    if (f.plane) |pl| _ = linux.close(pl.fd);
                    f.plane = .{ .fd = a.fd.raw, .offset = a.offset, .stride = a.stride };
                },
                .create => |a| {
                    f.imports += 1;
                    if (f.b.dmabuf.?.refuse) return f.event(protocol.zwp_linux_buffer_params_v1, object, .failed, .{});
                    const pl = f.plane.?;
                    f.plane = null;
                    defer _ = linux.close(pl.fd);
                    const size: usize = pl.offset + pl.stride * @as(usize, @intCast(a.height));
                    const addr = linux.mmap(null, size, .{ .READ = true }, .{ .TYPE = .SHARED }, pl.fd, 0);
                    if (linux.errno(addr) != .SUCCESS) return error.MapFailed;
                    const m = @as([*]align(std.heap.page_size_min) u8, @ptrFromInt(addr))[0..size];
                    try f.maps.append(f.gpa, m);
                    const id = f.next_server_id;
                    f.next_server_id += 1;
                    try f.kinds.put(f.gpa, id, .wl_buffer);
                    try f.buffers.put(f.gpa, id, .{ .bytes = m[pl.offset..], .width = @intCast(a.width), .height = @intCast(a.height), .stride = pl.stride });
                    try f.event(protocol.zwp_linux_buffer_params_v1, object, .created, .{ .buffer = .{ .id = @fromBackingInt(id) } });
                },
                else => {},
            },
            else => {},
        }
    }

    /// The table in a memfd, then one tranche and done.
    fn sendFeedback(f: *Fake, d: FakeDmabuf) !void {
        const rc = linux.memfd_create("table", linux.MFD.CLOEXEC);
        if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
        const fd: linux.fd_t = @intCast(rc);
        defer _ = linux.close(fd);
        for (d.table) |entry| {
            var e: [16]u8 = @splat(0);
            std.mem.writeInt(u32, e[0..4], @intCast(entry[0]), native);
            std.mem.writeInt(u64, e[8..16], entry[1], native);
            _ = linux.write(fd, &e, 16);
        }
        try f.eventFd(protocol.zwp_linux_dmabuf_feedback_v1, f.feedback, .format_table, .{ .fd = .{ .raw = fd }, .size = @intCast(d.table.len * 16) });
        const dev = std.mem.toBytes(d.device);
        try f.event(protocol.zwp_linux_dmabuf_feedback_v1, f.feedback, .main_device, .{ .device = &dev });
        try f.event(protocol.zwp_linux_dmabuf_feedback_v1, f.feedback, .tranche_target_device, .{ .device = &dev });
        try f.event(protocol.zwp_linux_dmabuf_feedback_v1, f.feedback, .tranche_flags, .{ .flags = 0 });
        try f.event(protocol.zwp_linux_dmabuf_feedback_v1, f.feedback, .tranche_formats, .{ .indices = std.mem.sliceAsBytes(d.formats) });
        try f.event(protocol.zwp_linux_dmabuf_feedback_v1, f.feedback, .tranche_done, .{});
        try f.event(protocol.zwp_linux_dmabuf_feedback_v1, f.feedback, .done, .{});
    }

    /// Answers the window until it has given `n` dma-buf buffers in all (from another thread).
    fn serveImports(f: *Fake, n: usize) void {
        while (f.imports < n) {
            var pfd = [1]linux.pollfd{.{ .fd = f.peer, .events = linux.POLL.IN, .revents = 0 }};
            var ts: linux.timespec = .{ .sec = 5, .nsec = 0 };
            if (linux.ppoll(&pfd, 1, &ts, null) == 0) return;
            const more = f.receive(0) catch return;
            if (!more) return;
            f.process() catch return;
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

    /// An event that carries a descriptor (sent as a copy; `fd` stays the caller's).
    fn eventFd(f: *Fake, comptime I: type, object: u32, comptime tag: std.meta.Tag(I.Event), args: @FieldType(I.Event, @tagName(tag))) !void {
        const Args = @TypeOf(args);
        var buf: [wire.max_message]u8 = undefined;
        const size = try wire.encodedSize(Args, args);
        var fds: [wire.fdCount(Args)]linux.fd_t = undefined;
        try wire.encode(Args, buf[0..size], object, @backingInt(tag), args, &fds);
        var control: [64]u8 align(@alignOf(linux.cmsghdr)) = @splat(0);
        const h: *linux.cmsghdr = @ptrCast(&control);
        const header = std.mem.alignForward(usize, @sizeOf(linux.cmsghdr), @sizeOf(usize));
        h.* = .{ .len = header + fds.len * @sizeOf(linux.fd_t), .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
        @memcpy(@as([*]linux.fd_t, @ptrCast(@alignCast(control[header..].ptr)))[0..fds.len], &fds);
        const iov = [1]std.posix.iovec_const{.{ .base = &buf, .len = size }};
        const msg: linux.msghdr_const = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = &control, .controllen = std.mem.alignForward(usize, h.len, @sizeOf(usize)), .flags = 0 };
        if (linux.errno(linux.sendmsg(f.peer, &msg, linux.MSG.NOSIGNAL)) != .SUCCESS) return error.SendFailed;
    }

    /// Answers the window until it has asked for the clipboard's text (from another thread).
    fn serveReceive(f: *Fake) void {
        while (!f.answered) {
            var pfd = [1]linux.pollfd{.{ .fd = f.peer, .events = linux.POLL.IN, .revents = 0 }};
            var ts: linux.timespec = .{ .sec = 5, .nsec = 0 };
            if (linux.ppoll(&pfd, 1, &ts, null) == 0) return;
            const more = f.receive(0) catch return;
            if (!more) return;
            f.process() catch return;
        }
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

    /// The surface goes onto, or off, output `i`.
    fn onOutput(f: *Fake, i: usize, entered: bool) !void {
        const o: wire.Id(protocol.wl_output) = @fromBackingInt(f.outputs[i]);
        if (entered) {
            try f.event(protocol.wl_surface, f.ids.surface, .enter, .{ .output = o });
        } else try f.event(protocol.wl_surface, f.ids.surface, .leave, .{ .output = o });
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

test "a window opens asking to draw its own bar; a compositor that insists decorates it" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    const g = s.p().windowGeometry();
    try testing.expectEqual(800, g.physical.w);
    try testing.expectEqual(600, g.physical.h);
    try testing.expectEqual(Window.Decorations.server, s.w.decorations);
    try testing.expectEqual(@backingInt(Mode.client_side), s.f.mode_asked.?);
    // The UI's bar then shows no window buttons.
    try testing.expect(s.p().windowState().system_bar);
    try testing.expectEqualStrings("Bayerz", s.f.title.items);
    try testing.expectEqualStrings("bayerz", s.f.app_id.items);
    try testing.expectEqual([2]i32{ Window.min_width, Window.min_height }, s.f.min_size);
    try testing.expectEqual(s.f.serial, s.f.acked.?);
    try testing.expect(s.w.state.activated);
    // The surface is never shown before a frame.
    try testing.expectEqual(null, s.f.shown);
}

test "without the compositor's decorations the content is the whole window, a shadow around it, its corners rounded" {
    var s = try open(.{ .decoration = null });
    defer s.deinit();
    try testing.expectEqual(Window.Decorations.client, s.w.decorations);
    try testing.expect(!s.p().windowState().system_bar);
    const g = s.p().windowGeometry();
    try testing.expectEqual(800, g.physical.w);
    try testing.expectEqual(600, g.physical.h);
    try testing.expectEqual([2]i32{ Window.min_width, Window.min_height }, s.f.min_size);

    const colour = 0xff336699;
    const px = try solid(testing.allocator, g.physical.w, g.physical.h, colour);
    defer testing.allocator.free(px);
    try s.p().present(frameOf(px, g.physical.w, g.physical.h));
    try s.f.drain();
    // A margin around, to resize from; the window's geometry leaves it out.
    const m = Window.resize_margin;
    try testing.expectEqual([2]u32{ 800 + 2 * m, 600 + 2 * m }, s.f.shownSize());
    try testing.expectEqual([4]i32{ m, m, 800, 600 }, s.f.window_geometry);
    // The shadow: black, darkest next to the content, gone at the margin's edge.
    const l = s.w.layout();
    const near = s.f.shownPixel(m - 1, 300);
    try testing.expectEqual(l.shadowAt(m - 1, 300), near);
    try testing.expectEqual(0, near & 0xffffff);
    try testing.expect(near >> 24 > 0x18);
    try testing.expect(s.f.shownPixel(m - 4, 300) >> 24 < near >> 24);
    try testing.expectEqual(0, s.f.shownPixel(0, 300));
    try testing.expectEqual(near, s.f.shownPixel(800 + m, 300));
    try testing.expectEqual(s.f.shownPixel(400, m - 1), s.f.shownPixel(400, 600 + m));
    // The frame as given, but its corners: their tips show the shadow, their arcs mix.
    try testing.expectEqual(colour, s.f.shownPixel(m + 10, m + 10));
    try testing.expectEqual(colour, s.f.shownPixel(m + Window.corner_radius, m));
    try testing.expectEqual(colour, s.f.shownPixel(m + 799, m + 300));
    const tip = s.f.shownPixel(m, m);
    try testing.expectEqual(corners.mix(colour, l.shadowAt(m, m), corners.coverage(0, 0, Window.corner_radius)), tip);
    try testing.expect(tip >> 24 < 0xff);
    try testing.expectEqual(tip, s.f.shownPixel(m + 799, m));
    try testing.expectEqual(tip, s.f.shownPixel(m, m + 599));
    try testing.expectEqual(tip, s.f.shownPixel(m + 799, m + 599));

    // Maximised: no margin, square corners, the state told.
    try s.f.frameDone();
    try s.f.configure(1920, 1080, &.{ .maximized, .activated });
    var buf: [8]event.Event = undefined;
    const events = try poll(&s, &buf);
    try testing.expectEqual(3, events.len);
    try testing.expect(events[2].kind.window_state.maximized);
    try testing.expect(s.p().windowState().maximized);
    const big = try solid(testing.allocator, 1920, 1080, colour);
    defer testing.allocator.free(big);
    try s.f.release(s.f.shown.?);
    _ = try poll(&s, &buf);
    try s.p().present(frameOf(big, 1920, 1080));
    try s.f.drain();
    try testing.expectEqual([2]u32{ 1920, 1080 }, s.f.shownSize());
    try testing.expectEqual(colour, s.f.shownPixel(0, 0));
}

test "the compositor may let the window draw its bar, or draw its own when asked to" {
    {
        var s = try open(.{ .decoration = .client_side });
        defer s.deinit();
        try testing.expectEqual(@backingInt(Mode.client_side), s.f.mode_asked.?);
        try testing.expectEqual(Window.Decorations.client, s.w.decorations);
        try testing.expectEqual(600, s.p().windowGeometry().physical.h);
    }
    {
        var s = try openWith(testing.allocator, .{ .decoration = .server_side }, .{ .system_bar = true });
        defer s.deinit();
        try testing.expectEqual(@backingInt(Mode.server_side), s.f.mode_asked.?);
        try testing.expect(s.p().windowState().system_bar);
    }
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
    try testing.expectEqual(3, events.len);
    try testing.expectEqual(.frame_ready, std.meta.activeTag(events[0].kind));
    const g = events[1].kind.resize;
    try testing.expectEqual(640, g.physical.w);
    try testing.expectEqual(480, g.physical.h);
    try testing.expectEqual(s.f.serial, s.f.acked.?);
    try testing.expect(!s.w.state.activated);
    // Inactive now: the state follows the size.
    try testing.expect(!events[2].kind.window_state.activated);

    try testing.expectError(error.FrameSize, s.p().present(frameOf(old, 800, 600)));
    const new = try solid(testing.allocator, 640, 480, 0xff000000);
    defer testing.allocator.free(new);
    try s.p().present(frameOf(new, 640, 480));
    try s.f.drain();
    try testing.expectEqual([2]u32{ 640, 480 }, s.f.shownSize());
    // The free buffer of the old size went.
    try testing.expectEqual(1, s.f.count(protocol.wl_buffer, .destroy));

    // The same size again is no resize (activated again: only the state).
    try s.f.configure(640, 480, &.{.activated});
    const again = try poll(&s, &buf);
    try testing.expectEqual(1, again.len);
    try testing.expect(again[0].kind.window_state.activated);
    try s.f.configure(640, 480, &.{.activated});
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
}

test "fullscreen: the whole screen, no margin, the state told" {
    var s = try open(.{ .decoration = null });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.configure(1920, 1080, &.{ .fullscreen, .activated });
    const events = try poll(&s, &buf);
    try testing.expectEqual(1080, events[0].kind.resize.physical.h);
    try testing.expect(events[1].kind.window_state.fullscreen);
    try testing.expectEqual(0, s.w.layout().x);
    try testing.expectEqual(Window.min_height, s.f.min_size[1]);
}

test "the window takes the largest scale of the outputs it is on" {
    var s = try open(.{ .outputs = &.{ 1, 2 } });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try testing.expectEqual(120, s.p().windowGeometry().scale.per120);

    // Onto the second screen: twice the pixels, the same logical size.
    try s.f.onOutput(1, true);
    var events = try poll(&s, &buf);
    try testing.expectEqual(1, events.len);
    const g = events[0].kind.scale;
    try testing.expectEqual(240, g.scale.per120);
    try testing.expectEqual(1600, g.physical.w);
    try testing.expectEqual(1200, g.physical.h);
    try testing.expectEqual(800, g.logical().w);

    const old = try solid(testing.allocator, 800, 600, 0xff000000);
    defer testing.allocator.free(old);
    try testing.expectError(error.FrameSize, s.p().present(frameOf(old, 800, 600)));
    const px = try solid(testing.allocator, 1600, 1200, 0xff000000);
    defer testing.allocator.free(px);
    try s.p().present(frameOf(px, 1600, 1200));
    try s.f.drain();
    try testing.expectEqual([2]u32{ 1600, 1200 }, s.f.shownSize());
    try testing.expectEqual(2, s.f.buffer_scale);

    // Across both: still the larger. Off the second: back to one.
    try s.f.onOutput(0, true);
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
    try s.f.onOutput(1, false);
    events = try poll(&s, &buf);
    try testing.expectEqual(120, events[0].kind.scale.scale.per120);
    try testing.expectEqual(800, events[0].kind.scale.physical.w);
    // Off every screen: the scale it had stays.
    try s.f.onOutput(0, false);
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
    // The buffer scale is told only when it changes.
    try s.f.frameDone();
    _ = try poll(&s, &buf);
    try s.p().present(frameOf(old, 800, 600));
    try s.f.drain();
    try testing.expectEqual(1, s.f.buffer_scale);
    try testing.expectEqual(2, s.f.count(protocol.wl_surface, .set_buffer_scale));
}

test "an output's new scale counts from its done; an unplugged one not at all" {
    var s = try open(.{ .outputs = &.{ 1, 1 } });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.onOutput(0, true);
    try s.f.onOutput(1, true);
    try s.f.event(protocol.wl_output, s.f.outputs[1], .scale, .{ .factor = 3 });
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
    try s.f.event(protocol.wl_output, s.f.outputs[1], .done, .{});
    try testing.expectEqual(360, (try poll(&s, &buf))[0].kind.scale.scale.per120);
    // Nonsense scales are ignored; one past eight is eight.
    try s.f.event(protocol.wl_output, s.f.outputs[1], .scale, .{ .factor = -2 });
    try s.f.event(protocol.wl_output, s.f.outputs[1], .done, .{});
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
    try s.f.event(protocol.wl_output, s.f.outputs[1], .scale, .{ .factor = 1000 });
    try s.f.event(protocol.wl_output, s.f.outputs[1], .done, .{});
    try testing.expectEqual(960, (try poll(&s, &buf))[0].kind.scale.scale.per120);

    // Unplugged, with its last events still on their way: they are dropped.
    try s.f.event(protocol.wl_registry, s.f.ids.registry, .global_remove, .{ .name = 21 });
    try s.f.event(protocol.wl_output, s.f.outputs[1], .scale, .{ .factor = 4 });
    try s.f.event(protocol.wl_output, s.f.outputs[1], .done, .{});
    const events = try poll(&s, &buf);
    try testing.expectEqual(1, events.len);
    try testing.expectEqual(120, events[0].kind.scale.scale.per120);
    try testing.expectEqual(1, s.f.count(protocol.wl_output, .release));
}

test "the compositor's preferred buffer scale decides alone" {
    var s = try open(.{ .compositor_version = 6, .outputs = &.{2} });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.onOutput(0, true);
    try testing.expectEqual(240, (try poll(&s, &buf))[0].kind.scale.scale.per120);
    try s.f.event(protocol.wl_surface, s.f.ids.surface, .preferred_buffer_scale, .{ .factor = 1 });
    try testing.expectEqual(120, (try poll(&s, &buf))[0].kind.scale.scale.per120);
    try s.f.onOutput(0, false);
    try s.f.onOutput(0, true);
    try s.f.event(protocol.wl_surface, s.f.ids.surface, .preferred_buffer_scale, .{ .factor = 0 });
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
}

test "a scale that would pass the largest buffer clamps the content" {
    var s = try open(.{ .outputs = &.{8} });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.onOutput(0, true);
    _ = try poll(&s, &buf);
    try s.f.configure(4000, 3000, &.{});
    const g = (try poll(&s, &buf))[0].kind.resize;
    try testing.expectEqual(16_384, g.physical.w);
    try testing.expectEqual(16_384, g.physical.h);
}

test "at scale two the margin and the corners are twice the pixels, the pointer stays logical" {
    var s = try open(.{ .decoration = null, .outputs = &.{2} });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.onOutput(0, true);
    const g = (try poll(&s, &buf))[0].kind.scale;
    try testing.expectEqual(1600, g.physical.w);
    try testing.expectEqual(1200, g.physical.h);

    const px = try solid(testing.allocator, g.physical.w, g.physical.h, 0xff336699);
    defer testing.allocator.free(px);
    try s.p().present(frameOf(px, g.physical.w, g.physical.h));
    try s.f.drain();
    const m = Window.resize_margin;
    try testing.expectEqual([2]u32{ 2 * (800 + 2 * m), 2 * (600 + 2 * m) }, s.f.shownSize());
    try testing.expectEqual([4]i32{ m, m, 800, 600 }, s.f.window_geometry);
    const l = s.w.layout();
    try testing.expectEqual(2 * Window.corner_radius, l.radius);
    try testing.expectEqual(l.shadowAt(2 * m - 1, 600), s.f.shownPixel(2 * m - 1, 600));
    try testing.expectEqual(0xff336699, s.f.shownPixel(2 * m + 20, 2 * m));
    try testing.expectEqual(0xff336699, s.f.shownPixel(2 * m + 2 * Window.corner_radius, 2 * m));
    try testing.expect(s.f.shownPixel(2 * m + 1, 2 * m + 1) != 0xff336699);
    try testing.expectEqual(0xff336699, s.f.shownPixel(2 * (m + 800) - 20, 2 * (m + 600) - 1));

    // The pointer speaks logical pixels; the UI's bar too.
    const mf: f64 = m;
    var chrome: Platform.Chrome = .{ .bar = .{ .w = 800, .h = 36 } };
    chrome.addHole(.{ .x = 700, .w = 100, .h = 36 });
    s.p().setChrome(&chrome);
    try enter(&s, mf + 100, mf + 40);
    const e = (try poll(&s, &buf))[0].kind.pointer_enter;
    try testing.expectEqual(100, e.pos.x);
    try testing.expectEqual(40, e.pos.y);
    try motion(&s, mf + 100, mf + 10);
    _ = try poll(&s, &buf);
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(1, s.f.count(protocol.xdg_toplevel, .move));
    try button(&s, btn_left, false);
}

test "a fraction of a scale: the buffer holds the surface to the pixel, shown through the viewport" {
    // 125 %, a third over one, under one; sizes that do not divide.
    for ([_]u32{ 150, 160, 180, 132, 90 }) |per120| for ([_][2]i32{ .{ 800, 600 }, .{ 803, 607 } }) |size| {
        var s = try open(.{ .decoration = null, .compositor_version = 6, .outputs = &.{2}, .fractional = per120, .width = size[0], .height = size[1] });
        defer s.deinit();
        const scale: @import("../geometry.zig").Scale = .{ .per120 = per120 };
        const g = s.p().windowGeometry();
        try testing.expectEqual(per120, g.scale.per120);
        try testing.expectEqual(scale.toPhysical(@intCast(size[0])), g.physical.w);

        // The integer scales, a compositor says them too, do not count.
        var buf: [8]event.Event = undefined;
        try s.f.onOutput(0, true);
        try s.f.event(protocol.wl_surface, s.f.ids.surface, .preferred_buffer_scale, .{ .factor = 2 });
        try testing.expectEqual(0, (try poll(&s, &buf)).len);

        const px = try solid(testing.allocator, g.physical.w, g.physical.h, 0xff336699);
        defer testing.allocator.free(px);
        try s.p().present(frameOf(px, g.physical.w, g.physical.h));
        try s.f.drain();
        const m = Window.resize_margin;
        const w: u32 = @intCast(size[0] + 2 * m);
        const h: u32 = @intCast(size[1] + 2 * m);
        try testing.expectEqual([2]i32{ @intCast(w), @intCast(h) }, s.f.destination.?);
        const shown = s.f.shownSize();
        try testing.expectEqual(scale.toPhysical(w), shown[0]);
        try testing.expectEqual(scale.toPhysical(h), shown[1]);
        try testing.expectEqual([4]i32{ m, m, size[0], size[1] }, s.f.window_geometry);
        try testing.expectEqual(1, s.f.buffer_scale);
        // The content whole, the shadow past its last pixel.
        const l = s.w.layout();
        try testing.expectEqual(0xff336699, s.f.shownPixel(l.x, l.y + 100));
        try testing.expectEqual(0xff336699, s.f.shownPixel(l.x + g.physical.w - 1, l.y + 100));
        try testing.expectEqual(l.shadowAt(l.x + g.physical.w, l.y + 100), s.f.shownPixel(l.x + g.physical.w, l.y + 100));
    };
}

test "a fraction that changes is a new scale; the viewport is told only of a new size" {
    var s = try open(.{ .decoration = null, .fractional = 150 });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    for ([_]u32{ 150, 180 }) |per120| {
        const g = s.p().windowGeometry();
        try testing.expectEqual(per120, g.scale.per120);
        const px = try solid(testing.allocator, g.physical.w, g.physical.h, 0xff000000);
        defer testing.allocator.free(px);
        try s.p().present(frameOf(px, g.physical.w, g.physical.h));
        try s.f.drain();
        try s.f.frameDone();
        _ = try poll(&s, &buf);
        try s.f.event(protocol.wp_fractional_scale_v1, s.f.ids.fractional, .preferred_scale, .{ .scale = 180 });
        _ = try poll(&s, &buf);
    }
    try testing.expectEqual(1, s.f.count(protocol.wp_viewport, .set_destination));
    // None is no scale; one past eight is eight.
    try s.f.event(protocol.wp_fractional_scale_v1, s.f.ids.fractional, .preferred_scale, .{ .scale = 0 });
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
    try s.f.event(protocol.wp_fractional_scale_v1, s.f.ids.fractional, .preferred_scale, .{ .scale = std.math.maxInt(u32) });
    try testing.expectEqual(960, (try poll(&s, &buf))[0].kind.scale.scale.per120);
}

test "a fraction without a viewport to show it through is not asked for" {
    var s = try open(.{ .fractional = 150, .viewporter = false });
    defer s.deinit();
    try s.f.drain();
    try testing.expectEqual(120, s.p().windowGeometry().scale.per120);
    try testing.expectEqual(0, s.f.count(protocol.wp_fractional_scale_manager_v1, .get_fractional_scale));
}

test "outputs of the first version have no scale: one" {
    var s = try open(.{ .output_version = 1 });
    defer s.deinit();
    var buf: [8]event.Event = undefined;
    try s.f.onOutput(0, true);
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
    try testing.expectEqual(120, s.p().windowGeometry().scale.per120);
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

test "no clipboard without a data device, nor before an input event" {
    var s = try open(.{ .extras = false });
    defer s.deinit();
    try testing.expectError(error.NoClipboard, s.p().setClipboard("text"));
    try testing.expectError(error.InvalidText, s.p().setClipboard("\xc0"));
    try testing.expectError(error.NoClipboard, s.p().readClipboard(testing.allocator));

    var t = try open(.{});
    defer t.deinit();
    try testing.expectError(error.NoClipboard, t.p().setClipboard("text"));
    // Nothing copied anywhere: empty.
    try testing.expectEqual(null, try t.p().readClipboard(testing.allocator));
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
    const px = try solid(testing.allocator, 800, 600, 0);
    defer testing.allocator.free(px);
    try s.p().present(frameOf(px, 800, 600));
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

// --- Input: the seat's pointer, keyboard and clipboard.

const Fixed = wire.Fixed;

fn fx(v: f64) Fixed {
    return Fixed.fromFloat(v);
}

fn surfaceId(s: *const Setup) wire.Id(protocol.wl_surface) {
    return @fromBackingInt(s.f.ids.surface);
}

fn enter(s: *Setup, x: f64, y: f64) !void {
    s.f.serial += 1;
    try s.f.event(protocol.wl_pointer, s.f.ids.pointer, .enter, .{ .serial = s.f.serial, .surface = surfaceId(s), .x = fx(x), .y = fx(y) });
    try s.f.event(protocol.wl_pointer, s.f.ids.pointer, .frame, .{});
}

fn motion(s: *Setup, x: f64, y: f64) !void {
    try s.f.event(protocol.wl_pointer, s.f.ids.pointer, .motion, .{ .time = 0, .x = fx(x), .y = fx(y) });
    try s.f.event(protocol.wl_pointer, s.f.ids.pointer, .frame, .{});
}

fn button(s: *Setup, code: u32, pressed: bool) !void {
    s.f.serial += 1;
    try s.f.event(protocol.wl_pointer, s.f.ids.pointer, .button, .{ .serial = s.f.serial, .time = 0, .button = code, .state = @intFromBool(pressed) });
    try s.f.event(protocol.wl_pointer, s.f.ids.pointer, .frame, .{});
}

const btn_left = 0x110;
const btn_right = 0x111;

test "the seat's pointer, keyboard and their companions are made" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    try testing.expect(s.f.ids.pointer != 0 and s.f.ids.keyboard != 0);
    try testing.expect(s.f.ids.shape_device != 0 and s.f.ids.pinch != 0 and s.f.ids.data_device != 0);

    // The keyboard goes away, then the pointer: released, the UI told it left.
    var buf: [8]event.Event = undefined;
    try enter(&s, 10, 10);
    _ = try poll(&s, &buf);
    try s.f.event(protocol.wl_seat, s.f.ids.seat, .capabilities, .{ .capabilities = 0 });
    const events = try poll(&s, &buf);
    try testing.expectEqual(.pointer_leave, std.meta.activeTag(events[0].kind));
    try testing.expectEqual(1, s.f.count(protocol.wl_pointer, .release));
    try testing.expectEqual(1, s.f.count(protocol.wl_keyboard, .release));
    try testing.expectEqual(1, s.f.count(protocol.wp_cursor_shape_device_v1, .destroy));
    // And comes back.
    try s.f.event(protocol.wl_seat, s.f.ids.seat, .capabilities, .{ .capabilities = 1 });
    _ = try poll(&s, &buf);
    try testing.expectEqual(2, s.f.count(protocol.wl_seat, .get_pointer));

    // A window without a seat still opens.
    var t = try open(.{ .seat = null, .extras = false });
    defer t.deinit();
}

test "a pointer and keyboard an old seat cannot release are not heard once gone" {
    var s = try open(.{ .seat_version = 2 });
    defer s.deinit();
    try s.f.drain();
    var buf: [8]event.Event = undefined;
    const ptr = s.f.ids.pointer;
    const kbd = s.f.ids.keyboard;
    try s.f.event(protocol.wl_seat, s.f.ids.seat, .capabilities, .{ .capabilities = 0 });
    _ = try poll(&s, &buf);
    try testing.expectEqual(0, s.f.count(protocol.wl_pointer, .release));
    try s.f.event(protocol.wl_pointer, ptr, .axis, .{ .time = 0, .axis = 0, .value = fx(7.5) });
    try s.f.event(protocol.wl_pointer, ptr, .frame, .{});
    try s.f.event(protocol.wl_keyboard, kbd, .key, .{ .serial = 1, .time = 0, .key = 30, .state = 1 });
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
}

test "the pointer over the content: enter, motion, buttons, leave, and the UI's cursor" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    var buf: [8]event.Event = undefined;
    try enter(&s, 10.5, 20);
    var events = try poll(&s, &buf);
    try testing.expectEqual(1, events.len);
    try testing.expectEqual(10.5, events[0].kind.pointer_enter.pos.x);
    try testing.expectEqual(20, events[0].kind.pointer_enter.pos.y);
    // The cursor is set against the enter's serial.
    try testing.expectEqual(@backingInt(protocol.wp_cursor_shape_device_v1.Shape.default), s.f.shape.?);
    try testing.expectEqual(s.f.serial, s.f.shape_serial);

    try motion(&s, 30, 40);
    try button(&s, btn_left, true);
    try button(&s, btn_right, false);
    events = try poll(&s, &buf);
    try testing.expectEqual(3, events.len);
    try testing.expectEqual(30, events[0].kind.pointer_motion.pos.x);
    const b = events[1].kind.pointer_button;
    try testing.expect(b.pressed and b.button == .left and b.pos.y == 40);
    try testing.expect(!events[2].kind.pointer_button.pressed);

    s.p().setCursor(.crosshair);
    try s.f.drain();
    try testing.expectEqual(@backingInt(protocol.wp_cursor_shape_device_v1.Shape.crosshair), s.f.shape.?);
    s.p().setCursor(.hidden);
    try s.f.drain();
    try testing.expectEqual(1, s.f.hidden);

    try s.f.event(protocol.wl_pointer, s.f.ids.pointer, .leave, .{ .serial = 1, .surface = surfaceId(&s) });
    events = try poll(&s, &buf);
    try testing.expectEqual(.pointer_leave, std.meta.activeTag(events[0].kind));
    // Away from the window, a new cursor waits for it.
    s.p().setCursor(.text);
    try s.f.drain();
    try testing.expectEqual(1, s.f.hidden);
    try enter(&s, 1, 1);
    _ = try poll(&s, &buf);
    try testing.expectEqual(@backingInt(protocol.wp_cursor_shape_device_v1.Shape.text), s.f.shape.?);
}

test "the UI's bar moves, maximises and opens the window menu where it holds nothing; the margin resizes" {
    var s = try open(.{ .decoration = null });
    defer s.deinit();
    try s.f.drain();
    var buf: [8]event.Event = undefined;
    const m: f64 = Window.resize_margin;
    const bar: f64 = 36;
    const Edge = protocol.xdg_toplevel.ResizeEdge;
    const Shape = protocol.wp_cursor_shape_device_v1.Shape;
    var chrome: Platform.Chrome = .{ .bar = .{ .w = 800, .h = bar }, .maximize = .{ .x = 720, .w = 40, .h = bar } };
    chrome.addHole(.{ .x = 40, .w = 200, .h = bar });
    s.p().setChrome(&chrome);

    // On the empty bar the UI hears nothing; a press moves the window, with the press's serial.
    try enter(&s, m + 300, m + 10);
    try testing.expectEqual(0, (try poll(&s, &buf)).len);
    try testing.expectEqual(@backingInt(Shape.default), s.f.shape.?);
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(s.f.serial, s.f.move_serial.?);
    try button(&s, btn_left, false);
    // A second press soon after, near the first: maximise.
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(1, s.f.count(protocol.xdg_toplevel, .set_maximized));
    try testing.expectEqual(1, s.f.count(protocol.xdg_toplevel, .move));
    try button(&s, btn_left, false);

    // Right click: the compositor's window menu, where the window starts.
    try button(&s, btn_right, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual([2]i32{ 300, 10 }, s.f.menu_at.?);
    try button(&s, btn_right, false);

    // A hole and the maximise button are the UI's: it hears the pointer and the press.
    for ([_]f64{ 100, 740 }) |x| {
        try motion(&s, m + x, m + 10);
        var events = try poll(&s, &buf);
        try testing.expectEqual(.pointer_enter, std.meta.activeTag(events[0].kind));
        try testing.expectEqual(x, events[0].kind.pointer_enter.pos.x);
        try button(&s, btn_left, true);
        try button(&s, btn_left, false);
        events = try poll(&s, &buf);
        try testing.expectEqual(2, events.len);
        try testing.expectEqual(.pointer_button, std.meta.activeTag(events[0].kind));
        try motion(&s, m + 300, m + 10);
        events = try poll(&s, &buf);
        try testing.expectEqual(.pointer_leave, std.meta.activeTag(events[0].kind));
    }
    try testing.expectEqual(1, s.f.count(protocol.xdg_toplevel, .move));
    // Below the bar, the content.
    try motion(&s, m + 300, m + bar + 7);
    var events = try poll(&s, &buf);
    try testing.expectEqual(bar + 7, events[0].kind.pointer_enter.pos.y);

    // The UI's buttons ask through the platform.
    s.p().windowAction(.minimize);
    s.p().windowAction(.toggle_maximize);
    try s.f.drain();
    try testing.expectEqual(1, s.f.count(protocol.xdg_toplevel, .set_minimized));
    try testing.expectEqual(2, s.f.count(protocol.xdg_toplevel, .set_maximized));

    // The margin: its sides and corners, each with its cursor.
    try motion(&s, 2, 300);
    _ = try poll(&s, &buf);
    try testing.expectEqual(@backingInt(Shape.ew_resize), s.f.shape.?);
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(@backingInt(Edge.left), s.f.resize_edges.?);
    try button(&s, btn_left, false);
    try motion(&s, 2, 2);
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(@backingInt(Shape.nwse_resize), s.f.shape.?);
    try testing.expectEqual(@backingInt(Edge.top_left), s.f.resize_edges.?);
    try button(&s, btn_left, false);
    try motion(&s, 400, m + 600 + 3);
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(@backingInt(Edge.bottom), s.f.resize_edges.?);
    try button(&s, btn_left, false);

    // Maximised there is no margin: the bar starts at the top.
    try s.f.configure(1920, 1080, &.{ .maximized, .activated });
    _ = try poll(&s, &buf);
    try motion(&s, 300, 2);
    events = try poll(&s, &buf);
    try testing.expectEqual(0, events.len);
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(2, s.f.count(protocol.xdg_toplevel, .move));
    try button(&s, btn_left, false);
    // Double click while maximised restores.
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(1, s.f.count(protocol.xdg_toplevel, .unset_maximized));
    // Without a bar, all is content.
    s.p().setChrome(&.{});
    try motion(&s, 300, 3);
    events = try poll(&s, &buf);
    try testing.expectEqual(.pointer_enter, std.meta.activeTag(events[0].kind));
}

test "a press on the content keeps the pointer until its release" {
    var s = try open(.{ .decoration = null });
    defer s.deinit();
    try s.f.drain();
    var buf: [8]event.Event = undefined;
    const m: f64 = Window.resize_margin;
    const chrome: Platform.Chrome = .{ .bar = .{ .w = 800, .h = 36 } };
    s.p().setChrome(&chrome);
    try enter(&s, m + 50, m + 36 + 50);
    try button(&s, btn_left, true);
    _ = try poll(&s, &buf);
    // Dragged up over the bar, then past the window: still the UI's.
    try motion(&s, m + 50, m + 5);
    var events = try poll(&s, &buf);
    try testing.expectEqual(5, events[0].kind.pointer_motion.pos.y);
    try motion(&s, m + 50, 2);
    events = try poll(&s, &buf);
    try testing.expectEqual(2 - m, events[0].kind.pointer_motion.pos.y);
    try button(&s, btn_left, false);
    events = try poll(&s, &buf);
    try testing.expectEqual(2, events.len);
    try testing.expect(!events[0].kind.pointer_button.pressed);
    try testing.expectEqual(.pointer_leave, std.meta.activeTag(events[1].kind));
    try testing.expectEqual(0, s.f.count(protocol.xdg_toplevel, .move));
}

test "scrolls: wheel notches, fingers and their stop; a pinch zooms" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    var buf: [8]event.Event = undefined;
    try enter(&s, 100, 100);
    _ = try poll(&s, &buf);
    const ptr = s.f.ids.pointer;
    const Axis = protocol.wl_pointer.Axis;
    try s.f.event(protocol.wl_pointer, ptr, .axis_source, .{ .source = 0 });
    try s.f.event(protocol.wl_pointer, ptr, .axis_value120, .{ .axis = @backingInt(Axis.vertical), .value120 = 60 });
    try s.f.event(protocol.wl_pointer, ptr, .axis, .{ .time = 0, .axis = @backingInt(Axis.vertical), .value = fx(7.5) });
    try s.f.event(protocol.wl_pointer, ptr, .frame, .{});
    try s.f.event(protocol.wl_pointer, ptr, .axis_source, .{ .source = 1 });
    try s.f.event(protocol.wl_pointer, ptr, .axis_relative_direction, .{ .axis = @backingInt(Axis.horizontal), .direction = 1 });
    try s.f.event(protocol.wl_pointer, ptr, .axis, .{ .time = 1234, .axis = @backingInt(Axis.horizontal), .value = fx(-3.25) });
    try s.f.event(protocol.wl_pointer, ptr, .frame, .{});
    try s.f.event(protocol.wl_pointer, ptr, .axis_source, .{ .source = 1 });
    try s.f.event(protocol.wl_pointer, ptr, .axis_stop, .{ .time = 0, .axis = @backingInt(Axis.horizontal) });
    try s.f.event(protocol.wl_pointer, ptr, .frame, .{});
    var events = try poll(&s, &buf);
    try testing.expectEqual(3, events.len);
    const wheel = events[0].kind.scroll;
    try testing.expectEqual(.wheel, wheel.source);
    try testing.expectEqual(7.5, wheel.delta.y);
    try testing.expectEqual(0.5, wheel.steps.y);
    const finger = events[1].kind.scroll;
    try testing.expectEqual(.finger, finger.source);
    try testing.expectEqual(-3.25, finger.delta.x);
    try testing.expectEqual(0, finger.steps.x);
    try testing.expect(finger.inverted and !wheel.inverted);
    try testing.expectEqual(1234, finger.device_ms.?);
    try testing.expect(events[2].kind.scroll.stop);
    try testing.expect(!events[2].kind.scroll.inverted);

    // Fingers resting are told; lifting them is not.
    try s.f.event(protocol.zwp_pointer_gesture_hold_v1, s.f.ids.hold, .begin, .{ .serial = 1, .time = 0, .surface = surfaceId(&s), .fingers = 2 });
    try s.f.event(protocol.zwp_pointer_gesture_hold_v1, s.f.ids.hold, .end, .{ .serial = 2, .time = 0, .cancelled = 0 });
    events = try poll(&s, &buf);
    try testing.expectEqual(1, events.len);
    try testing.expect(events[0].kind == .hold);

    const pinch = s.f.ids.pinch;
    try s.f.event(protocol.zwp_pointer_gesture_pinch_v1, pinch, .begin, .{ .serial = 1, .time = 0, .surface = surfaceId(&s), .fingers = 2 });
    try s.f.event(protocol.zwp_pointer_gesture_pinch_v1, pinch, .update, .{ .time = 0, .dx = fx(0), .dy = fx(0), .scale = fx(1.5), .rotation = fx(0) });
    try s.f.event(protocol.zwp_pointer_gesture_pinch_v1, pinch, .update, .{ .time = 0, .dx = fx(0), .dy = fx(0), .scale = fx(3), .rotation = fx(0) });
    // A scale of zero is no zoom.
    try s.f.event(protocol.zwp_pointer_gesture_pinch_v1, pinch, .update, .{ .time = 0, .dx = fx(0), .dy = fx(0), .scale = fx(0), .rotation = fx(0) });
    try s.f.event(protocol.zwp_pointer_gesture_pinch_v1, pinch, .end, .{ .serial = 2, .time = 0, .cancelled = 0 });
    events = try poll(&s, &buf);
    try testing.expectEqual(2, events.len);
    try testing.expectEqual(1.5, events[0].kind.zoom.factor);
    try testing.expectEqual(2, events[1].kind.zoom.factor);
}

const test_keymap =
    \\xkb_keymap {
    \\xkb_keycodes { <AD01> = 24; <AC10> = 47; <LFSH> = 50; <LCTL> = 37; <RTRN> = 36; };
    \\xkb_types {
    \\    type "ALPHABETIC" { modifiers= Shift+Lock; map[Shift]= Level2; map[Lock]= Level2; };
    \\    type "TWO_LEVEL" { modifiers= Shift; map[Shift]= Level2; };
    \\};
    \\xkb_compatibility { };
    \\xkb_symbols {
    \\    key <AD01> { [ q, Q ] };
    \\    key <AC10> { [ ograve, ccedilla ] };
    \\    key <LFSH> { [ Shift_L ] };
    \\    key <LCTL> { [ Control_L ] };
    \\    key <RTRN> { [ Return ] };
    \\    modifier_map Shift { <LFSH> };
    \\    modifier_map Control { <LCTL> };
    \\};
    \\};
;

fn sendKeymap(s: *Setup, format: u32, bytes: []const u8) !void {
    const rc = linux.memfd_create("keymap", linux.MFD.CLOEXEC);
    if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
    const fd: linux.fd_t = @intCast(rc);
    defer _ = linux.close(fd);
    // With its NUL, as compositors send it.
    _ = linux.write(fd, bytes.ptr, bytes.len);
    _ = linux.write(fd, "\x00", 1);
    try s.f.eventFd(protocol.wl_keyboard, s.f.ids.keyboard, .keymap, .{ .format = format, .fd = .{ .raw = fd }, .size = @intCast(bytes.len + 1) });
}

fn key(s: *Setup, code: u32, pressed: bool) !void {
    s.f.serial += 1;
    try s.f.event(protocol.wl_keyboard, s.f.ids.keyboard, .key, .{ .serial = s.f.serial, .time = 0, .key = code, .state = @intFromBool(pressed) });
}

fn mods(s: *Setup, depressed: u32) !void {
    try s.f.event(protocol.wl_keyboard, s.f.ids.keyboard, .modifiers, .{ .serial = 0, .depressed = depressed, .latched = 0, .locked = 0, .group = 0 });
}

fn focus(s: *Setup) !void {
    s.f.serial += 1;
    try s.f.event(protocol.wl_keyboard, s.f.ids.keyboard, .enter, .{ .serial = s.f.serial, .surface = surfaceId(s), .keys = &.{} });
}

test "keys are named and type text through the compositor's keymap" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    var buf: [16]event.Event = undefined;
    try sendKeymap(&s, 1, test_keymap);
    try focus(&s);
    var events = try poll(&s, &buf);
    try testing.expectEqual(1, events.len);
    try testing.expect(events[0].kind.focus);

    try key(&s, 16, true);
    try key(&s, 16, false);
    try mods(&s, 1);
    try key(&s, 39, true);
    try mods(&s, 4);
    try key(&s, 16, true);
    try mods(&s, 0);
    try key(&s, 28, true);
    events = try poll(&s, &buf);
    try testing.expectEqual(7, events.len);
    try testing.expectEqual(.q, events[0].kind.key.key);
    try testing.expectEqual(.press, events[0].kind.key.action);
    try testing.expectEqual(16, events[0].kind.key.scancode);
    try testing.expectEqualStrings("q", events[1].kind.text.slice());
    try testing.expectEqual(.release, events[2].kind.key.action);
    // Shift: the key's second level, the key's name unchanged.
    try testing.expectEqual(.unknown, events[3].kind.key.key);
    try testing.expect(events[3].kind.key.mods.shift);
    try testing.expectEqualStrings("ç", events[4].kind.text.slice());
    // Control: a shortcut, no text.
    try testing.expect(events[5].kind.key.mods.ctrl);
    try testing.expectEqual(.q, events[5].kind.key.key);
    // Return types nothing either: its key comes alone.
    try testing.expectEqual(.enter, events[6].kind.key.key);
}

test "a held key repeats at the compositor's rate until released or the focus goes" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    var buf: [16]event.Event = undefined;
    try sendKeymap(&s, 1, test_keymap);
    try s.f.event(protocol.wl_keyboard, s.f.ids.keyboard, .repeat_info, .{ .rate = 100, .delay = 30 });
    try focus(&s);
    try key(&s, 16, true);
    var events = try poll(&s, &buf);
    try testing.expectEqual(3, events.len);
    // The first repeat after the delay; the wait wakes for it.
    const start = s.p().now();
    var batch = try s.p().wait(&buf, 2 * std.time.ns_per_s);
    try testing.expect(s.p().now() - start < std.time.ns_per_s);
    try testing.expectEqual(.repeat, batch.events[0].kind.key.action);
    try testing.expectEqualStrings("q", batch.events[1].kind.text.slice());
    try key(&s, 16, false);
    events = try poll(&s, &buf);
    try testing.expectEqual(.release, events[events.len - 1].kind.key.action);
    batch = try s.p().wait(&buf, 60 * std.time.ns_per_ms);
    try testing.expectEqual(0, batch.events.len);

    // Held, then the window loses the keyboard: no more repeats.
    try key(&s, 16, true);
    try s.f.event(protocol.wl_keyboard, s.f.ids.keyboard, .leave, .{ .serial = 1, .surface = surfaceId(&s) });
    events = try poll(&s, &buf);
    try testing.expect(!events[events.len - 1].kind.focus);
    batch = try s.p().wait(&buf, 60 * std.time.ns_per_ms);
    try testing.expectEqual(0, batch.events.len);

    // Modifiers never repeat; a rate of zero repeats nothing.
    try focus(&s);
    try key(&s, 42, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(null, s.w.keyboard.held);
    try s.f.event(protocol.wl_keyboard, s.f.ids.keyboard, .repeat_info, .{ .rate = 0, .delay = 30 });
    try key(&s, 16, true);
    _ = try poll(&s, &buf);
    try testing.expectEqual(null, s.w.keyboard.held);
}

test "a keymap that cannot be read leaves keys named by their place" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    var buf: [16]event.Event = undefined;
    try sendKeymap(&s, 1, "xkb_keymap { nonsense");
    try focus(&s);
    try key(&s, 16, true);
    var events = try poll(&s, &buf);
    try testing.expectEqual(error.BadSyntax, s.w.keyboard.keymap_error.?);
    try testing.expectEqual(.q, events[1].kind.key.key);
    try testing.expectEqual(2, events.len);
    // No keymap at all: the same.
    try sendKeymap(&s, 0, "");
    try key(&s, 17, true);
    events = try poll(&s, &buf);
    try testing.expectEqual(.w, events[0].kind.key.key);
    try testing.expectEqual(null, s.w.keyboard.keymap_error);
}

test "the clipboard: ours given to others, theirs read through a pipe" {
    var s = try open(.{ .paste = "from elsewhere\x00\x01 ok" });
    defer s.deinit();
    try s.f.drain();
    var buf: [8]event.Event = undefined;
    try focus(&s);
    _ = try poll(&s, &buf);

    try s.p().setClipboard("héllo");
    try s.f.drain();
    try testing.expectEqual(3, s.f.mimes);
    try testing.expectEqual(s.f.ids.source, s.f.selection.?.source.?);
    try testing.expectEqual(s.f.serial, s.f.selection.?.serial);
    // Ours is read back without a pipe.
    const own = (try s.p().readClipboard(testing.allocator)).?;
    defer testing.allocator.free(own);
    try testing.expectEqualStrings("héllo", own);

    // Another program asks for it: written as its pipe takes it.
    var pipe: [2]linux.fd_t = undefined;
    _ = linux.pipe2(&pipe, .{ .CLOEXEC = true });
    defer _ = linux.close(pipe[0]);
    try s.f.eventFd(protocol.wl_data_source, s.f.ids.source, .send, .{ .mime_type = "text/plain;charset=utf-8", .fd = .{ .raw = pipe[1] } });
    _ = linux.close(pipe[1]);
    _ = try s.p().wait(&buf, 50 * std.time.ns_per_ms);
    var got: [16]u8 = undefined;
    const n = linux.read(pipe[0], &got, got.len);
    try testing.expectEqualStrings("héllo", got[0..n]);
    try testing.expectEqual(0, linux.read(pipe[0], &got, got.len));

    // Another program copies: ours is cancelled, its offer comes.
    try s.f.event(protocol.wl_data_source, s.f.ids.source, .cancelled, .{});
    const offer = wire.server_id_start;
    try s.f.event(protocol.wl_data_device, s.f.ids.data_device, .data_offer, .{ .id = .{ .id = @fromBackingInt(offer) } });
    try s.f.event(protocol.wl_data_offer, offer, .offer, .{ .mime_type = "image/png" });
    try s.f.event(protocol.wl_data_offer, offer, .offer, .{ .mime_type = "text/plain" });
    try s.f.event(protocol.wl_data_offer, offer, .offer, .{ .mime_type = "text/plain;charset=utf-8" });
    try s.f.event(protocol.wl_data_device, s.f.ids.data_device, .selection, .{ .id = @fromBackingInt(offer) });
    _ = try poll(&s, &buf);
    try testing.expectEqual(1, s.f.count(protocol.wl_data_source, .destroy));
    try s.f.kinds.put(s.f.gpa, offer, .wl_data_offer);
    const t = try std.Thread.spawn(.{}, Fake.serveReceive, .{s.f});
    const theirs = try s.p().readClipboard(testing.allocator);
    t.join();
    defer if (theirs) |x| testing.allocator.free(x);
    // Sanitised: controls dropped.
    try testing.expectEqualStrings("from elsewhere ok", theirs.?);

    // Emptied: nothing; the old offer destroyed.
    try s.f.event(protocol.wl_data_device, s.f.ids.data_device, .selection, .{ .id = null });
    _ = try poll(&s, &buf);
    try testing.expectEqual(1, s.f.count(protocol.wl_data_offer, .destroy));
    try testing.expectEqual(null, try s.p().readClipboard(testing.allocator));
}

test "offers beyond those kept are destroyed as they come" {
    var s = try open(.{});
    defer s.deinit();
    try s.f.drain();
    var buf: [8]event.Event = undefined;
    for (0..6) |i| {
        const id: u32 = wire.server_id_start + @as(u32, @intCast(i));
        try s.f.kinds.put(s.f.gpa, id, .wl_data_offer);
        try s.f.event(protocol.wl_data_device, s.f.ids.data_device, .data_offer, .{ .id = .{ .id = @fromBackingInt(id) } });
        // Events still on their way to a destroyed offer are dropped.
        try s.f.event(protocol.wl_data_offer, id, .offer, .{ .mime_type = "text/plain" });
    }
    _ = try poll(&s, &buf);
    try testing.expectEqual(2, s.f.count(protocol.wl_data_offer, .destroy));
    try s.f.event(protocol.wl_data_device, s.f.ids.data_device, .selection, .{ .id = @fromBackingInt(wire.server_id_start + 1) });
    _ = try poll(&s, &buf);
    try testing.expectEqual(5, s.f.count(protocol.wl_data_offer, .destroy));
}

test "a keymap short of memory leaves the window working, without it" {
    try core.testing.expectAllocationFailureSafe(struct {
        fn run(gpa: Allocator, _: []const u8) !void {
            var s = try openWith(gpa, .{}, .{});
            defer s.deinit();
            try s.f.drain();
            var buf: [8]event.Event = undefined;
            try sendKeymap(&s, 1, test_keymap);
            try focus(&s);
            try key(&s, 16, true);
            const events = try poll(&s, &buf);
            if (s.w.keyboard.keymap_error) |err| {
                try testing.expectEqual(.q, events[1].kind.key.key);
                return err;
            }
            try testing.expectEqualStrings("q", events[2].kind.text.slice());
        }
    }.run, "");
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
    var s = try openWith(gpa, .{ .decoration = null, .dmabuf = .{}, .fractional = 150 }, .{});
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

test "dma-buf: version 3 is not used; version 4's feedback names the devices that take linear ARGB8888" {
    {
        var s = try open(.{ .dmabuf = .{ .version = 3 } });
        defer s.deinit();
        try testing.expectEqual(null, s.w.dmabuf_manager);
        try testing.expect(!s.w.dmabufTakes(.{ fake_device, null }));
        try testing.expectError(error.NoDmabuf, s.w.importDmabuf(.{ .fd = 0, .width = 1, .height = 1, .stride = 4 }));
    }
    {
        var s = try open(.{ .dmabuf = .{} });
        defer s.deinit();
        try testing.expect(s.w.feedback.done);
        try testing.expectEqual(null, s.w.feedback.last_error);
        // Either node of the GPU may be the one named.
        try testing.expect(s.w.dmabufTakes(.{ fake_device, null }));
        try testing.expect(s.w.dmabufTakes(.{ 1, fake_device }));
        try testing.expect(!s.w.dmabufTakes(.{ 1, 2 }));
        try testing.expect(!s.w.dmabufTakes(.{ null, null }));
    }
    {
        // Only another layout of ARGB8888 and another format: nothing.
        var s = try open(.{ .dmabuf = .{ .formats = &.{ 0, 1 } } });
        defer s.deinit();
        try testing.expect(!s.w.dmabufTakes(.{ fake_device, null }));
    }
    {
        // An index past the table: dma-buf off, the window working.
        var s = try open(.{ .dmabuf = .{ .formats = &.{ 2, 3 } } });
        defer s.deinit();
        try testing.expectEqual(error.BadIndex, s.w.feedback.last_error.?);
        try testing.expect(!s.w.dmabufTakes(.{ fake_device, null }));
        const g = s.p().windowGeometry();
        const px = try solid(testing.allocator, g.physical.w, g.physical.h, 0xff102030);
        defer testing.allocator.free(px);
        try s.p().present(frameOf(px, g.physical.w, g.physical.h));
    }
}

/// A memfd standing for a dma-buf: the fake maps it as it would import one.
const FakePlane = struct {
    fd: linux.fd_t,
    px: []align(std.heap.page_size_min) u8,
    stride: u32,

    fn init(width: u32, height: u32) !FakePlane {
        const stride = std.mem.alignForward(u32, width * 4, 256);
        const size: usize = stride * height;
        const rc = linux.memfd_create("plane", linux.MFD.CLOEXEC);
        if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
        const fd: linux.fd_t = @intCast(rc);
        errdefer _ = linux.close(fd);
        if (linux.errno(linux.ftruncate(fd, @intCast(size))) != .SUCCESS) return error.SystemResources;
        const addr = linux.mmap(null, size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0);
        if (linux.errno(addr) != .SUCCESS) return error.SystemResources;
        return .{ .fd = fd, .px = @as([*]align(std.heap.page_size_min) u8, @ptrFromInt(addr))[0..size], .stride = stride };
    }

    fn deinit(p: *FakePlane) void {
        _ = linux.munmap(p.px.ptr, p.px.len);
        _ = linux.close(p.fd);
    }

    fn words(p: *FakePlane) []u32 {
        return std.mem.bytesAsSlice(u32, p.px);
    }
};

test "dma-buf: a buffer lent is shown as the caller drew it, the shadow included" {
    var s = try open(.{ .decoration = null, .dmabuf = .{} });
    defer s.deinit();
    try s.f.drain();
    const l = s.w.layout();
    const m = Window.resize_margin;
    try testing.expectEqual(Window.Layout{ .width = 800 + 2 * m, .height = 600 + 2 * m, .x = m, .y = m, .radius = Window.corner_radius, .active = true, .content = .{ .w = 800, .h = 600 } }, l);
    var plane = try FakePlane.init(l.width, l.height);
    defer plane.deinit();
    const px = plane.words();
    const stride = plane.stride / 4;
    @memset(px, 0);
    l.drawDecor(px, stride);
    for (l.y..l.y + 600) |y| @memset(px[y * stride + l.x ..][0..800], 0xff445566);

    const t = try std.Thread.spawn(.{}, Fake.serveImports, .{ s.f, 1 });
    const b = s.w.importDmabuf(.{ .fd = plane.fd, .width = l.width, .height = l.height, .stride = plane.stride });
    t.join();
    const buffer = try b;
    try s.f.drain();
    try testing.expectEqual(1, s.f.count(protocol.zwp_linux_buffer_params_v1, .destroy));
    try testing.expect(!s.w.dmabufBusy(buffer));

    try s.w.presentDmabuf(buffer);
    try s.f.drain();
    try testing.expectEqual([2]u32{ l.width, l.height }, s.f.shownSize());
    try testing.expectEqual([4]i32{ m, m, 800, 600 }, s.f.window_geometry);
    try testing.expectEqual(0, s.f.shownPixel(0, 0));
    try testing.expectEqual(0xff445566, s.f.shownPixel(m + 10, m + 5));
    try testing.expectEqual(l.shadowAt(800 + m, 300), s.f.shownPixel(800 + m, 300));
    // Busy until released, and the next frame waits for the callback either way.
    try testing.expect(s.w.dmabufBusy(buffer));
    try testing.expectError(error.FrameNotReady, s.w.presentDmabuf(buffer));
    try s.f.frameDone();
    var buf: [8]event.Event = undefined;
    _ = try poll(&s, &buf);
    try testing.expectError(error.FrameNotReady, s.w.presentDmabuf(buffer));
    try s.f.release(s.f.shown.?);
    _ = try poll(&s, &buf);
    try s.w.presentDmabuf(buffer);
    try s.f.drain();

    // A new size: the old buffer no longer fits.
    try s.f.frameDone();
    try s.f.configure(640, 480, &.{.activated});
    _ = try poll(&s, &buf);
    try s.f.release(s.f.shown.?);
    _ = try poll(&s, &buf);
    try testing.expectError(error.FrameSize, s.w.presentDmabuf(buffer));
    s.w.destroyDmabuf(buffer);
    try s.f.drain();
    try testing.expectEqual(1, s.f.count(protocol.wl_buffer, .destroy));
}

test "dma-buf: a refused buffer is named, and only so many are lent" {
    {
        var s = try open(.{ .dmabuf = .{ .refuse = true } });
        defer s.deinit();
        var plane = try FakePlane.init(800, 600);
        defer plane.deinit();
        const t = try std.Thread.spawn(.{}, Fake.serveImports, .{ s.f, 1 });
        const b = s.w.importDmabuf(.{ .fd = plane.fd, .width = 800, .height = 600, .stride = plane.stride });
        t.join();
        try testing.expectError(error.Refused, b);
        try s.f.drain();
        try testing.expectEqual(1, s.f.count(protocol.zwp_linux_buffer_params_v1, .destroy));
    }
    {
        var s = try open(.{ .dmabuf = .{} });
        defer s.deinit();
        var plane = try FakePlane.init(800, 600);
        defer plane.deinit();
        const t = try std.Thread.spawn(.{}, Fake.serveImports, .{ s.f, Window.max_buffers });
        for (0..Window.max_buffers) |_| _ = try s.w.importDmabuf(.{ .fd = plane.fd, .width = 800, .height = 600, .stride = plane.stride });
        t.join();
        try testing.expectError(error.TooManyBuffers, s.w.importDmabuf(.{ .fd = plane.fd, .width = 800, .height = 600, .stride = plane.stride }));
    }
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

    // Input events, to the ids a window really has.
    var s = try open(.{ .decoration = null, .dmabuf = .{}, .fractional = 150 });
    const ids, const outputs, const feedback = blk: {
        defer s.deinit();
        try s.f.drain();
        break :blk .{ s.f.ids, s.f.outputs, s.f.feedback };
    };
    const gpa = testing.allocator;
    var seeds: [11]std.ArrayList(u8) = @splat(.empty);
    defer for (&seeds) |*x| x.deinit(gpa);
    const surface: wire.Id(protocol.wl_surface) = @fromBackingInt(ids.surface);
    try addEvent(gpa, &seeds[0], protocol.wl_pointer, ids.pointer, .enter, .{ .serial = 1, .surface = surface, .x = fx(20), .y = fx(20) });
    try addEvent(gpa, &seeds[0], protocol.wl_pointer, ids.pointer, .button, .{ .serial = 2, .time = 0, .button = 0x110, .state = 1 });
    try addEvent(gpa, &seeds[0], protocol.wl_pointer, ids.pointer, .frame, .{});
    try addEvent(gpa, &seeds[1], protocol.wl_pointer, ids.pointer, .enter, .{ .serial = 1, .surface = surface, .x = fx(200), .y = fx(300) });
    try addEvent(gpa, &seeds[1], protocol.wl_pointer, ids.pointer, .axis_source, .{ .source = 1 });
    try addEvent(gpa, &seeds[1], protocol.wl_pointer, ids.pointer, .axis, .{ .time = 0, .axis = 0, .value = fx(8000000) });
    try addEvent(gpa, &seeds[1], protocol.wl_pointer, ids.pointer, .axis_value120, .{ .axis = 1, .value120 = std.math.minInt(i32) });
    try addEvent(gpa, &seeds[1], protocol.wl_pointer, ids.pointer, .frame, .{});
    try addEvent(gpa, &seeds[2], protocol.wl_keyboard, ids.keyboard, .enter, .{ .serial = 1, .surface = surface, .keys = &.{ 1, 0, 0, 0 } });
    try addEvent(gpa, &seeds[2], protocol.wl_keyboard, ids.keyboard, .modifiers, .{ .serial = 2, .depressed = 0xffff_ffff, .latched = 0, .locked = 2, .group = 0xffff_ffff });
    try addEvent(gpa, &seeds[2], protocol.wl_keyboard, ids.keyboard, .repeat_info, .{ .rate = -5, .delay = std.math.maxInt(i32) });
    try addEvent(gpa, &seeds[2], protocol.wl_keyboard, ids.keyboard, .key, .{ .serial = 3, .time = 0, .key = 0xffff_fff0, .state = 1 });
    try addEvent(gpa, &seeds[3], protocol.wl_data_device, ids.data_device, .data_offer, .{ .id = .{ .id = @fromBackingInt(wire.server_id_start) } });
    try addEvent(gpa, &seeds[3], protocol.wl_data_offer, wire.server_id_start, .offer, .{ .mime_type = "text/plain" });
    try addEvent(gpa, &seeds[3], protocol.wl_data_device, ids.data_device, .selection, .{ .id = @fromBackingInt(wire.server_id_start) });
    try addEvent(gpa, &seeds[3], protocol.wl_data_device, ids.data_device, .enter, .{ .serial = 1, .surface = surface, .x = fx(1), .y = fx(1), .id = null });
    try addEvent(gpa, &seeds[4], protocol.zwp_pointer_gesture_pinch_v1, ids.pinch, .begin, .{ .serial = 1, .time = 0, .surface = surface, .fingers = 2 });
    try addEvent(gpa, &seeds[4], protocol.zwp_pointer_gesture_pinch_v1, ids.pinch, .update, .{ .time = 0, .dx = fx(0), .dy = fx(0), .scale = fx(-1), .rotation = fx(0) });
    try addEvent(gpa, &seeds[5], protocol.wl_seat, ids.seat, .capabilities, .{ .capabilities = 0 });
    try addEvent(gpa, &seeds[5], protocol.wl_seat, ids.seat, .capabilities, .{ .capabilities = 0xffff_ffff });
    try addEvent(gpa, &seeds[6], protocol.wl_data_source, ids.data_device + 1, .cancelled, .{});
    try addEvent(gpa, &seeds[7], protocol.wl_pointer, ids.pointer, .leave, .{ .serial = 1, .surface = surface });
    try addEvent(gpa, &seeds[7], protocol.wl_keyboard, ids.keyboard, .leave, .{ .serial = 1, .surface = surface });
    const output: wire.Id(protocol.wl_output) = @fromBackingInt(outputs[0]);
    try addEvent(gpa, &seeds[8], protocol.wl_surface, ids.surface, .enter, .{ .output = output });
    try addEvent(gpa, &seeds[8], protocol.wl_output, outputs[0], .scale, .{ .factor = 7 });
    try addEvent(gpa, &seeds[8], protocol.wl_output, outputs[0], .done, .{});
    try addEvent(gpa, &seeds[8], protocol.wl_surface, ids.surface, .preferred_buffer_scale, .{ .factor = std.math.maxInt(i32) });
    try addEvent(gpa, &seeds[8], protocol.wl_registry, ids.registry, .global_remove, .{ .name = 20 });
    try addEvent(gpa, &seeds[8], protocol.wl_surface, ids.surface, .leave, .{ .output = output });
    for ([_]u32{ 0, 1, 133, std.math.maxInt(u32), 90 }) |scale| try addEvent(gpa, &seeds[10], protocol.wp_fractional_scale_v1, ids.fractional, .preferred_scale, .{ .scale = scale });
    try addEvent(gpa, &seeds[10], protocol.xdg_toplevel, ids.toplevel, .configure, .{ .width = 1, .height = 1, .states = &.{} });
    try addEvent(gpa, &seeds[10], protocol.xdg_surface, ids.xdg_surface, .configure, .{ .serial = 9 });
    const dev = std.mem.toBytes(fake_device);
    try addEvent(gpa, &seeds[9], protocol.zwp_linux_dmabuf_feedback_v1, feedback, .main_device, .{ .device = dev[0..7] });
    try addEvent(gpa, &seeds[9], protocol.zwp_linux_dmabuf_feedback_v1, feedback, .tranche_target_device, .{ .device = &dev });
    try addEvent(gpa, &seeds[9], protocol.zwp_linux_dmabuf_feedback_v1, feedback, .tranche_formats, .{ .indices = &.{ 2, 0, 0xff, 0xff } });
    try addEvent(gpa, &seeds[9], protocol.zwp_linux_dmabuf_feedback_v1, feedback, .tranche_done, .{});
    try addEvent(gpa, &seeds[9], protocol.zwp_linux_dmabuf_feedback_v1, feedback, .done, .{});
    try addEvent(gpa, &seeds[9], protocol.zwp_linux_buffer_params_v1, feedback + 1, .created, .{ .buffer = .{ .id = @fromBackingInt(wire.server_id_start) } });
    var all: [corpus.len + seeds.len][]const u8 = undefined;
    for (corpus, 0..) |c, i| all[i] = c;
    for (seeds, 0..) |x, i| {
        all[corpus.len + i] = x.items;
        try hostileEvents(gpa, x.items);
    }
    try core.testing.fuzzParser(hostileEvents, &all);
}

fn addEvent(gpa: Allocator, out: *std.ArrayList(u8), comptime I: type, object: u32, comptime tag: std.meta.Tag(I.Event), args: @FieldType(I.Event, @tagName(tag))) !void {
    const Args = @TypeOf(args);
    const size = try wire.encodedSize(Args, args);
    var fds: [0]linux.fd_t = .{};
    try wire.encode(Args, try out.addManyAsSlice(gpa, size), object, @backingInt(tag), args, &fds);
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
    // The clipboard needs an input event first: skipped unless the user touched the window.
    _ = report.clipboard;
}
