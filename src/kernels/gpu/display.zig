//! A developed picture made ready for the screen: one invocation per output pixel, the CPU's
//! `display.pixel`.

const core = @import("bz_core");
const k = @import("bz_kernels");
const common = @import("common.zig");

const image = common.storage(common.Pixels, "image", 0);
const out = common.storage(common.Words, "out", 1);
const push = common.push(k.display.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    const width = push.width;
    const height = push.height;
    if (i >= width * height) return;
    const orientation: core.Orientation = @fromBackingInt(@intCast(@as(u8, @truncate(push.orientation))));
    out.v[push.offset + i] = k.display.pixel(image, i, orientation, width, height);
}
