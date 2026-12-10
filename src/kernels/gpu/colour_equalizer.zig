//! The colour equalizer on the GPU, one invocation per pixel: the CPU's `pixel`, its table read
//! from a buffer of every stage's tables.

const k = @import("bz_kernels");
const common = @import("common.zig");
const eq = k.colour_equalizer;

const picture = common.storage(common.Pixels, "picture", 0);
const mask = common.storage(common.Floats, "mask", 1);
const tables = common.storage(common.Pixels, "tables", 2);
const push = common.push(eq.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const w = if (push.masked != 0) mask.v[i] * push.opacity else push.opacity;
    picture.v[i] = eq.pixel(picture.v[i], tables, push.base, w);
}
