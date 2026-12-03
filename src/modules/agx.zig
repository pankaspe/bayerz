//! AgX: forms the picture from scene light (tone mapping) and encodes it for sRGB displays.
//! Its own look is flat on purpose, a starting point: contrast and saturation go on top.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "agx";
pub const doc = "Forms the picture from the scene's light and fits it to the display; contrast and saturation on top";
pub const section: pipe.Section = .tone;
/// It forms the whole picture: a part of it formed otherwise would not be a picture.
pub const masks = false;
pub const always_on = true;
pub const repeatable = false;

pub const Params = struct {
    contrast: f32 = 0,
    saturation: f32 = 0,
    pivot: f32 = 0,

    pub const meta = .{
        .contrast = .{ .min = -100.0, .max = 100.0, .doc = "Contrast of the mid tones, black and white kept: +100 twice AgX's own slope, -100 half of it" },
        .saturation = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .saturation, .doc = "Colour on top of AgX's own: -100 makes the picture black and white, +100 doubles the colour" },
        .pivot = .{ .min = -3.0, .max = 3.0, .unit = .ev, .advanced = true, .doc = "The tone contrast turns around, in stops from a mid grey: it stays as it is while darker and lighter tones move apart" },
    };
};

/// The kernels' form of the parameters.
pub fn lookOf(p: Params) kernels.agx.Look {
    return .{
        .contrast = @floatCast(std.math.exp2(@as(f64, p.contrast) / 100)),
        .pivot = p.pivot,
        .saturation = 1 + p.saturation / 100,
    };
}
