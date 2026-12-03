//! The arithmetic of turning encoded values in [0, 1] into whole samples: what the encoders'
//! `Raster.quantize` and the GPU's quantize kernel share. The device may fuse the multiply and
//! the add where the CPU does not, so a sample on a rounding boundary can come out one step
//! apart: the GPU is tested to within one step.

const simd = @import("simd.zig");
const Pixel = simd.Pixel;

/// A 16-bit sample at or over this is near white, at or under `near_black` near black: 98 % and
/// 2 % of the scale. AgX approaches white without reaching it, so the very top value alone
/// would miss highlights that are white to the eye. `bayerz analyze` and the darkroom's
/// clipping marks both count these.
pub const near_white: u16 = 64224;
pub const near_black: u16 = 1311;

/// `p` clamped to [0, 1] and scaled to `full` (255 or 65535), plus a half: truncating a lane
/// of the result gives the nearest whole sample. NaN becomes 0 on the CPU.
pub inline fn scaled(p: Pixel, full: f32) Pixel {
    return @min(@max(p, simd.splat(0)), simd.splat(1)) * simd.splat(full) + simd.splat(0.5);
}

/// The luma, Rec. 709 weights, of a pixel already `scaled`, as a value still to be truncated:
/// the half that `scaled` added is taken off and put back around the weighted sum.
pub inline fn luma(v: Pixel) f32 {
    return (v[0] - 0.5) * 0.2126 + (v[1] - 0.5) * 0.7152 + (v[2] - 0.5) * 0.0722 + 0.5;
}
