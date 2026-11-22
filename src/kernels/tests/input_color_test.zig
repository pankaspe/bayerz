const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const input_color = @import("../input_color.zig");
const Multipliers = @import("../white_balance.zig").Multipliers;
const Mat3 = core.Mat3;
const color = core.color;
const SensorImage = raw.SensorImage;

// The OM-1's colour matrices (XYZ to the camera's RGB) under illuminant A and D65.
const om1_a: SensorImage.Matrix = .{ 1.1345, -0.6856, 0.0888, -0.2931, 1.0978, 0.224, 0.0075, 0.0408, 0.7003 };
const om1_d65: SensorImage.Matrix = .{ 0.9488, -0.3984, -0.0714, -0.2887, 1.0945, 0.2229, -0.0137, 0.096, 0.5786 };

fn mat(m: SensorImage.Matrix) Mat3 {
    return .{ .rows = .{ .{ m[0], m[1], m[2] }, .{ m[3], m[4], m[5] }, .{ m[6], m[7], m[8] } } };
}

fn flatten(m: Mat3) SensorImage.Matrix {
    return .{ m.rows[0][0], m.rows[0][1], m.rows[0][2], m.rows[1][0], m.rows[1][1], m.rows[1][2], m.rows[2][0], m.rows[2][1], m.rows[2][2] };
}

/// What a camera with `xyz_to_camera` records of a colour (XYZ), and the neutral of `white`:
/// both scaled so that the neutral's green is 1, as raw data and DNG neutrals are.
const Shot = struct {
    neutral: [3]f64,
    scale: f64,
    xyz_to_camera: Mat3,

    fn init(xyz_to_camera: Mat3, white: color.Xy) Shot {
        const n = xyz_to_camera.apply(color.xyzOf(white, 1));
        return .{ .neutral = .{ n[0] / n[1], 1, n[2] / n[1] }, .scale = 1 / n[1], .xyz_to_camera = xyz_to_camera };
    }

    fn record(s: Shot, xyz: color.Xyz) [3]f64 {
        const c = s.xyz_to_camera.apply(xyz);
        return .{ c[0] * s.scale, c[1] * s.scale, c[2] * s.scale };
    }
};

fn colorOf(a: SensorImage.Calibration, b: ?SensorImage.Calibration) SensorImage.Color {
    return .{ .calibrations = .{ a, b }, .source = .file };
}

fn calibration(illuminant: SensorImage.Illuminant, m: SensorImage.Matrix) SensorImage.Calibration {
    return .{ .illuminant = illuminant, .color_matrix = m };
}

/// The colour through the whole chain: balance the camera values, then the matrix.
fn develop(i: input_color.Input, camera: [3]f64) [3]f64 {
    var balanced: [3]f64 = undefined;
    for (&balanced, camera, i.multipliers.rgb) |*o, c, m| o.* = c * m;
    return i.matrix.apply(balanced);
}

const test_colors = [_]color.Xyz{
    .{ 0.20, 0.15, 0.30 }, .{ 0.45, 0.60, 0.12 }, .{ 0.05, 0.04, 0.03 }, .{ 0.70, 0.72, 0.66 }, .{ 0.31, 0.20, 0.02 },
};

test "under D65 with one matrix every colour comes out as its working-space colour" {
    const shot = Shot.init(mat(om1_d65), color.illuminant.d65);
    var c = colorOf(calibration(.d65, om1_d65), null);
    c.as_shot_neutral = shot.neutral;
    const i = try input_color.derive(c, .rec2020, .cat16);
    try testing.expect(!i.forward);
    try testing.expectApproxEqAbs(color.illuminant.d65.x, i.white.x, 1e-7);
    try testing.expectApproxEqAbs(color.illuminant.d65.y, i.white.y, 1e-7);
    const to_rec2020 = color.Primaries.rec2020.xyzToRgb().?;
    for (test_colors) |xyz| {
        const got = develop(i, shot.record(xyz));
        const want = to_rec2020.apply(xyz);
        for (got, want) |g, w| try testing.expectApproxEqAbs(w, g, 2e-6);
    }
    // The neutral itself, balanced, is 1 in all three; and the multipliers are green over each.
    const grey = develop(i, shot.neutral);
    for (grey) |v| try testing.expectApproxEqAbs(@as(f64, 1), v, 2e-6);
    for (i.multipliers.rgb, shot.neutral) |m, n| try testing.expectApproxEqAbs(@as(f32, @floatCast(1 / n)), m, 1e-6);
}

test "another working space only changes the matrix, not what white is" {
    const shot = Shot.init(mat(om1_d65), color.illuminant.d65);
    var c = colorOf(calibration(.d65, om1_d65), null);
    c.as_shot_neutral = shot.neutral;
    const i = try input_color.derive(c, .srgb, .bradford);
    const to_srgb = color.Primaries.srgb.xyzToRgb().?;
    const got = develop(i, shot.record(test_colors[1]));
    const want = to_srgb.apply(test_colors[1]);
    for (got, want) |g, w| try testing.expectApproxEqAbs(w, g, 2e-6);
}

/// The model's own blend of the two OM-1 matrices at `kelvin`.
fn blended(kelvin: f64) Mat3 {
    const weight_a = (1.0 / kelvin - 1.0 / 6504.0) / (1.0 / 2856.0 - 1.0 / 6504.0);
    var r: Mat3 = undefined;
    for (0..3) |i| for (0..3) |j| {
        r.rows[i][j] = weight_a * mat(om1_a).rows[i][j] + (1 - weight_a) * mat(om1_d65).rows[i][j];
    };
    return r;
}

test "between two illuminants the white is found, and the colours follow" {
    // A shot under a 4300 K light: the matrix is the blend at the white's own temperature.
    const white = color.Xy{ .x = 0.3621, .y = 0.3752 };
    const kelvin = color.correlatedTemperature(white);
    try testing.expect(kelvin > 3500 and kelvin < 5000);
    const shot = Shot.init(blended(kelvin), white);
    var c = colorOf(calibration(.standard_a, om1_a), calibration(.d65, om1_d65));
    c.as_shot_neutral = shot.neutral;
    const i = try input_color.derive(c, .rec2020, .cat16);
    try testing.expectApproxEqAbs(white.x, i.white.x, 1e-6);
    try testing.expectApproxEqAbs(white.y, i.white.y, 1e-6);
    // The colours, adapted from that white to the working space's (to f32 precision of the balance).
    const adapt = color.Cat.cat16.adaptation(color.xyzOf(white, 1), color.xyzOf(color.illuminant.d65, 1), 1).?;
    const to_rec2020 = color.Primaries.rec2020.xyzToRgb().?.mul(adapt);
    for (test_colors) |xyz| {
        const got = develop(i, shot.record(xyz));
        const want = to_rec2020.apply(xyz);
        for (got, want) |g, w| try testing.expectApproxEqAbs(w, g, 1e-6);
    }
}

test "beyond the two illuminants each matrix is used alone, and their order does not matter" {
    for ([_]color.Xy{ .{ .x = 0.4476, .y = 0.4074 }, .{ .x = 0.3127, .y = 0.329 }, .{ .x = 0.29, .y = 0.30 } }) |white| {
        const shot = Shot.init(if (white.x > 0.4) mat(om1_a) else mat(om1_d65), white);
        var ab = colorOf(calibration(.standard_a, om1_a), calibration(.d65, om1_d65));
        var ba = colorOf(calibration(.d65, om1_d65), calibration(.standard_a, om1_a));
        ab.as_shot_neutral = shot.neutral;
        ba.as_shot_neutral = shot.neutral;
        const x = try input_color.derive(ab, .rec2020, .cat16);
        const y = try input_color.derive(ba, .rec2020, .cat16);
        try testing.expect(x.matrix.approxEqual(y.matrix, 1e-12));
        try testing.expectEqual(x.multipliers.rgb, y.multipliers.rgb);
    }
    // Warmer than A (about 2500 K), the A matrix alone: the white is recovered exactly.
    const warm: color.Xy = .{ .x = 0.4770, .y = 0.4137 };
    try testing.expect(color.correlatedTemperature(warm) < 2800);
    const shot = Shot.init(mat(om1_a), warm);
    var c = colorOf(calibration(.standard_a, om1_a), calibration(.d65, om1_d65));
    c.as_shot_neutral = shot.neutral;
    const i = try input_color.derive(c, .rec2020, .cat16);
    try testing.expectApproxEqAbs(warm.x, i.white.x, 1e-7);
    try testing.expectApproxEqAbs(warm.y, i.white.y, 1e-7);
}

test "a file that gives only the white point gets the same balance" {
    const white = color.illuminant.d65;
    const shot = Shot.init(mat(om1_d65), white);
    var with_neutral = colorOf(calibration(.standard_a, om1_a), calibration(.d65, om1_d65));
    with_neutral.as_shot_neutral = shot.neutral;
    var with_white = colorOf(calibration(.standard_a, om1_a), calibration(.d65, om1_d65));
    with_white.as_shot_white_xy = .{ white.x, white.y };
    const a = try input_color.derive(with_neutral, .rec2020, .cat16);
    const b = try input_color.derive(with_white, .rec2020, .cat16);
    for (a.multipliers.rgb, b.multipliers.rgb) |x, y| try testing.expectApproxEqAbs(x, y, 1e-5);
    try testing.expect(a.matrix.approxEqual(b.matrix, 1e-5));
}

test "forward matrices agree with the colour matrices they are made from" {
    const shot = Shot.init(mat(om1_d65), color.illuminant.d65);
    // The forward matrix that models the same camera: balanced camera to XYZ under D50.
    const to_d50 = color.Cat.cat16.adaptation(color.xyzOf(color.illuminant.d65, 1), color.xyzOf(color.illuminant.d50, 1), 1).?;
    const forward = to_d50.mul(mat(om1_d65).inverse().?).mul(Mat3.diagonal(shot.neutral));
    var plain = colorOf(calibration(.d65, om1_d65), null);
    plain.as_shot_neutral = shot.neutral;
    var with_forward = colorOf(.{ .illuminant = .d65, .color_matrix = om1_d65, .forward_matrix = flatten(forward) }, null);
    with_forward.as_shot_neutral = shot.neutral;
    const a = try input_color.derive(plain, .rec2020, .cat16);
    const b = try input_color.derive(with_forward, .rec2020, .cat16);
    try testing.expect(!a.forward and b.forward);
    try testing.expect(a.matrix.approxEqual(b.matrix, 1e-9));
}

test "forward matrices are used only when every calibration has one" {
    const shot = Shot.init(mat(om1_d65), color.illuminant.d65);
    var one = colorOf(.{ .illuminant = .standard_a, .color_matrix = om1_a, .forward_matrix = om1_a }, calibration(.d65, om1_d65));
    one.as_shot_neutral = shot.neutral;
    try testing.expect(!(try input_color.derive(one, .rec2020, .cat16)).forward);
}

test "the analog balance and the unit's calibration are part of the camera" {
    // A camera whose analog stage amplifies red by 1.5: its matrix is that times the model's.
    const ab: [3]f64 = .{ 1.5, 1, 1 };
    const model = Mat3.diagonal(ab).mul(mat(om1_d65));
    const shot = Shot.init(model, color.illuminant.d65);
    var c = colorOf(calibration(.d65, om1_d65), null);
    c.analog_balance = ab;
    c.as_shot_neutral = shot.neutral;
    const i = try input_color.derive(c, .rec2020, .cat16);
    const to_rec2020 = color.Primaries.rec2020.xyzToRgb().?;
    for (test_colors) |xyz| {
        const got = develop(i, shot.record(xyz));
        const want = to_rec2020.apply(xyz);
        for (got, want) |g, w| try testing.expectApproxEqAbs(w, g, 2e-6);
    }
}

test "what it refuses" {
    try testing.expectError(error.NoCalibration, input_color.derive(.{ .as_shot_neutral = .{ 0.5, 1, 0.6 } }, .rec2020, .cat16));
    const c = colorOf(calibration(.d65, om1_d65), null);
    try testing.expectError(error.NoWhitePoint, input_color.derive(c, .rec2020, .cat16));
    var singular = colorOf(calibration(.d65, .{ 1, 0, 0, 0, 0, 0, 0, 0, 1 }), null);
    singular.as_shot_neutral = .{ 0.5, 1, 0.6 };
    try testing.expectError(error.Singular, input_color.derive(singular, .rec2020, .cat16));
    var absurd = colorOf(calibration(.d65, om1_d65), null);
    absurd.as_shot_white_xy = .{ 0.9, 0.9 };
    try testing.expectError(error.Singular, input_color.derive(absurd, .rec2020, .cat16));
}

test "a neutral that would give absurd multipliers is refused, a strong real one is not" {
    var c = colorOf(calibration(.d65, om1_d65), null);
    for ([_][3]f64{ .{ 1e-30, 1, 1 }, .{ 1, 1, 1e-30 }, .{ 1e30, 1, 1 }, .{ 1, 1, 1e-4 }, .{ 1e-4, 1, 1 } }) |n| {
        c.as_shot_neutral = n;
        try testing.expectError(error.Singular, input_color.derive(c, .rec2020, .cat16));
    }
    // Tungsten light on a daylight-balanced sensor: a blue multiplier of about 6.
    c.as_shot_neutral = .{ 0.9, 1, 0.16 };
    const i = try input_color.derive(c, .rec2020, .cat16);
    try testing.expect(i.multipliers.rgb[2] > 5 and i.multipliers.rgb[2] < 7);
}

test "the neutral of the OM-1 calibration of the database" {
    const entry = raw.CameraDb.find("OM Digital Solutions", "OM-1").?;
    var c: SensorImage.Color = .{ .source = .database };
    for (entry.calibrations, 0..) |cal, k| c.calibrations[k] = .{ .illuminant = cal.illuminant, .color_matrix = cal.color_matrix };
    c.as_shot_neutral = .{ 0.52, 1, 0.71 };
    const i = try input_color.derive(c, .rec2020, .cat16);
    try testing.expect(i.matrix.isFinite());
    for (develop(i, .{ 0.52, 1, 0.71 })) |v| try testing.expectApproxEqAbs(@as(f64, 1), v, 2e-6);
    // The same multipliers the white balance kernel derives from the neutral alone.
    const m = Multipliers.asShot(c).?;
    try testing.expectEqual(m.rgb, i.multipliers.rgb);
}

test "the matrix on pixels, with exposure" {
    const shot = Shot.init(mat(om1_d65), color.illuminant.d65);
    var c = colorOf(calibration(.d65, om1_d65), null);
    c.as_shot_neutral = shot.neutral;
    const i = try input_color.derive(c, .rec2020, .cat16);
    var image = try core.Image.init(testing.allocator, 70, 33);
    defer image.deinit(testing.allocator);
    const balanced: [3]f64 = .{ 0.3, 0.5, 0.2 };
    image.view().fill(.{ @floatCast(balanced[0]), @floatCast(balanced[1]), @floatCast(balanced[2]), 0.25 });
    try input_color.apply(testing.io, image, i.matrix.kernel());
    const want = i.matrix.apply(balanced);
    for (0..image.height) |y| for (image.row(@intCast(y))) |p| {
        const v: [4]f32 = p;
        for (0..3) |k| try testing.expectApproxEqAbs(@as(f32, @floatCast(want[k])), v[k], 1e-6);
        try testing.expectEqual(@as(f32, 0.25), v[3]);
    };
    // Two stops brighter: four times the light.
    const bright = i.withExposure(2);
    try testing.expectApproxEqAbs(i.matrix.rows[1][1] * 4, bright.rows[1][1], 1e-12);
}

test "the temperature of an illuminant" {
    try testing.expectEqual(@as(?f64, 6504), input_color.illuminantKelvin(.d65));
    try testing.expectEqual(@as(?f64, 2856), input_color.illuminantKelvin(.standard_a));
    try testing.expectEqual(@as(?f64, null), input_color.illuminantKelvin(.unknown));
    try testing.expectEqual(@as(?f64, null), input_color.illuminantKelvin(.other));
    try testing.expectEqual(@as(?f64, null), input_color.illuminantKelvin(@fromBackingInt(@intCast(200))));
}
