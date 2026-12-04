//! A buffer of device memory. `host` buffers are mapped for their whole life (`bytes`) and
//! coherent: the CPU reads and writes them directly. `device` buffers live in the device's own
//! memory, as fast as it gets, and are reached through `Context.upload` and `download`.
//! Memory comes from `Memory`, so many buffers share a few allocations.

const std = @import("std");
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const Memory = @import("Memory.zig");

const Buffer = @This();

/// `host`: for the CPU to write (uploads) or read a little; `readback`: for the CPU to read
/// what the device wrote, in cached memory (reading uncached memory is ten times slower);
/// `device`: the device's own memory.
pub const Location = enum { host, readback, device };

handle: vk.Buffer,
size: u64,
location: Location,
allocation: Memory.Allocation,
/// All `size` bytes of a host or readback buffer; empty for a device buffer.
bytes: []u8,

pub fn init(c: *Context, size: u64, usage: vk.BufferUsageFlags, location: Location) Context.Error!Buffer {
    if (size == 0) return error.EmptyBuffer;
    // A descriptor covers a buffer whole, and a buffer has one allocation: both have limits.
    if (size > c.max_allocation or (usage.storage_buffer and size > c.max_buffer)) return error.TooLarge;
    const cmd = &c.device.commands;
    const dev = c.device.handle;
    var flags = usage;
    // Anything on the device is filled and emptied by copies.
    if (location == .device) {
        flags.transfer_src = true;
        flags.transfer_dst = true;
    }
    var handle: vk.Buffer = .null_handle;
    _ = try vk.check(cmd.createBuffer(dev, &.{ .size = size, .usage = flags, .sharing_mode = .exclusive }, null, &handle));
    errdefer cmd.destroyBuffer(dev, handle, null);

    var req: vk.MemoryRequirements = undefined;
    cmd.getBufferMemoryRequirements(dev, handle, &req);
    const kind = switch (location) {
        .host => try c.findMemoryType(req.memory_type_bits, .{ .host_visible = true, .host_coherent = true }, .{}),
        // Cached and coherent if the device has it; else plain host memory, slow to read.
        .readback => c.findMemoryType(req.memory_type_bits, .{ .host_visible = true, .host_coherent = true, .host_cached = true }, .{}) catch
            try c.findMemoryType(req.memory_type_bits, .{ .host_visible = true, .host_coherent = true }, .{}),
        // Memory that is only the device's if there is any (the CPU-visible window is small on
        // many cards), else any memory that is local to it.
        .device => c.findMemoryType(req.memory_type_bits, .{ .device_local = true }, .{ .host_visible = true }) catch
            try c.findMemoryType(req.memory_type_bits, .{ .device_local = true }, .{}),
    };
    const allocation = blk: {
        Context.Locks.hold(&c.locks.memory);
        defer c.locks.memory.unlock();
        break :blk try c.memory.alloc(c, kind, req.size, req.alignment);
    };
    errdefer {
        Context.Locks.hold(&c.locks.memory);
        c.memory.free(c, allocation);
        c.locks.memory.unlock();
    }
    _ = try vk.check(cmd.bindBufferMemory(dev, handle, allocation.block.memory, allocation.offset));
    return .{
        .handle = handle,
        .size = size,
        .location = location,
        .allocation = allocation,
        .bytes = if (location != .device) allocation.bytes()[0..@intCast(size)] else &.{},
    };
}

pub fn deinit(b: *Buffer, c: *Context) void {
    c.device.commands.destroyBuffer(c.device.handle, b.handle, null);
    Context.Locks.hold(&c.locks.memory);
    defer c.locks.memory.unlock();
    c.memory.free(c, b.allocation);
    b.* = undefined;
}

/// The contents of a host buffer as `T`s (the size need not be a multiple of `T`'s).
pub fn items(b: Buffer, comptime T: type) []T {
    return @alignCast(std.mem.bytesAsSlice(T, b.bytes[0 .. b.bytes.len / @sizeOf(T) * @sizeOf(T)]));
}
