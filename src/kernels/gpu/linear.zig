//! Linear raw on the GPU: the CPU's `linear.pixel`, one invocation per pixel of the result.

const k = @import("bz_kernels");
const common = @import("common.zig");

const raw = common.storage(common.Words, "raw", 0);
const out = common.storage(common.Pixels, "out", 1);
const params = common.storage(common.Floats, "params", 2);
const push = common.push(k.linear.Push);

/// The raw samples (u16, two to a word).
const Samples = struct {
    pub inline fn sample(_: Samples, i: u32) f32 {
        const word = raw.v[i >> 1];
        return @floatFromInt((word >> @as(u5, @intCast((i & 1) * 16))) & 0xffff);
    }
};

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    const width = push.width;
    if (i >= width * push.height) return;
    out.v[i] = k.linear.pixel(Samples{}, params, push, i % width, i / width);
}
