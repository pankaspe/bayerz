//! Device memory in a few big blocks, not one `vkAllocateMemory` per buffer (drivers allow
//! only a few thousand, and each call is slow). A block is one allocation of a memory type,
//! cut up by a `BlockAllocator`; a request too big for sharing gets a block of its own, given
//! back as soon as it is freed. Not thread-safe: one context, one thread.

const std = @import("std");
const Allocator = std.mem.Allocator;
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const BlockAllocator = @import("block_allocator.zig").BlockAllocator;

const Memory = @This();

/// Size of a shared block.
pub const block_size: u64 = 128 << 20;
/// Requests above this get a block of their own.
pub const dedicated_over: u64 = 32 << 20;

pub const Block = struct {
    memory: vk.DeviceMemory,
    size: u64,
    type_index: u32,
    dedicated: bool,
    ranges: BlockAllocator,
    /// The whole block mapped, for host-visible types.
    mapped: ?[*]u8,
    /// Live allocations.
    live: u32,
};

pub const Allocation = struct {
    block: *Block,
    offset: u64,
    size: u64,

    /// The allocation's bytes if its memory is host-visible, else empty.
    pub fn bytes(a: Allocation) []u8 {
        const base = a.block.mapped orelse return &.{};
        return (base + a.offset)[0..@intCast(a.size)];
    }
};

gpa: Allocator,
/// Blocks of each memory type (a device has at most 32 types).
blocks: [32]std.ArrayList(*Block) = @splat(.empty),
/// Bytes of device memory held by blocks, for the tests and for reports.
reserved: u64 = 0,

pub fn init(gpa: Allocator) Memory {
    return .{ .gpa = gpa };
}

/// Frees every block. Allocations still live are a bug of the caller (reported in debug builds).
pub fn deinit(m: *Memory, c: *const Context) void {
    for (&m.blocks) |*list| {
        for (list.items) |b| {
            std.debug.assert(b.live == 0);
            m.release(c, b);
        }
        list.deinit(m.gpa);
    }
    m.* = undefined;
}

fn release(m: *Memory, c: *const Context, b: *Block) void {
    const cmd = &c.device.commands;
    if (b.mapped != null) cmd.unmapMemory(c.device.handle, b.memory);
    cmd.freeMemory(c.device.handle, b.memory, null);
    m.reserved -= b.size;
    b.ranges.deinit();
    m.gpa.destroy(b);
}

pub fn alloc(m: *Memory, c: *const Context, type_index: u32, size: u64, alignment: u64) Context.Error!Allocation {
    const list = &m.blocks[type_index];
    if (size <= dedicated_over) {
        for (list.items) |b| {
            if (b.dedicated) continue;
            if (try b.ranges.alloc(size, alignment)) |offset| {
                b.live += 1;
                return .{ .block = b, .offset = offset, .size = size };
            }
        }
    }
    const dedicated = size > dedicated_over;
    const b = try m.newBlock(c, type_index, if (dedicated) size else block_size, dedicated);
    errdefer m.destroyNewest(c, type_index);
    const offset = (try b.ranges.alloc(size, alignment)) orelse unreachable;
    b.live += 1;
    return .{ .block = b, .offset = offset, .size = size };
}

pub fn free(m: *Memory, c: *const Context, a: Allocation) void {
    const b = a.block;
    // If the range cannot be recorded (no memory for the list) it stays lost until the block
    // goes: a leak of address space, not of correctness.
    b.ranges.free(a.offset, a.size) catch {};
    b.live -= 1;
    if (b.live > 0) return;
    const list = &m.blocks[b.type_index];
    // An empty shared block is kept unless another shared block of the type can take over (a
    // dedicated block cannot: it goes with its buffer).
    if (!b.dedicated) {
        var others: usize = 0;
        for (list.items) |x| others += @intFromBool(x != b and !x.dedicated);
        if (others == 0) return;
    }
    for (list.items, 0..) |x, i| {
        if (x == b) {
            _ = list.swapRemove(i);
            break;
        }
    }
    m.release(c, b);
}

fn newBlock(m: *Memory, c: *const Context, type_index: u32, size: u64, dedicated: bool) Context.Error!*Block {
    const cmd = &c.device.commands;
    const dev = c.device.handle;
    const b = try m.gpa.create(Block);
    errdefer m.gpa.destroy(b);
    var ranges = try BlockAllocator.init(m.gpa, size);
    errdefer ranges.deinit();
    try m.blocks[type_index].ensureUnusedCapacity(m.gpa, 1);
    var memory: vk.DeviceMemory = .null_handle;
    _ = try vk.check(cmd.allocateMemory(dev, &.{ .allocation_size = size, .memory_type_index = type_index }, null, &memory));
    errdefer cmd.freeMemory(dev, memory, null);
    var mapped: ?[*]u8 = null;
    if (c.memory_properties.memory_types[type_index].property_flags.host_visible) {
        var ptr: ?*anyopaque = null;
        _ = try vk.check(cmd.mapMemory(dev, memory, 0, vk.whole_size, .{}, &ptr));
        mapped = @ptrCast(ptr.?);
    }
    b.* = .{ .memory = memory, .size = size, .type_index = type_index, .dedicated = dedicated, .ranges = ranges, .mapped = mapped, .live = 0 };
    m.blocks[type_index].appendAssumeCapacity(b);
    m.reserved += size;
    return b;
}

/// Takes back the block `newBlock` just made (the last of its list), when the request fails.
fn destroyNewest(m: *Memory, c: *const Context, type_index: u32) void {
    const b = m.blocks[type_index].pop().?;
    m.release(c, b);
}
