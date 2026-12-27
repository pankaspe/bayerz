//! Capture sharpening: the blur the lens and the sensor put in every picture, undone by a
//! Richardson-Lucy deconvolution of the luminance with a Gaussian model of it. The colour of
//! each pixel is scaled by how much its luminance changed, so hues stay as they are. Two guards:
//! where the local contrast is below a threshold (flat areas, where only noise would be
//! sharpened) nothing changes, and the result never leaves the range of the pixel's 3 × 3
//! neighbours (no halos). On linear light after input colour; a deconvolution scales with the
//! light, so the result does not depend on the exposure, and the threshold reads the picture as
//! it was before the edit's exposure.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Pixel = core.Pixel;
const simd = core.simd;
const fastmath = core.fastmath;

/// Taps on each side of the Gaussian, at most.
pub const max_radius = 5;
/// Deconvolution steps, at most.
pub const max_iterations = 20;
/// Below this (in pixels of the result) the blur is too small to undo: nothing is done.
pub const min_sigma: f32 = 0.25;
/// The luminance a deconvolution never goes under (it divides by it).
const floor: f32 = 1e-7;
/// Luminance over the strongest colour under which a pixel is left alone, and from which it is
/// sharpened whole. The purest blue of the working space has 0.0593: only colours outside it have
/// less, and next to none divides into anything.
const no_light: f32 = 0.02;
const enough_light: f32 = 0.05;

/// What an instance asks for, in full-size pixels.
pub const Settings = struct {
    /// 0 to 2: how much of the deconvolution's change is kept.
    amount: f32 = 1,
    /// The capture blur's standard deviation, in pixels of the full picture.
    radius: f32 = 0.7,
    /// Local contrast (L* per pixel) under which nothing is sharpened; twice it, all.
    threshold: f32 = 1,
    /// Deconvolution steps, 1 to `max_iterations`: more undo more blur, and sharpen noise more.
    iterations: u32 = 10,
};

/// Rec.2020's luminance weights (the working space).
const luma_weights: Pixel = .{ 0.2627, 0.6780, 0.0593, 0 };

/// Each pass of the chain, one pixel per invocation.
pub const Mode = enum(u32) {
    /// luma = estimate = Y(picture)
    luma,
    /// temp = rows of estimate, blurred
    rows_estimate,
    /// ratio = luma / columns of temp, blurred
    columns_ratio,
    /// temp = rows of ratio, blurred
    rows_ratio,
    /// estimate ×= columns of temp, blurred
    columns_update,
    /// picture scaled by the clamped estimate over the luma, where the contrast and mask allow
    apply,
};

pub const Push = extern struct {
    count: u32,
    width: u32,
    height: u32,
    mode: u32 = 0,
    /// Taps on each side used, ≤ `max_radius`.
    radius: u32,
    /// The Gaussian's weights, centre first (normalised over the taps used).
    w0: f32,
    w1: f32,
    w2: f32,
    w3: f32,
    w4: f32,
    w5: f32,
    amount: f32,
    threshold: f32,
    /// What undoes the edit's exposure, for the threshold.
    prescale: f32,
    opacity: f32,
    /// 0: no mask, the opacity alone.
    masked: u32,
    /// Deconvolution steps.
    iterations: u32,

    /// The passes for `s` on a `width × height` picture at `scale` (its pixels per pixel of the
    /// full picture); null when there is nothing to do.
    pub fn init(s: Settings, width: u32, height: u32, scale: f32, prescale: f32, opacity: f32, masked: bool) ?Push {
        const sigma = s.radius * scale;
        if (!(sigma >= min_sigma) or !(s.amount > 0) or !(opacity > 0)) return null;
        const r: u32 = @intFromFloat(@min(@ceil(3 * sigma), max_radius));
        var w: [max_radius + 1]f64 = @splat(0);
        var sum: f64 = 0;
        for (0..r + 1) |t| {
            const x: f64 = @floatFromInt(t);
            w[t] = @exp(-x * x / (2 * @as(f64, sigma) * sigma));
            sum += if (t == 0) w[t] else 2 * w[t];
        }
        for (&w) |*v| v.* /= sum;
        return .{
            .count = width * height,
            .width = width,
            .height = height,
            .radius = r,
            .w0 = @floatCast(w[0]),
            .w1 = @floatCast(w[1]),
            .w2 = @floatCast(w[2]),
            .w3 = @floatCast(w[3]),
            .w4 = @floatCast(w[4]),
            .w5 = @floatCast(w[5]),
            .amount = s.amount,
            .threshold = s.threshold,
            .prescale = prescale,
            .opacity = opacity,
            .masked = @intFromBool(masked),
            .iterations = std.math.clamp(s.iterations, 1, max_iterations),
        };
    }

    /// This push for `mode`.
    pub fn with(p: Push, mode: Mode) Push {
        var q = p;
        q.mode = @backingInt(mode);
        return q;
    }
};

/// The passes of one sharpening, in the order they run.
pub const Passes = struct {
    modes: [2 + 4 * max_iterations]Mode,
    len: u32,

    pub fn slice(p: *const Passes) []const Mode {
        return p.modes[0..p.len];
    }
};

/// The passes for `push`, in the order they run.
pub fn passes(push: Push) Passes {
    var out: Passes = .{ .modes = undefined, .len = 2 + 4 * push.iterations };
    out.modes[0] = .luma;
    for (0..push.iterations) |k| {
        out.modes[1 + 4 * k ..][0..4].* = .{ .rows_estimate, .columns_ratio, .rows_ratio, .columns_update };
    }
    out.modes[out.len - 1] = .apply;
    return out;
}

inline fn weight(p: anytype, comptime t: u32) f32 {
    return switch (t) {
        1 => p.w1,
        2 => p.w2,
        3 => p.w3,
        4 => p.w4,
        5 => p.w5,
        else => @compileError("no such tap"),
    };
}

/// `src` at pixel `i` (column `x`, row `y`) blurred along its row or its column, the border
/// repeated.
inline fn blurred(p: anytype, src: anytype, i: u32, x: u32, y: u32, comptime columns: bool) f32 {
    const width = p.width;
    const len = if (columns) p.height else width;
    const pos = if (columns) y else x;
    const step: u32 = if (columns) width else 1;
    const r = p.radius;
    var sum = p.w0 * src.v[i];
    inline for (1..max_radius + 1) |t| {
        if (t <= r) {
            const tt: u32 = t;
            // Offsets from `i`, the border repeated.
            const back = @min(tt, pos) * step;
            const ahead = @min(tt, len - 1 - pos) * step;
            sum += weight(p, t) * (src.v[i - back] + src.v[i + ahead]);
        }
    }
    return sum;
}

inline fn lumaOf(p: Pixel) f32 {
    return simd.dot3(p, luma_weights);
}

/// 0 at `a` and below, 1 at `b` and above, smooth between.
inline fn smoothstep(a: f32, b: f32, x: f32) f32 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);
    return t * t * (3 - 2 * t);
}

/// The picture's pixel at `i` of `luma` (column `x`, row `y`) after the deconvolution
/// (`estimate`), weighed by the local contrast and `w` (the mask times the opacity).
inline fn sharpened(p: anytype, picture: Pixel, luma: anytype, estimate: f32, w: f32, i: u32, x: u32, y: u32) Pixel {
    const y0 = lumaOf(picture);
    if (!(y0 > floor)) return picture;
    const width = p.width;
    const height = p.height;
    const left = if (x > 0) i - 1 else i;
    const right = if (x + 1 < width) i + 1 else i;
    const up: u32 = if (y > 0) width else 0;
    const down: u32 = if (y + 1 < height) width else 0;
    // The eight neighbours: top row, then middle, then bottom.
    const n: @Vector(8, f32) = .{
        luma.v[left - up], luma.v[i - up],       luma.v[right - up],
        luma.v[left],      luma.v[right],        luma.v[left + down],
        luma.v[i + down],  luma.v[right + down],
    };
    const centre = luma.v[i];
    const lo = @min(@reduce(.Min, n), centre);
    const hi = @max(@reduce(.Max, n), centre);
    // Their lightness (L* without its offset) and its gradient (Sobel, per pixel).
    const l = fastmath.pow(@max(n * @as(@Vector(8, f32), @splat(p.prescale)), @as(@Vector(8, f32), @splat(floor))), @as(@Vector(8, f32), @splat(1.0 / 3.0))) * @as(@Vector(8, f32), @splat(116));
    const gx = (l[2] + 2 * l[4] + l[7]) - (l[0] + 2 * l[3] + l[5]);
    const gy = (l[5] + 2 * l[6] + l[7]) - (l[0] + 2 * l[1] + l[2]);
    const contrast = @sqrt(gx * gx + gy * gy) * 0.125;
    const t = p.threshold;
    const keep = if (t > 0) smoothstep(t, 2 * t, contrast) else 1;
    const strongest = @max(@max(@abs(picture[0]), @abs(picture[1])), @abs(picture[2]));
    const k = p.amount * keep * w * smoothstep(no_light, enough_light, y0 / strongest);
    const change = std.math.clamp(estimate, lo, hi) / centre - 1;
    const factor = @max(@mulAdd(f32, k, change, 1), 0);
    return simd.withAlpha(picture * simd.splat(factor), picture[3]);
}

/// Pixel `i` (column `x`, row `y`) of one pass (`p` a pointer to a `Push`: on the device the
/// push constants, read field by field); the planes are indexable through `v`.
pub inline fn pixel(p: anytype, picture: anytype, luma: anytype, estimate: anytype, temp: anytype, ratio: anytype, mask: anytype, i: u32, x: u32, y: u32) void {
    switch (@as(Mode, @fromBackingInt(@intCast(p.mode)))) {
        .luma => {
            const l = @max(lumaOf(picture.v[i]), floor);
            luma.v[i] = l;
            estimate.v[i] = l;
        },
        .rows_estimate => temp.v[i] = blurred(p, estimate, i, x, y, false),
        .columns_ratio => ratio.v[i] = luma.v[i] / @max(blurred(p, temp, i, x, y, true), floor),
        .rows_ratio => temp.v[i] = blurred(p, ratio, i, x, y, false),
        .columns_update => estimate.v[i] = estimate.v[i] * blurred(p, temp, i, x, y, true),
        .apply => {
            const w = if (p.masked != 0) mask.v[i] * p.opacity else p.opacity;
            picture.v[i] = sharpened(p, picture.v[i], luma, estimate.v[i], w, i, x, y);
        },
    }
}

// --- The CPU driver -------------------------------------------------------------------------

const Floats = struct { v: []f32 };

/// The CPU works tile by tile, every pass on one tile while it is in the cache: a tile is
/// developed with a margin wide enough that what its edge does not see never reaches it (each
/// blur reaches `radius` further), so the result is the same, to the bit, as whole planes.
/// 192 measured best on a Ryzen 7 5700G (512 KiB of L2 per core): 3.5 times faster than whole
/// planes with the row and column passes in lanes.
const tile = 192;

fn haloOf(push: Push) u32 {
    return 2 * push.iterations * push.radius + 1;
}

const lanes = 8;
const Lanes = @Vector(lanes, f32);

/// `dst` = `src` blurred along the row, the border repeated: `blurred` on a whole row.
fn blurRow(comptime r: u32, w: *const [max_radius + 1]f32, dst: []f32, src: []const f32) void {
    const len: u32 = @intCast(src.len);
    var x: u32 = 0;
    // Near the ends the taps are clamped, one pixel at a time.
    const inner_end = len -| r;
    while (x < @min(r, len)) : (x += 1) dst[x] = edgeTap(r, w, src, x);
    while (x + lanes <= inner_end) : (x += lanes) {
        var sum: Lanes = @as(Lanes, @splat(w[0])) * src[x..][0..lanes].*;
        inline for (1..r + 1) |t| {
            const a: Lanes = src[x - t ..][0..lanes].*;
            const b: Lanes = src[x + t ..][0..lanes].*;
            sum += @as(Lanes, @splat(w[t])) * (a + b);
        }
        dst[x..][0..lanes].* = sum;
    }
    while (x < len) : (x += 1) dst[x] = edgeTap(r, w, src, x);
}

inline fn edgeTap(comptime r: u32, w: *const [max_radius + 1]f32, src: []const f32, x: u32) f32 {
    const last: u32 = @intCast(src.len - 1);
    var sum = w[0] * src[x];
    inline for (1..r + 1) |t| sum += w[t] * (src[x - @min(t, x)] + src[x + @min(t, last - x)]);
    return sum;
}

/// Row `y` of `temp` blurred down its columns: then `ratio` = `luma` / it, or `estimate` ×= it.
fn blurColumns(comptime r: u32, w: *const [max_radius + 1]f32, comptime what: enum { ratio, update }, out: []f32, temp: []const f32, luma: []const f32, width: u32, height: u32, y: u32) void {
    var above: [max_radius][]const f32 = undefined;
    var below: [max_radius][]const f32 = undefined;
    inline for (1..r + 1) |t| {
        above[t - 1] = temp[(y - @min(t, y)) * width ..][0..width];
        below[t - 1] = temp[(y + @min(t, height - 1 - y)) * width ..][0..width];
    }
    const row = temp[y * width ..][0..width];
    const o = out[y * width ..][0..width];
    const l = luma[y * width ..][0..width];
    var x: u32 = 0;
    while (x + lanes <= width) : (x += lanes) {
        var sum: Lanes = @as(Lanes, @splat(w[0])) * row[x..][0..lanes].*;
        inline for (1..r + 1) |t| {
            const a: Lanes = above[t - 1][x..][0..lanes].*;
            const b: Lanes = below[t - 1][x..][0..lanes].*;
            sum += @as(Lanes, @splat(w[t])) * (a + b);
        }
        switch (what) {
            .ratio => o[x..][0..lanes].* = l[x..][0..lanes].* / @max(sum, @as(Lanes, @splat(floor))),
            .update => o[x..][0..lanes].* = o[x..][0..lanes].* * sum,
        }
    }
    while (x < width) : (x += 1) {
        var sum = w[0] * row[x];
        inline for (1..r + 1) |t| sum += w[t] * (above[t - 1][x] + below[t - 1][x]);
        switch (what) {
            .ratio => o[x] = l[x] / @max(sum, floor),
            .update => o[x] = o[x] * sum,
        }
    }
}

/// Sharpens `picture` in place as `s` says, through `mask` (null: everywhere) at `opacity`;
/// `prescale` undoes the edit's exposure for the threshold, `scale` is the picture's pixels per
/// pixel of the full one.
pub fn apply(gpa: Allocator, io: std.Io, picture: core.Image, s: Settings, mask: ?[]const f32, opacity: f32, prescale: f32, scale: f32) (Allocator.Error || error{Canceled})!void {
    const push = Push.init(s, picture.width, picture.height, scale, prescale, opacity, mask != null) orelse return;
    const halo = haloOf(push);
    const span = @min(tile + 2 * halo, @max(picture.width, picture.height));
    const across = std.math.divCeil(u32, picture.width, tile) catch unreachable;
    const down = std.math.divCeil(u32, picture.height, tile) catch unreachable;
    const tiles = across * down;
    const workers = @min(core.parallel.cpuCount(), tiles);
    // The luma of the whole picture first: tiles read it in their margins while others write
    // their pixels.
    const whole = try gpa.alloc(f32, picture.pixels.len);
    defer gpa.free(whole);
    const scratch = try gpa.alloc(f32, workers * 4 * @as(usize, span) * span);
    defer gpa.free(scratch);
    const Ctx = struct {
        push: Push,
        picture: core.Image,
        luma: []f32,
        mask: ?[]const f32,
        scratch: []f32,
        span: u32,
        halo: u32,
        across: u32,
        tiles: u32,
        next: std.atomic.Value(u32) = .init(0),

        fn lumaRows(c: *const @This(), begin: usize, end: usize) void {
            const w = c.picture.width;
            for (begin * w..end * w) |i| c.luma[i] = @max(lumaOf(c.picture.pixels[i]), floor);
        }

        fn worker(c: *@This(), id: usize) void {
            const area = @as(usize, c.span) * c.span;
            const own = c.scratch[id * 4 * area ..][0 .. 4 * area];
            while (true) {
                const t = c.next.fetchAdd(1, .monotonic);
                if (t >= c.tiles) return;
                c.run(t, own);
            }
        }

        fn run(c: *const @This(), t: u32, own: []f32) void {
            const width = c.picture.width;
            const height = c.picture.height;
            const x0 = (t % c.across) * tile;
            const y0 = (t / c.across) * tile;
            const x1 = @min(x0 + tile, width);
            const y1 = @min(y0 + tile, height);
            // The tile with its margin, within the picture.
            const rx = x0 -| c.halo;
            const ry = y0 -| c.halo;
            const rw = @min(x1 + c.halo, width) - rx;
            const rh = @min(y1 + c.halo, height) - ry;
            const n = rw * rh;
            const luma: Floats = .{ .v = own[0..n] };
            const estimate: Floats = .{ .v = own[n..][0..n] };
            const temp: Floats = .{ .v = own[2 * n ..][0..n] };
            const ratio: Floats = .{ .v = own[3 * n ..][0..n] };
            for (0..rh) |y| {
                const from = c.luma[(ry + y) * width + rx ..][0..rw];
                @memcpy(luma.v[y * rw ..][0..rw], from);
                @memcpy(estimate.v[y * rw ..][0..rw], from);
            }
            var local = c.push;
            local.width = rw;
            local.height = rh;
            local.count = n;
            // The passes of `pixel`, on the tile, eight pixels at a time.
            const weights = [_]f32{ local.w0, local.w1, local.w2, local.w3, local.w4, local.w5 };
            switch (local.radius) {
                inline 1...max_radius => |r| for (0..local.iterations) |_| {
                    for (0..rh) |y| blurRow(r, &weights, temp.v[y * rw ..][0..rw], estimate.v[y * rw ..][0..rw]);
                    for (0..rh) |y| blurColumns(r, &weights, .ratio, ratio.v, temp.v, luma.v, rw, rh, @intCast(y));
                    for (0..rh) |y| blurRow(r, &weights, temp.v[y * rw ..][0..rw], ratio.v[y * rw ..][0..rw]);
                    for (0..rh) |y| blurColumns(r, &weights, .update, estimate.v, temp.v, luma.v, rw, rh, @intCast(y));
                },
                else => unreachable, // `Push.init` keeps it within
            }
            for (y0..y1) |gy| for (x0..x1) |gx| {
                const g = gy * width + gx;
                const x: u32 = @intCast(gx - rx);
                const y: u32 = @intCast(gy - ry);
                const i = y * rw + x;
                const w = if (c.mask) |m| m[g] * local.opacity else local.opacity;
                c.picture.pixels[g] = sharpened(&local, c.picture.pixels[g], luma, estimate.v[i], w, i, x, y);
            };
        }
    };
    var ctx: Ctx = .{ .push = push, .picture = picture, .luma = whole, .mask = mask, .scratch = scratch, .span = span, .halo = halo, .across = across, .tiles = tiles };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, grain, &ctx, Ctx.lumaRows);
    try core.parallel.forWorkers(io, workers, &ctx, Ctx.worker);
}

test {
    _ = @import("tests/sharpen_test.zig");
}
