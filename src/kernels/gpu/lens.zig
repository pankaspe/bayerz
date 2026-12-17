//! The lens correction on the GPU, one invocation per pixel of the result: the CPU's
//! `lens.pixel`, its push constants read through their pointer.

const k = @import("bz_kernels");
const common = @import("common.zig");

const src = common.storage(common.Pixels, "src", 0);
const dst = common.storage(common.Pixels, "dst", 1);
const gains = common.storage(common.Floats, "gains", 2);
const push = common.push(k.lens.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    const width = push.width;
    if (i >= width * push.height) return;
    dst.v[i] = k.lens.pixel(src, gains, push, i % width, i / width);
}
