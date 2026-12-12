//! One part of a mask on the GPU, one invocation per pixel: a range read on the picture, a shape,
//! or a plane made before, combined into the mask (or starting it, for the first part).

const k = @import("bz_kernels");
const common = @import("common.zig");
const m = k.mask;

const picture = common.storage(common.Pixels, "picture", 0);
const mask = common.storage(common.Floats, "mask", 1);
const plane = common.storage(common.Floats, "plane", 2);
/// Every path's segments, one after another (`PartPush.first`).
const segments = common.storage(common.Pixels, "segments", 3);
const push = common.push(m.PartPush);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const op: m.Op = @fromBackingInt(@intCast(push.op));
    const w = m.partWeight(push, picture, plane, segments, i);
    const before = if (push.first != 0) m.start(op) else mask.v[i];
    mask.v[i] = m.combine(before, w, op);
}
