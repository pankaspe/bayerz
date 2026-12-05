//! Denoise: the sensor's noise taken out of the balanced mosaic, before the demosaic can turn
//! it into colour mazes.
//!
//! The noise of a raw sample grows with its light: variance a·x + b (photon noise and read
//! noise). `readModel` reads a and b from the photo itself: the flattest blocks at each level of
//! light show the noise alone. Then two non-local passes, on sites of one colour 2 × 2 cells
//! apart (so a patch always lines up with the same pattern): a pilot, the mean of sites whose
//! neighbourhoods look alike, weighed by how alike (distances read in units of the noise
//! expected there); then a Wiener step, its neighbours weighed on the pilot (far less noisy)
//! and each site shrunk towards their mean as much as the pilot's spread there is not signal
//! (as NL-Bayes's second step: the signal read on the pilot, so a site's own noise never
//! passes for detail). The same is done at half the size, where the noise is half and a search
//! reaches twice as far, and its change of the low frequencies taken: no blotches left. A
//! little of the luminance noise is put back last (grain), so fine texture never turns to
//! plastic.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const prepare = @import("prepare.zig");
const white_balance = @import("white_balance.zig");
const Allocator = std.mem.Allocator;
const Mosaic = prepare.Mosaic;

/// The noise of a sensor's samples, normalised (0 black, 1 white) before the white balance:
/// variance `a·x + b` at light `x`.
pub const Model = struct {
    a: f32,
    b: f32,

    /// The standard deviation at light `x`.
    pub fn sigma(m: Model, x: f32) f32 {
        return @sqrt(@max(m.a * x + m.b, 0));
    }
};

/// What an instance asks for.
pub const Settings = struct {
    /// 1: the noise the model says taken out; 2: as if it were twice as strong.
    strength: f32 = 1,
    /// 0 to 1: how much of the luminance noise is put back.
    grain: f32 = 0.15,
};

/// Cells (2 × 2 sites) searched on each side of a site.
pub const search = 5;
/// Sites on each side of a patch's centre (3 × 3 sites: every colour of the pattern).
pub const patch = 1;
/// How far a non-local pass reads, in sites.
const pass_reach = 2 * search + patch;
/// How far one level's estimate reads, in its sites.
const level_reach = 4 + 2 * pass_reach;
/// How far a site's result reads, in sites, through all the passes: what a part developed
/// alone needs around it to be the same as in the whole picture (the half-size level's reach,
/// in full-size sites, and its blocks of 4 × 4).
pub const reach = 2 * (level_reach + 2) + 8;
/// Below this size (either side) a level is not denoised: no room to search.
pub const min_size = 4 * pass_reach;

/// The width of the pilot's weights: a patch distance this far above the noise's own weighs
/// 1 / e (measured on the OM-1's ISO series: flat between 0.3 and 0.5).
const pilot_h: f32 = 0.4;
/// The same for the Wiener step's, read on the pilot.
const wiener_h: f32 = 0.35;

/// Each pass of the chain, one site per invocation. The planes are named `a`, `b`, `c`, `d`
/// as a pass binds them.
pub const Mode = enum(u32) {
    /// b = 1 / (2 σ²) at the light around a site of a (the mosaic)
    variance,
    /// c = non-local mean of a, weighed on a in units of b
    pilot,
    /// d = Wiener step on a, weighed on the pilot c
    wiener,
    /// c = d plus a share of the luminance of a − d (grain)
    grain,
    /// b (half size) = a at half the size, one invocation per site of b
    down,
    /// a += b − c (half size), interpolated
    up,
};

pub const Push = extern struct {
    /// The sites a pass runs over.
    count: u32,
    /// The level's size (the full one's for `down` and `up`).
    width: u32,
    height: u32,
    mode: u32 = 0,
    /// The colour of the 2 × 2 cell's sites, row by row, a byte each (0 red, 1 green, 2 blue).
    colors: u32,
    /// The same at half the size, whose cells line up with the sensor's 4 × 4 blocks.
    half_colors: u32,
    /// The half size, and where the full level's first site is in its first block.
    half_width: u32,
    half_height: u32,
    ox: u32,
    oy: u32,
    /// Per colour, the variance's slope and floor after the white balance, times the strength
    /// squared.
    slope_r: f32,
    slope_g: f32,
    slope_b: f32,
    floor_r: f32,
    floor_g: f32,
    floor_b: f32,
    /// −1 / (h² ln 2) of the pilot's and of the Wiener step's weights.
    pilot_k: f32,
    wiener_k: f32,
    grain: f32,

    /// The passes for `s` on a `width × height` mosaic with pattern `cfa` (Bayer) whose first
    /// site is (`x`, `y`) of the sensor, balanced by `m`, with noise `model`; null when there is
    /// nothing to do.
    pub fn init(model: Model, m: white_balance.Multipliers, cfa: raw.SensorImage.Cfa, s: Settings, width: u32, height: u32, x: u32, y: u32) ?Push {
        if (!(s.strength > 0) or width < min_size or height < min_size) return null;
        if (!(model.a >= 0 and model.b >= 0 and model.a + model.b > 0)) return null;
        if (!(std.math.isFinite(model.a) and std.math.isFinite(model.b) and std.math.isFinite(s.strength))) return null;
        const ox = x % 4;
        const oy = y % 4;
        const s2 = s.strength * s.strength;
        return .{
            .count = width * height,
            .width = width,
            .height = height,
            .colors = colorsOf(cfa),
            .half_colors = colorsOf(cfa.shifted(ox, oy)),
            .half_width = 2 * ((width + ox + 3) / 4),
            .half_height = 2 * ((height + oy + 3) / 4),
            .ox = ox,
            .oy = oy,
            .slope_r = m.rgb[0] * model.a * s2,
            .slope_g = m.rgb[1] * model.a * s2,
            .slope_b = m.rgb[2] * model.a * s2,
            .floor_r = m.rgb[0] * m.rgb[0] * model.b * s2,
            .floor_g = m.rgb[1] * m.rgb[1] * model.b * s2,
            .floor_b = m.rgb[2] * m.rgb[2] * model.b * s2,
            .pilot_k = -1 / (pilot_h * std.math.ln2),
            .wiener_k = -1 / (wiener_h * std.math.ln2),
            .grain = std.math.clamp(s.grain, 0, 1),
        };
    }

    /// The level at half the size: its sites the mean of four, their noise a quarter. Null
    /// when it is too small to denoise.
    pub fn half(p: Push) ?Push {
        if (p.half_width < min_size or p.half_height < min_size) return null;
        var q = p;
        q.width = p.half_width;
        q.height = p.half_height;
        q.count = q.width * q.height;
        q.colors = p.half_colors;
        q.slope_r = p.slope_r / 4;
        q.slope_g = p.slope_g / 4;
        q.slope_b = p.slope_b / 4;
        q.floor_r = p.floor_r / 4;
        q.floor_g = p.floor_g / 4;
        q.floor_b = p.floor_b / 4;
        return q;
    }

    /// This push for `mode`, its count the sites that pass runs over.
    pub fn with(p: Push, mode: Mode) Push {
        var q = p;
        q.mode = @backingInt(mode);
        q.count = if (mode == .down) p.half_width * p.half_height else p.width * p.height;
        return q;
    }
};

fn colorsOf(cfa: raw.SensorImage.Cfa) u32 {
    var colors: u32 = 0;
    for (0..4) |k| colors |= @as(u32, cfa.at(@intCast(k % 2), @intCast(k / 2))) << @intCast(8 * k);
    return colors;
}

/// `v` mirrored into [0, `n`) about the first and last site: the pattern's parity is kept.
inline fn mirror(v: i32, n: i32) i32 {
    var r = v;
    if (r < 0) r = -r;
    if (r >= n) r = 2 * (n - 1) - r;
    // Branches, not `@max` with 0: that narrows to u31, which the GPU target mistypes.
    if (r >= n) r = n - 1;
    if (r < 0) r = 0;
    return r;
}

/// `buf` at (`x`, `y`), mirrored at the borders when `edge`.
inline fn read(p: anytype, buf: anytype, x: i32, y: i32, comptime edge: bool) f32 {
    const w: i32 = @bitCast(p.width);
    if (edge) {
        const h: i32 = @bitCast(p.height);
        const i: u32 = @bitCast(mirror(y, h) * w + mirror(x, w));
        return buf.v[i];
    }
    const i: u32 = @bitCast(y * w + x);
    return buf.v[i];
}

/// The variance of the noise at light `level` of colour `color`, after the strength.
inline fn varianceOf(p: anytype, color: u32, level: f32) f32 {
    const l = @max(level, 0);
    if (color == 0) return @mulAdd(f32, p.slope_r, l, p.floor_r);
    if (color == 2) return @mulAdd(f32, p.slope_b, l, p.floor_b);
    return @mulAdd(f32, p.slope_g, l, p.floor_g);
}

inline fn colorAt(p: anytype, x: i32, y: i32) u32 {
    const k: u32 = @bitCast((x & 1) + 2 * (y & 1));
    return (p.colors >> @intCast(8 * k)) & 0xff;
}

/// Sites in a patch.
const taps = (2 * patch + 1) * (2 * patch + 1);
const Patch = [taps]f32;

/// The patch of `buf` around (`x`, `y`), row by row.
inline fn patchOf(p: anytype, buf: anytype, x: i32, y: i32, comptime edge: bool) Patch {
    var out: Patch = undefined;
    inline for (0..2 * patch + 1) |jy| inline for (0..2 * patch + 1) |jx| {
        out[jy * (2 * patch + 1) + jx] = read(p, buf, x + @as(i32, jx) - patch, y + @as(i32, jy) - patch, edge);
    };
    return out;
}

/// The mean squared difference of patch `centre` and the patch of `buf` around (`x`, `y`), each
/// site's in units of its noise (`scale`: 1 / (2 σ²) over the taps): 1 for two patches of the
/// same light. Also the other patch's centre, which the callers read next.
inline fn distanceTo(p: anytype, centre: Patch, scale: Patch, buf: anytype, x: i32, y: i32, comptime edge: bool) [2]f32 {
    var d: f32 = 0;
    var mid: f32 = 0;
    inline for (0..2 * patch + 1) |jy| inline for (0..2 * patch + 1) |jx| {
        const k = jy * (2 * patch + 1) + jx;
        const v = read(p, buf, x + @as(i32, jx) - patch, y + @as(i32, jy) - patch, edge);
        if (k == taps / 2) mid = v;
        const t = centre[k] - v;
        d = @mulAdd(f32, t * t, scale[k], d);
    };
    return .{ d, mid };
}

/// The patch of `vinv` around (`x`, `y`) over the taps: what `distanceTo` scales by.
inline fn scaleOf(p: anytype, vinv: anytype, x: i32, y: i32, comptime edge: bool) Patch {
    var s = patchOf(p, vinv, x, y, edge);
    inline for (&s) |*v| v.* *= 1.0 / @as(f32, taps);
    return s;
}

/// `exp(−max(d, 0) / h)` with `k` = −1 / (h ln 2).
inline fn weightOf(d: f32, k: f32) f32 {
    return @exp2(@max(d, 0) * k);
}

inline fn varianceAt(p: anytype, x: anytype, cx: i32, cy: i32, comptime edge: bool) f32 {
    // The local light: the mean of the colour's 5 × 5 sites around (fewer would let the noise
    // of a dark area read as no light, hence no noise).
    var sum: f32 = 0;
    var jy: i32 = -4;
    while (jy <= 4) : (jy += 2) {
        var jx: i32 = -4;
        while (jx <= 4) : (jx += 2) sum += read(p, x, cx + jx, cy + jy, edge);
    }
    const v = varianceOf(p, colorAt(p, cx, cy), sum * (1.0 / 25.0));
    return 0.5 / @max(v, 1e-12);
}

inline fn pilotAt(p: anytype, x: anytype, vinv: anytype, cx: i32, cy: i32, comptime edge: bool) f32 {
    const centre = patchOf(p, x, cx, cy, edge);
    const scale = scaleOf(p, vinv, cx, cy, edge);
    var sum: f32 = 0;
    var wsum: f32 = 0;
    var wmax: f32 = 0;
    const k = p.pilot_k;
    var v: i32 = -search;
    while (v <= search) : (v += 1) {
        var u: i32 = -search;
        while (u <= search) : (u += 1) {
            if (u == 0 and v == 0) continue;
            const d = distanceTo(p, centre, scale, x, cx + 2 * u, cy + 2 * v, edge);
            const w = weightOf(d[0] - 1, k);
            sum = @mulAdd(f32, w, d[1], sum);
            wsum += w;
            wmax = @max(wmax, w);
        }
    }
    // The site itself counts as much as its likest neighbour.
    const c = @max(wmax, 1e-3);
    return (sum + c * centre[taps / 2]) / (wsum + c);
}

inline fn wienerAt(p: anytype, x: anytype, vinv: anytype, pilot: anytype, cx: i32, cy: i32, comptime edge: bool) f32 {
    const centre = read(p, x, cx, cy, edge);
    const guide = patchOf(p, pilot, cx, cy, edge);
    const scale = scaleOf(p, vinv, cx, cy, edge);
    // Sums of the weights, of the differences to the centre, and of the pilot's differences
    // to its centre and their squares.
    var sw: f32 = 1;
    var st: f32 = 0;
    var sp: f32 = 0;
    var spp: f32 = 0;
    const k = p.wiener_k;
    var v: i32 = -search;
    while (v <= search) : (v += 1) {
        var u: i32 = -search;
        while (u <= search) : (u += 1) {
            if (u == 0 and v == 0) continue;
            const d = distanceTo(p, guide, scale, pilot, cx + 2 * u, cy + 2 * v, edge);
            const w = weightOf(d[0], k);
            const t = read(p, x, cx + 2 * u, cy + 2 * v, edge) - centre;
            const q = d[1] - guide[taps / 2];
            sw += w;
            st = @mulAdd(f32, w, t, st);
            sp = @mulAdd(f32, w, q, sp);
            spp = @mulAdd(f32, w * q, q, spp);
        }
    }
    const mean_t = st / sw;
    const mean_q = sp / sw;
    // The signal's variance read on the pilot, whose noise is mostly gone: the noisy centre's
    // own noise never passes for signal.
    const signal = @max(spp / sw - mean_q * mean_q, 0);
    const noise = 0.5 / read(p, vinv, cx, cy, edge);
    // centre + (mean − centre) · noise / (signal + noise)
    return centre + mean_t * (noise / (signal + noise));
}

inline fn grainAt(p: anytype, x: anytype, estimate: anytype, cx: i32, cy: i32, comptime edge: bool) f32 {
    // The removed noise's luminance: a 1 2 1 filter both ways weighs the pattern's colours
    // 1 : 2 : 1 around any site.
    const kw = [3]f32{ 1, 2, 1 };
    var sum: f32 = 0;
    inline for (0..3) |jy| inline for (0..3) |jx| {
        const sx = cx + @as(i32, jx) - 1;
        const sy = cy + @as(i32, jy) - 1;
        sum += kw[jx] * kw[jy] * (read(p, x, sx, sy, edge) - read(p, estimate, sx, sy, edge));
    };
    return @mulAdd(f32, p.grain * (1.0 / 16.0), sum, read(p, estimate, cx, cy, edge));
}

/// Site (`hx`, `hy`) of the half-size level: the mean of the four sites of its colour in its
/// 4 × 4 block of `fine` (the blocks line up with the sensor's; sites past the border mirrored).
inline fn downAt(p: anytype, fine: anytype, hx: u32, hy: u32) f32 {
    const w: i32 = @bitCast(p.width);
    const h: i32 = @bitCast(p.height);
    const ox: i32 = @bitCast(p.ox);
    const oy: i32 = @bitCast(p.oy);
    const x0: i32 = @bitCast(4 * (hx / 2) + hx % 2);
    const y0: i32 = @bitCast(4 * (hy / 2) + hy % 2);
    var sum: f32 = 0;
    inline for (0..2) |v| inline for (0..2) |u| {
        const fx = mirror(x0 + 2 * @as(i32, u) - ox, w);
        const fy = mirror(y0 + 2 * @as(i32, v) - oy, h);
        const i: u32 = @bitCast(fy * w + fx);
        sum += fine.v[i];
    };
    return 0.25 * sum;
}

/// What the half-size level changed (`coarse` − `before`) at full-size site (`x`, `y`),
/// interpolated between the four nearest half-size sites of its colour.
inline fn upAt(p: anytype, coarse: anytype, before: anytype, x: u32, y: u32) f32 {
    // In the half level's frame, whose blocks start at the sensor's.
    const sx = x + p.ox;
    const sy = y + p.oy;
    const tx = @as(f32, @floatFromInt(sx / 2)) * 0.5 - 0.25;
    const ty = @as(f32, @floatFromInt(sy / 2)) * 0.5 - 0.25;
    const fx = tx - @floor(tx);
    const fy = ty - @floor(ty);
    const cells_w: i32 = @bitCast(p.half_width / 2);
    const cells_h: i32 = @bitCast(p.half_height / 2);
    const x0: i32 = @intFromFloat(@floor(tx));
    const y0: i32 = @intFromFloat(@floor(ty));
    const px: u32 = sx % 2;
    const py: u32 = sy % 2;
    const xa = within(x0, cells_w);
    const xb = within(x0 + 1, cells_w);
    const ya = within(y0, cells_h);
    const yb = within(y0 + 1, cells_h);
    const hw = p.half_width;
    const ia = (2 * ya + py) * hw + px;
    const ib = (2 * yb + py) * hw + px;
    const a = coarse.v[ia + 2 * xa] - before.v[ia + 2 * xa];
    const b = coarse.v[ia + 2 * xb] - before.v[ia + 2 * xb];
    const c = coarse.v[ib + 2 * xa] - before.v[ib + 2 * xa];
    const d = coarse.v[ib + 2 * xb] - before.v[ib + 2 * xb];
    return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy;
}

/// `v` clamped to [0, `n`).
inline fn within(v: i32, n: i32) u32 {
    var c = v;
    if (c >= n) c = n - 1;
    if (c < 0) c = 0;
    return @bitCast(c);
}

/// Whether every site a pass at (`x`, `y`) reads is within the level.
inline fn inside(p: anytype, x: u32, y: u32, r: u32) bool {
    return x >= r and y >= r and x + r < p.width and y + r < p.height;
}

/// Site `i` (column `x`, row `y`) of one pass (`p` a pointer to a `Push`: on the device the push
/// constants, read field by field); the planes are indexable through `v`, and named as `Mode`
/// says.
pub inline fn site(p: anytype, a: anytype, b: anytype, c: anytype, d: anytype, i: u32, x: u32, y: u32) void {
    const cx: i32 = @bitCast(x);
    const cy: i32 = @bitCast(y);
    switch (@as(Mode, @fromBackingInt(@intCast(p.mode)))) {
        .variance => b.v[i] = if (inside(p, x, y, 4)) varianceAt(p, a, cx, cy, false) else varianceAt(p, a, cx, cy, true),
        .pilot => c.v[i] = if (inside(p, x, y, pass_reach)) pilotAt(p, a, b, cx, cy, false) else pilotAt(p, a, b, cx, cy, true),
        .wiener => d.v[i] = if (inside(p, x, y, pass_reach)) wienerAt(p, a, b, c, cx, cy, false) else wienerAt(p, a, b, c, cx, cy, true),
        .grain => c.v[i] = if (inside(p, x, y, 1)) grainAt(p, a, d, cx, cy, false) else grainAt(p, a, d, cx, cy, true),
        .down => b.v[i] = downAt(p, a, x, y),
        .up => a.v[i] += upAt(p, b, c, x, y),
    }
}

/// The site a pass's invocation `i` is: its column and row.
pub inline fn place(p: anytype, i: u32) [2]u32 {
    const w = if (p.mode == @backingInt(Mode.down)) p.half_width else p.width;
    return .{ i % w, i / w };
}

/// The passes in the order they run, and which planes they bind (`Planes`): the full level's,
/// the half level's, or one of those that link them.
pub const Step = struct { mode: Mode, half: bool = false, planes: Planes };
pub const Planes = enum { full, half, down_mosaic, down_estimate, up, preview_up };

/// How much of the chain runs.
pub const Depth = enum {
    /// Both levels: what a picture at its full size gets.
    full,
    /// The full level alone: a picture too small for the half one.
    fine,
    /// The half level alone, its change added to the mosaic: for a picture shown at half its
    /// size or less, whose finest noise the scaling down averages away (a quarter of the work).
    preview,
};

/// The chain for `depth`.
pub fn steps(depth: Depth) []const Step {
    const all = [_]Step{
        .{ .mode = .variance, .planes = .full },
        .{ .mode = .pilot, .planes = .full },
        .{ .mode = .wiener, .planes = .full },
        .{ .mode = .down, .planes = .down_mosaic },
        .{ .mode = .down, .planes = .down_estimate },
        .{ .mode = .variance, .half = true, .planes = .half },
        .{ .mode = .pilot, .half = true, .planes = .half },
        .{ .mode = .wiener, .half = true, .planes = .half },
        .{ .mode = .up, .planes = .up },
        .{ .mode = .grain, .planes = .full },
    };
    const fine = [_]Step{ all[0], all[1], all[2], all[9] };
    const preview = [_]Step{ all[3], all[5], all[6], all[7], .{ .mode = .up, .planes = .preview_up } };
    return switch (depth) {
        .full => &all,
        .fine => &fine,
        .preview => &preview,
    };
}

/// The depth a mosaic gets (`push`'s), at full size or for a preview; null: nothing to do.
pub fn depthOf(push: Push, preview: bool) ?Depth {
    if (push.half() == null) return if (preview) null else .fine;
    return if (preview) .preview else .full;
}

/// Where the result is: `Depth.preview` leaves it in the mosaic, the others in the pilot plane.
pub fn inMosaic(depth: Depth) bool {
    return depth == .preview;
}

// --- The CPU driver -------------------------------------------------------------------------

const Plane = struct { v: []f32 };

/// Denoises `mosaic` (normalised and balanced by `m`, a Bayer pattern, its first site (`x`,
/// `y`) of the sensor) in place, its noise `model`, as `s` says; only the half level when
/// `preview` (see `Depth.preview`).
pub fn apply(gpa: Allocator, io: std.Io, mosaic: *Mosaic, x: u32, y: u32, model: Model, m: white_balance.Multipliers, s: Settings, preview: bool) (Allocator.Error || error{Canceled})!void {
    const push = Push.init(model, m, mosaic.cfa, s, mosaic.width, mosaic.height, x, y) orelse return;
    const depth = depthOf(push, preview) orelse return;
    const half = push.half();
    const n: usize = if (depth == .preview) 0 else mosaic.samples.len;
    const hn: usize = if (half) |h| h.count else 0;
    const planes = try gpa.alloc(f32, 3 * n + 5 * hn);
    defer gpa.free(planes);
    const full: [4]Plane = .{ .{ .v = mosaic.samples }, .{ .v = planes[0..n] }, .{ .v = planes[n..][0..n] }, .{ .v = planes[2 * n ..][0..n] } };
    const hp = planes[3 * n ..];
    // The half level's mosaic, variance, pilot and estimate, and the full estimate made small.
    const small: [5]Plane = .{ .{ .v = hp[0..hn] }, .{ .v = hp[hn..][0..hn] }, .{ .v = hp[2 * hn ..][0..hn] }, .{ .v = hp[3 * hn ..][0..hn] }, .{ .v = hp[4 * hn ..][0..hn] } };
    const Ctx = struct {
        push: Push,
        planes: [4]Plane,

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            const w = if (c.push.mode == @backingInt(Mode.down)) c.push.half_width else c.push.width;
            for (begin..end) |row| for (0..w) |col| {
                const i: u32 = @intCast(row * w + col);
                site(&c.push, c.planes[0], c.planes[1], c.planes[2], c.planes[3], i, @intCast(col), @intCast(row));
            };
        }
    };
    for (steps(depth)) |st| {
        const p = (if (st.half) half.? else push).with(st.mode);
        const bound: [4]Plane = switch (st.planes) {
            .full => full,
            .half => small[0..4].*,
            .down_mosaic => .{ full[0], small[0], small[0], small[0] },
            .down_estimate => .{ full[3], small[4], small[4], small[4] },
            .up => .{ full[3], small[3], small[4], small[4] },
            .preview_up => .{ full[0], small[3], small[0], small[0] },
        };
        var ctx: Ctx = .{ .push = p, .planes = bound };
        const rows = p.count / (if (st.mode == .down) p.half_width else p.width);
        try core.parallel.forRange(io, rows, core.parallel.suggestGrain(core.parallel.cpuCount(), rows, 4), &ctx, Ctx.rows);
    }
    if (!inMosaic(depth)) @memcpy(mosaic.samples, full[2].v);
}

// --- The noise read from the photo ----------------------------------------------------------

/// Sites on each side of a block the noise is read in.
const block = 32;
/// Rows of the picture normalised at once.
const strip = 8 * block;
/// Groups of blocks by light, each fitted alone.
const bins = 24;
/// A block with a site above this is left out (clipped light has no noise).
const near_clip: f32 = 0.9;

/// One colour of one block: its mean light and the variance of its noise and detail.
const Sample = struct { mean: f32, variance: f32 };

/// The noise model of `image`'s camera picture, read from its flattest blocks; null when the
/// picture has too few of them to tell.
pub fn readModel(gpa: Allocator, io: std.Io, image: raw.SensorImage) (Allocator.Error || prepare.Error || error{Canceled})!?Model {
    const crop = image.crop;
    if (crop.width < block or crop.height < block) return null;
    const cfa = (image.cfa orelse return error.NotMosaic);
    if (!cfa.isBayer()) return null;
    const across = crop.width / block;
    const buffer = try gpa.alloc(f32, @as(usize, crop.width) * strip);
    defer gpa.free(buffer);
    var samples: std.ArrayList(Sample) = .empty;
    defer samples.deinit(gpa);
    const per_strip = 3 * across * (strip / block);
    const found = try gpa.alloc(Sample, per_strip);
    defer gpa.free(found);
    var y0: u32 = 0;
    while (y0 + block <= crop.height) : (y0 += strip) {
        const rows: u32 = @min(strip, crop.height - y0) / block * block;
        const area: core.Rect = .{ .x = crop.x, .y = crop.y + y0, .width = crop.width, .height = rows };
        const pattern = try prepare.normalizeInto(gpa, io, image, area, buffer[0 .. @as(usize, crop.width) * rows]);
        const Ctx = struct {
            samples: []const f32,
            width: u32,
            across: u32,
            cfa: raw.SensorImage.Cfa,
            out: []Sample,

            fn blocks(c: *const @This(), begin: usize, end: usize) void {
                for (begin..end) |b| {
                    const bx: u32 = @intCast((b % c.across) * block);
                    const by: u32 = @intCast((b / c.across) * block);
                    for (0..3) |color| c.out[3 * b + color] = measure(c.samples, c.width, c.cfa, bx, by, @intCast(color));
                }
            }
        };
        const count = across * (rows / block);
        const ctx: Ctx = .{ .samples = buffer, .width = crop.width, .across = across, .cfa = pattern, .out = found[0 .. 3 * count] };
        try core.parallel.forRange(io, count, core.parallel.suggestGrain(core.parallel.cpuCount(), count, 8), &ctx, Ctx.blocks);
        for (found[0 .. 3 * count]) |s| if (s.variance > 0) try samples.append(gpa, s);
    }
    const scratch = try gpa.alloc(f64, samples.items.len);
    defer gpa.free(scratch);
    return fit(samples.items, scratch);
}

/// The mean and the noise variance of colour `color` in the block at (`bx`, `by`): each site
/// against the mean of its four nearest of its colour (a difference that is zero on any
/// gradient), whose variance is 5/4 of the noise's. Variance 0: a block left out.
fn measure(samples: []const f32, width: u32, cfa: raw.SensorImage.Cfa, bx: u32, by: u32, color: u8) Sample {
    var sum: f64 = 0;
    var squares: f64 = 0;
    var n: u32 = 0;
    var y: u32 = by + 2;
    while (y < by + block - 2) : (y += 1) {
        var x: u32 = bx + 2;
        while (x < bx + block - 2) : (x += 1) {
            if (cfa.at(x, y) != color) continue;
            const i = @as(usize, y) * width + x;
            const v = samples[i];
            if (v > near_clip) return .{ .mean = 0, .variance = 0 };
            const d = v - 0.25 * (samples[i - 2] + samples[i + 2] + samples[i - 2 * width] + samples[i + 2 * width]);
            sum += v;
            squares += d * d;
            n += 1;
        }
    }
    if (n == 0) return .{ .mean = 0, .variance = 0 };
    const count: f64 = @floatFromInt(n);
    return .{ .mean = @floatCast(sum / count), .variance = @floatCast(squares / count / 1.25) };
}

/// The share of blocks taken as flat at each level of light.
const quantile = 0.1;
/// What the variance of blocks of pure noise reads at `quantile`, over their true variance.
const quantile_bias: f64 = 0.87;

/// The line through the flattest blocks' variance by light; null when it says no noise.
/// `scratch` holds `samples.len` values.
fn fit(samples: []Sample, scratch: []f64) ?Model {
    if (samples.len < 4 * bins) return null;
    std.mem.sortUnstable(Sample, samples, {}, struct {
        fn less(_: void, a: Sample, b: Sample) bool {
            return a.mean < b.mean;
        }
    }.less);
    const per = samples.len / bins;
    var model: ?Model = null;
    // A bin spans a range of light: its blocks are read against the line found so far, so the
    // darkest of a bin are not taken for the flattest. Three rounds settle it.
    for (0..4) |_| {
        var points: [bins][2]f64 = undefined;
        for (&points, 0..) |*pt, k| {
            const group = samples[k * per ..][0..per];
            const r = scratch[0..per];
            for (r, group) |*o, g| o.* = g.variance / expected(model, g.mean);
            std.mem.sortUnstable(f64, r, {}, std.sort.asc(f64));
            const mean: f64 = group[per / 2].mean;
            const idx: usize = @intFromFloat(@as(f64, @floatFromInt(per - 1)) * quantile);
            pt.* = .{ mean, r[idx] * expected(model, mean) / quantile_bias };
        }
        model = line(points) orelse return null;
    }
    return model;
}

/// The variance `model` expects at light `x`; 1 with no model yet.
fn expected(model: ?Model, x: f64) f64 {
    const m = model orelse return 1;
    return @max(m.a * x + m.b, 1e-12);
}

/// The least squares line v = a·x + b through `points` (x, v), each weighed by 1 / v² (their
/// errors are relative); null when it says no noise.
fn line(points: anytype) ?Model {
    var sw: f64 = 0;
    var sx: f64 = 0;
    var sy: f64 = 0;
    var sxx: f64 = 0;
    var sxy: f64 = 0;
    for (points) |pt| {
        const w = 1 / @max(pt[1] * pt[1], 1e-30);
        sw += w;
        sx += w * pt[0];
        sy += w * pt[1];
        sxx += w * pt[0] * pt[0];
        sxy += w * pt[0] * pt[1];
    }
    const det = sw * sxx - sx * sx;
    if (!(det > 0)) return null;
    const a = (sw * sxy - sx * sy) / det;
    const b = (sy - a * sx) / sw;
    if (!(a > 0) or !std.math.isFinite(b)) return null;
    // The floor is the read noise: never below a hundredth of the noise at mid-grey's.
    return .{ .a = @floatCast(a), .b = @floatCast(@max(b, 0.01 * a * 0.18)) };
}

test {
    _ = @import("tests/denoise_test.zig");
}
