//! Hot pixels: sites of the sensor stuck far brighter than the light they saw (a leaky
//! photosite, worse with heat, long exposures and high ISO), which the demosaic would turn into
//! red, green or blue dots. A site is hot when it stands above every one of its nearest
//! sites of its colour (eight on a Bayer pattern, those within two sites on X-Trans) by more than they differ among themselves (or a quarter of their light),
//! and alone: the lens spreads any real point of light over its nearest sites, of the other
//! colours, too. It takes the mean of those neighbours but the brightest.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const prepare = @import("prepare.zig");
const colors = @import("colors.zig");
const Colors = colors.Colors;
const Allocator = std.mem.Allocator;
const Mosaic = prepare.Mosaic;

/// What an instance asks for.
pub const Settings = struct {
    /// How far above its neighbours a site must stand, in units of how much they differ: lower
    /// finds more (1 already takes the noise's own highest peaks).
    threshold: f32 = 2,
};

/// How far a site's result reads, in sites.
pub const reach = 2;
/// Below this share of white, a step is never a hot site (the darkest noise).
const floor: f32 = 0.002;
/// A step under this share of the neighbours' own light is never a hot site.
const relative: f32 = 0.25;
/// The share of a site's peak its nearest sites must reach for it to be a point of light.
const lit: f32 = 0.1;

pub const Push = extern struct {
    count: u32,
    width: u32,
    height: u32,
    threshold: f32,
    colors: Colors,

    /// The pass for `s` on a `width × height` mosaic of pattern `cfa`; null when there is nothing to do.
    pub fn init(s: Settings, cfa: raw.SensorImage.Cfa, width: u32, height: u32) ?Push {
        if (!(s.threshold > 0) or !std.math.isFinite(s.threshold) or width < 2 * reach + 1 or height < 2 * reach + 1) return null;
        return .{ .count = width * height, .width = width, .height = height, .threshold = s.threshold, .colors = .init(cfa) };
    }
};

/// `v` mirrored into [0, `n`) about the first and last site: a site's colour is kept.
inline fn mirror(v: i32, n: i32) i32 {
    var r = v;
    if (r < 0) r = -r;
    if (r >= n) r = 2 * (n - 1) - r;
    // Branches, not `@max` with 0: that narrows to u31, which the GPU target mistypes.
    if (r >= n) r = n - 1;
    if (r < 0) r = 0;
    return r;
}

inline fn read(p: anytype, buf: anytype, x: i32, y: i32, comptime edge: bool) f32 {
    const w: i32 = @bitCast(p.width);
    if (edge) {
        const h: i32 = @bitCast(p.height);
        const i: u32 = @bitCast(mirror(y, h) * w + mirror(x, w));
        return buf.v[i];
    }
    const i: u32 = @bitCast(y * w + x);
    return buf.v[i];
}

/// Site `i` (column `x`, row `y`) of `out`: site `i` of `in`, or its neighbours' when it is hot.
inline fn fixAt(p: anytype, in: anytype, out: anytype, i: u32, x: u32, y: u32, comptime edge: bool) void {
    const cx: i32 = @bitCast(x);
    const cy: i32 = @bitCast(y);
    const v = in.v[i];
    var hi: f32 = -std.math.inf(f32);
    var lo: f32 = std.math.inf(f32);
    var sum: f32 = 0;
    inline for (.{ -2, 0, 2 }) |dy| inline for (.{ -2, 0, 2 }) |dx| {
        if (dx != 0 or dy != 0) {
            const n = read(p, in, cx + dx, cy + dy, edge);
            hi = @max(hi, n);
            lo = @min(lo, n);
            sum += n;
        }
    };
    const margin = p.threshold * @max(@max(hi - lo, relative * hi), floor);
    // A point of light the lens drew lights the nearest sites (of the other colours) too: they
    // stand above the ring of its own colour by a share of its peak. A hot site stands alone.
    const ring = sum * (1.0 / 8.0);
    var near: f32 = 0;
    inline for (.{ .{ -1, 0 }, .{ 1, 0 }, .{ 0, -1 }, .{ 0, 1 } }) |d| near += read(p, in, cx + d[0], cy + d[1], edge);
    const spread = near * 0.25 - ring > lit * (v - ring);
    out.v[i] = if (v - hi > margin and !spread) (sum - hi) * (1.0 / 7.0) else v;
}

/// `fixAt` on an X-Trans pattern: the sites of its colour are those the pattern says, all around.
/// Past the edge there is none.
inline fn fixSix(p: anytype, in: anytype, out: anytype, i: u32, x: u32, y: u32) void {
    const cx: i32 = @bitCast(x);
    const cy: i32 = @bitCast(y);
    const w: i32 = @bitCast(p.width);
    const h: i32 = @bitCast(p.height);
    const v = in.v[i];
    const own = colors.at(&p.colors, x, y);
    var hi: f32 = -std.math.inf(f32);
    var lo: f32 = std.math.inf(f32);
    var sum: f32 = 0;
    var n: f32 = 0;
    var near: f32 = 0;
    var beside: f32 = 0;
    var dy: i32 = -reach;
    while (dy <= reach) : (dy += 1) {
        var dx: i32 = -reach;
        while (dx <= reach) : (dx += 1) {
            const sx = cx + dx;
            const sy = cy + dy;
            const d = dx * dx + dy * dy;
            if (d == 0 or sx < 0 or sy < 0 or sx >= w or sy >= h) continue;
            const s = in.v[@as(u32, @bitCast(sy * w + sx))];
            if (d == 1) {
                near += s;
                beside += 1;
            }
            if (colors.at(&p.colors, @bitCast(sx), @bitCast(sy)) == own) {
                hi = @max(hi, s);
                lo = @min(lo, s);
                sum += s;
                n += 1;
            }
        }
    }
    // Too few to tell (a corner).
    if (n < 3) {
        out.v[i] = v;
        return;
    }
    const margin = p.threshold * @max(@max(hi - lo, relative * hi), floor);
    const ring = sum / n;
    const spread = near / beside - ring > lit * (v - ring);
    out.v[i] = if (v - hi > margin and !spread) (sum - hi) / (n - 1) else v;
}

/// Site `i` (column `x`, row `y`) of the pass (`p` a pointer to a `Push`).
pub inline fn site(p: anytype, in: anytype, out: anytype, i: u32, x: u32, y: u32) void {
    if (p.colors.six != 0) return fixSix(p, in, out, i, x, y);
    if (x >= reach and y >= reach and x + reach < p.width and y + reach < p.height) fixAt(p, in, out, i, x, y, false) else fixAt(p, in, out, i, x, y, true);
}

const Plane = struct { v: []f32 };

/// Fixes the hot sites of `mosaic` (normalised and balanced, a Bayer or X-Trans pattern) in place, as `s`
/// says; how many there were.
pub fn apply(gpa: Allocator, io: std.Io, mosaic: *Mosaic, s: Settings) (Allocator.Error || error{Canceled})!usize {
    const push = Push.init(s, mosaic.cfa, mosaic.width, mosaic.height) orelse return 0;
    const out = try gpa.alloc(f32, mosaic.samples.len);
    defer gpa.free(out);
    const Ctx = struct {
        push: Push,
        in: Plane,
        out: Plane,

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            const w = c.push.width;
            for (begin..end) |row| for (0..w) |col| {
                const i: u32 = @intCast(row * w + col);
                site(&c.push, c.in, c.out, i, @intCast(col), @intCast(row));
            };
        }
    };
    var ctx: Ctx = .{ .push = push, .in = .{ .v = mosaic.samples }, .out = .{ .v = out } };
    try core.parallel.forRange(io, push.height, core.parallel.suggestGrain(core.parallel.cpuCount(), push.height, 16), &ctx, Ctx.rows);
    var fixed: usize = 0;
    for (mosaic.samples, out) |a, b| fixed += @intFromBool(a != b);
    @memcpy(mosaic.samples, out);
    return fixed;
}

test {
    _ = @import("tests/hot_pixels_test.zig");
}
