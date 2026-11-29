//! A platform without a window, for tests: events come from a script on a virtual clock,
//! frames are kept to be compared or written as pictures. `wait` never sleeps: it moves the
//! clock to the next scripted event, or by the timeout.

const std = @import("std");
const Allocator = std.mem.Allocator;
const codec = @import("bz_codec");
const Headless = @This();
const Platform = @import("Platform.zig");
const geometry = @import("geometry.zig");
const event = @import("event.zig");
const text = @import("text.zig");
const Event = event.Event;

gpa: Allocator,
geo: geometry.Geometry,
clock: u64 = 0,
/// Scripted events by time; equal times keep the order they were pushed in.
script: std.ArrayList(Event) = .empty,
next: usize = 0,
woken: std.atomic.Value(bool) = .init(false),
frames: std.ArrayList(Captured) = .empty,
/// A frame was presented and its `frame_ready` not yet delivered / not yet sent.
awaiting_ready: bool = false,
ready_pending: bool = false,
cursor: Platform.Cursor = .default,
title: std.ArrayList(u8) = .empty,
clipboard: ?[]u8 = null,
/// The UI's bar, as last told.
chrome: Platform.Chrome = .{},
state: Platform.WindowState = .{ .activated = true },
/// Actions asked for, by kind.
minimized: u32 = 0,
/// A maximise or restore asked for: its `window_state` is the next event out.
state_pending: bool = false,

pub const Captured = struct {
    width: u32,
    height: u32,
    /// Packed rows, `0xAARRGGBB`.
    pixels: []u32,
    time: u64,
};

pub const ScriptError = error{ InvalidEvent, OutOfMemory };

pub fn init(gpa: Allocator, geo: geometry.Geometry) geometry.Error!Headless {
    return .{ .gpa = gpa, .geo = try geo.check() };
}

pub fn deinit(h: *Headless) void {
    for (h.frames.items) |f| h.gpa.free(f.pixels);
    h.frames.deinit(h.gpa);
    h.script.deinit(h.gpa);
    h.title.deinit(h.gpa);
    if (h.clipboard) |c| h.gpa.free(c);
    h.* = undefined;
}

pub fn platform(h: *Headless) Platform {
    return .{ .ptr = h, .vtable = &vtable };
}

/// Schedules an event at `time` (nanoseconds on the virtual clock). `frame_ready` is not
/// scriptable: it follows each presented frame.
pub fn push(h: *Headless, time: u64, kind: event.Kind) ScriptError!void {
    const e: Event = .{ .time = time, .kind = kind };
    if (!e.valid() or kind == .frame_ready) return error.InvalidEvent;
    var i = h.script.items.len;
    if (time < h.clock) return error.InvalidEvent;
    while (i > h.next and h.script.items[i - 1].time > time) i -= 1;
    try h.script.insert(h.gpa, i, e);
}

/// Schedules typed text at `time`, sanitised and split as a platform would.
pub fn pushText(h: *Headless, time: u64, bytes: []const u8) ScriptError!void {
    var it = text.Pieces.init(bytes);
    while (it.next()) |piece| try h.push(time, .{ .text = piece });
}

/// What another program put on the clipboard (raw bytes, sanitised when read).
pub fn setForeignClipboard(h: *Headless, bytes: []const u8) Allocator.Error!void {
    const copy = try h.gpa.dupe(u8, bytes);
    if (h.clipboard) |c| h.gpa.free(c);
    h.clipboard = copy;
}

/// A presented frame as an 8-bit RGB PNG (alpha dropped: the window is opaque).
pub fn writePng(h: *Headless, io: std.Io, index: usize, w: *std.Io.Writer) codec.png.Error!void {
    const f = h.frames.items[index];
    const rgb = try h.gpa.alloc(u8, f.pixels.len * 3);
    defer h.gpa.free(rgb);
    for (f.pixels, 0..) |p, i| {
        rgb[i * 3 ..][0..3].* = .{ @truncate(p >> 16), @truncate(p >> 8), @truncate(p) };
    }
    const raster: codec.Raster = .{ .width = f.width, .height = f.height, .channels = .rgb, .samples = .{ .@"8" = rgb } };
    try codec.png.encode(h.gpa, io, w, raster, .{ .threads = 1 });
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
    .windowState = windowStateOf,
};

fn cast(ptr: *anyopaque) *Headless {
    return @ptrCast(@alignCast(ptr));
}

fn geometryOf(ptr: *anyopaque) geometry.Geometry {
    return cast(ptr).geo;
}

fn now(ptr: *anyopaque) u64 {
    return cast(ptr).clock;
}

fn wait(ptr: *anyopaque, out: []Event, timeout: ?u64) Platform.WaitError!Platform.Batch {
    const h = cast(ptr);
    const woken = h.woken.swap(false, .acq_rel);
    var n = h.drain(out);
    if (n == 0 and !woken) {
        const deadline: ?u64 = if (timeout) |t| h.clock +| t else null;
        const due: ?u64 = if (h.next < h.script.items.len) h.script.items[h.next].time else null;
        if (due != null and (deadline == null or due.? <= deadline.?)) {
            h.clock = due.?;
            n = h.drain(out);
        } else if (deadline) |d| {
            h.clock = d;
        } else {
            return error.Disconnected;
        }
    }
    return .{ .events = out[0..n], .woken = woken };
}

/// Hands out what is due now: a pending `frame_ready` first, then the script.
fn drain(h: *Headless, out: []Event) usize {
    var n: usize = 0;
    if (h.ready_pending and n < out.len) {
        out[n] = .{ .time = h.clock, .kind = .frame_ready };
        n += 1;
        h.ready_pending = false;
        h.awaiting_ready = false;
    }
    if (h.state_pending and n < out.len) {
        out[n] = .{ .time = h.clock, .kind = .{ .window_state = h.state } };
        n += 1;
        h.state_pending = false;
    }
    while (n < out.len and h.next < h.script.items.len and h.script.items[h.next].time <= h.clock) {
        const e = h.script.items[h.next];
        h.next += 1;
        switch (e.kind) {
            .resize, .scale => |g| h.geo = g,
            .window_state => |st| h.state = st,
            else => {},
        }
        out[n] = e;
        n += 1;
    }
    return n;
}

fn wake(ptr: *anyopaque) void {
    cast(ptr).woken.store(true, .release);
}

fn present(ptr: *anyopaque, frame: Platform.Frame) Platform.PresentError!void {
    const h = cast(ptr);
    if (h.awaiting_ready) return error.FrameNotReady;
    try frame.check(h.geo.physical);
    const pixels = h.gpa.alloc(u32, @as(usize, frame.width) * frame.height) catch return error.OutOfMemory;
    for (0..frame.height) |y| {
        const row = frame.pixels[y * frame.stride ..][0..frame.width];
        @memcpy(pixels[y * frame.width ..][0..frame.width], row);
    }
    h.frames.append(h.gpa, .{ .width = frame.width, .height = frame.height, .pixels = pixels, .time = h.clock }) catch {
        h.gpa.free(pixels);
        return error.OutOfMemory;
    };
    h.awaiting_ready = true;
    h.ready_pending = true;
}

fn setCursor(ptr: *anyopaque, cursor: Platform.Cursor) void {
    cast(ptr).cursor = cursor;
}

fn setTitle(ptr: *anyopaque, title: []const u8) error{InvalidText}!void {
    const h = cast(ptr);
    try text.checkOwn(title);
    h.title.clearRetainingCapacity();
    // A title the test cannot store is a lost title, not a failure of the UI.
    h.title.appendSlice(h.gpa, title) catch {};
}

fn setClipboard(ptr: *anyopaque, bytes: []const u8) Platform.ClipboardError!void {
    const h = cast(ptr);
    if (bytes.len > text.max_clipboard) return error.TooLarge;
    try text.checkOwn(bytes);
    try h.setForeignClipboard(bytes);
}

fn readClipboard(ptr: *anyopaque, gpa: Allocator) Platform.ClipboardError!?[]u8 {
    const h = cast(ptr);
    const c = h.clipboard orelse return null;
    return try text.sanitizeAlloc(gpa, c);
}

fn setChrome(ptr: *anyopaque, chrome: *const Platform.Chrome) void {
    cast(ptr).chrome = chrome.*;
}

/// Minimising is counted; maximising and restoring toggle the state, told by the next event.
fn windowAction(ptr: *anyopaque, action: Platform.Action) void {
    const h = cast(ptr);
    switch (action) {
        .minimize => h.minimized += 1,
        .toggle_maximize => {
            h.state.maximized = !h.state.maximized;
            h.state_pending = true;
        },
    }
}

fn windowStateOf(ptr: *anyopaque) Platform.WindowState {
    return cast(ptr).state;
}
