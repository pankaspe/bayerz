//! Black and white, in two stages of one module.
//!
//! The mix, on the scene's linear light before the colour grading and AgX: a grey from the red,
//! green and blue weighed as a lens filter would (normalised, so a grey keeps its light), then
//! lightened or darkened by its colour: eight hues each given stops, read on Oklab's hue (Björn
//! Ottosson's Oklab, public domain) and eased from one to the next; greys and dull colours take
//! less of them, as the colour equalizer spares them.
//!
//! The finish, on the formed picture (sRGB-encoded, 0 to 1) after AgX: a contrast curve about
//! the middle, a fade (blacks lifted, a matte print), a toning (a tint in the shadows and one in
//! the highlights, none in pure black and white) and a grain (`grain.zig`).
//!
//! A mask and an opacity weigh each stage; the finish uses the mask the mix read.

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;
const mask = @import("mask.zig");
const grain = @import("grain.zig");

/// A lens filter: which colours of light pass most.
pub const Filter = enum(u8) { none, yellow, orange, red, green, blue };

/// The red, green and blue weights of each filter (linear Rec.2020; normalised when used).
/// None: Rec.2020's luminance.
pub const filter_weights = [_][3]f32{
    .{ 0.2627, 0.6780, 0.0593 },
    .{ 0.42, 0.56, 0.02 },
    .{ 0.60, 0.39, 0.01 },
    .{ 0.85, 0.15, 0.0 },
    .{ 0.18, 0.78, 0.04 },
    .{ 0.12, 0.40, 0.48 },
};

/// The eight colours a mix lightens or darkens, in this order.
pub const Colour = enum(u3) { red, orange, yellow, green, aqua, blue, purple, magenta };

/// Each colour's hue, Oklab's degrees (the colour equalizer's and the masks' scale).
pub const hues = [8]f32{ 25, 60, 95, 145, 200, 260, 295, 330 };

/// The most stops a colour is lightened or darkened by.
pub const max_stops: f32 = 2;

/// Below this chroma (Oklab's) a colour takes nothing of its hue's stops; above `colourful_full`,
/// all.
pub const colourful_below: f32 = 0.01;
pub const colourful_full: f32 = 0.09;

pub const Mix = struct {
    /// Red, green and blue weights, before they are normalised.
    weights: [3]f32 = filter_weights[0],
    /// Stops for each `Colour`.
    colours: [8]f32 = @splat(0),

    /// The weights summing to one (Rec.2020's luminance when they sum to nothing).
    pub fn normalised(m: Mix) [3]f32 {
        const w: [3]f32 = .{ @max(m.weights[0], 0), @max(m.weights[1], 0), @max(m.weights[2], 0) };
        const sum = w[0] + w[1] + w[2];
        if (!(sum > 1e-6)) return filter_weights[0];
        return .{ w[0] / sum, w[1] / sum, w[2] / sum };
    }

    /// Whether any colour is lightened or darkened.
    pub fn coloured(m: Mix) bool {
        for (m.colours) |c| if (c != 0) return true;
        return false;
    }
};

/// What the mix's pixels receive (push constants on the device; read through a pointer).
pub const MixPush = extern struct {
    count: u32 = 0,
    masked: u32 = 0,
    opacity: f32 = 1,
    /// 0: no colour moved, the hue is not read.
    coloured: u32 = 0,
    wr: f32,
    wg: f32,
    wb: f32,
    red: f32,
    orange: f32,
    yellow: f32,
    green: f32,
    aqua: f32,
    blue: f32,
    purple: f32,
    magenta: f32,

    pub fn of(m: Mix, count: u32, opacity: f32, masked: bool) MixPush {
        const w = m.normalised();
        var q: MixPush = .{ .count = count, .masked = @intFromBool(masked), .opacity = opacity, .coloured = @intFromBool(m.coloured()), .wr = w[0], .wg = w[1], .wb = w[2], .red = 0, .orange = 0, .yellow = 0, .green = 0, .aqua = 0, .blue = 0, .purple = 0, .magenta = 0 };
        inline for (comptime std.enums.values(Colour)) |c| {
            @field(q, @tagName(c)) = std.math.clamp(m.colours[@backingInt(c)], -max_stops, max_stops);
        }
        return q;
    }
};

/// How much of colour `k`'s stops a hue `h` (degrees) takes: 1 at its hue, eased (a raised
/// cosine) to 0 at its neighbours' hues; the eight always sum to one.
pub inline fn share(comptime k: usize, h: f32) f32 {
    const here = hues[k];
    const before = if (k == 0) hues[7] - 360 else hues[k - 1];
    const after = if (k == 7) hues[0] + 360 else hues[k + 1];
    // `h` brought within (before, before + 360].
    var x = h;
    if (x <= before) x += 360;
    if (x > before + 360) x -= 360;
    if (x <= here) {
        const t = (x - before) / (here - before);
        return 0.5 - 0.5 * @cos(std.math.pi * t);
    }
    if (x < after) {
        const t = (x - here) / (after - here);
        return 0.5 + 0.5 * @cos(std.math.pi * t);
    }
    return 0;
}

/// The stops hue `h` takes from the colours of `q`.
pub inline fn stopsAt(q: anytype, h: f32) f32 {
    var s: f32 = 0;
    inline for (comptime std.enums.values(Colour), 0..) |c, k| {
        const v = @field(q, @tagName(c));
        if (v != 0) s += v * share(k, h);
    }
    return s;
}

/// How much a colour of chroma `c` takes of its hue's stops.
pub inline fn colourful(c: f32) f32 {
    const t = std.math.clamp((c - colourful_below) / (colourful_full - colourful_below), 0, 1);
    return t * t * (3 - 2 * t);
}

/// Pixel `p` (linear Rec.2020) made grey by `q` (a `MixPush`), mixed with itself by `w`.
pub inline fn mixPixel(p: Pixel, q: anytype, w: f32) Pixel {
    if (!(w > 0)) return p;
    var y = q.wr * p[0] + q.wg * p[1] + q.wb * p[2];
    if (q.coloured != 0) {
        const lab = mask.oklab(p);
        const k = colourful(@sqrt(lab[1] * lab[1] + lab[2] * lab[2]));
        if (k > 0) y *= std.math.exp2(k * stopsAt(q, mask.angle(lab[2], lab[1])));
    }
    const grey = simd.splat(@max(y, 0));
    return simd.withAlpha(p + (grey - p) * simd.splat(w), p[3]);
}

/// A toning: a tint for the shadows and one for the highlights.
pub const Toning = enum(u8) { none, sepia, warm, selenium, cool };

/// Each toning's tints at full strength, sRGB-encoded offsets: shadows, then highlights.
pub const tints = [_][2][3]f32{
    .{ .{ 0, 0, 0 }, .{ 0, 0, 0 } },
    .{ .{ 0.09, 0.035, -0.07 }, .{ 0.06, 0.03, -0.05 } },
    .{ .{ 0.05, 0.02, -0.04 }, .{ 0.04, 0.02, -0.035 } },
    .{ .{ 0.03, -0.025, 0.035 }, .{ 0.01, 0, -0.01 } },
    .{ .{ -0.035, 0.005, 0.06 }, .{ -0.02, 0, 0.03 } },
};

pub const Finish = struct {
    /// −1 to 1: an S curve about the middle, or the reverse.
    contrast: f32 = 0,
    /// 0 to 1: blacks lifted, whites a little lowered.
    fade: f32 = 0,
    toning: Toning = .none,
    /// 0 to 1.
    toning_strength: f32 = 0.5,
    /// 0 to 1, and its size in pixels of the photo at full size.
    grain: f32 = 0,
    grain_size: f32 = 1.5,

    pub fn neutral(f: Finish) bool {
        return f.contrast == 0 and f.fade == 0 and (f.toning == .none or f.toning_strength == 0) and f.grain == 0;
    }
};

/// The most a fade lifts black to, and how much of that it lowers white by.
pub const max_fade: f32 = 0.2;
pub const fade_white: f32 = 0.25;

/// What the finish's pixels receive.
pub const FinishPush = extern struct {
    count: u32 = 0,
    width: u32 = 1,
    masked: u32 = 0,
    opacity: f32 = 1,
    contrast: f32 = 0,
    /// The value black becomes, and the span from it to white's.
    black: f32 = 0,
    span: f32 = 1,
    sr: f32 = 0,
    sg: f32 = 0,
    sb: f32 = 0,
    hr: f32 = 0,
    hg: f32 = 0,
    hb: f32 = 0,
    /// The grain (`grain.Placed`).
    a0: f32 = 0,
    a1: f32 = 0,
    a2: f32 = 0,
    a3: f32 = 0,
    a4: f32 = 0,
    a5: f32 = 0,
    coarse: f32 = 0,
    fine: f32 = 0,

    /// The push constants of `f` for a picture `width` wide of `count` pixels, placed by `m`
    /// (`mask.Place.m`) at `scale`.
    pub fn of(f: Finish, count: u32, width: u32, m: [6]f64, scale: f32, opacity: f32, masked: bool) FinishPush {
        const fade = std.math.clamp(f.fade, 0, 1) * max_fade;
        const t = tints[@backingInt(f.toning)];
        const k = std.math.clamp(f.toning_strength, 0, 1);
        const g = grain.Placed.of(f.grain, f.grain_size, m, scale);
        return .{
            .count = count,
            .width = @max(width, 1),
            .masked = @intFromBool(masked),
            .opacity = opacity,
            .contrast = std.math.clamp(f.contrast, -1, 1),
            .black = fade,
            .span = 1 - fade - fade * fade_white,
            .sr = t[0][0] * k,
            .sg = t[0][1] * k,
            .sb = t[0][2] * k,
            .hr = t[1][0] * k,
            .hg = t[1][1] * k,
            .hb = t[1][2] * k,
            .a0 = g.a[0],
            .a1 = g.a[1],
            .a2 = g.a[2],
            .a3 = g.a[3],
            .a4 = g.a[4],
            .a5 = g.a[5],
            .coarse = g.coarse,
            .fine = g.fine,
        };
    }
};

/// The contrast curve at `v` (0 to 1) by `a` (−1 to 1): towards a smoothstep, or away from it.
pub inline fn curve(v: f32, a: f32) f32 {
    const x = std.math.clamp(v, 0, 1);
    return x + a * (x * x * (3 - 2 * x) - x);
}

/// Pixel `i` (`p`, sRGB-encoded) finished by `q` (a `FinishPush`), mixed with itself by `w`.
pub inline fn finishPixel(p: Pixel, q: anytype, i: u32, w: f32) Pixel {
    if (!(w > 0)) return p;
    const a = q.contrast;
    var out: Pixel = .{ curve(p[0], a), curve(p[1], a), curve(p[2], a), 0 };
    out = simd.splat(q.black) + out * simd.splat(q.span);
    const l = (out[0] + out[1] + out[2]) / 3;
    const ls = std.math.clamp(l, 0, 1);
    // Shadows' tint peaks a third of the way up, highlights' two thirds; none at 0 and 1.
    const ws = 6.75 * ls * (1 - ls) * (1 - ls);
    const wh = 6.75 * ls * ls * (1 - ls);
    out += Pixel{ ws * q.sr + wh * q.hr, ws * q.sg + wh * q.hg, ws * q.sb + wh * q.hb, 0 };
    if (q.coarse != 0 or q.fine != 0) {
        const width = q.width;
        const fx: f32 = @floatFromInt(i % width);
        const fy: f32 = @floatFromInt(i / width);
        const n = grain.at(fx, fy, q.a0, q.a1, q.a2, q.a3, q.a4, q.a5, q.coarse, q.fine) * grain.tonal(l);
        out += simd.splat(n);
    }
    out = simd.clamp(out, 0, 1);
    return simd.withAlpha(p + (out - p) * simd.splat(w), p[3]);
}

/// `picture` (linear Rec.2020) mixed to grey in place, through `weights` (null: everywhere) at
/// `opacity`.
pub fn mix(io: std.Io, picture: core.Image, weights: ?[]const f32, m: Mix, opacity: f32) error{Canceled}!void {
    const Ctx = struct {
        picture: core.Image,
        weights: ?[]const f32,
        q: MixPush,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            const wd = c.picture.width;
            for (begin * wd..end * wd) |i| {
                const w = if (c.weights) |mk| mk[i] * c.q.opacity else c.q.opacity;
                c.picture.pixels[i] = mixPixel(c.picture.pixels[i], &c.q, w);
            }
        }
    };
    const ctx: Ctx = .{ .picture = picture, .weights = weights, .q = .of(m, 0, opacity, weights != null) };
    const g = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, g, &ctx, Ctx.band);
}

/// `picture` (sRGB-encoded, placed by `place`) finished in place, through `weights` (null:
/// everywhere) at `opacity`.
pub fn finish(io: std.Io, picture: core.Image, weights: ?[]const f32, f: Finish, opacity: f32, place: mask.Place) error{Canceled}!void {
    if (f.neutral() or picture.width == 0) return;
    const Ctx = struct {
        picture: core.Image,
        weights: ?[]const f32,
        q: FinishPush,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            const wd = c.picture.width;
            for (begin * wd..end * wd) |i| {
                const w = if (c.weights) |mk| mk[i] * c.q.opacity else c.q.opacity;
                c.picture.pixels[i] = finishPixel(c.picture.pixels[i], &c.q, @intCast(i), w);
            }
        }
    };
    const count: u32 = @intCast(picture.pixels.len);
    const ctx: Ctx = .{ .picture = picture, .weights = weights, .q = .of(f, count, @intCast(picture.width), place.m, place.scale, opacity, weights != null) };
    const g = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, g, &ctx, Ctx.band);
}

test {
    _ = @import("tests/black_white_test.zig");
}
