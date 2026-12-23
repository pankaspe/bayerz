//! A window to try by hand (Wayland on Linux, Win32 on Windows): a test pattern redrawn at
//! every size, closed by the window's close (or Escape). Every input event is logged; the cursor is a crosshair on
//! the right half; Ctrl+C copies the text typed so far, Ctrl+V logs the clipboard.
//! The top 32 pixels are a bar to move the window from (two clicks maximise, a right click
//! opens the window menu); `M` minimises. `--system-bar` asks the compositor for its title bar
//! (Wayland), `--seconds N` closes the window after N seconds.

const std = @import("std");
const builtin = @import("builtin");
const platform = @import("bz_platform");
const on_windows = builtin.os.tag == .windows;
const Window = if (on_windows) platform.win32.Window else platform.wayland.Window;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var options: Window.Options = .{ .title = "Bayerz — window demo" };
    var seconds: ?u64 = null;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        if (!on_windows and std.mem.eql(u8, args[a], "--system-bar")) {
            options.system_bar = true;
        } else if (std.mem.eql(u8, args[a], "--seconds") and a + 1 < args.len) {
            a += 1;
            seconds = try std.fmt.parseInt(u64, args[a], 10);
        } else {
            std.log.err("usage: window-demo [--system-bar] [--seconds N]", .{});
            return 2;
        }
    }

    const w = if (on_windows) try Window.open(gpa, options) else try Window.open(gpa, .{
        .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
    }, options);
    defer w.deinit();
    const p = w.platform();
    const g0 = p.windowGeometry();
    std.log.info("{d}×{d} at ×{d}", .{ g0.physical.w, g0.physical.h, g0.scale.factor() });
    if (!on_windows) std.log.info("decorations: {t}", .{w.decorations});
    const bar: platform.Chrome = .{ .bar = .{ .w = 1 << 16, .h = 32 } };
    p.setChrome(&bar);
    var typed: std.ArrayList(u8) = .empty;
    defer typed.deinit(gpa);
    var cross = false;
    var mbuf: [64]u8 = undefined;

    const start = p.now();
    var pixels: std.ArrayList(u32) = .empty;
    defer pixels.deinit(gpa);
    var ready = true;
    var dirty = true;
    var frames: u64 = 0;
    var buf: [32]platform.Event = undefined;
    while (true) {
        if (ready and dirty) {
            const size = p.windowGeometry().physical;
            try pixels.resize(gpa, @as(usize, size.w) * size.h);
            draw(pixels.items, size.w, size.h, frames);
            try p.present(.{ .width = size.w, .height = size.h, .stride = size.w, .pixels = pixels.items });
            ready = false;
            dirty = false;
            frames += 1;
        }
        const left: ?u64 = if (seconds) |s| (start + s * std.time.ns_per_s) -| p.now() else null;
        if (left) |l| if (l == 0) break;
        const batch = p.wait(&buf, left) catch |err| {
            if (on_windows) std.log.err("{t}", .{err}) else std.log.err("{t} ({?})", .{ err, w.last_error });
            return 1;
        };
        for (batch.events) |e| switch (e.kind) {
            .frame_ready => ready = true,
            .resize => |g| {
                std.log.info("resize: {d}×{d}", .{ g.physical.w, g.physical.h });
                dirty = true;
            },
            .close => {
                std.log.info("{d} frames", .{frames});
                return 0;
            },
            .pointer_enter, .pointer_motion => |m| {
                const right = m.pos.x >= p.windowGeometry().logical().w / 2;
                if (right != cross) {
                    cross = right;
                    p.setCursor(if (right) .crosshair else .default);
                }
                if (e.kind == .pointer_enter) std.log.info("pointer in at {d:.1},{d:.1}", .{ m.pos.x, m.pos.y });
            },
            .pointer_leave => std.log.info("pointer out", .{}),
            .pointer_button => |b| std.log.info("{t} {s} at {d:.1},{d:.1}{s}", .{ b.button, if (b.pressed) "down" else "up", b.pos.x, b.pos.y, modText(&mbuf, b.mods) }),
            .scroll => |sc| std.log.info("scroll {t} {d:.2},{d:.2} steps {d:.2},{d:.2}{s}", .{ sc.source, sc.delta.x, sc.delta.y, sc.steps.x, sc.steps.y, if (sc.stop) " stop" else "" }),
            .hold => std.log.info("fingers at rest", .{}),
            .zoom => |z| std.log.info("zoom ×{d:.3}", .{z.factor}),
            .key => |k| {
                std.log.info("key {t} {t} (code {d}){s}", .{ k.key, k.action, k.scancode, modText(&mbuf, k.mods) });
                if (k.action == .release) continue;
                if (k.key == .escape) return 0;
                if (k.key == .m and !k.mods.ctrl) p.windowAction(.minimize);
                if (k.mods.ctrl and k.key == .c) {
                    if (p.setClipboard(typed.items)) |_| std.log.info("copied \"{s}\"", .{typed.items}) else |err| std.log.info("copy: {t}", .{err});
                } else if (k.mods.ctrl and k.key == .v) {
                    if (p.readClipboard(gpa)) |got| {
                        if (got) |t| {
                            defer gpa.free(t);
                            std.log.info("clipboard: \"{s}\"", .{t[0..@min(t.len, 200)]});
                        } else std.log.info("clipboard empty", .{});
                    } else |err| std.log.info("paste: {t}", .{err});
                } else if (k.key == .backspace and typed.items.len > 0) {
                    // Back to the start of the last character.
                    var n = typed.items.len - 1;
                    while (n > 0 and typed.items[n] & 0xc0 == 0x80) n -= 1;
                    typed.shrinkRetainingCapacity(n);
                }
            },
            .text => |t| {
                try typed.appendSlice(gpa, t.slice());
                std.log.info("text \"{s}\" → \"{s}\"", .{ t.slice(), typed.items });
            },
            .focus => |f| if (on_windows) std.log.info("focus {}", .{f}) else std.log.info("focus {}{s}{s}", .{ f, if (w.keyboard.keymap_error != null) ", keymap unread: " else "", if (w.keyboard.keymap_error) |err| @errorName(err) else "" }),
            .window_state => |st| std.log.info("state: maximized {} tiled {} fullscreen {} active {} system bar {}", .{ st.maximized, st.tiled, st.fullscreen, st.activated, st.system_bar }),
            .scale => |g| {
                std.log.info("scale ×{d}: {d}×{d}", .{ g.scale.factor(), g.physical.w, g.physical.h });
                dirty = true;
            },
        };
    }
    std.log.info("{d} frames", .{frames});
    return 0;
}

fn modText(buf: *[64]u8, m: platform.Modifiers) []const u8 {
    const names = [_][]const u8{ " +shift", " +ctrl", " +alt", " +super", " +caps", " +num" };
    const bits: u8 = @bitCast(m);
    var n: usize = 0;
    for (names, 0..) |name, i| if (bits & (@as(u8, 1) << @intCast(i)) != 0) {
        @memcpy(buf[n..][0..name.len], name);
        n += name.len;
    };
    return buf[0..n];
}

/// A grey ramp left to right, a 32-pixel checker, a white edge one pixel in: a wrong size,
/// stride or offset shows at once.
fn draw(px: []u32, w: u32, h: u32, frame: u64) void {
    for (0..h) |y| for (0..w) |x| {
        const ramp: u32 = @intCast(x * 255 / @max(w - 1, 1));
        const check: u32 = if (((x / 32) + (y / 32) + frame) % 2 == 0) 24 else 0;
        const v: u32 = @min(ramp / 2 + 40 + check, 255);
        const edge = x == 0 or y == 0 or x == w - 1 or y == h - 1;
        px[y * w + x] = if (edge) 0xffffffff else 0xff000000 | v << 16 | v << 8 | v;
    };
}
