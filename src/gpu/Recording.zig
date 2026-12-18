//! A list of commands for the device: dispatches of kernels and copies between buffers, run in
//! order; `submit` waits for the end. Every command is followed by a barrier, so each one sees
//! what the one before wrote: a picture can stay on the device from the first kernel to the
//! last, with no trip to the host in between.
//!
//! The list goes to the device in batches of bounded work (`Context.batch_ns`, estimated from
//! each kernel's cost), and a dispatch over more workgroups than a batch holds is split into
//! pieces: a driver resets a device that runs one batch too long without letting the
//! compositor in (i915: 640 ms), and a slow integrated GPU runs a whole develop for seconds.

const std = @import("std");
const builtin = @import("builtin");
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const Buffer = @import("Buffer.zig");
const Kernel = @import("Kernel.zig");

const Recording = @This();

/// Batches sent and not yet waited for, at most: the oldest is waited for before another goes.
const in_flight = 4;

/// The estimated cost of any command, on top of its work (the dispatch, its barrier).
pub const command_ns: u64 = 25_000;
/// A copy or fill: nanoseconds per this many bytes.
const bytes_per_ns: u64 = 256;

context: *const Context,
/// Its own, so recordings on two threads never share one.
pool: vk.CommandPool,
/// One command buffer and one fence per slot; slot `current` is being recorded.
buffers: [in_flight]vk.CommandBuffer = @splat(.null_handle),
fences: [in_flight]vk.Fence = @splat(.null_handle),
/// The slot's batch was sent and not yet waited for.
pending: [in_flight]bool = @splat(false),
current: u8 = 0,
/// The estimated work in the batch being recorded, in nanoseconds of the reference device.
spent: u64 = 0,
/// The batch being recorded holds a command.
filled: bool = false,
/// Batches sent so far.
batches: u32 = 0,
/// Time spent waiting for frames of the window's thread (`Context.yields_to_frames`), ns.
yielded_ns: u64 = 0,
/// The command buffers are still ours: not yet submitted, not yet given back.
open: bool,

pub fn begin(c: *const Context) Context.Error!Recording {
    const cmd = &c.device.commands;
    var pool: vk.CommandPool = .null_handle;
    _ = try vk.check(cmd.createCommandPool(c.device.handle, &.{
        .flags = .{ .transient = true, .reset_command_buffer = true },
        .queue_family_index = c.queue_family,
    }, null, &pool));
    var r: Recording = .{ .context = c, .pool = pool, .open = true };
    errdefer r.deinit();
    try r.start();
    return r;
}

/// Gives the command buffers back without running what is left (after an error), once the
/// batches already sent are done. Harmless on a recording already submitted or given back,
/// so an `errdefer` may stand next to `submit`, which gives them back itself.
pub fn deinit(r: *Recording) void {
    if (!r.open) return;
    const c = r.context;
    const cmd = &c.device.commands;
    const dev = c.device.handle;
    for (r.fences, r.pending) |f, p| {
        if (p) _ = cmd.waitForFences(dev, 1, @ptrCast(&f), .true, std.math.maxInt(u64));
        if (f != .null_handle) cmd.destroyFence(dev, f, null);
    }
    // The pool frees its buffers with it.
    cmd.destroyCommandPool(dev, r.pool, null);
    r.open = false;
}

/// Readies slot `current` for recording: its buffer and fence made the first time, else its
/// last batch waited for.
fn start(r: *Recording) Context.Error!void {
    const c = r.context;
    const cmd = &c.device.commands;
    const dev = c.device.handle;
    const i = r.current;
    if (r.buffers[i] == .null_handle) {
        _ = try vk.check(cmd.allocateCommandBuffers(dev, &.{
            .command_pool = r.pool,
            .level = .primary,
            .command_buffer_count = 1,
        }, @ptrCast(&r.buffers[i])));
        _ = try vk.check(cmd.createFence(dev, &.{}, null, &r.fences[i]));
    } else {
        if (r.pending[i]) {
            _ = try vk.check(cmd.waitForFences(dev, 1, @ptrCast(&r.fences[i]), .true, std.math.maxInt(u64)));
            r.pending[i] = false;
        }
        _ = try vk.check(cmd.resetFences(dev, 1, @ptrCast(&r.fences[i])));
        _ = try vk.check(cmd.resetCommandBuffer(r.buffers[i], .{}));
    }
    _ = try vk.check(cmd.beginCommandBuffer(r.buffers[i], &.{ .flags = .{ .one_time_submit = true } }));
    r.spent = 0;
    r.filled = false;
}

/// Ends the batch being recorded and sends it, without waiting.
fn send(r: *Recording) Context.Error!void {
    const c = r.context;
    const cmd = &c.device.commands;
    const i = r.current;
    _ = try vk.check(cmd.endCommandBuffer(r.buffers[i]));
    const info: vk.SubmitInfo = .{ .command_buffer_count = 1, .p_command_buffers = @ptrCast(&r.buffers[i]) };
    {
        Context.Locks.hold(&c.locks.queue);
        defer c.locks.queue.unlock();
        _ = try vk.check(cmd.queueSubmit(c.queue, 1, @ptrCast(&info), r.fences[i]));
    }
    r.pending[i] = true;
    r.batches += 1;
}

/// Makes room for `ns` of work: a batch already holding something and too full for it is
/// sent, and the next slot started.
fn room(r: *Recording, ns: u64) Context.Error!void {
    if (!r.filled or r.spent + ns <= r.context.batch_ns) return;
    if (r.context.yields_to_frames and r.context.locks.frame.waits()) try r.yieldToFrame();
    try r.send();
    r.current = (r.current + 1) % in_flight;
    try r.start();
}

/// The longest a recording leaves the device to a frame before its next batch.
const max_wait_ns = 100 * std.time.ns_per_ms;
const pause_ns = 250 * std.time.ns_per_us;

/// A frame is being made: the batches sent are waited for, then the next waits until the
/// frame is done (at most `max_pauses`), so the frame's work, and the compositor's, find
/// the device free.
fn yieldToFrame(r: *Recording) Context.Error!void {
    const c = r.context;
    const t0 = monotonic();
    defer {
        const spent = monotonic() -| t0;
        r.yielded_ns += spent;
        _ = c.locks.frame.yielded.fetchAdd(spent, .monotonic);
    }
    try r.awaitSent();
    // By the clock; by the count of pauses where there is none.
    const t1 = monotonic();
    var n: u32 = 0;
    while (c.locks.frame.waits() and monotonic() -| t1 < max_wait_ns and n < max_wait_ns / pause_ns) : (n += 1) pause();
}

/// Every batch sent is done.
fn awaitSent(r: *Recording) Context.Error!void {
    const c = r.context;
    for (r.fences, &r.pending) |f, *p| if (p.*) {
        _ = try vk.check(c.device.commands.waitForFences(c.device.handle, 1, @ptrCast(&f), .true, std.math.maxInt(u64)));
        p.* = false;
    };
}

fn pause() void {
    switch (builtin.os.tag) {
        .linux => _ = std.os.linux.nanosleep(&.{ .sec = 0, .nsec = pause_ns }, null),
        .windows => {
            // Relative, in 100 ns units; the system rounds it up to its timer's tick.
            const interval: std.os.windows.LARGE_INTEGER = -@as(i64, pause_ns / 100);
            _ = std.os.windows.ntdll.NtDelayExecution(.FALSE, &interval);
        },
        else => std.Thread.yield() catch {},
    }
}

fn monotonic() u64 {
    switch (builtin.os.tag) {
        .linux => {
            var ts: std.os.linux.timespec = undefined;
            _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
            return @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
        },
        .windows => {
            var count: std.os.windows.LARGE_INTEGER = 0;
            var hz: std.os.windows.LARGE_INTEGER = 0;
            _ = std.os.windows.ntdll.RtlQueryPerformanceCounter(&count);
            _ = std.os.windows.ntdll.RtlQueryPerformanceFrequency(&hz);
            if (hz <= 0 or count < 0) return 0;
            const c: u128 = @intCast(count);
            return @intCast(c * std.time.ns_per_s / @as(u128, @intCast(hz)));
        },
        else => return 0,
    }
}

/// How many workgroups of a kernel costing `group_ns` each fit in a batch of `batch_ns` with
/// `spent` already in it (at least one: a workgroup is never cut).
pub fn piece(batch_ns: u64, spent: u64, group_ns: u64) u64 {
    const left = batch_ns -| spent -| command_ns;
    return @max(1, left / @max(1, group_ns));
}

/// Runs `kernel` with its descriptor set number `set` (see `Kernel.bind`) over `groups`
/// workgroups; `push` is the push constants, as bytes. Split along the first dimension when
/// it is more work than a batch holds (the kernels see the same workgroup ids).
pub fn dispatch(r: *Recording, kernel: *const Kernel, set: u32, push: []const u8, groups: [3]u32) Context.Error!void {
    return r.dispatchWeighted(kernel, set, push, groups, 1);
}

/// `dispatch` of a run whose workgroups each cost `weight` times the kernel's `group_ns`.
pub fn dispatchWeighted(r: *Recording, kernel: *const Kernel, set: u32, push: []const u8, groups: [3]u32, weight: u32) Context.Error!void {
    if (push.len != kernel.description.push_bytes) return error.WrongPushSize;
    if (set >= kernel.sets.len) return error.NoSuchSet;
    const cmd = &r.context.device.commands;
    const rows = @as(u64, groups[1]) * groups[2];
    const group_ns = @as(u64, kernel.description.group_ns) * @max(1, weight) * rows;
    var done: u32 = 0;
    while (true) {
        const whole = @as(u64, groups[0] - done) * group_ns;
        try r.room(command_ns + @min(whole, r.context.batch_ns));
        const n: u32 = @intCast(@min(groups[0] - done, piece(r.context.batch_ns, r.spent, group_ns)));
        const b = r.buffers[r.current];
        cmd.cmdBindPipeline(b, .compute, kernel.pipeline);
        cmd.cmdBindDescriptorSets(b, .compute, kernel.layout, 0, 1, @ptrCast(&kernel.sets[set]), 0, null);
        if (push.len > 0) cmd.cmdPushConstants(b, kernel.layout, .{ .compute = true }, 0, @intCast(push.len), push.ptr);
        cmd.cmdDispatchBase(b, done, 0, 0, n, groups[1], groups[2]);
        r.spent += command_ns + n * group_ns;
        r.filled = true;
        done += n;
        if (done >= groups[0]) break;
        // The next piece may go in another batch: this one ends on a barrier, like any command.
        r.barrier();
    }
    r.barrier();
}

/// Copies `size` bytes between two buffers.
pub fn copy(r: *Recording, src: Buffer, src_offset: u64, dst: Buffer, dst_offset: u64, size: u64) Context.Error!void {
    std.debug.assert(src_offset + size <= src.size and dst_offset + size <= dst.size);
    try r.room(command_ns + size / bytes_per_ns);
    const region: vk.BufferCopy = .{ .src_offset = src_offset, .dst_offset = dst_offset, .size = size };
    r.context.device.commands.cmdCopyBuffer(r.buffers[r.current], src.handle, dst.handle, 1, @ptrCast(&region));
    r.spent += command_ns + size / bytes_per_ns;
    r.filled = true;
    r.barrier();
}

/// Sets `size` bytes (a multiple of 4) of a buffer to the 32-bit `value`.
pub fn fill(r: *Recording, dst: Buffer, offset: u64, size: u64, value: u32) Context.Error!void {
    std.debug.assert(offset % 4 == 0 and size % 4 == 0 and offset + size <= dst.size);
    try r.room(command_ns + size / bytes_per_ns);
    r.context.device.commands.cmdFillBuffer(r.buffers[r.current], dst.handle, offset, size, value);
    r.spent += command_ns + size / bytes_per_ns;
    r.filled = true;
    r.barrier();
}

/// What was written so far is there for the next command (in this batch or a later one), and
/// for the host after `submit`.
fn barrier(r: *Recording) void {
    const writes: vk.AccessFlags = .{ .shader_write = true, .transfer_write = true };
    const reads: vk.AccessFlags = .{ .shader_read = true, .shader_write = true, .transfer_read = true, .transfer_write = true, .host_read = true };
    const b: vk.MemoryBarrier = .{ .src_access_mask = writes, .dst_access_mask = reads };
    r.context.device.commands.cmdPipelineBarrier(
        r.buffers[r.current],
        .{ .compute_shader = true, .transfer = true },
        .{ .compute_shader = true, .transfer = true, .host = true },
        .{},
        1,
        @ptrCast(&b),
        0,
        null,
        0,
        null,
    );
}

/// Sends what is left and waits until the device is done with every batch. The recording is
/// spent.
pub fn submit(r: *Recording) Context.Error!void {
    defer r.deinit();
    try r.send();
    try r.awaitSent();
}
