//! Memory handed out as a dma-buf: what a kernel writes is what another mapping of the file
//! descriptor reads.

const std = @import("std");
const testing = std.testing;
const linux = @import("bz_core").linux;
const kernels = @import("bz_kernels");
const Context = @import("../Context.zig");
const DmaBuf = @import("../DmaBuf.zig");
const Kernel = @import("../Kernel.zig");
const openOrSkip = @import("kernels_test.zig").openOrSkip;

test "a dma-buf: refused without the extensions, else a file descriptor that shows the kernel's pixels" {
    var c = try openOrSkip();
    defer c.deinit();
    if (!c.dma_buf) {
        try testing.expectError(error.NoDmaBuf, DmaBuf.init(&c, 4096, .{ .storage_buffer = true }));
        return error.SkipZigTest;
    }
    try testing.expectError(error.EmptyBuffer, DmaBuf.init(&c, 0, .{ .storage_buffer = true }));
    const p: kernels.pattern.Push = .{ .width = 200, .height = 50, .offset = 0, .stride = 256, .frame = 7 };
    const size: usize = p.stride * p.height * 4;
    var d = try DmaBuf.init(&c, size, .{ .storage_buffer = true });
    defer d.deinit(&c);
    try testing.expect(d.fd >= 0);
    try testing.expectEqual(linux.E.SUCCESS, linux.errno(linux.fcntl(d.fd, linux.F.GETFD, 0)));

    var kernel = try Kernel.init(&c, kernels.spirv.pattern, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.pattern.Push) });
    defer kernel.deinit(&c);
    try kernel.bind(&c, 0, &.{d.view()});
    var r = try c.record();
    errdefer r.deinit();
    try r.fill(d.view(), 0, size, 0);
    try r.dispatch(&kernel, 0, std.mem.asBytes(&p), .{ (p.width * p.height + 63) / 64, 1, 1 });
    try r.submit();
    try testing.expectEqual(@as(u32, 0), c.validationErrors());

    const want = try testing.allocator.alloc(u32, size / 4);
    defer testing.allocator.free(want);
    @memset(want, 0);
    kernels.pattern.fill(want, p);
    const got = try testing.allocator.alloc(u32, size / 4);
    defer testing.allocator.free(got);
    try c.download(d.view(), 0, std.mem.sliceAsBytes(got));
    try testing.expectEqualSlices(u32, want, got);
    // Not every driver lets the CPU map a dma-buf (RADV's in device memory does not); where
    // one does, the same pixels are there.
    const addr = linux.mmap(null, size, .{ .READ = true }, .{ .TYPE = .SHARED }, d.fd, 0);
    if (linux.errno(addr) != .SUCCESS) return;
    defer _ = linux.munmap(@ptrFromInt(addr), size);
    const seen: [*]const u32 = @ptrFromInt(addr);
    try testing.expectEqualSlices(u32, want, seen[0 .. size / 4]);
}
