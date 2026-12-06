//! Capture sharpening: the softness every picture gets from the lens and the sensor, undone.
//! Shown with the demosaic, whose picture it sharpens; a stage of its own, so it can be masked.
//! Its radius is read from the photo unless set by hand.

const std = @import("std");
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
    // After the radius: set in this order (as `get` lists them), a radius then the switch
    // give back the same edit.
    auto_radius: bool = true,
    iterations: f32 = 10,
    threshold: f32 = 1,

    pub const meta = .{
        .amount = .{ .min = 0.0, .max = 200.0, .unit = .percent, .doc = "How much of the lost sharpness is given back: 100 all the model says, 200 twice" },
        .radius = .{ .min = 0.3, .max = 1.5, .doc = "How soft the capture is: the blur's size in pixels (0.5-0.8 for most cameras)" },
        .auto_radius = .{ .doc = "Reads how soft the capture is from the photo's sharpest points of light; where it has too few, Radius is used. Setting Radius turns it off" },
        .iterations = .{ .min = 1.0, .max = @as(f32, kernels.sharpen.max_iterations), .whole = true, .advanced = true, .doc = "Steps of the deconvolution: more give back more of a strong blur, and sharpen noise more" },
        .threshold = .{ .min = 0.0, .max = 10.0, .advanced = true, .doc = "Local contrast under which nothing is sharpened, so flat areas keep their noise as it is: 0 sharpens everything" },
    };
};

/// Setting the radius by hand stops reading it from the photo.
pub fn afterSet(p: *Params, field: []const u8) void {
    if (std.mem.eql(u8, field, "radius")) p.auto_radius = false;
}

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) kernels.sharpen.Settings {
    return .{ .amount = p.amount / 100, .radius = p.radius, .threshold = p.threshold, .iterations = @intFromFloat(@round(p.iterations)) };
}

test settingsOf {
    const s = settingsOf(.{ .iterations = 14.6, .amount = 150 });
    try std.testing.expectEqual(@as(u32, 15), s.iterations);
    try std.testing.expectEqual(@as(f32, 1.5), s.amount);
    var p: Params = .{};
    afterSet(&p, "amount");
    try std.testing.expect(p.auto_radius);
    afterSet(&p, "radius");
    try std.testing.expect(!p.auto_radius);
}
