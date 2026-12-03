//! The Bayerz mark as an outline, drawn like a glyph by the font rasterizer: sharp at every
//! scale. The same drawing as `assets/logo.svg` (a 256-unit square): the square's stroke,
//! slightly rounded, open at the top right, with round ends, made an outline here; the B and
//! the z are IBM Plex Sans SemiBold's. Outer contours wind one way, the counters the other (the
//! rasterizer fills by non-zero winding).

const std = @import("std");
const Font = @import("bz_font").Font;
const glyphs = @import("logo_glyphs.zig");

pub const units = 256;

/// The mark as drawn: for sizes from about 48 pixels.
pub const shape: Font.Shape = .{
    .id = 1,
    .units_per_em = units,
    .contours = .{ .points = &points, .ends = &ends },
};

/// The mark for small sizes (the bar's, `small_px` pixels): the same drawing redrawn on that
/// grid, the square two pixels wide with its edges on whole pixels, the B and the z bolder
/// and simpler so that they stay readable (at 22 pixels the B is ten high).
pub const small: Font.Shape = .{
    .id = 2,
    .units_per_em = units,
    .contours = .{ .points = &small_points, .ends = &small_ends },
};

/// The size `small` is drawn for, logical pixels (whole multiples stay sharp).
pub const small_px = 22;

const built = build(.{});
const points = built.points[0..built.n].*;
const ends = built.ends[0..built.c].*;

/// At 22 pixels one is 256 / 22 units: two pixels of stroke for the square, its outer edges
/// one pixel in.
const px_units: f64 = @as(f64, units) / small_px;
const built_small = build(.{
    .square_stroke = 2 * px_units,
    .left = 2 * px_units,
    .right = units - 2 * px_units,
    .small = true,
});
const small_points = built_small.points[0..built_small.n].*;
const small_ends = built_small.ends[0..built_small.c].*;

/// The drawing's free measures (SVG units): the square's centre line from `left` to `right`
/// both ways, its corners' radius, the strokes' widths.
const Params = struct {
    square_stroke: f64 = 14,
    left: f64 = 24,
    right: f64 = 232,
    radius: f64 = 16,
    /// The B and the z of the small drawing (`drawSmallMarks`).
    small: bool = false,
};

const Builder = struct {
    points: [512]Font.Point = undefined,
    n: usize = 0,
    ends: [8]u32 = undefined,
    c: usize = 0,
    start: usize = 0,

    /// SVG units (y down) into font units (y up, the square's bottom on the baseline).
    fn add(b: *Builder, x: f64, y: f64, on: bool) void {
        b.points[b.n] = .{ .x = @floatCast(x), .y = @floatCast(units - y), .on = on };
        b.n += 1;
    }

    fn line(b: *Builder, x: f64, y: f64) void {
        b.add(x, y, true);
    }

    /// A point and a quadratic, on the 22-pixel grid (`px_units` units a pixel).
    fn gridLine(b: *Builder, x: f64, y: f64) void {
        b.add(x * px_units, y * px_units, true);
    }

    fn gridQuad(b: *Builder, cx: f64, cy: f64, x: f64, y: f64) void {
        b.add(cx * px_units, cy * px_units, false);
        b.add(x * px_units, y * px_units, true);
    }

    /// An arc of centre (`cx`, `cy`) from angle `a0` to `a1` (radians, y down), from the
    /// point already there, in quadratic pieces of at most 45°.
    fn arc(b: *Builder, cx: f64, cy: f64, r: f64, a0: f64, a1: f64) void {
        const pieces: usize = @intFromFloat(@ceil(@abs(a1 - a0) / (std.math.pi / 4.0) - 1e-9));
        const step = (a1 - a0) / @as(f64, @floatFromInt(pieces));
        for (0..pieces) |i| {
            const s = a0 + step * @as(f64, @floatFromInt(i));
            const mid = s + step / 2;
            const k = r / @cos(step / 2);
            b.add(cx + k * @cos(mid), cy + k * @sin(mid), false);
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

fn build(m: Params) Builder {
    @setEvalBranchQuota(200_000);
    var b: Builder = .{};
    const pi = std.math.pi;

    // The square: centre line from (right, 112) down, round the corners, to (132, left);
    // round ends.
    const l = m.left;
    const r = m.right;
    const rad = m.radius;
    const hw = m.square_stroke / 2;
    const ro = rad + hw;
    const ri = rad - hw;
    b.line(r + hw, 112);
    b.line(r + hw, r - rad);
    b.arc(r - rad, r - rad, ro, 0, pi / 2.0);
    b.line(l + rad, r + hw);
    b.arc(l + rad, r - rad, ro, pi / 2.0, pi);
    b.line(l - hw, l + rad);
    b.arc(l + rad, l + rad, ro, pi, 1.5 * pi);
    b.line(132, l - hw);
    b.arc(132, l, hw, 1.5 * pi, 2.5 * pi);
    b.line(l + rad, l + hw);
    b.arc(l + rad, l + rad, ri, 1.5 * pi, pi);
    b.line(l + hw, r - rad);
    b.arc(l + rad, r - rad, ri, pi, pi / 2.0);
    b.line(r - rad, r - hw);
    b.arc(r - rad, r - rad, ri, pi / 2.0, 0);
    b.line(r - hw, 112);
    b.arc(r, 112, hw, pi, 2 * pi);
    // Its last point is the first.
    b.n -= 1;
    b.close(1);

    if (m.small) {
        drawSmallMarks(&b);
        return b;
    }

    // The B and the z, IBM Plex Sans SemiBold's (`logo_glyphs.zig`).
    var from: usize = 0;
    for (glyphs.ends) |e| {
        for (glyphs.points[from..e]) |p| {
            b.points[b.n] = p;
            b.n += 1;
        }
        b.ends[b.c] = @intCast(b.n);
        b.c += 1;
        b.start = b.n;
        from = e;
    }
    return b;
}

/// The B and the z drawn for 22 pixels, in pixels: the B from 6 to 13.4 across and 6 to 16
/// down (stem 2, bars about 2, counters 2), the z from 14.5 to 19.3 and 2 to 7.5 (strokes 1.5).
fn drawSmallMarks(b: *Builder) void {
    b.gridLine(6, 6);
    b.gridLine(10, 6);
    b.gridQuad(12.6, 6, 12.6, 8.4);
    b.gridQuad(12.6, 10.2, 11.2, 10.8);
    b.gridQuad(13.4, 11.4, 13.4, 13.4);
    b.gridQuad(13.4, 16, 10.4, 16);
    b.gridLine(6, 16);
    b.close(1);

    b.gridLine(8, 7.8);
    b.gridLine(9.8, 7.8);
    b.gridQuad(10.7, 7.8, 10.7, 8.75);
    b.gridQuad(10.7, 9.7, 9.8, 9.7);
    b.gridLine(8, 9.7);
    b.close(-1);

    b.gridLine(8, 11.8);
    b.gridLine(10.1, 11.8);
    b.gridQuad(11.4, 11.8, 11.4, 13);
    b.gridQuad(11.4, 14.2, 10.1, 14.2);
    b.gridLine(8, 14.2);
    b.close(-1);

    for ([_][2]f64{ .{ 14.5, 2 }, .{ 19, 2 }, .{ 19, 3.5 }, .{ 16.6, 6 }, .{ 19.3, 6 }, .{ 19.3, 7.5 }, .{ 14.5, 7.5 }, .{ 14.5, 6 }, .{ 16.9, 3.5 }, .{ 14.5, 3.5 } }) |q| b.gridLine(q[0], q[1]);
    b.close(1);
}
