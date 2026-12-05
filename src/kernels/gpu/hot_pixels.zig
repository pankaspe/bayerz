//! Hot pixels on the GPU, one invocation per site: the same `site` as the CPU driver.

const k = @import("bz_kernels");
const common = @import("common.zig");
const h = k.hot_pixels;

const in = common.storage(common.Floats, "in", 0);
const out = common.storage(common.Floats, "out", 1);
const push = common.push(h.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const width = push.width;
    h.site(push, in, out, i, i % width, i / width);
}
