//! Purple fringes on the GPU, one invocation per pixel: the same `pixel` as the CPU driver, in
//! two modes (luminance, then fix).

const k = @import("bz_kernels");
const common = @import("common.zig");

const pic = common.storage(common.Pixels, "pic", 0);
const l = common.storage(common.Floats, "l", 1);
const push = common.push(k.fringe.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    k.fringe.pixel(push, pic, l, i);
}
