//! The device cube on the GPU: the same `cube.apply` as the CPU driver, one invocation per
//! pixel, in place; the cube at binding 1.

const k = @import("bz_kernels");
const common = @import("common.zig");

const push = common.push(k.cube.Push);
const image = common.storage(common.Pixels, "image", 0);
const table = common.storage(common.Pixels, "table", 1);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    image.v[i] = k.cube.apply(image.v[i], table);
}
