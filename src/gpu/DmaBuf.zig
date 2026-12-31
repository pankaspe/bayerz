//! A buffer in device memory of its own that another process can reach through a dma-buf file
//! descriptor (Linux): what a compositor shows without a copy. Kernels write it as they write
//! any device buffer, through `view`.

const std = @import("std");
const linux = @import("bz_core").linux;
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const Buffer = @import("Buffer.zig");

const DmaBuf = @This();

handle: vk.Buffer,
memory: vk.DeviceMemory,
size: u64,
/// The dma-buf, ours until `deinit` (send copies of it).
fd: i32,

pub fn init(c: *Context, size: u64, usage: vk.BufferUsageFlags) Context.Error!DmaBuf {
    if (!c.dma_buf) return error.NoDmaBuf;
    if (size == 0) return error.EmptyBuffer;
    if (size > c.max_allocation or (usage.storage_buffer and size > c.max_buffer)) return error.TooLarge;
    const handle_types: vk.ExternalMemoryHandleTypeFlags = .{ .dma_buf = true };
    var flags = usage;
    flags.transfer_src = true;
    flags.transfer_dst = true;
    var properties: vk.ExternalBufferProperties = .{ .external_memory_properties = .{} };
    c.instance.commands.getPhysicalDeviceExternalBufferProperties(c.physical, &.{ .usage = flags, .handle_type = handle_types }, &properties);
    if (!properties.external_memory_properties.external_memory_features.exportable) return error.NoDmaBuf;

    const cmd = &c.device.commands;
    const dev = c.device.handle;
    const external: vk.ExternalMemoryBufferCreateInfo = .{ .handle_types = handle_types };
    var handle: vk.Buffer = .null_handle;
    _ = try vk.check(cmd.createBuffer(dev, &.{ .p_next = &external, .size = size, .usage = flags, .sharing_mode = .exclusive }, null, &handle));
    errdefer cmd.destroyBuffer(dev, handle, null);
    var req: vk.MemoryRequirements = undefined;
    cmd.getBufferMemoryRequirements(dev, handle, &req);
    const kind = c.findMemoryType(req.memory_type_bits, .{ .device_local = true }, .{}) catch
        try c.findMemoryType(req.memory_type_bits, .{}, .{});
    // An allocation of its own: what is exported is the whole of it.
    const dedicated: vk.MemoryDedicatedAllocateInfo = .{ .buffer = handle };
    const exported: vk.ExportMemoryAllocateInfo = .{ .p_next = &dedicated, .handle_types = handle_types };
    var memory: vk.DeviceMemory = .null_handle;
    _ = try vk.check(cmd.allocateMemory(dev, &.{ .p_next = &exported, .allocation_size = req.size, .memory_type_index = kind }, null, &memory));
    errdefer cmd.freeMemory(dev, memory, null);
    _ = try vk.check(cmd.bindBufferMemory(dev, handle, memory, 0));
    var fd: c_int = -1;
    _ = try vk.check(cmd.getMemoryFdKHR.?(dev, &.{ .memory = memory, .handle_type = handle_types }, &fd));
    return .{ .handle = handle, .memory = memory, .size = size, .fd = fd };
}

pub fn deinit(d: *DmaBuf, c: *Context) void {
    _ = linux.close(d.fd);
    c.device.commands.destroyBuffer(c.device.handle, d.handle, null);
    c.device.commands.freeMemory(c.device.handle, d.memory, null);
    d.* = undefined;
}

/// The buffer as kernels and recordings take it. Never `deinit` it: `DmaBuf.deinit` does.
pub fn view(d: DmaBuf) Buffer {
    return .{ .handle = d.handle, .size = d.size, .location = .device, .allocation = undefined, .bytes = &.{} };
}
