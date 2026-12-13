//! Film grain: a noise fixed to the photo, not to the view, so a part zoomed in shows the same
//! grain as the whole. Two octaves of value noise (a random value at each corner of a lattice,
//! eased between) on the upright picture's pixels at full size; a view made smaller shows the
//! grain as it averages out there (weaker), as the photo exported at that size would. More in
//! the midtones than in black and white, as film. Continuous everywhere, so the device and the
//! CPU agree to rounding.

const std = @import("std");

/// The grain's strength at 100 %: the noise's standard deviation, in sRGB-encoded values.
pub const max_strength: f32 = 0.1;
/// The smallest and largest grain, in pixels of the photo at full size.
pub const min_size: f32 = 0.5;
pub const max_size: f32 = 4;

/// One lattice value, uniform in [−1, 1], for cell (`x`, `y`) of octave `seed`.
pub inline fn value(x: u32, y: u32, seed: u32) f32 {
    var h = x *% 0x8da6b343 ^ y *% 0xd8163841 ^ seed *% 0xcb1ab31f;
    h ^= h >> 15;
    h *%= 0x2c1b3c6d;
    h ^= h >> 12;
    h *%= 0x297a2d39;
    h ^= h >> 15;
    return @as(f32, @floatFromInt(h >> 8)) * (2.0 / 16777216.0) - 1;
}

/// The lattice cell holding `v` (its floor, wrapped to 32 bits).
inline fn cell(v: f32) u32 {
    const f: i32 = @intFromFloat(@floor(std.math.clamp(v, -1e9, 1e9)));
    return @bitCast(f);
}

/// Value noise at (`x`, `y`) in lattice units, octave `seed`: bilinear with a smooth ease.
pub inline fn noise(x: f32, y: f32, seed: u32) f32 {
    const cx = cell(x);
    const cy = cell(y);
    const fx = x - @floor(x);
    const fy = y - @floor(y);
    const sx = fx * fx * (3 - 2 * fx);
    const sy = fy * fy * (3 - 2 * fy);
    const a = value(cx, cy, seed);
    const b = value(cx +% 1, cy, seed);
    const c = value(cx, cy +% 1, seed);
    const d = value(cx +% 1, cy +% 1, seed);
    const top = a + (b - a) * sx;
    const bottom = c + (d - c) * sx;
    return top + (bottom - top) * sy;
}

/// Value noise's standard deviation (measured over many cells): dividing by it gives a noise of
/// deviation one.
pub const noise_deviation: f32 = 0.43;

/// How a view's pixels take the grain: where each lies on the photo, and each octave's
/// strength there.
pub const Placed = struct {
    /// A pixel's position on the photo at full size, in lattice units of the first octave, as
    /// affine functions of its column and row.
    a: [6]f32 = .{ 0, 0, 0, 0, 0, 0 },
    /// The two octaves' strengths: the second has cells half the size.
    fine: f32 = 0,
    coarse: f32 = 0,

    /// The grain of `strength` (0 to 1) and `size` (photo pixels) for a view whose pixels lie at
    /// `m` (an index's centre on the photo at full size, `mask.Place.m`) and that has `scale`
    /// of its pixels per pixel of the photo.
    pub fn of(strength: f32, size: f32, m: [6]f64, scale: f32) Placed {
        const s = std.math.clamp(size, min_size, max_size);
        const k: f64 = 1 / @as(f64, s);
        // Lattice cells smaller than a view's pixel average out there: weaker by their sides.
        const reach = std.math.clamp(s * scale, 0, 1);
        const half_reach = std.math.clamp(s * scale / 2, 0, 1);
        const amp = std.math.clamp(strength, 0, 1) * max_strength / noise_deviation / @sqrt(1.25);
        return .{
            .a = .{ @floatCast(m[0] * k), @floatCast(m[1] * k), @floatCast(m[2] * k), @floatCast(m[3] * k), @floatCast(m[4] * k), @floatCast(m[5] * k) },
            .coarse = amp * reach,
            .fine = amp * 0.5 * half_reach,
        };
    }

    pub fn neutral(p: Placed) bool {
        return p.coarse == 0 and p.fine == 0;
    }
};

/// How strongly a value `v` (sRGB-encoded, 0 to 1) shows grain: most in the midtones, a little
/// in black and white.
pub inline fn tonal(v: f32) f32 {
    const t = std.math.clamp(v, 0, 1);
    return 0.2 + 3.2 * t * (1 - t);
}

/// The grain at column `fx`, row `fy` of a view, by `a` (the lattice affine) and the octaves'
/// strengths: before `tonal`.
pub inline fn at(fx: f32, fy: f32, a0: f32, a1: f32, a2: f32, a3: f32, a4: f32, a5: f32, coarse: f32, fine: f32) f32 {
    const x = @mulAdd(f32, a0, fx, @mulAdd(f32, a1, fy, a2));
    const y = @mulAdd(f32, a3, fx, @mulAdd(f32, a4, fy, a5));
    var g: f32 = 0;
    if (coarse != 0) g += coarse * noise(x, y, 1);
    if (fine != 0) g += fine * noise(2 * x, 2 * y, 2);
    return g;
}

test "values are spread over [-1, 1] and differ from cell to cell" {
    var sum: f64 = 0;
    var sq: f64 = 0;
    var lo: f32 = 1;
    var hi: f32 = -1;
    for (0..200) |y| for (0..200) |x| {
        const v = value(@intCast(x), @intCast(y), 1);
        sum += v;
        sq += v * v;
        lo = @min(lo, v);
        hi = @max(hi, v);
    };
    const n: f64 = 200 * 200;
    try std.testing.expect(@abs(sum / n) < 0.02);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0 / 3.0), sq / n, 0.01);
    try std.testing.expect(lo < -0.99 and hi > 0.99);
    try std.testing.expect(value(3, 4, 1) != value(4, 3, 1) and value(3, 4, 1) != value(3, 4, 2));
}

test "the noise is continuous across cells, the lattice's own at corners, its deviation as stated" {
    try std.testing.expectEqual(value(5, 7, 1), noise(5, 7, 1));
    try std.testing.expectApproxEqAbs(noise(5.9999, 7.5, 1), noise(6.0, 7.5, 1), 1e-3);
    try std.testing.expectEqual(value(@bitCast(@as(i32, -3)), @bitCast(@as(i32, -1)), 1), noise(-3, -1, 1));
    var sq: f64 = 0;
    const n = 400;
    for (0..n) |y| for (0..n) |x| {
        const v = noise(@as(f32, @floatFromInt(x)) * 0.37 + 0.1, @as(f32, @floatFromInt(y)) * 0.41 + 0.2, 1);
        sq += v * v;
    };
    try std.testing.expectApproxEqAbs(@as(f64, noise_deviation), @sqrt(sq / (n * n)), 0.02);
}

test "placed: weaker on a view made smaller, none without strength" {
    const m: [6]f64 = .{ 1, 0, 0.5, 0, 1, 0.5 };
    const full = Placed.of(0.5, 2, m, 1);
    const small = Placed.of(0.5, 2, m, 0.25);
    try std.testing.expect(full.coarse > 0 and full.fine > 0);
    try std.testing.expectApproxEqAbs(full.coarse * 0.5, small.coarse, 1e-6);
    try std.testing.expectApproxEqAbs(full.fine * 0.25, small.fine, 1e-6);
    try std.testing.expect(Placed.of(0, 2, m, 1).neutral());
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), full.a[0], 1e-6);
}
