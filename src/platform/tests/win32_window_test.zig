//! A real Win32 window (hidden), spoken to as Windows would: messages sent straight to its
//! window procedure. Runs under Wine in `test-windows`.

const std = @import("std");
const platform = @import("../root.zig");
const Window = platform.win32.Window;
const api = platform.win32.api;
const Event = platform.Event;
const testing = std.testing;
const gpa = testing.allocator;

fn openHidden() !*Window {
    return Window.open(gpa, .{ .title = "Bayerz test", .width = 400, .height = 300, .visible = false }) catch |e| switch (e) {
        // No desktop to open a window on (Wine without a display).
        error.NoWindow => error.SkipZigTest,
        else => e,
    };
}

fn send(w: *Window, msg: u32, wp: usize, lp: isize) void {
    _ = api.SendMessageW(w.hwnd, msg, wp, lp);
}

fn lparamXY(x: i16, y: i16) isize {
    const lo: u16 = @bitCast(x);
    const hi: u16 = @bitCast(y);
    return @intCast(@as(u32, hi) << 16 | lo);
}

/// Every event ready now, frame_ready and focus left out (Windows sends those on its own).
fn drain(w: *Window, out: *std.ArrayList(Event)) !void {
    out.clearRetainingCapacity();
    var buf: [64]Event = undefined;
    while (true) {
        const batch = try w.platform().wait(&buf, 0);
        if (batch.events.len == 0) return;
        for (batch.events) |e| switch (e.kind) {
            .frame_ready, .focus => {},
            else => try out.append(gpa, e),
        };
    }
}

test "the Win32 window keeps the contract" {
    const w = try openHidden();
    defer w.deinit();
    var report: platform.conformance.Report = .{};
    platform.conformance.check(gpa, w.platform(), &report) catch |e| {
        std.log.err("conformance: {s}", .{report.what});
        return e;
    };
    try testing.expect(report.clipboard);
}

test "the window opens at the asked logical size and its scale" {
    const w = try openHidden();
    defer w.deinit();
    const g = w.platform().windowGeometry();
    try testing.expect(g.scale.valid());
    try testing.expectEqual(@as(u64, g.physical.w), g.scale.toPhysical(400));
    try testing.expectEqual(@as(u64, g.physical.h), g.scale.toPhysical(300));
}

test "keys press, repeat and release; text arrives as code points" {
    const w = try openHidden();
    defer w.deinit();
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);

    // 'A' down (scan code 0x1e), held (bit 30), up (bits 30 and 31).
    send(w, api.WM_KEYDOWN, 'A', 0x001e_0001);
    send(w, api.WM_KEYDOWN, 'A', 0x401e_0001);
    send(w, api.WM_KEYUP, 'A', @bitCast(@as(usize, 0xc01e_0001)));
    // Right Ctrl: extended.
    send(w, api.WM_KEYDOWN, 0x11, 0x011d_0001);
    // 😀 as a surrogate pair, then a lone high surrogate before 'b', then Ctrl+C's 0x03.
    send(w, api.WM_CHAR, 0xd83d, 1);
    send(w, api.WM_CHAR, 0xde00, 1);
    send(w, api.WM_CHAR, 0xd83d, 1);
    send(w, api.WM_CHAR, 'b', 1);
    send(w, api.WM_CHAR, 0x03, 1);
    try drain(w, &got);

    try testing.expectEqual(@as(usize, 7), got.items.len);
    const actions = [_]platform.event.KeyAction{ .press, .repeat, .release };
    for (actions, got.items[0..3]) |a, e| {
        try testing.expectEqual(platform.Key.a, e.kind.key.key);
        try testing.expectEqual(a, e.kind.key.action);
        try testing.expectEqual(@as(u32, 0x1e), e.kind.key.scancode);
    }
    try testing.expectEqual(platform.Key.right_ctrl, got.items[3].kind.key.key);
    try testing.expectEqual(@as(u32, 0xe01d), got.items[3].kind.key.scancode);
    try testing.expectEqualStrings("😀", got.items[4].kind.text.slice());
    try testing.expectEqualStrings("\u{fffd}", got.items[5].kind.text.slice());
    try testing.expectEqualStrings("b", got.items[6].kind.text.slice());
}

test "the pointer enters, moves, presses and scrolls in logical pixels" {
    const w = try openHidden();
    defer w.deinit();
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);
    const scale = w.platform().windowGeometry().scale.factor();

    send(w, api.WM_MOUSEMOVE, 0, lparamXY(30, 60));
    send(w, api.WM_MOUSEMOVE, 0, lparamXY(31, 61));
    send(w, api.WM_LBUTTONDOWN, 1, lparamXY(31, 61));
    // Captured, the pointer may leave the window: negative positions stay negative.
    send(w, api.WM_MOUSEMOVE, 1, lparamXY(-5, 61));
    send(w, api.WM_LBUTTONUP, 0, lparamXY(-5, 61));
    send(w, api.WM_XBUTTONDOWN, @as(usize, api.XBUTTON1) << 16, lparamXY(1, 1));
    // One notch towards the user (down), at the window's client origin on the screen.
    var origin: api.POINT = .{ .x = 0, .y = 0 };
    _ = api.ClientToScreen(w.hwnd, &origin);
    const notch: u16 = @bitCast(@as(i16, -120));
    send(w, api.WM_MOUSEWHEEL, @as(usize, notch) << 16, lparamXY(@intCast(origin.x + 10), @intCast(origin.y + 20)));
    // A leave Windows posted itself may come first: either way, only one.
    send(w, api.WM_MOUSELEAVE, 0, 0);
    send(w, api.WM_MOUSELEAVE, 0, 0);
    try drain(w, &got);

    const k = got.items;
    try testing.expectEqual(@as(usize, 8), k.len);
    try testing.expectApproxEqAbs(30 / scale, k[0].kind.pointer_enter.pos.x, 1e-4);
    try testing.expectApproxEqAbs(61 / scale, k[1].kind.pointer_motion.pos.y, 1e-4);
    try testing.expect(k[2].kind.pointer_button.pressed);
    try testing.expectEqual(platform.event.Button.left, k[2].kind.pointer_button.button);
    try testing.expectApproxEqAbs(-5 / scale, k[3].kind.pointer_motion.pos.x, 1e-4);
    try testing.expect(!k[4].kind.pointer_button.pressed);
    try testing.expectEqual(platform.event.Button.back, k[5].kind.pointer_button.button);
    const s = k[6].kind.scroll;
    try testing.expectEqual(platform.event.ScrollSource.wheel, s.source);
    try testing.expectEqual(@as(f32, 1), s.steps.y);
    try testing.expectEqual(@as(f32, 15), s.delta.y);
    try testing.expectApproxEqAbs(10 / scale, s.pos.x, 1e-4);
    try testing.expectApproxEqAbs(20 / scale, s.pos.y, 1e-4);
    try testing.expect(k[7].kind == .pointer_leave);
}

test "motions not yet handed out merge into the newest" {
    const w = try openHidden();
    defer w.deinit();
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);
    send(w, api.WM_MOUSEMOVE, 0, lparamXY(1, 1));
    for (0..1000) |i| send(w, api.WM_MOUSEMOVE, 0, lparamXY(@intCast(i), 2));
    try drain(w, &got);
    // The real pointer is not over a hidden window: Windows may tell us it left.
    if (got.items.len == 3 and got.items[2].kind == .pointer_leave) _ = got.pop();
    try testing.expectEqual(@as(usize, 2), got.items.len);
    try testing.expect(got.items[0].kind == .pointer_enter);
    try testing.expectEqual(@as(u32, 0), w.dropped);
}

test "a resize is told once, and the old size's frame is refused" {
    const w = try openHidden();
    defer w.deinit();
    const p = w.platform();
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);
    const before = p.windowGeometry().physical;
    var r: api.RECT = undefined;
    _ = api.GetClientRect(w.hwnd, &r);
    _ = api.SetWindowPos(w.hwnd, null, 0, 0, 700, 500, api.SWP_NOMOVE | api.SWP_NOZORDER | api.SWP_NOACTIVATE);
    try drain(w, &got);
    const after = p.windowGeometry().physical;
    try testing.expect(after.w != before.w or after.h != before.h);
    try testing.expectEqual(@as(usize, 1), got.items.len);
    try testing.expectEqual(after, got.items[0].kind.resize.physical);

    const old = try gpa.alloc(u32, @as(usize, before.w) * before.h);
    defer gpa.free(old);
    @memset(old, 0xff000000);
    try testing.expectError(error.FrameSize, p.present(.{ .width = before.w, .height = before.h, .stride = before.w, .pixels = old }));
}

test "a DPI change rescales the window and tells the size that follows" {
    const w = try openHidden();
    defer w.deinit();
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);
    // What Windows sends when the window reaches a 144-DPI screen: the new DPI and a
    // suggested outer rectangle.
    var rect: api.RECT = .{ .left = 10, .top = 10, .right = 10 + 900, .bottom = 10 + 700 };
    send(w, api.WM_DPICHANGED, 144 << 16 | 144, @bitCast(@intFromPtr(&rect)));
    try drain(w, &got);
    try testing.expectEqual(@as(usize, 1), got.items.len);
    const g = got.items[0].kind.scale;
    try testing.expectEqual(@as(u32, 180), g.scale.per120);
    try testing.expectEqual(w.platform().windowGeometry(), g);
}

test "close is asked, not done: the window stays until the UI closes it" {
    const w = try openHidden();
    defer w.deinit();
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);
    send(w, api.WM_CLOSE, 0, 0);
    try drain(w, &got);
    try testing.expectEqual(@as(usize, 1), got.items.len);
    try testing.expect(got.items[0].kind == .close);
    try testing.expect(!w.gone);
}

test "a window destroyed by someone else disconnects the platform" {
    const w = try openHidden();
    defer w.deinit();
    _ = api.DestroyWindow(w.hwnd);
    var buf: [4]Event = undefined;
    try testing.expectError(error.Disconnected, w.platform().wait(&buf, 0));
    const px: [4]u32 = @splat(0);
    try testing.expectError(error.Disconnected, w.platform().present(.{ .width = 2, .height = 2, .stride = 2, .pixels = &px }));
}

test "a wake from another thread ends a wait without a timeout" {
    const w = try openHidden();
    defer w.deinit();
    const p = w.platform();
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);
    const t = try std.Thread.spawn(.{}, struct {
        fn run(q: platform.Platform) void {
            q.wake();
        }
    }.run, .{p});
    defer t.join();
    var buf: [4]Event = undefined;
    while (true) {
        const batch = try p.wait(&buf, null);
        if (batch.woken) break;
    }
}

test "titles: a long one is cut on a character, an invalid one refused" {
    const w = try openHidden();
    defer w.deinit();
    const p = w.platform();
    var long: [3000]u8 = undefined;
    for (0..1000) |i| @memcpy(long[i * 3 ..][0..3], "€");
    try p.setTitle(&long);
    try testing.expectError(error.InvalidText, p.setTitle("\xe2\x82"));
}

fn screenOf(w: *Window, x: i32, y: i32) isize {
    var pt: api.POINT = .{ .x = x, .y = y };
    _ = api.ClientToScreen(w.hwnd, &pt);
    return lparamXY(@intCast(pt.x), @intCast(pt.y));
}

test "the client is the whole window; the UI's bar answers the hit test, its maximise button is the system's" {
    const w = try openHidden();
    defer w.deinit();
    var client: api.RECT = undefined;
    _ = api.GetClientRect(w.hwnd, &client);
    const g = w.platform().windowGeometry();
    try testing.expectEqual(@as(i32, @intCast(g.physical.w)), client.right);
    const s = g.scale;
    const px = struct {
        fn f(sc: platform.Scale, v: u32) i32 {
            return @intCast(sc.toPhysical(v));
        }
    }.f;
    var chrome: platform.Chrome = .{ .bar = .{ .w = 400, .h = 36 }, .maximize = .{ .x = 300, .w = 46, .h = 36 } };
    chrome.addHole(.{ .x = 40, .w = 100, .h = 36 });
    w.platform().setChrome(&chrome);
    const hit = struct {
        fn f(win: *Window, lp: isize) isize {
            return api.SendMessageW(win.hwnd, api.WM_NCHITTEST, 0, lp);
        }
    }.f;
    try testing.expectEqual(api.HTCAPTION, hit(w, screenOf(w, px(s, 200), px(s, 20))));
    try testing.expectEqual(api.HTCLIENT, hit(w, screenOf(w, px(s, 60), px(s, 20))));
    try testing.expectEqual(api.HTMAXBUTTON, hit(w, screenOf(w, px(s, 320), px(s, 20))));
    try testing.expectEqual(api.HTCLIENT, hit(w, screenOf(w, px(s, 200), px(s, 200))));
    try testing.expectEqual(api.HTLEFT, hit(w, screenOf(w, 1, px(s, 150))));

    // Over the maximise button the UI hears the pointer and the press, not Windows.
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);
    const at = screenOf(w, px(s, 320), px(s, 20));
    send(w, api.WM_NCMOUSEMOVE, api.HTMAXBUTTON, at);
    send(w, api.WM_NCLBUTTONDOWN, api.HTMAXBUTTON, at);
    send(w, api.WM_NCLBUTTONUP, api.HTMAXBUTTON, at);
    send(w, api.WM_NCMOUSEMOVE, api.HTCAPTION, screenOf(w, px(s, 200), px(s, 20)));
    try drain(w, &got);
    try testing.expectEqual(4, got.items.len);
    try testing.expectApproxEqAbs(@as(f32, 320), got.items[0].kind.pointer_enter.pos.x, 0.01);
    try testing.expect(got.items[1].kind.pointer_button.pressed);
    try testing.expect(!got.items[2].kind.pointer_button.pressed);
    try testing.expectEqual(.pointer_leave, std.meta.activeTag(got.items[3].kind));
}

test "activation is the window's state, told when it changes" {
    const w = try openHidden();
    defer w.deinit();
    var got: std.ArrayList(Event) = .empty;
    defer got.deinit(gpa);
    try drain(w, &got);
    // Hidden windows stay hidden: maximising would show one, so only the state's path.
    send(w, api.WM_ACTIVATE, 1, 0);
    try drain(w, &got);
    try testing.expect(w.platform().windowState().activated);
    try testing.expect(!w.platform().windowState().maximized);
    var told: u32 = 0;
    for (got.items) |e| if (e.kind == .window_state) {
        told += 1;
    };
    try testing.expect(told <= 1);
    send(w, api.WM_ACTIVATE, api.WA_INACTIVE, 0);
    try drain(w, &got);
    try testing.expect(!w.platform().windowState().activated);
    try testing.expectEqual(1, got.items.len);
    try testing.expect(!got.items[0].kind.window_state.activated);
}

test "the file dialog is made and set up (not shown)" {
    const dialog = platform.win32.dialog;
    var p = dialog.prepare(gpa, .{
        .title = "Open photos",
        .accept_label = "Open",
        .multiple = true,
        .filters = &.{ .{ .name = "RAW photos", .globs = &.{ "*.orf", "*.ORF", "*.dng" } }, .{ .name = "All files", .globs = &.{"*"} } },
        .folder = "C:\\",
    }) catch |e| switch (e) {
        // No shell to make it with.
        error.DialogFailed => return error.SkipZigTest,
        else => return e,
    };
    defer p.deinit();
    const f = try p.flags();
    try testing.expect(f & 0x200 != 0); // FOS_ALLOWMULTISELECT
    try testing.expect(f & 0x40 != 0); // FOS_FORCEFILESYSTEM
}
