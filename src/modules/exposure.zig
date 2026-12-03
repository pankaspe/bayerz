//! Exposure: linear light times 2^EV, before tone mapping.

const pipe = @import("bz_pipe");

pub const name = "exposure";
pub const doc = "Brightens or darkens the light before tone mapping, in stops";
pub const section: pipe.Section = .base;
pub const masks = true;
pub const always_on = false;
pub const repeatable = true;

pub const Params = struct {
    ev: f32 = 0,

    pub const meta = .{
        .ev = .{ .min = -10.0, .max = 10.0, .unit = .ev, .track = .exposure, .doc = "Exposure change: +1 doubles the light" },
    };
};
