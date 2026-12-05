//! A matrix through a mask on the GPU, one invocation per pixel: the CPU's `rebalanced`.

const core = @import("bz_core");
const k = @import("bz_kernels");
const common = @import("common.zig");
const m = k.mask;

const picture = common.storage(common.Pixels, "picture", 0);
const mask = common.storage(common.Floats, "mask", 1);
const push = common.push(m.MatrixPush);

inline fn column(comptime j: usize) core.Pixel {
    return .{ push.cols[j][0], push.cols[j][1], push.cols[j][2], push.cols[j][3] };
}

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    // Read lane by lane, as input colour does: no copy of an array out of the push constants.
    const matrix: core.Mat3.Kernel = .{ .cols = .{ column(0), column(1), column(2) } };
    const offset: core.Pixel = .{ push.offset[0], push.offset[1], push.offset[2], 0 };
    const w = if (push.masked != 0) mask.v[i] * push.opacity else push.opacity;
    picture.v[i] = m.rebalanced(picture.v[i], matrix, offset, w);
}
