//! The colour equalizer: hue, saturation and brightness changed by hue, in Oklab's LCh (Björn
//! Ottosson's Oklab, public domain). Each of the three curves is a sum of nodes, a smooth bump
//! of a width around a hue. The curves are read into a table of one entry per degree on the CPU;
//! a pixel looks its hue up there.
//!
//! A pixel's hue is turned (its a, b rotated), its chroma scaled (saturation) and its light
//! scaled in stops (brightness: linear light times 2^EV, so a colour darkened stays itself).
//! Greys are spared: the effect fades out below a small chroma, so noise in a grey sky or a
//! white wall is not coloured. A mask and an opacity weigh the effect.

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;
const fastmath = core.fastmath;
const Mat3 = core.Mat3;
const mask = @import("mask.zig");

/// The curves, in the order the parameters and the table hold them.
pub const Curve = enum(u2) { hue, saturation, brightness };

/// Nodes on each curve.
pub const nodes = 6;

/// A node: `value` at hue `at` (degrees), fading to nothing `width / 2` degrees away. Values:
/// degrees of hue turned, a share of chroma added (−1 grey), stops.
pub const Node = struct { at: f32, value: f32 = 0, width: f32 = 60 };

pub const Settings = struct {
    curves: [3][nodes]Node = @splat(@splat(.{ .at = 0 })),

    /// Whether nothing would change.
    pub fn neutral(s: Settings) bool {
        for (s.curves) |c| for (c) |n| if (n.value != 0) return false;
        return true;
    }
};

/// Entries of the table: one per degree.
pub const table_size = 360;

/// The sums are kept within these: a turn past a quarter, or a colour past three times its
/// chroma, is never wanted.
pub const max_turn = 90;
pub const max_gain = 3;
pub const max_stops = 4;

/// How much of node `n` acts at hue `h` (degrees): 1 at its centre, a raised cosine down to 0
/// at half its width on either side, across 0/360.
pub fn bump(n: Node, h: f32) f32 {
    const half = n.width / 2;
    if (!(half > 0)) return 0;
    const d = @abs(@mod(h - n.at + 540, 360) - 180);
    if (d >= half) return 0;
    return 0.5 + 0.5 * @cos(std.math.pi * d / half);
}

/// Curve `c` at hue `h`: its nodes summed, within its limits.
pub fn curveAt(s: Settings, c: Curve, h: f32) f32 {
    var v: f32 = 0;
    for (s.curves[@backingInt(c)]) |n| {
        if (n.value != 0) v += n.value * bump(n, h);
    }
    return switch (c) {
        .hue => std.math.clamp(v, -max_turn, max_turn),
        .saturation => std.math.clamp(v, -1, max_gain - 1),
        .brightness => std.math.clamp(v, -max_stops, max_stops),
    };
}

/// One entry: the turn's cosine and sine, the chroma's factor, the light's factor. Identity:
/// (1, 0, 1, 1).
pub fn entry(s: Settings, h: f32) Pixel {
    const turn = std.math.degreesToRadians(curveAt(s, .hue, h));
    return .{ @cos(turn), @sin(turn), 1 + curveAt(s, .saturation, h), std.math.exp2(curveAt(s, .brightness, h)) };
}

/// The table of `s`, one entry per degree from 0.
pub fn table(s: Settings) [table_size]Pixel {
    var out: [table_size]Pixel = undefined;
    for (&out, 0..) |*e, i| e.* = entry(s, @floatFromInt(i));
    return out;
}

/// Below this chroma (Oklab's) nothing is done; above `grey_full`, everything: greys and their
/// noise keep their colour.
pub const grey_below: f32 = 0.008;
pub const grey_full: f32 = 0.035;

/// How much a colour of chroma `c` takes: 0 for a grey, 1 for a colour.
pub inline fn spared(c: f32) f32 {
    const t = std.math.clamp((c - grey_below) / (grey_full - grey_below), 0, 1);
    return t * t * (3 - 2 * t);
}

const from_lab: Mat3.Kernel = (mask.lab_of_lms.inverse() orelse unreachable).kernel();
const from_lms: Mat3.Kernel = (mask.lms_of_rec2020.inverse() orelse unreachable).kernel();

/// Linear Rec.2020 of Oklab `lab` (L, a, b in the first three lanes).
pub inline fn fromOklab(lab: Pixel) Pixel {
    const root = from_lab.apply(lab);
    return from_lms.apply(root * root * root);
}

/// Pixel `p` (linear Rec.2020) equalized by the table in `t.v` from `base`, the effect weighed
/// by `w` (mask times opacity). The CPU driver and the GPU entry point both call this.
pub inline fn pixel(p: Pixel, t: anytype, base: u32, w: f32) Pixel {
    if (!(w > 0)) return p;
    const lab = mask.oklab(p);
    const a = lab[1];
    const b = lab[2];
    const g = spared(@sqrt(a * a + b * b)) * w;
    if (!(g > 0)) return p;
    const h = mask.angle(b, a);
    var lo: u32 = @intFromFloat(h);
    if (lo > table_size - 1) lo = table_size - 1;
    const f = h - @as(f32, @floatFromInt(lo));
    const hi: u32 = if (lo == table_size - 1) 0 else lo + 1;
    const e = simd.lerp(t.v[base + lo], t.v[base + hi], f);
    if (e[0] == 1 and e[1] == 0 and e[2] == 1 and e[3] == 1) return p;
    // The turn weighed by `g`, kept a turn (cos ≥ 0 within a quarter, so `n` > 0).
    var co = 1 + (e[0] - 1) * g;
    var si = e[1] * g;
    const n = @sqrt(co * co + si * si);
    co /= n;
    si /= n;
    const k = 1 + (e[2] - 1) * g;
    const out = fromOklab(.{ lab[0], k * (co * a - si * b), k * (si * a + co * b), 0 });
    const light = 1 + (e[3] - 1) * g;
    return simd.withAlpha(out * simd.splat(light), p[3]);
}

/// What the GPU entry point receives as push constants.
pub const Push = extern struct {
    count: u32,
    /// The first entry of this stage's table in the tables' buffer.
    base: u32,
    opacity: f32,
    /// 0: no mask, the opacity alone weighs every pixel.
    masked: u32,
};

/// Equalizes `picture` in place by `s`, through `weights` (null: everywhere) at `opacity`.
pub fn apply(io: std.Io, picture: core.Image, weights: ?[]const f32, s: Settings, opacity: f32) error{Canceled}!void {
    if (s.neutral()) return;
    const t = table(s);
    const Ctx = struct {
        picture: core.Image,
        weights: ?[]const f32,
        t: struct { v: *const [table_size]Pixel },
        opacity: f32,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            const wd = c.picture.width;
            for (begin * wd..end * wd) |i| {
                const w = if (c.weights) |m| m[i] * c.opacity else c.opacity;
                c.picture.pixels[i] = pixel(c.picture.pixels[i], c.t, 0, w);
            }
        }
    };
    const ctx: Ctx = .{ .picture = picture, .weights = weights, .t = .{ .v = &t }, .opacity = opacity };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, grain, &ctx, Ctx.band);
}

test {
    _ = @import("tests/colour_equalizer_test.zig");
}
