//! Linear raw: a file that holds pixels, not photosites. Someone demosaiced it before (a phone, a
//! converter), or the sensor has no colour filters at all (a monochrome camera). One pass takes the
//! raw samples to the picture the demosaic would give: levels, white balance and the clipped
//! highlights, at full size or with each 2 × 2 pixels averaged into one.
//!
//! A clipped colour is rebuilt as on a mosaic (`highlights`), from the two others of the same
//! pixel rather than from neighbours.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const prepare = @import("prepare.zig");
const highlights = @import("highlights.zig");
const Multipliers = @import("white_balance.zig").Multipliers;
const SensorImage = raw.SensorImage;
const Rect = core.Rect;

pub const Error = prepare.Error || core.Image.InitError;

/// What the GPU entry point receives as push constants (one invocation per pixel of the result).
pub const Push = extern struct {
    /// The result's size.
    width: u32,
    height: u32,
    /// 1: each pixel is the mean of 2 × 2.
    half: u32,
    /// Samples in a row of the whole image, and in a pixel (1 or 3).
    stride: u32,
    channels: u32,
    /// Where the area starts in the image, and where the active area does.
    area_x: u32,
    area_y: u32,
    active_x: u32,
    active_y: u32,
    /// The black pattern: `rows` × `columns` pixels.
    rows: u32,
    columns: u32,
    /// Offsets into the parameters of the deltas per column and per row, or `prepare.no_deltas`.
    delta_h: u32,
    delta_v: u32,
    method: Method,
    factors: [3]f32,
    /// The clip level of red, green and blue after white balance.
    clip: [3]f32,
    chroma: [3]f32,
    /// The lowest clip level: the white of the clip method.
    floor: f32,

    pub fn count(p: Push) u32 {
        return p.width * p.height;
    }
};

/// What becomes of clipped highlights.
pub const Method = enum(u32) { none, reconstruct, clip };

/// The push constants, and the parameters they point into (black levels, scales, then the column
/// and row deltas), in the caller's allocator.
pub const Inputs = struct {
    push: Push,
    params: []f32,
};

/// Whether `image` is developed here: pixels of one value or of red, green and blue.
pub fn holds(image: SensorImage) bool {
    return image.cfa == null and (image.channels == 1 or image.channels == 3);
}

/// What both backends need to read `area` of `image`, balanced by `m`, its highlights as `r` says.
pub fn inputs(gpa: Allocator, image: SensorImage, area: Rect, m: Multipliers, r: ?highlights.Reconstruction, half: bool) Error!Inputs {
    try image.validate(null);
    if (!holds(image)) return error.NotMosaic;
    if (area.isEmpty() or !image.active_area.contains(area)) return error.OutOfBounds;
    const ch: usize = image.channels;
    const have_levels = image.black.levels.len != 0;
    const zero: [3]f32 = @splat(0);
    const levels: []const f32 = if (have_levels) image.black.levels else zero[0..ch];
    const dh = image.black.delta_h;
    const dv = image.black.delta_v;
    const params = try gpa.alloc(f32, 2 * levels.len + dh.len + dv.len);
    errdefer gpa.free(params);
    @memcpy(params[0..levels.len], levels);
    for (params[levels.len..][0..levels.len], levels, 0..) |*s, level, k| {
        const span = image.white[k % ch] - level;
        if (!(span > 0)) return error.InvalidData;
        s.* = 1 / span;
    }
    @memcpy(params[2 * levels.len ..][0..dh.len], dh);
    @memcpy(params[2 * levels.len + dh.len ..][0..dv.len], dv);
    var clip: [3]f32 = undefined;
    for (&clip, m.rgb) |*o, f| o.* = f * highlights.clipped_level;
    return .{ .params = params, .push = .{
        .width = if (half) area.width / 2 else area.width,
        .height = if (half) area.height / 2 else area.height,
        .half = @intFromBool(half),
        .stride = image.width * image.channels,
        .channels = image.channels,
        .area_x = area.x,
        .area_y = area.y,
        .active_x = image.active_area.x,
        .active_y = image.active_area.y,
        .rows = if (have_levels) image.black.rows else 1,
        .columns = if (have_levels) image.black.columns else 1,
        .delta_h = if (dh.len != 0) @intCast(2 * levels.len) else prepare.no_deltas,
        .delta_v = if (dv.len != 0) @intCast(2 * levels.len + dh.len) else prepare.no_deltas,
        .method = if (r) |x| switch (x.method) {
            .reconstruct => .reconstruct,
            .clip => .clip,
        } else .none,
        .factors = m.rgb,
        .clip = clip,
        .chroma = if (r) |x| x.chroma else @splat(0),
        .floor = @min(m.rgb[0], m.rgb[1], m.rgb[2]),
    } };
}

/// Pixel (`x`, `y`) of the area. `src.sample(i)` is raw sample `i` as a float, `params.v` the
/// parameters, `p` a pointer to a `Push`.
inline fn one(src: anytype, params: anytype, p: anytype, x: u32, y: u32) [3]f32 {
    const ix = p.area_x + x;
    const iy = p.area_y + y;
    const ax = ix - p.active_x;
    const ay = iy - p.active_y;
    const ch = p.channels;
    const scales = p.rows * p.columns * ch;
    const at = ((ay % p.rows) * p.columns + ax % p.columns) * ch;
    var delta: f32 = 0;
    if (p.delta_v != prepare.no_deltas) delta += params.v[p.delta_v + ay];
    if (p.delta_h != prepare.no_deltas) delta += params.v[p.delta_h + ax];
    const i = iy * p.stride + ix * ch;
    const first = prepare.site(src.sample(i), params.v[at] + delta, params.v[scales + at]);
    if (ch == 1) {
        const v = if (p.method == .clip) @min(first, 1) else first;
        return .{ v, v, v };
    }
    const r = first * p.factors[0];
    const g = prepare.site(src.sample(i + 1), params.v[at + 1] + delta, params.v[scales + at + 1]) * p.factors[1];
    const b = prepare.site(src.sample(i + 2), params.v[at + 2] + delta, params.v[scales + at + 2]) * p.factors[2];
    if (p.method == .none) return .{ r, g, b };
    if (p.method == .clip) return .{ @min(r, p.floor), @min(g, p.floor), @min(b, p.floor) };
    const r0 = @max(r, 0);
    const g0 = @max(g, 0);
    const b0 = @max(b, 0);
    return .{
        if (r >= p.clip[0]) @max(r, 0.5 * (g0 + b0) + p.chroma[0]) else r,
        if (g >= p.clip[1]) @max(g, 0.5 * (r0 + b0) + p.chroma[1]) else g,
        if (b >= p.clip[2]) @max(b, 0.5 * (r0 + g0) + p.chroma[2]) else b,
    };
}

/// Pixel (`x`, `y`) of the result. Both the CPU's path and the GPU entry point use it.
pub inline fn pixel(src: anytype, params: anytype, p: anytype, x: u32, y: u32) core.Pixel {
    if (p.half == 0) {
        const v = one(src, params, p, x, y);
        return .{ v[0], v[1], v[2], 1 };
    }
    const a = one(src, params, p, 2 * x, 2 * y);
    const b = one(src, params, p, 2 * x + 1, 2 * y);
    const c = one(src, params, p, 2 * x, 2 * y + 1);
    const d = one(src, params, p, 2 * x + 1, 2 * y + 1);
    return .{
        0.25 * (a[0] + b[0] + c[0] + d[0]),
        0.25 * (a[1] + b[1] + c[1] + d[1]),
        0.25 * (a[2] + b[2] + c[2] + d[2]),
        1,
    };
}

/// `area` of `image` (or each 2 × 2 of its pixels as one, `half`), in the camera's colours
/// balanced by `m`: a new image the caller frees.
pub fn picture(gpa: Allocator, io: std.Io, image: SensorImage, area: Rect, m: Multipliers, r: ?highlights.Reconstruction, half: bool) Error!core.Image {
    const in = try inputs(gpa, image, area, m, r, half);
    defer gpa.free(in.params);
    var out = try core.Image.init(gpa, in.push.width, in.push.height);
    errdefer out.deinit(gpa);
    const Ctx = struct {
        push: Push,
        params: struct { v: []const f32 },
        samples: struct {
            v: []const u16,

            pub inline fn sample(s: @This(), i: u32) f32 {
                return @floatFromInt(s.v[i]);
            }
        },
        out: core.Image,

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            // The kind of file known when compiling: the loop over a row has no choice left.
            switch (c.push.half == 1) {
                inline else => |h| switch (c.push.channels == 1) {
                    inline else => |grey| {
                        var p = c.push;
                        for (begin..end) |y| for (c.out.row(@intCast(y)), 0..) |*o, x| {
                            p.half = @intFromBool(h);
                            p.channels = if (grey) 1 else 3;
                            o.* = pixel(c.samples, c.params, &p, @intCast(x), @intCast(y));
                        };
                    },
                },
            }
        }
    };
    const ctx: Ctx = .{ .push = in.push, .params = .{ .v = in.params }, .samples = .{ .v = image.pixels }, .out = out };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), out.height, 16);
    try core.parallel.forRange(io, out.height, grain, &ctx, Ctx.rows);
    return out;
}

test {
    _ = @import("tests/linear_test.zig");
}
