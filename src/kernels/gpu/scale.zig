//! A part of a picture at a smaller size on the GPU: the CPU's `scale.pixel`, one invocation
//! per pixel of the result.

const k = @import("bz_kernels");
const common = @import("common.zig");

const src = common.storage(common.Pixels, "src", 0);
const dst = common.storage(common.Pixels, "dst", 1);
const push = common.push(k.scale.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    const width = push.width;
    if (i >= width * push.height) return;
    // Field by field: a whole-structure read of the constants needs SPIR-V 1.4.
    const p: k.scale.Push = .{
        .stride = push.stride,
        .x = push.x,
        .y = push.y,
        .src_width = push.src_width,
        .src_height = push.src_height,
        .width = width,
        .height = push.height,
    };
    dst.v[i] = k.scale.pixel(src, p, i % width, i / width);
}
