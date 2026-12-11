//! Chromatic aberration: the lens's colour fringes taken out. The lateral one (red and blue
//! drawn a little larger or smaller than green) is read from the photo and undone on the raw
//! mosaic; purple fringes near strong edges are greyed after the demosaic.

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "chromatic_aberration";
pub const doc = "Takes out the lens's colour fringes: red and blue edges towards the corners, purple rims against bright light";
pub const section: pipe.Section = .base;
/// It works on the raw mosaic, before there is a picture to mask.
pub const masks = false;
pub const presence: pipe.Presence = .on;
pub const repeatable = false;

pub const Params = struct {
    lateral: bool = true,
    fringe: kernels.fringe.Level = .low,

    pub const meta = .{
        .lateral = .{ .doc = "red and blue realigned with green, the shift read from the photo" },
        .fringe = .{ .doc = "purple rims on dark edges against bright light greyed: off, low, high (wider hues, weaker edges)" },
    };
};
