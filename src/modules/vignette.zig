//! Vignetting: the edges of the photo darkened (or lightened), eased from an inner oval to an
//! outer one, to draw the eye to the subject. On the scene's light before AgX, after the
//! exposures and graduated filters, so tone mapping handles the range it opens or closes;
//! colours kept. An adjustment: off until added, repeatable, masked. The oval is placed on the
//! photo (the tool bar's V): its centre, its size and its feather.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");
const vg = kernels.vignette;

pub const name = "vignette";
pub const doc = "Darkens or lightens the edges of the photo, eased from an oval around the subject";
pub const section: pipe.Section = .effects;
pub const masks = true;
pub const presence: pipe.Presence = .off;
pub const repeatable = true;

/// The oval's midpoint, in units of the oval inscribed in the frame, at size 0 and 100.
pub const smallest = 0.2;
pub const largest = 1.3;
/// The widest ramp, at feather 100, in units of the oval.
pub const widest = 1.6;
/// The superellipse's power at roundness −100 (a rounded rectangle).
pub const squarest = 8.0;

pub const Params = struct {
    amount: f32 = -1,
    size: f32 = 50,
    feather: f32 = 50,
    roundness: f32 = 0,
    x: f32 = 50,
    y: f32 = 50,

    pub const meta = .{
        .amount = .{ .min = -4.0, .max = 4.0, .unit = .ev, .track = .exposure, .doc = "Stops at the edges: -1 halves their light; positive lightens them" },
        .size = .{ .whole = true, .min = 0.0, .max = 100.0, .unit = .percent, .doc = "Where it is half done: 0 close around the centre, 100 only the corners" },
        .feather = .{ .whole = true, .min = 0.0, .max = 100.0, .unit = .percent, .doc = "How gently it passes from the centre to the edges: 0 is a hard edge" },
        .roundness = .{ .whole = true, .min = -100.0, .max = 100.0, .unit = .percent, .doc = "0 follows the frame; 100 a circle; -100 a rounded rectangle" },
        .x = .{ .min = -50.0, .max = 150.0, .unit = .percent, .advanced = true, .doc = "The centre, across the photo from its left edge" },
        .y = .{ .min = -50.0, .max = 150.0, .unit = .percent, .advanced = true, .doc = "The centre, down the photo from its top edge" },
    };
};

/// The midpoint (units of the oval) for `size` (percent).
pub fn midOf(size: f32) f32 {
    return smallest + (largest - smallest) * std.math.clamp(size, 0, 100) / 100;
}

/// The size whose midpoint is `mid` (the inverse of `midOf`, rounded to whole percent).
pub fn sizeOf(mid: f32) f32 {
    return std.math.clamp(@round((mid - smallest) / (largest - smallest) * 100), 0, 100);
}

/// The ramp's whole width (units of the oval) for `feather` (percent).
pub fn rampOf(feather: f32) f32 {
    return @max(std.math.clamp(feather, 0, 100) / 100 * widest, vg.min_ramp);
}

/// The feather whose ramp is `ramp` wide (the inverse of `rampOf`, rounded to whole percent).
pub fn featherOf(ramp: f32) f32 {
    if (ramp <= vg.min_ramp) return 0;
    return std.math.clamp(@round(ramp / widest * 100), 0, 100);
}

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) vg.Settings {
    const r = std.math.clamp(p.roundness, -100, 100) / 100;
    const mid = midOf(p.size);
    const half = rampOf(p.feather) / 2;
    return .{
        .amount = p.amount,
        .centre = .{ p.x / 100, p.y / 100 },
        .round = @max(r, 0),
        .power = 2 + (squarest - 2) * @max(-r, 0),
        .inner = mid - half,
        .outer = mid + half,
    };
}

test settingsOf {
    const s = settingsOf(.{});
    try std.testing.expectEqual(@as(f32, -1), s.amount);
    try std.testing.expectEqual([2]f32{ 0.5, 0.5 }, s.centre);
    try std.testing.expectEqual(@as(f32, 2), s.power);
    try std.testing.expectEqual(@as(f32, 0), s.round);
    try std.testing.expectApproxEqAbs(@as(f32, 0.35), s.inner, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 1.15), s.outer, 1e-6);
    try std.testing.expectEqual(@as(f32, 8), settingsOf(.{ .roundness = -100 }).power);
    try std.testing.expectEqual(@as(f32, 1), settingsOf(.{ .roundness = 100 }).round);
    try std.testing.expect(settingsOf(.{ .amount = 0 }).neutral());
    for ([_]f32{ 0, 13, 50, 100 }) |v| {
        try std.testing.expectEqual(v, sizeOf(midOf(v)));
        try std.testing.expectEqual(v, featherOf(rampOf(v)));
    }
}
