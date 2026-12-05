//! Hot pixels: sites of the sensor stuck far brighter than the light they saw, fixed in the raw
//! mosaic before they become coloured dots.

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "hot_pixels";
pub const doc = "Fixes the sensor's hot pixels, the lone red, green or blue dots of long exposures and high ISO";
pub const section: pipe.Section = .base;
/// It works on the raw mosaic, before there is a picture to mask.
pub const masks = false;
pub const presence: pipe.Presence = .on;
pub const repeatable = false;

pub const Params = struct {
    threshold: f32 = 2,

    pub const meta = .{
        .threshold = .{ .min = 0.5, .max = 4.0, .advanced = true, .doc = "How far above all its neighbours a pixel must stand to count as hot: lower finds more, 1 already takes the noise's own highest peaks" },
    };
};

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) kernels.hot_pixels.Settings {
    return .{ .threshold = p.threshold };
}
