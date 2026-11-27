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
pub const always_on = false;
pub const repeatable = true;

pub const Preset = enum { as_shot, auto, daylight, cloudy, shade, tungsten, fluorescent, flash, custom };

pub const Params = struct {
    preset: Preset = .as_shot,
    temperature: f32 = 5500,
    tint: f32 = 0,
    adaptation: f32 = 100,

    pub const meta = .{
        .preset = .{ .doc = "as_shot: the camera's choice; auto: from the neutral parts of the picture; daylight to flash: the camera's own preset when the file has it, a standard light otherwise; custom: temperature and tint" },
        .temperature = .{ .min = 2000.0, .max = 12000.0, .unit = .kelvin, .doc = "The light's colour temperature, for custom: lower for warmer light (the picture turns cooler to make up for it); setting it makes the preset custom" },
        .tint = .{ .min = -150.0, .max = 150.0, .doc = "The light's tint, for custom: above 0 greener light (the picture turns magenta to make up for it), below 0 more magenta; setting it makes the preset custom" },
        .adaptation = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "How fully the eye adapts to the light (CAT16): 100 makes its white neutral, less keeps some of its colour" },
    };
};

/// After field `field` was set: a moved slider makes the preset custom.
pub fn afterSet(p: *Params, field: []const u8) void {
    if (std.mem.eql(u8, field, "temperature") or std.mem.eql(u8, field, "tint")) p.preset = .custom;
}
