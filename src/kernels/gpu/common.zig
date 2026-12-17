//! What the GPU entry points share: how their buffers are declared (descriptor set 0, one
//! binding each, large fixed arrays because a runtime-sized one cannot be indexed on this
//! target) and which pixel an invocation owns.

const core = @import("bz_core");
const kernels = @import("bz_kernels");

/// Invocations in a workgroup.
pub const workgroup = kernels.workgroup;

/// Elements a buffer is declared to hold (the real size is the buffer's own; kernels guard
/// their indices with the counts they are given, and a picture over `gpu_max_pixels` is never
/// sent to the device).
const declared = 4 * kernels.gpu_max_pixels;

pub const Pixels = extern struct { v: [kernels.gpu_max_pixels]core.Pixel };
pub const Floats = extern struct { v: [declared]f32 };
pub const Words = extern struct { v: [declared]u32 };

/// The storage buffer at `binding` of set 0.
pub fn storage(comptime T: type, comptime name: [:0]const u8, comptime binding: u32) *addrspace(.storage_buffer) T {
    return @extern(*addrspace(.storage_buffer) T, .{
        .name = name,
        .decoration = .{ .descriptor = .{ .set = 0, .binding = binding } },
    });
}

/// The push constants, of type `T`.
pub fn push(comptime T: type) *addrspace(.push_constant) const T {
    return @extern(*addrspace(.push_constant) const T, .{ .name = "push" });
}

/// The index of the item this invocation works on (one dimension of workgroups).
pub inline fn invocation() u32 {
    return @workGroupId(0) * workgroup + @workItemId(0);
}
