//! Denoise: the sensor's noise taken out of the raw mosaic, before the demosaic can turn it into
//! colour mazes; how much noise there is, read from the photo itself.

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "denoise";
pub const doc = "Takes the sensor's noise out before the demosaic, reading how much there is from the photo itself";
pub const section: pipe.Section = .base;
/// Further instances denoise through a mask, read on a quick picture of the mosaic.
pub const masks = true;
pub const presence: pipe.Presence = .off;
pub const repeatable = true;

pub const Params = struct {
    luminance: f32 = 80,
    colour: f32 = 100,
    strength: f32 = 100,
    detail: f32 = 30,
    coarse: f32 = 100,

    pub const meta = .{
        .luminance = .{ .min = 0.0, .max = 100.0, .unit = .percent, .doc = "How much of the luminance noise is taken out: what is left stays as a fine grey grain, so texture never turns to plastic" },
        .colour = .{ .min = 0.0, .max = 100.0, .unit = .percent, .doc = "How much of the colour noise (the coloured speckles) is taken out" },
        .strength = .{ .min = 0.0, .max = 200.0, .unit = .percent, .doc = "How much noise is assumed: 100 what the photo shows, 200 as if it were twice as strong (smoother, less detail)" },
        .detail = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "How much fine texture is kept in the luminance: higher keeps more detail and a little more noise" },
        .coarse = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "How much of the coarse noise (blotches a few pixels wide, at high ISO) is taken out" },
    };
};

/// Low, medium (the defaults) and high: the noise read from the photo scaled, so each follows
/// the ISO and the sensor.
pub const presets = [3]Params{
    .{ .luminance = 60, .strength = 75, .detail = 45 },
    .{},
    .{ .luminance = 90, .strength = 140, .detail = 20 },
};

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) kernels.denoise.Settings {
    return .{ .strength = p.strength / 100, .luminance = p.luminance / 100, .colour = p.colour / 100, .detail = p.detail / 100, .coarse = p.coarse / 100 };
}
