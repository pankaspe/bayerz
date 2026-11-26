//! One pass of a box filter on the GPU: one invocation per row, or per column, running the
//! CPU's `boxLine` along it.

const k = @import("bz_kernels");
const common = @import("common.zig");
const m = k.mask;

const src = common.storage(common.Pixels, "src", 0);
const dst = common.storage(common.Pixels, "dst", 1);
const push = common.push(m.BoxPush);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const line = common.invocation();
    const p: m.BoxPush = .{ .width = push.width, .height = push.height, .radius = push.radius, .columns = push.columns };
    if (line >= p.lines()) return;
    m.boxPass(src, dst, p, line);
}
