//! One pass of local contrast on the GPU (`Push.mode`), one invocation per item of a pyramid's
//! level: the same `pixel` as the CPU's passes.

const k = @import("bz_kernels");
const common = @import("common.zig");
const lc = k.local_contrast;

const picture = common.storage(common.Pixels, "picture", 0);
const gauss = common.storage(common.Floats, "gauss", 1);
const detail = common.storage(common.Floats, "detail", 2);
const sum = common.storage(common.Floats, "sum", 3);
const mask = common.storage(common.Floats, "mask", 4);
const push = common.push(lc.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    lc.pixel(push, picture, gauss, detail, sum, mask, i);
}
