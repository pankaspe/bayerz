//! A buffer of device memory the host can read and write (mapped for its whole life). The
//! memory is host-visible and coherent; device-local memory with staging comes with the GPU
//! memory manager.

const std = @import("std");
const vk = @import("vk.zig");
const Context = @import("Context.zig");

const Buffer = @This();

handle: vk.Buffer,
memory: vk.DeviceMemory,
size: u64,
/// All `size` bytes, mapped.
bytes: []u8,

pub fn init(c: *const Context, size: u64, usage: vk.BufferUsageFlags) Context.Error!Buffer {
    const cmd = &c.device.commands;
    const dev = c.device.handle;
    var handle: vk.Buffer = .null_handle;
    _ = try vk.check(cmd.createBuffer(dev, &.{ .size = size, .usage = usage, .sharing_mode = .exclusive }, null, &handle));
    errdefer cmd.destroyBuffer(dev, handle, null);

    var req: vk.MemoryRequirements = undefined;
    cmd.getBufferMemoryRequirements(dev, handle, &req);
    const kind = try c.findMemoryType(req.memory_type_bits, .{ .host_visible = true, .host_coherent = true });
    var memory: vk.DeviceMemory = .null_handle;
    _ = try vk.check(cmd.allocateMemory(dev, &.{
        .allocation_size = req.size,
        .memory_type_index = kind,
    }, null, &memory));
    errdefer cmd.freeMemory(dev, memory, null);
    _ = try vk.check(cmd.bindBufferMemory(dev, handle, memory, 0));

    var mapped: ?*anyopaque = null;
    _ = try vk.check(cmd.mapMemory(dev, memory, 0, vk.whole_size, .{}, &mapped));
    const ptr: [*]u8 = @ptrCast(mapped.?);
    return .{ .handle = handle, .memory = memory, .size = size, .bytes = ptr[0..@intCast(size)] };
}

pub fn deinit(b: *Buffer, c: *const Context) void {
    const cmd = &c.device.commands;
    cmd.unmapMemory(c.device.handle, b.memory);
    cmd.destroyBuffer(c.device.handle, b.handle, null);
    cmd.freeMemory(c.device.handle, b.memory, null);
    b.* = undefined;
}

/// The contents as `T`s (the buffer's size need not be a multiple of `T`'s).
pub fn items(b: Buffer, comptime T: type) []T {
    return @alignCast(std.mem.bytesAsSlice(T, b.bytes[0 .. b.bytes.len / @sizeOf(T) * @sizeOf(T)]));
}
