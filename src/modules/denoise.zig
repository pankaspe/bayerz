//! Denoise: the sensor's noise taken out of the raw mosaic, before the demosaic can turn it into
//! colour mazes; how much noise there is, read from the photo itself.

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "denoise";
pub const doc = "Takes the sensor's noise out before the demosaic, reading how much there is from the photo itself";
pub const section: pipe.Section = .base;
/// It works on the raw mosaic, before there is a picture to mask.
pub const masks = false;
pub const presence: pipe.Presence = .off;
pub const repeatable = false;

pub const Params = struct {
    strength: f32 = 100,
    grain: f32 = 15,

    pub const meta = .{
        .strength = .{ .min = 0.0, .max = 200.0, .unit = .percent, .doc = "How much of the noise read from the photo is taken out: 100 all of it, 200 as if it were twice as strong" },
        .grain = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "How much of the finest luminance noise is left, so texture never turns to plastic" },
    };
};

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) kernels.denoise.Settings {
    return .{ .strength = p.strength / 100, .grain = p.grain / 100 };
}
