//! Black and white's finish on the GPU, one invocation per pixel of the formed picture: the
//! CPU's `finishPixel`, grain included.

const k = @import("bz_kernels");
const common = @import("common.zig");
const bw = k.black_white;

const picture = common.storage(common.Pixels, "picture", 0);
const mask = common.storage(common.Floats, "mask", 1);
const push = common.push(bw.FinishPush);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const w = if (push.masked != 0) mask.v[i] * push.opacity else push.opacity;
    picture.v[i] = bw.finishPixel(picture.v[i], push, i, w);
}
