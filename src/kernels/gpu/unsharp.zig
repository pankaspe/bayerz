//! One pass of the Sharpen module (and of output sharpening) on the GPU (`Push.mode`), one
//! invocation per pixel: the same `pixel` as the CPU's passes.

const k = @import("bz_kernels");
const common = @import("common.zig");
const u = k.unsharp;

const picture = common.storage(common.Pixels, "picture", 0);
const luma = common.storage(common.Floats, "luma", 1);
const temp = common.storage(common.Floats, "temp", 2);
const b1 = common.storage(common.Floats, "b1", 3);
const b2 = common.storage(common.Floats, "b2", 4);
const b3 = common.storage(common.Floats, "b3", 5);
const mask = common.storage(common.Floats, "mask", 6);
const push = common.push(u.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const width = push.width;
    u.pixel(push, picture, luma, temp, b1, b2, b3, mask, i, i % width, i / width);
}
