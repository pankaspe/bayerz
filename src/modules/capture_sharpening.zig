//! Capture sharpening: the softness every picture gets from the lens and the sensor, undone.
//! Shown with the demosaic, whose picture it sharpens; a stage of its own, so it can be masked.

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "capture_sharpening";
pub const doc = "Undoes the softness the lens and the sensor give every picture, without halos or sharpened noise";
pub const section: pipe.Section = .base;
pub const masks = true;
pub const presence: pipe.Presence = .on;
pub const repeatable = false;

pub const Params = struct {
    amount: f32 = 100,
    radius: f32 = 0.7,
    threshold: f32 = 1,

    pub const meta = .{
        .amount = .{ .min = 0.0, .max = 200.0, .unit = .percent, .doc = "How much of the lost sharpness is given back: 100 all the model says, 200 twice" },
        .radius = .{ .min = 0.3, .max = 1.5, .doc = "How soft the capture is: the blur's size in pixels (0.5-0.8 for most cameras)" },
        .threshold = .{ .min = 0.0, .max = 10.0, .advanced = true, .doc = "Local contrast under which nothing is sharpened, so flat areas keep their noise as it is: 0 sharpens everything" },
    };
};

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) kernels.sharpen.Settings {
    return .{ .amount = p.amount / 100, .radius = p.radius, .threshold = p.threshold };
}
