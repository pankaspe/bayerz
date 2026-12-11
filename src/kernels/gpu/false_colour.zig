//! False colour suppression on the GPU, one invocation per pixel: the same `pixel` as the CPU
//! driver, in two modes per pass (differences, then medians).

const k = @import("bz_kernels");
const common = @import("common.zig");

const pic = common.storage(common.Pixels, "pic", 0);
const a = common.storage(common.Floats, "a", 1);
const b = common.storage(common.Floats, "b", 2);
const push = common.push(k.false_colour.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    k.false_colour.pixel(push, pic, a, b, i);
}
