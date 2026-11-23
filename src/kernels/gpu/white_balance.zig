//! White balance on the GPU: every site of a Bayer mosaic times its colour's multiplier.

const k = @import("bz_kernels");
const common = @import("common.zig");

const mosaic = common.storage(common.Floats, "mosaic", 0);
const push = common.push(k.white_balance.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.width * push.height) return;
    const x = i % push.width;
    const y = i / push.width;
    const site = (y & 1) * 2 + (x & 1);
    // Chosen, not indexed: indexing the push constants by a run-time value reads wrong on RADV.
    const f = if (site == 0) push.factors[0] else if (site == 1) push.factors[1] else if (site == 2) push.factors[2] else push.factors[3];
    mosaic.v[i] *= f;
}
