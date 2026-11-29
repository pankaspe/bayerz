//! Outlines to anti-aliased coverage. Every edge adds the area it covers to the pixels it
//! crosses, signed by its direction; a running sum along each row then gives each pixel's
//! exact coverage (non-zero winding, clamped to 1). Quadratic curves are cut into lines finely
//! enough that the error stays under a fortieth of a pixel. No hinting: glyphs keep the
//! shape they have at their size.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Font = @import("Font.zig");

/// Largest bitmap side and area made.
pub const max_side = 4096;
pub const max_pixels = 1 << 22;
/// Largest scale, pixels per font unit.
pub const max_scale: f32 = 256;

pub const Error = error{
    OutOfMemory,
    /// A bitmap over the limits, or a scale out of range.
    TooLarge,
};

/// Coverage of one glyph: 0 empty to 255 covered, rows top to bottom.
pub const Bitmap = struct {
    width: u32,
    height: u32,
    /// Where the first column and the first row are, relative to the pen on the baseline;
    /// y grows down, so `top` is negative above the baseline.
    left: i32,
    top: i32,
    /// In the rasterizer's memory, valid until its next `render`.
    pixels: []const u8,
};

const Vec = struct {
    x: f32,
    y: f32,

    fn mid(a: Vec, b: Vec) Vec {
        return .{ .x = (a.x + b.x) * 0.5, .y = (a.y + b.y) * 0.5 };
    }
};

/// The pixels a glyph's bitmap covers.
pub const Box = struct {
    left: i32,
    top: i32,
    width: u32,
    height: u32,
};

/// The bitmap `render` would make, without making it.
pub fn measure(o: *const Font.Outline, scale: f32, dx: f32) Error!Box {
    if (!(scale > 0 and scale <= max_scale) or !(dx >= 0 and dx < 1)) return error.TooLarge;
    const points = o.points.items;
    if (points.len == 0) return .{ .left = 0, .top = 0, .width = 0, .height = 0 };
    // The control points bound the curves.
    var min: Vec = .{ .x = std.math.inf(f32), .y = std.math.inf(f32) };
    var max: Vec = .{ .x = -std.math.inf(f32), .y = -std.math.inf(f32) };
    for (points) |p| {
        const x = p.x * scale + dx;
        const y = -p.y * scale;
        min = .{ .x = @min(min.x, x), .y = @min(min.y, y) };
        max = .{ .x = @max(max.x, x), .y = @max(max.y, y) };
    }
    const limit: f32 = 1 << 24;
    if (!(min.x > -limit and min.y > -limit and max.x < limit and max.y < limit)) return error.TooLarge;
    const left: i32 = @intFromFloat(@floor(min.x));
    const top: i32 = @intFromFloat(@floor(min.y));
    const right: i32 = @intFromFloat(@ceil(max.x));
    const bottom: i32 = @intFromFloat(@ceil(max.y));
    const w: usize = @intCast(@max(right - left, 1));
    const h: usize = @intCast(@max(bottom - top, 1));
    if (w > max_side or h > max_side or w * h > max_pixels) return error.TooLarge;
    return .{ .left = left, .top = top, .width = @intCast(w), .height = @intCast(h) };
}

pub const Rasterizer = struct {
    acc: std.ArrayList(f32) = .empty,
    pixels: std.ArrayList(u8) = .empty,
    // The bitmap being drawn.
    width: usize = 0,
    height: usize = 0,
    stride: usize = 0,

    pub fn deinit(r: *Rasterizer, gpa: Allocator) void {
        r.acc.deinit(gpa);
        r.pixels.deinit(gpa);
        r.* = undefined;
    }

    /// `o` (font units, y up) at `scale` pixels per unit, with the pen `dx` pixels to the
    /// right of a pixel's left edge (0 ≤ dx < 1: subpixel placement).
    pub fn render(r: *Rasterizer, gpa: Allocator, o: *const Font.Outline, scale: f32, dx: f32) Error!Bitmap {
        const box = try measure(o, scale, dx);
        const points = o.points.items;
        if (points.len == 0) return .{ .width = 0, .height = 0, .left = 0, .top = 0, .pixels = &.{} };
        const left = box.left;
        const top = box.top;
        const w: usize = box.width;
        const h: usize = box.height;

        // Two cells past the right edge take what an edge on it spills over.
        r.width = w;
        r.height = h;
        r.stride = w + 2;
        try r.acc.resize(gpa, r.stride * h);
        @memset(r.acc.items, 0);
        try r.pixels.resize(gpa, w * h);

        const shift: Vec = .{ .x = dx - @as(f32, @floatFromInt(left)), .y = -@as(f32, @floatFromInt(top)) };
        var start: usize = 0;
        for (o.ends.items) |end| {
            if (end > points.len or end < start) break;
            r.contour(points[start..end], scale, shift);
            start = end;
        }

        for (0..h) |y| {
            const row = r.acc.items[y * r.stride ..][0..w];
            const out = r.pixels.items[y * w ..][0..w];
            var sum: f32 = 0;
            for (row, out) |a, *px| {
                sum += a;
                px.* = @intFromFloat(@min(@abs(sum), 1) * 255 + 0.5);
            }
        }
        return .{ .width = @intCast(w), .height = @intCast(h), .left = left, .top = top, .pixels = r.pixels.items };
    }

    fn contour(r: *Rasterizer, pts: []const Font.Point, scale: f32, shift: Vec) void {
        if (pts.len < 2) return;
        const S = struct {
            fn at(p: Font.Point, s: f32, sh: Vec) Vec {
                return .{ .x = p.x * s + sh.x, .y = -p.y * s + sh.y };
            }
        };
        // Start on an on-curve point, or between the first two control points if none is.
        var first: usize = 0;
        while (first < pts.len and !pts[first].on) first += 1;
        const start: Vec = if (first < pts.len)
            S.at(pts[first], scale, shift)
        else
            S.at(pts[0], scale, shift).mid(S.at(pts[1], scale, shift));
        const skip: usize = if (first < pts.len) first + 1 else 1;
        const steps: usize = if (first < pts.len) pts.len - 1 else pts.len;

        var cur = start;
        var ctrl: ?Vec = null;
        for (0..steps) |k| {
            const p = pts[(skip + k) % pts.len];
            const q = S.at(p, scale, shift);
            if (p.on) {
                if (ctrl) |c| r.quad(cur, c, q) else r.line(cur, q);
                cur = q;
                ctrl = null;
            } else {
                if (ctrl) |c| {
                    const m = c.mid(q);
                    r.quad(cur, c, m);
                    cur = m;
                }
                ctrl = q;
            }
        }
        if (ctrl) |c| r.quad(cur, c, start) else r.line(cur, start);
    }

    fn quad(r: *Rasterizer, p0: Vec, c: Vec, p2: Vec) void {
        const ddx = p0.x - 2 * c.x + p2.x;
        const ddy = p0.y - 2 * c.y + p2.y;
        // A piece spanning 1/n of the curve strays from it by |p0 - 2c + p2| / 4n² at most:
        // a fortieth of a pixel.
        const n: usize = @intFromFloat(@min(@ceil(@sqrt(10 * @sqrt(ddx * ddx + ddy * ddy))), 64));
        if (n <= 1) return r.line(p0, p2);
        var prev = p0;
        for (1..n + 1) |i| {
            const t: f32 = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
            const u = 1 - t;
            const q: Vec = .{
                .x = u * u * p0.x + 2 * u * t * c.x + t * t * p2.x,
                .y = u * u * p0.y + 2 * u * t * c.y + t * t * p2.y,
            };
            r.line(prev, q);
            prev = q;
        }
    }

    fn line(r: *Rasterizer, a: Vec, b: Vec) void {
        if (a.y == b.y) return;
        const dir: f32 = if (a.y < b.y) 1 else -1;
        const p0 = if (a.y < b.y) a else b;
        const p1 = if (a.y < b.y) b else a;
        const wf: f32 = @floatFromInt(r.width);
        const hf: f32 = @floatFromInt(r.height);
        const y_start = std.math.clamp(p0.y, 0, hf);
        const y_end = std.math.clamp(p1.y, 0, hf);
        if (y_start >= y_end) return;
        const dxdy = (p1.x - p0.x) / (p1.y - p0.y);
        var row: usize = @intFromFloat(@floor(y_start));
        while (row < r.height) : (row += 1) {
            const row_top: f32 = @floatFromInt(row);
            if (row_top >= y_end) break;
            const ya = @max(row_top, y_start);
            const yb = @min(row_top + 1, y_end);
            const d = (yb - ya) * dir;
            const xa = std.math.clamp(p0.x + (ya - p0.y) * dxdy, 0, wf);
            const xb = std.math.clamp(p0.x + (yb - p0.y) * dxdy, 0, wf);
            r.span(r.acc.items[row * r.stride ..][0..r.stride], xa, xb, d);
        }
    }

    /// Adds, within one row, the area right of a line from x `xa` to `xb` covering `d` of the
    /// row's height (signed).
    fn span(_: *Rasterizer, cells: []f32, xa: f32, xb: f32, d: f32) void {
        const x0 = @min(xa, xb);
        const x1 = @max(xa, xb);
        const x0_floor = @floor(x0);
        const x0i: usize = @intFromFloat(x0_floor);
        const x1_ceil = @ceil(x1);
        const x1i: usize = @intFromFloat(x1_ceil);
        if (x1i <= x0i + 1) {
            const xm = 0.5 * (xa + xb) - x0_floor;
            cells[x0i] += d - d * xm;
            cells[x0i + 1] += d * xm;
            return;
        }
        const s = 1 / (x1 - x0);
        const x0f = x0 - x0_floor;
        const a0 = 0.5 * s * (1 - x0f) * (1 - x0f);
        const x1f = x1 - x1_ceil + 1;
        const am = 0.5 * s * x1f * x1f;
        cells[x0i] += d * a0;
        if (x1i == x0i + 2) {
            cells[x0i + 1] += d * (1 - a0 - am);
        } else {
            const a1 = s * (1.5 - x0f);
            cells[x0i + 1] += d * (a1 - a0);
            for (x0i + 2..x1i - 1) |x| cells[x] += d * s;
            const a2 = a1 + @as(f32, @floatFromInt(x1i - x0i - 3)) * s;
            cells[x1i - 1] += d * (1 - a2 - am);
        }
        cells[x1i] += d * am;
    }
};
