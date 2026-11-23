//! Exposure on the GPU: the same `pixel` as the CPU driver, one invocation per pixel.

const core = @import("bz_core");
const k = @import("bz_kernels");

const Buffer = extern struct { pixels: [k.gpu_max_pixels]core.Pixel };

const push = @extern(*addrspace(.push_constant) const k.exposure.Push, .{ .name = "push" });
const image = @extern(*addrspace(.storage_buffer) Buffer, .{
    .name = "image",
    .decoration = .{ .descriptor = .{ .set = 0, .binding = 0 } },
});

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = @workGroupId(0) * k.workgroup + @workItemId(0);
    if (i < push.count) image.pixels[i] = k.exposure.pixel(image.pixels[i], push.factor);
}
