//! Retouching on the GPU, one invocation per ring point or per pixel of a spot's box: the same
//! `pixel` as the CPU driver, in three passes per spot.

const k = @import("bz_kernels");
const common = @import("common.zig");

const pic = common.storage(common.Pixels, "pic", 0);
const scratch = common.storage(common.Pixels, "scratch", 1);
const geometry = common.storage(common.Pixels, "geometry", 2);
const diffs = common.storage(common.Pixels, "diffs", 3);
const push = common.push(k.retouch.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    k.retouch.pixel(push, pic, scratch, geometry, diffs, i);
}
