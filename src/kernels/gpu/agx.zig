//! AgX on the GPU: the same `toSrgb` (or `toSrgbWith`) as the CPU driver, one invocation per
//! pixel, in place.

const core = @import("bz_core");
const k = @import("bz_kernels");
const common = @import("common.zig");

const Buffer = extern struct { pixels: [k.gpu_max_pixels]core.Pixel };

const push = common.push(k.agx.Push);
const image = @extern(*addrspace(.storage_buffer) Buffer, .{
    .name = "image",
    .decoration = .{ .descriptor = .{ .set = 0, .binding = 0 } },
});

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = @workGroupId(0) * k.workgroup + @workItemId(0);
    if (i >= push.count) return;
    if (push.shaped == 0 and push.look == 0) {
        image.pixels[i] = k.agx.toSrgb(image.pixels[i]);
    } else {
        image.pixels[i] = k.agx.toSrgbWith(image.pixels[i], push);
    }
}
