//! Highlight reconstruction: what becomes of the light the sensor clipped.

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "highlights";
pub const doc = "Gives clipped highlights a likely colour instead of a pink cast";
pub const section: pipe.Section = .base;
/// It works on the raw mosaic, before there is a picture to mask.
pub const masks = false;
pub const presence: pipe.Presence = .always;
pub const repeatable = false;

pub const Params = struct {
    method: kernels.highlights.Method = .reconstruct,

    pub const meta = .{
        .method = .{ .doc = "reconstruct: rebuilt from the colours that did not clip; clip: a neutral white, no detail" },
    };
};
