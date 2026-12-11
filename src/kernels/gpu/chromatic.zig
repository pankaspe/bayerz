//! Lateral chromatic aberration on the GPU, one invocation per site: the same `site` as the CPU
//! driver, in two modes (green, then shift).

const k = @import("bz_kernels");
const common = @import("common.zig");

const in = common.storage(common.Floats, "in", 0);
const g = common.storage(common.Floats, "g", 1);
const out = common.storage(common.Floats, "out", 2);
const push = common.push(k.chromatic.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    k.chromatic.site(push, in, g, out, i);
}
