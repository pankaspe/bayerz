//! Demosaic: the sensor's colour mosaic to full RGB pixels (RCD), its false colours taken out.

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "demosaic";
pub const doc = "Turns the sensor's colour mosaic into full colour pixels";
pub const section: pipe.Section = .base;
pub const masks = false;
pub const presence: pipe.Presence = .always;
pub const repeatable = false;

pub const Params = struct {
    false_colour: kernels.false_colour.Level = .low,

    pub const meta = .{
        .false_colour = .{ .doc = "red and blue dots on fine detail taken out: off, low (one pass), high (three)" },
    };
};
