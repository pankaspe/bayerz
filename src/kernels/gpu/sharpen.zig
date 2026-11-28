//! One pass of capture sharpening on the GPU (`Push.mode`), one invocation per pixel: the same
//! `pixel` as the CPU driver.

const k = @import("bz_kernels");
const common = @import("common.zig");
const s = k.sharpen;

const picture = common.storage(common.Pixels, "picture", 0);
const luma = common.storage(common.Floats, "luma", 1);
const estimate = common.storage(common.Floats, "estimate", 2);
const temp = common.storage(common.Floats, "temp", 3);
const ratio = common.storage(common.Floats, "ratio", 4);
const mask = common.storage(common.Floats, "mask", 5);
const push = common.push(s.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const width = push.width;
    s.pixel(push, picture, luma, estimate, temp, ratio, mask, i, i % width, i / width);
}
