//! Per-model camera data, for what a model's files do not state: colour calibrations, where
//! the sensor really clips, and the default exposure.
//! Embedded at compile time from `cameras.zon` and checked there: a bad entry does not build.

const std = @import("std");
const SensorImage = @import("SensorImage.zig");
const Calibration = SensorImage.Calibration;

/// One camera model.
pub const Camera = struct {
    /// As the camera writes them in EXIF.
    make: []const u8,
    model: []const u8,
    /// Where the values come from (program and version, or measurement).
    source: []const u8,
    /// Up to two, by illuminant.
    calibrations: []const Calibration = &.{},
    /// The raw level from which a site counts as clipped, when the file gives only its bit
    /// depth and clipped sites spread below the top of it. Measured on the model's files.
    white: ?f32 = null,
    /// How many stops to brighten the model's pictures by default (Adobe's BaselineExposure),
    /// for files that do not say.
    baseline_exposure: ?f64 = null,
};

/// Every known camera.
pub const cameras: []const Camera = @import("cameras.zon");

comptime {
    @setEvalBranchQuota(4_000_000);
    for (cameras, 0..) |c, i| {
        check(c);
        for (cameras[0..i]) |prev| {
            if (same(prev.make, c.make) and same(prev.model, c.model)) {
                @compileError("cameras.zon: " ++ c.make ++ " " ++ c.model ++ " listed twice");
            }
        }
    }
}

/// The entry of the camera `make` `model` (as in EXIF), or null.
pub fn find(make: []const u8, model: []const u8) ?*const Camera {
    for (cameras) |*c| {
        if (same(c.make, make) and same(c.model, model)) return c;
    }
    return null;
}

/// Case-insensitive, trailing spaces ignored.
fn same(a: []const u8, b: []const u8) bool {
    return std.ascii.eqlIgnoreCase(std.mem.trimEnd(u8, a, " "), std.mem.trimEnd(u8, b, " "));
}

fn check(comptime c: Camera) void {
    const name = c.make ++ " " ++ c.model;
    if (c.make.len == 0 or c.model.len == 0) @compileError("cameras.zon: an entry without make or model");
    if (c.source.len == 0) @compileError("cameras.zon: " ++ name ++ " without a source");
    if (c.calibrations.len > 2) @compileError("cameras.zon: " ++ name ++ " has more than two calibrations");
    if (c.white) |w| if (!(w >= 1 and w <= 65535)) @compileError("cameras.zon: " ++ name ++ ": white level out of range");
    if (c.baseline_exposure) |b| if (!(@abs(b) <= SensorImage.Color.max_baseline_exposure)) @compileError("cameras.zon: " ++ name ++ ": baseline exposure out of range");
    for (c.calibrations) |cal| {
        if (!plausible(cal.color_matrix)) @compileError("cameras.zon: " ++ name ++ ": colour matrix not plausible");
        if (cal.forward_matrix) |m| if (!plausible(m)) @compileError("cameras.zon: " ++ name ++ ": forward matrix not plausible");
        if (cal.camera_calibration) |m| if (!plausible(m)) @compileError("cameras.zon: " ++ name ++ ": camera calibration not plausible");
    }
}

/// Largest magnitude of a matrix coefficient taken as real.
pub const max_coefficient = 100;

/// Finite, not too large, and invertible: what any colour matrix must be.
pub fn plausible(m: SensorImage.Matrix) bool {
    for (m) |v| if (!std.math.isFinite(v) or @abs(v) > max_coefficient) return false;
    const det = m[0] * (m[4] * m[8] - m[5] * m[7]) -
        m[1] * (m[3] * m[8] - m[5] * m[6]) +
        m[2] * (m[3] * m[7] - m[4] * m[6]);
    return @abs(det) > 1e-6;
}

test find {
    const om1 = find("OM Digital Solutions", "OM-1").?;
    try std.testing.expectEqualStrings("OM-1", om1.model);
    try std.testing.expectEqual(0.37, om1.baseline_exposure.?);
    try std.testing.expectEqual(om1, find("om digital solutions  ", "om-1 ").?);
    try std.testing.expectEqual(null, find("OM Digital Solutions", "OM-10"));
    try std.testing.expectEqual(null, find("", ""));
    // Older makes and models as their files write them.
    try std.testing.expectEqual(4000, find("OLYMPUS IMAGING CORP.  ", "E-M10").?.white.?);
    try std.testing.expect(find("OLYMPUS OPTICAL CO.,LTD", "E-20,E-20N,E-20P") != null);
}

test plausible {
    const identity: SensorImage.Matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 };
    try std.testing.expect(plausible(identity));
    try std.testing.expect(!plausible(.{ 1, 2, 3, 2, 4, 6, 0, 0, 1 })); // singular
    try std.testing.expect(!plausible(.{ std.math.nan(f64), 0, 0, 0, 1, 0, 0, 0, 1 }));
    try std.testing.expect(!plausible(.{ 1e9, 0, 0, 0, 1, 0, 0, 0, 1 }));
}
