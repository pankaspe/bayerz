//! The lens's distortion and light falloff undone, as the camera recorded them: each pixel of
//! the result is the corrected picture at that point, read from the developed one where the
//! lens put it, its light raised by the falloff there (radial, and per colour where the file
//! maps it: `SensorImage.Shading`). It also cuts the view's part at its size,
//! so the picture is resampled once. Sharp at full size (Catmull-Rom, kept within its nearest
//! four: no rings), a mean of points spread over the pixel when smaller.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const Image = core.Image;
const Lens = raw.SensorImage.Lens;

/// Which of the recorded corrections are made.
pub const Use = struct {
    distortion: bool = true,
    vignetting: bool = true,

    pub const none: Use = .{ .distortion = false, .vignetting = false };
};

/// Terms of the falloff's polynomial in r².
pub const vignetting_terms = 5;

/// The correction of one picture (the camera's crop, `width` × `height`), in the crop's pixels.
pub const Model = struct {
    width: f64,
    height: f64,
    /// The optical centre.
    cx: f64,
    cy: f64,
    /// Its distance to the crop's farthest corner: what r = 1 is.
    unit: f64,
    /// k1, k2, k3 and the scale, the zoom that fills the picture taken into it; null: no
    /// distortion undone.
    distortion: ?[4]f64 = null,
    /// gain = 1 + Σ a_j·r^(2j) at the recorded radius; null: no falloff undone.
    vignetting: ?[vignetting_terms]f64 = null,
    /// The shading map's columns, rows and planes (its gains are the image's); null: none.
    shading: ?[3]u32 = null,

    /// The correction `use` takes of `lens` for a crop of `width` × `height`; null when it is
    /// nothing.
    pub fn init(lens: Lens, use: Use, width: u32, height: u32) ?Model {
        return initShaded(lens, .{}, use, width, height);
    }

    /// `init` with the falloff `shading` maps too (with the vignetting).
    pub fn initShaded(lens: Lens, shading: raw.SensorImage.Shading, use: Use, width: u32, height: u32) ?Model {
        if (width == 0 or height == 0) return null;
        const w: f64 = @floatFromInt(width);
        const h: f64 = @floatFromInt(height);
        const cx = w * (0.5 + lens.centre[0]);
        const cy = h * (0.5 + lens.centre[1]);
        const dx = @max(cx, w - cx);
        const dy = @max(cy, h - cy);
        var m: Model = .{ .width = w, .height = h, .cx = cx, .cy = cy, .unit = @sqrt(dx * dx + dy * dy) };
        if (use.vignetting and shading.any()) m.shading = .{ shading.columns, shading.rows, shading.planes };
        if (use.distortion) if (lens.distortion) |d| {
            m.distortion = .{ d[0], d[1], d[2], d[3] };
            m.distortion.?[3] /= m.zoom();
        };
        if (use.vignetting) if (lens.vignetting) |v| {
            m.vignetting = fitFalloff(v);
        };
        if (m.distortion == null and m.vignetting == null and m.shading == null) return null;
        return m;
    }

    /// How much the recorded radius is of the corrected one at radius `r` (in half-diagonals).
    pub fn ratio(m: Model, r: f64) f64 {
        const d = m.distortion orelse return 1;
        const q = d[3] * r;
        const q2 = q * q;
        return d[3] * (1 + q2 * (d[0] + q2 * (d[1] + q2 * d[2])));
    }

    /// Where point (`x`, `y`) of the corrected picture lies in the recorded one (crop pixels).
    pub fn source(m: Model, x: f64, y: f64) [2]f64 {
        const dx = x - m.cx;
        const dy = y - m.cy;
        const k = m.ratio(@sqrt(dx * dx + dy * dy) / m.unit);
        return .{ m.cx + dx * k, m.cy + dy * k };
    }

    /// The least zoom (at least 1) that keeps every point of the corrected picture's edge
    /// within the recorded one: no empty corners.
    fn zoom(m: Model) f64 {
        if (m.fits(1)) return 1;
        var lo: f64 = 1;
        var hi: f64 = 2;
        if (!m.fits(hi)) return hi;
        for (0..40) |_| {
            const mid = (lo + hi) / 2;
            if (m.fits(mid)) hi = mid else lo = mid;
        }
        return hi;
    }

    /// Whether the edge, zoomed by `z`, falls within the recorded picture.
    fn fits(m: Model, z: f64) bool {
        var zoomed = m;
        zoomed.distortion.?[3] /= z;
        const w = m.width;
        const h = m.height;
        const steps = 128;
        for (0..steps + 1) |i| {
            const t = @as(f64, @floatFromInt(i)) / steps;
            const edge = [_][2]f64{ .{ t * w, 0 }, .{ t * w, h }, .{ 0, t * h }, .{ w, t * h } };
            for (edge) |p| {
                const s = zoomed.source(p[0], p[1]);
                const slack = 1e-6 * w;
                if (s[0] < -slack or s[0] > w + slack or s[1] < -slack or s[1] > h + slack) return false;
            }
        }
        return true;
    }

    /// The part of the recorded picture (crop pixels, rounded out, within the crop) that `area`
    /// of the corrected one is read from.
    pub fn reach(m: Model, area: core.Rect) core.Rect {
        const x0: f64 = @floatFromInt(area.x);
        const y0: f64 = @floatFromInt(area.y);
        const w: f64 = @floatFromInt(area.width);
        const h: f64 = @floatFromInt(area.height);
        var lo = [2]f64{ std.math.inf(f64), std.math.inf(f64) };
        var hi = [2]f64{ -std.math.inf(f64), -std.math.inf(f64) };
        // The radial map keeps insides inside: the edge's image bounds the whole.
        const steps = 64;
        for (0..steps + 1) |i| {
            const t = @as(f64, @floatFromInt(i)) / steps;
            const edge = [_][2]f64{ .{ x0 + t * w, y0 }, .{ x0 + t * w, y0 + h }, .{ x0, y0 + t * h }, .{ x0 + w, y0 + t * h } };
            for (edge) |p| {
                const s = m.source(p[0], p[1]);
                lo = .{ @min(lo[0], s[0]), @min(lo[1], s[1]) };
                hi = .{ @max(hi[0], s[0]), @max(hi[1], s[1]) };
            }
        }
        // `fits` allows a hair past the edge: kept within the crop on every side.
        const left = std.math.clamp(@floor(lo[0]), 0, m.width - 1);
        const top = std.math.clamp(@floor(lo[1]), 0, m.height - 1);
        const right = std.math.clamp(@ceil(hi[0]), left + 1, m.width);
        const bottom = std.math.clamp(@ceil(hi[1]), top + 1, m.height);
        return .{ .x = @intFromFloat(left), .y = @intFromFloat(top), .width = @intFromFloat(right - left), .height = @intFromFloat(bottom - top) };
    }
};

/// The falloff's gains (at radius i / (knots − 1)) fitted by 1 + Σ a_j·r^(2j), least squares.
pub fn fitFalloff(gains: [Lens.knots]f32) [vignetting_terms]f64 {
    const n = vignetting_terms;
    var a: [n][n + 1]f64 = @splat(@splat(0));
    for (gains, 0..) |g, i| {
        const r = @as(f64, @floatFromInt(i)) / (Lens.knots - 1);
        var x: [n]f64 = undefined;
        var p: f64 = 1;
        for (&x) |*v| {
            p *= r * r;
            v.* = p;
        }
        for (0..n) |row| {
            for (0..n) |col| a[row][col] += x[row] * x[col];
            a[row][n] += x[row] * (@as(f64, g) - 1);
        }
    }
    // Gauss-Jordan with partial pivoting.
    for (0..n) |col| {
        var best = col;
        for (col + 1..n) |row| if (@abs(a[row][col]) > @abs(a[best][col])) {
            best = row;
        };
        std.mem.swap([n + 1]f64, &a[col], &a[best]);
        const pivot = a[col][col];
        if (pivot == 0) return @splat(0);
        for (0..n) |row| if (row != col) {
            const f = a[row][col] / pivot;
            for (col..n + 1) |c| a[row][c] -= f * a[col][c];
        };
    }
    var out: [n]f64 = undefined;
    for (&out, 0..) |*v, i| v.* = a[i][n] / a[i][i];
    return out;
}

/// What the GPU entry point receives as push constants; the CPU driver builds the same. Scalar
/// fields only (no run-time indexing of push constants on the device).
pub const Push = extern struct {
    /// The result's size.
    width: u32,
    height: u32,
    /// The developed picture read: its row length and size, in its own pixels.
    stride: u32,
    src_width: u32,
    src_height: u32,
    /// Points spread along each side of a result pixel: 1 reads one sharp point.
    samples: u32,
    /// What is undone: 1 distortion, 2 falloff.
    flags: u32,
    /// A result pixel's centre in the corrected crop: (m0·x + m1·y + m2, m3·x + m4·y + m5), x
    /// and y the pixel's index plus 0.5 (a turned crop turns it).
    m0: f32,
    m1: f32,
    m2: f32,
    m3: f32,
    m4: f32,
    m5: f32,
    /// A crop point's position in the developed picture: (x + ox)·f − 0.5.
    ox: f32,
    oy: f32,
    f: f32,
    /// The model (`Model`), in single precision.
    cx: f32,
    cy: f32,
    inv_unit: f32,
    k1: f32,
    k2: f32,
    k3: f32,
    s: f32,
    v1: f32,
    v2: f32,
    v3: f32,
    v4: f32,
    v5: f32,
    /// With `outside_flag`: the corrected picture's size; points beyond it are dark.
    edge_w: f32 = 0,
    edge_h: f32 = 0,
    /// With `shading_flag`: 1 / the crop's size, and the map's grid (gains in their buffer).
    inv_w: f32 = 0,
    inv_h: f32 = 0,
    grid_columns: u32 = 0,
    grid_rows: u32 = 0,
    grid_planes: u32 = 0,

    pub const distortion_flag = 1;
    pub const vignetting_flag = 2;
    pub const outside_flag = 4;
    pub const shading_flag = 8;

    /// Gains the shading map needs in its buffer.
    pub fn gainCount(p: Push) usize {
        if (p.flags & shading_flag == 0) return 0;
        return @as(usize, p.grid_columns) * p.grid_rows * p.grid_planes;
    }

    /// Points beyond a corrected picture of `width` × `height` made dark, not its edge drawn out.
    pub fn outside(p: *Push, width: u32, height: u32) void {
        p.flags |= outside_flag;
        p.edge_w = @floatFromInt(width);
        p.edge_h = @floatFromInt(height);
    }

    pub fn count(p: Push) u32 {
        return p.width * p.height;
    }

    /// The push for a result of `width` × `height` showing `area` (crop pixels) of the
    /// corrected picture, read from a developed picture of `src_width` × `src_height` that
    /// covers `developed` (crop pixels) at `f` of their size (1, or ½ for superpixels).
    pub fn init(m: ?Model, area: core.Rect, width: u32, height: u32, developed: core.Rect, src_width: u32, src_height: u32, f: f32) Push {
        const kx = @as(f64, @floatFromInt(area.width)) / @as(f64, @floatFromInt(width));
        const ky = @as(f64, @floatFromInt(area.height)) / @as(f64, @floatFromInt(height));
        const at = [6]f64{ kx, 0, @floatFromInt(area.x), 0, ky, @floatFromInt(area.y) };
        return turned(m, at, width, height, developed, src_width, src_height, f);
    }

    /// `init` for a result whose pixel centres lie at `at` (index + 0.5 ↦ crop pixels of the
    /// corrected picture, as `m0`…`m5`).
    pub fn turned(m: ?Model, at: [6]f64, width: u32, height: u32, developed: core.Rect, src_width: u32, src_height: u32, f: f32) Push {
        const kx = @sqrt(at[0] * at[0] + at[3] * at[3]);
        const ky = @sqrt(at[1] * at[1] + at[4] * at[4]);
        // Source pixels a result pixel spans, a little more where the lens stretches.
        const span = @max(kx, ky) * f * 1.05;
        var p: Push = .{
            .width = width,
            .height = height,
            .stride = src_width,
            .src_width = src_width,
            .src_height = src_height,
            .samples = @intFromFloat(std.math.clamp(@ceil(span - 0.1), 1, max_samples)),
            .flags = 0,
            .m0 = @floatCast(at[0]),
            .m1 = @floatCast(at[1]),
            .m2 = @floatCast(at[2]),
            .m3 = @floatCast(at[3]),
            .m4 = @floatCast(at[4]),
            .m5 = @floatCast(at[5]),
            .ox = -@as(f32, @floatFromInt(developed.x)),
            .oy = -@as(f32, @floatFromInt(developed.y)),
            .f = f,
            .cx = 0,
            .cy = 0,
            .inv_unit = 0,
            .k1 = 0,
            .k2 = 0,
            .k3 = 0,
            .s = 1,
            .v1 = 0,
            .v2 = 0,
            .v3 = 0,
            .v4 = 0,
            .v5 = 0,
        };
        if (m) |model| {
            p.cx = @floatCast(model.cx);
            p.cy = @floatCast(model.cy);
            p.inv_unit = @floatCast(1 / model.unit);
            if (model.distortion) |d| {
                p.flags |= distortion_flag;
                p.k1 = @floatCast(d[0]);
                p.k2 = @floatCast(d[1]);
                p.k3 = @floatCast(d[2]);
                p.s = @floatCast(d[3]);
            }
            if (model.shading) |g| {
                p.flags |= shading_flag;
                p.inv_w = @floatCast(1 / model.width);
                p.inv_h = @floatCast(1 / model.height);
                p.grid_columns = g[0];
                p.grid_rows = g[1];
                p.grid_planes = g[2];
            }
            if (model.vignetting) |v| {
                p.flags |= vignetting_flag;
                p.v1 = @floatCast(v[0]);
                p.v2 = @floatCast(v[1]);
                p.v3 = @floatCast(v[2]);
                p.v4 = @floatCast(v[3]);
                p.v5 = @floatCast(v[4]);
            }
        }
        return p;
    }
};

/// Most points read along a side of a result pixel.
pub const max_samples = 8;

/// Pixel (`x`, `y`) of the result. `src.v[i]` is pixel `i` of the developed picture, `gains.v`
/// the shading map's gains (slice wrappers on the CPU, storage buffers on the GPU). `p` is read
/// through a pointer: copying push constants whole is refused on the device.
pub inline fn pixel(src: anytype, gains: anytype, p: anytype, x: u32, y: u32) core.Pixel {
    const n = p.samples;
    if (p.flags & Push.outside_flag != 0) {
        const cx = @as(f32, @floatFromInt(x)) + 0.5;
        const cy = @as(f32, @floatFromInt(y)) + 0.5;
        const sx = p.m0 * cx + p.m1 * cy + p.m2;
        const sy = p.m3 * cx + p.m4 * cy + p.m5;
        if (sx < 0 or sy < 0 or sx > p.edge_w or sy > p.edge_h) return .{ 0, 0, 0, 1 };
    }
    // The light's gain, at the pixel's centre.
    const centre = where(p, @as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5);
    const gain = core.Pixel{ centre[2], centre[2], centre[2], 1 } * shade(gains, p, centre[3], centre[4]);
    if (n <= 1) return sharp(src, p, centre[0], centre[1]) * gain;
    const nf: f32 = @floatFromInt(n);
    var sum: core.Pixel = @splat(0);
    var j: u32 = 0;
    while (j < n) : (j += 1) {
        var i: u32 = 0;
        while (i < n) : (i += 1) {
            const at = where(p, @as(f32, @floatFromInt(x)) + (@as(f32, @floatFromInt(i)) + 0.5) / nf, @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(j)) + 0.5) / nf);
            sum += bilinear(src, p, at[0], at[1]);
        }
    }
    return sum * core.simd.splat(1 / (nf * nf)) * gain;
}

/// The shading map's gain per colour at (`x`, `y`) of the recorded crop (its pixels).
inline fn shade(gains: anytype, p: anytype, x: f32, y: f32) core.Pixel {
    if (p.flags & Push.shading_flag == 0) return @splat(1);
    const columns = p.grid_columns;
    const planes = p.grid_planes;
    const fx = @min(@max(x * p.inv_w, 0), 1) * @as(f32, @floatFromInt(columns - 1));
    const fy = @min(@max(y * p.inv_h, 0), 1) * @as(f32, @floatFromInt(p.grid_rows - 1));
    const x0 = @min(@as(u32, @intFromFloat(fx)), columns - 2);
    const y0 = @min(@as(u32, @intFromFloat(fy)), p.grid_rows - 2);
    const tx = fx - @as(f32, @floatFromInt(x0));
    const ty = fy - @as(f32, @floatFromInt(y0));
    const a = (y0 * columns + x0) * planes;
    const b = a + planes;
    const c = a + columns * planes;
    const d = c + planes;
    var out: core.Pixel = @splat(1);
    inline for (0..3) |k| {
        const q = @min(@as(u32, k), planes - 1);
        const top = gains.v[a + q] * (1 - tx) + gains.v[b + q] * tx;
        const bottom = gains.v[c + q] * (1 - tx) + gains.v[d + q] * tx;
        out[k] = top * (1 - ty) + bottom * ty;
    }
    return out;
}

/// Where result point (`x`, `y`) (pixel units, continuous) is read in the developed picture,
/// the light's radial gain there, and where that is in the recorded crop.
inline fn where(p: anytype, x: f32, y: f32) [5]f32 {
    var sx = p.m0 * x + p.m1 * y + p.m2;
    var sy = p.m3 * x + p.m4 * y + p.m5;
    var gain: f32 = 1;
    if (p.flags & (Push.distortion_flag | Push.vignetting_flag) != 0) {
        const dx = sx - p.cx;
        const dy = sy - p.cy;
        const r = @sqrt(dx * dx + dy * dy) * p.inv_unit;
        var k: f32 = 1;
        if (p.flags & Push.distortion_flag != 0) {
            const q = p.s * r;
            const q2 = q * q;
            k = p.s * (1 + q2 * (p.k1 + q2 * (p.k2 + q2 * p.k3)));
            sx = p.cx + dx * k;
            sy = p.cy + dy * k;
        }
        if (p.flags & Push.vignetting_flag != 0) {
            const rs = @min(r * k, 1);
            const t = rs * rs;
            gain = 1 + t * (p.v1 + t * (p.v2 + t * (p.v3 + t * (p.v4 + t * p.v5))));
        }
    }
    return .{ (sx + p.ox) * p.f - 0.5, (sy + p.oy) * p.f - 0.5, gain, sx, sy };
}

inline fn clampIndex(v: i32, n: u32) u32 {
    if (v < 0) return 0;
    const u: u32 = @bitCast(v);
    return if (u >= n) n - 1 else u;
}

inline fn fetch(src: anytype, p: anytype, x: i32, y: i32) core.Pixel {
    return src.v[clampIndex(y, p.src_height) * p.stride + clampIndex(x, p.src_width)];
}

inline fn bilinear(src: anytype, p: anytype, x: f32, y: f32) core.Pixel {
    const fx = @floor(x);
    const fy = @floor(y);
    const ix: i32 = @intFromFloat(fx);
    const iy: i32 = @intFromFloat(fy);
    const tx = x - fx;
    const ty = y - fy;
    const top = fetch(src, p, ix, iy) * core.simd.splat(1 - tx) + fetch(src, p, ix + 1, iy) * core.simd.splat(tx);
    const bottom = fetch(src, p, ix, iy + 1) * core.simd.splat(1 - tx) + fetch(src, p, ix + 1, iy + 1) * core.simd.splat(tx);
    return top * core.simd.splat(1 - ty) + bottom * core.simd.splat(ty);
}

/// Catmull-Rom weights at fraction `t`.
inline fn weights(t: f32) [4]f32 {
    const t2 = t * t;
    const t3 = t2 * t;
    return .{
        0.5 * (-t3 + 2 * t2 - t),
        0.5 * (3 * t3 - 5 * t2 + 2),
        0.5 * (-3 * t3 + 4 * t2 + t),
        0.5 * (t3 - t2),
    };
}

/// Catmull-Rom over the 4 × 4 around (`x`, `y`), kept within the nearest 2 × 2's range.
inline fn sharp(src: anytype, p: anytype, x: f32, y: f32) core.Pixel {
    const fx = @floor(x);
    const fy = @floor(y);
    const ix: i32 = @intFromFloat(fx);
    const iy: i32 = @intFromFloat(fy);
    const wx = weights(x - fx);
    const wy = weights(y - fy);
    var sum: core.Pixel = @splat(0);
    inline for (0..4) |j| {
        var row: core.Pixel = @splat(0);
        inline for (0..4) |i| row += fetch(src, p, ix + (@as(i32, i) - 1), iy + (@as(i32, j) - 1)) * core.simd.splat(wx[i]);
        sum += row * core.simd.splat(wy[j]);
    }
    const a = fetch(src, p, ix, iy);
    const b = fetch(src, p, ix + 1, iy);
    const c = fetch(src, p, ix, iy + 1);
    const d = fetch(src, p, ix + 1, iy + 1);
    const lo = @min(@min(a, b), @min(c, d));
    const hi = @max(@max(a, b), @max(c, d));
    return @min(@max(sum, lo), hi);
}

pub const Error = error{
    /// A result or a source the push does not describe.
    OutOfBounds,
    Canceled,
};

/// The result of `p` from `src` into `out` (`p.width` × `p.height`); `gains` the shading
/// map's (`SensorImage.Shading.gains`, unread without one).
pub fn into(io: std.Io, src: Image, gains: []const f32, p: Push, out: Image) Error!void {
    if (src.width != p.src_width or src.height != p.src_height or p.stride != src.width or out.width != p.width or out.height != p.height) return error.OutOfBounds;
    if (p.width == 0 or p.height == 0 or p.src_width == 0 or p.src_height == 0) return error.OutOfBounds;
    if (gains.len < p.gainCount() or (p.gainCount() != 0 and (p.grid_columns < 2 or p.grid_rows < 2 or p.grid_planes < 1))) return error.OutOfBounds;
    const ctx: Context = .{ .src = .{ .v = src.pixels }, .gains = .{ .v = gains }, .p = p, .out = out };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), out.height, 8);
    try core.parallel.forRange(io, out.height, grain, &ctx, band);
}

/// `into` a new image the caller frees.
pub fn apply(gpa: std.mem.Allocator, io: std.Io, src: Image, gains: []const f32, p: Push) (Error || Image.InitError)!Image {
    var out = try Image.init(gpa, p.width, p.height);
    errdefer out.deinit(gpa);
    try into(io, src, gains, p, out);
    return out;
}

const Context = struct {
    src: struct { v: []const core.Pixel },
    gains: struct { v: []const f32 },
    p: Push,
    out: Image,
};

fn band(c: *const Context, begin: usize, end: usize) void {
    for (begin..end) |y| {
        const row = c.out.row(@intCast(y));
        for (row, 0..) |*px, x| px.* = pixel(c.src, c.gains, &c.p, @intCast(x), @intCast(y));
    }
}

test {
    _ = @import("tests/lens_test.zig");
}
