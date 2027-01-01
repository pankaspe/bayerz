//! What Canon's cameras record to correct a lens (maker note, 0x4015): its distortion and light
//! falloff at a few radii, whether the camera made each correction, and how much of it.
//! Found by measuring the cameras' own JPEGs against the samples.

const std = @import("std");
const core = @import("bz_core");
const Rect = core.Rect;
const SensorImage = @import("SensorImage.zig");
const Lens = SensorImage.Lens;
const radial = @import("radial.zig");
const halfDiagonal = radial.halfDiagonal;

/// The words of the field.
pub const Field = struct {
    bytes: []const u8,
    endian: std.builtin.Endian,

    fn get(f: Field, k: usize) ?u16 {
        if (k * 2 + 2 > f.bytes.len) return null;
        return std.mem.readInt(u16, f.bytes[k * 2 ..][0..2], f.endian);
    }

    fn long(f: Field, k: usize) ?i32 {
        if (k * 4 + 4 > f.bytes.len) return null;
        return std.mem.readInt(i32, f.bytes[k * 4 ..][0..4], f.endian);
    }
};

/// The picture the correction is for.
pub const Picture = struct {
    crop: Rect,
    /// A small raw: fewer pixels for the whole sensor.
    small: bool = false,
    /// A lens drawn to be corrected (fixed, or of the RF mount).
    drawn: bool = false,
};

/// Positions count from the centre in steps of 1/175 mm: 3786 is the corner of 36 × 24 mm.
const steps_per_mm = 175.0;

/// Most values of a curve.
const max_knots = 115;

/// Past this enlargement a lens drawn to be corrected is not made smaller to keep the borders: they
/// are left out, as the camera does. Between what the cameras did (1.005 kept, 1.014 not).
const most_kept = 1.01;

/// A value per radius, straight lines between.
const Curve = struct {
    len: usize = 0,
    radii: [max_knots]f64 = undefined,
    values: [max_knots]f64 = undefined,

    /// Past the last radius, its value.
    fn at(c: Curve, r: f64) f64 {
        var k: usize = 1;
        while (k + 1 < c.len and r > c.radii[k]) k += 1;
        const f = std.math.clamp((r - c.radii[k - 1]) / (c.radii[k] - c.radii[k - 1]), 0, 1);
        return c.values[k - 1] + (c.values[k] - c.values[k - 1]) * f;
    }

    /// `n` values from word `values`, their radii from word `radii`; null when they are not a curve.
    fn read(f: Field, values: usize, radii: usize, n: usize, unity: f64) ?Curve {
        if (n < 4 or n > max_knots) return null;
        var c: Curve = .{ .len = n };
        for (c.values[0..n], c.radii[0..n], 0..) |*v, *r, k| {
            v.* = @as(f64, @floatFromInt(f.get(values + k) orelse return null)) / unity;
            r.* = @floatFromInt(f.get(radii + k) orelse return null);
            if (if (k == 0) r.* != 0 else !(r.* > c.radii[k - 1])) return null;
        }
        return c;
    }
};

/// The correction of `picture`; nothing where the camera made none, or the field is not known.
pub fn read(f: Field, picture: Picture) Lens {
    if (picture.crop.isEmpty()) return .{};
    const version = f.get(0) orelse return .{};
    const out = (if (version >= 0x8003) compact(f, picture) else if (version >= 0x8000) firstCompact(f, picture) else interchangeable(f, version, picture)) orelse return .{};
    return if (out.valid()) out else .{};
}

fn interchangeable(f: Field, version: u16, picture: Picture) ?Lens {
    // The newest bodies put another block first, its size in bytes in the third word.
    const base: usize = if (version >= 0x5000) (f.get(2) orelse return null) / 2 else 0;
    // The size of a photosite in nanometres, then the sensor's in pixels.
    const place: usize = base + @as(usize, if (version >= 0x3100) 18 else if (version >= 0x3000) 16 else 10);
    const pitch = f.get(place) orelse return null;
    const width = f.get(place + 1) orelse return null;
    if (pitch < 1000 or pitch > 15000 or width < 1000) return null;
    const amounts: usize = if (version >= 0x3000) place - 8 else place - 4;

    // A lens the camera knows by its own table has six values a curve; one that says its own, or
    // that has a finer table, as many as three words tell.
    const counts = place + @as(usize, if (version >= 0x5000) 49 else 48);
    const falloff_count = f.get(counts) orelse 0;
    const counted = falloff_count != 0;
    const room: usize = if (version >= 0x3030) 115 else 23;
    const from = counts + 3;
    const falloff = if (counted)
        Curve.read(f, from, from + room, @min(falloff_count, room + 1), 8191)
    else
        Curve.read(f, place + 3, place + 9, 6, 8191);
    var distortion = if (counted)
        Curve.read(f, from + 2 * room + 69, from + 2 * room + 92, @min(f.get(counts + 2) orelse 0, 24), 16384)
    else
        Curve.read(f, place + 33, place + 39, 6, 16384);
    if (distortion) |*d| if (counted) {
        // The first value is always one: the centre's follows from the next two.
        const a = d.radii[1] * d.radii[1];
        const b = d.radii[2] * d.radii[2];
        d.values[0] = d.values[1] - (d.values[2] - d.values[1]) * a / (b - a);
    };

    // From a radius in halves of the crop's diagonal to a position.
    const pixel = @as(f64, @floatFromInt(pitch)) * if (picture.small) @as(f64, @floatFromInt(width)) / @as(f64, @floatFromInt(picture.crop.width)) else 1;
    const reach = halfDiagonal(picture.crop) * pixel / 1e6 * steps_per_mm;

    var out: Lens = .{};
    // How far out the corrected picture's corner is read.
    var edge: f64 = 1;
    if (share(f, base + 3, amounts + 1)) |amount| if (distortion) |d| {
        // A point recorded at radius r belongs at r / the curve there.
        const Recorded = struct {
            curve: Curve,
            amount: f64,
            reach: f64,
            fn at(s: @This(), r: f64) f64 {
                return 1 + (s.curve.at(r * s.reach) - 1) * s.amount;
            }
        };
        out.distortion, edge = made(Recorded{ .curve = d, .amount = amount, .reach = reach }, picture) orelse return null;
    };
    if (share(f, base + 2, amounts)) |amount| if (falloff) |v| {
        // The light that is left. What no point is read from may be all dark: not asked.
        var gains: [Lens.knots]f32 = undefined;
        for (&gains, 0..) |*g, k| {
            const r = @min(edge, @as(f64, @floatFromInt(k)) / (gains.len - 1));
            const left = v.at(r * reach);
            if (!(left > 0)) return null;
            g.* = @floatCast(@min(Lens.max_gain, 1 + (1 / left - 1) * amount));
        }
        if (std.mem.max(f32, &gains) > 1.001) out.vignetting = gains;
    };
    return out;
}

/// The part of a correction the camera made, when the word `on` says it did.
fn share(f: Field, on: usize, amount: usize) ?f64 {
    if (f.get(on) != 1) return null;
    const percent = f.get(amount) orelse return null;
    if (percent == 0 or percent > 100) return null;
    return @as(f64, @floatFromInt(percent)) / 100;
}

/// The PowerShots before the CR3: 32-bit words, for a colour pairs of a radius in tenths of a pixel
/// and how much nearer the centre its point is recorded, in 64ths. The camera always corrects; these
/// never keep the borders of a barrel.
fn compact(f: Field, picture: Picture) ?Lens {
    const version = f.get(0) orelse return null;
    if (version < 0x8003 or version > 0x8005) return null;
    const pairs = 16;
    const from = for (12..40) |k| {
        if (f.long(k) == pairs and f.long(k + 1) == 256 and f.long(k + 2) == 0 and f.long(k + 3) == 0) break k + 2;
    } else return null;
    var c: Curve = .{ .len = pairs + 1 };
    for (c.radii[0..c.len], c.values[0..c.len], 0..) |*r, *v, k| {
        r.* = @as(f64, @floatFromInt(f.long(from + 2 * k) orelse return null)) / 10;
        v.* = @as(f64, @floatFromInt(f.long(from + 2 * k + 1) orelse return null)) / 64;
        if (k > 0 and !(r.* > c.radii[k - 1])) return null;
    }
    // r / (1 + moved / r) is where the point at r is recorded: here by the corrected radius.
    const Corrected = struct {
        curve: Curve,
        reach: f64,
        fn at(s: @This(), r: f64) f64 {
            const x = @max(r * s.reach, 1);
            return 1 / (1 + s.curve.at(x) / x);
        }
    };
    const s: Corrected = .{ .curve = c, .reach = halfDiagonal(picture.crop) };
    var factors: [samples]f64 = undefined;
    for (&factors, 0..) |*o, k| o.* = s.at(fraction(k));
    return .{ .distortion = (fitted(&factors, picture, 1) orelse return null)[0] };
}

/// The PowerShots before those: whether the camera corrected, then pairs of a radius in pixels and the factor there, by the corrected radius.
fn firstCompact(f: Field, picture: Picture) ?Lens {
    if (f.get(3) != 2) return null;
    const count = f.get(17) orelse return null;
    const unity: f64 = @floatFromInt(f.get(18) orelse return null);
    if (count < 4 or count > 7 or unity == 0) return null;
    // By the square of the radius: between far points the factors follow it.
    var c: Curve = .{ .len = count };
    for (c.radii[0..count], c.values[0..count], 0..) |*r, *v, k| {
        const radius: f64 = @floatFromInt(f.get(19 + 2 * k) orelse return null);
        r.* = radius * radius;
        v.* = @as(f64, @floatFromInt(f.get(20 + 2 * k) orelse return null)) / unity;
        if (if (k == 0) r.* != 0 else !(r.* > c.radii[k - 1])) return null;
    }
    const reach = halfDiagonal(picture.crop);
    var factors: [samples]f64 = undefined;
    for (&factors, 0..) |*o, k| o.* = c.at(std.math.pow(f64, fraction(k) * reach, 2));
    return .{ .distortion = (fitted(&factors, picture, 1) orelse return null)[0] };
}

const samples = 129;

fn fraction(k: usize) f64 {
    return @as(f64, @floatFromInt(k)) / (samples - 1);
}

/// The polynomial of the factors `recorded` gives by the radius where a point is recorded, and that
/// radius for the corrected corner.
fn made(recorded: anytype, picture: Picture) ?struct { [4]f32, f64 } {
    var factors: [samples]f64 = undefined;
    for (&factors, 0..) |*o, k| {
        o.* = 1;
        for (0..24) |_| o.* = recorded.at(fraction(k) * o.*);
    }
    return fitted(&factors, picture, most_kept);
}

/// A lens drawn to be corrected is not made smaller by more than `kept` to keep the borders.
fn fitted(factors: *const [samples]f64, picture: Picture, kept: f64) ?struct { [4]f32, f64 } {
    const table: radial.Table = .{ .values = factors };
    const short = radial.shortOf(picture.crop);
    if (!radial.usable(table)) return null;
    var scale = table.scale(short);
    if (picture.drawn and scale > kept) scale = 1;
    const d = radial.fitScaled(table, scale) orelse return null;
    return .{ d, @min(1, scale * table.at(scale)) };
}

test {
    _ = @import("tests/canon_lens_test.zig");
}
