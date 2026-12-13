//! Retouching: small things covered with the picture from nearby (sensor dust, a twig, a
//! vapour trail). Its spots are the edit's (`Edit.Instance.spots`), placed on the picture as the
//! sensor sees it, before the lens is corrected: copied to another photo of the shoot, they land
//! on the same dust.

const pipe = @import("bz_pipe");

pub const name = "retouch";
pub const doc = "Covers small things (dust, a twig, a trail in the sky) with the picture from nearby";
pub const section: pipe.Section = .retouch;
/// Its spots are its own masks.
pub const masks = false;
pub const presence: pipe.Presence = .off;
pub const repeatable = false;

pub const Params = struct {
    pub const meta = .{};
};
