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

const Builder = struct {
    points: [128]Font.Point = undefined,
    n: usize = 0,
    ends: [4]u32 = undefined,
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
