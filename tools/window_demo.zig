//! A Wayland window to look at by hand: a test pattern redrawn at every size, closed by the
//! compositor's close. `--own-decorations` asks for our title bar, `--seconds N` closes it
//! after N seconds.

const std = @import("std");
const platform = @import("bz_platform");
const Window = platform.wayland.Window;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var options: Window.Options = .{ .title = "Bayerz — window demo" };
    var seconds: ?u64 = null;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        if (std.mem.eql(u8, args[a], "--own-decorations")) {
            options.own_decorations = true;
        } else if (std.mem.eql(u8, args[a], "--seconds") and a + 1 < args.len) {
            a += 1;
            seconds = try std.fmt.parseInt(u64, args[a], 10);
        } else {
            std.log.err("usage: window-demo [--own-decorations] [--seconds N]", .{});
            return 2;
        }
    }

    const env: platform.wayland.Env = .{
        .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
    };
    const w = try Window.open(gpa, env, options);
    defer w.deinit();
    const p = w.platform();
    std.log.info("decorations: {t}", .{w.decorations});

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
            std.log.err("{t} ({?})", .{ err, w.last_error });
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
            else => {},
        };
    }
    std.log.info("{d} frames", .{frames});
    return 0;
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
