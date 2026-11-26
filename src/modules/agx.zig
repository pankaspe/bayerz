//! AgX: forms the picture from scene light (tone mapping) and encodes it for sRGB displays.

const pipe = @import("bz_pipe");

pub const name = "agx";
pub const doc = "Forms the picture from the scene's light and fits it to the display";
pub const section: pipe.Section = .base;
/// It forms the whole picture: a part of it formed otherwise would not be a picture.
pub const masks = false;
pub const always_on = true;
pub const repeatable = false;

pub const Params = struct {
    pub const meta = .{};
};
