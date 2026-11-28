//! The test picture on the GPU: one pixel per invocation, into a buffer of `0xAARRGGBB` words.

const k = @import("bz_kernels");
const common = @import("common.zig");

const out = common.storage(common.Words, "out", 0);
const push = common.push(k.pattern.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    const width = push.width;
    if (i >= width * push.height) return;
    const x = i % width;
    const y = i / width;
    out.v[push.offset + y * push.stride + x] = k.pattern.pixel(x, y, width, push.height, push.frame);
}
