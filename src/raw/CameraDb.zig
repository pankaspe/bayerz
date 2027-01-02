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
    /// The level of a site without light, for files that do not state one, at the depth of `white`.
    black: ?f32 = null,
    /// How many stops to brighten the model's pictures by default (Adobe's BaselineExposure),
    /// for files that do not say.
    baseline_exposure: ?f64 = null,
    /// Canon: `white` at the lowest sensitivities (to ISO 125), and at those the camera makes by
    /// scaling the next one down (ISO 160, 320, 640...).
    white_base: ?f32 = null,
    white_pulled: ?f32 = null,
    /// Canon: added to the exposure of a file with a black of 512 from a model that also writes 2048.
    low_black_exposure: f64 = 0,
    /// Sony: the sensitivities under the sensor's own, which the camera makes by exposing more. Only
    /// for the bodies whose files do not say it better (`sony.brightnessStops`).
    pulled: ?Pulled = null,

    /// Panasonic: what the sensor clips at, and the default exposure, under the sensor's own
    /// sensitivity. The last whose `below` is over the photo's applies.
    low: []const Low = &.{},

    pub const Low = struct { below: u32, white: f32, baseline_exposure: f64 };

    pub fn lowAt(c: Camera, iso: ?u32) ?Low {
        const v = iso orelse return null;
        var found: ?Low = null;
        for (c.low) |l| if (v < l.below) {
            found = l;
        };
        return found;
    }

    /// Under ISO `below` a photo is `stops` lighter than its sensitivity says.
    pub const Pulled = struct { below: u32, stops: f64 };

    /// Stops to take off the default exposure of a photo at `iso`.
    pub fn pulledStops(c: Camera, iso: ?u32) f64 {
        const p = c.pulled orelse return 0;
        return if ((iso orelse return 0) < p.below) p.stops else 0;
    }
};

/// Every known camera.
pub const cameras: []const Camera = @import("cameras.zon");

comptime {
    @setEvalBranchQuota(20_000_000);
    for (cameras, 0..) |c, i| {
        check(c);
        for (other_names) |o| if (same(o[0], c.model)) @compileError("cameras.zon: " ++ c.model ++ " is another body's other name");
        for (cameras[0..i]) |prev| {
            if (same(prev.make, c.make) and same(prev.model, c.model)) {
                @compileError("cameras.zon: " ++ c.make ++ " " ++ c.model ++ " listed twice");
            }
        }
    }
}

/// The entry of the camera `make` `model` (as in EXIF), or null.
pub fn find(make: []const u8, model: []const u8) ?*const Camera {
    const name = for (other_names) |o| {
        if (same(o[0], model)) break o[1];
    } else model;
    for (cameras) |*c| {
        if (same(c.make, make) and same(c.model, name)) return c;
    }
    return null;
}

/// Bodies sold under more than one name: what the file says, then the entry's model (Canon's in
/// America, in Japan and in China).
const other_names = [_][2][]const u8{
    .{ "Canon EOS DIGITAL REBEL XT", "Canon EOS 350D DIGITAL" },
    .{ "Canon EOS Kiss Digital N", "Canon EOS 350D DIGITAL" },
    .{ "Canon EOS DIGITAL REBEL XTi", "Canon EOS 400D DIGITAL" },
    .{ "Canon EOS Kiss Digital X", "Canon EOS 400D DIGITAL" },
    .{ "Canon EOS DIGITAL REBEL XSi", "Canon EOS 450D" },
    .{ "Canon EOS Kiss X2", "Canon EOS 450D" },
    .{ "Canon EOS DIGITAL REBEL XS", "Canon EOS 1000D" },
    .{ "Canon EOS Kiss F", "Canon EOS 1000D" },
    .{ "Canon EOS REBEL T1i", "Canon EOS 500D" },
    .{ "Canon EOS Kiss X3", "Canon EOS 500D" },
    .{ "Canon EOS REBEL T2i", "Canon EOS 550D" },
    .{ "Canon EOS Kiss X4", "Canon EOS 550D" },
    .{ "Canon EOS REBEL T3i", "Canon EOS 600D" },
    .{ "Canon EOS Kiss X5", "Canon EOS 600D" },
    .{ "Canon EOS REBEL T3", "Canon EOS 1100D" },
    .{ "Canon EOS Kiss X50", "Canon EOS 1100D" },
    .{ "Canon EOS REBEL T4i", "Canon EOS 650D" },
    .{ "Canon EOS Kiss X6i", "Canon EOS 650D" },
    .{ "Canon EOS REBEL T5i", "Canon EOS 700D" },
    .{ "Canon EOS Kiss X7i", "Canon EOS 700D" },
    .{ "Canon EOS REBEL T5", "Canon EOS 1200D" },
    .{ "Canon EOS Kiss X70", "Canon EOS 1200D" },
    .{ "Canon EOS Hi", "Canon EOS 1200D" },
    .{ "Canon EOS REBEL SL1", "Canon EOS 100D" },
    .{ "Canon EOS Kiss X7", "Canon EOS 100D" },
    .{ "Canon EOS REBEL T6i", "Canon EOS 750D" },
    .{ "Canon EOS Kiss X8i", "Canon EOS 750D" },
    .{ "Canon EOS REBEL T6s", "Canon EOS 760D" },
    .{ "Canon EOS 8000D", "Canon EOS 760D" },
    .{ "Canon EOS REBEL T6", "Canon EOS 1300D" },
    .{ "Canon EOS Kiss X80", "Canon EOS 1300D" },
    .{ "Canon EOS REBEL T7i", "Canon EOS 800D" },
    .{ "Canon EOS Kiss X9i", "Canon EOS 800D" },
    .{ "Canon EOS 9000D", "Canon EOS 77D" },
    .{ "Canon EOS REBEL SL2", "Canon EOS 200D" },
    .{ "Canon EOS Kiss X9", "Canon EOS 200D" },
    .{ "Canon EOS REBEL T7", "Canon EOS 2000D" },
    .{ "Canon EOS 1500D", "Canon EOS 2000D" },
    .{ "Canon EOS Kiss X90", "Canon EOS 2000D" },
    .{ "Canon EOS REBEL T100", "Canon EOS 4000D" },
    .{ "Canon EOS 3000D", "Canon EOS 4000D" },
    .{ "Canon EOS 60Da", "Canon EOS 60D" },
    .{ "Canon EOS 20Da", "Canon EOS 20D" },
    .{ "Canon PowerShot S100V", "Canon PowerShot S100" },
    .{ "Canon EOS REBEL SL3", "Canon EOS 250D" },
    .{ "Canon EOS Kiss X10", "Canon EOS 250D" },
    .{ "Canon EOS 200D II", "Canon EOS 250D" },
    .{ "Canon EOS REBEL T8i", "Canon EOS 850D" },
    .{ "Canon EOS Kiss X10i", "Canon EOS 850D" },
    .{ "Canon EOS KISS M", "Canon EOS M50" },
    .{ "Canon EOS KISS M2", "Canon EOS M50m2" },
    // Panasonic's, by region, and bodies with the same sensor and colours as the one before.
    .{ "DMC-G70", "DMC-G7" },
    .{ "DMC-G80", "DMC-G8" },
    .{ "DMC-G81", "DMC-G8" },
    .{ "DMC-G85", "DMC-G8" },
    .{ "DMC-GX80", "DMC-GX85" },
    .{ "DMC-GX7MK2", "DMC-GX85" },
    .{ "DMC-GM1S", "DMC-GM1" },
    .{ "DC-G90", "DC-G95" },
    .{ "DC-G91", "DC-G95" },
    .{ "DC-G95D", "DC-G95" },
    .{ "DC-G97", "DC-G95" },
    .{ "DC-G99", "DC-G95" },
    .{ "DC-G99D", "DC-G95" },
    .{ "DC-G99M2", "DC-G95" },
    .{ "DC-GX800", "DC-GF9" },
    .{ "DC-GX850", "DC-GF9" },
    .{ "DC-GX880", "DC-GF10" },
    .{ "DC-GF90", "DC-GF10" },
    .{ "DC-G100D", "DC-G100" },
    .{ "DC-G110", "DC-G100" },
    .{ "DC-GX7MK3", "DC-GX9" },
    .{ "DC-S5D", "DC-S5" },
    .{ "DC-FZ1000M2", "DC-FZ10002" },
    .{ "DC-FZ81", "DC-FZ80" },
    .{ "DC-FZ82", "DC-FZ80" },
    .{ "DC-FZ83", "DC-FZ80" },
    .{ "DC-FZ85", "DC-FZ80" },
    .{ "DC-FZ45", "DC-FZ80" },
    .{ "DC-FZ80D", "DC-FZ80" },
    .{ "DC-FZ82D", "DC-FZ80" },
    .{ "DC-S5M2X", "DC-S5M2" },
    .{ "DC-TZ202", "DC-TZ200" },
    .{ "DC-TZ220", "DC-TZ200" },
    .{ "DC-ZS200", "DC-TZ200" },
    .{ "DC-TX2", "DC-TZ200" },
    .{ "DC-TZ200D", "DC-TZ200" },
    .{ "DC-TZ202D", "DC-TZ200" },
    .{ "DC-TZ220D", "DC-TZ200" },
    .{ "DC-ZS200D", "DC-TZ200" },
    .{ "DC-TX2D", "DC-TZ200" },
    .{ "DC-TZ300", "DC-TZ200" },
    .{ "DC-ZS300", "DC-TZ200" },
    .{ "DC-TZ91", "DC-TZ90" },
    .{ "DC-TZ92", "DC-TZ90" },
    .{ "DC-TZ93", "DC-TZ90" },
    .{ "DC-ZS70", "DC-TZ90" },
    .{ "DC-TZ96", "DC-TZ95" },
    .{ "DC-TZ97", "DC-TZ95" },
    .{ "DC-ZS80", "DC-TZ95" },
    .{ "DC-TZ95D", "DC-TZ95" },
    .{ "DC-TZ96D", "DC-TZ95" },
    .{ "DC-ZS80D", "DC-TZ95" },
    .{ "DC-TZ99", "DC-TZ95" },
    .{ "DC-ZS99", "DC-TZ95" },
    .{ "DMC-CM10", "DMC-CM1" },
    .{ "DMC-FX180", "DMC-FX150" },
    .{ "DMC-FZ2500", "DMC-FZ2000" },
    .{ "DMC-FZH1", "DMC-FZ2000" },
    .{ "DMC-FZ330", "DMC-FZ300" },
    .{ "DMC-FZ38", "DMC-FZ35" },
    .{ "DMC-FZ40", "DMC-FZ45" },
    .{ "DMC-FZ72", "DMC-FZ70" },
    .{ "DMC-LX15", "DMC-LX10" },
    .{ "DMC-LX9", "DMC-LX10" },
    .{ "DMC-TZ101", "DMC-TZ100" },
    .{ "DMC-TZ110", "DMC-TZ100" },
    .{ "DMC-TX1", "DMC-TZ100" },
    .{ "DMC-ZS100", "DMC-TZ100" },
    .{ "DMC-TZ61", "DMC-TZ60" },
    .{ "DMC-ZS40", "DMC-TZ60" },
    .{ "DMC-TZ71", "DMC-TZ70" },
    .{ "DMC-ZS50", "DMC-TZ70" },
    .{ "DMC-TZ81", "DMC-TZ80" },
    .{ "DMC-TZ85", "DMC-TZ80" },
    .{ "DMC-ZS60", "DMC-TZ80" },
    .{ "E-M10MarkIIIS", "E-M10 Mark III" },
};

/// Case-insensitive, trailing spaces ignored.
fn same(a: []const u8, b: []const u8) bool {
    return std.ascii.eqlIgnoreCase(std.mem.trimEnd(u8, a, " "), std.mem.trimEnd(u8, b, " "));
}

fn check(comptime c: Camera) void {
    const name = c.make ++ " " ++ c.model;
    if (c.make.len == 0 or c.model.len == 0) @compileError("cameras.zon: an entry without make or model");
    if (c.source.len == 0) @compileError("cameras.zon: " ++ name ++ " without a source");
    if (c.calibrations.len > 2) @compileError("cameras.zon: " ++ name ++ " has more than two calibrations");
    for ([_]?f32{ c.white, c.white_base, c.white_pulled }) |white| if (white) |w| if (!(w >= 1 and w <= 65535)) @compileError("cameras.zon: " ++ name ++ ": white level out of range");
    if (c.black) |b| if (!(b >= 0 and b < c.white orelse 0)) @compileError("cameras.zon: " ++ name ++ ": black level without a white above it");
    if (c.baseline_exposure) |b| if (!(@abs(b) <= SensorImage.Color.max_baseline_exposure)) @compileError("cameras.zon: " ++ name ++ ": baseline exposure out of range");
    if (c.pulled) |p| if (p.below > 400 or !(p.stops > 0 and p.stops <= 1)) @compileError("cameras.zon: " ++ name ++ ": pulled sensitivities out of range");
    for (c.low, 0..) |l, i| {
        if (l.below == 0 or l.below > 400 or !(l.white >= 1 and l.white <= c.white orelse 65535) or !(@abs(l.baseline_exposure) <= SensorImage.Color.max_baseline_exposure)) @compileError("cameras.zon: " ++ name ++ ": low sensitivities out of range");
        if (i > 0 and l.below >= c.low[i - 1].below) @compileError("cameras.zon: " ++ name ++ ": low sensitivities not from the highest down");
    }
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
    // Every other name leads to a body, and only once.
    for (other_names, 0..) |o, i| {
        const known = for ([_][]const u8{ "Canon", "Panasonic", "OLYMPUS CORPORATION" }) |make| {
            if (find(make, o[0]) != null) break true;
        } else false;
        try std.testing.expect(known);
        for (other_names[0..i]) |prev| try std.testing.expect(!same(prev[0], o[0]));
    }
}

test "Camera.lowAt: the lowest step that holds the sensitivity" {
    const c: Camera = .{ .make = "M", .model = "N", .source = "test", .low = &.{
        .{ .below = 160, .white = 3200, .baseline_exposure = 0 },
        .{ .below = 125, .white = 2600, .baseline_exposure = -0.5 },
    } };
    try std.testing.expectEqual(null, c.lowAt(null));
    try std.testing.expectEqual(null, c.lowAt(160));
    try std.testing.expectEqual(3200, c.lowAt(125).?.white);
    try std.testing.expectEqual(2600, c.lowAt(100).?.white);
}

test plausible {
    const identity: SensorImage.Matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 };
    try std.testing.expect(plausible(identity));
    try std.testing.expect(!plausible(.{ 1, 2, 3, 2, 4, 6, 0, 0, 1 })); // singular
    try std.testing.expect(!plausible(.{ std.math.nan(f64), 0, 0, 0, 1, 0, 0, 0, 1 }));
    try std.testing.expect(!plausible(.{ 1e9, 0, 0, 0, 1, 0, 0, 0, 1 }));
}
