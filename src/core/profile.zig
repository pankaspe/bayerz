//! RGB output spaces in the form ICC calls matrix/TRC: three colorants (the XYZ of each device
//! primary at full strength, adapted to ICC's D50 connection white) and one tone curve per
//! channel (device value to linear light). Bayerz's built-in spaces are this, and so is what
//! a profile file of that kind holds. The pictures written in one are encoded from linear
//! Rec.2020 by `toDevice` and the inverse of the curves.

const std = @import("std");
const Mat3 = @import("Mat3.zig");
const color = @import("color.zig");

/// The white ICC's connection space is measured under: D50 as ICC.1 states it.
pub const pcs_white: color.Xyz = .{ 0.9642, 1.0, 0.8249 };

/// `x` as an ICC s15Fixed16Number reads it back.
pub fn s15(x: f64) f64 {
    return @round(x * 65536) / 65536;
}

/// ICC's parametric curve in its widest form (function type 4): device value X to linear
/// light Y, `(a·X + b)^g + e` from `d` up, `c·X + f` below. The other types are this with
/// some terms left at 0.
pub const Para = struct {
    g: f64,
    a: f64 = 1,
    b: f64 = 0,
    c: f64 = 0,
    d: f64 = 0,
    e: f64 = 0,
    f: f64 = 0,

    pub fn decode(p: Para, x: f64) f64 {
        if (x >= p.d) return std.math.pow(f64, @max(p.a * x + p.b, 0), p.g) + p.e;
        return p.c * x + p.f;
    }

    /// The ICC function type that holds it with the fewest parameters: 0 (a power), 3 (with a
    /// straight part) or 4.
    pub fn functionType(p: Para) u16 {
        if (p.e == 0 and p.f == 0) {
            if (p.a == 1 and p.b == 0 and p.c == 0 and p.d == 0) return 0;
            return 3;
        }
        return 4;
    }

    pub fn quantized(p: Para) Para {
        return .{ .g = s15(p.g), .a = s15(p.a), .b = s15(p.b), .c = s15(p.c), .d = s15(p.d), .e = s15(p.e), .f = s15(p.f) };
    }
};

/// A channel's tone curve: parametric, or samples of a table spread evenly over the device
/// values (0 to 65535 for black to white), read with linear interpolation.
pub const Curve = union(enum) {
    para: Para,
    table: []const u16,

    /// Linear light of device value `x` (clamped to [0, 1]).
    pub fn decode(c: Curve, x: f64) f64 {
        const v = std.math.clamp(x, 0, 1);
        return switch (c) {
            .para => |p| p.decode(v),
            .table => |t| {
                if (t.len == 0) return v;
                if (t.len == 1) return @as(f64, @floatFromInt(t[0])) / 65535;
                const at = v * @as(f64, @floatFromInt(t.len - 1));
                const i: usize = @min(@as(usize, @intFromFloat(at)), t.len - 2);
                const frac = at - @as(f64, @floatFromInt(i));
                const lo: f64 = @floatFromInt(t[i]);
                const hi: f64 = @floatFromInt(t[i + 1]);
                return (lo + (hi - lo) * frac) / 65535;
            },
        };
    }

    /// The device value whose light is `y`: the least `x` with `decode(x) ≥ y` (curves that
    /// fall somewhere are read as if they did not), by bisection.
    pub fn encode(c: Curve, y: f64) f64 {
        if (!(y > c.decode(0))) return 0;
        if (y >= c.decode(1)) return 1;
        var lo: f64 = 0;
        var hi: f64 = 1;
        for (0..48) |_| {
            const mid = (lo + hi) / 2;
            if (c.decode(mid) >= y) hi = mid else lo = mid;
        }
        return (lo + hi) / 2;
    }
};

/// A matrix/TRC RGB space.
pub const Rgb = struct {
    /// Columns: the red, green and blue colorants (XYZ under `pcs_white`).
    colorants: Mat3,
    curves: [3]Curve,

    /// The matrix from linear Rec.2020 light (white D65) to the device's linear values:
    /// adapted to D50 with Bradford as ICC profiles are, then the colorants undone. Null when
    /// the colorants have no inverse.
    pub fn toDevice(r: Rgb) ?Mat3 {
        const into = color.Primaries.rec2020.rgbToXyz() orelse return null;
        const adapt = color.Cat.bradford.adaptation(color.xyzOf(color.illuminant.d65, 1), pcs_white, 1) orelse return null;
        const out = r.colorants.inverse() orelse return null;
        const m = out.mul(adapt).mul(into);
        return if (m.isFinite()) m else null;
    }
};

/// The spaces Bayerz writes without a file.
pub const Builtin = enum {
    srgb,
    display_p3,
    adobe_rgb,
    prophoto,
    rec2020,

    /// The word `--profile` takes.
    pub fn word(b: Builtin) []const u8 {
        return switch (b) {
            .srgb => "srgb",
            .display_p3 => "display-p3",
            .adobe_rgb => "adobe-rgb",
            .prophoto => "prophoto",
            .rec2020 => "rec2020",
        };
    }

    pub fn ofWord(w: []const u8) ?Builtin {
        for (std.enums.values(Builtin)) |b| if (std.ascii.eqlIgnoreCase(w, b.word())) return b;
        return null;
    }

    /// The profile's description, as viewers show it.
    pub fn title(b: Builtin) []const u8 {
        return switch (b) {
            .srgb => "Bayerz sRGB",
            .display_p3 => "Bayerz Display P3",
            .adobe_rgb => "Bayerz Adobe RGB (1998) compatible",
            .prophoto => "Bayerz ProPhoto RGB (ROMM)",
            .rec2020 => "Bayerz Rec. 2020",
        };
    }

    pub fn primaries(b: Builtin) color.Primaries {
        return switch (b) {
            .srgb => .srgb,
            .display_p3 => .display_p3,
            .adobe_rgb => .adobe_rgb,
            .prophoto => .prophoto,
            .rec2020 => .rec2020,
        };
    }

    /// Each space's curve from its specification, before it is rounded to ICC's numbers.
    pub fn curve(b: Builtin) Para {
        return switch (b) {
            // IEC 61966-2-1; Display P3 has the same.
            .srgb, .display_p3 => .{ .g = 2.4, .a = 1.0 / 1.055, .b = 0.055 / 1.055, .c = 1.0 / 12.92, .d = 0.04045 },
            // A pure power of 563/256.
            .adobe_rgb => .{ .g = 563.0 / 256.0 },
            // ROMM RGB: 1.8, straight under 1/512 of the light.
            .prophoto => .{ .g = 1.8, .c = 1.0 / 16.0, .d = 1.0 / 32.0 },
            // ITU-R BT.2020's own curve, in its precise constants.
            .rec2020 => .{ .g = 1.0 / 0.45, .a = 1.0 / bt2020_alpha, .b = (bt2020_alpha - 1) / bt2020_alpha, .c = 1.0 / 4.5, .d = 4.5 * bt2020_beta },
        };
    }

    /// The space as its profile holds it (every number rounded as ICC stores it): what is
    /// written and what the pictures are encoded with are the same.
    pub fn rgb(b: Builtin) Rgb {
        const p = b.primaries();
        const into = p.rgbToXyz() orelse unreachable;
        const adapt = color.Cat.bradford.adaptation(color.xyzOf(p.white, 1), pcs_white, 1) orelse unreachable;
        var m = adapt.mul(into);
        for (&m.rows) |*row| for (row) |*v| {
            v.* = s15(v.*);
        };
        const c: Curve = .{ .para = b.curve().quantized() };
        return .{ .colorants = m, .curves = .{ c, c, c } };
    }

    /// Whether its white is D65 (its profile then records the adaptation to D50).
    pub fn whiteIsD65(b: Builtin) bool {
        return b != .prophoto;
    }
};

const bt2020_alpha = 1.09929682680944;
const bt2020_beta = 0.018053968510807;

test {
    _ = @import("tests/profile_test.zig");
}
