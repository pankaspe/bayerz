//! White balance on the GPU: every site of the mosaic times its colour's multiplier.

const k = @import("bz_kernels");
const common = @import("common.zig");

const mosaic = common.storage(common.Floats, "mosaic", 0);
const push = common.push(k.white_balance.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.width * push.height) return;
    const x = i % push.width;
    const y = i / push.width;
    const color = k.colors.at(&push.colors, x, y);
    // Chosen, not indexed: indexing the push constants by a run-time value reads wrong on RADV.
    const f = if (color == 0) push.factors[0] else if (color == 1) push.factors[1] else push.factors[2];
    mosaic.v[i] *= f;
}
