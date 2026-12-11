//! Vignetting on the GPU, one invocation per pixel: the CPU's `pixel`, its oval read from the
//! push constants.

const k = @import("bz_kernels");
const common = @import("common.zig");
const vg = k.vignette;

const picture = common.storage(common.Pixels, "picture", 0);
const mask = common.storage(common.Floats, "mask", 1);
const push = common.push(vg.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const w = if (push.masked != 0) mask.v[i] * push.opacity else push.opacity;
    picture.v[i] = vg.pixel(picture.v[i], push, i, w);
}
