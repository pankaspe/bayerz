//! Lateral chromatic aberration: a lens that bends red and blue light a little more or less than
//! green draws their pictures a little larger or smaller, so edges away from the centre get a
//! red or blue fringe on one side and its opposite on the other. Corrected on the raw mosaic,
//! before the demosaic: each red and blue site takes the value its colour has where the shift
//! moved the site's light to.
//!
//! The shift is read from the photo itself: on tiles spread over the picture, the red (and the
//! blue) sites are aligned to the green by least squares on their gradients (red ≈ k · green
//! moved by d + c, so the colours of a tile need not be grey), and one smooth model of the whole
//! frame is fitted to the tiles: a translation plus a radial term in r, r³ and r⁵ from the
//! picture's centre, which is what a lens makes. Tiles that disagree with the model (colour
//! edges, motion, noise) weigh less at each round; with too few tiles left, nothing is done.
//!
//! The value at the shifted place is the green there (interpolated along edges) plus the
//! colour's difference from green, which varies slowly, interpolated between its own sites: on
//! X-Trans, where they lie unevenly, from those within three sites, the nearest counting most.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const Allocator = std.mem.Allocator;
const SensorImage = raw.SensorImage;
const Mosaic = @import("prepare.zig").Mosaic;
const colors = @import("colors.zig");

/// The largest shift corrected, in sites: a model that asks for more was misread.
pub const max_shift: f32 = 8;
/// Past this a model is taken only when a good part of the picture agrees: few lenses do it.
const usual_shift: f32 = 6;
/// How far a site's result reads, in sites: the shift, the sites the colour's difference is read
/// from (X-Trans's), their green.
pub const reach = 14;

/// One colour's shift over the frame, in sites: at a point (u, v) from the centre, in units of
/// half the picture's diagonal (r² = u² + v²), the colour's light comes from
/// (tx + u · s, ty + v · s) sites away, s = a + b r² + c r⁴.
pub const Shift = struct {
    tx: f32 = 0,
    ty: f32 = 0,
    a: f32 = 0,
    b: f32 = 0,
    c: f32 = 0,

    fn params(s: Shift) [terms]f64 {
        return .{ s.tx, s.ty, s.a, s.b, s.c };
    }

    fn of(p: [terms]f64) Shift {
        return .{ .tx = @floatCast(p[0]), .ty = @floatCast(p[1]), .a = @floatCast(p[2]), .b = @floatCast(p[3]), .c = @floatCast(p[4]) };
    }

    pub fn at(s: Shift, u: f32, v: f32) [2]f32 {
        const r2 = u * u + v * v;
        const k = s.a + r2 * (s.b + r2 * s.c);
        return .{ s.tx + u * k, s.ty + v * k };
    }
};

const terms = 5;

/// The shifts of a photo, in its sensor's coordinates.
pub const Model = struct {
    red: Shift = .{},
    blue: Shift = .{},
    /// The picture's centre, in sites of the sensor.
    cx: f32,
    cy: f32,
    /// One over half its diagonal.
    inv_norm: f32,

    /// The centre and scale of `image`'s picture, no shift.
    pub fn frame(image: SensorImage) Model {
        const c = image.crop;
        const w: f32 = @floatFromInt(c.width);
        const h: f32 = @floatFromInt(c.height);
        return .{
            .cx = @as(f32, @floatFromInt(c.x)) + 0.5 * w,
            .cy = @as(f32, @floatFromInt(c.y)) + 0.5 * h,
            .inv_norm = 2 / @sqrt(w * w + h * h),
        };
    }

    /// The largest shift of either colour over the picture (its corners and edges), in sites.
    pub fn largest(m: Model) f32 {
        var most: f32 = 0;
        var k: u32 = 0;
        while (k <= 40) : (k += 1) {
            const t = @as(f32, @floatFromInt(k)) / 40;
            // The diagonal and the two axes, both ways: r from 0 to 1.
            for ([_][2]f32{ .{ t * 0.8, t * 0.6 }, .{ -t * 0.8, -t * 0.6 }, .{ t * 0.8, -t * 0.6 }, .{ -t * 0.8, t * 0.6 }, .{ t * 0.8, 0 }, .{ 0, t * 0.6 }, .{ -t * 0.8, 0 }, .{ 0, -t * 0.6 } }) |p| {
                for ([_]Shift{ m.red, m.blue }) |s| {
                    const d = s.at(p[0], p[1]);
                    most = @max(most, @sqrt(d[0] * d[0] + d[1] * d[1]));
                }
            }
        }
        return most;
    }
};

/// What the photo showed.
pub const Estimate = struct {
    /// Tiles with enough detail to read, and those the model kept.
    tiles: u32 = 0,
    kept: u32 = 0,
    /// The shifts; null when they could not be read, or are too small to matter.
    model: ?Model = null,
    /// The largest shift read, in sites (0 without a model).
    largest: f32 = 0,
};

/// Tiles across and down, and their side in sites (even).
const across = 14;
const down = 10;
const side = 128;
/// Sites read around a tile for the shifted samples.
const pad = 8;
/// A tile is read when the gradients of its green are at least this strong on average (on a
/// scale of 0 to 1 from black to white): detail, not noise.
const min_energy: f32 = 4e-5;
/// Its red (or blue) must follow its green this well (the correlation), else the tile shows
/// colour, not a shifted copy of the same light.
const min_correlation: f32 = 0.7;
/// Sites within this many of a clipped site are left out (a clipped colour has no edge).
const clip_reach = 2;
const clip_level: f32 = 0.97;
/// Fewer tiles than this and nothing is corrected.
const min_tiles = 10;
/// Shifts smaller than this everywhere are not worth the pass.
const min_largest: f32 = 0.1;
/// Rounds of the fit, and the scale (in sites) of a tile's disagreement with the model at
/// which its weight halves.
const rounds = 6;
const robust_scale: f32 = 0.35;
/// What keeps the radial terms small where the tiles say little of them.
const ridge: f64 = 0.02;

/// A tile's normalised samples and green, kept through the rounds.
const Tile = struct {
    /// Its sites, `span × span` around the tile (with `pad`), normalised (black 0, white 1).
    samples: []f32,
    /// The green at every site (interpolated at the red and blue ones).
    green: []f32,
    /// Sites near a clipped one.
    clipped: []bool,
    /// The tile's corner in the sensor, its pattern as seen from there.
    x: u32,
    y: u32,
    cfa: SensorImage.Cfa,
    /// Its centre from the picture's, in half-diagonals.
    u: f32,
    v: f32,
    /// Whether it has detail enough.
    lively: bool = false,
};

const span = side + 2 * pad;

/// One tile's least squares for one colour, around a shift: the shift change `δ` it favours
/// minimises δᵀ·a·δ − 2·bᵀ·δ; scaled so `a`'s trace is 1.
const Normal = struct {
    a: [3]f64 = .{ 0, 0, 0 }, // xx, xy, yy
    b: [2]f64 = .{ 0, 0 },
    ok: bool = false,
};

/// Reads the lateral chromatic aberration of `image` from its picture.
pub fn estimate(gpa: Allocator, io: std.Io, image: SensorImage) (Allocator.Error || error{Canceled})!Estimate {
    const cfa = image.cfa orelse return .{};
    if (cfa.cell() == null or image.channels != 1) return .{};
    const crop = image.crop;
    if (crop.width < across * side or crop.height < down * side) return .{};
    if (!image.active_area.contains(crop)) return .{};
    const frame: Model = .frame(image);

    var tiles: [across * down]Tile = undefined;
    const sites = span * span;
    const store = try gpa.alloc(f32, 2 * sites * tiles.len);
    defer gpa.free(store);
    const flags = try gpa.alloc(bool, sites * tiles.len);
    defer gpa.free(flags);
    for (&tiles, 0..) |*t, k| {
        const col: u32 = @intCast(k % across);
        const row: u32 = @intCast(k / across);
        // Spread from edge to edge (within the pad), on even sites.
        const room_x = crop.width - span;
        const room_y = crop.height - span;
        const x = evenWithin(crop.x, crop.x + room_x * col / (across - 1));
        const y = evenWithin(crop.y, crop.y + room_y * row / (down - 1));
        const cx = @as(f32, @floatFromInt(x)) + 0.5 * span;
        const cy = @as(f32, @floatFromInt(y)) + 0.5 * span;
        t.* = .{
            .samples = store[2 * sites * k ..][0..sites],
            .green = store[2 * sites * k + sites ..][0..sites],
            .clipped = flags[sites * k ..][0..sites],
            .x = x,
            .y = y,
            .cfa = cfa.shifted(x, y),
            .u = (cx - frame.cx) * frame.inv_norm,
            .v = (cy - frame.cy) * frame.inv_norm,
        };
    }
    const Prep = struct {
        image: *const SensorImage,
        tiles: []Tile,

        fn run(c: *const @This(), begin: usize, end: usize) void {
            for (c.tiles[begin..end]) |*t| prepareTile(c.image, t);
        }
    };
    var prep: Prep = .{ .image = &image, .tiles = &tiles };
    try core.parallel.forRange(io, tiles.len, 1, &prep, Prep.run);

    var out: Estimate = .{};
    for (tiles) |t| out.tiles += @intFromBool(t.lively);
    if (out.tiles < min_tiles) return out;

    var model = frame;
    var weights: [2][across * down]f32 = @splat(@splat(1));
    var normals: [2][across * down]Normal = undefined;
    const Round = struct {
        tiles: []const Tile,
        model: *const Model,
        normals: *[2][across * down]Normal,

        fn run(c: *const @This(), begin: usize, end: usize) void {
            for (begin..end) |k| {
                const t = &c.tiles[k];
                if (!t.lively) {
                    c.normals[0][k] = .{};
                    c.normals[1][k] = .{};
                    continue;
                }
                c.normals[0][k] = normalOf(t, 0, c.model.red.at(t.u, t.v));
                c.normals[1][k] = normalOf(t, 2, c.model.blue.at(t.u, t.v));
            }
        }
    };
    var round_from = model;
    for (0..rounds) |_| {
        var round: Round = .{ .tiles = &tiles, .model = &model, .normals = &normals };
        try core.parallel.forRange(io, tiles.len, 1, &round, Round.run);
        for (0..2) |colour| {
            const s = if (colour == 0) model.red else model.blue;
            const fitted = fit(&tiles, &normals[colour], &weights[colour], s) orelse return out;
            if (colour == 0) model.red = fitted else model.blue = fitted;
        }
        // Each tile weighs by how far its own reading lies from the new model.
        for (0..2) |colour| {
            const before = if (colour == 0) round_from.red else round_from.blue;
            const after = if (colour == 0) model.red else model.blue;
            for (tiles, normals[colour], &weights[colour]) |t, n, *w| {
                w.* = robustWeight(n, before.at(t.u, t.v), after.at(t.u, t.v));
            }
        }
        round_from = model;
    }
    // The last round's normals, read at the final model, tell which tiles agree.
    var round: Round = .{ .tiles = &tiles, .model = &model, .normals = &normals };
    try core.parallel.forRange(io, tiles.len, 1, &round, Round.run);
    for (tiles, normals[0], normals[1]) |t, r, b| {
        const dr = model.red.at(t.u, t.v);
        const db = model.blue.at(t.u, t.v);
        if (robustWeight(r, dr, dr) > 0.5 and robustWeight(b, db, db) > 0.5) out.kept += 1;
    }
    if (out.kept < min_tiles) return out;
    const largest = model.largest();
    out.largest = largest;
    if (largest < min_largest or largest > max_shift) return out;
    if (largest > usual_shift and 3 * out.kept < out.tiles) return out;
    out.model = model;
    return out;
}

/// The weight of a tile whose normal, read around shift `read`, meets the model's shift
/// `model` there: by how far apart they are along the directions the tile can tell.
fn robustWeight(n: Normal, read: [2]f32, model: [2]f32) f32 {
    if (!n.ok) return 0;
    const step = solve2(n) orelse return 0;
    const ex = read[0] + step[0] - model[0];
    const ey = read[1] + step[1] - model[1];
    // The distance in the tile's own measure, its strongest direction counting fully.
    const t = 0.5 * (n.a[0] + n.a[2]);
    const most = t + @sqrt(@max(0, 0.25 * (n.a[0] - n.a[2]) * (n.a[0] - n.a[2]) + n.a[1] * n.a[1]));
    const e2 = (n.a[0] * ex * ex + 2 * n.a[1] * ex * ey + n.a[2] * ey * ey) / most;
    const q: f32 = @floatCast(e2 / (robust_scale * robust_scale));
    return 1 / (1 + q);
}

/// The step a tile's normal asks for. A tile whose edges run one way still tells its step
/// across them: a little of the identity keeps the other direction at 0.
fn solve2(n: Normal) ?[2]f64 {
    const e = 1e-3;
    const a0 = n.a[0] + e;
    const a2 = n.a[2] + e;
    const d = a0 * a2 - n.a[1] * n.a[1];
    if (!(d > 0)) return null;
    return .{ (a2 * n.b[0] - n.a[1] * n.b[1]) / d, (a0 * n.b[1] - n.a[1] * n.b[0]) / d };
}

/// The model's terms fitted to the tiles' normals (read around `s`), each tile weighed.
fn fit(tiles: []const Tile, normals: []const Normal, weights: []const f32, s: Shift) ?Shift {
    var h: [terms][terms]f64 = @splat(@splat(0));
    var g: [terms]f64 = @splat(0);
    var used: u32 = 0;
    for (tiles, normals, weights) |t, n, w| {
        if (!n.ok or !(w > 0)) continue;
        used += 1;
        const u: f64 = t.u;
        const v: f64 = t.v;
        const r2 = u * u + v * v;
        // d = M · θ: rows for x and y.
        const mx = [terms]f64{ 1, 0, u, u * r2, u * r2 * r2 };
        const my = [terms]f64{ 0, 1, v, v * r2, v * r2 * r2 };
        const d0 = s.at(t.u, t.v);
        // The tile's target, in the model's terms: a·(Mθ − d0) = b → Mᵀa M θ = Mᵀ(a d0 + b).
        const rx = n.a[0] * d0[0] + n.a[1] * d0[1] + n.b[0];
        const ry = n.a[1] * d0[0] + n.a[2] * d0[1] + n.b[1];
        for (0..terms) |i| {
            const ax = n.a[0] * mx[i] + n.a[1] * my[i];
            const ay = n.a[1] * mx[i] + n.a[2] * my[i];
            for (0..terms) |j| h[i][j] += w * (ax * mx[j] + ay * my[j]);
            g[i] += w * (mx[i] * rx + my[i] * ry);
        }
    }
    if (used < min_tiles) return null;
    for (0..terms) |i| h[i][i] += ridge;
    return Shift.of(solveN(h, g) orelse return null);
}

/// Solves h·x = g (Gaussian elimination with partial pivoting).
fn solveN(h_in: [terms][terms]f64, g_in: [terms]f64) ?[terms]f64 {
    var h = h_in;
    var g = g_in;
    for (0..terms) |col| {
        var best = col;
        for (col + 1..terms) |r| if (@abs(h[r][col]) > @abs(h[best][col])) {
            best = r;
        };
        if (!(@abs(h[best][col]) > 1e-12)) return null;
        std.mem.swap([terms]f64, &h[col], &h[best]);
        std.mem.swap(f64, &g[col], &g[best]);
        for (col + 1..terms) |r| {
            const f = h[r][col] / h[col][col];
            for (col..terms) |c| h[r][c] -= f * h[col][c];
            g[r] -= f * g[col];
        }
    }
    var x: [terms]f64 = undefined;
    var i: usize = terms;
    while (i > 0) {
        i -= 1;
        var sum = g[i];
        for (i + 1..terms) |c| sum -= h[i][c] * x[c];
        x[i] = sum / h[i][i];
        if (!std.math.isFinite(x[i])) return null;
    }
    return x;
}

/// `at` rounded down to an even site, or up when that falls before `first`.
fn evenWithin(first: u32, at: u32) u32 {
    const even = at & ~@as(u32, 1);
    return if (even < first) even + 2 else even;
}

/// Normalises a tile's sites, marks those near a clipped one, interpolates its green and
/// decides whether it has detail.
fn prepareTile(image: *const SensorImage, t: *Tile) void {
    const width: usize = image.width;
    const white = image.white[0];
    for (0..span) |yy| for (0..span) |xx| {
        const x: u32 = t.x + @as(u32, @intCast(xx));
        const y: u32 = t.y + @as(u32, @intCast(yy));
        const black = image.black.at(x - image.active_area.x, y - image.active_area.y, 0, 1);
        const s = (@as(f32, @floatFromInt(image.pixels[y * width + x])) - black) / (white - black);
        t.samples[yy * span + xx] = s;
    };
    @memset(t.clipped, false);
    for (0..span) |yy| for (0..span) |xx| {
        if (!(t.samples[yy * span + xx] >= clip_level)) continue;
        const y0 = yy -| clip_reach;
        const x0 = xx -| clip_reach;
        for (y0..@min(span, yy + clip_reach + 1)) |y| for (x0..@min(span, xx + clip_reach + 1)) |x| {
            t.clipped[y * span + x] = true;
        };
    };
    const pattern = patternOf(t.cfa);
    var energy: f64 = 0;
    var n: u32 = 0;
    for (0..span) |yy| for (0..span) |xx| {
        t.green[yy * span + xx] = greenAt(pattern, Plane{ .v = t.samples }, span, span, @intCast(xx), @intCast(yy));
    };
    for (pad..span - pad) |yy| for (pad..span - pad) |xx| {
        const i = yy * span + xx;
        if (t.clipped[i]) continue;
        const gx = 0.5 * (t.green[i + 1] - t.green[i - 1]);
        const gy = 0.5 * (t.green[i + span] - t.green[i - span]);
        energy += gx * gx + gy * gy;
        n += 1;
    };
    t.lively = n > side * side / 2 and energy / @as(f64, @floatFromInt(n)) >= min_energy;
}

/// Where a mosaic's colours are: on Bayer red's and blue's column and row (0 or 1); on X-Trans
/// (`six`) where its first site is in the canonical pattern.
pub const Pattern = struct {
    red_x: u32 = 0,
    red_y: u32 = 0,
    blue_x: u32 = 1,
    blue_y: u32 = 1,
    six: u32 = 0,
    phase_x: u32 = 0,
    phase_y: u32 = 0,
};

/// Of a Bayer or an X-Trans pattern.
pub fn patternOf(cfa: SensorImage.Cfa) Pattern {
    if (cfa.xtransPhase()) |at| return .{ .six = 1, .phase_x = at[0], .phase_y = at[1] };
    var p: Pattern = .{};
    for (0..2) |y| for (0..2) |x| switch (cfa.colors[y * 2 + x]) {
        0 => {
            p.red_x = @intCast(x);
            p.red_y = @intCast(y);
        },
        2 => {
            p.blue_x = @intCast(x);
            p.blue_y = @intCast(y);
        },
        else => {},
    };
    return p;
}

/// The tile's least squares for colour `colour` (0 red, 2 blue) with its light taken from `d`
/// sites away.
fn normalOf(t: *const Tile, comptime colour: u8, d: [2]f32) Normal {
    const pattern = patternOf(t.cfa);
    const six = pattern.six != 0;
    const px: u32 = if (six) 0 else if (colour == 0) pattern.red_x else pattern.blue_x;
    const py: u32 = if (six) 0 else if (colour == 0) pattern.red_y else pattern.blue_y;
    const step: u32 = if (six) 1 else 2;
    // Sums over the colour's sites p of the tile: its value c, the green g at p − d and its
    // gradient (gx, gy) there.
    var n: f64 = 0;
    var sg: f64 = 0;
    var sc: f64 = 0;
    var sgg: f64 = 0;
    var scc: f64 = 0;
    var sgc: f64 = 0;
    var sx: f64 = 0;
    var sy: f64 = 0;
    var sxx: f64 = 0;
    var sxy: f64 = 0;
    var syy: f64 = 0;
    var sxg: f64 = 0;
    var syg: f64 = 0;
    var sxc: f64 = 0;
    var syc: f64 = 0;
    var yy: u32 = pad + py;
    while (yy < span - pad) : (yy += step) {
        var xx: u32 = pad + px;
        while (xx < span - pad) : (xx += step) {
            const i = yy * span + xx;
            if (t.clipped[i]) continue;
            if (six and t.cfa.at(xx, yy) != colour) continue;
            const qx = @as(f32, @floatFromInt(xx)) - d[0];
            const qy = @as(f32, @floatFromInt(yy)) - d[1];
            const s = sample(t.green, qx, qy) orelse continue;
            const c: f64 = t.samples[i];
            const g: f64 = s[0];
            const gx: f64 = s[1];
            const gy: f64 = s[2];
            n += 1;
            sg += g;
            sc += c;
            sgg += g * g;
            scc += c * c;
            sgc += g * c;
            sx += gx;
            sy += gy;
            sxx += gx * gx;
            sxy += gx * gy;
            syy += gy * gy;
            sxg += gx * g;
            syg += gy * g;
            sxc += gx * c;
            syc += gy * c;
        }
    }
    if (n < side * side / 8) return .{};
    // c ≈ k·g + m over the tile.
    const vg = sgg - sg * sg / n;
    const vc = scc - sc * sc / n;
    const cov = sgc - sg * sc / n;
    if (!(vg > 0 and vc > 0)) return .{};
    if (!(cov / @sqrt(vg * vc) >= min_correlation)) return .{};
    const k = cov / vg;
    const m = (sc - k * sg) / n;
    // c − k·g(p − d − δ) − m ≈ e + k·∇g·δ with e = c − k·g − m: δ minimises Σ (e + k ∇g·δ)².
    // a = k² Σ ∇g∇gᵀ, b = −k Σ ∇g e.
    const a = [3]f64{ k * k * sxx, k * k * sxy, k * k * syy };
    const bx = -k * (sxc - k * sxg - m * sx);
    const by = -k * (syc - k * syg - m * sy);
    const trace = a[0] + a[2];
    if (!(trace > 0)) return .{};
    // The shift grows by δ.
    return .{ .a = .{ a[0] / trace, a[1] / trace, a[2] / trace }, .b = .{ bx / trace, by / trace }, .ok = true };
}

/// The green plane at (x, y) (bilinear) and its gradient there; null outside.
fn sample(green: []const f32, x: f32, y: f32) ?[3]f32 {
    if (!(x >= 1 and y >= 1 and x < span - 2 and y < span - 2)) return null;
    const x0: u32 = @intFromFloat(@floor(x));
    const y0: u32 = @intFromFloat(@floor(y));
    const fx = x - @as(f32, @floatFromInt(x0));
    const fy = y - @as(f32, @floatFromInt(y0));
    const i = y0 * span + x0;
    const g00 = green[i];
    const g10 = green[i + 1];
    const g01 = green[i + span];
    const g11 = green[i + span + 1];
    const g = (g00 * (1 - fx) + g10 * fx) * (1 - fy) + (g01 * (1 - fx) + g11 * fx) * fy;
    // The gradient of the bilinear surface, smoothed by the neighbouring cells.
    const gxa = (g10 - g00) * (1 - fy) + (g11 - g01) * fy;
    const gya = (g01 - g00) * (1 - fx) + (g11 - g10) * fx;
    const gxb = 0.5 * ((green[i + 2] - green[i - 1]) * (1 - fy) + (green[i + span + 2] - green[i + span - 1]) * fy) / 1.5;
    const gyb = 0.5 * ((green[i + 2 * span] - green[i - span]) * (1 - fx) + (green[i + 2 * span + 1] - green[i - span + 1]) * fx) / 1.5;
    return .{ g, 0.5 * (gxa + gxb), 0.5 * (gya + gyb) };
}

/// The green at site (x, y) of a `w × h` mosaic `in` of `pattern`: the site's own at a green
/// site, else the mean of its two green neighbours along the smoother direction (of all four
/// when neither is).
pub inline fn greenAt(pattern: anytype, in: anytype, w: u32, h: u32, x: u32, y: u32) f32 {
    if (pattern.six != 0) return greenAtSix(pattern, in, w, h, x, y);
    const xp = x & 1;
    const yp = y & 1;
    const own = (xp == pattern.red_x and yp == pattern.red_y) or (xp == pattern.blue_x and yp == pattern.blue_y);
    if (!own) return in.v[y * w + x];
    // The neighbours, mirrored at the edges (a neighbour of a red or blue site is green).
    const l = if (x == 0) x + 1 else x - 1;
    const r = if (x + 1 == w) x - 1 else x + 1;
    const u = if (y == 0) y + 1 else y - 1;
    const d = if (y + 1 == h) y - 1 else y + 1;
    const gl = in.v[y * w + l];
    const gr = in.v[y * w + r];
    const gu = in.v[u * w + x];
    const gd = in.v[d * w + x];
    return smoother(gl, gr, gu, gd);
}

/// The mean of two opposite values, across or up and down: by the directions' smoothness, so the
/// choice never jumps.
inline fn smoother(gl: f32, gr: f32, gu: f32, gd: f32) f32 {
    const dh = @abs(gl - gr);
    const dv = @abs(gu - gd);
    const mh = 0.5 * (gl + gr);
    const mv = 0.5 * (gu + gd);
    const wh = 1 / (dh * dh + 1e-8);
    const wv = 1 / (dv * dv + 1e-8);
    return (mh * wh + mv * wv) / (wh + wv);
}

/// On X-Trans a red or blue site has a green on three sides: two opposite ones, and the lone one
/// of its cell. On the fourth, past the cell's edge, the two greens about that place stand for it.
inline fn greenAtSix(pattern: anytype, in: anytype, w: u32, h: u32, x: u32, y: u32) f32 {
    const s = colors.spotOf(pattern.phase_x, pattern.phase_y, x, y);
    if ((s.u == 1) == (s.v == 1)) return in.v[y * w + x];
    // The lone green is `to` sites on, along the cell's row or column.
    const level = s.v == 1;
    const to: i32 = if (level) (if (s.u == 0) 1 else -1) else (if (s.v == 0) 1 else -1);
    const ax: i32 = if (level) to else 0;
    const ay: i32 = if (level) 0 else to;
    const bx: i32 = if (level) 0 else 1;
    const by: i32 = if (level) 1 else 0;
    const a = siteNear(in, w, h, x, y, bx, by);
    const b = siteNear(in, w, h, x, y, -bx, -by);
    // At the border a missing one is read as the one across from it.
    const near = if (holds(w, h, x, y, ax, ay)) siteNear(in, w, h, x, y, ax, ay) else 0.5 * (a + b);
    const far = if (holds(w, h, x, y, -ax, -ay))
        0.5 * (siteNear(in, w, h, x, y, bx - ax, by - ay) + siteNear(in, w, h, x, y, -bx - ax, -by - ay))
    else
        near;
    return smoother(near, far, a, b);
}

inline fn holds(w: u32, h: u32, x: u32, y: u32, dx: i32, dy: i32) bool {
    const sx = @as(i32, @bitCast(x)) + dx;
    const sy = @as(i32, @bitCast(y)) + dy;
    return sx >= 0 and sy >= 0 and sx < @as(i32, @bitCast(w)) and sy < @as(i32, @bitCast(h));
}

/// The site (`dx`, `dy`) from (`x`, `y`), an axis that would leave the mosaic turned back.
inline fn siteNear(in: anytype, w: u32, h: u32, x: u32, y: u32, dx: i32, dy: i32) f32 {
    var sx = @as(i32, @bitCast(x)) + dx;
    var sy = @as(i32, @bitCast(y)) + dy;
    if (sx < 0 or sx >= @as(i32, @bitCast(w))) sx -= 2 * dx;
    if (sy < 0 or sy >= @as(i32, @bitCast(h))) sy -= 2 * dy;
    return in.v[@as(u32, @bitCast(sy)) * w + @as(u32, @bitCast(sx))];
}

pub const Mode = enum(u32) {
    /// The green at every site, into the green plane.
    green,
    /// The shifted red and blue (green copied), into the out plane.
    shift,
};

pub const Push = extern struct {
    count: u32,
    width: u32,
    height: u32,
    mode: u32,
    /// The mosaic's corner in the sensor.
    ox: u32,
    oy: u32,
    red_x: u32,
    red_y: u32,
    blue_x: u32,
    blue_y: u32,
    six: u32,
    phase_x: u32,
    phase_y: u32,
    cx: f32,
    cy: f32,
    inv_norm: f32,
    r_tx: f32,
    r_ty: f32,
    r_a: f32,
    r_b: f32,
    r_c: f32,
    b_tx: f32,
    b_ty: f32,
    b_a: f32,
    b_b: f32,
    b_c: f32,

    /// The passes for `model` on a `width × height` mosaic of `cfa` whose corner is at
    /// (`ox`, `oy`) in the sensor; null when there is nothing to do.
    pub fn init(model: Model, cfa: SensorImage.Cfa, width: u32, height: u32, ox: u32, oy: u32) ?Push {
        if (width < 4 or height < 4 or cfa.cell() == null) return null;
        const p = patternOf(cfa);
        return .{
            .count = width * height,
            .width = width,
            .height = height,
            .mode = 0,
            .ox = ox,
            .oy = oy,
            .red_x = p.red_x,
            .red_y = p.red_y,
            .blue_x = p.blue_x,
            .blue_y = p.blue_y,
            .six = p.six,
            .phase_x = p.phase_x,
            .phase_y = p.phase_y,
            .cx = model.cx,
            .cy = model.cy,
            .inv_norm = model.inv_norm,
            .r_tx = model.red.tx,
            .r_ty = model.red.ty,
            .r_a = model.red.a,
            .r_b = model.red.b,
            .r_c = model.red.c,
            .b_tx = model.blue.tx,
            .b_ty = model.blue.ty,
            .b_a = model.blue.a,
            .b_b = model.blue.b,
            .b_c = model.blue.c,
        };
    }

    pub fn with(p: Push, mode: Mode) Push {
        var out = p;
        out.mode = @backingInt(mode);
        return out;
    }
};

inline fn clampShift(v: f32) f32 {
    return @min(@max(v, -max_shift), max_shift);
}

/// Site `i` of the pass `p` (a pointer to a `Push`): `in` the mosaic, `g` the green plane,
/// `out` the result plane.
pub inline fn site(p: anytype, in: anytype, g: anytype, out: anytype, i: u32) void {
    const w = p.width;
    const h = p.height;
    const x = i % w;
    const y = i / w;
    if (p.mode == @backingInt(Mode.green)) {
        g.v[i] = greenAt(p, in, w, h, x, y);
        return;
    }
    var red = (x & 1) == p.red_x and (y & 1) == p.red_y;
    var blue = (x & 1) == p.blue_x and (y & 1) == p.blue_y;
    if (p.six != 0) {
        const s = colors.spotOf(p.phase_x, p.phase_y, x, y);
        const other = (s.u == 1) != (s.v == 1);
        const is_red = (s.v == 1) == s.red_across;
        red = other and is_red;
        blue = other and !is_red;
    }
    if (!red and !blue) {
        out.v[i] = in.v[i];
        return;
    }
    const fx: f32 = @floatFromInt(x);
    const fy: f32 = @floatFromInt(y);
    const u = (fx + @as(f32, @floatFromInt(p.ox)) - p.cx) * p.inv_norm;
    const v = (fy + @as(f32, @floatFromInt(p.oy)) - p.cy) * p.inv_norm;
    const r2 = u * u + v * v;
    var dx: f32 = 0;
    var dy: f32 = 0;
    if (red) {
        const k = p.r_a + r2 * (p.r_b + r2 * p.r_c);
        dx = p.r_tx + u * k;
        dy = p.r_ty + v * k;
    } else {
        const k = p.b_a + r2 * (p.b_b + r2 * p.b_c);
        dx = p.b_tx + u * k;
        dy = p.b_ty + v * k;
    }
    const qx = fx + clampShift(dx);
    const qy = fy + clampShift(dy);
    if (p.six != 0) {
        out.v[i] = bilinear(g, w, h, qx, qy) + differenceSix(p, in, g, red, qx, qy);
        return;
    }
    const sx = if (red) p.red_x else p.blue_x;
    const sy = if (red) p.red_y else p.blue_y;
    out.v[i] = bilinear(g, w, h, qx, qy) + difference(in, g, w, h, sx, sy, qx, qy);
}

/// The plane `g` at (x, y), bilinear, clamped to the mosaic.
inline fn bilinear(g: anytype, w: u32, h: u32, x: f32, y: f32) f32 {
    const mx: f32 = @floatFromInt(w - 1);
    const my: f32 = @floatFromInt(h - 1);
    const cx = @min(@max(x, 0), mx);
    const cy = @min(@max(y, 0), my);
    const x0: u32 = @intFromFloat(@floor(cx));
    const y0: u32 = @intFromFloat(@floor(cy));
    const x1 = if (x0 + 1 < w) x0 + 1 else x0;
    const y1 = if (y0 + 1 < h) y0 + 1 else y0;
    const tx = cx - @as(f32, @floatFromInt(x0));
    const ty = cy - @as(f32, @floatFromInt(y0));
    const a = g.v[y0 * w + x0] * (1 - tx) + g.v[y0 * w + x1] * tx;
    const b = g.v[y1 * w + x0] * (1 - tx) + g.v[y1 * w + x1] * tx;
    return a * (1 - ty) + b * ty;
}

/// The colour's difference from green (its sites at columns `sx` + 2i, rows `sy` + 2j) at
/// (x, y), bilinear between its sites, clamped to them.
inline fn difference(in: anytype, g: anytype, w: u32, h: u32, sx: u32, sy: u32, x: f32, y: f32) f32 {
    const nx = (w - 1 - sx) / 2 + 1;
    const ny = (h - 1 - sy) / 2 + 1;
    const mx: f32 = @floatFromInt(nx - 1);
    const my: f32 = @floatFromInt(ny - 1);
    const fi = @min(@max((x - @as(f32, @floatFromInt(sx))) * 0.5, 0), mx);
    const fj = @min(@max((y - @as(f32, @floatFromInt(sy))) * 0.5, 0), my);
    const i_0: u32 = @intFromFloat(@floor(fi));
    const j_0: u32 = @intFromFloat(@floor(fj));
    const i_1 = if (i_0 + 1 < nx) i_0 + 1 else i_0;
    const j_1 = if (j_0 + 1 < ny) j_0 + 1 else j_0;
    const tx = fi - @as(f32, @floatFromInt(i_0));
    const ty = fj - @as(f32, @floatFromInt(j_0));
    const r0 = (sy + 2 * j_0) * w;
    const r1 = (sy + 2 * j_1) * w;
    const c0 = sx + 2 * i_0;
    const c1 = sx + 2 * i_1;
    const d00 = in.v[r0 + c0] - g.v[r0 + c0];
    const d10 = in.v[r0 + c1] - g.v[r0 + c1];
    const d01 = in.v[r1 + c0] - g.v[r1 + c0];
    const d11 = in.v[r1 + c1] - g.v[r1 + c1];
    return (d00 * (1 - tx) + d10 * tx) * (1 - ty) + (d01 * (1 - tx) + d11 * tx) * ty;
}

/// Sites on each side of the nearest that `differenceSix` reads.
const near_sites = 3;

/// `difference` on X-Trans: the mean of the colour's sites around (x, y), weighed down to nothing
/// at `near_sites` away and without bound at none, so that a site gives back its own.
inline fn differenceSix(p: anytype, in: anytype, g: anytype, red: bool, x: f32, y: f32) f32 {
    const w: i32 = @bitCast(p.width);
    const h: i32 = @bitCast(p.height);
    const cx: i32 = @intFromFloat(@floor(@min(@max(x, 0), @as(f32, @floatFromInt(w - 1))) + 0.5));
    const cy: i32 = @intFromFloat(@floor(@min(@max(y, 0), @as(f32, @floatFromInt(h - 1))) + 0.5));
    var sum: f32 = 0;
    var weights: f32 = 0;
    var v: i32 = -near_sites;
    while (v <= near_sites) : (v += 1) {
        var u: i32 = -near_sites;
        while (u <= near_sites) : (u += 1) {
            const sx = cx + u;
            const sy = cy + v;
            if (sx < 0 or sy < 0 or sx >= w or sy >= h) continue;
            const s = colors.spotOf(p.phase_x, p.phase_y, @bitCast(sx), @bitCast(sy));
            if ((s.u == 1) == (s.v == 1) or ((s.v == 1) == s.red_across) != red) continue;
            const dx = @as(f32, @floatFromInt(sx)) - x;
            const dy = @as(f32, @floatFromInt(sy)) - y;
            const d2 = dx * dx + dy * dy;
            const left = 1 - d2 * (1.0 / @as(f32, near_sites * near_sites));
            if (!(left > 0)) continue;
            const weight = left * left / (d2 + 1e-6);
            const k: u32 = @bitCast(sy * w + sx);
            sum += weight * (in.v[k] - g.v[k]);
            weights += weight;
        }
    }
    return if (weights > 0) sum / weights else 0;
}

const Plane = struct { v: []f32 };

/// Corrects `mosaic` (whose corner is at (`ox`, `oy`) in the sensor) in place by `model`.
pub fn apply(gpa: Allocator, io: std.Io, mosaic: *Mosaic, model: Model, ox: u32, oy: u32) (Allocator.Error || error{Canceled})!void {
    const push = Push.init(model, mosaic.cfa, mosaic.width, mosaic.height, ox, oy) orelse return;
    const g = try gpa.alloc(f32, mosaic.samples.len);
    defer gpa.free(g);
    const out = try gpa.alloc(f32, mosaic.samples.len);
    defer gpa.free(out);
    const Ctx = struct {
        push: Push,
        in: Plane,
        g: Plane,
        out: Plane,

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            const w = c.push.width;
            for (begin..end) |row| for (0..w) |col| site(&c.push, c.in, c.g, c.out, @intCast(row * w + col));
        }
    };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), push.height, 16);
    inline for (.{ Mode.green, Mode.shift }) |mode| {
        var ctx: Ctx = .{ .push = push.with(mode), .in = .{ .v = mosaic.samples }, .g = .{ .v = g }, .out = .{ .v = out } };
        try core.parallel.forRange(io, push.height, grain, &ctx, Ctx.rows);
    }
    @memcpy(mosaic.samples, out);
}

test {
    _ = @import("tests/chromatic_test.zig");
}
