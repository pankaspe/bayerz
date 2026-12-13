//! Linear Rec.2020 display light encoded for an output space other than sRGB, through a table
//! built once from the space (`core.profile.Rgb`): its matrix from Rec.2020, then the inverse
//! of each channel's curve sampled at `samples` points. Values outside the space are clipped,
//! as sRGB's are. The table is read by AgX on the CPU and on the GPU alike.

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;
const profile = core.profile;

/// Samples of the inverse curves, spread evenly over the square root of the light (fine
/// steps near black, where the curves rise fastest).
pub const samples = 4096;
/// The table's first three entries are the matrix's rows (lane 3 unused); then one entry a
/// sample, each lane the curve of its channel.
pub const matrix_rows = 3;
pub const len = matrix_rows + samples;
pub const Table = [len]Pixel;

/// Largest difference between `encode` and `exact` in an encoded value, over the built-in
/// spaces: measured 3.0e-6 (ProPhoto; a 16-bit step is 1.5e-5).
pub const max_absolute_error: f64 = 4e-6;
/// Likewise for a curve given as a table (1024 samples of a 2.2 power), for light above
/// 2^-12 of white: measured 6.0e-5, the table's own kinks missed between samples.
pub const max_table_error: f64 = 8e-5;

pub const Error = error{InvalidProfile};

/// The table of `rgb` into `t`.
pub fn build(rgb: profile.Rgb, t: *Table) Error!void {
    const m = rgb.toDevice() orelse return error.InvalidProfile;
    for (0..matrix_rows) |r| t[r] = .{ @floatCast(m.rows[r][0]), @floatCast(m.rows[r][1]), @floatCast(m.rows[r][2]), 0 };
    for (0..samples) |i| {
        const u = @as(f64, @floatFromInt(i)) / (samples - 1);
        var e: Pixel = @splat(0);
        inline for (0..3) |c| e[c] = @floatCast(rgb.curves[c].encode(u * u));
        t[matrix_rows + i] = e;
    }
}

/// `linear` (Rec.2020 display light, about [0, 1]) encoded with the table in `t.v` (a slice
/// wrapper on the CPU, a storage buffer on the GPU). Alpha is kept.
pub inline fn encode(linear: Pixel, t: anytype) Pixel {
    const device = simd.clamp(Pixel{
        dot(t.v[0], linear),
        dot(t.v[1], linear),
        dot(t.v[2], linear),
        0,
    }, 0, 1);
    const at = @sqrt(device) * simd.splat(samples - 1);
    var out = linear;
    inline for (0..3) |c| {
        var i: u32 = @intFromFloat(at[c]);
        if (i > samples - 2) i = samples - 2;
        const f = at[c] - @as(f32, @floatFromInt(i));
        const lo = t.v[matrix_rows + i][c];
        const hi = t.v[matrix_rows + i + 1][c];
        out[c] = lo + (hi - lo) * f;
    }
    return out;
}

inline fn dot(row: Pixel, v: Pixel) f32 {
    return row[0] * v[0] + row[1] * v[1] + row[2] * v[2];
}

/// The same in f64 from the space itself, for the tests.
pub fn exact(rgb: profile.Rgb, linear: [3]f64) [3]f64 {
    const m = rgb.toDevice().?;
    const d = m.apply(linear);
    var out: [3]f64 = undefined;
    for (&out, d, rgb.curves) |*o, v, c| o.* = c.encode(std.math.clamp(v, 0, 1));
    return out;
}

test {
    _ = @import("tests/output_test.zig");
}
