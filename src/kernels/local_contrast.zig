//! Local contrast: the detail of the picture's light made stronger (or softer) at three sizes,
//! steps larger than an edge threshold kept as they are, so no halos.
//!
//! A fast local Laplacian filter (Aubry, Paris, Hasinoff, Kautz, Durand 2014, after Paris,
//! Hasinoff, Kautz 2011) on the picture's brightness in stops (log2 of its luminance against
//! a mid grey). For brightnesses γ on a grid, the picture is remapped by
//! d(x) = t·(1 − (t / T)²)² with t = x − γ, 0 past the threshold T (its detail around γ, steps
//! larger than T left out) and taken
//! apart in a Laplacian pyramid; each level of the result takes, at each pixel, the remapped
//! pyramids' coefficients of the two γ around the pixel's own brightness at that level,
//! interpolated. Weighed by the level's gain and by how much the pixel's brightness allows
//! (shadows, highlights), the pyramid is put back together into a change of brightness in
//! stops: the picture's light is scaled by it, its colours kept.
//!
//! A level's gain comes from the three bands by the size its detail has in the whole picture
//! (`Settings.gains`): a picture made smaller shows the same detail at its own size.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Pixel = core.Pixel;
const simd = core.simd;

/// Brightness in stops against this light (a mid grey).
pub const grey: f32 = 0.18;
/// The brightnesses the grid of γ spans, in stops against `grey`: darker and brighter are
/// remapped as the ends.
pub const lowest: f32 = -12;
pub const highest: f32 = 6;
/// The most levels of the pyramid.
pub const max_levels = 12;
/// Where each band is centred, in levels of the whole picture's pyramid (detail of about 2^c
/// pixels), and how far it reaches on each side.
pub const centres = [3]f32{ 2, 4, 6 };
pub const reach: f32 = 2;
/// The most a pixel's light is changed, in stops.
pub const max_stops: f32 = 4;

/// Rec. 2020's luminance weights (the working space).
const luma_weights: Pixel = .{ 0.2627, 0.6780, 0.0593, 0 };

pub const Settings = struct {
    /// Detail added at each size, −1 to 1: 1 twice the detail, −1 none.
    fine: f32 = 0.25,
    medium: f32 = 0.35,
    coarse: f32 = 0.2,
    /// How much it acts in the shadows and in the highlights, 0 to 1 (the midtones: 1).
    shadows: f32 = 1,
    highlights: f32 = 0.7,
    /// Steps of brightness past this (stops) are edges, kept as they are.
    threshold: f32 = 1.5,

    pub fn neutral(s: Settings) bool {
        return s.fine == 0 and s.medium == 0 and s.coarse == 0;
    }

    /// The gain of the detail at level `level` of a picture at `scale` (its pixels per pixel of
    /// the whole one).
    pub fn gain(s: Settings, level: u32, scale: f32) f32 {
        const at = @as(f32, @floatFromInt(level)) - std.math.log2(scale);
        const bands = [3]f32{ s.fine, s.medium, s.coarse };
        var out: f32 = 0;
        for (bands, centres) |g, c| {
            const u = (at - c) / reach;
            if (@abs(u) < 1) {
                const w = @cos(u * std.math.pi / 2);
                out += g * w * w;
            }
        }
        return out;
    }

    /// The edge threshold, within its range.
    pub fn edge(s: Settings) f32 {
        return std.math.clamp(s.threshold, 0.5, 4);
    }
};

/// The grid of γ: its spacing for edge threshold `t` and its size.
pub fn spacing(t: f32) f32 {
    return t / 3;
}

pub fn samples(t: f32) u32 {
    return @as(u32, @intFromFloat(@ceil((highest - lowest) / spacing(t)))) + 1;
}

/// One level of the pyramid: its size and where it starts in a pyramid's buffer.
pub const Level = struct { width: u32, height: u32, offset: u32 };

/// The pyramid of a picture and what each level does.
pub const Layout = struct {
    levels: [max_levels + 1]Level,
    /// Laplacian levels (the Gaussian has one more, the residual).
    count: u32,
    /// Each Laplacian level's gain (0: left out).
    gains: [max_levels]f32,
    /// Floats a pyramid holds.
    total: u32,

    /// The layout for `s` on a `width × height` picture at `scale`; null when nothing would
    /// change there.
    pub fn of(s: Settings, width: u32, height: u32, scale: f32) ?Layout {
        if (s.neutral() or width == 0 or height == 0 or !(scale > 0)) return null;
        // Levels while a band still reaches them, the last no smaller than one pixel.
        const top = centres[2] + reach + std.math.log2(scale);
        if (!(top > 0)) return null;
        var count: u32 = @intFromFloat(@min(@ceil(top), max_levels));
        var out: Layout = .{ .levels = undefined, .count = 0, .gains = @splat(0), .total = 0 };
        var w = width;
        var h = height;
        var offset: u32 = 0;
        var k: u32 = 0;
        while (true) : (k += 1) {
            out.levels[k] = .{ .width = w, .height = h, .offset = offset };
            offset += w * h;
            if (k == count or (w == 1 and h == 1)) break;
            w = (w + 1) / 2;
            h = (h + 1) / 2;
        }
        count = k;
        if (count == 0) return null;
        out.count = count;
        out.total = offset;
        var any = false;
        for (0..count) |l| {
            out.gains[l] = s.gain(@intCast(l), scale);
            any = any or out.gains[l] != 0;
        }
        if (!any) return null;
        return out;
    }
};

/// Each pass, one item (a pixel of one level) per invocation.
pub const Mode = enum(u32) {
    /// gauss level 0 = the picture's brightness
    brightness,
    /// gauss level + 1 = level reduced
    reduce_gauss,
    /// detail level 0 = remap(gauss level 0) for γ
    remap,
    /// detail level + 1 = level reduced
    reduce_detail,
    /// sum level += weight of γ at the pixel's brightness × Laplacian of detail
    accumulate,
    /// sum level = gain × tone × sum level + expand(sum level + 1)
    collapse,
    /// picture ×= 2^(sum level 0), where the mask allows
    apply,
};

pub const Push = extern struct {
    /// Items of this pass.
    count: u32,
    mode: u32 = 0,
    /// The level's size and offset, and the next (coarser) level's.
    width: u32 = 0,
    height: u32 = 0,
    offset: u32 = 0,
    next_width: u32 = 0,
    next_height: u32 = 0,
    next_offset: u32 = 0,
    /// Collapse: 0 at the coarsest Laplacian level (nothing to expand).
    expand: u32 = 0,
    /// The γ of this round and the grid's spacing.
    gamma: f32 = 0,
    spacing: f32,
    /// The edge threshold T and 1 / T².
    edge: f32,
    k: f32,
    gain: f32 = 0,
    shadows: f32,
    highlights: f32,
    opacity: f32,
    /// 0: no mask, the opacity alone.
    masked: u32,

    pub fn init(s: Settings, opacity: f32, masked: bool) Push {
        const t = s.edge();
        return .{
            .count = 0,
            .spacing = spacing(t),
            .edge = t,
            .k = 1 / (t * t),
            .shadows = std.math.clamp(s.shadows, 0, 1),
            .highlights = std.math.clamp(s.highlights, 0, 1),
            .opacity = opacity,
            .masked = @intFromBool(masked),
        };
    }

    /// This push for `mode` on level `l` of `layout` (`l + 1` the next).
    pub fn at(p: Push, mode: Mode, layout: *const Layout, l: u32) Push {
        var q = p;
        q.mode = @backingInt(mode);
        const a = layout.levels[l];
        q.width = a.width;
        q.height = a.height;
        q.offset = a.offset;
        q.count = a.width * a.height;
        if (l < layout.count) {
            const b = layout.levels[l + 1];
            q.next_width = b.width;
            q.next_height = b.height;
            q.next_offset = b.offset;
        }
        if (mode == .reduce_gauss or mode == .reduce_detail) q.count = q.next_width * q.next_height;
        q.expand = @intFromBool(l + 1 < layout.count);
        q.gain = if (l < layout.count) layout.gains[l] else 0;
        return q;
    }
};

/// The binomial taps of a reduce, [1 4 6 4 1] / 16.
inline fn tap(t: u32) f32 {
    return switch (t) {
        0, 4 => 1.0 / 16.0,
        1, 3 => 4.0 / 16.0,
        else => 6.0 / 16.0,
    };
}

inline fn clampIndex(v: i32, len: u32) u32 {
    if (v < 0) return 0;
    const u: u32 = @bitCast(v);
    return if (u >= len) len - 1 else u;
}

/// Item `i` of the coarser level: the finer level at `src[offset..]` blurred and halved.
inline fn reduced(p: anytype, src: anytype, i: u32) f32 {
    const x: i32 = @bitCast(2 * (i % p.next_width));
    const y: i32 = @bitCast(2 * (i / p.next_width));
    var sum: f32 = 0;
    var b: u32 = 0;
    while (b < 5) : (b += 1) {
        const row = p.offset + clampIndex(y + @as(i32, @bitCast(b)) - 2, p.height) * p.width;
        var line: f32 = 0;
        var a: u32 = 0;
        while (a < 5) : (a += 1) line += tap(a) * src.v[row + clampIndex(x + @as(i32, @bitCast(a)) - 2, p.width)];
        sum += tap(b) * line;
    }
    return sum;
}

/// The coarser level at `src[next_offset..]` expanded to item `i` of the finer.
inline fn expanded(p: anytype, src: anytype, i: u32) f32 {
    const x = i % p.width;
    const y = i / p.width;
    var xs: [3]u32 = undefined;
    var wx: [3]f32 = undefined;
    var ys: [3]u32 = undefined;
    var wy: [3]f32 = undefined;
    taps(x, p.next_width, &xs, &wx);
    taps(y, p.next_height, &ys, &wy);
    var sum: f32 = 0;
    for (0..3) |b| {
        const row = p.next_offset + ys[b] * p.next_width;
        sum += wy[b] * (wx[0] * src.v[row + xs[0]] + wx[1] * src.v[row + xs[1]] + wx[2] * src.v[row + xs[2]]);
    }
    return sum;
}

/// The coarse items under fine position `x` and their weights: (1 6 1) / 8 on an even
/// position, (4 4) / 8 on an odd one.
inline fn taps(x: u32, len: u32, at: *[3]u32, w: *[3]f32) void {
    const c: i32 = @bitCast(x / 2);
    if (x % 2 == 0) {
        at.* = .{ clampIndex(c - 1, len), clampIndex(c, len), clampIndex(c + 1, len) };
        w.* = .{ 0.125, 0.75, 0.125 };
    } else {
        at.* = .{ clampIndex(c, len), clampIndex(c + 1, len), clampIndex(c, len) };
        w.* = .{ 0.5, 0.5, 0 };
    }
}

/// A pixel's brightness in stops against the grey.
inline fn brightnessOf(px: Pixel) f32 {
    const y = simd.dot3(px, luma_weights);
    const floor = grey * std.math.exp2(lowest);
    return std.math.log2(@max(y, floor) / grey);
}

/// The detail around `gamma` of brightness `x`.
inline fn remapped(p: anytype, x: f32) f32 {
    const t = x - p.gamma;
    const u = @max(1 - t * t * p.k, 0);
    return t * u * u;
}

/// How much of round γ goes to a pixel of brightness `x`: a hat over the grid.
inline fn share(p: anytype, x: f32) f32 {
    const xc = @min(@max(x, lowest), highest);
    return @max(1 - @abs(xc - p.gamma) / p.spacing, 0);
}

inline fn smoothstep(a: f32, b: f32, x: f32) f32 {
    const t = @min(@max((x - a) / (b - a), 0), 1);
    return t * t * (3 - 2 * t);
}

/// How much it acts at brightness `x`: the shadows' share below a few stops under the grey,
/// the highlights' above it, all of it between.
inline fn tone(p: anytype, x: f32) f32 {
    const dark = 1 - smoothstep(-5, -2, x);
    const light = smoothstep(0.5, 2.5, x);
    return 1 + (p.shadows - 1) * dark + (p.highlights - 1) * light;
}

/// Item `i` of one pass (`p` a pointer to a `Push`: on the device the push constants, read
/// field by field). `gauss`, `detail` and `sum` are pyramids of one layout.
pub inline fn pixel(p: anytype, picture: anytype, gauss: anytype, detail: anytype, sum: anytype, mask: anytype, i: u32) void {
    switch (@as(Mode, @fromBackingInt(@intCast(p.mode)))) {
        .brightness => gauss.v[i] = brightnessOf(picture.v[i]),
        .reduce_gauss => gauss.v[p.next_offset + i] = reduced(p, gauss, i),
        .remap => detail.v[i] = remapped(p, gauss.v[i]),
        .reduce_detail => detail.v[p.next_offset + i] = reduced(p, detail, i),
        .accumulate => {
            const w = share(p, gauss.v[p.offset + i]);
            if (w > 0) sum.v[p.offset + i] += w * (detail.v[p.offset + i] - expanded(p, detail, i));
        },
        .collapse => {
            var v = p.gain * tone(p, gauss.v[p.offset + i]) * sum.v[p.offset + i];
            if (p.expand != 0) v += expanded(p, sum, i);
            sum.v[p.offset + i] = v;
        },
        .apply => {
            const w = if (p.masked != 0) mask.v[i] * p.opacity else p.opacity;
            const stops = @min(@max(w * sum.v[i], -max_stops), max_stops);
            const px = picture.v[i];
            picture.v[i] = simd.withAlpha(px * simd.splat(std.math.exp2(stops)), px[3]);
        },
    }
}

/// One step of the passes.
pub const Step = struct { mode: Mode, level: u32, round: u32 = 0 };

/// Calls `f(ctx, step)` for every pass of `layout` in order, the rounds of γ from `first` to
/// `last` (inclusive; a round whose γ no pixel is near changes nothing and may be left out).
pub fn passes(layout: *const Layout, first: u32, last: u32, ctx: anytype, comptime f: anytype) !void {
    try f(ctx, .{ .mode = .brightness, .level = 0 });
    for (0..layout.count) |l| try f(ctx, .{ .mode = .reduce_gauss, .level = @intCast(l) });
    var j = first;
    while (j <= last) : (j += 1) {
        try f(ctx, .{ .mode = .remap, .level = 0, .round = j });
        for (0..layout.count) |l| try f(ctx, .{ .mode = .reduce_detail, .level = @intCast(l), .round = j });
        for (0..layout.count) |l| if (layout.gains[l] != 0) try f(ctx, .{ .mode = .accumulate, .level = @intCast(l), .round = j });
    }
    var l = layout.count;
    while (l > 0) {
        l -= 1;
        try f(ctx, .{ .mode = .collapse, .level = l });
    }
    try f(ctx, .{ .mode = .apply, .level = 0 });
}

/// The push of `step`.
pub fn pushOf(base: Push, layout: *const Layout, step: Step) Push {
    var q = base.at(step.mode, layout, step.level);
    q.gamma = lowest + @as(f32, @floatFromInt(step.round)) * base.spacing;
    return q;
}

// --- The CPU driver -------------------------------------------------------------------------

const Floats = struct { v: []f32 };
const Pixels = struct { v: []Pixel };

/// `picture` (linear Rec. 2020) given local contrast as `s` says, through `mask` (null:
/// everywhere) at `opacity`; `scale` is its pixels per pixel of the whole picture.
pub fn apply(gpa: Allocator, io: std.Io, picture: core.Image, s: Settings, mask: ?[]const f32, opacity: f32, scale: f32) (Allocator.Error || error{Canceled})!void {
    if (!(opacity > 0)) return;
    const layout = Layout.of(s, picture.width, picture.height, scale) orelse return;
    const planes = try gpa.alloc(f32, 3 * @as(usize, layout.total));
    defer gpa.free(planes);
    const gauss = planes[0..layout.total];
    const detail = planes[layout.total..][0..layout.total];
    const sum = planes[2 * layout.total ..];
    @memset(sum, 0);
    const Ctx = struct {
        io: std.Io,
        base: Push,
        layout: *const Layout,
        picture: Pixels,
        gauss: Floats,
        detail: Floats,
        sum: Floats,
        mask: Floats,
        q: Push = undefined,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            for (begin..end) |i| pixel(&c.q, c.picture, c.gauss, c.detail, c.sum, c.mask, @intCast(i));
        }

        fn run(c: *@This(), step: Step) error{Canceled}!void {
            c.q = pushOf(c.base, c.layout, step);
            const n = c.q.count;
            const grain = @max(4096, core.parallel.suggestGrain(core.parallel.cpuCount(), n, 1));
            try core.parallel.forRange(c.io, n, grain, c, band);
        }
    };
    var ctx: Ctx = .{
        .io = io,
        .base = .init(s, opacity, mask != null),
        .layout = &layout,
        .picture = .{ .v = picture.pixels },
        .gauss = .{ .v = gauss },
        .detail = .{ .v = detail },
        .sum = .{ .v = sum },
        .mask = .{ .v = if (mask) |m| @constCast(m) else &.{} },
    };
    // The brightness first, to leave out the rounds of γ no pixel is near.
    try ctx.run(.{ .mode = .brightness, .level = 0 });
    var lo: f32 = highest;
    var hi: f32 = lowest;
    for (gauss[0 .. picture.width * picture.height]) |x| {
        const xc = @min(@max(x, lowest), highest);
        lo = @min(lo, xc);
        hi = @max(hi, xc);
    }
    const rounds = samples(s.edge());
    const step = ctx.base.spacing;
    const first: u32 = @intFromFloat(@max(@floor((lo - lowest) / step) - 1, 0));
    const last: u32 = @min(rounds - 1, @as(u32, @intFromFloat(@ceil((hi - lowest) / step))) + 1);
    try passes(&layout, first, last, &ctx, struct {
        fn f(c: *Ctx, st: Step) error{Canceled}!void {
            if (st.mode == .brightness) return;
            try c.run(st);
        }
    }.f);
}

test {
    _ = @import("tests/local_contrast_test.zig");
}
