//! A lens distortion a camera records in its own terms, made into `SensorImage.Lens`'s polynomial.

const std = @import("std");
const core = @import("bz_core");

/// Factors at radii evenly spaced from the centre to 1 / `unit`.
pub const Table = struct {
    values: []const f64,
    unit: f64 = 1,

    pub fn at(t: Table, r: f64) f64 {
        const last = t.values.len - 1;
        // An enlarged corner may lie a little past the last one: its slope goes on.
        const x = std.math.clamp(r * t.unit, 0, 1.125) * @as(f64, @floatFromInt(last));
        const k: usize = @min(@as(usize, @intFromFloat(x)), last - 1);
        const f = x - @as(f64, @floatFromInt(k));
        return t.values[k] * (1 - f) + t.values[k + 1] * f;
    }

    /// How much a camera enlarges the corrected picture: as much as keeps every point of its
    /// border, from the middle of the long sides (radius `short`) to the corners, on the
    /// recorded one.
    pub fn scale(t: Table, short: f64) f64 {
        const border = 32;
        var s: f64 = 1;
        // s = 1 / the factor at s·r: settles at once, the factor changes slowly with r.
        for (0..12) |_| {
            var least: f64 = std.math.inf(f64);
            for (0..border + 1) |i| {
                const r = short + (1 - short) * @as(f64, @floatFromInt(i)) / border;
                least = @min(least, 1 / t.at(s * r));
            }
            s = least;
        }
        return s;
    }
};

/// `Lens.distortion` for the factors `table`, enlarged to fill the picture whose long sides'
/// middles are at radius `short`: the polynomial in r² of least squares, errors weighed as
/// pixels.
pub fn fit(table: Table, short: f64) ?[4]f32 {
    if (!usable(table)) return null;
    return fitScaled(table, table.scale(short));
}

/// `fit`, but a barrel is not enlarged to keep what is at its borders: the centre stays as large as
/// recorded, as cameras that correct their own lenses do.
pub fn fitUncropped(table: Table, short: f64) ?[4]f32 {
    if (!usable(table)) return null;
    return fitScaled(table, @min(1, table.scale(short)));
}

/// Half the short side of `r` in halves of its diagonal.
pub fn shortOf(r: core.Rect) f64 {
    const w: f64 = @floatFromInt(r.width);
    const h: f64 = @floatFromInt(r.height);
    return @min(w, h) / std.math.hypot(w, h);
}

/// Half the diagonal of `r`, in pixels.
pub fn halfDiagonal(r: core.Rect) f64 {
    return std.math.hypot(@as(f64, @floatFromInt(r.width)), @as(f64, @floatFromInt(r.height))) / 2;
}

/// Whether the factors are a lens's.
pub fn usable(table: Table) bool {
    for (table.values) |v| if (!(v > 0.25 and v < 4)) return false;
    return true;
}

/// `fit` of a `usable` table, the picture enlarged by `enlarged`.
pub fn fitScaled(table: Table, enlarged: f64) ?[4]f32 {
    var ata: [4][4]f64 = @splat(@splat(0));
    var atb: [4]f64 = @splat(0);
    const samples = 128;
    for (1..samples + 1) |i| {
        const r = @as(f64, @floatFromInt(i)) / samples;
        const y = enlarged * table.at(enlarged * r);
        const r2 = r * r;
        const basis = [4]f64{ 1, r2, r2 * r2, r2 * r2 * r2 };
        for (0..4) |a| {
            for (0..4) |b| ata[a][b] += r2 * basis[a] * basis[b];
            atb[a] += r2 * basis[a] * y;
        }
    }
    const c = core.linear.solve(4, ata, atb) orelse return null;
    // As s·(1 + k1·(s·r)² + k2·(s·r)⁴ + k3·(s·r)⁶).
    const s = c[0];
    if (!(s > 0)) return null;
    const s2 = s * s;
    return .{ @floatCast(c[1] / (s * s2)), @floatCast(c[2] / (s * s2 * s2)), @floatCast(c[3] / (s * s2 * s2 * s2)), @floatCast(s) };
}
