const std = @import("std");
const builtin = @import("builtin");
const testing = std.testing;
const gpu = @import("bz_gpu");
const kernels = @import("bz_kernels");
const platform = @import("bz_platform");
const Presenter = @import("../Presenter.zig");

fn openOrSkip() !gpu.Context {
    return gpu.Context.init(testing.allocator, .{ .validation = true }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return error.SkipZigTest,
        else => return e,
    };
}

/// The test picture into the target, then shown.
fn drawPattern(c: *gpu.Context, p: *Presenter, kernel: *gpu.Kernel, frame: u32) !kernels.pattern.Push {
    const t = try p.target();
    const push: kernels.pattern.Push = .{ .width = t.width, .height = t.height, .offset = t.offset, .stride = t.stride, .frame = frame };
    try kernel.bind(c, 0, &.{t.buffer});
    var r = try c.record();
    errdefer r.deinit();
    try r.dispatch(kernel, 0, std.mem.asBytes(&push), .{ (t.width * t.height + 63) / 64, 1, 1 });
    try p.show(&r);
    return push;
}

test "through shared memory: what the device wrote is the frame the platform got" {
    var c = try openOrSkip();
    defer c.deinit();
    var h = try platform.Headless.init(testing.allocator, try .fromLogical(160, 90, .integer(2)));
    defer h.deinit();
    var kernel = try gpu.Kernel.init(&c, kernels.spirv.pattern, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.pattern.Push) });
    defer kernel.deinit(&c);

    var p = Presenter.init(&c, h.platform(), .none, .{});
    defer p.deinit();
    try testing.expectEqual(Presenter.Mode.shm_copy, p.mode);
    try testing.expectEqual(error.NotWayland, p.why_not.?);
    const push = try drawPattern(&c, &p, &kernel, 3);
    try testing.expectEqual(1, h.frames.items.len);
    const f = h.frames.items[0];
    try testing.expectEqual([2]u32{ 320, 180 }, [2]u32{ f.width, f.height });
    const want = try testing.allocator.alloc(u32, 320 * 180);
    defer testing.allocator.free(want);
    kernels.pattern.fill(want, push);
    try testing.expectEqualSlices(u32, want, f.pixels);
    // The next frame waits for the platform.
    try testing.expectError(error.FrameNotReady, drawPattern(&c, &p, &kernel, 4));
    try testing.expectEqual(0, c.validationErrors());

    var asked = Presenter.init(&c, h.platform(), .none, .{ .mode = .shm_copy });
    defer asked.deinit();
    try testing.expectEqual(null, asked.why_not);
}

test "through dma-buf on the real compositor: frames shown, the shadow copied in, corners rounded, buffers taken in turn" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    if (testing.environ.getPosix("BAYERZ_LIVE_WINDOW") == null) return error.SkipZigTest;
    const Window = platform.wayland.Window;
    var c = try openOrSkip();
    defer c.deinit();
    const env: platform.wayland.Env = .{
        .wayland_display = testing.environ.getPosix("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = testing.environ.getPosix("XDG_RUNTIME_DIR"),
    };
    const w = Window.open(testing.allocator, env, .{ .title = "Bayerz — presenter test" }) catch |err| switch (err) {
        error.NoCompositor => return error.SkipZigTest,
        else => return err,
    };
    defer w.deinit();
    var kernel = try gpu.Kernel.init(&c, kernels.spirv.pattern, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.pattern.Push) });
    defer kernel.deinit(&c);
    var p = Presenter.init(&c, w.platform(), .{ .wayland = w }, .{});
    defer p.deinit();
    if (p.why_not) |why| {
        std.log.warn("dma-buf not used: {t}", .{why});
        return error.SkipZigTest;
    }
    var events: [16]platform.Event = undefined;
    var frame: u32 = 0;
    var shown: u32 = 0;
    while (shown < 8) : (frame += 1) {
        const push = drawPattern(&c, &p, &kernel, frame) catch |err| switch (err) {
            error.FrameNotReady => {
                _ = try w.platform().wait(&events, 100 * std.time.ns_per_ms);
                continue;
            },
            else => return err,
        };
        shown += 1;
        try testing.expectEqual(Presenter.Mode.dmabuf, p.mode);
        // The buffer just lent holds the frame as drawn, the shadow around it, its corners cut.
        const s = p.slots[p.shown.?].?;
        const px = try testing.allocator.alloc(u32, @intCast(s.memory.size / 4));
        defer testing.allocator.free(px);
        try c.download(s.memory.view(), 0, std.mem.sliceAsBytes(px));
        const l = w.layout();
        if (l.x > 0) {
            try testing.expectEqual(l.shadowAt(0, 0), px[0]);
            try testing.expectEqual(l.shadowAt(l.x - 1, l.y + 20), px[(l.y + 20) * s.stride + l.x - 1]);
            try testing.expectEqual(l.shadowAt(l.x, l.y), px[l.y * s.stride + l.x]);
        }
        try testing.expectEqual(kernels.pattern.pixel(5 + 8, 7, push.width, push.height, push.frame), px[push.offset + 7 * s.stride + 5 + 8]);
    }
    try testing.expectEqual(0, c.validationErrors());
}
