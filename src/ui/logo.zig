//! The Bayerz mark as an outline, drawn like a glyph by the font rasterizer: sharp at every
//! scale. The same drawing as `assets/logo.svg` (a 256-unit square): the rounded square's
//! stroke open at the top right, with round ends; the B, its counters cut; the z's stroke with
//! mitred corners. Strokes are made outlines here; all contours wind one way, the counters the
//! other (the rasterizer fills by non-zero winding).

const std = @import("std");
const Font = @import("bz_font").Font;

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
    square_stroke: f64 = 10,
    left: f64 = 24,
    right: f64 = 232,
    radius: f64 = 48,
    z_stroke: f64 = 11,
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

    /// A cubic from the point already there, as two quadratics (each half's control points
    /// averaged: close enough at these sizes).
    fn cubic(b: *Builder, x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64) void {
        const p0 = b.points[b.n - 1];
        const x0: f64 = p0.x;
        const y0: f64 = units - @as(f64, p0.y);
        // De Casteljau at one half.
        const ax = (x0 + x1) / 2;
        const ay = (y0 + y1) / 2;
        const bx = (x1 + x2) / 2;
        const by = (y1 + y2) / 2;
        const cx = (x2 + x3) / 2;
        const cy = (y2 + y3) / 2;
        const dx = (ax + bx) / 2;
        const dy = (ay + by) / 2;
        const ex = (bx + cx) / 2;
        const ey = (by + cy) / 2;
        const mx = (dx + ex) / 2;
        const my = (dy + ey) / 2;
        b.add((3 * (ax + dx) - (x0 + mx)) / 4, (3 * (ay + dy) - (y0 + my)) / 4, false);
        b.add(mx, my, true);
        b.add((3 * (ex + cx) - (mx + x3)) / 4, (3 * (ey + cy) - (my + y3)) / 4, false);
        b.add(x3, y3, true);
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

    // The B, moved to (66, 72) and scaled by 1.3.
    const T = struct {
        fn p(x: f64, y: f64) Pt {
            return .{ .x = 66 + 1.3 * x, .y = 72 + 1.3 * y };
        }
    };
    {
        const s = T.p(0, 0);
        b.line(s.x, s.y);
        const h = T.p(28, 0);
        b.line(h.x, h.y);
        cubicT(&b, T.p(47, 0), T.p(56, 11), T.p(56, 24));
        cubicT(&b, T.p(56, 34), T.p(51, 41), T.p(43, 44));
        cubicT(&b, T.p(53, 47), T.p(60, 55), T.p(60, 66));
        cubicT(&b, T.p(60, 82), T.p(47, 90), T.p(28, 90));
        const e = T.p(0, 90);
        b.line(e.x, e.y);
        b.close(1);
    }
    {
        const s = T.p(16, 14);
        b.line(s.x, s.y);
        const v = T.p(16, 38);
        b.line(v.x, v.y);
        const h = T.p(27, 38);
        b.line(h.x, h.y);
        cubicT(&b, T.p(36, 38), T.p(41, 33), T.p(41, 26));
        cubicT(&b, T.p(41, 19), T.p(36, 14), T.p(27, 14));
        b.close(-1);
    }
    {
        const s = T.p(16, 52);
        b.line(s.x, s.y);
        const v = T.p(16, 76);
        b.line(v.x, v.y);
        const h = T.p(29, 76);
        b.line(h.x, h.y);
        cubicT(&b, T.p(40, 76), T.p(45, 71), T.p(45, 64));
        cubicT(&b, T.p(45, 57), T.p(40, 52), T.p(29, 52));
        b.close(-1);
    }

    // The z: (172, 34) → (211, 34) → (172, 82) → (214, 82), 11 wide, mitred, cut square.
    {
        const line_pts = [_]Pt{ .{ .x = 172, .y = 34 }, .{ .x = 211, .y = 34 }, .{ .x = 172, .y = 82 }, .{ .x = 214, .y = 82 } };
        const h = m.z_stroke / 2;
        var normals: [3]Pt = undefined;
        for (0..3) |i| {
            const dx = line_pts[i + 1].x - line_pts[i].x;
            const dy = line_pts[i + 1].y - line_pts[i].y;
            const len = @sqrt(dx * dx + dy * dy);
            normals[i] = .{ .x = -dy / len, .y = dx / len };
        }
        var side: [2][4]Pt = undefined;
        for (0..2) |k| {
            const sg: f64 = if (k == 0) h else -h;
            for (0..4) |i| {
                const off: Pt = if (i == 0) normals[0] else if (i == 3) normals[2] else blk: {
                    const n1 = normals[i - 1];
                    const n2 = normals[i];
                    const d = 1 + n1.x * n2.x + n1.y * n2.y;
                    break :blk .{ .x = (n1.x + n2.x) / d, .y = (n1.y + n2.y) / d };
                };
                side[k][i] = .{ .x = line_pts[i].x + sg * off.x, .y = line_pts[i].y + sg * off.y };
            }
        }
        for (side[0]) |p| b.line(p.x, p.y);
        var i: usize = 4;
        while (i > 0) {
            i -= 1;
            b.line(side[1][i].x, side[1][i].y);
        }
        b.close(1);
    }
    return b;
}

const Pt = struct { x: f64, y: f64 };

fn cubicT(b: *Builder, c1: Pt, c2: Pt, e: Pt) void {
    b.cubic(c1.x, c1.y, c2.x, c2.y, e.x, e.y);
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
