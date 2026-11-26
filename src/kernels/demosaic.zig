//! Demosaicing of a Bayer mosaic into RGB.
//!
//! `rcd` follows the structure of ratio corrected demosaicing (Sanz Rodríguez): a low-pass
//! of the mosaic corrects, by a ratio, the green that each neighbour offers for a red or blue
//! site; four such estimates are weighted by their gradients and blended between vertical
//! and horizontal by a direction statistic; red and blue follow as colour differences from
//! the green, along diagonals first, then across green sites. The direction statistic and the
//! weights are Bayerz's own: the result is not that program's, bit for bit.
//!
//! The work goes tile by tile, each in a few cache-sized planes with a halo around it; the
//! halo of a tile at the image's edge is the image mirrored, which keeps the pattern's
//! phase. `bilinear` is the floor every quality check is measured against, and `superpixel`
//! the half-size path for thumbnails.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Mosaic = @import("prepare.zig").Mosaic;
const Image = core.Image;
const Pixel = core.Pixel;

pub const Error = error{
    /// The pattern is not a 2 × 2 Bayer pattern.
    NotBayer,
    /// A side shorter than 2: there is no mirror to take a border from.
    TooSmall,
    /// The output is not the mosaic's size.
    SizeMismatch,
    Canceled,
} || Image.InitError;

/// RGB from the mosaic, in a new image (alpha 1).
pub fn rcd(gpa: Allocator, io: std.Io, mosaic: Mosaic) Error!Image {
    var out = try Image.init(gpa, mosaic.width, mosaic.height);
    errdefer out.deinit(gpa);
    try rcdInto(io, mosaic, out);
    return out;
}

/// `rcd` into `out`, which must have the mosaic's size.
pub fn rcdInto(io: std.Io, mosaic: Mosaic, out: Image) Error!void {
    return run(default_tile, io, mosaic, out);
}

/// Side of a tile's interior, in pixels. Even, so every tile starts on the pattern's phase.
const default_tile = 64;

/// Pixels of context a tile needs on each side: the deepest chain of reads (green at the
/// ring of pixels around the tile's green sites, each from a 9-tap window) is 6 deep.
const halo = 6;

fn check(mosaic: Mosaic, out: Image) Error!void {
    if (!mosaic.cfa.isBayer()) return error.NotBayer;
    if (mosaic.width < 2 or mosaic.height < 2) return error.TooSmall;
    if (out.width != mosaic.width or out.height != mosaic.height) return error.SizeMismatch;
}

/// `rcd` with tiles of `tile` pixels (even); a tile's size must not change the result, which
/// is what the tests use it to check.
pub fn run(comptime tile: usize, io: std.Io, mosaic: Mosaic, out: Image) Error!void {
    comptime std.debug.assert(tile % 2 == 0 and tile >= 2);
    try check(mosaic, out);
    const tiles_x = std.math.divCeil(usize, mosaic.width, tile) catch unreachable;
    const tiles_y = std.math.divCeil(usize, mosaic.height, tile) catch unreachable;
    const ctx: Context = .{ .mosaic = &mosaic, .out = out, .tiles_x = tiles_x };
    try core.parallel.forRange(io, tiles_x * tiles_y, 1, &ctx, struct {
        fn band(c: *const Context, begin: usize, end: usize) void {
            var scratch: Tiler(tile).Scratch = undefined;
            for (begin..end) |t| Tiler(tile).process(c, t % c.tiles_x * tile, t / c.tiles_x * tile, &scratch);
        }
    }.band);
}

const Context = struct {
    mosaic: *const Mosaic,
    out: Image,
    tiles_x: usize,
};

/// What the GPU entry point receives as push constants. The GPU does the work in six
/// passes over the whole picture, planes in memory instead of a tile's scratch; `pass` says
/// which (the same formulas, in the same order).
pub const Push = extern struct {
    width: u32,
    height: u32,
    /// The colours of the four sites of the 2 × 2 pattern, one per byte, row by row.
    colors: u32,
    pass: u32,

    /// The passes, in order: low-pass; direction; its smoothing; green; red and blue along
    /// diagonals; red and blue at green sites, and the output.
    pub const passes = 6;

    pub fn init(mosaic: Mosaic, pass: u32) Push {
        const c = mosaic.cfa.colors;
        return .{
            .width = mosaic.width,
            .height = mosaic.height,
            .colors = @as(u32, c[0]) | @as(u32, c[1]) << 8 | @as(u32, c[2]) << 16 | @as(u32, c[3]) << 24,
            .pass = pass,
        };
    }
};

/// The value that makes a division by a tiny sum safe, for values that run from 0 to 1.
pub const eps: f32 = 1e-5;

/// Below this (squared) difference of green two neighbours count as alike: a floor of noise,
/// so that flat noisy areas average their neighbours instead of favouring those that happen
/// to match. Chosen on real photographs (`demosaic-eval`); 1e-4 to 2e-3 give nearly the same.
pub const weight_floor: f32 = 5e-4;

/// `i` mirrored into [0, n): about the first and last pixel, so a pixel keeps the parity of
/// its coordinate and with it its colour. Any `i`, however far.
fn mirror(i: i64, n: usize) usize {
    const period: i64 = 2 * (@as(i64, @intCast(n)) - 1);
    const m = @mod(i, period);
    return @intCast(if (m >= n) period - m else m);
}

fn Tiler(comptime tile: usize) type {
    return struct {
        /// The side of the working region: a tile and its halo.
        const side = tile + 2 * halo;
        const Plane = [side * side]f32;

        const Scratch = struct {
            /// The mosaic, mirrored past the image's edge.
            cfa: Plane,
            /// A low-pass of it, of the values above 0.
            lpf: Plane,
            /// How much the vertical activity dominates the horizontal, before smoothing.
            raw: Plane,
            /// The share of the vertical estimate: 1 interpolates along columns.
            vertical: Plane,
            r: Plane,
            g: Plane,
            b: Plane,
        };

        const S = side;

        fn process(c: *const Context, x0: usize, y0: usize, s: *Scratch) void {
            const m = c.mosaic;
            const w: usize = @min(tile, m.width - x0);
            const h: usize = @min(tile, m.height - y0);
            const rw = w + 2 * halo;
            const rh = h + 2 * halo;
            const colors = m.cfa.colors;

            // The mosaic around the tile.
            for (0..rh) |j| {
                const sy = mirror(@as(i64, @intCast(y0 + j)) - halo, m.height);
                const src = m.samples[sy * m.width ..][0..m.width];
                const dst = s.cfa[j * S ..][0..rw];
                const left: i64 = @as(i64, @intCast(x0)) - halo;
                if (left >= 0 and left + @as(i64, @intCast(rw)) <= m.width) {
                    @memcpy(dst, src[@intCast(left)..][0..rw]);
                } else {
                    for (dst, 0..) |*d, i| d.* = src[mirror(left + @as(i64, @intCast(i)), m.width)];
                }
            }

            // The low-pass: 1-2-1 both ways.
            for (1..rh - 1) |j| for (1..rw - 1) |i| {
                const p = j * S + i;
                const n = pos(s.cfa[p - S]);
                const so = pos(s.cfa[p + S]);
                s.lpf[p] = 0.25 * pos(s.cfa[p]) + 0.125 * (n + so + pos(s.cfa[p - 1]) + pos(s.cfa[p + 1])) +
                    0.0625 * (pos(s.cfa[p - S - 1]) + pos(s.cfa[p - S + 1]) + pos(s.cfa[p + S - 1]) + pos(s.cfa[p + S + 1]));
            };

            // Direction: how much more the mosaic changes along rows than along columns.
            for (3..rh - 3) |j| for (3..rw - 3) |i| {
                const p = j * S + i;
                const v = activity(&s.cfa, p, S);
                const hz = activity(&s.cfa, p, 1);
                s.raw[p] = (hz + eps * eps) / (v + hz + 2 * eps * eps);
            };
            // Smoothed: the more decided of the pixel's own and its diagonal neighbours' opinion.
            for (4..rh - 4) |j| for (4..rw - 4) |i| {
                const p = j * S + i;
                const own = s.raw[p];
                const around = 0.25 * (s.raw[p - S - 1] + s.raw[p - S + 1] + s.raw[p + S - 1] + s.raw[p + S + 1]);
                s.vertical[p] = if (@abs(0.5 - own) >= @abs(0.5 - around)) own else around;
            };

            // Green: as sampled, and at red and blue sites estimated four ways.
            for (4..rh - 4) |j| for (4..rw - 4) |i| {
                const p = j * S + i;
                s.g[p] = if (colorAt(colors, i, j) == 1) s.cfa[p] else greenAt(s, p);
            };

            // Red and blue where the filter had the other one, along diagonals.
            for (5..rh - 5) |j| for (5..rw - 5) |i| {
                const p = j * S + i;
                switch (colorAt(colors, i, j)) {
                    0 => {
                        s.r[p] = s.cfa[p];
                        s.b[p] = s.g[p] + diagonal(s, p);
                    },
                    2 => {
                        s.b[p] = s.cfa[p];
                        s.r[p] = s.g[p] + diagonal(s, p);
                    },
                    else => {},
                }
            };

            // Red and blue at green sites, across the cardinal neighbours; then out.
            for (halo..halo + h) |j| {
                const out_row = c.out.row(@intCast(y0 + j - halo));
                for (halo..halo + w) |i| {
                    const p = j * S + i;
                    if (colorAt(colors, i, j) == 1) {
                        s.r[p] = s.g[p] + cardinal(&s.r, &s.g, p);
                        s.b[p] = s.g[p] + cardinal(&s.b, &s.g, p);
                    }
                    out_row[x0 + i - halo] = .{ s.r[p], s.g[p], s.b[p], 1 };
                }
            }
        }

        fn pos(v: f32) f32 {
            return @max(v, 0);
        }

        /// How much the samples along `step` change around `p`: squared differences between
        /// samples of one colour (two apart, or on both sides of `p`), the middle ones counting more.
        fn activity(cfa: *const Plane, p: usize, step: usize) f32 {
            const a = cfa[p - 3 * step] - cfa[p - step];
            const b = cfa[p - 2 * step] - cfa[p];
            const d = cfa[p - step] - cfa[p + step];
            const e = cfa[p] - cfa[p + 2 * step];
            const f = cfa[p + step] - cfa[p + 3 * step];
            return a * a + 2 * (b * b + d * d + e * e) + f * f;
        }

        /// One cardinal estimate of the green at the site `p`: the neighbour's green, put
        /// at the level of `p` by the ratio of the low-passes there and two sites away.
        fn estimate(s: *const Scratch, p: usize, step: isize) f32 {
            const near: usize = @intCast(@as(isize, @intCast(p)) + step);
            const far: usize = @intCast(@as(isize, @intCast(p)) + 2 * step);
            return s.cfa[near] * (2 * s.lpf[p] / (eps + s.lpf[p] + s.lpf[far]));
        }

        /// The change along `step` toward one side, for weighting that side's estimate.
        fn gradient(cfa: *const Plane, p: usize, comptime sign: isize, step: usize) f32 {
            const at = struct {
                fn f(base: usize, k: isize, st: usize) usize {
                    return @intCast(@as(isize, @intCast(base)) + k * @as(isize, @intCast(st)));
                }
            }.f;
            return eps + @abs(cfa[at(p, sign, step)] - cfa[at(p, -sign, step)]) +
                @abs(cfa[p] - cfa[at(p, 2 * sign, step)]) +
                @abs(cfa[at(p, sign, step)] - cfa[at(p, 3 * sign, step)]) +
                @abs(cfa[at(p, 2 * sign, step)] - cfa[at(p, 4 * sign, step)]);
        }

        fn greenAt(s: *const Scratch, p: usize) f32 {
            const north = estimate(s, p, -@as(isize, S));
            const south = estimate(s, p, S);
            const west = estimate(s, p, -1);
            const east = estimate(s, p, 1);
            const ng = gradient(&s.cfa, p, -1, S);
            const sg = gradient(&s.cfa, p, 1, S);
            const wg = gradient(&s.cfa, p, -1, 1);
            const eg = gradient(&s.cfa, p, 1, 1);
            const vert = (sg * north + ng * south) / (ng + sg);
            const horz = (eg * west + wg * east) / (wg + eg);
            const v = s.vertical[p];
            const g = v * vert + (1 - v) * horz;
            // Not beyond the greens around it.
            const lo = @min(@min(s.cfa[p - S], s.cfa[p + S]), @min(s.cfa[p - 1], s.cfa[p + 1]));
            const hi = @max(@max(s.cfa[p - S], s.cfa[p + S]), @max(s.cfa[p - 1], s.cfa[p + 1]));
            return std.math.clamp(g, lo, hi);
        }

        /// The weight of a neighbour whose green differs from the site's by `step`: the more it
        /// does, the likelier an edge lies between them.
        fn similarity(step: f32) f32 {
            return 1 / (weight_floor + step * step);
        }

        /// The colour difference (the other colour minus green) at the site `p`, from its
        /// four diagonal neighbours, which have that other colour, each counting as much as its
        /// green resembles the site's.
        fn diagonal(s: *const Scratch, p: usize) f32 {
            var num: f32 = 0;
            var den: f32 = 0;
            inline for (.{ -@as(isize, S) - 1, -@as(isize, S) + 1, @as(isize, S) - 1, @as(isize, S) + 1 }) |o| {
                const k: usize = @intCast(@as(isize, @intCast(p)) + o);
                const w = similarity(s.g[k] - s.g[p]);
                num += w * (s.cfa[k] - s.g[k]);
                den += w;
            }
            return num / den;
        }

        /// The colour difference at a green site, from its cardinal neighbours, weighted the
        /// same way.
        fn cardinal(plane: *const Plane, g: *const Plane, p: usize) f32 {
            var num: f32 = 0;
            var den: f32 = 0;
            inline for (.{ -@as(isize, S), @as(isize, S), -1, 1 }) |o| {
                const k: usize = @intCast(@as(isize, @intCast(p)) + o);
                const w = similarity(g[k] - g[p]);
                num += w * (plane[k] - g[k]);
                den += w;
            }
            return num / den;
        }

        /// The colour of the site (i, j) of the region: its origin is on the pattern's phase.
        fn colorAt(colors: [64]u8, i: usize, j: usize) u8 {
            return colors[(j & 1) * 2 + (i & 1)];
        }
    };
}

/// The mosaic with each missing colour the mean of the samples of that colour in the 3 × 3
/// around: the floor of quality, and what a result is compared with.
pub fn bilinear(gpa: Allocator, io: std.Io, mosaic: Mosaic) Error!Image {
    var out = try Image.init(gpa, mosaic.width, mosaic.height);
    errdefer out.deinit(gpa);
    try check(mosaic, out);
    const ctx: Context = .{ .mosaic = &mosaic, .out = out, .tiles_x = 1 };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), mosaic.height, 16);
    try core.parallel.forRange(io, mosaic.height, grain, &ctx, struct {
        fn band(c: *const Context, begin: usize, end: usize) void {
            const m = c.mosaic;
            for (begin..end) |y| for (0..m.width) |x| {
                var sum: [3]f32 = @splat(0);
                var count: [3]f32 = @splat(0);
                for (0..3) |dy| for (0..3) |dx| {
                    const sx = mirror(@as(i64, @intCast(x + dx)) - 1, m.width);
                    const sy = mirror(@as(i64, @intCast(y + dy)) - 1, m.height);
                    const color = m.cfa.colors[(sy & 1) * 2 + (sx & 1)];
                    sum[color] += m.samples[sy * m.width + sx];
                    count[color] += 1;
                };
                const own = m.cfa.colors[(y & 1) * 2 + (x & 1)];
                var px: [4]f32 = .{ 0, 0, 0, 1 };
                for (0..3) |k| px[k] = if (k == own) m.samples[y * m.width + x] else sum[k] / count[k];
                c.out.row(@intCast(y))[x] = px;
            };
        }
    }.band);
    return out;
}

/// What the GPU superpixel entry point receives as push constants.
pub const SuperpixelPush = extern struct {
    /// The mosaic's width (its row length).
    width: u32,
    /// The result's size: the mosaic's halved, rounded down.
    out_width: u32,
    out_height: u32,
    /// The colours of the four sites of the 2 × 2 pattern, one per byte, row by row.
    colors: u32,

    pub fn init(mosaic: Mosaic) SuperpixelPush {
        const c = mosaic.cfa.colors;
        return .{
            .width = mosaic.width,
            .out_width = mosaic.width / 2,
            .out_height = mosaic.height / 2,
            .colors = @as(u32, c[0]) | @as(u32, c[1]) << 8 | @as(u32, c[2]) << 16 | @as(u32, c[3]) << 24,
        };
    }
};

/// Pixel (`x`, `y`) of the half-size picture: the red and blue sample of its 2 × 2 cell and the
/// mean of its two greens. `src.v[i]` is site `i` of the mosaic. No run-time indexing of an
/// array (the GPU cannot): each site adds to the colour its pattern says.
pub inline fn superpixelAt(src: anytype, width: u32, colors: u32, x: u32, y: u32) core.Pixel {
    const top = 2 * y * width + 2 * x;
    const bottom = top + width;
    const sites = [4]u32{ top, top + 1, bottom, bottom + 1 };
    var r: f32 = 0;
    var greens: f32 = 0;
    var b: f32 = 0;
    inline for (sites, 0..) |i, s| {
        const v = src.v[i];
        const color = (colors >> (8 * s)) & 0xff;
        if (color == 0) r += v else if (color == 1) greens += v else b += v;
    }
    return .{ r, greens / 2, b, 1 };
}

/// Half-size RGB for thumbnails: each 2 × 2 cell is one pixel, its red and blue sample and
/// the mean of its two greens. `out` has the mosaic's size halved, rounded down.
pub fn superpixel(io: std.Io, mosaic: Mosaic, out: Image) Error!void {
    if (!mosaic.cfa.isBayer()) return error.NotBayer;
    if (out.width != mosaic.width / 2 or out.height != mosaic.height / 2) return error.SizeMismatch;
    const ctx: Context = .{ .mosaic = &mosaic, .out = out, .tiles_x = 1 };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), out.height, 16);
    try core.parallel.forRange(io, out.height, grain, &ctx, struct {
        fn band(c: *const Context, begin: usize, end: usize) void {
            const m = c.mosaic;
            const p = SuperpixelPush.init(m.*);
            const src: struct { v: []const f32 } = .{ .v = m.samples };
            for (begin..end) |y| {
                for (c.out.row(@intCast(y)), 0..) |*px, x| px.* = superpixelAt(src, p.width, p.colors, @intCast(x), @intCast(y));
            }
        }
    }.band);
}

test {
    _ = @import("tests/demosaic_test.zig");
}
