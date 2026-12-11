//! Graduated density: one side of the photo darkened (or lightened) by some stops, eased across
//! a band around a line, like a graduated ND filter in front of the lens: a bright sky brought
//! down to the land. On the scene's light before AgX, after the exposures, so tone mapping
//! handles the range it opens or closes; colours kept. An adjustment: off until added,
//! repeatable, masked. The line is placed on the photo (the tool bar's G): its centre, its angle
//! and the band's hardness.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");
const gd = kernels.graduated;

pub const name = "graduated_density";
pub const doc = "Darkens or lightens one side of the photo, eased across a line, like a graduated ND filter";
pub const section: pipe.Section = .effects;
pub const masks = true;
pub const presence: pipe.Presence = .off;
pub const repeatable = true;

/// The widest band, at hardness 0: a fraction of the photo's longer side.
pub const widest = 0.6;

pub const Params = struct {
    density: f32 = -1,
    hardness: f32 = 50,
    x: f32 = 50,
    y: f32 = 50,
    angle: f32 = 0,

    pub const meta = .{
        .density = .{ .min = -6.0, .max = 6.0, .unit = .ev, .track = .exposure, .doc = "Stops on the dense side: -1 halves its light, as a one-stop ND filter; positive lightens" },
        .hardness = .{ .whole = true, .min = 0.0, .max = 100.0, .unit = .percent, .doc = "How sharply it passes from clear to dense: 0 eases across most of the photo, 100 is a hard edge" },
        .x = .{ .min = -50.0, .max = 150.0, .unit = .percent, .advanced = true, .doc = "The line's centre, across the photo from its left edge" },
        .y = .{ .min = -50.0, .max = 150.0, .unit = .percent, .advanced = true, .doc = "The line's centre, down the photo from its top edge" },
        .angle = .{ .min = -180.0, .max = 180.0, .unit = .degrees, .advanced = true, .doc = "The line's angle, clockwise from level; at 0 the dense side is above it" },
    };
};

/// The band's width, a fraction of the longer side, for `hardness` (percent).
pub fn bandOf(hardness: f32) f32 {
    return @max((1 - std.math.clamp(hardness, 0, 100) / 100) * widest, gd.min_band);
}

/// The hardness whose band is `band` wide (the inverse of `bandOf`, rounded to whole percent).
pub fn hardnessOf(band: f32) f32 {
    return std.math.clamp(@round((1 - band / widest) * 100), 0, 100);
}

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) gd.Settings {
    return .{ .density = p.density, .centre = .{ p.x / 100, p.y / 100 }, .angle = p.angle, .band = bandOf(p.hardness) };
}

test settingsOf {
    const s = settingsOf(.{});
    try std.testing.expectEqual(@as(f32, -1), s.density);
    try std.testing.expectEqual([2]f32{ 0.5, 0.5 }, s.centre);
    try std.testing.expectApproxEqAbs(@as(f32, 0.3), s.band, 1e-6);
    try std.testing.expectEqual(gd.min_band, settingsOf(.{ .hardness = 100 }).band);
    try std.testing.expect(settingsOf(.{ .density = 0 }).neutral());
    for ([_]f32{ 0, 13, 50, 99 }) |h| try std.testing.expectEqual(h, hardnessOf(bandOf(h)));
}
