//! One pass of a mask's refinement on the GPU (`RefinePush.mode`), one invocation per pixel:
//! the same `refinePixel` as the CPU driver.

const k = @import("bz_kernels");
const common = @import("common.zig");
const m = k.mask;

const picture = common.storage(common.Pixels, "picture", 0);
const mask = common.storage(common.Floats, "mask", 1);
const work = common.storage(common.Pixels, "work", 2);
const push = common.push(m.RefinePush);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    // Field by field: a whole-structure read of the constants needs SPIR-V 1.4.
    const p: m.RefinePush = .{ .count = push.count, .mode = push.mode, .prescale = push.prescale, .gamma = push.gamma };
    m.refinePixel(picture, mask, work, p, i);
}
