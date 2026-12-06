//! Sharpen: an unsharp mask on the formed picture (after AgX, sRGB-encoded values), on its
//! luminance alone: the change is added to the three channels alike, so edges gain no colour
//! fringes. The detail is split in three scales of the radius (fine: the picture less its blur;
//! medium and coarse: the blur less a wider one), each weighed. Small differences (noise) can be
//! left out (threshold), flat areas spared (edges), and how far a pixel may go beyond its 3 × 3
//! neighbours (the halo) is limited, the light side and the dark side apart.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Pixel = core.Pixel;
const simd = core.simd;

/// Below this (in pixels of the result) a blur is too small to sharpen with: nothing is done.
pub const min_sigma: f32 = 0.25;
/// Taps on each side of a blur, at most (three standard deviations of the widest).
pub const max_taps = 40;

/// What an instance asks for, in full-size pixels.
pub const Settings = struct {
    /// 0 to 5: how much of the detail is added.
    amount: f32 = 1,
    /// The fine scale's blur, in pixels of the full picture; medium is twice it, coarse four
    /// times.
    radius: f32 = 1,
    /// Differences under this (a share of the display's range) are not sharpened.
    threshold: f32 = 0.005,
    /// 0 to 1: how much flat areas are spared: 0 sharpens everywhere, 1 only strong edges.
    edges: f32 = 0,
    /// 0 to 1: how much of a bright overshoot beyond the pixel's neighbours is kept.
    halo_light: f32 = 0.5,
    /// The same for a dark one.
    halo_dark: f32 = 1,
    /// The weight of each scale.
    fine: f32 = 1,
    medium: f32 = 0,
    coarse: f32 = 0,

    /// Whether nothing would change.
    pub fn isNone(s: Settings) bool {
        return !(s.amount > 0) or !(s.fine != 0 or s.medium != 0 or s.coarse != 0);
    }
};

/// Where an exported picture is seen.
pub const Medium = enum { screen, print };
/// How hard it is sharpened for it.
pub const Strength = enum { low, standard, high };

/// Output sharpening for `medium` at `strength`, in the result's own pixels: for a screen the
/// finest detail at the final size; for print (about 300 pixels per inch) a wider radius and
/// more of it, as paper softens what it shows. Halos kept in check on the light side.
pub fn output(medium: Medium, strength: Strength) Settings {
    const amount: [3]f32 = switch (medium) {
        .screen => .{ 0.6, 1.0, 1.6 },
        .print => .{ 1.0, 1.6, 2.4 },
    };
    return .{
        .amount = amount[@backingInt(strength)],
        .radius = switch (medium) {
            .screen => 0.5,
            .print => 1.0,
        },
        .threshold = 0.003,
        .halo_light = 0.5,
        .halo_dark = 1,
    };
}

/// Rec. 709's luminance weights, on the encoded values (sRGB's primaries).
const luma_weights: Pixel = .{ 0.2126, 0.7152, 0.0722, 0 };
/// A gradient (encoded value per pixel) that counts as a strong edge at `edges` 1.
const edge_scale: f32 = 0.06;

/// Each pass, one pixel per invocation.
pub const Mode = enum(u32) {
    /// luma = Y(picture)
    luma,
    /// temp = rows of luma, blurred by the pass's Gaussian
    rows,
    /// blur `scale` = columns of temp, blurred
    columns,
    /// picture += the sharpening, where the mask allows
    apply,
};

pub const Push = extern struct {
    count: u32,
    width: u32,
    height: u32,
    mode: u32 = 0,
    /// The blur of this pass: 0 fine, 1 medium, 2 coarse.
    scale: u32 = 0,
    /// Its taps on each side, its exponent's factor (1 / 2σ²) and what normalises it.
    taps: u32 = 0,
    k: f32 = 0,
    norm: f32 = 0,
    /// Blurs made: 1 to 3 (the widest scale with a weight).
    scales: u32,
    amount: f32,
    threshold: f32,
    edges: f32,
    halo_light: f32,
    halo_dark: f32,
    fine: f32,
    medium: f32,
    coarse: f32,
    opacity: f32,
    /// 0: no mask, the opacity alone.
    masked: u32,
    /// The fine scale's standard deviation in pixels of this picture.
    sigma: f32,

    /// The passes for `s` on a `width × height` picture at `scale` (its pixels per pixel of the
    /// full picture, or 1 for settings meant in its own pixels); null when nothing would change.
    pub fn init(s: Settings, width: u32, height: u32, scale: f32, opacity: f32, masked: bool) ?Push {
        const sigma = s.radius * scale;
        if (!(sigma >= min_sigma) or s.isNone() or !(opacity > 0)) return null;
        const scales: u32 = if (s.coarse != 0) 3 else if (s.medium != 0) 2 else 1;
        return .{
            .count = width * height,
            .width = width,
            .height = height,
            .scales = scales,
            .amount = s.amount,
            .threshold = @max(s.threshold, 0),
            .edges = std.math.clamp(s.edges, 0, 1),
            .halo_light = std.math.clamp(s.halo_light, 0, 1),
            .halo_dark = std.math.clamp(s.halo_dark, 0, 1),
            .fine = s.fine,
            .medium = s.medium,
            .coarse = s.coarse,
            .opacity = opacity,
            .masked = @intFromBool(masked),
            .sigma = sigma,
        };
    }

    /// This push for `mode`, on blur `scale` for the blurring passes.
    pub fn with(p: Push, mode: Mode, scale: u32) Push {
        var q = p;
        q.mode = @backingInt(mode);
        q.scale = scale;
        const g = gaussian(p.sigma * @as(f32, @floatFromInt(@as(u32, 1) << @intCast(scale))));
        q.taps = g.taps;
        q.k = g.k;
        q.norm = g.norm;
        return q;
    }

    /// The passes in the order they run, with the blur each makes.
    pub fn passes(p: Push) Passes {
        var out: Passes = .{ .steps = undefined, .len = 0 };
        out.steps[0] = .{ .mode = .luma, .scale = 0 };
        out.len = 1;
        for (0..p.scales) |k| {
            out.steps[out.len] = .{ .mode = .rows, .scale = @intCast(k) };
            out.steps[out.len + 1] = .{ .mode = .columns, .scale = @intCast(k) };
            out.len += 2;
        }
        out.steps[out.len] = .{ .mode = .apply, .scale = 0 };
        out.len += 1;
        return out;
    }
};

pub const Passes = struct {
    steps: [8]Step,
    len: u32,

    pub const Step = struct { mode: Mode, scale: u32 };

    pub fn slice(p: *const Passes) []const Step {
        return p.steps[0..p.len];
    }
};

const Gaussian = struct { taps: u32, k: f32, norm: f32 };

/// A Gaussian of `sigma` as taps: weight e^(−t²·k)·norm at offset t.
fn gaussian(sigma: f32) Gaussian {
    const taps: u32 = @intFromFloat(std.math.clamp(@ceil(3 * sigma), 1, max_taps));
    const k = 1 / (2 * sigma * sigma);
    var sum: f32 = 1;
    for (1..taps + 1) |t| {
        const x: f32 = @floatFromInt(t);
        sum += 2 * @exp(-x * x * k);
    }
    return .{ .taps = taps, .k = k, .norm = 1 / sum };
}

/// `src` at pixel `i` (column `x`, row `y`) blurred along its row or column by the pass's
/// Gaussian, the border repeated.
inline fn blurred(p: anytype, src: anytype, i: u32, x: u32, y: u32, comptime columns: bool) f32 {
    const len = if (columns) p.height else p.width;
    const pos = if (columns) y else x;
    const step: u32 = if (columns) p.width else 1;
    var sum = src.v[i];
    var t: u32 = 1;
    while (t <= p.taps) : (t += 1) {
        const back = @min(t, pos) * step;
        const ahead = @min(t, len - 1 - pos) * step;
        const tf: f32 = @floatFromInt(t);
        sum += @exp(-tf * tf * p.k) * (src.v[i - back] + src.v[i + ahead]);
    }
    return sum * p.norm;
}

inline fn lumaOf(p: Pixel) f32 {
    return simd.dot3(p, luma_weights);
}

/// 0 at `a` and below, 1 at `b` and above, smooth between.
inline fn smoothstep(a: f32, b: f32, x: f32) f32 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);
    return t * t * (3 - 2 * t);
}

/// The picture's pixel at `i` (column `x`, row `y`) sharpened, weighed by `w` (the mask times
/// the opacity): the planes are indexable through `v`.
inline fn sharpened(p: anytype, picture: Pixel, luma: anytype, b1: anytype, b2: anytype, b3: anytype, w: f32, i: u32, x: u32, y: u32) Pixel {
    const width = p.width;
    const left = if (x > 0) i - 1 else i;
    const right = if (x + 1 < p.width) i + 1 else i;
    const up: u32 = if (y > 0) width else 0;
    const down: u32 = if (y + 1 < p.height) width else 0;
    const l = luma.v[i];
    // The detail of each scale.
    var d = p.fine * (l - b1.v[i]);
    if (p.scales >= 2) d += p.medium * (b1.v[i] - b2.v[i]);
    if (p.scales >= 3) d += p.coarse * (b2.v[i] - b3.v[i]);
    // Small differences left out, softly.
    const t = p.threshold;
    const soft = @max(@abs(d) - t, 0);
    d = if (d < 0) -soft else soft;
    // Flat areas spared: the gradient of the fine blur (Sobel, per pixel).
    var keep: f32 = 1;
    if (p.edges > 0) {
        const gx = (b1.v[right - up] + 2 * b1.v[right] + b1.v[right + down]) - (b1.v[left - up] + 2 * b1.v[left] + b1.v[left + down]);
        const gy = (b1.v[left + down] + 2 * b1.v[i + down] + b1.v[right + down]) - (b1.v[left - up] + 2 * b1.v[i - up] + b1.v[right - up]);
        const g = @sqrt(gx * gx + gy * gy) * 0.125;
        const e = p.edges * edge_scale;
        keep = smoothstep(0.5 * e, 1.5 * e, g);
    }
    var target = l + p.amount * keep * w * d;
    // The halo: how far beyond its neighbours a pixel may go.
    const n: @Vector(8, f32) = .{
        luma.v[left - up], luma.v[i - up],      luma.v[right - up], luma.v[left],
        luma.v[right],     luma.v[left + down], luma.v[i + down],   luma.v[right + down],
    };
    const lo = @min(@reduce(.Min, n), l);
    const hi = @max(@reduce(.Max, n), l);
    if (target > hi) target = hi + (target - hi) * p.halo_light;
    if (target < lo) target = lo - (lo - target) * p.halo_dark;
    const delta = target - l;
    const out = @min(@max(picture + simd.splat(delta), simd.splat(0)), simd.splat(1));
    return simd.withAlpha(out, picture[3]);
}

/// Pixel `i` (column `x`, row `y`) of one pass (`p` a pointer to a `Push`: on the device the
/// push constants, read field by field).
pub inline fn pixel(p: anytype, picture: anytype, luma: anytype, temp: anytype, b1: anytype, b2: anytype, b3: anytype, mask: anytype, i: u32, x: u32, y: u32) void {
    switch (@as(Mode, @fromBackingInt(@intCast(p.mode)))) {
        .luma => luma.v[i] = lumaOf(picture.v[i]),
        .rows => temp.v[i] = blurred(p, luma, i, x, y, false),
        .columns => {
            const v = blurred(p, temp, i, x, y, true);
            switch (p.scale) {
                0 => b1.v[i] = v,
                1 => b2.v[i] = v,
                else => b3.v[i] = v,
            }
        },
        .apply => {
            const w = if (p.masked != 0) mask.v[i] * p.opacity else p.opacity;
            picture.v[i] = sharpened(p, picture.v[i], luma, b1, b2, b3, w, i, x, y);
        },
    }
}

// --- The CPU driver -------------------------------------------------------------------------

const Floats = struct { v: []f32 };
const lanes = 8;
const Lanes = @Vector(lanes, f32);

/// Sharpens `picture` (sRGB-encoded, after AgX) in place as `s` says, through `mask` (null:
/// everywhere) at `opacity`; `scale` is the picture's pixels per pixel of the full one (1 for
/// settings meant in its own pixels, as output sharpening).
pub fn apply(gpa: Allocator, io: std.Io, picture: core.Image, s: Settings, mask: ?[]const f32, opacity: f32, scale: f32) (Allocator.Error || error{Canceled})!void {
    const push = Push.init(s, picture.width, picture.height, scale, opacity, mask != null) orelse return;
    const n = picture.pixels.len;
    const planes = try gpa.alloc(f32, (2 + @as(usize, push.scales)) * n);
    defer gpa.free(planes);
    const luma = planes[0..n];
    const temp = planes[n..][0..n];
    const blurs = planes[2 * n ..];
    const Ctx = struct {
        push: Push,
        picture: core.Image,
        luma: []f32,
        temp: []f32,
        blurs: []f32,
        mask: ?[]const f32,
        weights: [max_taps + 1]f32 = undefined,
        taps: u32 = 0,
        dst: []f32 = &.{},

        fn lumaRows(c: *const @This(), begin: usize, end: usize) void {
            const w = c.picture.width;
            for (begin * w..end * w) |i| c.luma[i] = lumaOf(c.picture.pixels[i]);
        }

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            const w = c.picture.width;
            for (begin..end) |y| blurRow(c.weights[0 .. c.taps + 1], c.temp[y * w ..][0..w], c.luma[y * w ..][0..w]);
        }

        fn columns(c: *const @This(), begin: usize, end: usize) void {
            for (begin..end) |y| blurColumn(c.weights[0 .. c.taps + 1], c.dst, c.temp, c.picture.width, c.picture.height, @intCast(y));
        }

        fn applyRows(c: *const @This(), begin: usize, end: usize) void {
            const n_ = c.luma.len;
            const p = &c.push;
            const b1: Floats = .{ .v = c.blurs[0..n_] };
            const b2: Floats = .{ .v = if (p.scales >= 2) c.blurs[n_..][0..n_] else b1.v };
            const b3: Floats = .{ .v = if (p.scales >= 3) c.blurs[2 * n_ ..][0..n_] else b1.v };
            const w = c.picture.width;
            for (begin..end) |y| for (0..w) |x| {
                const i: u32 = @intCast(y * w + x);
                const m = if (c.mask) |mk| mk[i] * p.opacity else p.opacity;
                c.picture.pixels[i] = sharpened(p, c.picture.pixels[i], Floats{ .v = c.luma }, b1, b2, b3, m, i, @intCast(x), @intCast(y));
            };
        }
    };
    var ctx: Ctx = .{ .push = push, .picture = picture, .luma = luma, .temp = temp, .blurs = blurs, .mask = mask };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, grain, &ctx, Ctx.lumaRows);
    for (0..push.scales) |k| {
        const q = push.with(.rows, @intCast(k));
        ctx.taps = q.taps;
        ctx.weights[0] = q.norm;
        for (1..q.taps + 1) |t| {
            const tf: f32 = @floatFromInt(t);
            ctx.weights[t] = @exp(-tf * tf * q.k) * q.norm;
        }
        ctx.dst = blurs[k * n ..][0..n];
        try core.parallel.forRange(io, picture.height, grain, &ctx, Ctx.rows);
        try core.parallel.forRange(io, picture.height, grain, &ctx, Ctx.columns);
    }
    try core.parallel.forRange(io, picture.height, grain, &ctx, Ctx.applyRows);
}

/// `dst` = `src` blurred along the row by `w` (centre first), the border repeated.
fn blurRow(w: []const f32, dst: []f32, src: []const f32) void {
    const len: u32 = @intCast(src.len);
    const r: u32 = @intCast(w.len - 1);
    var x: u32 = 0;
    const inner_end = len -| r;
    while (x < @min(r, len)) : (x += 1) dst[x] = edgeTap(w, src, x);
    while (x + lanes <= inner_end) : (x += lanes) {
        var sum: Lanes = @as(Lanes, @splat(w[0])) * src[x..][0..lanes].*;
        for (1..r + 1) |t| {
            const a: Lanes = src[x - t ..][0..lanes].*;
            const b: Lanes = src[x + t ..][0..lanes].*;
            sum += @as(Lanes, @splat(w[t])) * (a + b);
        }
        dst[x..][0..lanes].* = sum;
    }
    while (x < len) : (x += 1) dst[x] = edgeTap(w, src, x);
}

fn edgeTap(w: []const f32, src: []const f32, x: u32) f32 {
    const last: u32 = @intCast(src.len - 1);
    var sum = w[0] * src[x];
    for (1..w.len) |tt| {
        const t: u32 = @intCast(tt);
        sum += w[t] * (src[x - @min(t, x)] + src[x + @min(t, last - x)]);
    }
    return sum;
}

/// Row `y` of `dst` = `src` blurred down its columns by `w`, the border repeated.
fn blurColumn(w: []const f32, dst: []f32, src: []const f32, width: u32, height: u32, y: u32) void {
    const o = dst[y * width ..][0..width];
    const row = src[y * width ..][0..width];
    var x: u32 = 0;
    while (x + lanes <= width) : (x += lanes) o[x..][0..lanes].* = @as(Lanes, @splat(w[0])) * row[x..][0..lanes].*;
    while (x < width) : (x += 1) o[x] = w[0] * row[x];
    for (1..w.len) |tt| {
        const t: u32 = @intCast(tt);
        const above = src[(y - @min(t, y)) * width ..][0..width];
        const below = src[(y + @min(t, height - 1 - y)) * width ..][0..width];
        const wt: Lanes = @splat(w[t]);
        x = 0;
        while (x + lanes <= width) : (x += lanes) {
            const a: Lanes = above[x..][0..lanes].*;
            const b: Lanes = below[x..][0..lanes].*;
            o[x..][0..lanes].* = o[x..][0..lanes].* + wt * (a + b);
        }
        while (x < width) : (x += 1) o[x] += w[t] * (above[x] + below[x]);
    }
}

test {
    _ = @import("tests/unsharp_test.zig");
}
