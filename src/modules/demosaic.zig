//! Demosaic: the sensor's colour mosaic to full RGB pixels (RCD).

const pipe = @import("bz_pipe");

pub const name = "demosaic";
pub const doc = "Turns the sensor's colour mosaic into full colour pixels";
pub const section: pipe.Section = .base;
pub const masks = false;
pub const always_on = true;
pub const repeatable = false;

pub const Params = struct {
    pub const meta = .{};
};
