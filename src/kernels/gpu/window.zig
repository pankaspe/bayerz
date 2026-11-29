//! A window's rounded corners on the GPU: one corner pixel per invocation, the content in
//! `out` mixed with the pixel `under` it, both buffers laid out alike.

const k = @import("bz_kernels");
const common = @import("common.zig");

const out = common.storage(common.Words, "out", 0);
const under = common.storage(common.Words, "under", 1);
const push = common.push(k.window.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    const width = push.width;
    const height = push.height;
    const r = k.window.radiusFor(push.radius, width, height);
    if (r == 0 or i >= k.window.count(r)) return;
    const at = k.window.place(i, width, height, r);
    const idx = push.offset + at.y * push.stride + at.x;
    out.v[idx] = k.window.mix(out.v[idx], under.v[idx], k.window.coverage(at.cx, at.cy, r));
}
