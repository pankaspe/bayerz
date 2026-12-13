//! A generic coated offset press, Bayerz's own model of one: the colours of paper, inks and
//! overprints are the aims ISO 12647-2 gives for coated paper (rounded public figures, white
//! backing), each ink's dot gain a parabola (14 % at mid tone for cyan, magenta and yellow, 17 %
//! for black), the tones of overlapping dots Demichel's mix of the 16 overprints (Neugebauer,
//! in XYZ), black over another colour their reflectances multiplied above a surface floor. Its
//! separation (Lab to CMYK) is solved by least squares: grey replaced by black as a medium GCR
//! does, 300 % of ink at most. `tables` gives the grids of the profile Bayerz writes for it.

const std = @import("std");
const color = @import("color.zig");
const profile = @import("profile.zig");
const lut = @import("lut.zig");
const parallel = @import("parallel.zig");

const Lab = color.Lab;
const Xyz = color.Xyz;
const white = profile.pcs_white;

/// The most ink anywhere, as a share of one solid: 300 %.
pub const total_ink = 3.0;

/// Aims under D50, 2°: paper; cyan, magenta, yellow, black; the overprints.
const paper_lab: Lab = .{ .l = 95, .a = 0, .b = -2 };
const solids = [16]?Lab{
    paper_lab,
    .{ .l = 55, .a = -37, .b = -50 }, // C
    .{ .l = 48, .a = 74, .b = -3 }, // M
    .{ .l = 24, .a = 22, .b = -46 }, // C + M
    .{ .l = 89, .a = -5, .b = 93 }, // Y
    .{ .l = 50, .a = -65, .b = 27 }, // C + Y
    .{ .l = 47, .a = 68, .b = 48 }, // M + Y
    .{ .l = 23, .a = 0, .b = 0 }, // C + M + Y
    .{ .l = 16, .a = 0, .b = 0 }, // K
    null, null, null, null, null, null, null, // with K: made from the others
};
/// Light the surface of the ink sends back whatever lies under it, as a share of the paper's.
const surface = 0.006;
const dot_gain = [4]f64{ 0.14, 0.14, 0.14, 0.17 };

/// The paper's own XYZ (absolute, D50): the profile's media white.
pub fn paperWhite() Xyz {
    return color.labToXyz(paper_lab, white);
}

pub const Press = struct {
    /// The 16 overprints (bit 0 cyan, 1 magenta, 2 yellow, 3 black), XYZ relative to the
    /// paper (the paper is D50's white).
    primaries: [16]Xyz,
    /// The darkest the press prints, relative.
    black: Xyz,
    black_lab: Lab,
    /// The largest chroma printed at each lightness (`gamut_l` steps from black's to 100) and
    /// hue (`gamut_h` steps around).
    gamut: [gamut_l][gamut_h]f64,

    pub fn init(io: std.Io) std.Io.Cancelable!Press {
        var p: Press = .{ .primaries = undefined, .black = undefined, .black_lab = undefined, .gamut = undefined };
        const paper = paperWhite();
        for (0..9) |i| {
            const abs = color.labToXyz(solids[i].?, white);
            for (0..3) |c| p.primaries[i][c] = abs[c] * white[c] / paper[c];
        }
        const k = p.primaries[8];
        for (9..16) |i| {
            const under = p.primaries[i - 8];
            for (0..3) |c| {
                const s = surface * white[c];
                p.primaries[i][c] = s + (under[c] - s) * (k[c] - s) / (white[c] - s);
            }
        }
        const darkest = p.solve(.{ .l = 0, .a = 0, .b = 0 }, .{ 0.8, 0.7, 0.7, 0.9 });
        p.black = p.forward(darkest.cmyk);
        p.black_lab = color.xyzToLab(p.black, white);
        try parallel.forRange(io, gamut_l, 1, &p, gamutRows);
        return p;
    }

    /// The colour of `cmyk` (each 0 to 1), XYZ relative to the paper.
    pub fn forward(p: *const Press, cmyk: [4]f64) Xyz {
        var a: [4]f64 = undefined;
        for (&a, cmyk, dot_gain) |*e, v, g| {
            const x = std.math.clamp(v, 0, 1);
            e.* = x + 4 * g * x * (1 - x);
        }
        var out: Xyz = @splat(0);
        for (p.primaries, 0..) |prim, i| {
            var w: f64 = 1;
            for (0..4) |c| w *= if (i >> @intCast(c) & 1 == 1) a[c] else 1 - a[c];
            for (0..3) |c| out[c] += w * prim[c];
        }
        return out;
    }

    pub fn lab(p: *const Press, cmyk: [4]f64) Lab {
        return color.xyzToLab(p.forward(cmyk), white);
    }

    pub const Solved = struct { cmyk: [4]f64, delta_e: f64 };

    /// The ink closest to `target` (Lab relative to the paper; ΔE 1976), starting from
    /// `start`: black as the GCR asks when cyan, magenta and yellow can match the colour with
    /// it, else the least black away from that which does; within the total ink.
    pub fn solve(p: *const Press, target: Lab, start: [4]f64) Solved {
        const want_k = blackFor(target);
        var x = start;
        x[3] = want_k;
        x = p.leastSquares(target, want_k, x, false);
        var got = p.lab(x);
        if (distance(got, target) > 0.02) {
            x = p.leastSquares(target, want_k, x, true);
            got = p.lab(x);
        }
        // Over the total by a hair after the penalty: taken off the three colours.
        const total = x[0] + x[1] + x[2] + x[3];
        if (total > total_ink) {
            const over = (total - total_ink) / 3;
            for (x[0..3]) |*v| v.* = @max(v.* - over, 0);
            got = p.lab(x);
        }
        return .{ .cmyk = x, .delta_e = distance(got, target) };
    }

    /// Levenberg-Marquardt from `start`, every step kept inside [0, 1]; black held where it is
    /// unless `free_k`.
    fn leastSquares(p: *const Press, target: Lab, want_k: f64, start: [4]f64, free_k: bool) [4]f64 {
        var x: [4]f64 = undefined;
        for (&x, start) |*v, s| v.* = std.math.clamp(s, 0, 1);
        const unknowns: usize = if (free_k) 4 else 3;
        var r = p.residuals(x, target, want_k);
        var cost = norm(r);
        var mu: f64 = 1e-3;
        var it: usize = 0;
        while (it < 80) : (it += 1) {
            var jac: [5][4]f64 = @splat(@splat(0));
            for (0..unknowns) |j| {
                var xh = x;
                const h: f64 = if (x[j] > 0.5) -1e-5 else 1e-5;
                xh[j] += h;
                const rh = p.residuals(xh, target, want_k);
                for (0..5) |i| jac[i][j] = (rh[i] - r[i]) / h;
            }
            var a: [4][4]f64 = @splat(@splat(0));
            var g: [4]f64 = @splat(0);
            for (0..4) |i| {
                for (0..4) |j| {
                    for (0..5) |n| a[i][j] += jac[n][i] * jac[n][j];
                }
                for (0..5) |n| g[i] += jac[n][i] * r[n];
            }
            for (0..4) |i| a[i][i] += mu * a[i][i] + 1e-12;
            // Held: black unless free, and an ink at a limit the descent would push past.
            for (0..4) |j| {
                const held = (j == 3 and !free_k) or (x[j] <= 0 and g[j] > 0) or (x[j] >= 1 and g[j] < 0);
                if (!held) continue;
                for (0..4) |k| {
                    a[j][k] = 0;
                    a[k][j] = 0;
                }
                a[j][j] = 1;
                g[j] = 0;
            }
            const step = solve4(a, g);
            var next: [4]f64 = undefined;
            var moved: f64 = 0;
            for (&next, x, step) |*n, v, s| {
                n.* = std.math.clamp(v - s, 0, 1);
                moved = @max(moved, @abs(n.* - v));
            }
            const rn = p.residuals(next, target, want_k);
            const cn = norm(rn);
            if (cn < cost) {
                x = next;
                r = rn;
                cost = cn;
                mu = @max(mu / 3, 1e-9);
                if (moved < 1e-9 or cost < 1e-14) break;
            } else {
                mu *= 4;
                if (mu > 1e8) break;
            }
        }
        return x;
    }

    fn residuals(p: *const Press, x: [4]f64, target: Lab, want_k: f64) [5]f64 {
        const got = p.lab(x);
        const total = x[0] + x[1] + x[2] + x[3];
        return .{
            got.l - target.l,
            got.a - target.a,
            got.b - target.b,
            gcr_weight * (x[3] - want_k),
            40 * @max(total - total_ink, 0),
        };
    }

    /// The largest chroma printed at lightness `l` and hue `h` (radians), from the table.
    pub fn chromaAt(p: *const Press, l: f64, h: f64) f64 {
        const lo = p.black_lab.l;
        const fl = std.math.clamp((l - lo) / (100 - lo), 0, 1) * (gamut_l - 1);
        const il: usize = @min(@as(usize, @intFromFloat(fl)), gamut_l - 2);
        const tl = fl - @as(f64, @floatFromInt(il));
        var hh = h / (2 * std.math.pi);
        hh -= @floor(hh);
        const fh = hh * gamut_h;
        const ih: usize = @min(@as(usize, @intFromFloat(fh)), gamut_h - 1);
        const th = fh - @as(f64, @floatFromInt(ih));
        const ih2 = (ih + 1) % gamut_h;
        const a = p.gamut[il][ih] * (1 - th) + p.gamut[il][ih2] * th;
        const b = p.gamut[il + 1][ih] * (1 - th) + p.gamut[il + 1][ih2] * th;
        return a * (1 - tl) + b * tl;
    }

    /// `target` (relative) brought inside the press: lightness clipped to its range, chroma
    /// pressed softly toward the edge from `knee` of it on, hue kept.
    pub fn perceptual(p: *const Press, target: Lab) Lab {
        const l = std.math.clamp(target.l, p.black_lab.l, 100);
        const c = std.math.hypot(target.a, target.b);
        if (c < 1e-9) return .{ .l = l, .a = 0, .b = 0 };
        const h = std.math.atan2(target.b, target.a);
        const most = @max(p.chromaAt(l, h), 1e-6);
        const x = c / most;
        const y = if (x <= knee) x else knee + (1 - knee) * (1 - @exp(-(x - knee) / (1 - knee)));
        const k = y * most / c;
        return .{ .l = l, .a = target.a * k, .b = target.b * k };
    }

    fn gamutRows(p: *Press, begin: usize, end: usize) void {
        for (begin..end) |il| {
            const l = p.black_lab.l + (100 - p.black_lab.l) * @as(f64, @floatFromInt(il)) / (gamut_l - 1);
            var start: [4]f64 = .{ 0.2, 0.2, 0.2, 0 };
            for (0..gamut_h) |ih| {
                const h = 2 * std.math.pi * @as(f64, @floatFromInt(ih)) / gamut_h;
                var lo: f64 = 0;
                var hi: f64 = 140;
                for (0..12) |_| {
                    const mid = (lo + hi) / 2;
                    const s = p.solve(.{ .l = l, .a = mid * @cos(h), .b = mid * @sin(h) }, start);
                    if (s.delta_e < 0.25) {
                        lo = mid;
                        start = s.cmyk;
                    } else hi = mid;
                }
                p.gamut[il][ih] = lo;
            }
        }
    }
};

/// How much the GCR's black counts against ΔE: little, so a colour is matched first and black
/// only chooses among the inks that match it.
const gcr_weight = 0.05;

pub const gamut_l = 26;
pub const gamut_h = 48;
const knee = 0.75;

/// The black a medium GCR puts in a colour: none in light tones, more as it darkens, less as it
/// grows colourful.
fn blackFor(target: Lab) f64 {
    const t = std.math.clamp((85 - target.l) / 75, 0, 1);
    const c = std.math.hypot(target.a, target.b);
    return 0.95 * std.math.pow(f64, t, 1.4) * @max(0, 1 - c / 60);
}

fn sq(x: f64) f64 {
    return x * x;
}

fn distance(a: Lab, b: Lab) f64 {
    return std.math.sqrt(sq(a.l - b.l) + sq(a.a - b.a) + sq(a.b - b.b));
}

fn norm(r: [5]f64) f64 {
    var s: f64 = 0;
    for (r) |v| s += v * v;
    return s;
}

/// `a⁻¹ g` by Gaussian elimination with partial pivoting (`a` symmetric, positive).
fn solve4(a_in: [4][4]f64, g: [4]f64) [4]f64 {
    var a = a_in;
    var b = g;
    for (0..4) |c| {
        var best = c;
        for (c + 1..4) |r| if (@abs(a[r][c]) > @abs(a[best][c])) {
            best = r;
        };
        std.mem.swap([4]f64, &a[c], &a[best]);
        std.mem.swap(f64, &b[c], &b[best]);
        if (@abs(a[c][c]) < 1e-300) return @splat(0);
        for (c + 1..4) |r| {
            const f = a[r][c] / a[c][c];
            for (c..4) |k| a[r][k] -= f * a[c][k];
            b[r] -= f * b[c];
        }
    }
    var x: [4]f64 = undefined;
    var i: usize = 4;
    while (i > 0) {
        i -= 1;
        var s = b[i];
        for (i + 1..4) |k| s -= a[i][k] * x[k];
        x[i] = s / a[i][i];
    }
    return x;
}

// --- The profile's grids ----------------------------------------------------------------

/// Points along each axis of the grids written.
pub const a2b_points = 11;
pub const b2a_perceptual_points = 33;
pub const b2a_colorimetric_points = 17;

/// A lut16 grid: `points` along each of `inputs` axes, `outputs` 16-bit samples a point (the
/// last input varies fastest). Lab is in lut16's legacy encoding.
pub const Grid = struct {
    inputs: u8,
    outputs: u8,
    points: u8,
    data: []u16,
};

/// The grids of the press's profile: A2B0 (perceptual) and A2B1 (colorimetric) from CMYK to
/// Lab, B2A0 and B2A1 back, and the gamut tag (0 inside, 65535 outside).
pub const Tables = struct {
    a2b0: Grid,
    a2b1: Grid,
    b2a0: Grid,
    b2a1: Grid,
    gamut: Grid,

    pub fn deinit(t: *Tables, gpa: std.mem.Allocator) void {
        inline for (.{ "a2b0", "a2b1", "b2a0", "b2a1", "gamut" }) |name| gpa.free(@field(t, name).data);
        t.* = undefined;
    }
};

/// The grids for `p`, a new set the caller frees. The same every time, on any number of threads.
pub fn tables(gpa: std.mem.Allocator, io: std.Io, p: *const Press) (std.mem.Allocator.Error || std.Io.Cancelable)!Tables {
    var t: Tables = undefined;
    t.a2b0 = try grid(gpa, 4, 3, a2b_points);
    errdefer gpa.free(t.a2b0.data);
    t.a2b1 = try grid(gpa, 4, 3, a2b_points);
    errdefer gpa.free(t.a2b1.data);
    t.b2a0 = try grid(gpa, 3, 4, b2a_perceptual_points);
    errdefer gpa.free(t.b2a0.data);
    t.b2a1 = try grid(gpa, 3, 4, b2a_colorimetric_points);
    errdefer gpa.free(t.b2a1.data);
    t.gamut = try grid(gpa, 3, 1, b2a_colorimetric_points);
    errdefer gpa.free(t.gamut.data);
    const job: Job = .{ .p = p, .t = &t };
    try parallel.forRange(io, a2b_points * a2b_points, 4, &job, Job.forward);
    try parallel.forRange(io, b2a_perceptual_points * b2a_perceptual_points, 8, &job, Job.perceptualRows);
    try parallel.forRange(io, b2a_colorimetric_points * b2a_colorimetric_points, 4, &job, Job.colorimetricRows);
    return t;
}

fn grid(gpa: std.mem.Allocator, inputs: u8, outputs: u8, points: u8) std.mem.Allocator.Error!Grid {
    var n: usize = outputs;
    for (0..inputs) |_| n *= points;
    return .{ .inputs = inputs, .outputs = outputs, .points = points, .data = try gpa.alloc(u16, n) };
}

/// `xyz` (relative) moved so the press's black lands on the perceptual reference black.
fn toPerceptual(p: *const Press, xyz: Xyz) Xyz {
    var out: Xyz = undefined;
    for (0..3) |c| {
        const b = lut.perceptual_black[c];
        out[c] = @max(b + (xyz[c] - p.black[c]) * (white[c] - b) / (white[c] - p.black[c]), 0);
    }
    return out;
}

fn fromPerceptual(p: *const Press, xyz: Xyz) Xyz {
    var out: Xyz = undefined;
    for (0..3) |c| {
        const b = lut.perceptual_black[c];
        out[c] = p.black[c] + (xyz[c] - b) * (white[c] - p.black[c]) / (white[c] - b);
    }
    return out;
}

fn legacyLab(xyz: Xyz) [3]u16 {
    const l = color.xyzToLab(xyz, white);
    return .{
        word(l.l * 65280 / 100),
        word((l.a + 128) * 256),
        word((l.b + 128) * 256),
    };
}

fn word(v: f64) u16 {
    return @intFromFloat(@round(std.math.clamp(v, 0, 65535)));
}

/// The Lab a legacy lut16 grid point stands for.
fn nodeLab(points: u8, i: usize, j: usize, k: usize) Lab {
    const last: f64 = @floatFromInt(points - 1);
    const v = [3]f64{ @as(f64, @floatFromInt(i)) / last, @as(f64, @floatFromInt(j)) / last, @as(f64, @floatFromInt(k)) / last };
    // As 16-bit words, the way a reader of the file sees the point.
    var w: [3]f64 = undefined;
    for (&w, v) |*o, x| o.* = @round(x * 65535);
    return .{ .l = @min(w[0] / 65280 * 100, 100), .a = w[1] / 256 - 128, .b = w[2] / 256 - 128 };
}

const Job = struct {
    p: *const Press,
    t: *Tables,

    fn forward(j: *const Job, begin: usize, end: usize) void {
        const n = a2b_points;
        const last: f64 = n - 1;
        for (begin..end) |row| {
            const c = row / n;
            const m = row % n;
            for (0..n) |y| for (0..n) |k| {
                const cmyk = [4]f64{ @as(f64, @floatFromInt(c)) / last, @as(f64, @floatFromInt(m)) / last, @as(f64, @floatFromInt(y)) / last, @as(f64, @floatFromInt(k)) / last };
                const xyz = j.p.forward(cmyk);
                const at = (((row * n) + y) * n + k) * 3;
                j.t.a2b1.data[at..][0..3].* = legacyLab(xyz);
                j.t.a2b0.data[at..][0..3].* = legacyLab(toPerceptual(j.p, xyz));
            };
        }
    }

    fn perceptualRows(j: *const Job, begin: usize, end: usize) void {
        const n = b2a_perceptual_points;
        for (begin..end) |row| {
            var start: [4]f64 = .{ 0.2, 0.2, 0.2, 0.2 };
            for (0..n) |k| {
                const node = nodeLab(n, row / n, row % n, k);
                const rel = color.xyzToLab(fromPerceptual(j.p, color.labToXyz(node, white)), white);
                const s = j.best(j.p.perceptual(rel), &start);
                const at = (row * n + k) * 4;
                for (0..4) |c| j.t.b2a0.data[at + c] = word(s.cmyk[c] * 65535);
            }
        }
    }

    fn colorimetricRows(j: *const Job, begin: usize, end: usize) void {
        const n = b2a_colorimetric_points;
        for (begin..end) |row| {
            var start: [4]f64 = .{ 0.2, 0.2, 0.2, 0.2 };
            for (0..n) |k| {
                const node = nodeLab(n, row / n, row % n, k);
                const s = j.best(node, &start);
                const at = (row * n + k) * 4;
                for (0..4) |c| j.t.b2a1.data[at + c] = word(s.cmyk[c] * 65535);
                j.t.gamut.data[row * n + k] = if (s.delta_e > 1.5) 65535 else 0;
            }
        }
    }

    /// The solve from the last point of the row, or from a neutral start when that is better.
    fn best(j: *const Job, target: Lab, start: *[4]f64) Press.Solved {
        var s = j.p.solve(target, start.*);
        if (s.delta_e > 0.5) {
            const again = j.p.solve(target, .{ 0.3, 0.3, 0.3, blackFor(target) });
            if (again.delta_e < s.delta_e) s = again;
        }
        start.* = s.cmyk;
        return s;
    }
};

test {
    _ = @import("tests/press_test.zig");
}
