const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const m = @import("../colour_match.zig");
const cg = @import("../colour_grading.zig");
const ceq = @import("../colour_equalizer.zig");

const fades = (cg.Settings{}).fades();

/// Linear Rec.2020 to linear sRGB.
const srgb_of_rec2020: core.Mat3.Kernel = blk: {
    const to = core.color.Primaries.rec2020.rgbToXyz() orelse unreachable;
    const from = (core.color.Primaries.srgb.rgbToXyz() orelse unreachable).inverse() orelse unreachable;
    break :blk from.mul(to).kernel();
};

/// The word of Oklab `l`, `a`, `b` as shown.
fn word(l: f32, a: f32, b: f32) u32 {
    const p: [4]f32 = srgb_of_rec2020.apply(ceq.fromOklab(.{ l, a, b, 0 }));
    var w: u32 = 0;
    for (p[0..3]) |x| {
        const v = std.math.clamp(x, 0, 1);
        const e = if (v <= 0.0031308) v * 12.92 else 1.055 * std.math.pow(f32, v, 1.0 / 2.4) - 0.055;
        w = w << 8 | @as(u32, @intFromFloat(@round(e * 255)));
    }
    return w;
}

/// A photo-like spread of colours at lightness `l`, toned by `tint` (per unit of lightness),
/// its chroma times `gain`.
fn picture(out: []u32, l: f32, tint: [2]f32, gain: f32) void {
    for (out, 0..) |*o, i| {
        const t: f32 = @floatFromInt(i);
        const h = t * 2.399;
        const c = 0.03 + 0.04 * @sin(t * 0.7) * @sin(t * 0.7);
        const ll = l + 0.06 * @sin(t * 0.31);
        o.* = word(ll, gain * c * @cos(h) + ll * tint[0], gain * c * @sin(h) + ll * tint[1]);
    }
}

test "a grey picture has no tint and no colour" {
    var px: [300]u32 = undefined;
    for (&px, 0..) |*w, i| {
        const v: u32 = @intCast(30 + i % 200);
        w.* = v << 16 | v << 8 | v;
    }
    const s = m.measure(&px, .srgb, fades, null);
    var total: f32 = 0;
    for (s) |z| {
        try testing.expectApproxEqAbs(@as(f32, 0), z.cast[0], 1e-3);
        try testing.expectApproxEqAbs(@as(f32, 0), z.cast[1], 1e-3);
        try testing.expectApproxEqAbs(@as(f32, 0), z.colour, 2e-3);
        total += z.share;
    }
    // Every pixel counted once, but the near-black and near-white ones.
    try testing.expect(total > 0.9 and total <= 1.0001);
}

test "the grade between two pictures is found" {
    var photo: [2000]u32 = undefined;
    var ref: [2000]u32 = undefined;
    // Midtones: lightness 0.6 is about L* 55.
    picture(&photo, 0.6, .{ 0.01, 0 }, 1);
    picture(&ref, 0.6, .{ -0.02, 0.03 }, 1.4);
    const sp = m.measure(&photo, .srgb, fades, null);
    const sr = m.measure(&ref, .srgb, fades, null);
    try testing.expect(sp[1].share > 0.8 and sp[0].share < m.min_share);
    try testing.expectApproxEqAbs(@as(f32, 0.01), sp[1].cast[0], 2e-3);
    const fit = m.first(sp, sr);
    try testing.expectApproxEqAbs(@as(f32, 1.4), fit[1].gain, 0.08);
    // ref's tint less the photo's, scaled by the gain.
    try testing.expectApproxEqAbs(@as(f32, -0.02 - 1.4 * 0.01), fit[1].tint[0], 4e-3);
    try testing.expectApproxEqAbs(@as(f32, 0.03), fit[1].tint[1], 4e-3);
    // Zones neither picture has are left alone.
    try testing.expectEqual(m.Grade{}, fit[0]);
    try testing.expectEqual(m.Grade{}, fit[2]);
    try testing.expect(m.distance(sp, sr) > 0.02);
    try testing.expectEqual(@as(f32, 0), m.distance(sr, sr));
}

test "refine moves by what is missing, within the grading's reach" {
    const z: m.Zone = .{ .share = 0.5, .cast = .{ 0.01, 0.02 }, .colour = 0.05 };
    const ref: m.Stats = .{ z, z, z };
    const fit: m.Fit = @splat(.{ .tint = .{ 0.01, 0 }, .gain = 1.2 });
    // Already there: nothing moves.
    try testing.expectEqual(fit, m.refine(fit, ref, ref));
    var got = ref;
    got[1].cast = .{ 0, 0.01 };
    got[1].colour = 0.04;
    const next = m.refine(fit, got, ref);
    try testing.expectApproxEqAbs(@as(f32, 0.02), next[1].tint[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 0.01), next[1].tint[1], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 1.5), next[1].gain, 1e-5);
    try testing.expectEqual(fit[0], next[0]);
    // A tint past the grading's strongest is cut to it, along its direction.
    got[2].cast = .{ -1, 0 };
    const far = m.refine(fit, got, ref);
    try testing.expectApproxEqAbs(cg.max_tint, std.math.hypot(far[2].tint[0], far[2].tint[1]), 1e-5);
    try testing.expect(far[2].tint[0] > 0);
}

test "a remap puts the reference's tones on the photo's by rank" {
    var photo: [1000]u32 = undefined;
    var ref: [1000]u32 = undefined;
    for (&photo, &ref, 0..) |*p, *r, i| {
        const v: u32 = @intCast(i * 200 / 1000 + 20);
        p.* = v << 16 | v << 8 | v;
        const u: u32 = @min(v + 30, 255);
        r.* = u << 16 | u << 8 | u;
    }
    const same = m.Remap.of(&photo, &photo, .srgb);
    try testing.expectApproxEqAbs(@as(f32, 50), same.at(50), 1);
    const r = m.Remap.of(&photo, &ref, .srgb);
    // The reference is lighter: its levels map onto darker ones of the photo.
    try testing.expect(r.at(60) < 55);
    for (1..101) |i| try testing.expect(r.table[i] >= r.table[i - 1]);
    // A picture measured through the remap of a lighter copy finds its zones where the
    // photo has them.
    const direct = m.measure(&photo, .srgb, fades, null);
    const through = m.measure(&ref, .srgb, fades, &r);
    for (direct, through) |a, b| try testing.expectApproxEqAbs(a.share, b.share, 0.06);
}

test "words of RGB bytes" {
    var out: [2]u32 = undefined;
    m.wordsOf(&.{ 1, 2, 3, 0xff, 0x80, 0 }, &out);
    try testing.expectEqualSlices(u32, &.{ 0x010203, 0xff8000 }, &out);
}

/// Linear Rec.2020 to linear Adobe RGB.
const adobe_of_rec2020: core.Mat3.Kernel = blk: {
    const to = core.color.Primaries.rec2020.rgbToXyz() orelse unreachable;
    const from = (core.color.Primaries.adobe_rgb.rgbToXyz() orelse unreachable).inverse() orelse unreachable;
    break :blk from.mul(to).kernel();
};

/// `word`, encoded in Adobe RGB.
fn adobeWord(l: f32, a: f32, b: f32) u32 {
    const p: [4]f32 = adobe_of_rec2020.apply(ceq.fromOklab(.{ l, a, b, 0 }));
    var w: u32 = 0;
    for (p[0..3]) |x| {
        const e = std.math.pow(f32, std.math.clamp(x, 0, 1), 256.0 / 563.0);
        w = w << 8 | @as(u32, @intFromFloat(@round(e * 255)));
    }
    return w;
}

test "an Adobe RGB picture read as Adobe RGB measures as its sRGB twin; read as sRGB, duller" {
    var srgb: [2000]u32 = undefined;
    var adobe: [2000]u32 = undefined;
    for (&srgb, &adobe, 0..) |*s, *a, i| {
        const t: f32 = @floatFromInt(i);
        const h = t * 2.399;
        const c: f32 = 0.05 + 0.03 * @sin(t * 0.7);
        const l: f32 = 0.35 + 0.4 * @abs(@sin(t * 0.31));
        s.* = word(l, c * @cos(h), c * @sin(h));
        a.* = adobeWord(l, c * @cos(h), c * @sin(h));
    }
    const want = m.measure(&srgb, .srgb, fades, null);
    const right = m.measure(&adobe, .adobe_rgb, fades, null);
    const wrong = m.measure(&adobe, .srgb, fades, null);
    for (want, right, wrong) |w, r, x| {
        if (w.share < m.min_share) continue;
        try testing.expectApproxEqAbs(w.colour, r.colour, 0.01);
        try testing.expectApproxEqAbs(w.share, r.share, 0.02);
        try testing.expect(x.colour < 0.85 * w.colour);
    }
    try testing.expectEqual(m.Space.adobe_rgb, m.Space.ofExif(0xFFFF));
    try testing.expectEqual(m.Space.srgb, m.Space.ofExif(1));
    try testing.expectEqual(m.Space.srgb, m.Space.ofExif(null));
}
