//! Masks on pixels: where a module acts, as a weight in [0, 1] per pixel.
//!
//! A mask is parts combined in order, each a range on one channel of a picture (a trapezoid on
//! luminance, R, G, B, hue or chroma) or a plane made before (a named mask). The weight starts
//! at 0 when the first part adds and at 1 when it intersects or subtracts; each part's own
//! weight `w` then combines into it: add `m + w − m·w`, intersect `m·w`, subtract `m·(1 − w)`.
//! It is then refined: edges that follow the picture's (a guided filter guided by the
//! luminance), a blur, a contrast. A module mixes its result with its input by it:
//! `in + (module(in) − in) × mask × opacity`.
//!
//! Luminance and R, G, B are read on a perceptual scale from 0 to 100: how light the value looks
//! in the finished picture (CIE L* of AgX's rendering of a grey of that light). 0 is black, an
//! 18 % grey about 53, a stop over it 66, three under 16, white 100. "Shadows" and "highlights"
//! then mean what the eye sees, in every module. Hue and chroma are Oklab's
//! (hue in degrees from 0 to 360; chroma times 250, so 100 is a very saturated colour).
//!
//! Every function a pixel needs is written once, for the CPU driver here and the GPU entry
//! points; the GPU runs one part per dispatch, the CPU all of a pixel's parts at once.

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;
const fastmath = core.fastmath;
const Mat3 = core.Mat3;
const Allocator = std.mem.Allocator;
const agx = @import("agx.zig");

pub const Channel = enum(u32) { luminance, red, green, blue, hue, chroma };
pub const Op = enum(u32) { add, intersect, subtract };

/// A trapezoid on one channel: no effect at `points[0]` or below, full from `points[1]` to
/// `points[2]`, none again from `points[3]`. On hue the points may run past 360.
pub const Range = struct {
    channel: Channel,
    points: [4]f32,
    invert: bool = false,
};

pub const Part = struct {
    op: Op,
    source: union(enum) {
        range: Range,
        /// A plane made before: the index of a named mask.
        plane: u32,
    },
};

/// What is done to a combined mask, in this order. Radii are in pixels of the picture at its
/// full size (a smaller view scales them).
pub const Refine = struct {
    /// The radius of the guided filter that makes the mask's edges follow the picture's.
    feather: f32 = 0,
    /// A Gaussian's standard deviation.
    blur: f32 = 0,
    /// -1 to 1, 0 changes nothing.
    contrast: f32 = 0,
};

pub const Mask = struct {
    parts: []const Part,
    refine: Refine = .{},
};

// --- The scale and the channels -------------------------------------------------------------

/// How light `v` (four lanes at once) looks in the finished picture, on 0-100: CIE L* of what
/// AgX makes of a grey of that light on the display. 0 black, about 53 an 18 % grey, 100 white.
pub inline fn perceptual(v: Pixel) Pixel {
    const y = fastmath.pow(simd.clamp(agx.curve(v), 0, 1), simd.splat(agx.display_gamma));
    const cube = @mulAdd(Pixel, fastmath.pow(y, simd.splat(1.0 / 3.0)), simd.splat(116), simd.splat(-16));
    const linear = y * simd.splat(24389.0 / 27.0);
    return simd.clamp(@select(f32, y > simd.splat(216.0 / 24389.0), cube, linear), 0, 100);
}

/// The luminance of linear Rec.2020: the Y row of its matrix to XYZ.
const luminance_row: [3]f32 = blk: {
    const m = core.color.Primaries.rec2020.rgbToXyz() orelse unreachable;
    break :blk .{ @floatCast(m.rows[1][0]), @floatCast(m.rows[1][1]), @floatCast(m.rows[1][2]) };
};

pub inline fn luminance(p: Pixel) f32 {
    return p[0] * luminance_row[0] + p[1] * luminance_row[1] + p[2] * luminance_row[2];
}

/// Linear Rec.2020 to Oklab's cone responses (its M1 after Rec.2020 to XYZ: the same white).
const to_lms: Mat3.Kernel = blk: {
    const m1: Mat3 = .{ .rows = .{
        .{ 0.8189330101, 0.3618667424, -0.1288597137 },
        .{ 0.0329845436, 0.9293118715, 0.0361456387 },
        .{ 0.0482003018, 0.2643662691, 0.6338517070 },
    } };
    break :blk m1.mul(core.color.Primaries.rec2020.rgbToXyz() orelse unreachable).kernel();
};

const to_lab: Mat3.Kernel = (Mat3{ .rows = .{
    .{ 0.2104542553, 0.7936177850, -0.0040720468 },
    .{ 1.9779984951, -2.4285922050, 0.4505937099 },
    .{ 0.0259040371, 0.7827717662, -0.8086757660 },
} }).kernel();

/// Oklab of linear Rec.2020 `p`: L, a, b in the first three lanes.
pub inline fn oklab(p: Pixel) Pixel {
    const lms = to_lms.apply(p);
    const root = fastmath.pow(@abs(lms), simd.splat(1.0 / 3.0));
    return to_lab.apply(@select(f32, lms < simd.splat(0), -root, root));
}

/// atan(t) for t in [0, 1], within 1e-5 radians.
inline fn atanUnit(t: f32) f32 {
    const t2 = t * t;
    var poly: f32 = -0.01172120;
    inline for (.{ 0.05265332, -0.11643287, 0.19354346, -0.33262347, 0.99997726 }) |c| poly = @mulAdd(f32, poly, t2, c);
    return t * poly;
}

/// The angle of (`x`, `y`) in degrees, in [0, 360); 0 for the origin.
pub inline fn angle(y: f32, x: f32) f32 {
    const ax = @abs(x);
    const ay = @abs(y);
    const hi = @max(ax, ay);
    if (hi == 0) return 0;
    var a = atanUnit(@min(ax, ay) / hi);
    if (ay > ax) a = std.math.pi / 2.0 - a;
    if (x < 0) a = std.math.pi - a;
    if (y < 0) a = -a;
    const deg = a * (180.0 / std.math.pi);
    return if (deg < 0) deg + 360 else deg;
}

/// What `channel` reads of linear Rec.2020 `p`.
pub inline fn channelValue(p: Pixel, channel: Channel) f32 {
    switch (channel) {
        .hue, .chroma => {
            const lab = oklab(p);
            if (channel == .hue) return angle(lab[2], lab[1]);
            return @min(@sqrt(lab[1] * lab[1] + lab[2] * lab[2]) * 250, 100);
        },
        else => {
            const s = perceptual(.{ luminance(p), p[0], p[1], p[2] });
            return switch (channel) {
                .luminance => s[0],
                .red => s[1],
                .green => s[2],
                else => s[3],
            };
        },
    }
}

/// The weight of value `v` in the trapezoid `p0`..`p3` (a hue below `p0` is read a turn on).
pub inline fn trapezoid(v_in: f32, p0: f32, p1: f32, p2: f32, p3: f32, hue: bool) f32 {
    const v = if (hue and v_in < p0) v_in + 360 else v_in;
    if (v < p1) {
        if (v < p0) return 0;
        return if (p1 > p0) (v - p0) / (p1 - p0) else 1;
    }
    if (v > p2) {
        if (v > p3) return 0;
        return if (p3 > p2) (p3 - v) / (p3 - p2) else 1;
    }
    return 1;
}

/// Chroma under which a colour counts as grey, with no hue: a hue range takes it only in part,
/// fading to nothing at 0 (the angle of almost nothing is noise).
pub const grey_chroma: f32 = 6;

/// The weight of a range given as numbers, on pixel `p` scaled by `prescale` first.
pub inline fn rangeWeight(p: Pixel, prescale: f32, channel: Channel, p0: f32, p1: f32, p2: f32, p3: f32, invert: bool) f32 {
    const q = simd.withAlpha(p * simd.splat(prescale), 0);
    var w = trapezoid(channelValue(q, channel), p0, p1, p2, p3, channel == .hue);
    if (channel == .hue) w *= @min(channelValue(q, .chroma) / grey_chroma, 1);
    return if (invert) 1 - w else w;
}

/// Where a mask starts when its first part is `op`.
pub inline fn start(op: Op) f32 {
    return if (op == .add) 0 else 1;
}

/// `m` with a part's weight `w` combined into it by `op`.
pub inline fn combine(m: f32, w: f32, op: Op) f32 {
    return switch (op) {
        .add => m + w - m * w,
        .intersect => m * w,
        .subtract => m * (1 - w),
    };
}

/// The contrast curve of `c` (in -1..1) on `m`: steeper or flatter around one half, 0 and 1
/// kept. `gamma` is `contrastGamma(c)`.
pub inline fn curve(m: f32, gamma: f32) f32 {
    const v = fastmath.pow(@Vector(2, f32){ m, 1 - m }, @as(@Vector(2, f32), @splat(gamma)));
    const sum = v[0] + v[1];
    return if (sum > 0) v[0] / sum else m;
}

pub fn contrastGamma(c: f32) f32 {
    return std.math.exp2(3 * c);
}

/// A pixel mixed with its exposed self by weight `w`: `p × (1 + (factor − 1) × w)`.
pub inline fn exposed(p: Pixel, factor: f32, w: f32) Pixel {
    return simd.withAlpha(p * simd.splat(@mulAdd(f32, factor - 1, w, 1)), p[3]);
}

// --- The guided filter, and boxes -----------------------------------------------------------

/// The guided filter's regularisation, on the guide's 0-1 scale: edges much fainter than its
/// square root (3 units of the 0-100 scale) are smoothed over, stronger ones kept.
pub const guide_epsilon: f32 = 1e-3;

/// The guide of a pixel: its perceptual luminance on 0-1.
pub inline fn guide(p: Pixel, prescale: f32) f32 {
    return perceptual(simd.splat(luminance(p) * prescale))[0] * 0.01;
}

/// What the guided filter box-filters first: the guide, the mask, their squares and product.
pub inline fn guideInputs(i: f32, m: f32) Pixel {
    return .{ i, m, i * i, i * m };
}

/// From the means of `guideInputs` to the filter's coefficients a and b.
pub inline fn guideCoefficients(means: Pixel) Pixel {
    const var_i = means[2] - means[0] * means[0];
    const cov = means[3] - means[0] * means[1];
    const a = cov / (@max(var_i, 0) + guide_epsilon);
    return .{ a, means[1] - a * means[0], 0, 0 };
}

/// The filtered mask from the means of the coefficients and the guide.
pub inline fn guided(means: Pixel, i: f32) f32 {
    return std.math.clamp(@mulAdd(f32, means[0], i, means[1]), 0, 1);
}

/// A box filter along one line: `dst.v[at(k)]` = the mean of `src.v[at(j)]` for |j − k| ≤
/// `radius` within the line of `n`, where `at(k) = first + k × step`. Running sums, started
/// afresh every block of outputs so their rounding never builds up. `src` and `dst` have a `v`
/// to index (a slice wrapper on the CPU, a storage buffer on the GPU); they may not be the same.
pub inline fn boxLine(src: anytype, dst: anytype, first: u32, step: u32, n: u32, radius: u32) void {
    const block = @max(2 * radius + 1, 64);
    var sum: Pixel = simd.splat(0);
    var k: u32 = 0;
    while (k < n) : (k += 1) {
        const lo = if (k > radius) k - radius else 0;
        const hi = @min(k + radius, n - 1);
        if (k % block == 0) {
            sum = simd.splat(0);
            var j = lo;
            while (j <= hi) : (j += 1) sum += src.v[first + j * step];
        } else {
            // Slide: the one that came in on the right, the one that left on the left.
            if (k + radius <= n - 1) sum += src.v[first + hi * step];
            if (k > radius) sum -= src.v[first + (lo - 1) * step];
        }
        const count: f32 = @floatFromInt(hi - lo + 1);
        dst.v[first + k * step] = sum * simd.splat(1 / count);
    }
}

/// The box radius in pixels of a view at `scale` (its pixels per pixel of the full picture)
/// for a radius of `r` full-size pixels.
pub fn scaledRadius(r: f32, scale: f32) u32 {
    const v = @round(r * scale);
    return if (v >= 1) @intFromFloat(@min(v, 65535)) else 0;
}

/// Three boxes of radius b have the variance b(b + 1): the b for a Gaussian of `sigma`.
pub fn blurRadius(sigma: f32, scale: f32) u32 {
    const s = sigma * scale;
    if (!(s >= 0.5)) return 0;
    return @intFromFloat(@min(@round(@sqrt(s * s + 0.25) - 0.5), 65535));
}

// --- What the GPU entry points receive ------------------------------------------------------

/// One part, one dispatch.
pub const PartPush = extern struct {
    count: u32,
    op: u32,
    /// 0 a range on the picture, 1 the plane bound.
    plane: u32,
    channel: u32,
    invert: u32,
    /// 1 when this is the mask's first part: it starts the mask instead of combining.
    first: u32,
    p0: f32,
    p1: f32,
    p2: f32,
    p3: f32,
    prescale: f32,
};

/// What `mask_refine` does to a mask, its picture and a work plane, one pixel per invocation.
pub const Mode = enum(u32) {
    /// work = guideInputs(guide(picture), mask)
    guide_inputs,
    /// work = guideCoefficients(work)
    guide_coefficients,
    /// mask = guided(work, guide(picture))
    guide_apply,
    /// work = (mask, 0, 0, 0)
    spread,
    /// mask = work.x
    gather,
    /// mask = curve(mask, gamma)
    curve,
};

pub const RefinePush = extern struct {
    count: u32,
    mode: u32,
    prescale: f32,
    gamma: f32,
};

/// One pass of a box: along rows (`columns` 0: one invocation per row) or along columns.
pub const BoxPush = extern struct {
    width: u32,
    height: u32,
    radius: u32,
    columns: u32,

    pub fn lines(p: BoxPush) u32 {
        return if (p.columns != 0) p.width else p.height;
    }
};

/// A pixel of a refinement pass, as the GPU runs it (`picture`, `mask`, `work` are indexable
/// through `v`).
pub inline fn refinePixel(picture: anytype, mask: anytype, work: anytype, p: RefinePush, i: u32) void {
    switch (@as(Mode, @fromBackingInt(@intCast(p.mode)))) {
        .guide_inputs => work.v[i] = guideInputs(guide(picture.v[i], p.prescale), mask.v[i]),
        .guide_coefficients => work.v[i] = guideCoefficients(work.v[i]),
        .guide_apply => mask.v[i] = guided(work.v[i], guide(picture.v[i], p.prescale)),
        .spread => work.v[i] = .{ mask.v[i], 0, 0, 0 },
        .gather => mask.v[i] = work.v[i][0],
        .curve => mask.v[i] = curve(mask.v[i], p.gamma),
    }
}

/// One line of a box pass (`line` < `p.lines()`).
pub inline fn boxPass(src: anytype, dst: anytype, p: BoxPush, line: u32) void {
    if (p.columns != 0) boxLine(src, dst, line, p.width, p.height, p.radius) else boxLine(src, dst, line * p.width, 1, p.width, p.radius);
}

pub const ExposurePush = extern struct {
    count: u32,
    factor: f32,
    opacity: f32,
};

// --- The CPU driver -------------------------------------------------------------------------

const Pixels = struct { v: []Pixel };
const Floats = struct { v: []f32 };

/// Writes `mask` evaluated on `picture` (scaled by `prescale` when read) into `out`, one
/// weight per pixel, then refines it at `scale` (pixels of `picture` per pixel of the full
/// picture). `planes` are the named masks parts refer to. No parts: the whole picture.
pub fn evaluate(gpa: Allocator, io: std.Io, picture: core.Image, mask: Mask, planes: []const []const f32, prescale: f32, scale: f32, out: []f32) (Allocator.Error || error{Canceled})!void {
    std.debug.assert(out.len == picture.pixels.len);
    const ctx: EvalContext = .{ .picture = picture, .parts = mask.parts, .planes = planes, .prescale = prescale, .out = out };
    try rows(io, picture, &ctx, EvalContext.band);
    try refine(gpa, io, picture, mask.refine, prescale, scale, out);
}

const EvalContext = struct {
    picture: core.Image,
    parts: []const Part,
    planes: []const []const f32,
    prescale: f32,
    out: []f32,

    fn band(c: *const EvalContext, begin: usize, end: usize) void {
        const w = c.picture.width;
        for (begin * w..end * w) |i| {
            const p = c.picture.pixels[i];
            var m: f32 = if (c.parts.len == 0) 1 else start(c.parts[0].op);
            for (c.parts) |part| {
                const weight = switch (part.source) {
                    .range => |r| rangeWeight(p, c.prescale, r.channel, r.points[0], r.points[1], r.points[2], r.points[3], r.invert),
                    .plane => |n| c.planes[n][i],
                };
                m = combine(m, weight, part.op);
            }
            c.out[i] = m;
        }
    }
};

fn rows(io: std.Io, picture: core.Image, ctx: anytype, comptime func: anytype) error{Canceled}!void {
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), picture.height, 16);
    try core.parallel.forRange(io, picture.height, grain, ctx, func);
}

/// The refinements of `r` on `mask` (of `picture`'s size) in place.
pub fn refine(gpa: Allocator, io: std.Io, picture: core.Image, r: Refine, prescale: f32, scale: f32, mask: []f32) (Allocator.Error || error{Canceled})!void {
    const feather = scaledRadius(r.feather, scale);
    const blur = blurRadius(r.blur, scale);
    if (feather != 0 or blur != 0) {
        const n = picture.pixels.len;
        const work = try gpa.alloc(Pixel, n);
        defer gpa.free(work);
        const temp = try gpa.alloc(Pixel, n);
        defer gpa.free(temp);
        const w: Pixels = .{ .v = work };
        const m: Floats = .{ .v = mask };
        const pic: Pixels = .{ .v = picture.pixels };
        const dims: Dims = .{ .width = picture.width, .height = picture.height };
        if (feather != 0) {
            try refinePass(io, dims, pic, m, w, .guide_inputs, prescale, 1);
            try box(io, dims, work, temp, feather);
            try refinePass(io, dims, pic, m, w, .guide_coefficients, prescale, 1);
            try box(io, dims, work, temp, feather);
            try refinePass(io, dims, pic, m, w, .guide_apply, prescale, 1);
        }
        if (blur != 0) {
            try refinePass(io, dims, pic, m, w, .spread, prescale, 1);
            for (0..3) |_| try box(io, dims, work, temp, blur);
            try refinePass(io, dims, pic, m, w, .gather, prescale, 1);
        }
    }
    if (r.contrast != 0) {
        try refinePass(io, .{ .width = picture.width, .height = picture.height }, .{ .v = picture.pixels }, .{ .v = mask }, .{ .v = &.{} }, .curve, prescale, contrastGamma(r.contrast));
    }
}

const Dims = struct { width: u32, height: u32 };

fn refinePass(io: std.Io, dims: Dims, picture: Pixels, mask: Floats, work: Pixels, mode: Mode, prescale: f32, gamma: f32) error{Canceled}!void {
    const Ctx = struct {
        picture: Pixels,
        mask: Floats,
        work: Pixels,
        push: RefinePush,
        width: u32,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            for (begin * c.width..end * c.width) |i| refinePixel(c.picture, c.mask, c.work, c.push, @intCast(i));
        }
    };
    const ctx: Ctx = .{
        .picture = picture,
        .mask = mask,
        .work = work,
        .push = .{ .count = dims.width * dims.height, .mode = @backingInt(mode), .prescale = prescale, .gamma = gamma },
        .width = dims.width,
    };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), dims.height, 16);
    try core.parallel.forRange(io, dims.height, grain, &ctx, Ctx.band);
}

/// A box of `radius` over `plane`, in place (`temp` of the same size in between).
fn box(io: std.Io, dims: Dims, plane: []Pixel, temp: []Pixel, radius: u32) error{Canceled}!void {
    try boxPasses(io, .{ .v = plane }, .{ .v = temp }, .{ .width = dims.width, .height = dims.height, .radius = radius, .columns = 0 });
    try boxPasses(io, .{ .v = temp }, .{ .v = plane }, .{ .width = dims.width, .height = dims.height, .radius = radius, .columns = 1 });
}

fn boxPasses(io: std.Io, src: Pixels, dst: Pixels, push: BoxPush) error{Canceled}!void {
    const Ctx = struct {
        src: Pixels,
        dst: Pixels,
        push: BoxPush,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            for (begin..end) |line| boxPass(c.src, c.dst, c.push, @intCast(line));
        }
    };
    const ctx: Ctx = .{ .src = src, .dst = dst, .push = push };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), push.lines(), 16);
    try core.parallel.forRange(io, push.lines(), grain, &ctx, Ctx.band);
}

/// Exposure by `factor` through `mask` (null: everywhere) at `opacity`, in place.
pub fn applyExposure(io: std.Io, picture: core.Image, mask: ?[]const f32, factor: f32, opacity: f32) error{Canceled}!void {
    const Ctx = struct {
        picture: core.Image,
        mask: ?[]const f32,
        factor: f32,
        opacity: f32,

        fn band(c: *const @This(), begin: usize, end: usize) void {
            const w = c.picture.width;
            for (begin * w..end * w) |i| {
                const weight = if (c.mask) |m| m[i] * c.opacity else c.opacity;
                c.picture.pixels[i] = exposed(c.picture.pixels[i], c.factor, weight);
            }
        }
    };
    const ctx: Ctx = .{ .picture = picture, .mask = mask, .factor = factor, .opacity = opacity };
    try rows(io, picture, &ctx, Ctx.band);
}

test {
    _ = @import("tests/mask_test.zig");
}
