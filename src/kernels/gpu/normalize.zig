//! Raw prepare on the GPU: the sensor's samples (u16, two to a word) to normalised light.
//! One invocation per site of the area.

const k = @import("bz_kernels");
const common = @import("common.zig");

const raw = common.storage(common.Words, "raw", 0);
const out = common.storage(common.Floats, "out", 1);
const params = common.storage(common.Floats, "params", 2);
const push = common.push(k.prepare.Push);

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.width * push.height) return;
    const x = push.area_x + i % push.width;
    const y = push.area_y + i / push.width;
    const ax = x - push.active_x;
    const ay = y - push.active_y;
    const n = push.rows * push.columns;
    const at = (ay % push.rows) * push.columns + ax % push.columns;
    var black = params.v[at];
    if (push.delta_v != k.prepare.no_deltas) black += params.v[push.delta_v + ay];
    if (push.delta_h != k.prepare.no_deltas) black += params.v[push.delta_h + ax];
    const index = y * push.stride + x;
    const word = raw.v[index >> 1];
    const sample: u32 = (word >> @as(u5, @intCast((index & 1) * 16))) & 0xffff;
    out.v[i] = k.prepare.site(@floatFromInt(sample), black, params.v[n + at]);
}
