//! Match: how tinted and how colourful a photo's shadows, midtones and highlights look,
//! measured on a picture as shown (8-bit words, sRGB or Adobe RGB) in Oklab, and the colour grading that
//! brings one photo's close to another's (`first`, then `refine` on what it gave).
//!
//! A zone's tint is its mean a, b per unit of lightness (the grading adds a tint so: a grey
//! toned alike from dark to light); its colour is the mean distance from that tint, per unit
//! of lightness. The zones are read on each pixel's brightness (CIE L*, 0-100) by the same
//! fades as the grading; near-black and near-white pixels, which carry no colour, are left out.

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const mask = @import("mask.zig");
const cg = @import("colour_grading.zig");

/// One zone, measured.
pub const Zone = struct {
    /// Its part of the picture's pixels, 0 to 1.
    share: f32 = 0,
    /// Mean a, b per unit of lightness.
    cast: [2]f32 = .{ 0, 0 },
    /// Mean distance of a, b from the tint, per unit of lightness.
    colour: f32 = 0,
};

/// The three zones, as `colour_grading.Zone` orders them.
pub const Stats = [3]Zone;

/// The space a picture's words are in: the photo as shown is sRGB; a camera's JPEG is what
/// the camera was set to.
pub const Space = enum {
    srgb,
    adobe_rgb,

    /// The space EXIF's ColorSpace code names: 0xFFFF (uncalibrated) is how cameras mark
    /// Adobe RGB; anything else is taken as sRGB.
    pub fn ofExif(code: ?u16) Space {
        return if (code == 0xFFFF) .adobe_rgb else .srgb;
    }
};

/// What the grading does to a zone, in its kernel's terms: a, b added per unit of lightness,
/// chroma multiplied by `gain`.
pub const Grade = struct {
    tint: [2]f32 = .{ 0, 0 },
    gain: f32 = 1,
};

pub const Fit = [3]Grade;

/// A zone smaller than this share of either picture is left alone: too little to measure.
pub const min_share: f32 = 0.02;
/// Brightness below and above which a pixel is left out.
pub const dark: f32 = 3;
pub const bright: f32 = 97;

/// A brightness of the reference put on the photo's scale by rank: the reference's darkest
/// tenth on the photo's darkest tenth, and so on. For two pictures of one scene (the camera's
/// JPEG and the RAW), whose tones differ.
pub const Remap = struct {
    /// The photo's brightness at the reference's 0, 1, ... 100.
    table: [101]f32,

    pub fn at(r: *const Remap, v: f32) f32 {
        const x = std.math.clamp(v, 0, 100);
        const i: usize = @intFromFloat(@min(@floor(x), 99));
        const t = x - @as(f32, @floatFromInt(i));
        return r.table[i] + (r.table[i + 1] - r.table[i]) * t;
    }

    /// The remap from `reference`'s brightness (in `space`) to `photo`'s (sRGB).
    pub fn of(photo: []const u32, reference: []const u32, space: Space) Remap {
        const p = Histogram.of(photo, .srgb);
        const q = Histogram.of(reference, space);
        var r: Remap = undefined;
        for (&r.table, 0..) |*o, i| o.* = p.quantile(q.rank(@floatFromInt(i)));
        return r;
    }
};

/// Brightness counted in bins of a tenth.
const Histogram = struct {
    const bins = 1000;
    counts: [bins]u32 = @splat(0),
    total: u64 = 0,

    fn of(words: []const u32, space: Space) Histogram {
        var h: Histogram = .{};
        for (words) |w| {
            const v = brightness(linear(w, space));
            h.counts[@min(@as(usize, @intFromFloat(v * 10)), bins - 1)] += 1;
            h.total += 1;
        }
        return h;
    }

    /// The share of pixels darker than `v`.
    fn rank(h: *const Histogram, v: f32) f32 {
        if (h.total == 0) return v / 100;
        const end = @min(@as(usize, @intFromFloat(@max(v, 0) * 10)), bins);
        var n: u64 = 0;
        for (h.counts[0..end]) |c| n += c;
        return @as(f32, @floatFromInt(n)) / @as(f32, @floatFromInt(h.total));
    }

    /// The brightness below which a share `q` of the pixels lies.
    fn quantile(h: *const Histogram, q: f32) f32 {
        if (h.total == 0) return q * 100;
        const want = q * @as(f32, @floatFromInt(h.total));
        var n: u64 = 0;
        for (h.counts, 0..) |c, i| {
            const next = n + c;
            if (@as(f32, @floatFromInt(next)) >= want and c > 0) {
                const t = (want - @as(f32, @floatFromInt(n))) / @as(f32, @floatFromInt(c));
                return (@as(f32, @floatFromInt(i)) + std.math.clamp(t, 0, 1)) / 10;
            }
            n = next;
        }
        return 100;
    }
};

/// 8-bit values decoded to linear light: sRGB's curve, Adobe RGB's power of 563/256.
const decoded: std.EnumArray(Space, [256]f32) = blk: {
    @setEvalBranchQuota(40_000);
    var t: std.EnumArray(Space, [256]f32) = undefined;
    for (0..256) |i| {
        const v = @as(f64, @floatFromInt(i)) / 255;
        t.getPtr(.srgb)[i] = @floatCast(if (v <= 0.04045) v / 12.92 else std.math.pow(f64, (v + 0.055) / 1.055, 2.4));
        t.getPtr(.adobe_rgb)[i] = @floatCast(std.math.pow(f64, v, 563.0 / 256.0));
    }
    break :blk t;
};

/// Linear light of each space to linear Rec.2020 (all D65).
const to_rec2020: std.EnumArray(Space, core.Mat3.Kernel) = blk: {
    const from = (core.color.Primaries.rec2020.rgbToXyz() orelse unreachable).inverse() orelse unreachable;
    var t: std.EnumArray(Space, core.Mat3.Kernel) = undefined;
    t.set(.srgb, from.mul(core.color.Primaries.srgb.rgbToXyz() orelse unreachable).kernel());
    t.set(.adobe_rgb, from.mul(core.color.Primaries.adobe_rgb.rgbToXyz() orelse unreachable).kernel());
    break :blk t;
};

/// A word's colour (`0x..RRGGBB`) in `space`, linear Rec.2020.
fn linear(w: u32, space: Space) Pixel {
    const d = decoded.getPtrConst(space);
    const p: Pixel = .{ d[(w >> 16) & 0xff], d[(w >> 8) & 0xff], d[w & 0xff], 0 };
    return to_rec2020.getPtrConst(space).apply(p);
}

/// CIE L* of linear light `p`'s luminance, as shown.
fn brightness(p: Pixel) f32 {
    const y = std.math.clamp(mask.luminance(p), 0, 1);
    return if (y > 216.0 / 24389.0) 116 * std.math.cbrt(y) - 16 else y * (24389.0 / 27.0);
}

/// The zones of `words` (in `space`) measured, split by the fades `f`
/// (`colour_grading.Settings.fades`), the reference's brightness put on the photo's scale by
/// `remap` when given.
pub fn measure(words: []const u32, space: Space, f: [4]f32, remap: ?*const Remap) Stats {
    var weight: [3]f64 = @splat(0);
    var light: [3]f64 = @splat(0);
    var sum_a: [3]f64 = @splat(0);
    var sum_b: [3]f64 = @splat(0);
    for (words) |w| {
        const p = linear(w, space);
        const z = weights(p, f, remap) orelse continue;
        const lab = mask.oklab(p);
        for (0..3) |k| {
            weight[k] += z[k];
            light[k] += z[k] * lab[0];
            sum_a[k] += z[k] * lab[1];
            sum_b[k] += z[k] * lab[2];
        }
    }
    var out: Stats = @splat(.{});
    for (&out, 0..) |*o, k| if (light[k] > 0) {
        o.cast = .{ @floatCast(sum_a[k] / light[k]), @floatCast(sum_b[k] / light[k]) };
    };
    var spread: [3]f64 = @splat(0);
    for (words) |w| {
        const p = linear(w, space);
        const z = weights(p, f, remap) orelse continue;
        const lab = mask.oklab(p);
        for (0..3) |k| {
            const da = lab[1] - lab[0] * out[k].cast[0];
            const db = lab[2] - lab[0] * out[k].cast[1];
            spread[k] += z[k] * @sqrt(da * da + db * db);
        }
    }
    const n: f64 = @floatFromInt(@max(words.len, 1));
    for (&out, 0..) |*o, k| {
        o.share = @floatCast(weight[k] / n);
        if (light[k] > 0) o.colour = @floatCast(spread[k] / light[k]);
    }
    return out;
}

fn weights(p: Pixel, f: [4]f32, remap: ?*const Remap) ?[3]f32 {
    const v0 = brightness(p);
    if (v0 < dark or v0 > bright) return null;
    const v = if (remap) |r| r.at(v0) else v0;
    return cg.zoneWeights(v, f[0], f[1], f[2], f[3]);
}

fn usable(a: Zone, b: Zone) bool {
    return a.share >= min_share and b.share >= min_share;
}

/// The grade that would take `photo` to `reference` if it acted on the picture as shown.
pub fn first(photo: Stats, reference: Stats) Fit {
    var out: Fit = @splat(.{});
    for (&out, photo, reference) |*o, p, r| {
        if (!usable(p, r)) continue;
        const gain = if (p.colour > 1e-4) clampGain(r.colour / p.colour) else 1;
        o.* = .{ .gain = gain, .tint = clampTint(.{ r.cast[0] - gain * p.cast[0], r.cast[1] - gain * p.cast[1] }) };
    }
    return out;
}

/// `fit` corrected by what it gave, `got`, against `reference`.
pub fn refine(fit: Fit, got: Stats, reference: Stats) Fit {
    var out = fit;
    for (&out, got, reference) |*o, g, r| {
        if (!usable(g, r)) continue;
        if (g.colour > 1e-4) o.gain = clampGain(o.gain * std.math.clamp(r.colour / g.colour, 0.5, 2));
        o.tint = clampTint(.{ o.tint[0] + r.cast[0] - g.cast[0], o.tint[1] + r.cast[1] - g.cast[1] });
    }
    return out;
}

fn clampGain(g: f32) f32 {
    return std.math.clamp(g, 0, 2);
}

fn clampTint(t: [2]f32) [2]f32 {
    const c = @sqrt(t[0] * t[0] + t[1] * t[1]);
    if (c <= cg.max_tint) return t;
    return .{ t[0] * cg.max_tint / c, t[1] * cg.max_tint / c };
}

/// How far `got` is from `reference`, over the zones both have: the mean of each zone's
/// tint distance plus its colour difference (Oklab units per unit of lightness).
pub fn distance(got: Stats, reference: Stats) f32 {
    var sum: f32 = 0;
    var n: f32 = 0;
    for (got, reference) |g, r| {
        if (!usable(g, r)) continue;
        sum += std.math.hypot(g.cast[0] - r.cast[0], g.cast[1] - r.cast[1]) + @abs(g.colour - r.colour);
        n += 1;
    }
    return if (n > 0) sum / n else 0;
}

/// Words of `rgb` (three bytes a pixel), into `out` (one a pixel).
pub fn wordsOf(rgb: []const u8, out: []u32) void {
    std.debug.assert(out.len * 3 == rgb.len);
    for (out, 0..) |*o, i| o.* = @as(u32, rgb[3 * i]) << 16 | @as(u32, rgb[3 * i + 1]) << 8 | rgb[3 * i + 2];
}

test {
    _ = @import("tests/colour_match_test.zig");
}
