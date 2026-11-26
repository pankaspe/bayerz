//! Exposure through a mask on the GPU, one invocation per pixel: the CPU's `exposed`.

const k = @import("bz_kernels");
const common = @import("common.zig");
const m = k.mask;

const picture = common.storage(common.Pixels, "picture", 0);
const mask = common.storage(common.Floats, "mask", 1);
const push = common.push(m.ExposurePush);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    picture.v[i] = m.exposed(picture.v[i], push.factor, mask.v[i] * push.opacity);
}
