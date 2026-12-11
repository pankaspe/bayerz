//! Lens corrections: the distortion and the light falloff the camera recorded for its lens,
//! undone as its own JPEG undoes them. Nothing is done for a file that records neither.

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");
const Edit = @import("Edit.zig");

pub const name = "lens";
pub const doc = "Undoes the lens's distortion and its darker corners, as the camera recorded them in the file";
pub const section: pipe.Section = .base;
/// It bends the whole picture: masks are drawn on its result.
pub const masks = false;
pub const presence: pipe.Presence = .on;
pub const repeatable = false;

pub const Params = struct {
    distortion: bool = true,
    vignetting: bool = true,

    pub const meta = .{
        .distortion = .{ .doc = "straight lines made straight again (barrel or pincushion), the edges cropped as the camera does" },
        .vignetting = .{ .doc = "the corners' light raised as much as the lens darkened them" },
    };
};

/// The corrections edit `e` makes: its own instance's, or the defaults without one.
pub fn useOf(e: *const Edit) kernels.lens.Use {
    const own = e.find(.lens, "") orelse return .{};
    if (!own.enabled) return .none;
    const p = own.params.lens;
    return .{ .distortion = p.distortion, .vignetting = p.vignetting };
}
