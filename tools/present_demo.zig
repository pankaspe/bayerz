//! Frames made on the GPU shown in a Wayland window, timed: the test pattern, moving, redrawn
//! as fast as the compositor takes frames. Prints the path used (dma-buf or a copy through
//! shared memory) and what a frame cost.
//! `--mode auto|dmabuf|shm`, `--frames N` (default 600), `--size WxH`, `--system-bar`; the top 32 pixels move the window.

const std = @import("std");
const platform = @import("bz_platform");
const gpu = @import("bz_gpu");
const kernels = @import("bz_kernels");
const present = @import("bz_present");
const Window = platform.wayland.Window;
const Presenter = present.Presenter;

const usage = "usage: present-demo [--mode auto|dmabuf|shm] [--frames N] [--size WxH] [--system-bar]";

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var options: Window.Options = .{ .title = "Bayerz — present demo" };
    var mode: ?Presenter.Mode = null;
    var frames: u32 = 600;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        const arg = args[a];
        if (std.mem.eql(u8, arg, "--system-bar")) {
            options.system_bar = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--mode")) {
            a += 1;
            mode = if (std.mem.eql(u8, args[a], "dmabuf")) .dmabuf else if (std.mem.eql(u8, args[a], "shm")) .shm_copy else if (std.mem.eql(u8, args[a], "auto")) null else {
                std.log.err(usage, .{});
                return 2;
            };
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--frames")) {
            a += 1;
            frames = try std.fmt.parseInt(u32, args[a], 10);
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--size")) {
            a += 1;
            var it = std.mem.splitScalar(u8, args[a], 'x');
            options.width = try std.fmt.parseInt(u32, it.next() orelse "", 10);
            options.height = try std.fmt.parseInt(u32, it.next() orelse "", 10);
        } else {
            std.log.err(usage, .{});
            return 2;
        }
    }

    var c = try gpu.Context.init(gpa, .{ .validation = false });
    defer c.deinit();
    const env: platform.wayland.Env = .{
        .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
    };
    const w = try Window.open(gpa, env, options);
    defer w.deinit();
    const p = w.platform();
    const bar: platform.Chrome = .{ .bar = .{ .w = 1 << 16, .h = 32 } };
    p.setChrome(&bar);
    var kernel = try gpu.Kernel.init(&c, kernels.spirv.pattern, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.pattern.Push) });
    defer kernel.deinit(&c);
    var presenter = Presenter.init(&c, p, .{ .wayland = w }, .{ .mode = mode });
    defer presenter.deinit();
    if (mode == .dmabuf and presenter.mode != .dmabuf) {
        std.log.err("dma-buf not possible: {?t}", .{presenter.why_not});
        return 1;
    }

    const Sample = struct { wait: u64, gpu: u64, present: u64, interval: u64 };
    const samples = try gpa.alloc(Sample, frames);
    defer gpa.free(samples);
    var shown: u32 = 0;
    var ready = true;
    var last_ready: u64 = 0;
    var buf: [32]platform.Event = undefined;
    var size = p.windowGeometry().physical;
    const start = p.now();
    while (shown < frames) {
        if (ready) {
            const t = presenter.target() catch |err| switch (err) {
                error.FrameNotReady => {
                    ready = false;
                    continue;
                },
                else => return err,
            };
            const push: kernels.pattern.Push = .{ .width = t.width, .height = t.height, .offset = t.offset, .stride = t.stride, .frame = shown };
            try kernel.bind(&c, 0, &.{t.buffer});
            var r = try c.record();
            try r.dispatch(&kernel, 0, std.mem.asBytes(&push), .{ (t.width * t.height + 63) / 64, 1, 1 });
            try presenter.show(&r);
            const tm = presenter.timing;
            samples[shown] = .{ .wait = tm.wait, .gpu = tm.gpu, .present = tm.present, .interval = 0 };
            shown += 1;
            ready = false;
        }
        const batch = p.wait(&buf, null) catch |err| {
            std.log.err("{t} ({?})", .{ err, w.last_error });
            return 1;
        };
        for (batch.events) |e| switch (e.kind) {
            .frame_ready => {
                ready = true;
                if (last_ready != 0 and shown > 0) samples[shown - 1].interval = e.time - last_ready;
                last_ready = e.time;
            },
            .resize => |g| size = g.physical,
            .close => break,
            else => {},
        };
        if (batch.events.len > 0 and batch.events[batch.events.len - 1].kind == .close) break;
    }
    const elapsed = p.now() - start;
    if (presenter.why_not) |why| std.log.info("device: {s}; path: {t} (dma-buf not used: {t})", .{ c.deviceName(), presenter.mode, why }) else std.log.info("device: {s}; path: {t}", .{ c.deviceName(), presenter.mode });
    std.log.info("{d} frames of {d}×{d} content ({d}×{d} buffer) in {d:.2} s: {d:.1} frames/s", .{ shown, size.w, size.h, w.layout().width, w.layout().height, ns(elapsed) / 1e3, @as(f64, @floatFromInt(shown)) / (ns(elapsed) / 1e3) });
    if (shown < 3) return 0;
    // The first frames make the buffers: left out.
    const kept = samples[3..shown];
    inline for (.{ "wait", "gpu", "present", "interval" }) |field| {
        const list = try gpa.alloc(u64, kept.len);
        defer gpa.free(list);
        for (kept, list) |s, *v| v.* = @field(s, field);
        std.mem.sort(u64, list, {}, std.sort.asc(u64));
        var sum: u64 = 0;
        for (list) |v| sum += v;
        std.log.info("{s:>8}: median {d:.3} ms, mean {d:.3} ms, p95 {d:.3} ms", .{ field, ns(list[list.len / 2]), ns(sum / list.len), ns(list[list.len * 95 / 100]) });
    }
    return 0;
}

fn ns(v: u64) f64 {
    return @as(f64, @floatFromInt(v)) / 1e6;
}
