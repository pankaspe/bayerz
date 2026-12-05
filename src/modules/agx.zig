//! AgX: forms the picture from scene light (tone mapping) and encodes it for sRGB displays.
//! Three groups: the input range (the scene's white and black, which can be read from the
//! photo), the curve (contrast around a pivot, toe and shoulder) and the look on the formed
//! picture (saturation, brightness, hue kept). At their defaults it is AgX's own, flat on
//! purpose: a starting point.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "agx";
pub const doc = "Forms the picture from the scene's light and fits it to the display: the range of light it takes, its curve, and a look on top";
pub const section: pipe.Section = .tone;
/// It forms the whole picture: a part of it formed otherwise would not be a picture.
pub const masks = false;
pub const presence: pipe.Presence = .always;
pub const repeatable = false;

const own: kernels.agx.Look = .{};

pub const Params = struct {
    white: f32 = own.white,
    black: f32 = own.black,
    range_scaling: f32 = 0,
    contrast: f32 = 0,
    pivot: f32 = 0,
    toe: f32 = own.toe,
    shoulder: f32 = own.shoulder,
    pivot_output: f32 = 0,
    toe_start: f32 = 0,
    shoulder_start: f32 = 0,
    target_black: f32 = 0,
    target_white: f32 = 100,
    saturation: f32 = 0,
    brightness: f32 = 0,
    preserve_hue: f32 = 0,

    pub const meta = .{
        .white = .{ .min = 0.5, .max = 20.0, .unit = .ev, .group = .range, .doc = "The scene's light shown as white, in stops above a mid grey: lower brings the highlights up and lets more of them clip" },
        .black = .{ .min = -20.0, .max = -0.5, .unit = .ev, .group = .range, .doc = "The scene's light shown as black, in stops below a mid grey: higher deepens the shadows" },
        .range_scaling = .{ .min = -50.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .range, .doc = "Widens (or narrows) white and black together, by this much of each" },
        .contrast = .{ .min = -100.0, .max = 100.0, .group = .curve, .doc = "Contrast of the mid tones: +100 twice AgX's own slope at the pivot, -100 half of it" },
        .pivot = .{ .min = -3.0, .max = 3.0, .unit = .ev, .group = .curve, .doc = "The tone the curve turns around, in stops from a mid grey: it keeps its brightness while darker and lighter tones move apart" },
        .toe = .{ .min = 0.5, .max = 10.0, .group = .curve, .doc = "How the shadows roll into black: higher keeps them straight longer and bends later, harder" },
        .shoulder = .{ .min = 0.5, .max = 10.0, .group = .curve, .doc = "How the highlights roll into white: higher keeps them straight longer and bends later, harder" },
        .pivot_output = .{ .min = -2.0, .max = 2.0, .unit = .ev, .advanced = true, .group = .curve, .doc = "Where the pivot lands on the display, in stops from where AgX puts it: brighter or darker mid tones, ends kept" },
        .toe_start = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .curve, .doc = "How much of the way from the pivot down to black stays straight before the toe bends" },
        .shoulder_start = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .curve, .doc = "How much of the way from the pivot up to white stays straight before the shoulder bends" },
        .target_black = .{ .min = 0.0, .max = 15.0, .unit = .percent, .advanced = true, .group = .curve, .doc = "The darkest the display shows, as a share of its white: above 0 lifts the blacks (a faded look)" },
        .target_white = .{ .min = 20.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .curve, .doc = "The brightest the display shows: under 100 keeps the whites below full" },
        .saturation = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .saturation, .group = .look, .doc = "Colour on top of AgX's own: -100 makes the picture black and white, +100 doubles the colour" },
        .brightness = .{ .min = -100.0, .max = 100.0, .track = .exposure, .group = .look, .doc = "Brightens or darkens the picture as formed, black and white kept: +100 as a power of one half, -100 of two" },
        .preserve_hue = .{ .min = 0.0, .max = 100.0, .unit = .percent, .group = .look, .doc = "How much of the scene's own hue is kept where the curve shifts it (bright skies drifting to cyan, fire to yellow)" },
    };
};

/// The kernels' form of the parameters.
pub fn lookOf(p: Params) kernels.agx.Look {
    return .{
        .white = p.white,
        .black = p.black,
        .scaling = p.range_scaling / 100,
        .contrast = @floatCast(std.math.exp2(@as(f64, p.contrast) / 100)),
        .pivot = p.pivot,
        .pivot_output = p.pivot_output,
        .toe = p.toe,
        .shoulder = p.shoulder,
        .toe_start = p.toe_start / 100,
        .shoulder_start = p.shoulder_start / 100,
        .target_black = p.target_black / 100,
        .target_white = p.target_white / 100,
        .saturation = 1 + p.saturation / 100,
        .brightness = @floatCast(std.math.exp2(-@as(f64, p.brightness) / 100)),
        .hue = p.preserve_hue / 100,
    };
}

/// The white and black exposure of `range` as the parameters take them: to two digits,
/// widened so the rounding never cuts the light in.
pub fn rangeOf(range: kernels.agx.Range) struct { white: f32, black: f32 } {
    return .{
        .white = std.math.clamp(@ceil(range.white * 100) / 100, 0.5, 20),
        .black = std.math.clamp(@floor(range.black * 100) / 100, -20, -0.5),
    };
}

test lookOf {
    try std.testing.expect(lookOf(.{}).isNeutral());
    const l = lookOf(.{ .contrast = 100, .saturation = -100, .brightness = 100, .target_white = 50 });
    try std.testing.expectEqual(@as(f32, 2), l.contrast);
    try std.testing.expectEqual(@as(f32, 0), l.saturation);
    try std.testing.expectEqual(@as(f32, 0.5), l.brightness);
    try std.testing.expectEqual(@as(f32, 0.5), l.target_white);
    const r = rangeOf(.{ .white = 3.141, .black = -9.876 });
    try std.testing.expectEqual(@as(f32, 3.15), r.white);
    try std.testing.expectEqual(@as(f32, -9.88), r.black);
}
