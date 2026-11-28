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
