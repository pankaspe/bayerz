//! The Bayerz mark as an outline, drawn like a glyph by the font rasterizer: sharp at every
//! scale. The same drawing as `assets/logo.svg` (a 256-unit square): the rounded square's
//! stroke open at the top right, with round ends; the B, its counters cut; the z's stroke with
//! mitred corners. Strokes are made outlines here; all contours wind one way, the counters the
//! other (the rasterizer fills by non-zero winding).

const std = @import("std");
const Font = @import("bz_font").Font;

pub const units = 256;

pub const shape: Font.Shape = .{
    .id = 1,
    .units_per_em = units,
    .contours = .{ .points = &points, .ends = &ends },
};

const built = build();
const points = built.points[0..built.n].*;
const ends = built.ends[0..built.c].*;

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

fn build() Builder {
    @setEvalBranchQuota(200_000);
    var b: Builder = .{};
    const pi = std.math.pi;

    // The square: centre line from (232, 112) down, round the corners of radius 48, to
    // (132, 24); 10 wide, so 53 and 43 either side, round ends of radius 5.
    b.line(237, 112);
    b.line(237, 184);
    b.arc(184, 184, 53, 0, pi / 2.0);
    b.line(72, 237);
    b.arc(72, 184, 53, pi / 2.0, pi);
    b.line(19, 72);
    b.arc(72, 72, 53, pi, 1.5 * pi);
    b.line(132, 19);
    b.arc(132, 24, 5, 1.5 * pi, 2.5 * pi);
    b.line(72, 29);
    b.arc(72, 72, 43, 1.5 * pi, pi);
    b.line(29, 184);
    b.arc(72, 184, 43, pi, pi / 2.0);
    b.line(184, 227);
    b.arc(184, 184, 43, pi / 2.0, 0);
    b.line(227, 112);
    b.arc(232, 112, 5, pi, 2 * pi);
    // Its last point is the first.
    b.n -= 1;
    b.close(1);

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
        const h = 5.5;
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
