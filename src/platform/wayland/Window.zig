//! A Bayerz window on Wayland: an xdg-shell toplevel shown from shared-memory buffers, paced
//! by frame callbacks. The UI draws its own bar (`Platform.Chrome`); around the content a
//! margin to resize from, with a soft shadow, and the content's corners rounded (none of it
//! when maximised, tiled or fullscreen, or when the compositor insists on decorating). Input comes
//! from the first seat: pointer, scroll and pinch, keyboard through its XKB keymap (repeat
//! made here), cursor shapes (cursor-shape-v1) and the clipboard (wl_data_device). Buffers
//! are drawn at the scale the compositor prefers, a fraction too (fractional-scale-v1, shown
//! through a viewport), else at the integer scale of the outputs the window is on. Frames made on the GPU may come as dma-buf buffers instead (linux-dmabuf), when
//! the compositor takes them from that GPU.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = @import("bz_core").linux;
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
const Scale = geometry.Scale;
const C = connection.Core;
const Id = wire.Id;
const Mode = protocol.zxdg_toplevel_decoration_v1.Mode;
const Keyboard = @import("keyboard.zig").Keyboard;
const Clipboard = @import("clipboard.zig").Clipboard;
const dmabuf = @import("dmabuf.zig");
const native = @import("builtin").cpu.arch.endian();
const corners = @import("bz_kernels").window;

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
seat: ?Id(protocol.wl_seat) = null,
data_manager: ?Id(protocol.wl_data_device_manager) = null,
cursor_manager: ?Id(protocol.wp_cursor_shape_manager_v1) = null,
gestures: ?Id(protocol.zwp_pointer_gestures_v1) = null,
dmabuf_manager: ?Id(protocol.zwp_linux_dmabuf_v1) = null,
dmabuf_feedback: ?Id(protocol.zwp_linux_dmabuf_feedback_v1) = null,
fractional_manager: ?Id(protocol.wp_fractional_scale_manager_v1) = null,
viewporter: ?Id(protocol.wp_viewporter) = null,
/// Where the compositor takes dma-buf buffers from.
feedback: dmabuf.Feedback = .{},

surface: ?Id(protocol.wl_surface) = null,
xdg_surface: ?Id(protocol.xdg_surface) = null,
toplevel: ?Id(protocol.xdg_toplevel) = null,
decoration: ?Id(protocol.zxdg_toplevel_decoration_v1) = null,
/// Both or neither: a fraction is shown only through the viewport.
fractional: ?Id(protocol.wp_fractional_scale_v1) = null,
viewport: ?Id(protocol.wp_viewport) = null,

/// The content's geometry: what the UI draws.
geo: Geometry,
/// The content's size in logical pixels, as configured (`geo` may clamp it).
size: [2]u32 = .{ 0, 0 },
scale: Scale = .one,
/// The scale the surface was last told its buffers have.
buffer_scale: u32 = 1,
/// The compositor's preferred buffer scale (`wl_surface` 6): when it sends one, it decides.
preferred_scale: ?u32 = null,
/// The scale fractional-scale-v1 asks for: over every other.
fractional_scale: ?Scale = null,
/// The surface's size the viewport was last told (none: the buffer's own).
destination: ?[2]u32 = null,
outputs: [max_outputs]?Output = @splat(null),
decorations: Decorations,
state: States = .{},
/// Set by the first `xdg_surface.configure`: frames may be shown from then on.
configured: bool = false,
pending: Pending,

frame_callback: ?Id(protocol.wl_callback) = null,
awaiting_ready: bool = false,
buffers: [max_buffers]?Buffer = @splat(null),
/// Buffers of the GPU's memory, made by the caller and lent to the compositor.
dmabufs: [max_buffers]?External = @splat(null),
/// The dma-buf buffer being made, waiting for the compositor's answer.
import: ?Import = null,
queue: Queue = .{},
cursor: Platform.Cursor = .default,
sync_done: ?Id(protocol.wl_callback) = null,
/// Why the connection was lost, when it was.
last_error: ?anyerror = null,

pointer: Pointer = .{},
keyboard_id: ?Id(protocol.wl_keyboard) = null,
keyboard: Keyboard = .{},
has_focus: bool = false,
/// The latest input event's serial (key, button, focus): what the compositor checks a
/// move, a resize or a new clipboard against.
input_serial: u32 = 0,
clipboard: Clipboard = .{},
/// The UI's bar.
chrome: Platform.Chrome = .{},

pub const Options = struct {
    title: []const u8 = "Bayerz",
    app_id: [:0]const u8 = "bayerz",
    /// Logical size when the compositor leaves the choice to us.
    width: u32 = 1280,
    height: u32 = 800,
    /// Asks the compositor to draw its title bar (the UI's bar then has no window buttons).
    system_bar: bool = false,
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
/// Longest title sent, in bytes (cut at a character).
pub const max_title = 1024;
/// The band around the content that resizes the window and holds its shadow, in logical
/// pixels.
pub const resize_margin = 8;
/// The content's corners' radius, in logical pixels.
pub const corner_radius = 4;
/// Two presses on the UI's bar this close together maximise.
pub const double_click_ns = 400 * std.time.ns_per_ms;
/// Most events one message from the compositor makes (a key: the key and its text).
const max_per_message = 2;
/// Buffers alive at once: one shown, one on its way, one being drawn, one spare.
pub const max_buffers = 4;
/// Outputs followed; more screens than this are not bound, and their scale is not known.
pub const max_outputs = 16;
/// The largest integer scale (`geometry.Scale.max`).
pub const max_scale = geometry.Scale.max / 120;

/// A screen: its scale, and whether the window is on it.
const Output = struct {
    id: Id(protocol.wl_output),
    /// The registry's name for it, which its removal names.
    name: u32,
    scale: u32 = 1,
    /// Sent before `done`, which applies it.
    pending: u32 = 1,
    entered: bool = false,
};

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
        w.releaseInput();
        if (w.fractional) |f| c.request(f, .destroy, .{}) catch {};
        if (w.viewport) |v| c.request(v, .destroy, .{}) catch {};
        if (w.decoration) |d| c.request(d, .destroy, .{}) catch {};
        if (w.toplevel) |t| c.request(t, .destroy, .{}) catch {};
        if (w.xdg_surface) |s| c.request(s, .destroy, .{}) catch {};
        if (w.surface) |s| c.request(s, .destroy, .{}) catch {};
        for (w.outputs) |slot| if (slot) |o| if (c.versionOf(o.id) >= 3) c.request(o.id, .release, .{}) catch {};
        for (&w.buffers) |*slot| if (slot.*) |b| c.request(b.id, .destroy, .{}) catch {};
        for (w.dmabufs) |slot| if (slot) |b| c.request(b.id, .destroy, .{}) catch {};
        if (w.import) |i| c.request(i.params, .destroy, .{}) catch {};
        if (w.dmabuf_feedback) |f| c.request(f, .destroy, .{}) catch {};
        if (w.dmabuf_manager) |m| c.request(m, .destroy, .{}) catch {};
        if (w.fractional_manager) |m| c.request(m, .destroy, .{}) catch {};
        if (w.viewporter) |m| c.request(m, .destroy, .{}) catch {};
        if (w.decoration_manager) |m| c.request(m, .destroy, .{}) catch {};
        if (w.wm_base) |m| c.request(m, .destroy, .{}) catch {};
        if (w.shm) |s| if (c.versionOf(s) >= 2) c.request(s, .release, .{}) catch {};
        c.flush() catch {};
    }
    for (&w.buffers) |*slot| if (slot.*) |b| b.unmap();
    w.clipboard.deinit(w.gpa);
    w.keyboard.deinit(w.gpa);
    _ = linux.close(w.wake_fd);
    c.deinit();
}

/// Ends the seat's objects; the requests are only queued.
fn releaseInput(w: *Window) void {
    const c = &w.conn;
    w.dropPointer();
    w.dropKeyboard();
    w.clipboard.release(c);
    if (w.gestures) |g| if (c.versionOf(g) >= 2) c.request(g, .release, .{}) catch {};
    if (w.cursor_manager) |m| c.request(m, .destroy, .{}) catch {};
    if (w.seat) |s| if (c.versionOf(s) >= 5) c.request(s, .release, .{}) catch {};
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
    if (w.dmabuf_manager) |m| {
        const f = try c.create(protocol.zwp_linux_dmabuf_feedback_v1, c.versionOf(m));
        try c.request(m, .get_default_feedback, .{ .id = f });
        w.dmabuf_feedback = f.id;
    }
    // The binds' first events (shm's formats, the dma-buf feedback) come before this answer.
    try w.roundtrip(deadline);
    if (!w.argb8888) return error.NoPixelFormat;
    try w.makeDataDevice();

    const surface = try c.create(protocol.wl_surface, c.versionOf(w.compositor.?));
    try c.request(w.compositor.?, .create_surface, .{ .id = surface });
    w.surface = surface.id;
    if (w.fractional_manager) |m| if (w.viewporter) |vp| {
        const v = try c.create(protocol.wp_viewport, 1);
        try c.request(vp, .get_viewport, .{ .id = v, .surface = surface.id });
        w.viewport = v.id;
        const f = try c.create(protocol.wp_fractional_scale_v1, 1);
        try c.request(m, .get_fractional_scale, .{ .id = f, .surface = surface.id });
        w.fractional = f.id;
    };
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
        const system = w.options.system_bar;
        try c.request(d.id, .set_mode, .{ .mode = @backingInt(if (system) Mode.server_side else Mode.client_side) });
        w.decoration = d.id;
        w.pending.decorations = if (system) .server else .client;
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
    while (w.queue.len + max_per_message <= Queue.capacity) {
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
/// Clipboard text still being written to other programs goes on meanwhile.
fn block(w: *Window, timeout: ?u64) connection.SendError!void {
    try w.conn.flush();
    var fds: [2 + Clipboard.max_writes]linux.pollfd = undefined;
    fds[0] = .{ .fd = w.conn.fd, .events = linux.POLL.IN, .revents = 0 };
    fds[1] = .{ .fd = w.wake_fd, .events = linux.POLL.IN, .revents = 0 };
    const n = 2 + w.clipboard.pollFds(fds[2..]);
    var ts: linux.timespec = undefined;
    if (timeout) |t| ts = .{ .sec = @intCast(@min(t / std.time.ns_per_s, std.math.maxInt(i32))), .nsec = @intCast(t % std.time.ns_per_s) };
    const rc = linux.ppoll(&fds, n, if (timeout != null) &ts else null, null);
    switch (linux.errno(rc)) {
        .SUCCESS, .INTR => {},
        else => return error.SystemResources,
    }
    if (fds[1].revents & linux.POLL.IN != 0) {
        var count: u64 = 0;
        _ = linux.read(w.wake_fd, std.mem.asBytes(&count), 8);
    }
    w.clipboard.write(w.gpa, fds[2..n]);
}

fn handle(w: *Window, m: C.Message) OpenError!void {
    const c = &w.conn;
    switch (m.event) {
        .wl_registry => |e| switch (e) {
            .global => |g| try w.onGlobal(g.name, g.interface, g.version),
            // Losing one of ours is losing the window; the requests that follow will say so.
            // A screen unplugged takes its scale away.
            .global_remove => |g| w.removeOutput(g.name),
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
        .wl_buffer => {
            for (&w.buffers) |*slot| if (slot.*) |*b| if (b.id.raw() == m.object) {
                b.busy = false;
            };
            for (&w.dmabufs) |*slot| if (slot.*) |*b| if (b.id.raw() == m.object) {
                b.busy = false;
            };
        },
        .zwp_linux_dmabuf_feedback_v1 => |e| switch (e) {
            .format_table => |a| {
                defer _ = linux.close(a.fd.raw);
                w.feedback.onTableFd(a.fd.raw, a.size);
            },
            .main_device => |a| w.feedback.onMainDevice(a.device),
            .tranche_target_device => |a| w.feedback.onTrancheDevice(a.device),
            .tranche_formats => |a| w.feedback.onTrancheFormats(a.indices),
            .tranche_flags => {},
            .tranche_done => w.feedback.onTrancheDone(),
            .done => w.feedback.onDone(),
        },
        .zwp_linux_buffer_params_v1 => |e| {
            const mine = if (w.import) |i| i.params.raw() == m.object and i.result == .waiting else false;
            switch (e) {
                .created => |a| if (mine) {
                    w.import.?.result = .{ .created = a.buffer.id };
                } else try c.request(a.buffer.id, .destroy, .{}),
                .failed => if (mine) {
                    w.import.?.result = .failed;
                },
            }
        },
        // Versions 4 on send the feedback instead.
        .zwp_linux_dmabuf_v1 => {},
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
        .wl_seat => |e| switch (e) {
            .capabilities => |cap| try w.onCapabilities(cap.capabilities),
            .name => {},
        },
        // A pointer or keyboard given up (one a seat older than 3 cannot release) may still
        // speak: only the current one is heard.
        .wl_pointer => |e| if (current(w.pointer.id, m.object)) try w.onPointer(e),
        .wl_keyboard => |e| if (current(w.keyboard_id, m.object)) try w.onKeyboard(e) else C.closeEventFds(m.event),
        .zwp_pointer_gesture_pinch_v1 => |e| if (current(w.pointer.pinch, m.object)) w.onPinch(e),
        .zwp_pointer_gesture_hold_v1 => |e| if (current(w.pointer.hold, m.object)) switch (e) {
            .begin => |a| if (w.isOurs(a.surface)) w.push(.hold),
            .end => {},
        },
        .wl_data_device => |e| try w.clipboard.onDevice(c, e),
        .wl_data_offer => |e| w.clipboard.onOffer(m.object, e),
        .wl_data_source => |e| try w.clipboard.onSource(w.gpa, c, m.object, e),
        .wl_surface => |e| switch (e) {
            .enter => |a| w.enterOutput(a.output, true),
            .leave => |a| w.enterOutput(a.output, false),
            .preferred_buffer_scale => |a| if (a.factor > 0) {
                w.preferred_scale = @min(@as(u32, @intCast(a.factor)), max_scale);
                w.updateScale();
            },
            .preferred_buffer_transform => {},
        },
        .wl_output => |e| w.onOutput(m.object, e),
        .wp_fractional_scale_v1 => |e| if (e.preferred_scale.scale > 0) {
            w.fractional_scale = .{ .per120 = std.math.clamp(e.preferred_scale.scale, Scale.min, Scale.max) };
            w.updateScale();
        },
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
    } else if (w.seat == null and eql(u8, interface, protocol.wl_seat.name)) {
        // One seat: a second keyboard and mouse are rare enough to wait.
        w.seat = try c.bind(w.registry, protocol.wl_seat, name, version);
        if (w.toplevel != null) try w.makeDataDevice();
    } else if (w.data_manager == null and eql(u8, interface, protocol.wl_data_device_manager.name)) {
        w.data_manager = try c.bind(w.registry, protocol.wl_data_device_manager, name, version);
        if (w.toplevel != null) try w.makeDataDevice();
    } else if (w.cursor_manager == null and eql(u8, interface, protocol.wp_cursor_shape_manager_v1.name)) {
        w.cursor_manager = try c.bind(w.registry, protocol.wp_cursor_shape_manager_v1, name, version);
    } else if (w.gestures == null and eql(u8, interface, protocol.zwp_pointer_gestures_v1.name)) {
        w.gestures = try c.bind(w.registry, protocol.zwp_pointer_gestures_v1, name, version);
    } else if (w.dmabuf_manager == null and eql(u8, interface, protocol.zwp_linux_dmabuf_v1.name)) {
        // Version 4 tells which devices it takes buffers from; earlier ones do not.
        if (version >= 4 and w.toplevel == null) w.dmabuf_manager = try c.bind(w.registry, protocol.zwp_linux_dmabuf_v1, name, version);
    } else if (w.fractional_manager == null and eql(u8, interface, protocol.wp_fractional_scale_manager_v1.name)) {
        if (w.surface == null) w.fractional_manager = try c.bind(w.registry, protocol.wp_fractional_scale_manager_v1, name, version);
    } else if (w.viewporter == null and eql(u8, interface, protocol.wp_viewporter.name)) {
        if (w.surface == null) w.viewporter = try c.bind(w.registry, protocol.wp_viewporter, name, version);
    } else if (eql(u8, interface, protocol.wl_output.name)) {
        for (&w.outputs) |*slot| if (slot.* == null) {
            // Bound first: the slot stays empty if that fails.
            const id = try c.bind(w.registry, protocol.wl_output, name, version);
            slot.* = .{ .id = id, .name = name };
            return;
        };
    }
}

fn onOutput(w: *Window, object: u32, e: protocol.wl_output.Event) void {
    const o = w.outputOf(object) orelse return;
    switch (e) {
        .scale => |a| if (a.factor > 0) {
            o.pending = @min(@as(u32, @intCast(a.factor)), max_scale);
        },
        .done => {
            o.scale = o.pending;
            w.updateScale();
        },
        .geometry, .mode, .name, .description => {},
    }
}

fn outputOf(w: *Window, object: u32) ?*Output {
    for (&w.outputs) |*slot| if (slot.*) |*o| if (o.id.raw() == object) return o;
    return null;
}

fn enterOutput(w: *Window, output: Id(protocol.wl_output), entered: bool) void {
    const o = w.outputOf(output.raw()) orelse return;
    o.entered = entered;
    w.updateScale();
}

fn removeOutput(w: *Window, name: u32) void {
    const c = &w.conn;
    for (&w.outputs) |*slot| if (slot.*) |o| if (o.name == name) {
        if (c.versionOf(o.id) >= 3) c.request(o.id, .release, .{}) catch {};
        slot.* = null;
        w.updateScale();
        return;
    };
}

/// The compositor's preferred scale, else the largest of the outputs the window is on (sharp
/// on each), else the one it had.
fn wantedScale(w: *const Window) Scale {
    if (w.fractional_scale) |s| return s;
    if (w.preferred_scale) |s| return .integer(s);
    var best: u32 = 0;
    for (w.outputs) |slot| if (slot) |o| if (o.entered) {
        best = @max(best, o.scale);
    };
    return if (best == 0) w.scale else .integer(best);
}

/// A new scale changes the content's physical size: the UI hears it once the window is up.
fn updateScale(w: *Window) void {
    const s = w.wantedScale();
    if (s.per120 == w.scale.per120) return;
    w.scale = s;
    if (!w.configured) return;
    w.geo = w.sized();
    w.push(.{ .scale = w.geo });
}

fn makeDataDevice(w: *Window) OpenError!void {
    const c = &w.conn;
    if (w.clipboard.device != null) return;
    const seat = w.seat orelse return;
    const m = w.data_manager orelse return;
    const d = try c.create(protocol.wl_data_device, c.versionOf(m));
    try c.request(m, .get_data_device, .{ .id = d, .seat = seat });
    w.clipboard.device = d.id;
}

fn onCapabilities(w: *Window, caps: u32) OpenError!void {
    const c = &w.conn;
    const seat = w.seat.?;
    const Cap = protocol.wl_seat.Capability;
    if (caps & Cap.pointer != 0 and w.pointer.id == null) {
        const p = try c.create(protocol.wl_pointer, c.versionOf(seat));
        try c.request(seat, .get_pointer, .{ .id = p });
        w.pointer = .{ .id = p.id };
        if (w.cursor_manager) |m| {
            const d = try c.create(protocol.wp_cursor_shape_device_v1, c.versionOf(m));
            try c.request(m, .get_pointer, .{ .id = d, .pointer = p.id });
            w.pointer.shape_device = d.id;
        }
        if (w.gestures) |g| {
            const pinch = try c.create(protocol.zwp_pointer_gesture_pinch_v1, c.versionOf(g));
            try c.request(g, .get_pinch_gesture, .{ .id = pinch, .pointer = p.id });
            w.pointer.pinch = pinch.id;
            if (c.versionOf(g) >= 3) {
                const hold = try c.create(protocol.zwp_pointer_gesture_hold_v1, c.versionOf(g));
                try c.request(g, .get_hold_gesture, .{ .id = hold, .pointer = p.id });
                w.pointer.hold = hold.id;
            }
        }
    } else if (caps & Cap.pointer == 0 and w.pointer.id != null) {
        w.leaveContent();
        w.dropPointer();
    }
    if (caps & Cap.keyboard != 0 and w.keyboard_id == null) {
        const k = try c.create(protocol.wl_keyboard, c.versionOf(seat));
        try c.request(seat, .get_keyboard, .{ .id = k });
        w.keyboard_id = k.id;
    } else if (caps & Cap.keyboard == 0 and w.keyboard_id != null) {
        if (w.keyboard.held != null or w.has_focus) w.loseFocus();
        w.dropKeyboard();
    }
}

fn current(id: anytype, object: u32) bool {
    return if (id) |i| i.raw() == object else false;
}

fn dropPointer(w: *Window) void {
    const c = &w.conn;
    if (w.pointer.pinch) |p| c.request(p, .destroy, .{}) catch {};
    if (w.pointer.hold) |p| c.request(p, .destroy, .{}) catch {};
    if (w.pointer.shape_device) |d| c.request(d, .destroy, .{}) catch {};
    if (w.pointer.id) |p| if (c.versionOf(p) >= 3) c.request(p, .release, .{}) catch {};
    w.pointer = .{};
}

fn dropKeyboard(w: *Window) void {
    const c = &w.conn;
    if (w.keyboard_id) |k| if (c.versionOf(k) >= 3) c.request(k, .release, .{}) catch {};
    w.keyboard_id = null;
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
    const state_was = w.windowState();
    w.decorations = p.decorations;
    w.state = p.states;
    const old = if (w.configured) w.geo.physical else null;
    w.size = w.contentSize(p);
    w.geo = w.sized();
    try w.conn.request(w.xdg_surface.?, .ack_configure, .{ .serial = serial });
    if (old) |o| {
        if (o.w != w.geo.physical.w or o.h != w.geo.physical.h) w.queue.push(.{ .time = now(w), .kind = .{ .resize = w.geo } });
        const st = w.windowState();
        if (st != state_was) w.queue.push(.{ .time = now(w), .kind = .{ .window_state = st } });
    }
    w.configured = true;
}

/// The content's logical size from a configured window size (0: ours to choose).
fn contentSize(w: *const Window, p: Pending) [2]u32 {
    var cw: u32 = if (w.configured) w.size[0] else w.options.width;
    var ch: u32 = if (w.configured) w.size[1] else w.options.height;
    if (!w.configured) {
        if (p.bounds_width > 0) cw = @min(cw, @as(u32, @intCast(p.bounds_width)));
        if (p.bounds_height > 0) ch = @min(ch, @as(u32, @intCast(p.bounds_height)));
    }
    if (p.width > 0) cw = @intCast(p.width);
    if (p.height > 0) ch = @intCast(p.height);
    return .{ cw, ch };
}

/// The content's geometry at the current scale, its buffer within the largest side.
fn sized(w: *const Window) Geometry {
    const size = w.logicalSize();
    return Geometry.fromLogical(size[0], size[1], w.scale) catch unreachable;
}

/// The content's size in logical pixels.
fn logicalSize(w: *const Window) [2]u32 {
    const side = geometry.max_side * 120 / w.scale.per120;
    // At a scale under one a side of one pixel would round to none.
    const least = std.math.divCeil(u32, 120, w.scale.per120) catch unreachable;
    return .{ std.math.clamp(w.size[0], least, side), std.math.clamp(w.size[1], least, side) };
}

fn windowState(w: *const Window) Platform.WindowState {
    return .{
        .maximized = w.state.maximized,
        .fullscreen = w.state.fullscreen,
        .tiled = w.state.tiled,
        .activated = w.state.activated,
        .system_bar = w.decorations == .server,
    };
}

fn sendMinSize(w: *Window) connection.SendError!void {
    try w.conn.request(w.toplevel.?, .set_min_size, .{ .width = min_width, .height = min_height });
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

/// The pointer: where it is on the surface, where the UI was last told it is, and the scroll
/// of the current frame.
const Pointer = struct {
    id: ?Id(protocol.wl_pointer) = null,
    shape_device: ?Id(protocol.wp_cursor_shape_device_v1) = null,
    pinch: ?Id(protocol.zwp_pointer_gesture_pinch_v1) = null,
    hold: ?Id(protocol.zwp_pointer_gesture_hold_v1) = null,
    /// The latest `enter`'s serial: a cursor is set against it.
    enter_serial: u32 = 0,
    on_surface: bool = false,
    /// Surface coordinates, logical pixels.
    x: f64 = 0,
    y: f64 = 0,
    /// The UI was told the pointer is in its content.
    in_content: bool = false,
    /// Buttons held that went down on the content: the UI keeps the pointer until the last
    /// is released, wherever it goes.
    held: u8 = 0,
    shown: ?Platform.Cursor = null,
    last_bar_click: u64 = 0,
    last_bar_x: f64 = 0,
    last_bar_y: f64 = 0,
    scroll: Scroll = .{},
    pinch_scale: f64 = 1,
    pinching: bool = false,

    const Scroll = struct {
        dx: f64 = 0,
        dy: f64 = 0,
        steps_x: f64 = 0,
        steps_y: f64 = 0,
        source: ?event.ScrollSource = null,
        stop: bool = false,
        inverted: bool = false,
        time: ?u32 = null,
        /// Version 8 sends value120: the older discrete steps are then ignored.
        high_resolution: bool = false,
        any: bool = false,
    };
};

/// What lies under a point of the surface.
const Region = union(enum) {
    content,
    /// The UI's bar where it holds nothing: the window moves from there.
    caption,
    edge: protocol.xdg_toplevel.ResizeEdge,
    /// Past the window (the margin's corners beyond reach, or out of the surface).
    none,
};

/// The band around the content to resize from; none when the window cannot be resized by
/// hand (maximised, fullscreen, tiled) or the compositor decorates.
fn margin(w: *const Window) u32 {
    if (w.decorations == .server or w.state.maximized or w.state.fullscreen or w.state.tiled) return 0;
    return resize_margin;
}

fn regionAt(w: *const Window, x: f64, y: f64) Region {
    const m: f64 = @floatFromInt(w.margin());
    const size = w.logicalSize();
    const cw: f64 = @floatFromInt(size[0]);
    const ch: f64 = @floatFromInt(size[1]);
    const right = m + cw;
    const bottom = m + ch;
    if (x < 0 or y < 0 or x >= right + m or y >= bottom + m) return .none;
    if (x < m or x >= right or y < m or y >= bottom) {
        // Corners reach a little along the sides, as they do elsewhere.
        const corner = m + 16;
        const left = x < corner;
        const rgt = x >= right + m - corner;
        const top = y < corner;
        const bot = y >= bottom + m - corner;
        const Edge = protocol.xdg_toplevel.ResizeEdge;
        const edge: Edge = if (top and left) .top_left else if (top and rgt) .top_right else if (bot and left) .bottom_left else if (bot and rgt) .bottom_right else if (y < m) .top else if (y >= bottom) .bottom else if (x < m) .left else .right;
        return .{ .edge = edge };
    }
    if (w.chrome.isCaption(w.contentPoint(x, y))) return .caption;
    return .content;
}

/// The UI's coordinates of a surface point.
fn contentPoint(w: *const Window, x: f64, y: f64) geometry.Point {
    const m: f64 = @floatFromInt(w.margin());
    return .{ .x = @floatCast(x - m), .y = @floatCast(y - m) };
}

fn isOurs(w: *const Window, surface: Id(protocol.wl_surface)) bool {
    return if (w.surface) |s| s == surface else false;
}

fn push(w: *Window, kind: event.Kind) void {
    w.queue.push(.{ .time = now(w), .kind = kind });
}

/// Tells the UI where the pointer is, or that it left; the cursor follows the region.
fn route(w: *Window) void {
    const p = &w.pointer;
    const region: Region = if (!p.on_surface) .none else if (p.held > 0) .content else w.regionAt(p.x, p.y);
    if (region == .content) {
        const pos = w.contentPoint(p.x, p.y);
        const mods = w.keyboard.modifiers();
        if (p.in_content) {
            w.push(.{ .pointer_motion = .{ .pos = pos, .mods = mods } });
        } else {
            p.in_content = true;
            w.push(.{ .pointer_enter = .{ .pos = pos, .mods = mods } });
        }
        w.showCursor(w.cursor);
    } else {
        w.leaveContent();
        w.showCursor(switch (region) {
            .edge => |e| switch (e) {
                .top, .bottom => .resize_ns,
                .left, .right => .resize_ew,
                .top_left, .bottom_right => .resize_nwse,
                .top_right, .bottom_left => .resize_nesw,
            },
            else => .default,
        });
    }
}

fn leaveContent(w: *Window) void {
    if (!w.pointer.in_content) return;
    w.pointer.in_content = false;
    w.push(.pointer_leave);
}

fn showCursor(w: *Window, cursor: Platform.Cursor) void {
    const p = &w.pointer;
    if (!p.on_surface or p.shown == cursor) return;
    const c = &w.conn;
    const ptr = p.id orelse return;
    if (cursor == .hidden) {
        c.request(ptr, .set_cursor, .{ .serial = p.enter_serial, .surface = null, .hotspot_x = 0, .hotspot_y = 0 }) catch return;
    } else if (p.shape_device) |d| {
        c.request(d, .set_shape, .{ .serial = p.enter_serial, .shape = @backingInt(shapeOf(cursor)) }) catch return;
    } else return; // without cursor-shape-v1 the compositor's cursor stays
    p.shown = cursor;
}

fn shapeOf(cursor: Platform.Cursor) protocol.wp_cursor_shape_device_v1.Shape {
    return switch (cursor) {
        .default, .hidden => .default,
        .pointer => .pointer,
        .text => .text,
        .crosshair => .crosshair,
        .grab => .grab,
        .grabbing => .grabbing,
        .move => .move,
        .resize_ew => .ew_resize,
        .resize_ns => .ns_resize,
        .resize_nwse => .nwse_resize,
        .resize_nesw => .nesw_resize,
        .not_allowed => .not_allowed,
        .progress => .progress,
    };
}

fn buttonOf(code: u32) event.Button {
    return switch (code) {
        0x110 => .left,
        0x111 => .right,
        0x112 => .middle,
        0x113, 0x116 => .back,
        0x114, 0x115 => .forward,
        else => .other,
    };
}

fn onPointer(w: *Window, e: protocol.wl_pointer.Event) OpenError!void {
    const p = &w.pointer;
    switch (e) {
        .enter => |a| {
            if (!w.isOurs(a.surface)) return;
            p.enter_serial = a.serial;
            p.on_surface = true;
            p.shown = null;
            p.x = a.x.toFloat();
            p.y = a.y.toFloat();
            w.route();
        },
        .leave => |a| {
            if (!w.isOurs(a.surface)) return;
            p.on_surface = false;
            p.held = 0;
            p.shown = null;
            w.leaveContent();
        },
        .motion => |a| {
            if (!p.on_surface) return;
            p.x = a.x.toFloat();
            p.y = a.y.toFloat();
            w.route();
        },
        .button => |a| {
            if (!p.on_surface) return;
            w.input_serial = a.serial;
            const pressed = a.state == 1;
            const button = buttonOf(a.button);
            if (p.held > 0 or (pressed and w.regionAt(p.x, p.y) == .content)) {
                if (pressed) {
                    p.held +|= 1;
                } else p.held -|= 1;
                w.push(.{ .pointer_button = .{ .pos = w.contentPoint(p.x, p.y), .button = button, .pressed = pressed, .mods = w.keyboard.modifiers() } });
                // The last button released outside the content: the UI loses the pointer.
                if (p.held == 0 and w.regionAt(p.x, p.y) != .content) w.route();
            } else try w.decorationButton(button, pressed, a.serial);
        },
        .axis => |a| {
            const v = a.value.toFloat();
            switch (@as(protocol.wl_pointer.Axis, @fromBackingInt(a.axis))) {
                .vertical => p.scroll.dy += v,
                .horizontal => p.scroll.dx += v,
                _ => return,
            }
            p.scroll.any = true;
            p.scroll.time = a.time;
            if (w.conn.versionOf(p.id.?) < 5) w.flushScroll();
        },
        .frame => w.flushScroll(),
        .axis_source => |a| p.scroll.source = switch (@as(protocol.wl_pointer.AxisSource, @fromBackingInt(a.source))) {
            .wheel, .wheel_tilt => .wheel,
            .finger => .finger,
            .continuous => .continuous,
            _ => null,
        },
        .axis_stop => |a| {
            p.scroll.stop = true;
            p.scroll.time = a.time;
            p.scroll.any = true;
        },
        .axis_discrete => |a| if (!p.scroll.high_resolution) w.addSteps(a.axis, @floatFromInt(a.discrete)),
        .axis_value120 => |a| {
            if (!p.scroll.high_resolution) {
                p.scroll.steps_x = 0;
                p.scroll.steps_y = 0;
            }
            p.scroll.high_resolution = true;
            w.addSteps(a.axis, @as(f64, @floatFromInt(a.value120)) / 120.0);
        },
        .axis_relative_direction => |a| p.scroll.inverted = a.direction == 1,
    }
}

fn addSteps(w: *Window, axis: u32, steps: f64) void {
    const s = &w.pointer.scroll;
    switch (@as(protocol.wl_pointer.Axis, @fromBackingInt(axis))) {
        .vertical => s.steps_y += steps,
        .horizontal => s.steps_x += steps,
        _ => return,
    }
    s.any = true;
}

/// The scroll of a frame, to the UI when the pointer is on its content.
fn flushScroll(w: *Window) void {
    const p = &w.pointer;
    const s = p.scroll;
    p.scroll = .{};
    if (!s.any or !p.in_content) return;
    const wheel = s.steps_x != 0 or s.steps_y != 0;
    const source = s.source orelse if (wheel) event.ScrollSource.wheel else .continuous;
    const delta: geometry.Point = .{ .x = @floatCast(s.dx), .y = @floatCast(s.dy) };
    const steps: geometry.Point = if (source == .wheel) .{ .x = @floatCast(s.steps_x), .y = @floatCast(s.steps_y) } else .{ .x = 0, .y = 0 };
    // Sums of many large values could overflow f32: such a frame is dropped.
    if (!delta.finite() or !steps.finite()) return;
    w.push(.{ .scroll = .{
        .pos = w.contentPoint(p.x, p.y),
        .delta = delta,
        .steps = steps,
        .source = source,
        .stop = s.stop,
        .inverted = s.inverted,
        .device_ms = s.time,
        .mods = w.keyboard.modifiers(),
    } });
}

fn onPinch(w: *Window, e: protocol.zwp_pointer_gesture_pinch_v1.Event) void {
    const p = &w.pointer;
    switch (e) {
        .begin => |a| {
            p.pinching = w.isOurs(a.surface) and p.in_content;
            p.pinch_scale = 1;
        },
        .update => |a| {
            if (!p.pinching) return;
            const scale = a.scale.toFloat();
            if (!(scale > 0)) return;
            const factor = scale / p.pinch_scale;
            p.pinch_scale = scale;
            if (factor == 1) return;
            w.push(.{ .zoom = .{ .pos = w.contentPoint(p.x, p.y), .factor = @floatCast(factor), .mods = w.keyboard.modifiers() } });
        },
        .end => p.pinching = false,
    }
}

/// A press on the UI's bar where it holds nothing, or on the margin around the content.
fn decorationButton(w: *Window, button: event.Button, pressed: bool, serial: u32) OpenError!void {
    if (!pressed) return;
    const p = &w.pointer;
    const c = &w.conn;
    const top = w.toplevel.?;
    const seat = w.seat.?;
    switch (w.regionAt(p.x, p.y)) {
        .caption => switch (button) {
            .left => {
                const t = now(w);
                const near = @abs(p.x - p.last_bar_x) < 6 and @abs(p.y - p.last_bar_y) < 6;
                if (t -| p.last_bar_click <= double_click_ns and near) {
                    p.last_bar_click = 0;
                    try w.toggleMaximized();
                } else {
                    p.last_bar_click = t;
                    p.last_bar_x = p.x;
                    p.last_bar_y = p.y;
                    try c.request(top, .move, .{ .seat = seat, .serial = serial });
                }
            },
            .right => {
                const m: f64 = @floatFromInt(w.margin());
                try c.request(top, .show_window_menu, .{ .seat = seat, .serial = serial, .x = @intFromFloat(p.x - m), .y = @intFromFloat(p.y - m) });
            },
            else => {},
        },
        .edge => |e| if (button == .left) try c.request(top, .resize, .{ .seat = seat, .serial = serial, .edges = @backingInt(e) }),
        .content, .none => {},
    }
}

fn toggleMaximized(w: *Window) connection.SendError!void {
    const top = w.toplevel.?;
    if (w.state.maximized) try w.conn.request(top, .unset_maximized, .{}) else try w.conn.request(top, .set_maximized, .{});
}

fn onKeyboard(w: *Window, e: protocol.wl_keyboard.Event) OpenError!void {
    const k = &w.keyboard;
    switch (e) {
        .keymap => |a| {
            defer _ = linux.close(a.fd.raw);
            k.setKeymap(w.gpa, a.format, a.fd.raw, a.size);
        },
        .enter => |a| {
            if (!w.isOurs(a.surface)) return;
            w.input_serial = a.serial;
            // Keys already down are not pressed now: nothing is sent for them.
            if (!w.has_focus) {
                w.has_focus = true;
                w.push(.{ .focus = true });
            }
        },
        .leave => |a| if (w.isOurs(a.surface)) w.loseFocus(),
        .key => |a| {
            if (!w.has_focus) return;
            w.input_serial = a.serial;
            const t = k.translate(a.key);
            if (a.state == 1) {
                w.push(.{ .key = .{ .key = t.key, .action = .press, .mods = k.modifiers(), .scancode = a.key } });
                if (t.text) |piece| w.push(.{ .text = piece });
                k.press(a.key, t.repeats, now(w));
            } else if (a.state == 0) {
                k.release(a.key);
                w.push(.{ .key = .{ .key = t.key, .action = .release, .mods = k.modifiers(), .scancode = a.key } });
            }
        },
        .modifiers => |a| k.setModifiers(a.depressed, a.latched, a.locked, a.group),
        .repeat_info => |a| k.setRepeat(a.rate, a.delay),
    }
}

fn loseFocus(w: *Window) void {
    w.keyboard.held = null;
    if (!w.has_focus) return;
    w.has_focus = false;
    w.push(.{ .focus = false });
}

/// The held key's repeat, when due and there is room for it.
fn repeatKey(w: *Window) void {
    if (w.queue.len + max_per_message > Queue.capacity) return;
    const k = &w.keyboard;
    const code = k.due(now(w)) orelse return;
    const t = k.translate(code);
    w.push(.{ .key = .{ .key = t.key, .action = .repeat, .mods = k.modifiers(), .scancode = code } });
    if (t.text) |piece| w.push(.{ .text = piece });
}

/// A frame's memory, shared with the compositor.
const Buffer = struct {
    id: Id(protocol.wl_buffer),
    memory: []align(std.heap.page_size_min) u8,
    width: u32,
    height: u32,
    /// The compositor reads it until it sends `release`.
    busy: bool = false,
    /// The layout its margin was drawn for.
    drawn: ?Layout = null,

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
    .setChrome = setChrome,
    .windowAction = windowAction,
    .windowState = windowStateOf,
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
        w.repeatKey();
        const woken = w.woken.swap(false, .acq_rel);
        if (w.queue.len > 0 or woken) return .{ .events = w.queue.take(out), .woken = woken };
        const t = now(w);
        const left: ?u64 = if (deadline) |d| d -| t else null;
        if (left) |l| if (l == 0) return .{ .events = out[0..0], .woken = false };
        // A held key wakes the wait when it repeats.
        var sleep = left;
        if (w.keyboard.nextRepeat()) |r| sleep = @min(sleep orelse std.math.maxInt(u64), r -| t);
        w.block(sleep) catch |err| return w.lose(err);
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
    const l = w.layout();
    const b = try w.takeBuffer(l.width, l.height);
    const px = b.pixels();
    // The margin is never written by the content: drawn once per buffer and layout.
    if (!std.meta.eql(b.drawn, l)) {
        l.drawDecor(px, l.width);
        b.drawn = l;
    }
    for (0..frame.height) |y| {
        @memcpy(px[(l.y + y) * l.width + l.x ..][0..frame.width], frame.pixels[y * frame.stride ..][0..frame.width]);
    }
    l.roundCorners(px, l.width);
    w.show(b.id, l) catch |err| return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        else => w.lose(err),
    };
    b.busy = true;
}

/// Shows buffer `id`, laid out as `l`.
fn show(w: *Window, id: Id(protocol.wl_buffer), l: Layout) (connection.SendError || objects.Error)!void {
    const c = &w.conn;
    const s = w.surface.?;
    // First what may fail for want of memory, before anything is queued.
    const cb = try c.create(protocol.wl_callback, 1);
    if (w.decorations == .client) {
        // The window is the buffer less the margin, in logical pixels.
        const m = w.margin();
        const size = w.logicalSize();
        try c.request(w.xdg_surface.?, .set_window_geometry, .{
            .x = @intCast(m),
            .y = @intCast(m),
            .width = @intCast(size[0]),
            .height = @intCast(size[1]),
        });
    }
    // Through the viewport the buffer's own scale stays one.
    const through: ?Id(protocol.wp_viewport) = if (w.fractional_scale != null) w.viewport else null;
    const scale: u32 = if (through != null) 1 else w.scale.per120 / 120;
    if (w.buffer_scale != scale) try c.request(s, .set_buffer_scale, .{ .scale = @intCast(scale) });
    w.buffer_scale = scale;
    if (through) |v| {
        const size = w.surfaceSize();
        if (!std.meta.eql(w.destination, size)) try c.request(v, .set_destination, .{ .width = @intCast(size[0]), .height = @intCast(size[1]) });
        w.destination = size;
    }
    try c.request(s, .attach, .{ .buffer = id, .x = 0, .y = 0 });
    try c.request(s, .damage_buffer, .{ .x = 0, .y = 0, .width = @intCast(l.width), .height = @intCast(l.height) });
    try c.request(s, .frame, .{ .callback = cb });
    try c.request(s, .commit, .{});
    try c.flush();
    w.frame_callback = cb.id;
    w.awaiting_ready = true;
}

/// How a buffer of the whole surface is laid out now, in physical pixels: the content, and
/// around it the margin to resize from with the window's shadow (none when maximised, tiled,
/// fullscreen or decorated by the compositor).
pub const Layout = struct {
    /// The whole buffer.
    width: u32,
    height: u32,
    /// Where the content, the UI's frame of the window's physical size, starts: the margin.
    x: u32,
    y: u32,
    /// The content's corners' radius (0: square).
    radius: u32,
    /// The shadow is darker around the active window.
    active: bool,
    /// The content's size. At a fraction of a scale the margin past it may be a pixel wider or
    /// narrower than `x`: the whole buffer is what must match the surface.
    content: geometry.PhysicalSize,

    pub fn contentWidth(l: Layout) u32 {
        return l.content.w;
    }

    pub fn contentHeight(l: Layout) u32 {
        return l.content.h;
    }

    /// The pixels outside the content and those of its corner squares, in rows of `stride`:
    /// the shadow, premultiplied black. The content's other pixels are left as they are.
    pub fn drawDecor(l: Layout, px: []u32, stride: u32) void {
        if (l.x == 0) return;
        const cw = l.contentWidth();
        const ch = l.contentHeight();
        const r = l.cornerRadius();
        for (0..l.height) |yi| {
            const y: u32 = @intCast(yi);
            const row = px[yi * stride ..][0..l.width];
            if (y < l.y or y >= l.y + ch) {
                for (row, 0..) |*v, x| v.* = l.shadowAt(@intCast(x), y);
                continue;
            }
            const in_corner = y < l.y + r or y >= l.y + ch - r;
            const left = l.x + if (in_corner) r else 0;
            const right = l.x + cw - if (in_corner) r else 0;
            for (0..left) |x| row[x] = l.shadowAt(@intCast(x), y);
            for (right..l.width) |x| row[x] = l.shadowAt(@intCast(x), y);
        }
    }

    pub fn cornerRadius(l: Layout) u32 {
        return corners.radiusFor(l.radius, l.contentWidth(), l.contentHeight());
    }

    /// What the corners need besides the layout: the content's place in a buffer of rows of
    /// `stride` pixels (`bz_kernels.window`).
    pub fn cornersPush(l: Layout, stride: u32) corners.Push {
        return .{ .offset = l.y * stride + l.x, .stride = stride, .width = l.contentWidth(), .height = l.contentHeight(), .radius = l.radius };
    }

    /// The content's corners rounded over the shadow, in a buffer of rows of `stride` pixels
    /// holding the content.
    pub fn roundCorners(l: Layout, px: []u32, stride: u32) void {
        const p = l.cornersPush(stride);
        const r = l.cornerRadius();
        if (r == 0) return;
        for (0..corners.count(r)) |i| {
            const at = corners.place(@intCast(i), p.width, p.height, r);
            const idx = p.offset + at.y * stride + at.x;
            px[idx] = corners.mix(px[idx], l.shadowAt(l.x + at.x, l.y + at.y), corners.coverage(at.cx, at.cy, r));
        }
    }

    /// The shadow's pixel at (`x`, `y`) of the buffer: it fades over the margin from the
    /// content's rounded edge.
    pub fn shadowAt(l: Layout, x: u32, y: u32) u32 {
        if (l.x == 0) return 0;
        const r: f32 = @floatFromInt(l.cornerRadius());
        const hw = @as(f32, @floatFromInt(l.contentWidth())) / 2;
        const hh = @as(f32, @floatFromInt(l.contentHeight())) / 2;
        const px = @as(f32, @floatFromInt(x)) + 0.5 - @as(f32, @floatFromInt(l.x)) - hw;
        const py = @as(f32, @floatFromInt(y)) + 0.5 - @as(f32, @floatFromInt(l.y)) - hh;
        const qx = @abs(px) - (hw - r);
        const qy = @abs(py) - (hh - r);
        const out = @sqrt(@max(qx, 0) * @max(qx, 0) + @max(qy, 0) * @max(qy, 0));
        const d = out + @min(@max(qx, qy), 0) - r;
        const strength: f32 = if (l.active) shadow_active else shadow_inactive;
        const t = std.math.clamp(d / @as(f32, @floatFromInt(l.x)), 0, 1);
        const a: u32 = @intFromFloat(@round(strength * (1 - t) * (1 - t) * 255));
        return a << 24;
    }
};

/// The shadow's opacity at the content's edge.
pub const shadow_active: f32 = 0.15;
pub const shadow_inactive: f32 = 0.08;

pub fn layout(w: *const Window) Layout {
    const s = w.scale;
    const m: u32 = @intCast(s.toPhysical(w.margin()));
    const p = w.geo.physical;
    const size = w.surfaceSize();
    return .{
        .width = @intCast(s.toPhysical(size[0])),
        .height = @intCast(s.toPhysical(size[1])),
        .x = m,
        .y = m,
        .radius = if (m > 0) @intCast(s.toPhysical(corner_radius)) else 0,
        .active = w.state.activated,
        .content = p,
    };
}

/// The whole surface in logical pixels: the content and the margin around it.
fn surfaceSize(w: *const Window) [2]u32 {
    const size = w.logicalSize();
    const m = 2 * w.margin();
    return .{ size[0] + m, size[1] + m };
}

/// A buffer of another device's memory, shown as it is.
const External = struct {
    id: Id(protocol.wl_buffer),
    width: u32,
    height: u32,
    busy: bool = false,
};

const Import = struct {
    params: Id(protocol.zwp_linux_buffer_params_v1),
    result: union(enum) { waiting, failed, created: Id(protocol.wl_buffer) } = .waiting,
};

/// A dma-buf buffer the compositor took (`importDmabuf`).
pub const Dmabuf = enum(u8) { _ };

/// One plane of linear ARGB8888 (`0xAARRGGBB`, premultiplied): `stride` bytes a row from
/// `offset` of `fd`, which stays the caller's.
pub const DmabufPlane = struct {
    fd: linux.fd_t,
    width: u32,
    height: u32,
    stride: u32,
    offset: u32 = 0,
};

pub const ImportError = error{
    /// The compositor takes no dma-buf from this device (or has not said yet).
    NoDmabuf,
    /// It refused this one.
    Refused,
    /// `max_buffers` are made already.
    TooManyBuffers,
    /// No answer within `Options.patience`.
    NoAnswer,
    /// Events fill the queue: `wait` for them first.
    QueueFull,
    OutOfMemory,
    Disconnected,
};

/// Whether the compositor takes linear ARGB8888 dma-bufs made on the GPU whose DRM nodes are
/// `nodes` (`dev_t`s, primary and render).
pub fn dmabufTakes(w: *const Window, nodes: [2]?u64) bool {
    return w.dmabuf_manager != null and w.feedback.takes(nodes);
}

/// Lends the compositor a buffer of `plane`, waiting for its answer (one round trip).
pub fn importDmabuf(w: *Window, plane: DmabufPlane) ImportError!Dmabuf {
    if (w.conn.broken) return error.Disconnected;
    const manager = w.dmabuf_manager orelse return error.NoDmabuf;
    if (w.feedback.device_count == 0) return error.NoDmabuf;
    const slot = for (w.dmabufs, 0..) |b, i| {
        if (b == null) break i;
    } else return error.TooManyBuffers;
    const c = &w.conn;
    const params = c.create(protocol.zwp_linux_buffer_params_v1, c.versionOf(manager)) catch return error.OutOfMemory;
    w.import = .{ .params = params.id };
    defer {
        c.request(w.import.?.params, .destroy, .{}) catch {};
        c.flush() catch {};
        w.import = null;
    }
    w.sendImport(manager, params, plane) catch |err| return w.lose(err);
    const deadline = now(w) +| w.options.patience;
    while (w.import.?.result == .waiting) {
        if (w.queue.len + max_per_message > Queue.capacity) return error.QueueFull;
        w.pumpUntil(deadline) catch |err| return switch (err) {
            error.NoAnswer => error.NoAnswer,
            error.OutOfMemory => error.OutOfMemory,
            else => w.lose(err),
        };
    }
    const id = switch (w.import.?.result) {
        .created => |id| id,
        else => return error.Refused,
    };
    w.dmabufs[slot] = .{ .id = id, .width = plane.width, .height = plane.height };
    return @fromBackingInt(@intCast(slot));
}

fn sendImport(w: *Window, manager: Id(protocol.zwp_linux_dmabuf_v1), params: wire.NewId(protocol.zwp_linux_buffer_params_v1), plane: DmabufPlane) connection.SendError!void {
    const c = &w.conn;
    try c.request(manager, .create_params, .{ .params_id = params });
    const modifier = dmabuf.modifier_linear;
    try c.request(params.id, .add, .{
        .fd = .{ .raw = plane.fd },
        .plane_idx = 0,
        .offset = plane.offset,
        .stride = plane.stride,
        .modifier_hi = @truncate(modifier >> 32),
        .modifier_lo = @truncate(modifier),
    });
    try c.request(params.id, .create, .{ .width = @intCast(plane.width), .height = @intCast(plane.height), .format = dmabuf.argb8888, .flags = 0 });
    try c.flush();
}

/// The compositor still reads `b`: it must not be written yet.
pub fn dmabufBusy(w: *const Window, b: Dmabuf) bool {
    return w.dmabufs[@backingInt(b)].?.busy;
}

/// Takes `b` back from the compositor (it may still show it until the next frame).
pub fn destroyDmabuf(w: *Window, b: Dmabuf) void {
    const slot = &w.dmabufs[@backingInt(b)];
    if (!w.conn.broken) {
        w.conn.request(slot.*.?.id, .destroy, .{}) catch {};
        w.conn.flush() catch {};
    }
    slot.* = null;
}

/// Shows `b`, which must have the size of `layout()`, the content at its place with its
/// corners rounded and the margin drawn (`Layout.drawDecor`, `Layout.roundCorners` or the
/// same on the device). Same rules as `present`.
pub fn presentDmabuf(w: *Window, b: Dmabuf) Platform.PresentError!void {
    if (w.conn.broken) return error.Disconnected;
    if (w.awaiting_ready) return error.FrameNotReady;
    const e = &w.dmabufs[@backingInt(b)].?;
    if (e.busy) return error.FrameNotReady;
    const l = w.layout();
    if (e.width != l.width or e.height != l.height) return error.FrameSize;
    w.show(e.id, l) catch |err| return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        else => w.lose(err),
    };
    e.busy = true;
}

fn setCursor(ptr: *anyopaque, cursor: Platform.Cursor) void {
    const w = cast(ptr);
    w.cursor = cursor;
    // Shown at once over the content, else when the pointer comes back to it.
    if (w.pointer.in_content) {
        w.showCursor(cursor);
        w.conn.flush() catch {};
    }
}

fn setTitle(ptr: *anyopaque, title: []const u8) error{InvalidText}!void {
    const w = cast(ptr);
    try text.checkOwn(title);
    // A lost connection is reported by the next `wait`.
    w.sendTitle(title) catch {};
    w.conn.flush() catch {};
}

fn setClipboard(ptr: *anyopaque, bytes: []const u8) Platform.ClipboardError!void {
    const w = cast(ptr);
    try text.checkOwn(bytes);
    if (w.conn.broken) return error.Disconnected;
    // The compositor takes a new clipboard only against an input event of ours.
    if (w.data_manager == null or w.clipboard.device == null or w.input_serial == 0) return error.NoClipboard;
    w.clipboard.offer(w.gpa, &w.conn, w.data_manager.?, bytes, w.input_serial) catch |err| return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        else => w.lose(err),
    };
}

fn readClipboard(ptr: *anyopaque, gpa: Allocator) Platform.ClipboardError!?[]u8 {
    const w = cast(ptr);
    if (w.conn.broken) return error.Disconnected;
    if (w.clipboard.device == null) return error.NoClipboard;
    return w.clipboard.read(gpa, &w.conn) catch |err| switch (err) {
        error.OutOfMemory, error.TooLarge => |e| e,
        else => w.lose(err),
    };
}

fn setChrome(ptr: *anyopaque, chrome: *const Platform.Chrome) void {
    const w = cast(ptr);
    w.chrome = chrome.*;
}

fn windowAction(ptr: *anyopaque, action: Platform.Action) void {
    const w = cast(ptr);
    if (w.conn.broken) return;
    // A lost connection is reported by the next `wait`.
    switch (action) {
        .minimize => w.conn.request(w.toplevel.?, .set_minimized, .{}) catch return,
        .toggle_maximize => w.toggleMaximized() catch return,
    }
    w.conn.flush() catch {};
}

fn windowStateOf(ptr: *anyopaque) Platform.WindowState {
    return cast(ptr).windowState();
}
