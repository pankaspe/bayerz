//! The interface on the GPU: one workgroup per tile of 8 × 8 pixels, one invocation per pixel,
//! the CPU's `ui.pixel` over the tile's list of commands.

const k = @import("bz_kernels");
const common = @import("common.zig");
const ui = k.ui;

const out = common.storage(common.Words, "out", 0);
const cmds = common.storage(common.Words, "cmds", 1);
const bins = common.storage(common.Words, "bins", 2);
const atlas = common.storage(common.Words, "atlas", 3);
const images = common.storage(common.Words, "images", 4);
const photos = common.storage(common.Words, "photos", 5);
const push = common.push(ui.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const t = @workGroupId(0);
    const i = @workItemId(0);
    const tiles_x = push.tiles_x;
    const x = (t % tiles_x) * ui.tile + i % ui.tile;
    const y = (t / tiles_x) * ui.tile + i / ui.tile;
    if (x >= push.width or y >= push.height) return;
    const at = push.offset + y * push.stride + x;
    const start = if (push.load != 0) out.v[at] else push.background;
    out.v[at] = ui.pixel(push, cmds, bins, atlas, images, photos, x, y, t, start);
}
