//! The interface's size: a platform over another, whose logical pixels are larger or smaller
//! by `percent`. The window and its buffer stay as they are; the scale the UI draws at, where
//! the pointer is and the UI's bar are told in the UI's own pixels.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Zoom = @This();
const Platform = @import("Platform.zig");
const geometry = @import("geometry.zig");
const event = @import("event.zig");
const Event = event.Event;
const Geometry = geometry.Geometry;
const Point = geometry.Point;

under: Platform,
percent: u32 = 100,

pub fn platform(z: *Zoom) Platform {
    return .{ .ptr = z, .vtable = &vtable };
}

/// `g` with the interface at `percent`.
pub fn zoomed(g: Geometry, percent: u32) Geometry {
    const per120 = (@as(u64, g.scale.per120) * percent + 50) / 100;
    return .{ .physical = g.physical, .scale = .{ .per120 = @intCast(std.math.clamp(per120, geometry.Scale.min, geometry.Scale.max)) } };
}

/// The UI's pixels to the window's.
fn ratio(z: *const Zoom) f32 {
    const g = z.under.windowGeometry();
    return zoomed(g, z.percent).scale.factor() / g.scale.factor();
}

fn cast(ptr: *anyopaque) *Zoom {
    return @ptrCast(@alignCast(ptr));
}

const vtable: Platform.VTable = .{
    .geometry = geometryOf,
    .now = now,
    .wait = wait,
    .wake = wake,
    .present = present,
    .setCursor = setCursor,
    .setTitle = setTitle,
    .setClipboard = setClipboard,
    .readClipboard = readClipboard,
    .setChrome = setChrome,
    .windowAction = windowAction,
    .windowState = windowState,
};

fn geometryOf(ptr: *anyopaque) Geometry {
    const z = cast(ptr);
    return zoomed(z.under.windowGeometry(), z.percent);
}

fn wait(ptr: *anyopaque, out: []Event, timeout: ?u64) Platform.WaitError!Platform.Batch {
    const z = cast(ptr);
    const batch = try z.under.wait(out, timeout);
    if (z.percent == 100) return batch;
    const r = z.ratio();
    for (batch.events) |*e| switch (e.kind) {
        .pointer_enter, .pointer_motion => |*p| p.pos = over(p.pos, r),
        .pointer_button => |*b| b.pos = over(b.pos, r),
        .scroll => |*s| {
            s.pos = over(s.pos, r);
            s.delta = over(s.delta, r);
        },
        .zoom => |*g| g.pos = over(g.pos, r),
        .resize, .scale => |*g| g.* = zoomed(g.*, z.percent),
        .pointer_leave, .hold, .key, .text, .focus, .window_state, .frame_ready, .close => {},
    };
    return batch;
}

fn over(p: Point, r: f32) Point {
    const q: Point = .{ .x = p.x / r, .y = p.y / r };
    // The largest numbers there are, divided by less than one, would be none.
    return if (q.finite()) q else p;
}

fn setChrome(ptr: *anyopaque, chrome: *const Platform.Chrome) void {
    const z = cast(ptr);
    if (z.percent == 100) return z.under.setChrome(chrome);
    const r = z.ratio();
    var c = chrome.*;
    if (c.bar) |*b| b.* = times(b.*, r);
    if (c.maximize) |*m| m.* = times(m.*, r);
    for (c.holes[0..c.hole_count]) |*h| h.* = times(h.*, r);
    z.under.setChrome(&c);
}

fn times(a: Platform.Rect, r: f32) Platform.Rect {
    return .{ .x = a.x * r, .y = a.y * r, .w = a.w * r, .h = a.h * r };
}

fn now(ptr: *anyopaque) u64 {
    return cast(ptr).under.now();
}

fn wake(ptr: *anyopaque) void {
    cast(ptr).under.wake();
}

fn present(ptr: *anyopaque, frame: Platform.Frame) Platform.PresentError!void {
    return cast(ptr).under.present(frame);
}

fn setCursor(ptr: *anyopaque, cursor: Platform.Cursor) void {
    cast(ptr).under.setCursor(cursor);
}

fn setTitle(ptr: *anyopaque, title: []const u8) error{InvalidText}!void {
    return cast(ptr).under.setTitle(title);
}

fn setClipboard(ptr: *anyopaque, bytes: []const u8) Platform.ClipboardError!void {
    return cast(ptr).under.setClipboard(bytes);
}

fn readClipboard(ptr: *anyopaque, gpa: Allocator) Platform.ClipboardError!?[]u8 {
    return cast(ptr).under.readClipboard(gpa);
}

fn windowAction(ptr: *anyopaque, action: Platform.Action) void {
    cast(ptr).under.windowAction(action);
}

fn windowState(ptr: *anyopaque) Platform.WindowState {
    return cast(ptr).under.windowState();
}
