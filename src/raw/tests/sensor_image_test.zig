//! Tests of `SensorImage.validate`: a valid image, then each promise broken in turn.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const SensorImage = @import("../SensorImage.zig");

const w = 8;
const h = 6;

/// A valid image over the caller's buffers; tests break one field at a time.
const Fixture = struct {
    pixels: [w * h]u16 = @splat(100),
    levels: [4]f32 = .{ 60, 61, 62, 63 },
    delta_h: [w - 2]f32 = @splat(0.5),
    delta_v: [h - 2]f32 = @splat(-0.5),

    fn image(f: *Fixture) SensorImage {
        return .{
            .width = w,
            .height = h,
            .pixels = &f.pixels,
            .cfa = .bayer("RGGB"),
            .black = .{ .rows = 2, .columns = 2, .levels = &f.levels, .delta_h = &f.delta_h, .delta_v = &f.delta_v },
            .white = @splat(4095),
            .active_area = .{ .x = 1, .y = 1, .width = w - 2, .height = h - 2 },
            .crop = .{ .x = 2, .y = 2, .width = 3, .height = 2 },
            .color = .{
                .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 } }, null },
                .source = .database,
                .as_shot_neutral = .{ 0.5, 1, 0.6 },
            },
        };
    }
};

fn expectInvalid(s: SensorImage, reason: []const u8) !void {
    var diag: core.Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidData, s.validate(&diag));
    try testing.expectEqualStrings(reason, diag.reason);
}

test "a valid image passes" {
    var f: Fixture = .{};
    try f.image().validate(null);
    // Linear raw without a pattern, no tables, no calibration.
    var px: [w * h * 3]u16 = @splat(0);
    try (SensorImage{ .width = w, .height = h, .channels = 3, .pixels = &px, .active_area = .sized(w, h), .crop = .sized(w, h) }).validate(null);
}

test "sizes" {
    var f: Fixture = .{};
    var s = f.image();
    s.width = 0;
    try expectInvalid(s, "image size out of limits");
    s = f.image();
    s.width = core.limits.max_dimension + 1;
    try expectInvalid(s, "image size out of limits");
    s = f.image();
    s.width = core.limits.max_dimension;
    s.height = core.limits.max_dimension;
    try expectInvalid(s, "image size out of limits");
    s = f.image();
    s.channels = 5;
    try expectInvalid(s, "image channels not 1 to 4");
    s = f.image();
    s.pixels = s.pixels[1..];
    try expectInvalid(s, "image samples not width by height by channels");
}

test "pattern" {
    var f: Fixture = .{};
    var s = f.image();
    s.channels = 3;
    var px: [w * h * 3]u16 = undefined;
    s.pixels = &px;
    try expectInvalid(s, "colour filter pattern on linear raw");
    s = f.image();
    s.cfa.?.width = 0;
    try expectInvalid(s, "colour filter pattern size");
    s = f.image();
    s.cfa.?.width = 9;
    s.cfa.?.height = 8;
    try expectInvalid(s, "colour filter pattern size");
    s = f.image();
    s.cfa.?.colors[3] = SensorImage.Cfa.max_color + 1;
    try expectInvalid(s, "colour filter colour");
    // Beyond the pattern's sites the colours are not looked at.
    s = f.image();
    s.cfa.?.colors[4] = 200;
    try s.validate(null);
}

test "areas" {
    var f: Fixture = .{};
    var s = f.image();
    s.active_area.width = w;
    try expectInvalid(s, "active area outside the sensor");
    s = f.image();
    s.active_area.height = 0;
    try expectInvalid(s, "active area outside the sensor");
    s = f.image();
    s.crop.x = 0;
    try expectInvalid(s, "crop outside the active area");
    s = f.image();
    s.crop.width = 0;
    try expectInvalid(s, "crop outside the active area");
}

test "black and white levels" {
    var f: Fixture = .{};
    var s = f.image();
    s.black.rows = 0;
    try expectInvalid(s, "black level pattern size");
    s = f.image();
    s.black.levels = s.black.levels[1..];
    try expectInvalid(s, "black levels not rows by columns by channels");
    s = f.image();
    s.black.delta_h = s.black.delta_h[1..];
    try expectInvalid(s, "black level column deltas not one per column");
    s = f.image();
    s.black.delta_v = s.black.delta_v[1..];
    try expectInvalid(s, "black level row deltas not one per row");
    s = f.image();
    f.levels[2] = std.math.nan(f32);
    try expectInvalid(s, "black level out of range");
    f.levels[2] = -1;
    try expectInvalid(s, "black level out of range");
    f.levels[2] = 62;
    f.delta_v[0] = std.math.inf(f32);
    try expectInvalid(s, "black level delta out of range");
    f.delta_v[0] = 0;
    s.white[3] = 0;
    try expectInvalid(s, "white level out of range");
    s.white[3] = std.math.nan(f32);
    try expectInvalid(s, "white level out of range");
    s.white[3] = 70000;
    try expectInvalid(s, "white level out of range");
}

test "colour" {
    var f: Fixture = .{};
    var s = f.image();
    s.color.source = .none;
    try expectInvalid(s, "colour calibration source");
    s = f.image();
    s.color.calibrations[1] = s.color.calibrations[0];
    s.color.calibrations[0] = null;
    try expectInvalid(s, "colour calibration source");
    s.color.source = .none;
    try expectInvalid(s, "second colour calibration without a first");
    s = f.image();
    s.color.calibrations[0].?.forward_matrix = @splat(0);
    try expectInvalid(s, "colour matrix implausible");
    s = f.image();
    s.color.analog_balance[1] = 0;
    try expectInvalid(s, "analog balance not positive");
    s = f.image();
    s.color.as_shot_neutral.?[2] = std.math.inf(f64);
    try expectInvalid(s, "as-shot neutral not positive");
    s = f.image();
    s.color.white_presets[3] = .{ 0.5, -0.1 };
    try expectInvalid(s, "white preset not positive");
    s = f.image();
    s.color.as_shot_white_xy = .{ 0.3, 1 };
    try expectInvalid(s, "as-shot white out of range");
    s = f.image();
    s.color.baseline_exposure = std.math.nan(f64);
    try expectInvalid(s, "baseline exposure out of range");
    s.color.baseline_exposure = -17;
    try expectInvalid(s, "baseline exposure out of range");
}
