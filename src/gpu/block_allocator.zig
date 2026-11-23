//! The bookkeeping of one block of device memory: which ranges are free. Pure arithmetic, no
//! Vulkan: the block itself is `Memory.zig`'s. Best fit, so small requests do not split the
//! big free ranges, and freed ranges merge with their neighbours.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Range = struct {
    offset: u64,
    size: u64,

    fn end(r: Range) u64 {
        return r.offset + r.size;
    }
};

pub const BlockAllocator = struct {
    gpa: Allocator,
    size: u64,
    /// Free ranges, sorted by offset, never touching one another.
    free_ranges: std.ArrayList(Range),

    pub fn init(gpa: Allocator, size: u64) Allocator.Error!BlockAllocator {
        var free_ranges: std.ArrayList(Range) = .empty;
        errdefer free_ranges.deinit(gpa);
        try free_ranges.ensureTotalCapacityPrecise(gpa, 1);
        free_ranges.appendAssumeCapacity(.{ .offset = 0, .size = size });
        return .{ .gpa = gpa, .size = size, .free_ranges = free_ranges };
    }

    pub fn deinit(a: *BlockAllocator) void {
        a.free_ranges.deinit(a.gpa);
        a.* = undefined;
    }

    /// The offset of `size` bytes aligned to `alignment` (a power of two), or null when no free
    /// range holds them.
    pub fn alloc(a: *BlockAllocator, size: u64, alignment: u64) Allocator.Error!?u64 {
        std.debug.assert(size > 0 and std.math.isPowerOfTwo(alignment));
        var best: ?usize = null;
        var best_waste: u64 = std.math.maxInt(u64);
        for (a.free_ranges.items, 0..) |r, i| {
            const start = std.mem.alignForward(u64, r.offset, alignment);
            if (start >= r.end() or r.end() - start < size) continue;
            const waste = r.size - size;
            if (waste < best_waste) {
                best = i;
                best_waste = waste;
            }
        }
        const i = best orelse return null;
        const r = a.free_ranges.items[i];
        const start = std.mem.alignForward(u64, r.offset, alignment);
        const tail: Range = .{ .offset = start + size, .size = r.end() - (start + size) };
        const head: Range = .{ .offset = r.offset, .size = start - r.offset };
        // The range becomes its head (alignment padding) and tail; either may be empty.
        // Only the split in two needs room for one more entry: ask for it first.
        if (head.size > 0 and tail.size > 0) try a.free_ranges.ensureUnusedCapacity(a.gpa, 1);
        if (head.size > 0 and tail.size > 0) {
            a.free_ranges.items[i] = head;
            a.free_ranges.insertAssumeCapacity(i + 1, tail);
        } else if (head.size > 0) {
            a.free_ranges.items[i] = head;
        } else if (tail.size > 0) {
            a.free_ranges.items[i] = tail;
        } else {
            _ = a.free_ranges.orderedRemove(i);
        }
        return start;
    }

    /// Gives a range back. It must be one `alloc` returned (the same offset and size).
    pub fn free(a: *BlockAllocator, offset: u64, size: u64) Allocator.Error!void {
        std.debug.assert(size > 0 and offset + size <= a.size);
        // The first free range that starts after the one given.
        var i: usize = 0;
        while (i < a.free_ranges.items.len and a.free_ranges.items[i].offset < offset) i += 1;
        const merges_before = i > 0 and a.free_ranges.items[i - 1].end() == offset;
        const merges_after = i < a.free_ranges.items.len and a.free_ranges.items[i].offset == offset + size;
        std.debug.assert(!(i > 0 and a.free_ranges.items[i - 1].end() > offset)); // freed twice
        std.debug.assert(!(i < a.free_ranges.items.len and a.free_ranges.items[i].offset < offset + size));
        if (merges_before and merges_after) {
            a.free_ranges.items[i - 1].size += size + a.free_ranges.items[i].size;
            _ = a.free_ranges.orderedRemove(i);
        } else if (merges_before) {
            a.free_ranges.items[i - 1].size += size;
        } else if (merges_after) {
            a.free_ranges.items[i].offset = offset;
            a.free_ranges.items[i].size += size;
        } else {
            try a.free_ranges.insert(a.gpa, i, .{ .offset = offset, .size = size });
        }
    }

    pub fn freeBytes(a: BlockAllocator) u64 {
        var total: u64 = 0;
        for (a.free_ranges.items) |r| total += r.size;
        return total;
    }

    /// Nothing is allocated.
    pub fn isEmpty(a: BlockAllocator) bool {
        return a.free_ranges.items.len == 1 and a.free_ranges.items[0].size == a.size;
    }
};

const testing = std.testing;

test "first and last, alignment, and a full block" {
    var a = try BlockAllocator.init(testing.allocator, 1000);
    defer a.deinit();
    try testing.expectEqual(@as(?u64, 0), try a.alloc(100, 1));
    try testing.expectEqual(@as(?u64, 128), try a.alloc(100, 64)); // padding 100..128 stays free
    try testing.expectEqual(@as(?u64, 100), try a.alloc(28, 4));
    try testing.expectEqual(@as(?u64, null), try a.alloc(900, 1));
    try testing.expectEqual(@as(?u64, 228), try a.alloc(772, 1));
    try testing.expectEqual(@as(?u64, null), try a.alloc(1, 1));
    try testing.expectEqual(@as(u64, 0), a.freeBytes());
}

test "freed ranges merge with both neighbours" {
    var a = try BlockAllocator.init(testing.allocator, 300);
    defer a.deinit();
    const x = (try a.alloc(100, 1)).?;
    const y = (try a.alloc(100, 1)).?;
    const z = (try a.alloc(100, 1)).?;
    try a.free(x, 100);
    try a.free(z, 100);
    try testing.expectEqual(@as(usize, 2), a.free_ranges.items.len);
    try a.free(y, 100);
    try testing.expect(a.isEmpty());
    try testing.expectEqual(@as(?u64, 0), try a.alloc(300, 1));
}

test "best fit leaves the large range whole" {
    var a = try BlockAllocator.init(testing.allocator, 1000);
    defer a.deinit();
    const small = (try a.alloc(50, 1)).?; // 0..50
    _ = try a.alloc(100, 1); // 50..150, keeps the hole below apart
    try a.free(small, 50); // free: 0..50 and 150..1000
    try testing.expectEqual(@as(?u64, 0), try a.alloc(40, 1)); // the 50 hole, not the 850 one
    try testing.expectEqual(@as(?u64, 150), try a.alloc(800, 1));
}

test "random allocations never overlap, and freeing them all restores the block" {
    var a = try BlockAllocator.init(testing.allocator, 1 << 20);
    defer a.deinit();
    var prng: std.Random.DefaultPrng = .init(0xB10C);
    const rng = prng.random();
    const Live = struct { offset: u64, size: u64 };
    var live: std.ArrayList(Live) = .empty;
    defer live.deinit(testing.allocator);
    for (0..4000) |_| {
        if (live.items.len > 0 and rng.boolean()) {
            const l = live.swapRemove(rng.uintLessThan(usize, live.items.len));
            try a.free(l.offset, l.size);
        } else {
            const size = rng.intRangeAtMost(u64, 1, 5000);
            const alignment = @as(u64, 1) << rng.uintLessThan(u6, 9);
            if (try a.alloc(size, alignment)) |offset| {
                try testing.expect(offset % alignment == 0 and offset + size <= a.size);
                for (live.items) |o| try testing.expect(offset + size <= o.offset or o.offset + o.size <= offset);
                try live.append(testing.allocator, .{ .offset = offset, .size = size });
            }
        }
        var used: u64 = 0;
        for (live.items) |l| used += l.size;
        // Padding for alignment stays free: what is free is never less than what is not used.
        try testing.expect(a.freeBytes() + used <= a.size);
    }
    for (live.items) |l| try a.free(l.offset, l.size);
    try testing.expect(a.isEmpty());
}

test "an allocation failure leaves the block usable" {
    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{});
    var a = try BlockAllocator.init(failing.allocator(), 1000);
    defer a.deinit();
    try testing.expectEqual(@as(?u64, 0), try a.alloc(10, 1));
    // Padding and tail both stay free: one more entry than there is room for.
    failing.fail_index = failing.alloc_index;
    failing.resize_fail_index = failing.resize_index;
    try testing.expectError(error.OutOfMemory, a.alloc(10, 64));
    try testing.expectEqual(@as(u64, 990), a.freeBytes());
    failing.fail_index = std.math.maxInt(usize);
    failing.resize_fail_index = std.math.maxInt(usize);
    try testing.expectEqual(@as(?u64, 64), try a.alloc(10, 64));
}
