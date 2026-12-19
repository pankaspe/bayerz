//! Small icons drawn like glyphs by the font rasterizer, each on the grid of the size it is
//! shown at, so that its straight edges fall on whole pixels.

const std = @import("std");
const Font = @import("bz_font").Font;

/// The settings' gear, for `gear_px` pixels: eight square teeth round a disc with a hole; the
/// four upright teeth two pixels wide on whole pixels.
pub const gear: Font.Shape = .{
    .id = 3,
    .units_per_em = gear_px,
    .contours = .{ .points = &gear_points, .ends = &gear_ends },
};

pub const gear_px = 14;

const gear_built = buildGear();
const gear_points = gear_built.points[0..gear_built.n].*;
const gear_ends = gear_built.ends[0..gear_built.c].*;

/// Clipped highlights: a disc and eight rays, the upright ones two pixels wide on whole pixels.
pub const sun: Font.Shape = .{
    .id = 4,
    .units_per_em = icon_px,
    .contours = .{ .points = &sun_points, .ends = &sun_ends },
};

/// Clipped shadows: a crescent opening to the upper right.
pub const moon: Font.Shape = .{
    .id = 5,
    .units_per_em = icon_px,
    .contours = .{ .points = &moon_points, .ends = &moon_ends },
};

/// The side of the bar's icons.
pub const icon_px = 14;

const sun_built = buildSun();
const sun_points = sun_built.points[0..sun_built.n].*;
const sun_ends = sun_built.ends[0..sun_built.c].*;
const moon_built = buildMoon();
const moon_points = moon_built.points[0..moon_built.n].*;
const moon_ends = moon_built.ends[0..moon_built.c].*;

/// Back to the defaults: a ring open at the top, turning anticlockwise to an arrowhead.
pub const reset: Font.Shape = .{
    .id = 6,
    .units_per_em = icon_px,
    .contours = .{ .points = &reset_points, .ends = &reset_ends },
};

/// The medium grey theme, between the sun (light) and the moon (dark): a disc half filled.
pub const half_disc: Font.Shape = .{
    .id = 7,
    .units_per_em = icon_px,
    .contours = .{ .points = &half_points, .ends = &half_ends },
};

const reset_built = buildReset();
const reset_points = reset_built.points[0..reset_built.n].*;
const reset_ends = reset_built.ends[0..reset_built.c].*;
const half_built = buildHalf();
const half_points = half_built.points[0..half_built.n].*;
const half_ends = half_built.ends[0..half_built.c].*;

/// A rating's star: five points, filled.
pub const star: Font.Shape = .{
    .id = 8,
    .units_per_em = icon_px,
    .contours = .{ .points = &star_points, .ends = &star_ends },
};

/// A star not given: the same star, outlined.
pub const star_outline: Font.Shape = .{
    .id = 9,
    .units_per_em = icon_px,
    .contours = .{ .points = &star_outline_points, .ends = &star_outline_ends },
};

const star_built = buildStar(false);
const star_points = star_built.points[0..star_built.n].*;
const star_ends = star_built.ends[0..star_built.c].*;
const star_outline_built = buildStar(true);
const star_outline_points = star_outline_built.points[0..star_outline_built.n].*;
const star_outline_ends = star_outline_built.ends[0..star_outline_built.c].*;

const Builder = struct {
    points: [128]Font.Point = undefined,
    n: usize = 0,
    ends: [12]u32 = undefined,
    c: usize = 0,
    start: usize = 0,

    fn add(b: *Builder, x: f64, y: f64, on: bool) void {
        b.points[b.n] = .{ .x = @floatCast(x), .y = @floatCast(y), .on = on };
        b.n += 1;
    }

    /// An arc round (`cx`, `cy`) from the point at `a0` (already there) to `a1`, in
    /// quadratic pieces of at most 45°.
    fn arc(b: *Builder, cx: f64, cy: f64, r: f64, a0: f64, a1: f64) void {
        const pieces: usize = @intFromFloat(@ceil(@abs(a1 - a0) / (std.math.pi / 4.0) - 1e-9));
        const step = (a1 - a0) / @as(f64, @floatFromInt(pieces));
        for (0..pieces) |i| {
            const s = a0 + step * @as(f64, @floatFromInt(i));
            const k = r / @cos(step / 2);
            b.add(cx + k * @cos(s + step / 2), cy + k * @sin(s + step / 2), false);
            b.add(cx + r * @cos(s + step), cy + r * @sin(s + step), true);
        }
    }

    /// Ends a contour, turned to wind `sign` (+1: filled, −1: a hole).
    fn close(b: *Builder, sign: f64) void {
        const pts = b.points[b.start..b.n];
        var area: f64 = 0;
        for (pts, 0..) |p, i| {
            const q = pts[(i + 1) % pts.len];
            area += @as(f64, p.x) * q.y - @as(f64, q.x) * p.y;
        }
        if (area * sign < 0) std.mem.reverse(Font.Point, pts);
        b.ends[b.c] = @intCast(b.n);
        b.c += 1;
        b.start = b.n;
    }
};

fn buildGear() Builder {
    @setEvalBranchQuota(100_000);
    var b: Builder = .{};
    const pi = std.math.pi;
    const c: f64 = gear_px / 2.0;
    // The teeth reach the box's edge; the disc between them; the hole.
    const outer: f64 = c;
    const disc: f64 = 4.9;
    const half: f64 = 1;
    const hole: f64 = 2.1;
    const teeth = 8;
    // Half the angle a tooth takes on the disc.
    const a = std.math.asin(half / disc);
    // Flat tops on the edge: the upright teeth end on whole pixels.
    const top = outer;
    for (0..teeth) |i| {
        const t = 2 * pi * @as(f64, @floatFromInt(i)) / teeth;
        const ux = @cos(t);
        const uy = @sin(t);
        // Across the tooth.
        const vx = -uy;
        const vy = ux;
        if (i == 0) b.add(c + disc * @cos(t - a), c + disc * @sin(t - a), true);
        b.add(c + top * ux - half * vx, c + top * uy - half * vy, true);
        b.add(c + top * ux + half * vx, c + top * uy + half * vy, true);
        b.add(c + disc * @cos(t + a), c + disc * @sin(t + a), true);
        const next = 2 * pi * @as(f64, @floatFromInt(i + 1)) / teeth;
        b.arc(c, c, disc, t + a, next - a);
    }
    // Its last point is the first.
    b.n -= 1;
    b.close(1);
    b.add(c + hole, c, true);
    b.arc(c, c, hole, 0, 2 * pi);
    b.n -= 1;
    b.close(-1);
    return b;
}

fn buildSun() Builder {
    @setEvalBranchQuota(100_000);
    var b: Builder = .{};
    const pi = std.math.pi;
    const c: f64 = icon_px / 2.0;
    const disc: f64 = 2.5;
    b.add(c + disc, c, true);
    b.arc(c, c, disc, 0, 2 * pi);
    b.n -= 1;
    b.close(1);
    // Rays one pixel either side of their middle line; the upright ones from 4 to 7 away,
    // the slanted ones a little nearer, so all look the same length.
    const half: f64 = 1;
    for (0..8) |i| {
        const t = 2 * pi * @as(f64, @floatFromInt(i)) / 8;
        const upright = i % 2 == 0;
        const r0: f64 = if (upright) 4 else 3.9;
        const r1: f64 = if (upright) 7 else 6.3;
        const ux = @cos(t);
        const uy = @sin(t);
        b.add(c + r0 * ux + half * uy, c + r0 * uy - half * ux, true);
        b.add(c + r1 * ux + half * uy, c + r1 * uy - half * ux, true);
        b.add(c + r1 * ux - half * uy, c + r1 * uy + half * ux, true);
        b.add(c + r0 * ux - half * uy, c + r0 * uy + half * ux, true);
        b.close(1);
    }
    return b;
}

fn buildMoon() Builder {
    @setEvalBranchQuota(100_000);
    var b: Builder = .{};
    const pi = std.math.pi;
    const c: f64 = icon_px / 2.0;
    // The moon's disc, and the disc that takes its bite (up and to the right: y grows upward).
    const r1: f64 = 6;
    const r2: f64 = 4.8;
    const dx: f64 = 3.0;
    const dy: f64 = 2.4;
    const d = @sqrt(dx * dx + dy * dy);
    const phi = std.math.atan2(dy, dx);
    // Where the two circles meet: `a` along the line between the centres, `h` across.
    const a = (r1 * r1 - r2 * r2 + d * d) / (2 * d);
    const alpha = std.math.acos(a / r1);
    const h = @sqrt(r1 * r1 - a * a);
    const gamma = std.math.atan2(h, d - a);
    // The outer edge the long way round, then the bite's edge back through the disc.
    b.add(c + r1 * @cos(phi + alpha), c + r1 * @sin(phi + alpha), true);
    b.arc(c, c, r1, phi + alpha, phi - alpha + 2 * pi);
    b.arc(c + dx, c + dy, r2, phi + pi + gamma, phi + pi - gamma);
    b.n -= 1;
    b.close(1);
    return b;
}

fn buildReset() Builder {
    @setEvalBranchQuota(100_000);
    var b: Builder = .{};
    const pi = std.math.pi;
    const c: f64 = icon_px / 2.0;
    const outer: f64 = 5.6;
    const inner: f64 = 4.2;
    const mid = (outer + inner) / 2;
    // From the tail at the upper left, anticlockwise round the bottom, to the head at the
    // upper right (y grows upward).
    const a0: f64 = 135.0 / 180.0 * pi;
    const a1: f64 = 400.0 / 180.0 * pi;
    // The head: wider than the ring, its tip further along the circle.
    const wing: f64 = 1.7;
    const tip = a1 + 2.6 / mid;
    b.add(c + outer * @cos(a0), c + outer * @sin(a0), true);
    b.arc(c, c, outer, a0, a1);
    b.add(c + (outer + wing) * @cos(a1), c + (outer + wing) * @sin(a1), true);
    b.add(c + mid * @cos(tip), c + mid * @sin(tip), true);
    b.add(c + (inner - wing) * @cos(a1), c + (inner - wing) * @sin(a1), true);
    b.add(c + inner * @cos(a1), c + inner * @sin(a1), true);
    b.arc(c, c, inner, a1, a0);
    b.close(1);
    return b;
}

fn buildHalf() Builder {
    @setEvalBranchQuota(100_000);
    var b: Builder = .{};
    const pi = std.math.pi;
    const c: f64 = icon_px / 2.0;
    const r: f64 = 6;
    const hole: f64 = 4.6;
    b.add(c + r, c, true);
    b.arc(c, c, r, 0, 2 * pi);
    b.n -= 1;
    b.close(1);
    // The right half of the inside left open: the left half stays filled.
    b.add(c, c + hole, true);
    b.arc(c, c, hole, pi / 2.0, -pi / 2.0);
    b.close(-1);
    return b;
}

fn buildStar(outline: bool) Builder {
    @setEvalBranchQuota(100_000);
    var b: Builder = .{};
    const c: f64 = icon_px / 2.0;
    // Points up (y up, as glyphs); the centre a little low so the star sits in the box.
    const cy = c - 0.6;
    starPoints(&b, c, cy, c, c * 0.42);
    b.close(1);
    if (outline) {
        // A hole about 1.3 units in from each edge.
        starPoints(&b, c, cy, c - 2.2, (c - 2.2) * 0.42);
        b.close(-1);
    }
    return b;
}

fn starPoints(b: *Builder, cx: f64, cy: f64, outer: f64, inner: f64) void {
    const pi = std.math.pi;
    for (0..10) |i| {
        const r = if (i % 2 == 0) outer else inner;
        const a = pi / 2.0 + pi * @as(f64, @floatFromInt(i)) / 5.0;
        b.add(cx + r * @cos(a), cy + r * @sin(a), true);
    }
}
