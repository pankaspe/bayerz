//! A Bayerz window on Wayland: an xdg-shell toplevel shown from shared-memory buffers, paced
//! by frame callbacks, decorated by the compositor when it offers to (xdg-decoration) and by
//! a title bar of our own otherwise. Keeps the `Platform` contract; input, the cursor and the
//! clipboard come with the seat.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = std.os.linux;
const Window = @This();
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const objects = @import("objects.zig");
const connection = @import("connection.zig");
const Platform = @import("../Platform.zig");
const geometry = @import("../geometry.zig");
const event = @import("../event.zig");
const text = @import("../text.zig");
const Event = event.Event;
const Geometry = geometry.Geometry;
const C = connection.Core;
const Id = wire.Id;
const Mode = protocol.zxdg_toplevel_decoration_v1.Mode;
const native = @import("builtin").cpu.arch.endian();

gpa: Allocator,
conn: C,
/// Written by `wake` (any thread) to end a `wait`'s poll.
wake_fd: linux.fd_t,
woken: std.atomic.Value(bool) = .init(false),
options: Options,

registry: Id(protocol.wl_registry),
compositor: ?Id(protocol.wl_compositor) = null,
shm: ?Id(protocol.wl_shm) = null,
wm_base: ?Id(protocol.xdg_wm_base) = null,
decoration_manager: ?Id(protocol.zxdg_decoration_manager_v1) = null,
argb8888: bool = false,

surface: ?Id(protocol.wl_surface) = null,
xdg_surface: ?Id(protocol.xdg_surface) = null,
toplevel: ?Id(protocol.xdg_toplevel) = null,
decoration: ?Id(protocol.zxdg_toplevel_decoration_v1) = null,

/// The content's geometry: what the UI draws, without our title bar.
geo: Geometry,
decorations: Decorations,
state: States = .{},
/// Set by the first `xdg_surface.configure`: frames may be shown from then on.
configured: bool = false,
pending: Pending,

frame_callback: ?Id(protocol.wl_callback) = null,
awaiting_ready: bool = false,
buffers: [max_buffers]?Buffer = @splat(null),
queue: Queue = .{},
cursor: Platform.Cursor = .default,
sync_done: ?Id(protocol.wl_callback) = null,
/// Why the connection was lost, when it was.
last_error: ?anyerror = null,

pub const Options = struct {
    title: []const u8 = "Bayerz",
    app_id: [:0]const u8 = "bayerz",
    /// Logical size when the compositor leaves the choice to us.
    width: u32 = 1280,
    height: u32 = 800,
    /// Asks for our own title bar even when the compositor would draw one.
    own_decorations: bool = false,
    /// How long the compositor may take to answer while the window opens, in nanoseconds.
    patience: u64 = 5 * std.time.ns_per_s,
};

/// Who draws the frame around the window.
pub const Decorations = enum { server, client };

pub const States = struct {
    activated: bool = false,
    maximized: bool = false,
    fullscreen: bool = false,
    tiled: bool = false,
    resizing: bool = false,
};

const Pending = struct {
    width: i32 = 0,
    height: i32 = 0,
    bounds_width: i32 = 0,
    bounds_height: i32 = 0,
    states: States = .{},
    decorations: Decorations,
};

/// The smallest content the window asks for, in logical pixels.
pub const min_width = 320;
pub const min_height = 200;
/// Our title bar's height, in logical pixels.
pub const title_bar = 32;
/// Longest title sent, in bytes (cut at a character).
pub const max_title = 1024;
/// Buffers alive at once: one shown, one on its way, one being drawn, one spare.
pub const max_buffers = 4;

pub const HandleError = error{
    /// A configure with a negative size.
    BadSize,
    /// A states array that is not whole 32-bit words.
    BadStates,
    /// A decoration mode the protocol does not define.
    BadDecorationMode,
};

pub const OpenError = error{
    NoWlCompositor,
    NoSharedMemory,
    NoXdgShell,
    /// The compositor's shared memory lacks ARGB8888, which every compositor must offer.
    NoPixelFormat,
    /// The compositor did not answer within `Options.patience`.
    NoAnswer,
} || HandleError || connection.ReceiveError || connection.SendError;

/// Opens a window on the compositor `env` names, and waits until it is configured.
pub fn open(gpa: Allocator, env: connection.Env, options: Options) (connection.ConnectError || OpenError)!*Window {
    const conn = try C.connect(gpa, env);
    return fromConnection(gpa, conn, options);
}

/// Opens a window over `conn`, taken always (closed on error).
pub fn fromConnection(gpa: Allocator, conn: C, options: Options) OpenError!*Window {
    var c = conn;
    const w = gpa.create(Window) catch {
        c.deinit();
        return error.OutOfMemory;
    };
    errdefer gpa.destroy(w);
    const rc = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
    if (linux.errno(rc) != .SUCCESS) {
        c.deinit();
        return error.SystemResources;
    }
    w.* = .{
        .gpa = gpa,
        .conn = c,
        .wake_fd = @intCast(rc),
        .options = options,
        .registry = undefined,
        .geo = undefined,
        .decorations = .client,
        .pending = .{ .decorations = .client },
    };
    errdefer w.close();
    try w.start();
    return w;
}

/// Closes the window and the connection.
pub fn deinit(w: *Window) void {
    const gpa = w.gpa;
    w.close();
    gpa.destroy(w);
}

fn close(w: *Window) void {
    const c = &w.conn;
    if (!c.broken) {
        // Children before parents, as the protocol requires; errors only mean it is gone.
        if (w.decoration) |d| c.request(d, .destroy, .{}) catch {};
        if (w.toplevel) |t| c.request(t, .destroy, .{}) catch {};
        if (w.xdg_surface) |s| c.request(s, .destroy, .{}) catch {};
        if (w.surface) |s| c.request(s, .destroy, .{}) catch {};
        for (&w.buffers) |*slot| if (slot.*) |b| c.request(b.id, .destroy, .{}) catch {};
        if (w.decoration_manager) |m| c.request(m, .destroy, .{}) catch {};
        if (w.wm_base) |m| c.request(m, .destroy, .{}) catch {};
        if (w.shm) |s| if (c.versionOf(s) >= 2) c.request(s, .release, .{}) catch {};
        c.flush() catch {};
    }
    for (&w.buffers) |*slot| if (slot.*) |b| b.unmap();
    _ = linux.close(w.wake_fd);
    c.deinit();
}

pub fn platform(w: *Window) Platform {
    return .{ .ptr = w, .vtable = &vtable };
}

/// The compositor's own error, when it ended the connection with one.
pub fn failure(w: *const Window) ?*const connection.Failure {
    return if (w.conn.failure) |*f| f else null;
}

fn start(w: *Window) OpenError!void {
    const c = &w.conn;
    const deadline = now(w) +| w.options.patience;
    const registry = try c.create(protocol.wl_registry, 1);
    w.registry = registry.id;
    try c.request(C.display, .get_registry, .{ .registry = registry });
    try w.roundtrip(deadline);
    if (w.compositor == null) return error.NoWlCompositor;
    if (w.shm == null) return error.NoSharedMemory;
    if (w.wm_base == null) return error.NoXdgShell;
    // The binds' first events (shm's formats) come before this answer.
    try w.roundtrip(deadline);
    if (!w.argb8888) return error.NoPixelFormat;

    const surface = try c.create(protocol.wl_surface, c.versionOf(w.compositor.?));
    try c.request(w.compositor.?, .create_surface, .{ .id = surface });
    w.surface = surface.id;
    const xs = try c.create(protocol.xdg_surface, c.versionOf(w.wm_base.?));
    try c.request(w.wm_base.?, .get_xdg_surface, .{ .id = xs, .surface = surface.id });
    w.xdg_surface = xs.id;
    const top = try c.create(protocol.xdg_toplevel, c.versionOf(w.wm_base.?));
    try c.request(xs.id, .get_toplevel, .{ .id = top });
    w.toplevel = top.id;
    try c.request(top.id, .set_app_id, .{ .app_id = w.options.app_id });
    try w.sendTitle(w.options.title);
    if (w.decoration_manager) |m| {
        const d = try c.create(protocol.zxdg_toplevel_decoration_v1, 1);
        try c.request(m, .get_toplevel_decoration, .{ .id = d, .toplevel = top.id });
        const own = w.options.own_decorations;
        try c.request(d.id, .set_mode, .{ .mode = @backingInt(if (own) Mode.client_side else Mode.server_side) });
        w.decoration = d.id;
        w.pending.decorations = if (own) .client else .server;
    }
    w.decorations = w.pending.decorations;
    try w.sendMinSize();
    // A commit without a buffer asks for the first configure.
    try c.request(surface.id, .commit, .{});
    while (!w.configured) try w.pumpUntil(deadline);
}

/// Sends a sync and handles everything before its answer.
fn roundtrip(w: *Window, deadline: u64) OpenError!void {
    const done = try w.conn.create(protocol.wl_callback, 1);
    try w.conn.request(C.display, .sync, .{ .callback = done });
    w.sync_done = done.id;
    while (w.sync_done != null) try w.pumpUntil(deadline);
}

/// Handles what is ready, or waits for more until `deadline`.
fn pumpUntil(w: *Window, deadline: u64) OpenError!void {
    if (try w.dispatch()) return;
    const left = deadline -| now(w);
    if (left == 0) return error.NoAnswer;
    try w.block(left);
}

/// Handles every message already sent, as long as the event queue has room; true when
/// there was one.
fn dispatch(w: *Window) OpenError!bool {
    var any = false;
    while (w.queue.len < Queue.capacity) {
        const m = (try w.conn.next()) orelse {
            if (!try w.conn.read()) break;
            continue;
        };
        try w.handle(m);
        any = true;
    }
    try w.conn.flush();
    return any;
}

/// Waits for the compositor or a wake, at most `timeout` nanoseconds (null: forever).
fn block(w: *Window, timeout: ?u64) connection.SendError!void {
    try w.conn.flush();
    var fds = [2]linux.pollfd{
        .{ .fd = w.conn.fd, .events = linux.POLL.IN, .revents = 0 },
        .{ .fd = w.wake_fd, .events = linux.POLL.IN, .revents = 0 },
    };
    var ts: linux.timespec = undefined;
    if (timeout) |t| ts = .{ .sec = @intCast(@min(t / std.time.ns_per_s, std.math.maxInt(i32))), .nsec = @intCast(t % std.time.ns_per_s) };
    const rc = linux.ppoll(&fds, fds.len, if (timeout != null) &ts else null, null);
    switch (linux.errno(rc)) {
        .SUCCESS, .INTR => {},
        else => return error.SystemResources,
    }
    if (fds[1].revents & linux.POLL.IN != 0) {
        var count: u64 = 0;
        _ = linux.read(w.wake_fd, std.mem.asBytes(&count), 8);
    }
}

fn handle(w: *Window, m: C.Message) OpenError!void {
    const c = &w.conn;
    switch (m.event) {
        .wl_registry => |e| switch (e) {
            .global => |g| try w.onGlobal(g.name, g.interface, g.version),
            // Losing one of ours is losing the window; the requests that follow will say so.
            .global_remove => {},
        },
        .wl_callback => {
            if (w.sync_done) |d| if (d.raw() == m.object) {
                w.sync_done = null;
            };
            if (w.frame_callback) |f| if (f.raw() == m.object) {
                w.frame_callback = null;
                w.awaiting_ready = false;
                w.queue.push(.{ .time = now(w), .kind = .frame_ready });
            };
        },
        .wl_shm => |e| if (e.format.format == @backingInt(protocol.wl_shm.Format.argb8888)) {
            w.argb8888 = true;
        },
        .wl_buffer => for (&w.buffers) |*slot| {
            if (slot.*) |*b| if (b.id.raw() == m.object) {
                b.busy = false;
            };
        },
        .xdg_wm_base => |e| try c.request(w.wm_base.?, .pong, .{ .serial = e.ping.serial }),
        .xdg_toplevel => |e| switch (e) {
            .configure => |cfg| {
                if (cfg.width < 0 or cfg.height < 0) return error.BadSize;
                w.pending.width = cfg.width;
                w.pending.height = cfg.height;
                w.pending.states = try parseStates(cfg.states);
            },
            .close => w.queue.push(.{ .time = now(w), .kind = .close }),
            .configure_bounds => |b| {
                if (b.width < 0 or b.height < 0) return error.BadSize;
                w.pending.bounds_width = b.width;
                w.pending.bounds_height = b.height;
            },
            .wm_capabilities => {},
        },
        .zxdg_toplevel_decoration_v1 => |e| {
            w.pending.decorations = switch (@as(Mode, @fromBackingInt(e.configure.mode))) {
                .client_side => .client,
                .server_side => .server,
                _ => return error.BadDecorationMode,
            };
        },
        .xdg_surface => |e| try w.applyConfigure(e.configure.serial),
        // Outputs and scale come with integer scale; none is bound yet.
        .wl_surface, .wl_output => {},
        // `wl_display` is handled by the connection; the rest have no events.
        else => {},
    }
}

fn onGlobal(w: *Window, name: u32, interface: []const u8, version: u32) OpenError!void {
    const c = &w.conn;
    const eql = std.mem.eql;
    if (w.compositor == null and eql(u8, interface, protocol.wl_compositor.name)) {
        // The buffer damage of version 4 is needed.
        if (version >= 4) w.compositor = try c.bind(w.registry, protocol.wl_compositor, name, version);
    } else if (w.shm == null and eql(u8, interface, protocol.wl_shm.name)) {
        w.shm = try c.bind(w.registry, protocol.wl_shm, name, version);
    } else if (w.wm_base == null and eql(u8, interface, protocol.xdg_wm_base.name)) {
        w.wm_base = try c.bind(w.registry, protocol.xdg_wm_base, name, version);
    } else if (w.decoration_manager == null and eql(u8, interface, protocol.zxdg_decoration_manager_v1.name)) {
        // Offered after the window was made: too late for it, which is fine.
        if (w.toplevel == null) w.decoration_manager = try c.bind(w.registry, protocol.zxdg_decoration_manager_v1, name, version);
    }
}

fn parseStates(array: []const u8) HandleError!States {
    if (array.len % 4 != 0) return error.BadStates;
    var s: States = .{};
    var i: usize = 0;
    while (i < array.len) : (i += 4) {
        const word = std.mem.readInt(u32, array[i..][0..4], native);
        switch (@as(protocol.xdg_toplevel.State, @fromBackingInt(word))) {
            .activated => s.activated = true,
            .maximized => s.maximized = true,
            .fullscreen => s.fullscreen = true,
            .resizing => s.resizing = true,
            .tiled_left, .tiled_right, .tiled_top, .tiled_bottom => s.tiled = true,
            // Suspended: the compositor withholds frame callbacks, which is all it means here.
            .suspended => {},
            _ => {},
        }
    }
    return s;
}

/// The end of a configure sequence: the new size and state take effect, and are acked.
fn applyConfigure(w: *Window, serial: u32) OpenError!void {
    const p = w.pending;
    const bar_was = w.barHeight();
    w.decorations = p.decorations;
    w.state = p.states;
    const bar = w.barHeight();
    const old = if (w.configured) w.geo.physical else null;
    w.geo = w.contentGeometry(p);
    try w.conn.request(w.xdg_surface.?, .ack_configure, .{ .serial = serial });
    if (bar != bar_was) try w.sendMinSize();
    if (old) |o| {
        if (o.w != w.geo.physical.w or o.h != w.geo.physical.h) w.queue.push(.{ .time = now(w), .kind = .{ .resize = w.geo } });
    }
    w.configured = true;
}

/// The content's size from a configured window size (0: ours to choose).
fn contentGeometry(w: *const Window, p: Pending) Geometry {
    const bar: u32 = w.barHeight();
    var cw: u32 = if (w.configured) w.geo.physical.w else w.options.width;
    var ch: u32 = if (w.configured) w.geo.physical.h else w.options.height;
    if (!w.configured) {
        if (p.bounds_width > 0) cw = @min(cw, @as(u32, @intCast(p.bounds_width)));
        if (p.bounds_height > 0) ch = @min(ch, @as(u32, @intCast(p.bounds_height)) -| bar);
    }
    if (p.width > 0) cw = @intCast(p.width);
    if (p.height > 0) ch = @as(u32, @intCast(p.height)) -| bar;
    const side = geometry.max_side;
    return Geometry.fromLogical(std.math.clamp(cw, 1, side), std.math.clamp(ch, 1, side - bar), .one) catch unreachable;
}

/// Rows of our title bar above the content (none when the compositor decorates).
fn barHeight(w: *const Window) u32 {
    return if (w.decorations == .client and !w.state.fullscreen) title_bar else 0;
}

fn sendMinSize(w: *Window) connection.SendError!void {
    try w.conn.request(w.toplevel.?, .set_min_size, .{ .width = min_width, .height = @intCast(min_height + w.barHeight()) });
}

fn sendTitle(w: *Window, title: []const u8) connection.SendError!void {
    var buf: [max_title + 1]u8 = undefined;
    var n = std.mem.indexOfScalar(u8, title, 0) orelse title.len;
    if (n > max_title) {
        n = max_title;
        // Back to the start of a character.
        while (n > 0 and title[n] & 0xc0 == 0x80) n -= 1;
    }
    @memcpy(buf[0..n], title[0..n]);
    buf[n] = 0;
    try w.conn.request(w.toplevel.?, .set_title, .{ .title = buf[0..n :0] });
}

/// A frame's memory, shared with the compositor.
const Buffer = struct {
    id: Id(protocol.wl_buffer),
    memory: []align(std.heap.page_size_min) u8,
    width: u32,
    height: u32,
    /// The compositor reads it until it sends `release`.
    busy: bool = false,

    fn pixels(b: *const Buffer) []u32 {
        const p: [*]u32 = @ptrCast(b.memory.ptr);
        return p[0 .. @as(usize, b.width) * b.height];
    }

    fn unmap(b: *const Buffer) void {
        _ = linux.munmap(b.memory.ptr, b.memory.len);
    }
};

/// A free buffer of `width` × `height`, made when none is.
fn takeBuffer(w: *Window, width: u32, height: u32) Platform.PresentError!*Buffer {
    var empty: ?usize = null;
    for (&w.buffers, 0..) |*slot, i| {
        if (slot.*) |*b| {
            if (b.busy) continue;
            if (b.width == width and b.height == height) return b;
            // Free and of an old size: gone.
            w.conn.request(b.id, .destroy, .{}) catch return error.Disconnected;
            b.unmap();
            slot.* = null;
        }
        if (empty == null) empty = i;
    }
    // Every buffer is still the compositor's: it has not shown the last frames yet.
    const i = empty orelse return error.FrameNotReady;
    w.buffers[i] = try w.makeBuffer(width, height);
    return &w.buffers[i].?;
}

fn makeBuffer(w: *Window, width: u32, height: u32) Platform.PresentError!Buffer {
    const c = &w.conn;
    const size = @as(usize, width) * height * 4;
    const rc = linux.memfd_create("bayerz-frame", linux.MFD.CLOEXEC);
    if (linux.errno(rc) != .SUCCESS) return error.OutOfMemory;
    const fd: linux.fd_t = @intCast(rc);
    defer _ = linux.close(fd);
    if (linux.errno(linux.ftruncate(fd, @intCast(size))) != .SUCCESS) return error.OutOfMemory;
    const addr = linux.mmap(null, size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0);
    if (linux.errno(addr) != .SUCCESS) return error.OutOfMemory;
    const memory: []align(std.heap.page_size_min) u8 = @as([*]align(std.heap.page_size_min) u8, @ptrFromInt(addr))[0..size];
    errdefer _ = linux.munmap(memory.ptr, memory.len);

    const pool = c.create(protocol.wl_shm_pool, c.versionOf(w.shm.?)) catch return error.OutOfMemory;
    c.request(w.shm.?, .create_pool, .{ .id = pool, .fd = .{ .raw = fd }, .size = @intCast(size) }) catch return error.Disconnected;
    const buffer = c.create(protocol.wl_buffer, 1) catch return error.OutOfMemory;
    c.request(pool.id, .create_buffer, .{
        .id = buffer,
        .offset = 0,
        .width = @intCast(width),
        .height = @intCast(height),
        .stride = @intCast(width * 4),
        .format = @backingInt(protocol.wl_shm.Format.argb8888),
    }) catch return error.Disconnected;
    // The buffer keeps the memory; the pool is not needed after it.
    c.request(pool.id, .destroy, .{}) catch return error.Disconnected;
    return .{ .id = buffer.id, .memory = memory, .width = width, .height = height };
}

/// Colours of our title bar: the theme's dark grey.
const bar_colours = struct {
    const background: u32 = 0xff2d2d2d;
    const edge: u32 = 0xff1a1a1a;
    const glyph_active: u32 = 0xffc8c8c8;
    const glyph_inactive: u32 = 0xff7a7a7a;
};

/// The title bar: minimise, maximise and close at the right, flat greys. The title's text
/// waits for the font.
fn drawTitleBar(px: []u32, width: u32, height: u32, active: bool) void {
    @memset(px[0 .. @as(usize, width) * height], bar_colours.background);
    @memset(px[@as(usize, width) * (height - 1) ..][0..width], bar_colours.edge);
    const glyph = if (active) bar_colours.glyph_active else bar_colours.glyph_inactive;
    const cy: i64 = height / 2;
    var k: u32 = 0;
    while (k < 3) : (k += 1) {
        if (width < (k + 1) * height) break;
        const cx: i64 = width - k * height - height / 2;
        var i: i64 = -5;
        while (i <= 5) : (i += 1) switch (k) {
            0 => { // close
                plot(px, width, height, cx + i, cy + i, glyph);
                plot(px, width, height, cx + i, cy - i, glyph);
            },
            1 => { // maximise
                plot(px, width, height, cx + i, cy - 5, glyph);
                plot(px, width, height, cx + i, cy + 5, glyph);
                plot(px, width, height, cx - 5, cy + i, glyph);
                plot(px, width, height, cx + 5, cy + i, glyph);
            },
            else => plot(px, width, height, cx + i, cy + 4, glyph), // minimise
        };
    }
}

fn plot(px: []u32, width: u32, height: u32, x: i64, y: i64, colour: u32) void {
    if (x < 0 or y < 0 or x >= width or y >= height) return;
    px[@as(usize, @intCast(y)) * width + @as(usize, @intCast(x))] = colour;
}

/// Events waiting to be handed out, in order. Each message from the compositor makes one at
/// most, and none is read while the queue is full, so none is lost.
const Queue = struct {
    items: [capacity]Event = undefined,
    head: usize = 0,
    len: usize = 0,

    const capacity = 256;

    fn push(q: *Queue, e: Event) void {
        std.debug.assert(q.len < capacity and e.valid());
        q.items[(q.head + q.len) % capacity] = e;
        q.len += 1;
    }

    fn take(q: *Queue, out: []Event) []Event {
        const n = @min(out.len, q.len);
        for (out[0..n], 0..) |*e, i| e.* = q.items[(q.head + i) % capacity];
        q.head = (q.head + n) % capacity;
        q.len -= n;
        return out[0..n];
    }
};

const vtable: Platform.VTable = .{
    .geometry = geometryOf,
    .now = nowOf,
    .wait = wait,
    .wake = wake,
    .present = present,
    .setCursor = setCursor,
    .setTitle = setTitle,
    .setClipboard = setClipboard,
    .readClipboard = readClipboard,
};

fn cast(ptr: *anyopaque) *Window {
    return @ptrCast(@alignCast(ptr));
}

fn geometryOf(ptr: *anyopaque) Geometry {
    return cast(ptr).geo;
}

fn now(_: *const Window) u64 {
    var ts: linux.timespec = undefined;
    _ = linux.clock_gettime(.MONOTONIC, &ts);
    return @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
}

fn nowOf(ptr: *anyopaque) u64 {
    return now(cast(ptr));
}

fn lose(w: *Window, err: anyerror) error{Disconnected} {
    if (w.last_error == null) w.last_error = err;
    w.conn.broken = true;
    return error.Disconnected;
}

fn wait(ptr: *anyopaque, out: []Event, timeout: ?u64) Platform.WaitError!Platform.Batch {
    const w = cast(ptr);
    const deadline: ?u64 = if (timeout) |t| now(w) +| t else null;
    while (true) {
        _ = w.dispatch() catch |err| return w.lose(err);
        const woken = w.woken.swap(false, .acq_rel);
        if (w.queue.len > 0 or woken) return .{ .events = w.queue.take(out), .woken = woken };
        const left: ?u64 = if (deadline) |d| d -| now(w) else null;
        if (left) |l| if (l == 0) return .{ .events = out[0..0], .woken = false };
        w.block(left) catch |err| return w.lose(err);
    }
}

fn wake(ptr: *anyopaque) void {
    const w = cast(ptr);
    w.woken.store(true, .release);
    const one: u64 = 1;
    _ = linux.write(w.wake_fd, std.mem.asBytes(&one), 8);
}

fn present(ptr: *anyopaque, frame: Platform.Frame) Platform.PresentError!void {
    const w = cast(ptr);
    if (w.conn.broken) return error.Disconnected;
    if (w.awaiting_ready) return error.FrameNotReady;
    try frame.check(w.geo.physical);
    const bar = w.barHeight();
    const b = try w.takeBuffer(frame.width, frame.height + bar);
    const px = b.pixels();
    if (bar > 0) drawTitleBar(px, b.width, bar, w.state.activated);
    for (0..frame.height) |y| {
        @memcpy(px[(bar + y) * b.width ..][0..frame.width], frame.pixels[y * frame.stride ..][0..frame.width]);
    }
    w.show(b) catch |err| return w.lose(err);
}

fn show(w: *Window, b: *Buffer) (connection.SendError || objects.Error)!void {
    const c = &w.conn;
    const s = w.surface.?;
    try c.request(s, .attach, .{ .buffer = b.id, .x = 0, .y = 0 });
    try c.request(s, .damage_buffer, .{ .x = 0, .y = 0, .width = @intCast(b.width), .height = @intCast(b.height) });
    const cb = try c.create(protocol.wl_callback, 1);
    try c.request(s, .frame, .{ .callback = cb });
    try c.request(s, .commit, .{});
    try c.flush();
    b.busy = true;
    w.frame_callback = cb.id;
    w.awaiting_ready = true;
}

fn setCursor(ptr: *anyopaque, cursor: Platform.Cursor) void {
    // Shown once there is a pointer to show it on.
    cast(ptr).cursor = cursor;
}

fn setTitle(ptr: *anyopaque, title: []const u8) error{InvalidText}!void {
    const w = cast(ptr);
    try text.checkOwn(title);
    // A lost connection is reported by the next `wait`.
    w.sendTitle(title) catch {};
    w.conn.flush() catch {};
}

fn setClipboard(_: *anyopaque, bytes: []const u8) Platform.ClipboardError!void {
    try text.checkOwn(bytes);
    return error.NoClipboard;
}

fn readClipboard(_: *anyopaque, _: Allocator) Platform.ClipboardError!?[]u8 {
    return error.NoClipboard;
}
