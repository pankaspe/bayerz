//! Recordings sent in batches of bounded work: the pieces of a split dispatch and the batches
//! after the first give the same bits as one batch.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const Context = @import("../Context.zig");
const Buffer = @import("../Buffer.zig");
const Kernel = @import("../Kernel.zig");
const Recording = @import("../Recording.zig");
const k = @import("kernels_test.zig");

test "a piece: what fits in a batch, at least one workgroup" {
    const cmd = Recording.command_ns;
    try testing.expectEqual(@as(u64, 500), Recording.piece(cmd + 1000, 0, 2));
    try testing.expectEqual(@as(u64, 250), Recording.piece(cmd + 1000, 500, 2));
    // Full, or a workgroup dearer than the whole batch: one still goes.
    try testing.expectEqual(@as(u64, 1), Recording.piece(cmd + 1000, cmd + 1000, 2));
    try testing.expectEqual(@as(u64, 1), Recording.piece(cmd, 0, 0));
    try testing.expectEqual(@as(u64, 1), Recording.piece(1, 5, 1 << 40));
    try testing.expectEqual(@as(u64, (Context.default_batch_ns - cmd) / 128), Recording.piece(Context.default_batch_ns, 0, 128));
}

test "a batch: small on an integrated GPU or an unknown device, larger on a discrete card" {
    try testing.expectEqual(Context.default_batch_ns, Context.batchFor(.integrated_gpu));
    try testing.expectEqual(Context.default_batch_ns, Context.batchFor(.cpu));
    try testing.expectEqual(Context.default_batch_ns, Context.batchFor(.other));
    try testing.expectEqual(8 * Context.default_batch_ns, Context.batchFor(.discrete_gpu));
}

test "a recording in many small batches: split dispatches, copies and fills, the same as the CPU" {
    var c = try k.openOrSkip();
    defer c.deinit();
    const count: u32 = 5000; // 79 workgroups, the last one partial
    const bytes = @as(u64, count) * @sizeOf(core.Pixel);
    var a = try Buffer.init(&c, bytes, .{ .storage_buffer = true, .transfer_src = true, .transfer_dst = true }, .host);
    defer a.deinit(&c);
    var b = try Buffer.init(&c, bytes, .{ .storage_buffer = true, .transfer_src = true, .transfer_dst = true }, .host);
    defer b.deinit(&c);
    for (a.items(core.Pixel), 0..) |*p, i| {
        const t: f32 = @floatFromInt(i);
        p.* = .{ t * 0.001, 1.5 - t * 0.0002, t, 0.25 };
    }
    const before = try testing.allocator.dupe(core.Pixel, a.items(core.Pixel));
    defer testing.allocator.free(before);

    var kernel = try Kernel.init(&c, kernels.spirv.exposure, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.exposure.Push), .sets = 2, .group_ns = 100 });
    defer kernel.deinit(&c);
    try kernel.bind(&c, 0, &.{a});
    try kernel.bind(&c, 1, &.{b});
    const push: kernels.exposure.Push = .{ .factor = kernels.exposure.gain(0.5), .count = count };
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };

    // Three workgroups a batch: each dispatch in 27 pieces, every slot used many times.
    c.batch_ns = Recording.command_ns + 300;
    var r = try c.record();
    errdefer r.deinit();
    try r.dispatch(&kernel, 0, std.mem.asBytes(&push), groups);
    try r.fill(b, 0, bytes, 0);
    try r.copy(a, 0, b, 0, bytes);
    try r.dispatch(&kernel, 1, std.mem.asBytes(&push), groups);
    try r.dispatch(&kernel, 0, std.mem.asBytes(&push), groups);
    try testing.expect(r.batches > 50);
    try r.submit();

    for (before, a.items(core.Pixel), b.items(core.Pixel)) |p, got_a, got_b| {
        const once = kernels.exposure.pixel(p, push.factor);
        try testing.expectEqual(@as([4]f32, kernels.exposure.pixel(once, push.factor)), @as([4]f32, got_a));
        try testing.expectEqual(@as([4]f32, kernels.exposure.pixel(once, push.factor)), @as([4]f32, got_b));
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
    try testing.expectEqual(@as(u32, 0), c.validationWarnings());
}

test "a recording given back after batches were sent waits for them" {
    var c = try k.openOrSkip();
    defer c.deinit();
    var a = try Buffer.init(&c, 1 << 20, .{ .storage_buffer = true, .transfer_dst = true }, .device);
    defer a.deinit(&c);
    c.batch_ns = Recording.command_ns + 100;
    var r = try c.record();
    for (0..20) |i| try r.fill(a, 0, a.size, @intCast(i));
    try testing.expect(r.batches >= 19);
    r.deinit();
    r.deinit();
    try c.waitIdle();
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}
