//! One pass of denoise on an X-Trans mosaic on the GPU (`Push.mode`), one invocation per site: the same `site` as the
//! CPU driver. The four planes are bound as the pass names them (`kernels.denoise.Mode`).

const k = @import("bz_kernels");
const common = @import("common.zig");
const d = k.denoise;

const a = common.storage(common.Floats, "a", 0);
const b = common.storage(common.Floats, "b", 1);
const c = common.storage(common.Floats, "c", 2);
const e = common.storage(common.Floats, "d", 3);
const push = common.push(d.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.count) return;
    const at = d.place(push, i);
    d.Passes(true).site(push, a, b, c, e, i, at[0], at[1]);
}
