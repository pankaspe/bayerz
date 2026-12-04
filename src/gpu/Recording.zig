//! A list of commands for the device (one Vulkan command buffer): dispatches of kernels and
//! copies between buffers, run in order when `submit` is called, which waits for the end.
//! Every command is followed by a barrier, so each one sees what the one before wrote: a
//! picture can stay on the device from the first kernel to the last, with no trip to the host
//! in between.

const std = @import("std");
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const Buffer = @import("Buffer.zig");
const Kernel = @import("Kernel.zig");

const Recording = @This();

context: *const Context,
/// Its own, so recordings on two threads never share one.
pool: vk.CommandPool,
buffer: vk.CommandBuffer,
/// The command buffer is still ours: not yet submitted, not yet given back.
open: bool,

pub fn begin(c: *const Context) Context.Error!Recording {
    const cmd = &c.device.commands;
    var pool: vk.CommandPool = .null_handle;
    _ = try vk.check(cmd.createCommandPool(c.device.handle, &.{
        .flags = .{ .transient = true },
        .queue_family_index = c.queue_family,
    }, null, &pool));
    // The pool frees its buffer with it.
    errdefer cmd.destroyCommandPool(c.device.handle, pool, null);
    var buffer: vk.CommandBuffer = .null_handle;
    _ = try vk.check(cmd.allocateCommandBuffers(c.device.handle, &.{
        .command_pool = pool,
        .level = .primary,
        .command_buffer_count = 1,
    }, @ptrCast(&buffer)));
    _ = try vk.check(cmd.beginCommandBuffer(buffer, &.{ .flags = .{ .one_time_submit = true } }));
    return .{ .context = c, .pool = pool, .buffer = buffer, .open = true };
}

/// Gives the command buffer back without running it (after an error). Harmless on a recording
/// already submitted or given back, so an `errdefer` may stand next to `submit`, which gives it
/// back itself.
pub fn deinit(r: *Recording) void {
    if (!r.open) return;
    const c = r.context;
    c.device.commands.destroyCommandPool(c.device.handle, r.pool, null);
    r.open = false;
}

/// Runs `kernel` with its descriptor set number `set` (see `Kernel.bind`) over `groups`
/// workgroups; `push` is the push constants, as bytes.
pub fn dispatch(r: *Recording, kernel: *const Kernel, set: u32, push: []const u8, groups: [3]u32) Context.Error!void {
    if (push.len != kernel.description.push_bytes) return error.WrongPushSize;
    if (set >= kernel.sets.len) return error.NoSuchSet;
    const cmd = &r.context.device.commands;
    cmd.cmdBindPipeline(r.buffer, .compute, kernel.pipeline);
    cmd.cmdBindDescriptorSets(r.buffer, .compute, kernel.layout, 0, 1, @ptrCast(&kernel.sets[set]), 0, null);
    if (push.len > 0) cmd.cmdPushConstants(r.buffer, kernel.layout, .{ .compute = true }, 0, @intCast(push.len), push.ptr);
    cmd.cmdDispatch(r.buffer, groups[0], groups[1], groups[2]);
    r.barrier();
}

/// Copies `size` bytes between two buffers.
pub fn copy(r: *Recording, src: Buffer, src_offset: u64, dst: Buffer, dst_offset: u64, size: u64) void {
    std.debug.assert(src_offset + size <= src.size and dst_offset + size <= dst.size);
    const region: vk.BufferCopy = .{ .src_offset = src_offset, .dst_offset = dst_offset, .size = size };
    r.context.device.commands.cmdCopyBuffer(r.buffer, src.handle, dst.handle, 1, @ptrCast(&region));
    r.barrier();
}

/// Sets `size` bytes (a multiple of 4) of a buffer to the 32-bit `value`.
pub fn fill(r: *Recording, dst: Buffer, offset: u64, size: u64, value: u32) void {
    std.debug.assert(offset % 4 == 0 and size % 4 == 0 and offset + size <= dst.size);
    r.context.device.commands.cmdFillBuffer(r.buffer, dst.handle, offset, size, value);
    r.barrier();
}

/// What was written so far is there for the next command, and for the host after `submit`.
fn barrier(r: *Recording) void {
    const writes: vk.AccessFlags = .{ .shader_write = true, .transfer_write = true };
    const reads: vk.AccessFlags = .{ .shader_read = true, .shader_write = true, .transfer_read = true, .transfer_write = true, .host_read = true };
    const b: vk.MemoryBarrier = .{ .src_access_mask = writes, .dst_access_mask = reads };
    r.context.device.commands.cmdPipelineBarrier(
        r.buffer,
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

/// Ends the list, runs it and waits until the device is done. The recording is spent.
pub fn submit(r: *Recording) Context.Error!void {
    const c = r.context;
    const cmd = &c.device.commands;
    const dev = c.device.handle;
    defer r.deinit();
    _ = try vk.check(cmd.endCommandBuffer(r.buffer));
    var fence: vk.Fence = .null_handle;
    _ = try vk.check(cmd.createFence(dev, &.{}, null, &fence));
    defer cmd.destroyFence(dev, fence, null);
    const info: vk.SubmitInfo = .{ .command_buffer_count = 1, .p_command_buffers = @ptrCast(&r.buffer) };
    {
        Context.Locks.hold(&c.locks.queue);
        defer c.locks.queue.unlock();
        _ = try vk.check(cmd.queueSubmit(c.queue, 1, @ptrCast(&info), fence));
    }
    _ = try vk.check(cmd.waitForFences(dev, 1, @ptrCast(&fence), .true, std.math.maxInt(u64)));
}
