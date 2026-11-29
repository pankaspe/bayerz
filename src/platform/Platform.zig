//! The contract between a platform (one window and its input on one OS) and the UI. Written
//! for Wayland, Win32 and Cocoa alike; `Headless` keeps it for tests.
//!
//! The rules every platform keeps:
//! - `wait` returns as soon as an event is ready, `wake` was called, or the timeout passed;
//!   events that do not fit `out` stay queued, in order. Idle costs nothing: it blocks.
//! - Every event handed out is `Event.valid`: foreign bytes are checked before they leave.
//! - A frame has the window's current physical size. After one is presented, the next waits
//!   for a `frame_ready` event (the first frame does not).
//! - `wake` may be called from any thread; everything else from the UI's thread only.
//! - Text in or out is UTF-8: what comes in is sanitised, what goes out must be valid.
//! - The UI draws the window's bar itself (`Chrome`): the platform moves, maximises and
//!   shows the window menu from it, the system's way, and keeps the edges to resize from.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Platform = @This();
const geometry = @import("geometry.zig");
const event = @import("event.zig");
const Event = event.Event;

ptr: *anyopaque,
vtable: *const VTable,

pub const VTable = struct {
    geometry: *const fn (ptr: *anyopaque) geometry.Geometry,
    now: *const fn (ptr: *anyopaque) u64,
    wait: *const fn (ptr: *anyopaque, out: []Event, timeout: ?u64) WaitError!Batch,
    wake: *const fn (ptr: *anyopaque) void,
    present: *const fn (ptr: *anyopaque, frame: Frame) PresentError!void,
    setCursor: *const fn (ptr: *anyopaque, cursor: Cursor) void,
    setTitle: *const fn (ptr: *anyopaque, title: []const u8) error{InvalidText}!void,
    setClipboard: *const fn (ptr: *anyopaque, text: []const u8) ClipboardError!void,
    readClipboard: *const fn (ptr: *anyopaque, gpa: Allocator) ClipboardError!?[]u8,
    setChrome: *const fn (ptr: *anyopaque, chrome: *const Chrome) void,
    windowAction: *const fn (ptr: *anyopaque, action: Action) void,
    windowState: *const fn (ptr: *anyopaque) WindowState,
};

pub const WaitError = error{
    /// The connection to the window system is gone (or, headless, the script has ended).
    Disconnected,
};

pub const PresentError = error{
    /// The frame is not the window's physical size, or its pixels do not cover it.
    FrameSize,
    /// A frame was presented and no `frame_ready` has been delivered since.
    FrameNotReady,
    OutOfMemory,
    Disconnected,
};

pub const ClipboardError = error{
    InvalidText,
    TooLarge,
    /// The platform cannot reach the clipboard (the compositor offers none, or not yet).
    NoClipboard,
    OutOfMemory,
    Disconnected,
};

pub const Batch = struct {
    events: []Event,
    /// `wake` was called since the previous `wait`.
    woken: bool,
};

/// Pixels to show: rows of `stride` pixels, each `0xAARRGGBB` with premultiplied alpha (opaque
/// windows: alpha 0xFF). The byte order of Wayland's ARGB8888 and of a Windows DIB.
pub const Frame = struct {
    width: u32,
    height: u32,
    stride: u32,
    pixels: []const u32,

    pub fn check(f: Frame, size: geometry.PhysicalSize) PresentError!void {
        if (f.width != size.w or f.height != size.h or f.stride < f.width) return error.FrameSize;
        if (f.width == 0 or f.height == 0) return error.FrameSize;
        const needed = @as(u64, f.stride) * (f.height - 1) + f.width;
        if (f.pixels.len < needed) return error.FrameSize;
    }

    pub fn pixel(f: Frame, x: u32, y: u32) u32 {
        return f.pixels[@as(usize, y) * f.stride + x];
    }
};

/// The pointer's shape. Each maps to the OS's own (cursor-shape-v1, `IDC_*`, `NSCursor`).
pub const Cursor = enum(u8) {
    default,
    pointer,
    text,
    crosshair,
    grab,
    grabbing,
    move,
    resize_ew,
    resize_ns,
    resize_nwse,
    resize_nesw,
    not_allowed,
    progress,
    hidden,
};

/// A rectangle of the content, in logical pixels.
pub const Rect = struct {
    x: f32 = 0,
    y: f32 = 0,
    w: f32 = 0,
    h: f32 = 0,

    pub fn contains(r: Rect, p: geometry.Point) bool {
        return p.x >= r.x and p.y >= r.y and p.x < r.x + r.w and p.y < r.y + r.h;
    }

    pub fn valid(r: Rect) bool {
        return std.math.isFinite(r.x) and std.math.isFinite(r.y) and std.math.isFinite(r.w) and
            std.math.isFinite(r.h) and r.w >= 0 and r.h >= 0;
    }
};

/// The window's bar as the UI drew it. On the `bar`, outside every hole, a press moves the
/// window, two maximise or restore it and a right press opens the system's window menu; the
/// holes (tabs, menus, the window buttons) are the UI's like the rest of the content.
pub const Chrome = struct {
    pub const max_holes = 24;

    bar: ?Rect = null,
    holes: [max_holes]Rect = @splat(.{}),
    hole_count: u8 = 0,
    /// Where the UI draws its maximise button: Windows shows its snap layouts over it.
    maximize: ?Rect = null,

    pub fn addHole(c: *Chrome, r: Rect) void {
        if (c.hole_count == max_holes) return;
        c.holes[c.hole_count] = r;
        c.hole_count += 1;
    }

    pub fn valid(c: *const Chrome) bool {
        if (c.hole_count > max_holes) return false;
        if (c.bar) |b| if (!b.valid()) return false;
        if (c.maximize) |m| if (!m.valid()) return false;
        for (c.holes[0..c.hole_count]) |h| if (!h.valid()) return false;
        return true;
    }

    /// Whether `p` is on the bar and in none of its holes (nor the maximise button).
    pub fn isCaption(c: *const Chrome, p: geometry.Point) bool {
        const bar = c.bar orelse return false;
        if (!bar.contains(p)) return false;
        if (c.maximize) |m| if (m.contains(p)) return false;
        for (c.holes[0..c.hole_count]) |h| if (h.contains(p)) return false;
        return true;
    }
};

/// What the UI's window buttons ask of the window.
pub const Action = enum(u8) { minimize, toggle_maximize };

pub const WindowState = event.WindowState;

pub fn windowGeometry(p: Platform) geometry.Geometry {
    return p.vtable.geometry(p.ptr);
}

/// Nanoseconds, monotonic, from an origin of the platform's choosing.
pub fn now(p: Platform) u64 {
    return p.vtable.now(p.ptr);
}

/// Waits up to `timeout` nanoseconds (null: forever, 0: only what is ready) and returns the
/// events ready, as many as fit `out`.
pub fn wait(p: Platform, out: []Event, timeout: ?u64) WaitError!Batch {
    std.debug.assert(out.len > 0);
    const batch = try p.vtable.wait(p.ptr, out, timeout);
    for (batch.events) |*e| std.debug.assert(e.valid());
    return batch;
}

/// Makes a `wait` return (now, or the next one). From any thread: a finished render.
pub fn wake(p: Platform) void {
    p.vtable.wake(p.ptr);
}

pub fn present(p: Platform, frame: Frame) PresentError!void {
    return p.vtable.present(p.ptr, frame);
}

pub fn setCursor(p: Platform, cursor: Cursor) void {
    p.vtable.setCursor(p.ptr, cursor);
}

pub fn setTitle(p: Platform, title: []const u8) error{InvalidText}!void {
    return p.vtable.setTitle(p.ptr, title);
}

/// Offers `text` to other programs. It must be valid UTF-8.
pub fn setClipboard(p: Platform, text: []const u8) ClipboardError!void {
    return p.vtable.setClipboard(p.ptr, text);
}

/// The clipboard's text, sanitised (`text.sanitizeAlloc`), or null when it holds none.
/// Caller owns it.
pub fn readClipboard(p: Platform, gpa: Allocator) ClipboardError!?[]u8 {
    return p.vtable.readClipboard(p.ptr, gpa);
}

/// Tells the platform where the UI's bar is (each frame that moved it, or every frame).
pub fn setChrome(p: Platform, chrome: *const Chrome) void {
    std.debug.assert(chrome.valid());
    p.vtable.setChrome(p.ptr, chrome);
}

/// Minimises the window, or maximises and restores it. The window system may refuse.
pub fn windowAction(p: Platform, action: Action) void {
    p.vtable.windowAction(p.ptr, action);
}

/// The state now; a `window_state` event says when it changed.
pub fn windowState(p: Platform) WindowState {
    return p.vtable.windowState(p.ptr);
}
