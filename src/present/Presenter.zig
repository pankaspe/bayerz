//! Shows frames that kernels write: `target` gives the buffer and where the window's content
//! lies in it, the caller records its kernels, `show` runs them and shows the result.
//!
//! - `shm_copy`: a buffer of the content's size in cached host memory, handed to
//!   `Platform.present`, which copies it into the platform's buffer. Works everywhere.
//! - `dmabuf` (Wayland): up to three buffers of the whole surface in device memory, lent to
//!   the compositor. The platform's part (the margin's shadow) is drawn on the CPU and copied
//!   in by the device when it changes; the content is written in place and its corners are
//!   rounded over the shadow by a kernel after the caller's (`bz_kernels.window`). A buffer is written
//!   again only once the compositor released it and its reads have ended (the dma-buf's
//!   fences). Any refusal from the compositor falls back to `shm_copy` for good (`why_not`).

const std = @import("std");
const builtin = @import("builtin");
const linux = @import("bz_core").linux;
const gpu = @import("bz_gpu");
const kernels = @import("bz_kernels");
const platform_mod = @import("bz_platform");
const Platform = platform_mod.Platform;

const Presenter = @This();
const has_wayland = builtin.os.tag == .linux;
const Window = if (has_wayland) platform_mod.wayland.Window else void;
const Layout = if (has_wayland) Window.Layout else void;

pub const Mode = enum { shm_copy, dmabuf };

/// The platform's own object, when there is a faster way through it than `Platform.present`.
pub const Native = union(enum) {
    none,
    wayland: if (has_wayland) *Window else void,

    /// The desktop's own window.
    pub fn of(shown: *platform_mod.desktop.Window) Native {
        return if (has_wayland) .{ .wayland = shown } else .none;
    }
};

pub const Options = struct {
    /// Null: dma-buf when the platform, the device and the compositor allow it.
    mode: ?Mode = null,
};

pub const Error = gpu.Context.Error || Platform.PresentError;

/// Where to write a frame: `width` × `height` pixels (the window's physical size) of
/// `0xAARRGGBB`, premultiplied, from pixel `offset` of `buffer` in rows of `stride` pixels.
pub const Target = struct {
    buffer: gpu.Buffer,
    offset: u32,
    stride: u32,
    width: u32,
    height: u32,
};

/// The last frame's costs, in nanoseconds of the calling thread.
pub const Timing = struct {
    /// Waiting for the compositor's reads of the buffer to end (dma-buf).
    wait: u64 = 0,
    /// Running the recording, to its end.
    gpu: u64 = 0,
    /// Handing the frame over: the copy into the platform's buffer (shared memory), or the
    /// commit alone (dma-buf).
    present: u64 = 0,
};

/// Device buffers lent at once: one shown, one waiting to be, one being written.
pub const slot_count = 3;
/// Rows of a lent buffer are aligned to this many pixels (256 bytes: what AMD's display and
/// texture units require of linear layouts, more than Intel's 64).
pub const stride_align = 64;

const Slot = struct {
    memory: if (has_wayland) gpu.DmaBuf else void,
    buffer: if (has_wayland) Window.Dmabuf else void,
    width: u32,
    height: u32,
    stride: u32,
    /// The layout its margin was drawn for.
    drawn: ?Layout = null,
};

context: *gpu.Context,
platform: Platform,
native: Native,
mode: Mode,
/// Why dma-buf is not used, when it was wanted and is not.
why_not: ?anyerror = null,
copy: ?gpu.Buffer = null,
copy_size: [2]u32 = .{ 0, 0 },
slots: [slot_count]?Slot = @splat(null),
/// The margin drawn on the CPU over the whole surface, for the device to copy and the corners
/// to be rounded over; its rows have the slots' stride.
decor: ?gpu.Buffer = null,
decor_drawn: ?Layout = null,
/// Rounds the corners; set `i` is bound to slot `i` and `decor`.
corners: ?gpu.Kernel = null,
/// Slots whose set points at the current buffers.
bound: [slot_count]bool = @splat(false),
/// The slot `target` gave and `show` shows, and the one shown last.
current: ?usize = null,
shown: ?usize = null,
timing: Timing = .{},

pub fn init(context: *gpu.Context, platform: Platform, native: Native, options: Options) Presenter {
    var p: Presenter = .{ .context = context, .platform = platform, .native = native, .mode = .shm_copy };
    if ((options.mode orelse .dmabuf) == .dmabuf) {
        if (p.dmabufProblem()) |why| p.why_not = why else p.mode = .dmabuf;
    }
    return p;
}

pub fn deinit(p: *Presenter) void {
    p.dropSlots();
    if (p.copy) |*b| b.deinit(p.context);
    if (p.decor) |*b| b.deinit(p.context);
    if (p.corners) |*k| k.deinit(p.context);
    p.* = undefined;
}

fn dmabufProblem(p: *const Presenter) ?anyerror {
    if (!has_wayland) return error.NotWayland;
    const w = switch (p.native) {
        .wayland => |w| w,
        .none => return error.NotWayland,
    };
    if (!p.context.dma_buf) return error.NoDmaBuf;
    if (!w.dmabufTakes(p.context.drm_nodes)) return error.NotThisDevice;
    return null;
}

fn window(p: *const Presenter) *Window {
    return p.native.wayland;
}

fn dropSlots(p: *Presenter) void {
    if (!has_wayland) return;
    for (&p.slots) |*slot| if (slot.*) |*s| {
        p.window().destroyDmabuf(s.buffer);
        s.memory.deinit(p.context);
        slot.* = null;
    };
    p.bound = @splat(false);
    p.current = null;
    p.shown = null;
}

fn fallBack(p: *Presenter, why: anyerror) void {
    p.dropSlots();
    p.mode = .shm_copy;
    p.why_not = why;
}

/// The buffer for the next frame, of the window's current size. `FrameNotReady` while the
/// compositor holds every buffer.
pub fn target(p: *Presenter) Error!Target {
    if (has_wayland and p.mode == .dmabuf) {
        if (try p.dmabufTarget()) |t| return t;
    }
    const size = p.platform.windowGeometry().physical;
    if (p.copy == null or p.copy_size[0] != size.w or p.copy_size[1] != size.h) {
        if (p.copy) |*b| b.deinit(p.context);
        p.copy = null;
        p.copy = try gpu.Buffer.init(p.context, @as(u64, size.w) * size.h * 4, .{ .storage_buffer = true }, .readback);
        p.copy_size = .{ size.w, size.h };
    }
    return .{ .buffer = p.copy.?, .offset = 0, .stride = size.w, .width = size.w, .height = size.h };
}

/// Null when dma-buf was given up on the way.
fn dmabufTarget(p: *Presenter) Error!?Target {
    const w = p.window();
    const l = w.layout();
    // Buffers of another size go (the compositor may show the last one until the next frame:
    // its memory stays the compositor's as long as it needs it).
    for (&p.slots, 0..) |*slot, i| if (slot.*) |*s| if (s.width != l.width or s.height != l.height) {
        w.destroyDmabuf(s.buffer);
        s.memory.deinit(p.context);
        slot.* = null;
        p.bound[i] = false;
    };
    var pick: ?usize = null;
    for (p.slots, 0..) |slot, i| if (slot) |s| if (!w.dmabufBusy(s.buffer)) {
        pick = i;
        break;
    };
    if (pick == null) {
        const free = for (p.slots, 0..) |slot, i| {
            if (slot == null) break i;
        } else return error.FrameNotReady;
        p.slots[free] = p.makeSlot(l) catch |err| switch (err) {
            error.OutOfMemory, error.Disconnected, error.FrameNotReady => |e| return e,
            else => {
                p.fallBack(err);
                return null;
            },
        };
        pick = free;
    }
    const s = &p.slots[pick.?].?;
    const t0 = now();
    awaitReaders(s.memory.fd);
    p.timing.wait = now() - t0;
    if (l.x > 0 and !std.meta.eql(s.drawn, l)) {
        try p.drawDecor(l, s.stride);
        // Before the content: the whole surface, the content's place too.
        var r = try p.context.record();
        errdefer r.deinit();
        try r.copy(p.decor.?, 0, s.memory.view(), 0, p.decor.?.size);
        try r.submit();
        s.drawn = l;
    }
    p.current = pick;
    return .{
        .buffer = s.memory.view(),
        .offset = l.y * s.stride + l.x,
        .stride = s.stride,
        .width = l.contentWidth(),
        .height = l.contentHeight(),
    };
}

fn makeSlot(p: *Presenter, l: Layout) (gpu.Context.Error || Window.ImportError || error{FrameNotReady})!Slot {
    const stride = std.mem.alignForward(u32, l.width, stride_align);
    var memory = try gpu.DmaBuf.init(p.context, @as(u64, stride) * l.height * 4, .{ .storage_buffer = true });
    errdefer memory.deinit(p.context);
    // Transparent until the margin is drawn (none when maximised).
    var r = try p.context.record();
    errdefer r.deinit();
    try r.fill(memory.view(), 0, memory.size, 0);
    try r.submit();
    const buffer = p.window().importDmabuf(.{ .fd = memory.fd, .width = l.width, .height = l.height, .stride = stride * 4 }) catch |err| switch (err) {
        error.QueueFull, error.TooManyBuffers => return error.FrameNotReady,
        else => |e| return e,
    };
    return .{ .memory = memory, .buffer = buffer, .width = l.width, .height = l.height, .stride = stride };
}

/// Runs `r` (the kernels that wrote the target `target` gave) and shows the frame. The
/// recording is spent, whatever happens.
pub fn show(p: *Presenter, r: *gpu.Recording) Error!void {
    errdefer r.deinit();
    if (has_wayland and p.mode == .dmabuf) return p.showDmabuf(r);
    const t0 = now();
    try r.submit();
    const t1 = now();
    const size = p.copy_size;
    try p.platform.present(.{ .width = size[0], .height = size[1], .stride = size[0], .pixels = p.copy.?.items(u32) });
    p.timing.gpu = t1 - t0;
    p.timing.present = now() - t1;
}

fn showDmabuf(p: *Presenter, r: *gpu.Recording) Error!void {
    const w = p.window();
    const s = &p.slots[p.current.?].?;
    const l = w.layout();
    if (l.width != s.width or l.height != s.height) return error.FrameSize;
    const radius = l.cornerRadius();
    if (radius > 0) {
        const k = try p.cornersKernel();
        const i = p.current.?;
        if (!p.bound[i]) {
            try k.bind(p.context, @intCast(i), &.{ s.memory.view(), p.decor.? });
            p.bound[i] = true;
        }
        const push = l.cornersPush(s.stride);
        try r.dispatch(k, @intCast(i), std.mem.asBytes(&push), .{ kernels.groupsFor(kernels.window.count(radius)), 1, 1 });
    }
    const t0 = now();
    try r.submit();
    const t1 = now();
    try w.presentDmabuf(s.buffer);
    p.shown = p.current;
    p.current = null;
    p.timing.gpu = t1 - t0;
    p.timing.present = now() - t1;
}

/// The margin of `l` over the whole surface in `decor`, rows of `stride`, unless it is
/// already.
fn drawDecor(p: *Presenter, l: Layout, stride: u32) gpu.Context.Error!void {
    const bytes = @as(u64, l.height) * stride * 4;
    if (p.decor == null or p.decor.?.size != bytes) {
        if (p.decor) |*b| b.deinit(p.context);
        p.decor = null;
        p.decor_drawn = null;
        p.bound = @splat(false);
        p.decor = try gpu.Buffer.init(p.context, bytes, .{ .storage_buffer = true, .transfer_src = true }, .host);
    }
    if (std.meta.eql(p.decor_drawn, l)) return;
    const px = p.decor.?.items(u32);
    @memset(px, 0);
    l.drawDecor(px, stride);
    p.decor_drawn = l;
}

fn cornersKernel(p: *Presenter) gpu.Context.Error!*gpu.Kernel {
    if (p.corners == null) p.corners = try gpu.Kernel.init(p.context, kernels.spirv.window, .{
        .buffers = 2,
        .push_bytes = @sizeOf(kernels.window.Push),
        .sets = slot_count,
    });
    return &p.corners.?;
}

/// Waits until whatever reads `fd` (the compositor's GPU) has ended, through the dma-buf's
/// own fences. A kernel without that (before Linux 6.0) has nothing to wait for.
fn awaitReaders(fd: linux.fd_t) void {
    const Export = extern struct { flags: u32, fd: i32 };
    var arg: Export = .{ .flags = 2, .fd = -1 }; // DMA_BUF_SYNC_WRITE: every user
    const request = linux.IOCTL.IOWR('b', 2, Export);
    if (linux.errno(linux.ioctl(fd, request, @intFromPtr(&arg))) != .SUCCESS) return;
    defer _ = linux.close(arg.fd);
    var pfd = [1]linux.pollfd{.{ .fd = arg.fd, .events = linux.POLL.IN, .revents = 0 }};
    var ts: linux.timespec = .{ .sec = 1, .nsec = 0 };
    _ = linux.ppoll(&pfd, 1, &ts, null);
}

fn now() u64 {
    if (builtin.os.tag != .linux) return 0;
    var ts: linux.timespec = undefined;
    _ = linux.clock_gettime(.MONOTONIC, &ts);
    return @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
}
