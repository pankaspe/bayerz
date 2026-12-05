//! Exposure: linear light times 2^EV, before tone mapping. The unnamed instance is the picture's
//! own exposure, in stops: the edit lacking it, the camera's own (its maker's default
//! brightening, +0.37 on the OM-1). Every further instance is a change from there.

const pipe = @import("bz_pipe");

pub const name = "exposure";
pub const doc = "Brightens or darkens the light before tone mapping, in stops";
pub const section: pipe.Section = .base;
pub const masks = true;
pub const presence: pipe.Presence = .main;
pub const repeatable = true;

pub const Params = struct {
    ev: f32 = 0,

    pub const meta = .{
        .ev = .{ .min = -10.0, .max = 10.0, .unit = .ev, .track = .exposure, .doc = "Exposure in stops: +1 doubles the light. The first exposure starts from the camera's own; another adds to it" },
    };
};
