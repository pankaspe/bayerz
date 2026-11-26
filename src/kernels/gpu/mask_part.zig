//! One part of a mask on the GPU, one invocation per pixel: a range read on the picture, or a
//! plane made before, combined into the mask (or starting it, for the first part).

const k = @import("bz_kernels");
const common = @import("common.zig");
const m = k.mask;

const picture = common.storage(common.Pixels, "picture", 0);
const mask = common.storage(common.Floats, "mask", 1);
const plane = common.storage(common.Floats, "plane", 2);
const push = common.push(m.PartPush);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const op: m.Op = @fromBackingInt(@intCast(push.op));
    const w = if (push.plane != 0)
        plane.v[i]
    else
        m.rangeWeight(picture.v[i], push.prescale, @fromBackingInt(@intCast(push.channel)), push.p0, push.p1, push.p2, push.p3, push.invert != 0);
    const before = if (push.first != 0) m.start(op) else mask.v[i];
    mask.v[i] = m.combine(before, w, op);
}
