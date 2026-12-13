//! Output quantisation on the GPU: encoded values in [0, 1] to whole 8 or 16 bit samples,
//! turned upright, packed into 32-bit words (the CPU's is `codec.Raster.quantize`; both use
//! `core.quantize`).

const core = @import("bz_core");

/// What the GPU entry point receives as push constants: one invocation per output word.
pub const Push = extern struct {
    /// The picture's size as it is in memory.
    width: u32,
    height: u32,
    /// `core.Orientation` as its tag (1 to 8).
    orientation: u32,
    /// 8 or 16.
    bits: u32,
    /// 1 (luma), 3 or 4 (CMYK: the last lane is black).
    channels: u32,
    /// Samples of the output: width × height × channels.
    samples: u32,

    pub fn init(width: u32, height: u32, orientation: core.Orientation, bits: u32, channels: u32) Push {
        return .{
            .width = width,
            .height = height,
            .orientation = @backingInt(orientation),
            .bits = bits,
            .channels = channels,
            .samples = width * height * channels,
        };
    }

    /// Bytes of the output.
    pub fn bytes(p: Push) usize {
        return @as(usize, p.samples) * (p.bits / 8);
    }

    /// Words of the output, which is how many invocations to run.
    pub fn words(p: Push) u32 {
        return @intCast((p.bytes() + 3) / 4);
    }
};
