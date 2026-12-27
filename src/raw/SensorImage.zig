//! A decoded RAW file: the sensor's samples as recorded, row-major, the whole raw area (masked
//! borders included), and what developing them needs: levels, areas, colour filter pattern
//! and colour calibration.

const std = @import("std");
const core = @import("bz_core");
const Rect = core.Rect;
const Diagnostic = core.Diagnostic;
const CameraDb = @import("CameraDb.zig");
const SensorImage = @This();

width: u32,
height: u32,
/// Values per photosite: 1 behind a colour filter array, 3 or 4 for linear raw.
channels: u8 = 1,
/// `width * height * channels` values, owned (free with `deinit`).
pixels: []u16,
/// The colour filter pattern, repeating from the top-left corner of the whole raw area (not of
/// the active area: unlike black levels); null for linear raw.
cfa: ?Cfa = null,
black: Black = .{},
/// Per channel (one value per CFA colour behind a CFA: index 0); the level of a full site.
white: [4]f32 = @splat(65535),
/// The photosites that saw light.
active_area: Rect = .{},
/// The image the camera meant, within the active area.
crop: Rect = .{},
color: Color = .{},
/// How the camera was held: the turn that makes the picture stand upright.
orientation: core.Orientation = .normal,
/// What the camera recorded of its lens's geometry and light falloff.
lens: Lens = .{},
/// The light falloff the file maps point by point, per colour (a DNG's gain maps).
shading: Shading = .{},

/// Frees the samples and the tables.
pub fn deinit(s: *SensorImage, gpa: std.mem.Allocator) void {
    gpa.free(s.pixels);
    s.deinitTables(gpa);
    s.* = undefined;
}

/// Frees the tables only (black levels, shading), for an image whose samples belong elsewhere.
pub fn deinitTables(s: *SensorImage, gpa: std.mem.Allocator) void {
    s.black.deinit(gpa);
    gpa.free(s.shading.gains);
    s.shading = .{};
}

/// A monochrome sensor's picture: one value per pixel, no colour filters.
pub fn isGrey(s: SensorImage) bool {
    return s.cfa == null and s.channels == 1;
}

/// The values of row `y`.
pub fn row(s: SensorImage, y: u32) []u16 {
    const n = @as(usize, s.width) * s.channels;
    return s.pixels[y * n ..][0..n];
}

/// FNV-1a 64 of the samples, each as two little-endian bytes: a fingerprint to compare a
/// decode with a reference decoder's.
pub fn fingerprint(s: SensorImage) u64 {
    var h: u64 = 0xcbf29ce484222325;
    for (s.pixels) |v| {
        h = (h ^ (v & 0xff)) *% 0x100000001b3;
        h = (h ^ (v >> 8)) *% 0x100000001b3;
    }
    return h;
}

/// Checks every promise this type makes: sizes within limits, `pixels` and the black tables
/// as long as their layout says, areas within the sensor, levels and colour values finite and
/// in range. `raw.load` returns only images that pass; an image from anywhere else (another
/// process) must pass before it is used.
pub fn validate(s: SensorImage, diag: ?*Diagnostic) error{InvalidData}!void {
    const limits = core.limits;
    if (s.width == 0 or s.height == 0 or s.width > limits.max_dimension or s.height > limits.max_dimension or
        @as(u64, s.width) * s.height > limits.max_pixels) return invalid(diag, "image size out of limits", @as(u64, s.width) * s.height);
    if (s.channels == 0 or s.channels > 4) return invalid(diag, "image channels not 1 to 4", s.channels);
    const samples = @as(u64, s.width) * s.height * s.channels;
    if (samples > limits.max_samples) return invalid(diag, "image samples out of limits", samples);
    if (s.pixels.len != samples) return invalid(diag, "image samples not width by height by channels", s.pixels.len);

    if (s.cfa) |c| {
        if (s.channels != 1) return invalid(diag, "colour filter pattern on linear raw", s.channels);
        const sites = @as(u32, c.width) * c.height;
        if (c.width == 0 or c.height == 0 or sites > Cfa.max_sites) return invalid(diag, "colour filter pattern size", sites);
        for (c.colors[0..sites]) |color| if (color > Cfa.max_color) return invalid(diag, "colour filter colour", color);
    }

    const sensor: Rect = .sized(s.width, s.height);
    if (s.active_area.isEmpty() or !sensor.contains(s.active_area)) return invalid(diag, "active area outside the sensor", null);
    if (s.crop.isEmpty() or !s.active_area.contains(s.crop)) return invalid(diag, "crop outside the active area", null);

    const b = s.black;
    if (b.rows == 0 or b.columns == 0) return invalid(diag, "black level pattern size", null);
    if (b.levels.len != 0 and b.levels.len != @as(usize, b.rows) * b.columns * s.channels) return invalid(diag, "black levels not rows by columns by channels", b.levels.len);
    if (b.delta_h.len != 0 and b.delta_h.len != s.active_area.width) return invalid(diag, "black level column deltas not one per column", b.delta_h.len);
    if (b.delta_v.len != 0 and b.delta_v.len != s.active_area.height) return invalid(diag, "black level row deltas not one per row", b.delta_v.len);
    if (!within(b.levels, 0, max_level)) return invalid(diag, "black level out of range", null);
    if (!within(b.delta_h, -max_level, max_level) or !within(b.delta_v, -max_level, max_level)) return invalid(diag, "black level delta out of range", null);
    for (s.white) |w| if (!(w > 0 and w <= max_level)) return invalid(diag, "white level out of range", null);

    const c = s.color;
    if ((c.calibrations[0] == null) != (c.source == .none)) return invalid(diag, "colour calibration source", null);
    if (c.calibrations[0] == null and c.calibrations[1] != null) return invalid(diag, "second colour calibration without a first", null);
    for (c.calibrations) |maybe| if (maybe) |cal| {
        const ok = CameraDb.plausible(cal.color_matrix) and
            (if (cal.forward_matrix) |m| CameraDb.plausible(m) else true) and
            (if (cal.camera_calibration) |m| CameraDb.plausible(m) else true);
        if (!ok) return invalid(diag, "colour matrix implausible", null);
    };
    for (c.analog_balance) |v| if (!positive(v)) return invalid(diag, "analog balance not positive", null);
    if (c.as_shot_neutral) |n| for (n) |v| if (!positive(v)) return invalid(diag, "as-shot neutral not positive", null);
    for (c.white_presets) |maybe| if (maybe) |n| for (n) |v| if (!positive(v)) return invalid(diag, "white preset not positive", null);
    if (c.as_shot_white_xy) |xy| for (xy) |v| if (!(v > 0 and v < 1)) return invalid(diag, "as-shot white out of range", null);
    if (!(@abs(c.baseline_exposure) <= Color.max_baseline_exposure)) return invalid(diag, "baseline exposure out of range", null);
    if (!s.lens.valid()) return invalid(diag, "lens correction out of range", null);
    if (!s.shading.valid()) return invalid(diag, "shading map out of range", null);
}

/// A gain per colour on a grid over the crop, to multiply the developed picture by: node
/// (i, j) at (i / (columns − 1), j / (rows − 1)) of the crop's width and height, read
/// bilinearly between nodes. Empty: none.
pub const Shading = struct {
    columns: u8 = 0,
    rows: u8 = 0,
    /// 1 (every colour alike) or 3 (red, green, blue of the camera).
    planes: u8 = 0,
    /// `rows * columns * planes`, row by row, the planes of a node together. Owned.
    gains: []f32 = &.{},

    /// Most nodes along a side.
    pub const max_side = 64;
    pub const min_gain = Lens.min_gain;
    pub const max_gain = 16;

    pub fn any(s: Shading) bool {
        return s.gains.len != 0;
    }

    /// The gain of `plane` at (`u`, `v`), fractions of the crop (clamped to it).
    pub fn at(s: Shading, u: f32, v: f32, plane: u8) f32 {
        if (!s.any()) return 1;
        const p = @min(plane, s.planes - 1);
        const fx = std.math.clamp(u, 0, 1) * @as(f32, @floatFromInt(s.columns - 1));
        const fy = std.math.clamp(v, 0, 1) * @as(f32, @floatFromInt(s.rows - 1));
        const x0: usize = @min(@as(usize, @intFromFloat(fx)), s.columns - 2);
        const y0: usize = @min(@as(usize, @intFromFloat(fy)), s.rows - 2);
        const tx = fx - @as(f32, @floatFromInt(x0));
        const ty = fy - @as(f32, @floatFromInt(y0));
        const n: usize = s.planes;
        const c: usize = s.columns;
        const g = s.gains;
        const top = g[(y0 * c + x0) * n + p] * (1 - tx) + g[(y0 * c + x0 + 1) * n + p] * tx;
        const bottom = g[((y0 + 1) * c + x0) * n + p] * (1 - tx) + g[((y0 + 1) * c + x0 + 1) * n + p] * tx;
        return top * (1 - ty) + bottom * ty;
    }

    /// Sizes consistent, gains finite and within range (or none at all).
    pub fn valid(s: Shading) bool {
        if (s.gains.len == 0) return s.columns == 0 and s.rows == 0 and s.planes == 0;
        if (s.columns < 2 or s.rows < 2 or s.columns > max_side or s.rows > max_side) return false;
        if (s.planes != 1 and s.planes != 3) return false;
        if (s.gains.len != @as(usize, s.columns) * s.rows * s.planes) return false;
        return within(s.gains, min_gain, max_gain);
    }
};

/// The lens's distortion and light falloff as the camera recorded them, measured from the
/// optical centre in distances to the crop's farthest corner (`r`; half-diagonals of the crop
/// when the centre is the crop's).
pub const Lens = struct {
    /// k1, k2, k3, s: a point of the corrected picture at radius r lies at radius
    /// s·r·(1 + k1·(s·r)² + k2·(s·r)⁴ + k3·(s·r)⁶) in the recorded one. Null: none recorded.
    distortion: ?[4]f32 = null,
    /// The gain that undoes the falloff at radius i / (knots − 1), from the centre (1) out.
    /// Null: none recorded, or the camera already undid it.
    vignetting: ?[knots]f32 = null,
    /// The optical centre, from the crop's centre, in fractions of the crop's width and height.
    centre: [2]f32 = .{ 0, 0 },

    pub const knots = 16;
    /// Farthest the optical centre may be from the crop's centre.
    pub const max_centre = 0.25;
    /// Largest distortion coefficient, and the range of the scale.
    pub const max_coefficient = 1;
    pub const min_scale = 0.5;
    pub const max_scale = 2;
    /// Range of a vignetting gain; steps of 1 / `gain_unit` (whole numbers on the wire).
    pub const min_gain = 0.25;
    pub const max_gain: f32 = 65535.0 / @as(f32, gain_unit);
    pub const gain_unit = 8192;

    /// Whether the values are within the ranges above (finite).
    pub fn valid(l: Lens) bool {
        if (l.distortion) |d| {
            for (d[0..3]) |k| if (!(@abs(k) <= max_coefficient)) return false;
            if (!(d[3] >= min_scale and d[3] <= max_scale)) return false;
        }
        if (l.vignetting) |v| for (v) |g| if (!(g >= min_gain and g <= max_gain)) return false;
        for (l.centre) |c| if (!(@abs(c) <= max_centre)) return false;
        return true;
    }

    /// Whether anything was recorded.
    pub fn any(l: Lens) bool {
        return l.distortion != null or l.vignetting != null;
    }
};

/// Highest sample value, white level and black level.
pub const max_level: f32 = 65535;

fn within(values: []const f32, min: f32, max: f32) bool {
    for (values) |v| if (!(v >= min and v <= max)) return false;
    return true;
}

fn positive(v: f64) bool {
    return std.math.isFinite(v) and v > 0;
}

fn invalid(diag: ?*Diagnostic, reason: []const u8, value: ?u64) error{InvalidData} {
    Diagnostic.set(diag, .{ .reason = reason, .value = value });
    return error.InvalidData;
}

/// A repeating colour filter pattern: per site, row by row, 0 red, 1 green, 2 blue (3 cyan,
/// 4 magenta, 5 yellow, 6 white).
pub const Cfa = struct {
    width: u8,
    height: u8,
    colors: [64]u8,

    /// Most sites a pattern may have.
    pub const max_sites = 64;
    /// The highest colour code.
    pub const max_color = 6;

    /// The colour at (x, y).
    pub fn at(c: Cfa, x: u32, y: u32) u8 {
        return c.colors[(y % c.height) * c.width + x % c.width];
    }

    /// Whether the pattern is a 2×2 Bayer pattern: two greens on a diagonal, one red, one blue.
    pub fn isBayer(c: Cfa) bool {
        if (c.width != 2 or c.height != 2) return false;
        const p = c.colors;
        return (p[0] == 1 and p[3] == 1 and p[1] + p[2] == 2 and p[1] != 1) or
            (p[1] == 1 and p[2] == 1 and p[0] + p[3] == 2 and p[0] != 1);
    }

    /// The X-Trans pattern: every such sensor's is this one from some site.
    pub const xtrans: Cfa = c: {
        var c: Cfa = .{ .width = 6, .height = 6, .colors = @splat(0) };
        for ("GGRGGBGGBGGRBRGRBGGGBGGRGGRGGBRBGBRG", 0..) |l, k| c.colors[k] = switch (l) {
            'R' => 0,
            'G' => 1,
            else => 2,
        };
        break :c c;
    };

    /// Where this pattern's first site lies in `xtrans`; null when it is not X-Trans.
    pub fn xtransPhase(c: Cfa) ?[2]u32 {
        if (c.width != 6 or c.height != 6) return null;
        for (0..6) |y| for (0..6) |x| {
            if (std.mem.eql(u8, xtrans.shifted(@intCast(x), @intCast(y)).colors[0..36], c.colors[0..36])) return .{ @intCast(x), @intCast(y) };
        };
        return null;
    }

    /// The side of a square of sites that holds every colour wherever it is laid: 2 on Bayer, 3
    /// on X-Trans. Null on other patterns, which are not developed.
    pub fn cell(c: Cfa) ?u32 {
        return if (c.isBayer()) 2 else if (c.xtransPhase() != null) 3 else null;
    }

    /// The pattern as seen from (`dx`, `dy`): site (x, y) of the result is site (x + dx, y + dy)
    /// of this one. For an image cut out of the sensor at that offset.
    pub fn shifted(c: Cfa, dx: u32, dy: u32) Cfa {
        var r = c;
        for (0..c.height) |y| for (0..c.width) |x| {
            r.colors[y * c.width + x] = c.colors[((y + dy) % c.height) * c.width + (x + dx) % c.width];
        };
        return r;
    }

    /// The pattern named by four letters of R, G, B ("RGGB"), at comptime.
    pub fn bayer(comptime name: *const [4]u8) Cfa {
        var c: Cfa = .{ .width = 2, .height = 2, .colors = @splat(0) };
        inline for (name, 0..) |letter, k| c.colors[k] = switch (letter) {
            'R' => 0,
            'G' => 1,
            'B' => 2,
            else => @compileError("a Bayer pattern is made of R, G and B"),
        };
        return c;
    }
};

/// Black levels: a pattern of rows × columns × channels repeating from the active area's
/// top-left corner, plus optional deltas per column and per row of the active area.
pub const Black = struct {
    rows: u8 = 1,
    columns: u8 = 1,
    /// `rows * columns * channels` values; empty means 0. Owned.
    levels: []f32 = &.{},
    /// One per column of the active area, or empty. Owned.
    delta_h: []f32 = &.{},
    /// One per row of the active area, or empty. Owned.
    delta_v: []f32 = &.{},

    /// The level at (x, y) of the active area, channel `c` of `channels`.
    pub fn at(b: Black, x: u32, y: u32, c: u8, channels: u8) f32 {
        var v: f32 = 0;
        if (b.levels.len != 0) v = b.levels[((y % b.rows) * b.columns + x % b.columns) * channels + c];
        if (b.delta_h.len != 0) v += b.delta_h[x];
        if (b.delta_v.len != 0) v += b.delta_v[y];
        return v;
    }

    /// The highest level of the pattern, deltas left out.
    pub fn max(b: Black) f32 {
        var m: f32 = 0;
        for (b.levels) |l| m = @max(m, l);
        return m;
    }

    fn deinit(b: *Black, gpa: std.mem.Allocator) void {
        gpa.free(b.levels);
        gpa.free(b.delta_h);
        gpa.free(b.delta_v);
        b.* = .{};
    }
};

/// The lights a camera offers as white balance presets.
pub const WhitePreset = enum(u8) { daylight, cloudy, shade, tungsten, fluorescent, flash };
pub const white_preset_count = @typeInfo(WhitePreset).@"enum".field_names.len;

/// A 3×3 matrix, row by row.
pub const Matrix = [9]f64;

/// A light source, as EXIF and DNG code it.
pub const Illuminant = enum(u16) {
    unknown = 0,
    daylight = 1,
    fluorescent = 2,
    tungsten = 3,
    flash = 4,
    fine_weather = 9,
    cloudy_weather = 10,
    shade = 11,
    daylight_fluorescent = 12,
    day_white_fluorescent = 13,
    cool_white_fluorescent = 14,
    white_fluorescent = 15,
    warm_white_fluorescent = 16,
    standard_a = 17,
    standard_b = 18,
    standard_c = 19,
    d55 = 20,
    d65 = 21,
    d75 = 22,
    d50 = 23,
    iso_studio_tungsten = 24,
    other = 255,
    _,
};

/// How the camera's colours relate to XYZ under one illuminant (DNG's colour model).
pub const Calibration = struct {
    illuminant: Illuminant,
    /// XYZ → camera.
    color_matrix: Matrix,
    /// White-balanced camera → XYZ D50; null when there is none.
    forward_matrix: ?Matrix = null,
    /// This unit's deviation from the model's matrices; null for none (the identity).
    camera_calibration: ?Matrix = null,
};

/// The colour information of a shot.
pub const Color = struct {
    /// One or two calibrations; none when neither the file nor the camera database has one.
    calibrations: [2]?Calibration = .{ null, null },
    /// Where the calibrations come from.
    source: Source = .none,
    /// Per channel gain applied before the calibrations.
    analog_balance: [3]f64 = @splat(1),
    /// The camera values of a neutral grey as shot (the inverse of white balance multipliers).
    as_shot_neutral: ?[3]f64 = null,
    /// The white as shot, as CIE xy, when given instead of a neutral.
    as_shot_white_xy: ?[2]f64 = null,
    /// How many stops to brighten the image by default.
    baseline_exposure: f64 = 0,
    /// The camera's own white balance presets, when the file carries them: the red and blue
    /// camera values of a neutral grey under each light (green 1, as `as_shot_neutral`).
    /// Indexed by `WhitePreset`; kept small, the header of the sandbox's reply has little room.
    white_presets: [white_preset_count]?[2]f32 = @splat(null),

    pub const Source = enum { none, file, database };

    /// The neutral of preset `p`, as `as_shot_neutral`.
    pub fn whitePreset(c: Color, p: WhitePreset) ?[3]f64 {
        const rb = c.white_presets[@backingInt(p)] orelse return null;
        return .{ rb[0], 1, rb[1] };
    }

    /// Of a monochrome sensor: greys are grey, there is no light to balance for. As a camera
    /// whose colours are sRGB's.
    pub const grey: Color = .{
        .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{
            3.2404542,  -1.5371385, -0.4985314,
            -0.9692660, 1.8760108,  0.0415560,
            0.0556434,  -0.2040259, 1.0572252,
        } }, null },
        .source = .file,
        .as_shot_neutral = .{ 1, 1, 1 },
    };

    /// Largest default exposure change taken as real, in stops.
    pub const max_baseline_exposure = 16;
};

test "cfa" {
    const rggb: Cfa = .bayer("RGGB");
    try std.testing.expect(rggb.isBayer());
    try std.testing.expectEqual(@as(u8, 2), rggb.at(3, 5));
    try std.testing.expect(Cfa.bayer("GBRG").isBayer());
    try std.testing.expect(Cfa.bayer("BGGR").isBayer());
    try std.testing.expect(Cfa.bayer("GRBG").isBayer());
    try std.testing.expect(!Cfa.bayer("RGBG").isBayer());
    try std.testing.expect(!Cfa.bayer("GGRB").isBayer());
    try std.testing.expect(!Cfa.bayer("RRGB").isBayer());
}

test "x-trans: known from any of its sites, and every cell holds every colour" {
    for (0..6) |dy| for (0..6) |dx| {
        const c = Cfa.xtrans.shifted(@intCast(dx), @intCast(dy));
        const phase = c.xtransPhase().?;
        // The pattern repeats every (3, 3) sites with red and blue exchanged only.
        try std.testing.expectEqual(c, Cfa.xtrans.shifted(phase[0], phase[1]));
        try std.testing.expectEqual(3, c.cell().?);
        var seen: u8 = 0;
        for (0..3) |y| for (0..3) |x| {
            seen |= @as(u8, 1) << @intCast(c.at(@intCast(x), @intCast(y)));
        };
        try std.testing.expectEqual(7, seen);
    };
    var other = Cfa.xtrans;
    other.colors[0] = 0;
    try std.testing.expectEqual(null, other.cell());
    try std.testing.expectEqual(null, Cfa.bayer("RGGB").xtransPhase());
    try std.testing.expectEqual(2, Cfa.bayer("GBRG").cell().?);
    try std.testing.expectEqual(null, Cfa.bayer("RGBG").cell());
}

test "a cut-out sees the pattern from its corner" {
    const c: Cfa = .bayer("RGGB");
    for (0..4) |dy| for (0..4) |dx| {
        const s = c.shifted(@intCast(dx), @intCast(dy));
        for (0..6) |y| for (0..6) |x| try std.testing.expectEqual(c.at(@intCast(x + dx), @intCast(y + dy)), s.at(@intCast(x), @intCast(y)));
    };
    try std.testing.expect(c.shifted(1, 0).isBayer());
    try std.testing.expectEqual(c, c.shifted(2, 4));
    // Sizes that are not a power of two, and an offset near the top of the range.
    const w: Cfa = .{ .width = 3, .height = 1, .colors = .{ 0, 1, 2 } ++ @as([61]u8, @splat(0)) };
    try std.testing.expectEqual(@as(u8, 1), w.shifted(std.math.maxInt(u32), 0).at(1, 0)); // (1 + 2^32 - 1) % 3 = 1
}

test "black levels" {
    var levels = [_]f32{ 1, 2, 3, 4 };
    var dh = [_]f32{ 10, 20, 30 };
    var dv = [_]f32{ 100, 200 };
    const b: Black = .{ .rows = 2, .columns = 2, .levels = &levels, .delta_h = &dh, .delta_v = &dv };
    try std.testing.expectEqual(@as(f32, 1 + 10 + 100), b.at(0, 0, 0, 1));
    try std.testing.expectEqual(@as(f32, 3 + 30 + 200), b.at(2, 1, 0, 1));
    try std.testing.expectEqual(@as(f32, 4), b.max());
    try std.testing.expectEqual(@as(f32, 0), (Black{}).at(5, 5, 0, 1));
}

test {
    _ = @import("tests/sensor_image_test.zig");
}
