const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const vk = @import("../vk.zig");
const Context = @import("../Context.zig");
const Buffer = @import("../Buffer.zig");
const Kernel = @import("../Kernel.zig");

/// A context with validation on when the layer is installed; no Vulkan, no test.
fn openOrSkip() !Context {
    return Context.init(testing.allocator, .{ .validation = true }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return error.SkipZigTest,
        else => return e,
    };
}

test "a context names its device and finds host memory" {
    var c = try openOrSkip();
    defer c.deinit();
    try testing.expect(c.deviceName().len > 0);
    _ = try c.findMemoryType(std.math.maxInt(u32), .{ .host_visible = true, .host_coherent = true }, .{});
    try testing.expectError(error.NoMemoryType, c.findMemoryType(0, .{ .host_visible = true }, .{}));
    try c.waitIdle();
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "the cards of the machine, each once; one asked for is used, one not there leaves the best" {
    var c = try openOrSkip();
    defer c.deinit();
    const used = c.card();
    try testing.expectEqualStrings(c.deviceName(), used.name());
    const cards = try c.cards(testing.allocator);
    defer testing.allocator.free(cards);
    var found = false;
    for (cards, 0..) |x, i| {
        if (std.meta.eql(x.id, used.id)) found = true;
        for (cards[0..i]) |y| try testing.expect(!std.meta.eql(x.id, y.id));
    }
    try testing.expect(found);
    const alone = try Context.listCards(testing.allocator);
    defer testing.allocator.free(alone);
    try testing.expectEqual(cards.len, alone.len);

    const last = cards[cards.len - 1].id;
    for ([_]Context.CardId{ last, .{ .vendor = 0xffff_ffff, .device = 1 } }, [_]Context.CardId{ last, used.id }) |ask, get| {
        var other = try Context.init(testing.allocator, .{ .card = ask });
        defer other.deinit();
        try testing.expectEqual(get, other.card().id);
    }
}

test "a buffer is mapped and zero-sized views are empty" {
    var c = try openOrSkip();
    defer c.deinit();
    var b = try Buffer.init(&c, 4096, .{ .storage_buffer = true }, .host);
    defer b.deinit(&c);
    @memset(b.bytes, 7);
    try testing.expectEqual(@as(usize, 4096), b.bytes.len);
    try testing.expectEqual(@as(usize, 256), b.items(core.Pixel).len);
    try testing.expectEqual(@as(u8, 7), b.bytes[4095]);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "the exposure kernel runs on the device" {
    var c = try openOrSkip();
    defer c.deinit();
    const count: u32 = 1000; // not a multiple of the workgroup: the guard is exercised
    var buffer = try Buffer.init(&c, @as(u64, count) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .host);
    defer buffer.deinit(&c);
    const pixels = buffer.items(core.Pixel);
    for (pixels, 0..) |*p, i| {
        const t: f32 = @floatFromInt(i);
        p.* = .{ t * 0.001, 1.5 - t * 0.002, t, 0.25 };
    }
    const before = try testing.allocator.dupe(core.Pixel, pixels);
    defer testing.allocator.free(before);

    var kernel = try Kernel.init(&c, kernels.spirv.exposure, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.exposure.Push) });
    defer kernel.deinit(&c);
    try kernel.bind(&c, 0, &.{buffer});
    const push: kernels.exposure.Push = .{ .factor = kernels.exposure.gain(1.5), .count = count };
    try kernel.dispatch(&c, std.mem.asBytes(&push), .{ (count + 63) / 64, 1, 1 });

    // The same function the CPU runs: the same bits.
    for (before, pixels) |b, p| {
        const want = kernels.exposure.pixel(b, push.factor);
        try testing.expectEqual(@as([4]f32, want), @as([4]f32, p));
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
    try testing.expectEqual(@as(u32, 0), c.validationWarnings());

    // A second run on the same kernel, with the wrong push size refused.
    try testing.expectError(error.WrongPushSize, kernel.dispatch(&c, std.mem.asBytes(&push)[0..4], .{ 1, 1, 1 }));
}

test "a kernel of the wrong shape is refused before it runs" {
    var c = try openOrSkip();
    defer c.deinit();
    var kernel = try Kernel.init(&c, kernels.spirv.exposure, .{ .buffers = 1, .push_bytes = 8 });
    defer kernel.deinit(&c);
    try testing.expectError(error.TooManyBuffers, kernel.bind(&c, 0, &.{}));
    try testing.expectError(error.NoSuchSet, kernel.bind(&c, 3, &.{}));
}

/// Each round: a device buffer made, filled through a recording, written through the staging
/// buffer, read back through the readback buffer, freed.
fn churn(c: *Context, seed: u32, rounds: u32, failed: *std.atomic.Value(bool)) void {
    churnRounds(c, seed, rounds) catch failed.store(true, .release);
}

fn churnRounds(c: *Context, seed: u32, rounds: u32) !void {
    var data: [4096]u32 = undefined;
    var back: [4096]u32 = undefined;
    for (0..rounds) |round| {
        const n = 1024 + (seed * 997 + @as(u32, @intCast(round)) * 131) % 3072;
        var b = try Buffer.init(c, n * 4, .{ .storage_buffer = true }, .device);
        defer b.deinit(c);
        var r = try c.record();
        errdefer r.deinit();
        try r.fill(b, 0, n * 4, seed);
        try r.submit();
        try c.download(b, 0, std.mem.sliceAsBytes(back[0..n]));
        for (back[0..n]) |v| if (v != seed) return error.Mixed;
        for (data[0..n], 0..) |*v, i| v.* = seed ^ @as(u32, @intCast(i));
        try c.upload(b, 0, std.mem.sliceAsBytes(data[0..n]));
        try c.download(b, 0, std.mem.sliceAsBytes(back[0..n]));
        if (!std.mem.eql(u32, data[0..n], back[0..n])) return error.Mixed;
    }
}

test "two threads use one context at once: buffers, recordings and transfers never mix" {
    var c = try openOrSkip();
    defer c.deinit();
    var failed: std.atomic.Value(bool) = .init(false);
    var threads: [3]std.Thread = undefined;
    for (&threads, 0..) |*t, i| t.* = try std.Thread.spawn(.{}, churn, .{ &c, @as(u32, @intCast(i)) + 1, 60, &failed });
    for (threads) |t| t.join();
    try testing.expect(!failed.load(.acquire));
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}
