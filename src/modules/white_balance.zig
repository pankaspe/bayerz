//! White balance: which light the picture is seen under. One control for what darktable splits
//! in two: the raw multipliers of the shot stay an internal stage (the demosaic and the
//! highlights need them), and the light chosen here is folded into the input colour, adapted
//! with CAT16, so it is never corrected twice.

const std = @import("std");
const pipe = @import("bz_pipe");

pub const name = "white_balance";
pub const doc = "Makes neutral what was neutral under the light of the scene: presets, temperature and tint, auto";
pub const section: pipe.Section = .base;
/// A second instance with a mask balances a part lit by another light.
pub const masks = true;
pub const presence: pipe.Presence = .main;
pub const repeatable = true;

pub const Preset = enum { as_shot, auto, daylight, cloudy, shade, tungsten, fluorescent, flash, custom };

pub const Params = struct {
    preset: Preset = .as_shot,
    temperature: f32 = 5500,
    tint: f32 = 0,
    adaptation: f32 = 100,

    pub const meta = .{
        .preset = .{ .doc = "as_shot: the camera's choice; auto: from the neutral parts of the picture; daylight to flash: the camera's own preset when the file has it, a standard light otherwise; custom: temperature and tint" },
        .temperature = .{ .min = 2000.0, .max = 12000.0, .unit = .kelvin, .track = .temperature, .doc = "The light's colour temperature, for custom: lower for warmer light (the picture turns cooler to make up for it); setting it makes the preset custom" },
        .tint = .{ .min = -150.0, .max = 150.0, .track = .tint, .doc = "The light's tint, for custom: above 0 greener light (the picture turns magenta to make up for it), below 0 more magenta; setting it makes the preset custom" },
        .adaptation = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "How fully the eye adapts to the light (CAT16): 100 makes its white neutral, less keeps some of its colour" },
    };
};

/// After field `field` was set: a moved slider makes the preset custom.
pub fn afterSet(p: *Params, field: []const u8) void {
    if (std.mem.eql(u8, field, "temperature") or std.mem.eql(u8, field, "tint")) p.preset = .custom;
}

/// A light picked from the picture, as the sliders take it: rounded to a kelvin and a tenth of
/// tint, within their ranges.
pub const Picked = struct {
    temperature: f32,
    tint: f32,
    /// Whether the light was beyond the ranges.
    clamped: bool,
};

pub fn pickedOf(kelvin: f64, tint: f64) Picked {
    const k: f32 = @floatCast(@round(kelvin));
    const t: f32 = @floatCast(@round(tint * 10) / 10);
    const ck = std.math.clamp(k, Params.meta.temperature.min, Params.meta.temperature.max);
    const ct = std.math.clamp(t, Params.meta.tint.min, Params.meta.tint.max);
    return .{ .temperature = ck, .tint = ct + 0.0, .clamped = ck != k or ct != t };
}

test pickedOf {
    try std.testing.expectEqual(Picked{ .temperature = 4321, .tint = -3.5, .clamped = false }, pickedOf(4320.6, -3.46));
    try std.testing.expectEqual(Picked{ .temperature = 12000, .tint = 150, .clamped = true }, pickedOf(30000, 200));
}
