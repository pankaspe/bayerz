//! Highlight reconstruction on the GPU: one invocation per site of the balanced mosaic, read from
//! a copy and written in place.

const k = @import("bz_kernels");
const common = @import("common.zig");

const src = common.storage(common.Floats, "src", 0);
const out = common.storage(common.Floats, "out", 1);
const push = common.push(k.highlights.Push);

const Src = struct {
    pub inline fn at(_: Src, i: u32) f32 {
        return src.v[i];
    }
};

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.width * push.height) return;
    out.v[i] = k.highlights.site(Src{}, push, i % push.width, i / push.width);
}
