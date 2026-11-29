//! A Win32 window: the `Platform` on Windows. One top-level window, shown by GDI from the
//! frame's own pixels (a 32-bit top-down DIB has the frame's byte order), its input from the
//! window procedure, the wait in `MsgWaitForMultipleObjectsEx` on the thread's queue and an
//! event `wake` sets. Per-monitor DPI aware (v2): sizes are physical, the scale is DPI / 96.
//! The client is the whole window: the UI draws its bar (`Platform.Chrome`), Windows moves,
//! snaps and maximises from it through `WM_NCHITTEST`, and draws the shadow and the rounded
//! corners itself (DWM).
//!
//! Not yet: live redraw while the user drags the border (Windows runs its own loop then, and
//! `wait` returns after it), frames paced to the display (`frame_ready` follows the copy at
//! once), pinch, IME composition.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Window = @This();
const api = @import("api.zig");
const input = @import("input.zig");
const Platform = @import("../Platform.zig");
const geometry = @import("../geometry.zig");
const event = @import("../event.zig");
const text = @import("../text.zig");
const Event = event.Event;

gpa: Allocator,
hwnd: api.HWND,
wake_event: api.HANDLE,
geo: geometry.Geometry,
qpc_hz: u64,
woken: std.atomic.Value(bool) = .init(false),
queue: [queue_len]Event = undefined,
head: usize = 0,
count: usize = 0,
/// Events dropped because the queue was full (only messages Windows sends straight to the
/// window procedure can overflow it: a queued message waits until there is room).
dropped: u32 = 0,
awaiting_ready: bool = false,
/// The last frame, packed, repainted on `WM_PAINT`.
shown: std.ArrayList(u32) = .empty,
shown_size: geometry.PhysicalSize = .{ .w = 0, .h = 0 },
cursor: Platform.Cursor = .default,
pointer_inside: bool = false,
buttons_down: u8 = 0,
chars: input.Utf16Stream = .{},
/// A DPI change is resizing the window: its `WM_SIZE` belongs to the `scale` event.
rescaling: bool = false,
/// The window was destroyed by someone else: the platform is gone.
gone: bool = false,
/// `GetLastError` of the call that failed in `open`.
last_error: u32 = 0,
/// The UI's bar.
chrome: Platform.Chrome = .{},
state: Platform.WindowState = .{},
/// The pointer is over the maximise button, which Windows counts as outside the client.
nc_inside: bool = false,
/// The left button went down on the maximise button.
nc_held: bool = false,

const queue_len = 256;
/// Room kept before a message is taken from the queue: the most events one message makes.
const room_per_message = 4;
const class_name = std.unicode.utf8ToUtf16LeStringLiteral("BayerzWindow");

pub const Options = struct {
    title: []const u8 = "Bayerz",
    /// Content size in logical pixels; at least 320×200.
    width: u32 = 1280,
    height: u32 = 800,
    /// Tests keep their windows hidden.
    visible: bool = true,
};

pub const OpenError = error{
    OutOfMemory,
    InvalidText,
    /// Windows refused the window (no desktop, out of handles): `last_error` says why.
    NoWindow,
};

const min_w = 320;
const min_h = 200;
const style = api.WS_OVERLAPPEDWINDOW;

pub fn open(gpa: Allocator, options: Options) OpenError!*Window {
    text.checkOwn(options.title) catch return error.InvalidText;
    const title = std.unicode.utf8ToUtf16LeAllocZ(gpa, options.title) catch |e| switch (e) {
        error.InvalidUtf8 => return error.InvalidText,
        error.OutOfMemory => return error.OutOfMemory,
    };
    defer gpa.free(title);

    const w = try gpa.create(Window);
    errdefer gpa.destroy(w);
    var hz: i64 = 0;
    _ = api.QueryPerformanceFrequency(&hz);
    w.* = .{
        .gpa = gpa,
        .hwnd = undefined,
        .wake_event = undefined,
        // Until the window has its size: what `WM_SIZE` during creation compares with.
        .geo = .{ .physical = .{ .w = 0, .h = 0 }, .scale = .one },
        .qpc_hz = @intCast(@max(hz, 1)),
    };
    w.wake_event = api.CreateEventW(null, 0, 0, null) orelse {
        w.last_error = api.GetLastError();
        return error.NoWindow;
    };
    errdefer _ = api.CloseHandle(w.wake_event);

    // Fails when the process already chose (a manifest, an earlier window): either way the
    // DPI read below is what the window gets.
    _ = api.SetProcessDpiAwarenessContext(api.per_monitor_aware_v2);
    const instance = api.GetModuleHandleW(null);
    const class: api.WNDCLASSEXW = .{
        .style = api.CS_HREDRAW | api.CS_VREDRAW,
        .lpfnWndProc = windowProc,
        .hInstance = instance,
        .lpszClassName = class_name,
    };
    if (api.RegisterClassExW(&class) == 0) {
        const err = api.GetLastError();
        if (err != api.ERROR_CLASS_ALREADY_EXISTS) {
            w.last_error = err;
            return error.NoWindow;
        }
    }
    const hwnd = api.CreateWindowExW(0, class_name, title, style, api.CW_USEDEFAULT, api.CW_USEDEFAULT, api.CW_USEDEFAULT, api.CW_USEDEFAULT, null, null, instance, w) orelse {
        w.last_error = api.GetLastError();
        return error.NoWindow;
    };
    w.hwnd = hwnd;
    errdefer {
        w.gone = true;
        _ = api.DestroyWindow(hwnd);
    }
    // The system's shadow stays only with some frame in the client; corners as the UI's.
    const margins: api.MARGINS = .{ .left = 0, .right = 0, .top = 1, .bottom = 0 };
    _ = api.DwmExtendFrameIntoClientArea(hwnd, &margins);
    const corner: u32 = api.DWMWCP_ROUNDSMALL;
    _ = api.DwmSetWindowAttribute(hwnd, api.DWMWA_WINDOW_CORNER_PREFERENCE, &corner, 4);

    // The content at the requested logical size, at the DPI of the screen it opened on.
    const scale = input.scaleFromDpi(api.GetDpiForWindow(hwnd));
    w.geo.scale = scale;
    const lw = @max(options.width, min_w);
    const lh = @max(options.height, min_h);
    const pw: i32 = @intCast(@min(scale.toPhysical(lw), geometry.max_side));
    const ph: i32 = @intCast(@min(scale.toPhysical(lh), geometry.max_side));
    // The frame changed (`WM_NCCALCSIZE` now makes the client the whole window).
    _ = api.SetWindowPos(hwnd, null, 0, 0, pw, ph, api.SWP_NOMOVE | api.SWP_NOZORDER | api.SWP_NOACTIVATE | api.SWP_FRAMECHANGED);
    w.geo = clientGeometry(hwnd, scale) orelse {
        w.last_error = 0;
        return error.NoWindow;
    };
    // The size set above is the first: no `resize` for it.
    w.count = 0;
    if (options.visible) _ = api.ShowWindow(hwnd, api.SW_SHOW);
    return w;
}

pub fn deinit(w: *Window) void {
    if (!w.gone) {
        w.gone = true;
        _ = api.DestroyWindow(w.hwnd);
    }
    _ = api.CloseHandle(w.wake_event);
    w.shown.deinit(w.gpa);
    w.gpa.destroy(w);
}

pub fn platform(w: *Window) Platform {
    return .{ .ptr = w, .vtable = &vtable };
}

const vtable: Platform.VTable = .{
    .geometry = vGeometry,
    .now = vNow,
    .wait = vWait,
    .wake = vWake,
    .present = vPresent,
    .setCursor = vSetCursor,
    .setTitle = vSetTitle,
    .setClipboard = vSetClipboard,
    .readClipboard = vReadClipboard,
    .setChrome = vSetChrome,
    .windowAction = vWindowAction,
    .windowState = vWindowState,
};

fn vSetChrome(ptr: *anyopaque, chrome: *const Platform.Chrome) void {
    cast(ptr).chrome = chrome.*;
}

fn vWindowAction(ptr: *anyopaque, action: Platform.Action) void {
    const w = cast(ptr);
    if (w.gone) return;
    _ = api.ShowWindow(w.hwnd, switch (action) {
        .minimize => api.SW_MINIMIZE,
        .toggle_maximize => if (api.IsZoomed(w.hwnd) != 0) api.SW_RESTORE else api.SW_MAXIMIZE,
    });
}

fn vWindowState(ptr: *anyopaque) Platform.WindowState {
    return cast(ptr).state;
}

/// Reads the state again and tells the UI when it changed.
fn updateState(w: *Window, activated: ?bool) void {
    var st = w.state;
    st.maximized = api.IsZoomed(w.hwnd) != 0;
    if (activated) |a| st.activated = a;
    if (st == w.state) return;
    w.state = st;
    w.push(.{ .window_state = st });
}

fn cast(ptr: *anyopaque) *Window {
    return @ptrCast(@alignCast(ptr));
}

fn vGeometry(ptr: *anyopaque) geometry.Geometry {
    return cast(ptr).geo;
}

fn vNow(ptr: *anyopaque) u64 {
    return cast(ptr).now();
}

pub fn now(w: *const Window) u64 {
    var c: i64 = 0;
    _ = api.QueryPerformanceCounter(&c);
    const ticks: u128 = @intCast(@max(c, 0));
    return @intCast(ticks * std.time.ns_per_s / w.qpc_hz);
}

fn vWake(ptr: *anyopaque) void {
    const w = cast(ptr);
    w.woken.store(true, .release);
    _ = api.SetEvent(w.wake_event);
}

fn vWait(ptr: *anyopaque, out: []Event, timeout: ?u64) Platform.WaitError!Platform.Batch {
    const w = cast(ptr);
    const deadline: ?u64 = if (timeout) |t| w.now() +| t else null;
    while (true) {
        w.pump();
        const woken = w.woken.swap(false, .acq_rel);
        if (w.count > 0 or woken) return .{ .events = w.take(out), .woken = woken };
        if (w.gone) return error.Disconnected;
        const left: ?u64 = if (deadline) |d| d -| w.now() else null;
        if (left) |l| if (l == 0) return .{ .events = out[0..0], .woken = false };
        const handles = [_]api.HANDLE{w.wake_event};
        if (api.MsgWaitForMultipleObjectsEx(1, &handles, input.timeoutMs(left), api.QS_ALLINPUT, api.MWMO_INPUTAVAILABLE) == api.WAIT_FAILED)
            return error.Disconnected;
    }
}

/// Dispatches the thread's queued messages while the event queue has room for what one
/// makes.
fn pump(w: *Window) void {
    var msg: api.MSG = undefined;
    while (!w.gone and queue_len - w.count >= room_per_message and api.PeekMessageW(&msg, null, 0, 0, api.PM_REMOVE) != 0) {
        _ = api.TranslateMessage(&msg);
        _ = api.DispatchMessageW(&msg);
    }
}

fn take(w: *Window, out: []Event) []Event {
    const n = @min(out.len, w.count);
    for (out[0..n]) |*e| {
        e.* = w.queue[w.head];
        w.head = (w.head + 1) % queue_len;
        if (e.kind == .frame_ready) w.awaiting_ready = false;
    }
    w.count -= n;
    return out[0..n];
}

fn push(w: *Window, kind: event.Kind) void {
    const e: Event = .{ .time = w.now(), .kind = kind };
    if (!e.valid()) return;
    if (w.count > 0) {
        // A newer motion or size replaces one not yet handed out.
        const last = &w.queue[(w.head + w.count - 1) % queue_len];
        const same = std.meta.activeTag(last.kind) == std.meta.activeTag(kind);
        if (same and (kind == .pointer_motion or kind == .resize)) {
            last.* = e;
            return;
        }
    }
    if (w.count == queue_len) {
        w.dropped +|= 1;
        return;
    }
    w.queue[(w.head + w.count) % queue_len] = e;
    w.count += 1;
}

fn vPresent(ptr: *anyopaque, frame: Platform.Frame) Platform.PresentError!void {
    const w = cast(ptr);
    if (w.gone) return error.Disconnected;
    try frame.check(w.geo.physical);
    if (w.awaiting_ready) return error.FrameNotReady;
    try w.shown.resize(w.gpa, @as(usize, frame.width) * frame.height);
    for (0..frame.height) |y| {
        const row = frame.pixels[y * frame.stride ..][0..frame.width];
        @memcpy(w.shown.items[y * frame.width ..][0..frame.width], row);
    }
    w.shown_size = .{ .w = frame.width, .h = frame.height };
    if (api.GetDC(w.hwnd)) |dc| {
        w.blit(dc);
        _ = api.ReleaseDC(w.hwnd, dc);
    }
    w.awaiting_ready = true;
    w.push(.frame_ready);
}

fn blit(w: *Window, dc: api.HDC) void {
    if (w.shown_size.w == 0) return;
    const sw: c_int = @intCast(w.shown_size.w);
    const sh: c_int = @intCast(w.shown_size.h);
    const info: api.BITMAPINFOHEADER = .{ .biWidth = sw, .biHeight = -sh, .biBitCount = 32 };
    _ = api.StretchDIBits(dc, 0, 0, sw, sh, 0, 0, sw, sh, w.shown.items.ptr, &info, api.DIB_RGB_COLORS, api.SRCCOPY);
}

fn vSetCursor(ptr: *anyopaque, cursor: Platform.Cursor) void {
    const w = cast(ptr);
    w.cursor = cursor;
    if (w.pointer_inside) applyCursor(cursor);
}

fn applyCursor(cursor: Platform.Cursor) void {
    const id = input.cursorId(cursor) orelse {
        _ = api.SetCursor(null);
        return;
    };
    _ = api.SetCursor(api.LoadCursorW(null, id));
}

fn vSetTitle(ptr: *anyopaque, title: []const u8) error{InvalidText}!void {
    const w = cast(ptr);
    text.checkOwn(title) catch return error.InvalidText;
    // A title longer than this is cut: Windows shows far less.
    var buf: [512:0]u16 = undefined;
    var n: usize = 0;
    var it = std.unicode.Utf8View.initUnchecked(title).iterator();
    while (it.nextCodepointSlice()) |s| {
        var units: [2]u16 = undefined;
        const k = std.unicode.utf8ToUtf16Le(&units, s) catch unreachable;
        if (n + k > buf.len) break;
        @memcpy(buf[n..][0..k], units[0..k]);
        n += k;
    }
    buf[n] = 0;
    if (!w.gone) _ = api.SetWindowTextW(w.hwnd, buf[0..n :0]);
}

/// Another program may hold the clipboard for a moment: a few tries before giving up.
fn openClipboard(w: *Window) bool {
    for (0..10) |_| if (api.OpenClipboard(w.hwnd) != 0) return true;
    return false;
}

fn vSetClipboard(ptr: *anyopaque, utf8: []const u8) Platform.ClipboardError!void {
    const w = cast(ptr);
    if (w.gone) return error.Disconnected;
    const units = try input.clipboardOut(w.gpa, utf8);
    defer w.gpa.free(units);
    const bytes = (units.len + 1) * 2;
    const mem = api.GlobalAlloc(api.GMEM_MOVEABLE, bytes) orelse return error.OutOfMemory;
    var owned = true;
    defer if (owned) {
        _ = api.GlobalFree(mem);
    };
    const dst: [*]u16 = @ptrCast(@alignCast(api.GlobalLock(mem) orelse return error.OutOfMemory));
    @memcpy(dst[0 .. units.len + 1], units.ptr[0 .. units.len + 1]);
    _ = api.GlobalUnlock(mem);
    if (!w.openClipboard()) return error.NoClipboard;
    defer _ = api.CloseClipboard();
    _ = api.EmptyClipboard();
    if (api.SetClipboardData(api.CF_UNICODETEXT, mem) == null) return error.NoClipboard;
    owned = false; // the system's now
}

fn vReadClipboard(ptr: *anyopaque, gpa: Allocator) Platform.ClipboardError!?[]u8 {
    const w = cast(ptr);
    if (w.gone) return error.Disconnected;
    if (!w.openClipboard()) return error.NoClipboard;
    defer _ = api.CloseClipboard();
    const mem = api.GetClipboardData(api.CF_UNICODETEXT) orelse return null;
    const size = api.GlobalSize(mem);
    const p = api.GlobalLock(mem) orelse return null;
    defer _ = api.GlobalUnlock(mem);
    // Every unit makes at least a byte: more than the limit in units is too large.
    const n = size / 2;
    const units: [*]const u16 = @ptrCast(@alignCast(p));
    const read = units[0..@min(n, text.max_clipboard + 1)];
    if (std.mem.indexOfScalar(u16, read, 0) == null and n > text.max_clipboard) return error.TooLarge;
    return input.clipboardIn(gpa, read) catch |e| switch (e) {
        error.TooLarge => error.TooLarge,
        error.OutOfMemory => error.OutOfMemory,
    };
}

// --- The window procedure.

fn windowProc(hwnd: api.HWND, msg: u32, wp: api.WPARAM, lp: api.LPARAM) callconv(.winapi) api.LRESULT {
    if (msg == api.WM_NCCREATE) {
        const cs: *const api.CREATESTRUCTW = @ptrFromInt(@as(usize, @bitCast(lp)));
        const w: *Window = @ptrCast(@alignCast(cs.lpCreateParams.?));
        w.hwnd = hwnd;
        _ = api.SetWindowLongPtrW(hwnd, api.GWLP_USERDATA, @bitCast(@intFromPtr(cs.lpCreateParams)));
        return api.DefWindowProcW(hwnd, msg, wp, lp);
    }
    const raw = api.GetWindowLongPtrW(hwnd, api.GWLP_USERDATA);
    if (raw == 0) return api.DefWindowProcW(hwnd, msg, wp, lp);
    const w: *Window = @ptrFromInt(@as(usize, @bitCast(raw)));
    return w.handle(msg, wp, lp) orelse api.DefWindowProcW(hwnd, msg, wp, lp);
}

fn loWord(v: usize) u16 {
    return @truncate(v);
}

fn hiWord(v: usize) u16 {
    return @truncate(v >> 16);
}

fn bits(lp: api.LPARAM) usize {
    return @bitCast(lp);
}

/// The client position in an lParam (signed: a captured pointer may be outside), logical.
fn posOf(w: *const Window, lp: api.LPARAM) geometry.Point {
    const x: i16 = @bitCast(loWord(bits(lp)));
    const y: i16 = @bitCast(hiWord(bits(lp)));
    return w.geo.scale.pointToLogical(.{ .x = @floatFromInt(x), .y = @floatFromInt(y) });
}

fn down(vk: c_int) bool {
    return api.GetKeyState(vk) < 0;
}

fn toggled(vk: c_int) bool {
    return api.GetKeyState(vk) & 1 != 0;
}

fn modifiers() event.Modifiers {
    return .{
        .shift = down(api.VK_SHIFT),
        .ctrl = down(api.VK_CONTROL),
        .alt = down(api.VK_MENU),
        .super = down(api.VK_LWIN) or down(api.VK_RWIN),
        .caps_lock = toggled(api.VK_CAPITAL),
        .num_lock = toggled(api.VK_NUMLOCK),
    };
}

/// Handles a message, or null to leave it to `DefWindowProcW`.
fn handle(w: *Window, msg: u32, wp: api.WPARAM, lp: api.LPARAM) ?api.LRESULT {
    switch (msg) {
        api.WM_CLOSE => w.push(.close),
        api.WM_DESTROY => w.gone = true,
        api.WM_NCDESTROY => {
            _ = api.SetWindowLongPtrW(w.hwnd, api.GWLP_USERDATA, 0);
            return null;
        },
        api.WM_SIZE => {
            if (wp == api.SIZE_MINIMIZED) return 0;
            defer w.updateState(null);
            const g = geometry.Geometry.fromPhysical(loWord(bits(lp)), hiWord(bits(lp)), w.geo.scale) catch return 0;
            if (g.physical.w == w.geo.physical.w and g.physical.h == w.geo.physical.h) return 0;
            w.geo = g;
            if (!w.rescaling) w.push(.{ .resize = g });
        },
        api.WM_ACTIVATE => {
            w.updateState(loWord(wp) != api.WA_INACTIVE);
            return null;
        },
        api.WM_NCCALCSIZE => {
            if (wp == 0) return null;
            // The client is the whole window; maximised, Windows puts the frame past the
            // screen's edges: it is taken back so nothing is cut.
            if (api.IsZoomed(w.hwnd) != 0) {
                const params: *api.NCCALCSIZE_PARAMS = @ptrFromInt(@as(usize, @bitCast(lp)));
                const dpi = api.GetDpiForWindow(w.hwnd);
                const pad = api.GetSystemMetricsForDpi(api.SM_CXPADDEDBORDER, dpi);
                const fx = api.GetSystemMetricsForDpi(api.SM_CXFRAME, dpi) + pad;
                const fy = api.GetSystemMetricsForDpi(api.SM_CYFRAME, dpi) + pad;
                const r = &params.rgrc[0];
                r.left += fx;
                r.right -= fx;
                r.top += fy;
                r.bottom -= fy;
            }
        },
        api.WM_NCHITTEST => {
            const at = w.clientPoint(lp);
            return @backingInt(input.hitTest(&w.chrome, at, w.geo.logical(), api.IsZoomed(w.hwnd) != 0));
        },
        api.WM_NCMOUSEMOVE => {
            if (wp != api.HTMAXBUTTON) {
                if (w.nc_inside) {
                    w.nc_inside = false;
                    w.push(.pointer_leave);
                }
                return null;
            }
            const p: event.Pointer = .{ .pos = w.clientPoint(lp), .mods = modifiers() };
            if (!w.nc_inside) {
                w.nc_inside = true;
                var track: api.TRACKMOUSEEVENT = .{ .dwFlags = api.TME_LEAVE | api.TME_NONCLIENT, .hwndTrack = w.hwnd };
                _ = api.TrackMouseEvent(&track);
                w.push(.{ .pointer_enter = p });
            } else w.push(.{ .pointer_motion = p });
        },
        api.WM_NCMOUSELEAVE => if (w.nc_inside) {
            w.nc_inside = false;
            w.push(.pointer_leave);
        },
        api.WM_NCLBUTTONDOWN, api.WM_NCLBUTTONDBLCLK => {
            // The UI's button, not the system's (which would draw its own and loop).
            if (wp != api.HTMAXBUTTON) return null;
            w.nc_held = true;
            w.push(.{ .pointer_button = .{ .pos = w.clientPoint(lp), .button = .left, .pressed = true, .mods = modifiers() } });
        },
        api.WM_NCLBUTTONUP => {
            if (!w.nc_held) return null;
            w.nc_held = false;
            w.push(.{ .pointer_button = .{ .pos = w.clientPoint(lp), .button = .left, .pressed = false, .mods = modifiers() } });
        },
        api.WM_DPICHANGED => {
            const rect: *const api.RECT = @ptrFromInt(@as(usize, @bitCast(lp)));
            w.geo.scale = input.scaleFromDpi(loWord(wp));
            w.rescaling = true;
            _ = api.SetWindowPos(w.hwnd, null, rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top, api.SWP_NOZORDER | api.SWP_NOACTIVATE);
            w.rescaling = false;
            if (clientGeometry(w.hwnd, w.geo.scale)) |g| w.geo = g;
            w.push(.{ .scale = w.geo });
        },
        api.WM_GETMINMAXINFO => {
            const info: *api.MINMAXINFO = @ptrFromInt(@as(usize, @bitCast(lp)));
            const s = w.geo.scale;
            info.ptMinTrackSize = .{ .x = @intCast(s.toPhysical(min_w)), .y = @intCast(s.toPhysical(min_h)) };
        },
        api.WM_PAINT => {
            var ps: api.PAINTSTRUCT = undefined;
            const dc = api.BeginPaint(w.hwnd, &ps) orelse return 0;
            w.blit(dc);
            _ = api.EndPaint(w.hwnd, &ps);
        },
        api.WM_ERASEBKGND => {
            // A frame covering the window needs no erase (it would flicker).
            const covered = w.shown_size.w >= w.geo.physical.w and w.shown_size.h >= w.geo.physical.h;
            return if (covered) 1 else null;
        },
        api.WM_SETCURSOR => {
            if (loWord(bits(lp)) != api.HTCLIENT) return null;
            applyCursor(w.cursor);
            return 1;
        },
        api.WM_SETFOCUS => w.push(.{ .focus = true }),
        api.WM_KILLFOCUS => {
            w.chars = .{};
            w.push(.{ .focus = false });
        },
        api.WM_MOUSEMOVE => {
            const p: event.Pointer = .{ .pos = w.posOf(lp), .mods = modifiers() };
            if (!w.pointer_inside) {
                w.pointer_inside = true;
                var track: api.TRACKMOUSEEVENT = .{ .dwFlags = api.TME_LEAVE, .hwndTrack = w.hwnd };
                _ = api.TrackMouseEvent(&track);
                w.push(.{ .pointer_enter = p });
                applyCursor(w.cursor);
            } else w.push(.{ .pointer_motion = p });
        },
        api.WM_MOUSELEAVE => if (w.pointer_inside) {
            w.pointer_inside = false;
            w.push(.pointer_leave);
        },
        api.WM_LBUTTONDOWN, api.WM_LBUTTONUP => w.button(.left, msg == api.WM_LBUTTONDOWN, lp),
        api.WM_RBUTTONDOWN, api.WM_RBUTTONUP => w.button(.right, msg == api.WM_RBUTTONDOWN, lp),
        api.WM_MBUTTONDOWN, api.WM_MBUTTONUP => w.button(.middle, msg == api.WM_MBUTTONDOWN, lp),
        api.WM_XBUTTONDOWN, api.WM_XBUTTONUP => {
            const b: event.Button = if (hiWord(wp) == api.XBUTTON1) .back else .forward;
            w.button(b, msg == api.WM_XBUTTONDOWN, lp);
            return 1;
        },
        api.WM_CAPTURECHANGED => w.buttons_down = 0,
        api.WM_MOUSEWHEEL, api.WM_MOUSEHWHEEL => {
            // Wheel positions are on the screen.
            const pos = w.clientPoint(lp);
            const vertical = msg == api.WM_MOUSEWHEEL;
            const s = input.wheelSteps(@bitCast(hiWord(wp)), vertical);
            const steps: geometry.Point = if (vertical) .{ .x = 0, .y = s } else .{ .x = s, .y = 0 };
            w.push(.{ .scroll = .{
                .pos = pos,
                .delta = .{ .x = steps.x * input.pixels_per_step, .y = steps.y * input.pixels_per_step },
                .steps = steps,
                .source = .wheel,
                .mods = modifiers(),
            } });
        },
        api.WM_KEYDOWN, api.WM_SYSKEYDOWN, api.WM_KEYUP, api.WM_SYSKEYUP => {
            const vk: u16 = @truncate(wp);
            const pressed = msg == api.WM_KEYDOWN or msg == api.WM_SYSKEYDOWN;
            if (vk != api.VK_PACKET) {
                const l: usize = @bitCast(lp);
                const was_down = (l >> 30) & 1 != 0;
                const key = input.keyFromVk(vk, @truncate(l >> 16), (l >> 24) & 1 != 0, api.MapVirtualKeyW(vk, api.MAPVK_VK_TO_CHAR));
                w.push(.{ .key = .{
                    .key = key,
                    .action = if (!pressed) .release else if (was_down) .repeat else .press,
                    .mods = modifiers(),
                    .scancode = input.scancodeOf(lp),
                } });
            }
            // Alt+F4 closes and Alt+Space opens the window menu, as everywhere on Windows;
            // other Alt keys are ours (no menu bar to activate, no beep).
            const system = msg == api.WM_SYSKEYDOWN or msg == api.WM_SYSKEYUP;
            if (system and (vk == api.VK_F4 or vk == api.VK_SPACE)) return null;
        },
        api.WM_SYSCHAR => if (wp == ' ') return null,
        api.WM_CHAR => {
            var cps: [2]u21 = undefined;
            for (w.chars.feed(@truncate(wp), &cps)) |cp| if (input.pieceOf(cp)) |piece| w.push(.{ .text = piece });
        },
        else => return null,
    }
    return 0;
}

fn button(w: *Window, b: event.Button, pressed: bool, lp: api.LPARAM) void {
    // Held buttons keep the pointer ours outside the window, until the last is let go.
    if (pressed) {
        if (w.buttons_down == 0) _ = api.SetCapture(w.hwnd);
        w.buttons_down +|= 1;
    } else if (w.buttons_down > 0) {
        w.buttons_down -= 1;
        if (w.buttons_down == 0) _ = api.ReleaseCapture();
    }
    w.push(.{ .pointer_button = .{ .pos = w.posOf(lp), .button = b, .pressed = pressed, .mods = modifiers() } });
}

/// A screen position in an lParam, as a logical point of the client.
fn clientPoint(w: *const Window, lp: api.LPARAM) geometry.Point {
    var pt: api.POINT = .{ .x = @as(i16, @bitCast(loWord(bits(lp)))), .y = @as(i16, @bitCast(hiWord(bits(lp)))) };
    _ = api.ScreenToClient(w.hwnd, &pt);
    return w.geo.scale.pointToLogical(.{ .x = @floatFromInt(pt.x), .y = @floatFromInt(pt.y) });
}

fn clientGeometry(hwnd: api.HWND, scale: geometry.Scale) ?geometry.Geometry {
    var r: api.RECT = undefined;
    if (api.GetClientRect(hwnd, &r) == 0) return null;
    const cw: u32 = @intCast(@max(r.right - r.left, 0));
    const ch: u32 = @intCast(@max(r.bottom - r.top, 0));
    return geometry.Geometry.fromPhysical(@min(cw, geometry.max_side), @min(ch, geometry.max_side), scale) catch null;
}
