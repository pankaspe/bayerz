//! Output quantisation on the GPU: a word of the output (four 8-bit or two 16-bit samples) per
//! invocation, each sample gathered from the pixel that lands there once the picture is turned.

const core = @import("bz_core");
const k = @import("bz_kernels");
const common = @import("common.zig");

const image = common.storage(common.Pixels, "image", 0);
const out = common.storage(common.Words, "out", 1);
const push = common.push(k.quantize.Push);

/// The sample `s` of the output.
inline fn sample(s: u32, orientation: core.Orientation, width: u32, height: u32, full: f32) u32 {
    const channels = push.channels;
    const swapped = orientation.swapsAxes();
    const out_width = if (swapped) height else width;
    const pixel = s / channels;
    const channel = s % channels;
    const at = orientation.unmap(pixel % out_width, pixel / out_width, width, height);
    const v = core.quantize.scaled(image.v[at[1] * width + at[0]], full);
    if (channels == 4) {
        return switch (channel) {
            0 => @intFromFloat(v[0]),
            1 => @intFromFloat(v[1]),
            2 => @intFromFloat(v[2]),
            else => @intFromFloat(v[3]),
        };
    }
    if (channels == 3) {
        return switch (channel) {
            0 => @intFromFloat(v[0]),
            1 => @intFromFloat(v[1]),
            else => @intFromFloat(v[2]),
        };
    }
    return @intFromFloat(core.quantize.luma(v));
}

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    // The words of the output (see `Push.words`; a method would copy the constants).
    if (i >= (push.samples * (push.bits / 8) + 3) / 4) return;
    const orientation: core.Orientation = @fromBackingInt(@intCast(@as(u8, @truncate(push.orientation))));
    const total = push.samples;
    var word: u32 = 0;
    if (push.bits == 8) {
        inline for (0..4) |j| {
            const s: u32 = i * 4 + @as(u32, j);
            if (s < total) word |= sample(s, orientation, push.width, push.height, 255) << (8 * j);
        }
    } else {
        inline for (0..2) |j| {
            const s: u32 = i * 2 + @as(u32, j);
            if (s < total) word |= sample(s, orientation, push.width, push.height, 65535) << (16 * j);
        }
    }
    out.v[i] = word;
}
