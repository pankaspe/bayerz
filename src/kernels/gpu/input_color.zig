//! Input colour on the GPU: the camera's balanced RGB to the working space, in place.

const core = @import("bz_core");
const k = @import("bz_kernels");
const common = @import("common.zig");

const image = common.storage(common.Pixels, "image", 0);
const push = common.push(k.input_color.Push);

inline fn column(comptime j: usize) core.Pixel {
    return .{ push.cols[j][0], push.cols[j][1], push.cols[j][2], push.cols[j][3] };
}

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    // Read lane by lane: copying an array out of the push constants (as a whole structure, or
    // to make a vector of it) is a copy between layouts, which needs SPIR-V 1.4.
    const matrix: core.Mat3.Kernel = .{ .cols = .{ column(0), column(1), column(2) } };
    if (i < push.count) image.v[i] = matrix.apply(image.v[i]);
}
