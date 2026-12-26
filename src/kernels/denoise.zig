//! Denoise: the sensor's noise taken out of the balanced mosaic, before the demosaic can turn
//! it into colour mazes.
//!
//! The noise of a raw sample grows with its light: variance a·x + b (photon noise and read
//! noise). `readModel` reads a and b from the photo itself: the flattest blocks at each level of
//! light show the noise alone. The mosaic is taken as cells of 2 × 2 sites (red, two greens,
//! blue, lined up with the sensor), each turned into a luminance and three colour differences
//! (an orthonormal change, so the noise keeps its size). Every pass weighs the four channels of
//! a cell alike: the colours of an edge stay together, so the demosaic makes no steps of it.
//! Two non-local passes: a pilot, the mean of cells whose neighbourhoods look alike, weighed by
//! how alike (distances read in units of the noise expected there); then a Wiener step, its
//! neighbours weighed on the pilot (far less noisy) and each channel shrunk towards their mean
//! as much as the pilot's spread there is not signal (as NL-Bayes's second step). The same is
//! done at half the size, where the noise is half and a search reaches twice as far, and its
//! change of the low frequencies taken: no blotches left. Last, a share of the change is kept,
//! luminance and colour apart: what is left of the luminance noise is a fine, grey grain.
//!
//! An X-Trans mosaic is taken as cells of 3 × 3 sites, each turned into nine channels (`XTrans`):
//! the passes are the same.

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
    /// 1: the noise the model says; 2: as if it were twice as strong.
    strength: f32 = 1,
    /// 0 to 1: how much of the luminance noise is taken out (the rest is left as grain).
    luminance: f32 = 0.8,
    /// 0 to 1: how much of the colour noise is taken out.
    colour: f32 = 1,
    /// 0 to 1: how much fine texture the Wiener step keeps of the luminance.
    detail: f32 = 0.3,
    /// 0 to 1: how much of the half-size level's change (the coarse, blotchy noise) is taken.
    coarse: f32 = 1,
};

/// Cells searched on each side of a cell.
pub const search = 5;
/// Cells on each side of a patch's centre.
pub const patch = 1;
/// How far one level's estimate reads, in its cells.
const level_reach = 2 * (search + patch) + 2;
/// How far a site's result reads, in sites, through all the passes, on cells of `cell` sites a
/// side (2 Bayer, 3 X-Trans): what a part developed alone needs around it to be the same as in
/// the whole picture (the half-size level's reach in full-size cells, its interpolation, and a
/// cell's own sites).
pub fn reach(cell: u32) u32 {
    return cell * (2 * (level_reach + 1) + 1) + cell;
}
/// Below this many cells (either side) a level is not denoised: no room to search.
const min_cells = 4 * (search + patch);
/// Below this size in sites (either side) a picture is not denoised.
pub fn minSize(cell: u32) u32 {
    return cell * (min_cells - 1) + 1;
}

/// The width of the pilot's weights: a patch distance this far above the noise's own weighs
/// 1 / e.
const pilot_h: f32 = 0.4;
/// The same for the Wiener step's, read on the pilot.
const wiener_h: f32 = 0.35;
/// How much less noise the Wiener step assumes in the luminance at full detail.
const detail_range: f32 = 0.6;

/// Each pass of the chain. The planes are named `a`, `b`, `c`, `d` as a pass binds them; a
/// level's planes hold its cells' channels side by side.
pub const Mode = enum(u32) {
    /// b = the cells of mosaic a (averaged over 2 × 2 cells at the half level), changed
    pack,
    /// b = 1 / (2 σ²) of each channel, at the light around a cell of a
    variance,
    /// c = non-local mean of a, weighed on a in units of b
    pilot,
    /// d = Wiener step on a, weighed on the pilot c
    wiener,
    /// b (half size) = a at half the size, one invocation per cell of b
    down,
    /// a += (b − c) (half size) interpolated, times the coarse share
    up,
    /// mosaic a += the change c − b, its shares kept, one invocation per site
    unpack,
    /// the same with b and c at half the size, interpolated
    unpack_half,
    /// mosaic a moved towards b by c's weight (`width × height`, one per 2 × 2 sites) times
    /// the opacity, one invocation per site: a denoise through a mask
    blend,
};

pub const Push = extern struct {
    /// The invocations a pass runs.
    count: u32,
    /// The level's cells.
    width: u32,
    height: u32,
    mode: u32 = 0,
    /// The mosaic's sites, and where its first site is in its first cell block (2 × 2 cells,
    /// lined up with the sensor).
    mosaic_width: u32,
    mosaic_height: u32,
    ox: u32,
    oy: u32,
    /// Sites per side of a cell's slot this level packs: 1 full size, 2 half.
    factor: u32,
    /// The sites on each side of a cell: 2 on Bayer, 3 on X-Trans.
    cell: u32,
    /// The slot (0 to 3, row by row) of red, the first green, the second green, blue: a byte
    /// each. Bayer only.
    slots: u32,
    /// The full level's cells, and the half level's.
    cells_width: u32,
    cells_height: u32,
    half_width: u32,
    half_height: u32,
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
    /// The share of the luminance's noise the Wiener step assumes.
    luma_noise: f32,
    luminance: f32,
    colour: f32,
    coarse: f32,
    /// `blend`'s opacity.
    opacity: f32 = 1,

    /// The passes for `s` on a `width × height` mosaic with pattern `cfa` whose first
    /// site is (`x`, `y`) of the sensor, balanced by `m`, with noise `model`; null when there is
    /// nothing to do.
    pub fn init(model: Model, m: white_balance.Multipliers, cfa: raw.SensorImage.Cfa, s: Settings, width: u32, height: u32, x: u32, y: u32) ?Push {
        const cell = cfa.cell() orelse return null;
        if (!(s.strength > 0) or width < minSize(cell) or height < minSize(cell)) return null;
        if (!(model.a >= 0 and model.b >= 0 and model.a + model.b > 0)) return null;
        if (!(std.math.isFinite(model.a) and std.math.isFinite(model.b) and std.math.isFinite(s.strength))) return null;
        const luminance = clamp01(s.luminance);
        const colour = clamp01(s.colour);
        if (luminance == 0 and colour == 0) return null;
        const ox, const oy = if (cell == 2) .{ x % 4, y % 4 } else xtransOrigin(cfa, x, y);
        const s2 = s.strength * s.strength;
        const cw = (width + ox + cell - 1) / cell;
        const ch = (height + oy + cell - 1) / cell;
        if (cw < min_cells or ch < min_cells) return null;
        const lw = 1 - detail_range * clamp01(s.detail);
        return .{
            .count = cw * ch,
            .width = cw,
            .height = ch,
            .mosaic_width = width,
            .mosaic_height = height,
            .ox = ox,
            .oy = oy,
            .factor = 1,
            .cell = cell,
            .slots = if (cell == 2) slotsOf(cfa.shifted(ox, oy)) else 0,
            .cells_width = cw,
            .cells_height = ch,
            .half_width = (cw + 1) / 2,
            .half_height = (ch + 1) / 2,
            .slope_r = m.rgb[0] * model.a * s2,
            .slope_g = m.rgb[1] * model.a * s2,
            .slope_b = m.rgb[2] * model.a * s2,
            .floor_r = m.rgb[0] * m.rgb[0] * model.b * s2,
            .floor_g = m.rgb[1] * m.rgb[1] * model.b * s2,
            .floor_b = m.rgb[2] * m.rgb[2] * model.b * s2,
            .pilot_k = -1 / (pilot_h * std.math.ln2),
            .wiener_k = -1 / (wiener_h * std.math.ln2),
            .luma_noise = lw * lw,
            .luminance = luminance,
            .colour = colour,
            .coarse = clamp01(s.coarse),
        };
    }

    /// The level at half the size: its slots the mean of four sites, their noise a quarter.
    /// Null when it is too small to denoise.
    pub fn half(p: Push) ?Push {
        if (p.half_width < min_cells or p.half_height < min_cells) return null;
        var q = p;
        q.width = p.half_width;
        q.height = p.half_height;
        q.count = q.width * q.height;
        q.factor = 2;
        q.slope_r = p.slope_r / 4;
        q.slope_g = p.slope_g / 4;
        q.slope_b = p.slope_b / 4;
        q.floor_r = p.floor_r / 4;
        q.floor_g = p.floor_g / 4;
        q.floor_b = p.floor_b / 4;
        return q;
    }

    /// This push for `mode`, its count the invocations that pass runs.
    pub fn with(p: Push, mode: Mode) Push {
        var q = p;
        q.mode = @backingInt(mode);
        q.count = switch (mode) {
            .unpack, .unpack_half, .blend => p.mosaic_width * p.mosaic_height,
            else => p.width * p.height,
        };
        return q;
    }

    /// `blend` of a `mosaic_width × mosaic_height` mosaic by a mask of one weight per 2 × 2
    /// sites (the mosaic's size halved, rounded down; at least one), at `opacity`.
    pub fn blending(mosaic_width: u32, mosaic_height: u32, opacity: f32) Push {
        var q = std.mem.zeroes(Push);
        q.mode = @backingInt(Mode.blend);
        q.count = mosaic_width * mosaic_height;
        q.mosaic_width = mosaic_width;
        q.mosaic_height = mosaic_height;
        q.width = mosaic_width / 2;
        q.height = mosaic_height / 2;
        q.opacity = opacity;
        return q;
    }

    /// Floats in one of the level's planes.
    pub fn planeLen(p: Push) u32 {
        return p.cell * p.cell * p.width * p.height;
    }
};

fn clamp01(v: f32) f32 {
    return if (v >= 0) @min(v, 1) else 0;
}

/// Where the first site of a mosaic of X-Trans pattern `cfa` lies in its first block of 2 × 2
/// cells, those with red left and right first: the blocks are the sensor's, whose site (`x`, `y`)
/// it is.
fn xtransOrigin(cfa: raw.SensorImage.Cfa, x: u32, y: u32) struct { u32, u32 } {
    const sensor = cfa.shifted(6 - x % 6, 6 - y % 6).xtransPhase().?;
    // In the canonical pattern such a cell starts at (1, 1).
    return .{ (x + sensor[0] + 5) % 6, (y + sensor[1] + 5) % 6 };
}

/// Per kind (red, first green, second green, blue), the slot of a cell that holds it.
fn slotsOf(cfa: raw.SensorImage.Cfa) u32 {
    var slots: u32 = 0;
    var greens: u32 = 0;
    for (0..4) |k| {
        const q: u32 = switch (cfa.at(@intCast(k % 2), @intCast(k / 2))) {
            0 => 0,
            2 => 3,
            else => blk: {
                greens += 1;
                break :blk greens;
            },
        };
        slots |= @as(u32, @intCast(k)) << @intCast(8 * q);
    }
    return slots;
}

/// `v` mirrored into [0, `n`) about the first and last site: a site's colour is kept.
inline fn mirror(v: i32, n: i32) i32 {
    var r = v;
    if (r < 0) r = -r;
    if (r >= n) r = 2 * (n - 1) - r;
    // Branches, not `@max` with 0: that narrows to u31, which the GPU target mistypes.
    if (r >= n) r = n - 1;
    if (r < 0) r = 0;
    return r;
}

const sqrt1_2: f32 = std.math.sqrt1_2;

/// `exp(−max(d, 0) / h)` with `k` = −1 / (h ln 2).
inline fn weightOf(d: f32, k: f32) f32 {
    return @exp2(@max(d, 0) * k);
}

/// `v` clamped to [0, `n`).
inline fn within(v: i32, n: i32) u32 {
    var c = v;
    if (c >= n) c = n - 1;
    if (c < 0) c = 0;
    return @bitCast(c);
}

/// Site `i` (`x`, `y`) of `mosaic` moved towards `other`'s by the weight of its 2 × 2 cell in
/// `weights`, at the push's opacity; sites past the last whole cell take the last one's.
inline fn blendAt(p: anytype, mosaic: anytype, other: anytype, weights: anytype, x: u32, y: u32, i: u32) void {
    var mx = x / 2;
    var my = y / 2;
    if (mx >= p.width) mx = p.width - 1;
    if (my >= p.height) my = p.height - 1;
    const w = weights.v[my * p.width + mx] * p.opacity;
    const v = mosaic.v[i];
    mosaic.v[i] = @mulAdd(f32, other.v[i] - v, w, v);
}

/// A 2 × 2 cell of a Bayer mosaic: red, two greens, blue → luminance, greens against red and
/// blue, red against blue, green against green (orthonormal).
const Bayer = struct {
    const channels = 4;

    inline fn isLight(comptime c: u32) bool {
        return c == 0;
    }

    inline fn forward(r: f32, g1: f32, g2: f32, b: f32) [4]f32 {
        return .{ 0.5 * (r + g1 + g2 + b), 0.5 * (g1 + g2 - r - b), sqrt1_2 * (r - b), sqrt1_2 * (g1 - g2) };
    }

    /// Kind `q` (red, first green, second green, blue) of the cell whose channels are `t`.
    inline fn backward(t: [4]f32, q: u32) f32 {
        const base = 0.5 * t[0];
        if (q == 0) return base - 0.5 * t[1] + sqrt1_2 * t[2];
        if (q == 1) return base + 0.5 * t[1] + sqrt1_2 * t[3];
        if (q == 2) return base + 0.5 * t[1] - sqrt1_2 * t[3];
        return base - 0.5 * t[1] - sqrt1_2 * t[2];
    }

    inline fn slotOf(p: anytype, q: u32) u32 {
        return (p.slots >> @intCast(8 * q)) & 0xff;
    }

    /// The mean of slot `slot` over the `factor × factor` cells of the mosaic cell (`cx`, `cy`) of
    /// this level covers (sites past the border mirrored).
    inline fn slotMean(p: anytype, mosaic: anytype, cx: u32, cy: u32, slot: u32) f32 {
        const w: i32 = @bitCast(p.mosaic_width);
        const h: i32 = @bitCast(p.mosaic_height);
        const ox: i32 = @bitCast(p.ox);
        const oy: i32 = @bitCast(p.oy);
        const sx: i32 = @bitCast(slot % 2);
        const sy: i32 = @bitCast(slot / 2);
        const f: i32 = @bitCast(p.factor);
        const x0: i32 = 2 * f * @as(i32, @bitCast(cx)) + sx - ox;
        const y0: i32 = 2 * f * @as(i32, @bitCast(cy)) + sy - oy;
        var sum: f32 = 0;
        var j: i32 = 0;
        while (j < f) : (j += 1) {
            var i: i32 = 0;
            while (i < f) : (i += 1) {
                const k: u32 = @bitCast(mirror(y0 + 2 * j, h) * w + mirror(x0 + 2 * i, w));
                sum += mosaic.v[k];
            }
        }
        return if (f == 1) sum else 0.25 * sum;
    }

    /// The channels of cell (`cx`, `cy`) of the push's level.
    inline fn pack(p: anytype, mosaic: anytype, cx: u32, cy: u32) [4]f32 {
        return forward(
            slotMean(p, mosaic, cx, cy, slotOf(p, 0)),
            slotMean(p, mosaic, cx, cy, slotOf(p, 1)),
            slotMean(p, mosaic, cx, cy, slotOf(p, 2)),
            slotMean(p, mosaic, cx, cy, slotOf(p, 3)),
        );
    }

    /// Red, green and blue of a cell whose first three channels are `t`.
    inline fn light(t: [3]f32) [3]f32 {
        const cell = [4]f32{ t[0], t[1], t[2], 0 };
        return .{ @max(backward(cell, 0), 0), @max(0.5 * (t[0] + t[1]), 0), @max(backward(cell, 3), 0) };
    }

    /// Each channel's variance, from the colours'.
    inline fn variances(vr: f32, vg: f32, vb: f32) [4]f32 {
        const luma = 0.25 * (vr + 2 * vg + vb);
        return .{ luma, luma, 0.5 * (vr + vb), vg };
    }

    /// The cell of the site (`sx`, `sy`) from the first cell's corner.
    inline fn cellOf(sx: u32, sy: u32) [2]u32 {
        return .{ sx / 2, sy / 2 };
    }

    /// That site's value in a cell whose channels are `t`.
    inline fn siteOf(p: anytype, t: [4]f32, sx: u32, sy: u32) f32 {
        const slot = sx % 2 + 2 * (sy % 2);
        var q: u32 = 0;
        inline for (0..4) |kind| {
            if (slotOf(p, kind) == slot) q = kind;
        }
        return backward(t, q);
    }
};

/// A 3 × 3 cell of an X-Trans mosaic: greens at the corners and the centre, red left and right
/// and blue above and below, or the other way round in every second cell (as on a chessboard).
/// The five greens, the two reds and the two blues are all centred on the cell's centre, so the
/// mean colours of every cell compare. Its channels (orthonormal): the luminance, green against
/// red and blue, red against blue; the slopes across and down, of the light then of its colour;
/// the greens' diagonal, and their centre against their corners.
const XTrans = struct {
    const channels = 9;
    const sqrt3_inv: f32 = 1.0 / @sqrt(3.0);
    const sqrt5: f32 = @sqrt(5.0);
    const sqrt20_inv: f32 = 1.0 / @sqrt(20.0);

    inline fn isLight(comptime c: u32) bool {
        return c == 0 or c == 3 or c == 4 or c >= 7;
    }

    /// The nine sites, row by row; red left and right when `red_across`.
    inline fn forward(s: [9]f32, red_across: bool) [9]f32 {
        const corners = s[0] + s[2] + s[6] + s[8];
        const greens = corners + s[4];
        const across = s[3] + s[5];
        const upright = s[1] + s[7];
        const others = across + upright;
        const against = 0.5 * (across - upright);
        const gx = 0.5 * (s[2] + s[8] - s[0] - s[6]);
        const gy = 0.5 * (s[6] + s[8] - s[0] - s[2]);
        const qx = sqrt1_2 * (s[5] - s[3]);
        const qy = sqrt1_2 * (s[7] - s[1]);
        return .{
            (greens + others) * (1.0 / 3.0),
            greens * (2.0 / (3.0 * sqrt5)) - others * (sqrt5 / 6.0),
            if (red_across) against else -against,
            (std.math.sqrt2 * gx + qx) * sqrt3_inv,
            (std.math.sqrt2 * gy + qy) * sqrt3_inv,
            (gx - std.math.sqrt2 * qx) * sqrt3_inv,
            (gy - std.math.sqrt2 * qy) * sqrt3_inv,
            0.5 * (s[0] + s[8] - s[2] - s[6]),
            (4 * s[4] - corners) * sqrt20_inv,
        };
    }

    /// Red, green and blue of a cell whose first three channels are `t`.
    inline fn means(l: f32, c: f32, d: f32) [3]f32 {
        const others = l * (1.0 / 3.0) - c * (sqrt5 / 6.0);
        return .{ others + 0.5 * d, l * (1.0 / 3.0) + c * (2.0 / (3.0 * sqrt5)), others - 0.5 * d };
    }

    inline fn light(t: [3]f32) [3]f32 {
        const m = means(t[0], t[1], t[2]);
        return .{ @max(m[0], 0), @max(m[1], 0), @max(m[2], 0) };
    }

    /// Red's and blue's noise are taken alike in the slopes, which a cell has of one of them.
    inline fn variances(vr: f32, vg: f32, vb: f32) [9]f32 {
        const vo = 0.5 * (vr + vb);
        const slope = (2 * vg + vo) * (1.0 / 3.0);
        const colour = (vg + 2 * vo) * (1.0 / 3.0);
        return .{ (5 * vg + 4 * vo) * (1.0 / 9.0), (4 * vg + 5 * vo) * (1.0 / 9.0), vo, slope, slope, colour, colour, vg, vg };
    }

    inline fn cellOf(sx: u32, sy: u32) [2]u32 {
        return .{ sx / 3, sy / 3 };
    }

    /// Site `v` of `n` along an axis whose cells start `o` sites before the first: past the
    /// ends, mirrored about the last line of lone greens, where the pattern is its own mirror.
    inline fn fold(v: i32, n: i32, o: i32) i32 {
        if (v >= 0 and v < n) return v;
        const line_ = if (v < 0) @rem(4 - @rem(o, 3), 3) else n - 1 - @rem(n + 1 + o, 3);
        return 2 * line_ - v;
    }

    inline fn cellAt(p: anytype, mosaic: anytype, cx: u32, cy: u32) [9]f32 {
        const w: i32 = @bitCast(p.mosaic_width);
        const h: i32 = @bitCast(p.mosaic_height);
        const ox: i32 = @bitCast(p.ox);
        const oy: i32 = @bitCast(p.oy);
        const x0 = 3 * @as(i32, @bitCast(cx)) - ox;
        const y0 = 3 * @as(i32, @bitCast(cy)) - oy;
        var s: [9]f32 = undefined;
        inline for (0..3) |v| inline for (0..3) |u| {
            const k: u32 = @bitCast(fold(y0 + @as(i32, v), h, oy) * w + fold(x0 + @as(i32, u), w, ox));
            s[3 * v + u] = mosaic.v[k];
        };
        return forward(s, (cx + cy) % 2 == 0);
    }

    inline fn pack(p: anytype, mosaic: anytype, cx: u32, cy: u32) [9]f32 {
        if (p.factor == 1) return cellAt(p, mosaic, cx, cy);
        var sum: [9]f32 = @splat(0);
        inline for (0..2) |v| inline for (0..2) |u| {
            var x = 2 * cx + @as(u32, u);
            var y = 2 * cy + @as(u32, v);
            // Past the last cell, the one before it but one: of the same kind.
            if (x >= p.cells_width) x -= 2;
            if (y >= p.cells_height) y -= 2;
            const t = cellAt(p, mosaic, x, y);
            inline for (0..9) |c| sum[c] += 0.25 * t[c];
        };
        return sum;
    }

    inline fn siteOf(p: anytype, t: [9]f32, sx: u32, sy: u32) f32 {
        _ = p;
        const u = sx % 3;
        const v = sy % 3;
        const m = means(t[0], t[1], t[2]);
        const red_across = (sx / 3 + sy / 3) % 2 == 0;
        // Along each axis: the greens' slope, and the other colours'.
        const fu = @as(f32, @floatFromInt(u)) - 1;
        const fv = @as(f32, @floatFromInt(v)) - 1;
        const gx = (std.math.sqrt2 * t[3] + t[5]) * sqrt3_inv;
        const gy = (std.math.sqrt2 * t[4] + t[6]) * sqrt3_inv;
        const qx = (t[3] - std.math.sqrt2 * t[5]) * sqrt3_inv;
        const qy = (t[4] - std.math.sqrt2 * t[6]) * sqrt3_inv;
        if (u == 1 and v == 1) return m[1] + 4 * sqrt20_inv * t[8];
        if (v == 1) return (if (red_across) m[0] else m[2]) + fu * sqrt1_2 * qx;
        if (u == 1) return (if (red_across) m[2] else m[0]) + fv * sqrt1_2 * qy;
        return m[1] + 0.5 * (fu * gx + fv * gy + fu * fv * t[7]) - sqrt20_inv * t[8];
    }
};

/// The passes over cells of one kind: the 3 × 3 ones of X-Trans when `six`, else Bayer's.
pub fn Passes(comptime six: bool) type {
    return struct {
        const kind = if (six) XTrans else Bayer;
        const channels = kind.channels;
        const Cell = [channels]f32;

        /// The index of cell (`x`, `y`) of a level, mirrored at its borders when `edge`.
        inline fn cellIndex(p: anytype, x: i32, y: i32, comptime edge: bool) u32 {
            const w: i32 = @bitCast(p.width);
            if (edge) {
                const h: i32 = @bitCast(p.height);
                return @bitCast(mirror(y, h) * w + mirror(x, w));
            }
            return @bitCast(y * w + x);
        }

        /// Channel `c` of cell `i` of `buf` (a cell's channels side by side).
        inline fn get(buf: anytype, comptime c: u32, i: u32) f32 {
            return buf.v[channels * i + c];
        }

        inline fn put(buf: anytype, comptime c: u32, i: u32, v: f32) void {
            buf.v[channels * i + c] = v;
        }

        inline fn varianceAt(p: anytype, x: anytype, out: anytype, cx: i32, cy: i32, i: u32, comptime edge: bool) void {
            // The local light: the mean of the 5 × 5 cells around (fewer would let the noise of a dark
            // area read as no light, hence no noise).
            var sum: [3]f32 = @splat(0);
            var jy: i32 = -2;
            while (jy <= 2) : (jy += 1) {
                var jx: i32 = -2;
                while (jx <= 2) : (jx += 1) {
                    const k = cellIndex(p, cx + jx, cy + jy, edge);
                    inline for (0..3) |c| sum[c] += get(x, c, k);
                }
            }
            inline for (&sum) |*v| v.* *= 1.0 / 25.0;
            const light = kind.light(sum);
            const vr = @mulAdd(f32, p.slope_r, light[0], p.floor_r);
            const vg = @mulAdd(f32, p.slope_g, light[1], p.floor_g);
            const vb = @mulAdd(f32, p.slope_b, light[2], p.floor_b);
            const v = kind.variances(vr, vg, vb);
            inline for (0..channels) |c| put(out, c, i, 0.5 / @max(v[c], 1e-12));
        }

        /// Cells in a patch, and channels.
        const taps = (2 * patch + 1) * (2 * patch + 1);
        const Patch = [channels * taps]f32;

        /// The patch of `buf` around (`x`, `y`), cell by cell, row by row.
        inline fn patchOf(buf: anytype, p: anytype, x: i32, y: i32, comptime edge: bool) Patch {
            var out: Patch = undefined;
            inline for (0..2 * patch + 1) |jy| inline for (0..2 * patch + 1) |jx| {
                const k = cellIndex(p, x + @as(i32, jx) - patch, y + @as(i32, jy) - patch, edge);
                inline for (0..channels) |c| out[channels * (jy * (2 * patch + 1) + jx) + c] = get(buf, c, k);
            };
            return out;
        }

        /// What a channel's squared difference is weighed by in a distance: 1 / (2 σ²) of the centre
        /// cell, over the patch's values.
        inline fn scaleOf(vinv: anytype, i: u32) Cell {
            var s: Cell = undefined;
            inline for (0..channels) |c| s[c] = get(vinv, c, i) * (1.0 / @as(f32, channels * taps));
            return s;
        }

        /// The mean squared difference of patch `centre` and the patch of `buf` around (`x`, `y`), each
        /// value's in units of its noise (`scale`): 1 for two patches of the same light.
        inline fn distanceTo(p: anytype, centre: Patch, scale: Cell, buf: anytype, x: i32, y: i32, comptime edge: bool) f32 {
            var d: Cell = @splat(0);
            inline for (0..2 * patch + 1) |jy| inline for (0..2 * patch + 1) |jx| {
                const k = cellIndex(p, x + @as(i32, jx) - patch, y + @as(i32, jy) - patch, edge);
                inline for (0..channels) |c| {
                    const t = centre[channels * (jy * (2 * patch + 1) + jx) + c] - get(buf, c, k);
                    d[c] = @mulAdd(f32, t, t, d[c]);
                }
            };
            var sum: f32 = 0;
            inline for (0..channels) |c| sum = @mulAdd(f32, d[c], scale[c], sum);
            return sum;
        }

        inline fn pilotAt(p: anytype, x: anytype, vinv: anytype, out: anytype, cx: i32, cy: i32, i: u32, comptime edge: bool) void {
            const centre = patchOf(x, p, cx, cy, edge);
            const scale = scaleOf(vinv, i);
            var sum: Cell = @splat(0);
            var wsum: f32 = 0;
            var wmax: f32 = 0;
            const k = p.pilot_k;
            var v: i32 = -search;
            while (v <= search) : (v += 1) {
                var u: i32 = -search;
                while (u <= search) : (u += 1) {
                    if (u == 0 and v == 0) continue;
                    const w = weightOf(distanceTo(p, centre, scale, x, cx + u, cy + v, edge) - 1, k);
                    const j = cellIndex(p, cx + u, cy + v, edge);
                    inline for (0..channels) |c| sum[c] = @mulAdd(f32, w, get(x, c, j), sum[c]);
                    wsum += w;
                    wmax = @max(wmax, w);
                }
            }
            // The cell itself counts as much as its likest neighbour.
            const self = @max(wmax, 1e-3);
            inline for (0..channels) |c| put(out, c, i, (sum[c] + self * centre[channels * (taps / 2) + c]) / (wsum + self));
        }

        inline fn wienerAt(p: anytype, x: anytype, vinv: anytype, pilot: anytype, out: anytype, cx: i32, cy: i32, i: u32, comptime edge: bool) void {
            const guide = patchOf(pilot, p, cx, cy, edge);
            const scale = scaleOf(vinv, i);
            var centre: Cell = undefined;
            inline for (0..channels) |c| centre[c] = get(x, c, i);
            // Sums of the weights, of the differences to the centre, and of the pilot's differences
            // to its centre and their squares.
            var sw: f32 = 1;
            var st: Cell = @splat(0);
            var sp: Cell = @splat(0);
            var spp: Cell = @splat(0);
            const k = p.wiener_k;
            var v: i32 = -search;
            while (v <= search) : (v += 1) {
                var u: i32 = -search;
                while (u <= search) : (u += 1) {
                    if (u == 0 and v == 0) continue;
                    const w = weightOf(distanceTo(p, guide, scale, pilot, cx + u, cy + v, edge), k);
                    const j = cellIndex(p, cx + u, cy + v, edge);
                    sw += w;
                    inline for (0..channels) |c| {
                        const t = get(x, c, j) - centre[c];
                        const q = get(pilot, c, j) - guide[channels * (taps / 2) + c];
                        st[c] = @mulAdd(f32, w, t, st[c]);
                        sp[c] = @mulAdd(f32, w, q, sp[c]);
                        spp[c] = @mulAdd(f32, w * q, q, spp[c]);
                    }
                }
            }
            inline for (0..channels) |c| {
                const mean_t = st[c] / sw;
                const mean_q = sp[c] / sw;
                // The signal's variance read on the pilot, whose noise is mostly gone: the noisy
                // centre's own noise never passes for signal.
                const signal = @max(spp[c] / sw - mean_q * mean_q, 0);
                var noise = 0.5 / get(vinv, c, i);
                if (kind.isLight(c)) noise *= p.luma_noise;
                put(out, c, i, centre[c] + mean_t * (noise / (signal + noise)));
            }
        }

        /// Cell (`hx`, `hy`) of the half level: the mean of the 2 × 2 cells of `fine` it covers (past
        /// the border mirrored).
        inline fn downAt(p: anytype, fine: anytype, out: anytype, hx: u32, hy: u32, i: u32) void {
            const fw: i32 = @bitCast(p.cells_width);
            const fh: i32 = @bitCast(p.cells_height);
            const x0: i32 = @bitCast(2 * hx);
            const y0: i32 = @bitCast(2 * hy);
            inline for (0..channels) |c| {
                var sum: f32 = 0;
                inline for (0..2) |v| inline for (0..2) |u| {
                    const k: u32 = @bitCast(mirror(y0 + @as(i32, v), fh) * fw + mirror(x0 + @as(i32, u), fw));
                    sum += fine.v[channels * k + c];
                };
                put(out, c, i, 0.25 * sum);
            }
        }

        /// `after` − `before` (half level) at full-size cell (`cx`, `cy`), interpolated between the
        /// four nearest half-size cells, channel by channel.
        inline fn changeAt(p: anytype, after: anytype, before: anytype, cx: u32, cy: u32) Cell {
            const tx = @as(f32, @floatFromInt(cx)) * 0.5 - 0.25;
            const ty = @as(f32, @floatFromInt(cy)) * 0.5 - 0.25;
            const fx = tx - @floor(tx);
            const fy = ty - @floor(ty);
            const hw: i32 = @bitCast(p.half_width);
            const hh: i32 = @bitCast(p.half_height);
            const x0: i32 = @intFromFloat(@floor(tx));
            const y0: i32 = @intFromFloat(@floor(ty));
            const xa = within(x0, hw);
            const xb = within(x0 + 1, hw);
            const ya = within(y0, hh);
            const yb = within(y0 + 1, hh);
            var out: Cell = undefined;
            const ia = channels * (ya * p.half_width + xa);
            const ib = channels * (ya * p.half_width + xb);
            const ic = channels * (yb * p.half_width + xa);
            const id = channels * (yb * p.half_width + xb);
            inline for (0..channels) |c| {
                const a = after.v[ia + c] - before.v[ia + c];
                const b = after.v[ib + c] - before.v[ib + c];
                const cc = after.v[ic + c] - before.v[ic + c];
                const d = after.v[id + c] - before.v[id + c];
                out[c] = (a + (b - a) * fx) * (1 - fy) + (cc + (d - cc) * fx) * fy;
            }
            return out;
        }

        inline fn upAt(p: anytype, est: anytype, after: anytype, before: anytype, cx: u32, cy: u32, i: u32) void {
            const change = changeAt(p, after, before, cx, cy);
            inline for (0..channels) |c| put(est, c, i, @mulAdd(f32, p.coarse, change[c], get(est, c, i)));
        }

        /// Site (`x`, `y`) of the mosaic plus its kind's share of the cell's change (`unpack`: `after`
        /// − `before` at full size; `unpack_half`: at half size, interpolated).
        inline fn unpackAt(p: anytype, mosaic: anytype, before: anytype, after: anytype, x: u32, y: u32, i: u32, comptime half: bool) void {
            const at = kind.cellOf(x + p.ox, y + p.oy);
            var change: Cell = undefined;
            if (half) {
                change = changeAt(p, after, before, at[0], at[1]);
            } else {
                const k = at[1] * p.cells_width + at[0];
                inline for (0..channels) |c| change[c] = get(after, c, k) - get(before, c, k);
            }
            inline for (0..channels) |c| change[c] *= if (kind.isLight(c)) p.luminance else p.colour;
            mosaic.v[i] += kind.siteOf(p, change, x + p.ox, y + p.oy);
        }

        /// Whether every cell a pass at (`x`, `y`) reads is within the level.
        inline fn inside(p: anytype, x: u32, y: u32, r: u32) bool {
            return x >= r and y >= r and x + r < p.width and y + r < p.height;
        }

        /// Invocation `i` (column `x`, row `y`: a cell, or a site of the mosaic for `unpack`) of one
        /// pass (`p` a pointer to a `Push`: on the device the push constants, read field by field); the
        /// planes are indexable through `v`, and named as `Mode` says.
        pub inline fn site(p: anytype, a: anytype, b: anytype, c: anytype, d: anytype, i: u32, x: u32, y: u32) void {
            // Every pass is unrolled into one function.
            @setEvalBranchQuota(20000);
            const cx: i32 = @bitCast(x);
            const cy: i32 = @bitCast(y);
            const r = search + patch;
            switch (@as(Mode, @fromBackingInt(@intCast(p.mode)))) {
                .pack => {
                    const t = kind.pack(p, a, x, y);
                    inline for (0..channels) |k| put(b, k, i, t[k]);
                },
                .variance => if (inside(p, x, y, 2)) varianceAt(p, a, b, cx, cy, i, false) else varianceAt(p, a, b, cx, cy, i, true),
                .pilot => if (inside(p, x, y, r)) pilotAt(p, a, b, c, cx, cy, i, false) else pilotAt(p, a, b, c, cx, cy, i, true),
                .wiener => if (inside(p, x, y, r)) wienerAt(p, a, b, c, d, cx, cy, i, false) else wienerAt(p, a, b, c, d, cx, cy, i, true),
                .down => downAt(p, a, b, x, y, i),
                .up => upAt(p, a, b, c, x, y, i),
                .unpack => unpackAt(p, a, b, c, x, y, i, false),
                .unpack_half => unpackAt(p, a, b, c, x, y, i, true),
                .blend => blendAt(p, a, b, c, x, y, i),
            }
        }
    };
}

/// The place invocation `i` of a pass is: its column and row.
pub inline fn place(p: anytype, i: u32) [2]u32 {
    const unpacking = p.mode == @backingInt(Mode.unpack) or p.mode == @backingInt(Mode.unpack_half) or p.mode == @backingInt(Mode.blend);
    const w = if (unpacking) p.mosaic_width else p.width;
    return .{ i % w, i / w };
}

/// The passes in the order they run, which level's push each takes, and which planes they bind
/// (`Planes`).
pub const Step = struct { mode: Mode, half: bool = false, planes: Planes };
/// The bindings: the mosaic (M), the full level's input (X), variance (V), pilot (P) and
/// estimate (E), the half level's (hX, hV, hP, hE) and the full estimate made small (hB).
pub const Planes = enum {
    /// M, X
    pack_full,
    /// X, V, P, E
    full,
    /// M, hX
    pack_half,
    /// E, hB
    down,
    /// hX, hV, hP, hE
    half,
    /// E, hE, hB
    up,
    /// M, X, E
    unpack,
    /// M, hX, hE
    unpack_half,
    /// M, another mosaic, a mask
    blend,
};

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
        .{ .mode = .pack, .planes = .pack_full },
        .{ .mode = .variance, .planes = .full },
        .{ .mode = .pilot, .planes = .full },
        .{ .mode = .wiener, .planes = .full },
        .{ .mode = .pack, .half = true, .planes = .pack_half },
        .{ .mode = .down, .half = true, .planes = .down },
        .{ .mode = .variance, .half = true, .planes = .half },
        .{ .mode = .pilot, .half = true, .planes = .half },
        .{ .mode = .wiener, .half = true, .planes = .half },
        .{ .mode = .up, .planes = .up },
        .{ .mode = .unpack, .planes = .unpack },
    };
    const fine = [_]Step{ all[0], all[1], all[2], all[3], all[10] };
    const preview = [_]Step{ all[4], all[6], all[7], all[8], .{ .mode = .unpack_half, .planes = .unpack_half } };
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

// --- The CPU driver -------------------------------------------------------------------------

const Plane = struct { v: []f32 };

/// Denoises `mosaic` (normalised and balanced by `m`, its first site (`x`,
/// `y`) of the sensor) in place, its noise `model`, as `s` says; only the half level when
/// `preview` (see `Depth.preview`).
pub fn apply(gpa: Allocator, io: std.Io, mosaic: *Mosaic, x: u32, y: u32, model: Model, m: white_balance.Multipliers, s: Settings, preview: bool) (Allocator.Error || error{Canceled})!void {
    const push = Push.init(model, m, mosaic.cfa, s, mosaic.width, mosaic.height, x, y) orelse return;
    const depth = depthOf(push, preview) orelse return;
    const half = push.half();
    const n: usize = if (depth == .preview) 0 else push.planeLen();
    const hn: usize = if (half) |h| h.planeLen() else 0;
    const planes = try gpa.alloc(f32, 4 * n + 5 * hn);
    defer gpa.free(planes);
    const M: Plane = .{ .v = mosaic.samples };
    var full: [4]Plane = undefined;
    for (&full, 0..) |*f, k| f.* = .{ .v = planes[k * n ..][0..n] };
    var small: [5]Plane = undefined;
    for (&small, 0..) |*f, k| f.* = .{ .v = planes[4 * n + k * hn ..][0..hn] };
    const Ctx = struct {
        push: Push,
        planes: [4]Plane,

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            const unpacking = c.push.mode == @backingInt(Mode.unpack) or c.push.mode == @backingInt(Mode.unpack_half);
            const w = if (unpacking) c.push.mosaic_width else c.push.width;
            for (begin..end) |row| for (0..w) |col| {
                const i: u32 = @intCast(row * w + col);
                if (c.push.cell == 2)
                    Passes(false).site(&c.push, c.planes[0], c.planes[1], c.planes[2], c.planes[3], i, @intCast(col), @intCast(row))
                else
                    Passes(true).site(&c.push, c.planes[0], c.planes[1], c.planes[2], c.planes[3], i, @intCast(col), @intCast(row));
            };
        }
    };
    for (steps(depth)) |st| {
        const p = (if (st.half) half.? else push).with(st.mode);
        const bound: [4]Plane = switch (st.planes) {
            .pack_full => .{ M, full[0], full[0], full[0] },
            .full => full,
            .pack_half => .{ M, small[0], small[0], small[0] },
            .down => .{ full[3], small[4], small[4], small[4] },
            .half => small[0..4].*,
            .up => .{ full[3], small[3], small[4], small[4] },
            .unpack => .{ M, full[0], full[3], full[3] },
            .unpack_half => .{ M, small[0], small[3], small[3] },
            .blend => unreachable, // not a step
        };
        var ctx: Ctx = .{ .push = p, .planes = bound };
        const unpacking = st.mode == .unpack or st.mode == .unpack_half;
        const rows = if (unpacking) p.mosaic_height else p.height;
        try core.parallel.forRange(io, rows, core.parallel.suggestGrain(core.parallel.cpuCount(), rows, 4), &ctx, Ctx.rows);
    }
}

/// `mosaic` moved towards `other` (as large) by `weights`, one per 2 × 2 sites (the mosaic's
/// size halved, rounded down), times `opacity`: `blend`, the same as on the device.
pub fn blend(io: std.Io, mosaic: []f32, other: []const f32, width: u32, height: u32, weights: []const f32, opacity: f32) error{Canceled}!void {
    std.debug.assert(mosaic.len == other.len and mosaic.len == @as(usize, width) * height);
    if (width < 2 or height < 2) return;
    std.debug.assert(weights.len == @as(usize, width / 2) * (height / 2));
    const Ctx = struct {
        push: Push,
        m: Plane,
        o: struct { v: []const f32 },
        w: struct { v: []const f32 },

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            const w = c.push.mosaic_width;
            for (begin..end) |row| for (0..w) |col| {
                const i: u32 = @intCast(row * w + col);
                blendAt(&c.push, c.m, c.o, c.w, @intCast(col), @intCast(row), i);
            };
        }
    };
    var ctx: Ctx = .{ .push = .blending(width, height, opacity), .m = .{ .v = mosaic }, .o = .{ .v = other }, .w = .{ .v = weights } };
    try core.parallel.forRange(io, height, core.parallel.suggestGrain(core.parallel.cpuCount(), height, 4), &ctx, Ctx.rows);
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
    if (cfa.cell() == null) return null;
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
/// against the mean of its nearest of its colour (a difference that is zero on any gradient),
/// whose variance is known from the noise's. On Bayer the four at two sites; on X-Trans the four
/// greens about a lone one, the five reds or blues within two sites. Variance 0: a block left out.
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
            const d = v - if (cfa.width == 2)
                0.25 * (samples[i - 2] + samples[i + 2] + samples[i - 2 * width] + samples[i + 2 * width])
            else if (color == 1) blk: {
                if (cfa.at(x + 1, y) == 1 or cfa.at(x - 1, y) == 1 or cfa.at(x, y + 1) == 1 or cfa.at(x, y - 1) == 1) continue;
                break :blk 0.25 * (samples[i - width - 1] + samples[i - width + 1] + samples[i + width - 1] + samples[i + width + 1]);
            } else blk: {
                var near: f32 = 0;
                for (0..5) |j| for (0..5) |k| {
                    if (cfa.at(@intCast(x + k - 2), @intCast(y + j - 2)) == color) near += samples[i + j * width + k - 2 * width - 2];
                };
                break :blk 0.2 * (near - v);
            };
            sum += v;
            squares += d * d;
            n += 1;
        }
    }
    if (n == 0) return .{ .mean = 0, .variance = 0 };
    const count: f64 = @floatFromInt(n);
    // A lone green's block holds fewer: at `quantile` it reads lower by as much more.
    const spread: f64 = if (cfa.width == 2) 1.25 else if (color == 1) 1.25 * few_bias else 1.2;
    return .{ .mean = @floatCast(sum / count), .variance = @floatCast(squares / count / spread) };
}

/// The share of blocks taken as flat at each level of light.
const quantile = 0.1;
/// What the variance of blocks of pure noise reads at `quantile`, over their true variance.
const quantile_bias: f64 = 0.87;
/// The same for a block's lone greens, over `quantile_bias`.
const few_bias: f64 = 0.95;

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
