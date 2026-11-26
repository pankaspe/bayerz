//! Half-size RGB on the GPU: the CPU's `demosaic.superpixelAt`, one invocation per pixel.

const k = @import("bz_kernels");
const common = @import("common.zig");

const mosaic = common.storage(common.Floats, "mosaic", 0);
const out = common.storage(common.Pixels, "out", 1);
const push = common.push(k.demosaic.SuperpixelPush);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    const width = push.out_width;
    if (i >= width * push.out_height) return;
    out.v[i] = k.demosaic.superpixelAt(mosaic, push.width, push.colors, i % width, i / width);
}
