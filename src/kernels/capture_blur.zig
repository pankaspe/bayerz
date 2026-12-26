//! The capture blur read from the photo: how soft the lens and the sensor made it, as the
//! standard deviation of a Gaussian, for capture sharpening's radius. Read from the sharpest
//! small points of the raw green sites (glints, stars, specks of light): a Gaussian point falls
//! from its centre by e^(d²/2σ²) at distance d, so the diagonal neighbours (d = √2) give σ.
//! A point must also fall twice as fast (in stops) at distance 2 as on the diagonal, as a
//! Gaussian does: what a single site makes (a hot pixel, a spike of noise) or a point on a lit
//! background does not, and is left out. On X-Trans the points are centred on a green alone among
//! the other colours: its diagonal neighbours are the same, the next greens lie √5 away.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const SensorImage = raw.SensorImage;

/// What a photo shows of its capture blur.
pub const Estimate = struct {
    /// The points measured.
    points: u32,
    /// The blur's standard deviation in pixels, read from the sharpest points, within
    /// `min_sigma` to `max_sigma`; null with too few of them.
    sigma: ?f32,
};

/// Points a photo must show for its blur to be read: with fewer, a soft photo's few points say
/// more about its defocus than its capture.
pub const min_points = 100;
/// The radius a photo can give, at most and at least: beyond, what was read is not the capture
/// (a soft photo) or not to be trusted.
pub const max_sigma: f32 = 1.0;
pub const min_sigma: f32 = 0.4;
/// The share of the sharpest points read: the rest are blurred by more than the capture
/// (defocus, motion, a point that is not a point).
const top_share = 0.02;
/// A point's centre, in the scale from black to white: lit, not clipped.
const lo: f32 = 0.01;
const hi: f32 = 0.9;
/// Its diagonal neighbours above the noise, so their fall is measured; those at distance 2
/// may sink into it (a sharp point falls far there): read as at least this.
const diag_floor: f32 = 0.002;
const floor: f32 = 0.0005;
/// The background's unevenness, at most, as a share of the point's height over it.
const max_uneven: f32 = 0.15;
/// Distance 2 must fall at least this much faster (in stops) than the diagonal: 2 for a
/// Gaussian, 1 for a single bright site.
const min_shape: f32 = 1.6;
const max_shape: f32 = 2.6;
/// On X-Trans, at √5: 2.5 for a Gaussian, 1 for a single site. A sharp point has sunk into the
/// noise there (`diag_floor`): how far it fell is then not known, only that it is as much as `min_shape` asks.
const xtrans_shape = [2]f32{ 2.0, 3.25 };

/// Histogram of ln(centre / diagonal) for the accepted points: 0 to `bins / per_unit`.
const bins = 1200;
const per_unit = 100;

/// Rows of the picture a task reads.
const band_rows = 64;

pub const Error = std.mem.Allocator.Error || error{Canceled};

/// The capture blur of `image`'s picture (its crop), from its raw green sites; null `sigma`
/// for a picture that is not a mosaic.
pub fn estimate(gpa: std.mem.Allocator, io: std.Io, image: SensorImage) Error!Estimate {
    const cfa = image.cfa orelse return .{ .points = 0, .sigma = null };
    if (cfa.cell() == null or image.channels != 1) return .{ .points = 0, .sigma = null };
    const crop = image.crop;
    if (crop.width < 8 or crop.height < 8) return .{ .points = 0, .sigma = null };
    const rows = crop.height - 4;
    const bands = std.math.divCeil(u32, rows, band_rows) catch unreachable;
    const hist = try gpa.alloc([bins]u32, bands);
    defer gpa.free(hist);
    const Ctx = struct {
        image: *const SensorImage,
        cfa: SensorImage.Cfa,
        hist: [][bins]u32,
        rows: u32,

        fn run(c: *const @This(), begin: usize, end: usize) void {
            // The pattern known when compiling: the loop over the sites has no choice to make.
            switch (c.cfa.width == 6) {
                inline else => |six| for (begin..end) |b| c.band(six, @intCast(b)),
            }
        }

        fn band(c: *const @This(), comptime six: bool, b: u32) void {
            const h = &c.hist[b];
            h.* = @splat(0);
            const im = c.image;
            const crop_ = im.crop;
            const first = crop_.y + 2 + b * band_rows;
            const last = crop_.y + 2 + @min((b + 1) * band_rows, c.rows);
            const width: usize = im.width;
            const px = im.pixels;
            const white = im.white[0];
            for (first..last) |yy| {
                const y: u32 = @intCast(yy);
                var x: u32 = crop_.x + 2;
                const step: u32 = if (six) 3 else 2;
                // The first green site of the row; on X-Trans the first lone one, if it has any.
                for (0..step) |_| {
                    if (c.cfa.at(x, y) == 1 and !(six and !lone(c.cfa, x, y))) break;
                    x += 1;
                } else continue;
                while (x + 2 < crop_.x + crop_.width) : (x += step) {
                    const at = y * width + x;
                    const v = px[at];
                    // A peak among its diagonal neighbours, raw: most sites stop here.
                    const d = [4]u16{ px[at - width - 1], px[at - width + 1], px[at + width - 1], px[at + width + 1] };
                    if (!(v > d[0] and v > d[1] and v > d[2] and v > d[3])) continue;
                    // The brightest of the next greens out.
                    const tmax = if (six)
                        @max(px[at - 2 * width - 1], px[at - 2 * width + 1], px[at + 2 * width - 1], px[at + 2 * width + 1], px[at - width - 2], px[at - width + 2], px[at + width - 2], px[at + width + 2])
                    else
                        @max(px[at - 2 * width], px[at + 2 * width], px[at - 2], px[at + 2]);
                    if (!(v > tmax)) continue;
                    const ax = x - im.active_area.x;
                    const ay = y - im.active_area.y;
                    const black = im.black.at(ax, ay, 0, 1);
                    const span_ = white - black;
                    if (!(span_ > 0)) continue;
                    const scale = 1 / span_;
                    const centre = (@as(f32, @floatFromInt(v)) - black) * scale;
                    if (!(centre <= hi)) continue;
                    // The background: the four green sites at (±2, ±2), where a sharp point has
                    // faded; it must be even.
                    const ring = [4]u16{ px[at - 2 * width - 2], px[at - 2 * width + 2], px[at + 2 * width - 2], px[at + 2 * width + 2] };
                    var rmin: u16 = ring[0];
                    var rmax: u16 = ring[0];
                    var rsum: f32 = 0;
                    for (ring) |s| {
                        rmin = @min(rmin, s);
                        rmax = @max(rmax, s);
                        rsum += @floatFromInt(s);
                    }
                    const back = (rsum / 4 - black) * scale;
                    const peak = centre - back;
                    if (!(peak >= lo)) continue;
                    if (!(@as(f32, @floatFromInt(rmax - rmin)) * scale <= max_uneven * peak)) continue;
                    var dmax: u16 = 0;
                    for (d) |s| dmax = @max(dmax, s);
                    const diag = (@as(f32, @floatFromInt(dmax)) - black) * scale - back;
                    const two = @max((@as(f32, @floatFromInt(tmax)) - black) * scale - back, floor);
                    if (!(diag >= diag_floor)) continue;
                    const ld = @log(peak / diag);
                    const l2 = @log(peak / two);
                    const shape: [2]f32 = if (six) .{ if (two > diag_floor) xtrans_shape[0] else min_shape, xtrans_shape[1] } else .{ min_shape, max_shape };
                    if (!(ld > 0) or !(l2 >= shape[0] * ld and l2 <= shape[1] * ld)) continue;
                    const k: usize = @intFromFloat(@min(ld * per_unit, bins - 1));
                    h[k] += 1;
                }
            }
        }
    };
    const ctx: Ctx = .{ .image = &image, .cfa = cfa, .hist = hist, .rows = rows };
    try core.parallel.forRange(io, bands, 1, &ctx, Ctx.run);
    var total: [bins]u64 = @splat(0);
    for (hist) |h| for (&total, h) |*s, n| {
        s.* += n;
    };
    return fromHistogram(&total);
}

/// Whether the green at (`x`, `y`) of an X-Trans mosaic has other colours on all four sides.
fn lone(cfa: SensorImage.Cfa, x: u32, y: u32) bool {
    return cfa.at(x + 1, y) != 1 and cfa.at(x - 1, y) != 1 and cfa.at(x, y + 1) != 1 and cfa.at(x, y - 1) != 1;
}

/// The estimate a histogram of ln(centre / diagonal) gives: the sharpest `top_share` of its
/// points, their median.
fn fromHistogram(total: *const [bins]u64) Estimate {
    var points: u64 = 0;
    for (total) |n| points += n;
    if (points < min_points) return .{ .points = @intCast(@min(points, std.math.maxInt(u32))), .sigma = null };
    const top: u64 = @max(16, @as(u64, @intFromFloat(@ceil(@as(f64, @floatFromInt(points)) * top_share))));
    // The median of the top: half of it above.
    const want = top / 2 + 1;
    var seen: u64 = 0;
    var k: usize = bins;
    while (k > 0) {
        k -= 1;
        seen += total[k];
        if (seen >= want) break;
    }
    const ld = (@as(f32, @floatFromInt(k)) + 0.5) / per_unit;
    // Diagonal: d² = 2, so ln(ratio) = 2 / 2σ² = 1 / σ².
    return .{ .points = @intCast(@min(points, std.math.maxInt(u32))), .sigma = std.math.clamp(1 / @sqrt(ld), min_sigma, max_sigma) };
}

test {
    _ = @import("tests/capture_blur_test.zig");
}
