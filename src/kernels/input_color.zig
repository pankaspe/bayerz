//! Input colour: from the white-balanced camera's RGB to linear RGB of the working space.
//!
//! The camera is described the way DNG does: per calibration illuminant, a matrix from XYZ to
//! the camera's RGB (and, when the file has them, a forward matrix and a unit's calibration),
//! plus the camera's analog balance and the neutral of the shot. With two illuminants the
//! matrices are blended by the inverse of the colour temperature of the shot's white, which
//! is itself found from the neutral by iterating (the matrix depends on the white, the white
//! on the matrix). The white balance multipliers follow from the neutral, so a file that
//! gives only a white point gets them here, from its matrices.
//!
//! The matrix is scaled so that a white-balanced neutral of 1 comes out as 1 in all three
//! channels: a grey the sensor records at level v comes out as v, whatever the matrix's own
//! scale. Nothing is clipped; colours outside the working gamut are negative.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const Mat3 = core.Mat3;
const color = core.color;
const SensorImage = raw.SensorImage;
const Multipliers = @import("white_balance.zig").Multipliers;

pub const Error = error{
    /// The file and the camera database give no colour matrix.
    NoCalibration,
    /// Neither a neutral nor a white point for the shot.
    NoWhitePoint,
    /// A matrix that cannot be inverted, or a white that is not a colour.
    Singular,
};

pub const Input = struct {
    /// The white balance of the shot.
    multipliers: Multipliers,
    /// White-balanced camera RGB to linear working RGB.
    matrix: Mat3,
    /// The white the picture is balanced for (the shot's, unless asked otherwise).
    white: color.Xy,
    /// Whether the files's forward matrices were used (else the colour matrices).
    forward: bool,

    pub fn kernel(i: Input) Mat3.Kernel {
        return i.matrix.kernel();
    }

    /// The matrix with an exposure change of `ev` stops folded in.
    pub fn withExposure(i: Input, ev: f64) Mat3 {
        return i.matrix.scale(std.math.exp2(ev));
    }
};

/// The colour temperature in kelvin that a calibration illuminant stands for; null when it
/// names none (unknown, other). Nominal values: the CIE's for the standard illuminants, the
/// usual ones for the EXIF light sources.
pub fn illuminantKelvin(i: SensorImage.Illuminant) ?f64 {
    return switch (i) {
        .daylight, .flash, .fine_weather => 5500,
        .fluorescent => 4200,
        .tungsten => 2850,
        .cloudy_weather => 6500,
        .shade => 7500,
        .daylight_fluorescent => 6430,
        .day_white_fluorescent => 5000,
        .cool_white_fluorescent => 4200,
        .white_fluorescent => 3450,
        .warm_white_fluorescent => 3000,
        .standard_a => 2856,
        .standard_b => 4874,
        .standard_c => 6774,
        .d55 => 5503,
        .d65 => 6504,
        .d75 => 7504,
        .d50 => 5003,
        .iso_studio_tungsten => 3200,
        .unknown, .other, _ => null,
    };
}

/// One calibration, as matrices.
const Calibration = struct {
    kelvin: ?f64,
    xyz_to_camera: Mat3,
    camera_calibration: Mat3,
    forward: ?Mat3,
};

fn matrixOf(m: SensorImage.Matrix) Mat3 {
    return .{ .rows = .{ .{ m[0], m[1], m[2] }, .{ m[3], m[4], m[5] }, .{ m[6], m[7], m[8] } } };
}

fn blend(a: Mat3, b: Mat3, weight_a: f64) Mat3 {
    var r: Mat3 = undefined;
    for (0..3) |i| for (0..3) |j| {
        r.rows[i][j] = weight_a * a.rows[i][j] + (1 - weight_a) * b.rows[i][j];
    };
    return r;
}

/// What the calibrations say at one colour temperature.
const Blended = struct {
    /// Analog balance, unit calibration and colour matrix: XYZ to the camera's RGB.
    xyz_to_camera: Mat3,
    /// Unit calibration alone, with the analog balance in front.
    balance: Mat3,
    forward: ?Mat3,
};

const Model = struct {
    items: [2]Calibration,
    count: usize,
    analog_balance: Mat3,

    /// The share of the first calibration at temperature `t`: the matrices blend by inverse
    /// temperature between the two illuminants, and each is used alone beyond its own.
    fn weight(m: Model, t: f64) f64 {
        if (m.count == 1) return 1;
        const k0 = m.items[0].kelvin orelse return 1;
        const k1 = m.items[1].kelvin orelse return 1;
        if (k0 == k1) return 1;
        const low = @min(k0, k1);
        const high = @max(k0, k1);
        const toward_low = if (t <= low) 1 else if (t >= high) 0 else (1 / t - 1 / high) / (1 / low - 1 / high);
        return if (k0 <= k1) toward_low else 1 - toward_low;
    }

    fn at(m: Model, t: f64) Blended {
        const w = m.weight(t);
        const a = m.items[0];
        if (m.count == 1) return .{
            .xyz_to_camera = m.analog_balance.mul(a.camera_calibration).mul(a.xyz_to_camera),
            .balance = m.analog_balance.mul(a.camera_calibration),
            .forward = a.forward,
        };
        const b = m.items[1];
        const cc = blend(a.camera_calibration, b.camera_calibration, w);
        const forward: ?Mat3 = if (a.forward != null and b.forward != null) blend(a.forward.?, b.forward.?, w) else null;
        return .{
            .xyz_to_camera = m.analog_balance.mul(cc).mul(blend(a.xyz_to_camera, b.xyz_to_camera, w)),
            .balance = m.analog_balance.mul(cc),
            .forward = forward,
        };
    }
};

fn modelOf(c: SensorImage.Color) Error!Model {
    var m: Model = .{ .items = undefined, .count = 0, .analog_balance = Mat3.diagonal(c.analog_balance) };
    for (c.calibrations) |maybe| if (maybe) |cal| {
        m.items[m.count] = .{
            .kelvin = illuminantKelvin(cal.illuminant),
            .xyz_to_camera = matrixOf(cal.color_matrix),
            .camera_calibration = if (cal.camera_calibration) |cc| matrixOf(cc) else .identity,
            .forward = if (cal.forward_matrix) |f| matrixOf(f) else null,
        };
        m.count += 1;
    };
    if (m.count == 0) return error.NoCalibration;
    return m;
}

/// How far the white's estimate may move between two rounds of the iteration and stop.
const converged = 1e-9;
/// The most a white balance multiplier may be, or the least its reciprocal.
const max_gain = 1024.0;
const max_rounds = 40;

/// The light a picture is balanced for, instead of the shot's.
pub const Light = union(enum) {
    /// The camera values of a neutral grey under it, as `Color.as_shot_neutral`.
    neutral: [3]f64,
    /// Its white.
    white: color.Xy,
};

/// How a picture is balanced: for which light, and how fully its colours are adapted.
pub const Scene = struct {
    /// Null: the light of the shot.
    light: ?Light = null,
    /// The share of the adaptation to the working white, 0 to 1: at 0 the light's colour
    /// stays in the picture.
    degree: f64 = 1,
};

/// The input colour of a shot, for the working space `working` (adapting the shot's white to
/// its own with `cat`).
pub fn derive(c: SensorImage.Color, working: color.Primaries, cat: color.Cat) Error!Input {
    return deriveFor(c, working, cat, .{});
}

/// The white a camera neutral stands for, and the neutral checked: the matrix depends on the
/// white, the white on the matrix, so it is found by iterating.
fn whiteOfNeutral(model: Model, neutral: [3]f64) Error!color.Xy {
    var white = color.illuminant.d50;
    var round: usize = 0;
    while (round < max_rounds) : (round += 1) {
        const inverse = model.at(color.correlatedTemperature(white)).xyz_to_camera.inverse() orelse return error.Singular;
        const next = color.xyOf(inverse.apply(neutral)) orelse return error.Singular;
        const moved = @max(@abs(next.x - white.x), @abs(next.y - white.y));
        white = next;
        if (moved < converged) break;
    }
    return white;
}

const Lit = struct { neutral: [3]f64, white: color.Xy };

fn lit(model: Model, light: Light) Error!Lit {
    var out: Lit = switch (light) {
        .neutral => |n| .{ .neutral = n, .white = try whiteOfNeutral(model, n) },
        .white => |w| .{ .white = w, .neutral = model.at(color.correlatedTemperature(w)).xyz_to_camera.apply(color.xyzOf(w, 1)) },
    };
    if (!(out.white.x > 0 and out.white.y > 0 and out.white.x + out.white.y < 1)) return error.Singular;
    for (out.neutral) |v| if (!(v > 0 and std.math.isFinite(v))) return error.Singular;
    for (out.neutral) |v| if (!(out.neutral[1] / v >= 1.0 / max_gain and out.neutral[1] / v <= max_gain)) return error.Singular;
    // Green 1, as files give neutrals.
    const g = out.neutral[1];
    for (&out.neutral) |*v| v.* /= g;
    return out;
}

/// The white of `light` for the camera `c` describes.
pub fn whiteOf(c: SensorImage.Color, light: Light) Error!color.Xy {
    return (try lit(try modelOf(c), light)).white;
}

/// The camera values of a neutral grey under `light` (green 1).
pub fn neutralOf(c: SensorImage.Color, light: Light) Error![3]f64 {
    return (try lit(try modelOf(c), light)).neutral;
}

/// `derive` with the picture balanced as `scene` says. The mosaic keeps the shot's balance
/// (`multipliers`): the matrix takes it out again, so a light is never corrected twice.
pub fn deriveFor(c: SensorImage.Color, working: color.Primaries, cat: color.Cat, scene: Scene) Error!Input {
    const model = try modelOf(c);

    // The neutral (the camera's values of the shot's grey) and the white it stands for.
    var neutral: [3]f64 = undefined;
    var white: color.Xy = undefined;
    if (c.as_shot_neutral) |n| {
        neutral = n;
        white = try whiteOfNeutral(model, n);
    } else if (c.as_shot_white_xy) |xy| {
        white = .{ .x = xy[0], .y = xy[1] };
        neutral = model.at(color.correlatedTemperature(white)).xyz_to_camera.apply(color.xyzOf(white, 1));
    } else return error.NoWhitePoint;
    if (!(white.x > 0 and white.y > 0 and white.x + white.y < 1)) return error.Singular;
    for (neutral) |v| if (!(v > 0 and std.math.isFinite(v))) return error.Singular;

    // White balance: green over each, so a neutral comes out equal in all three.
    var gain: [3]f64 = undefined;
    for (&gain, neutral) |*g, v| {
        g.* = neutral[1] / v;
        // Cameras need 1 to about 10; far beyond that is a corrupt neutral, not a light.
        if (!(g.* >= 1.0 / max_gain and g.* <= max_gain)) return error.Singular;
    }
    const unbalance = Mat3.diagonal(.{ 1 / gain[0], 1 / gain[1], 1 / gain[2] });

    // The light the picture is balanced for, and its grey as the balanced mosaic holds it.
    var balanced_grey: [3]f64 = .{ 1, 1, 1 };
    if (scene.light) |light| {
        const l = try lit(model, light);
        neutral = l.neutral;
        white = l.white;
        for (&balanced_grey, gain, neutral) |*o, g, v| o.* = g * v;
    }
    if (!(scene.degree >= 0 and scene.degree <= 1)) return error.Singular;

    const at_white = model.at(color.correlatedTemperature(white));
    const into_working = working.xyzToRgb() orelse return error.Singular;
    const working_white = color.xyzOf(working.white, 1);
    const scene_white = color.xyzOf(white, 1);
    var total: Mat3 = undefined;
    if (at_white.forward) |forward| {
        // Forward matrices take the balanced camera to XYZ under D50.
        const balance_inverse = at_white.balance.inverse() orelse return error.Singular;
        const reference = balance_inverse.apply(neutral);
        for (reference) |v| if (!(v > 0 and std.math.isFinite(v))) return error.Singular;
        const diagonal = Mat3.diagonal(.{ 1 / reference[0], 1 / reference[1], 1 / reference[2] });
        const to_d50 = forward.mul(diagonal).mul(balance_inverse);
        const d50 = color.xyzOf(color.illuminant.d50, 1);
        // In part: back to the light's colours, then as far towards the working white as asked.
        const adapt = if (scene.degree == 1)
            cat.adaptation(d50, working_white, 1) orelse return error.Singular
        else
            (cat.adaptation(scene_white, working_white, scene.degree) orelse return error.Singular)
                .mul(cat.adaptation(d50, scene_white, 1) orelse return error.Singular);
        total = into_working.mul(adapt).mul(to_d50).mul(unbalance);
    } else {
        const inverse = at_white.xyz_to_camera.inverse() orelse return error.Singular;
        const adapt = cat.adaptation(scene_white, working_white, scene.degree) orelse return error.Singular;
        total = into_working.mul(adapt).mul(inverse).mul(unbalance);
    }

    // The light's grey, balanced as the mosaic is, comes out with a green of 1: a grey the
    // sensor records at level v (as the shot was balanced) comes out as v.
    const out = total.apply(balanced_grey);
    if (!(out[1] > 0 and std.math.isFinite(out[1]))) return error.Singular;
    total = total.scale(1 / out[1]);
    if (!total.isFinite()) return error.Singular;

    return .{
        .multipliers = .{ .rgb = .{ @floatCast(gain[0]), @floatCast(gain[1]), @floatCast(gain[2]) } },
        .matrix = total,
        .white = white,
        .forward = at_white.forward != null,
    };
}

/// What the GPU entry point receives as push constants.
pub const Push = extern struct {
    /// The matrix as `Mat3.Kernel` holds it: three columns of four.
    cols: [3][4]f32,
    /// Pixels in the buffer.
    count: u32,

    pub fn init(k: Mat3.Kernel, count: u32) Push {
        return .{ .cols = .{ k.cols[0], k.cols[1], k.cols[2] }, .count = count };
    }
};

/// Applies `k` to every pixel of `image`, in place (alpha untouched).
pub fn apply(io: std.Io, image: core.Image, k: Mat3.Kernel) error{Canceled}!void {
    const ctx: Context = .{ .image = image, .kernel = k };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), image.height, 16);
    try core.parallel.forRange(io, image.height, grain, &ctx, band);
}

const Context = struct {
    image: core.Image,
    kernel: Mat3.Kernel,
};

fn band(c: *const Context, begin: usize, end: usize) void {
    for (begin..end) |y| {
        for (c.image.row(@intCast(y))) |*p| p.* = c.kernel.apply(p.*);
    }
}

test {
    _ = @import("tests/input_color_test.zig");
}
