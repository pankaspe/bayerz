//! Highlight reconstruction, on the white-balanced mosaic before the demosaic. White balance
//! raises red and blue more than green, so a light that clipped all three would come out pink:
//! green held at its clip, the others above it. A clipped site takes instead the mean of its
//! neighbours of the two other colours, plus how much its colour stands apart from theirs just
//! outside the clipped areas (one figure per colour, from the whole picture, so a part developed
//! alone is that part of the whole); it never goes below what it holds. The other method holds
//! every site at the lowest clip level: a neutral white, with no detail left in it.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const prepare = @import("prepare.zig");
const Mosaic = prepare.Mosaic;
const Multipliers = @import("white_balance.zig").Multipliers;
const colors = @import("colors.zig");
const Colors = colors.Colors;

pub const Method = enum { reconstruct, clip };

/// A normalised site at or above this (white is 1) counts as clipped: a hair below 1, so a
/// sample at the white level counts whatever the rounding of its normalisation.
pub const clipped_level: f32 = 1 - 1e-4;

/// Sites just below clipping that tell a colour's difference from the others: those within
/// this many cells of a cell where the colour clipped.
pub const border = 4;

/// Below this share of its clip level, a site near a clipped area is too dark to tell its
/// colour's difference.
pub const dark_share = 0.2;

/// What the kernel needs to know of the whole picture.
pub const Reconstruction = struct {
    method: Method,
    /// Per colour (red, green, blue), what a clipped site adds to its neighbours' mean.
    chroma: [3]f32 = @splat(0),
};

/// What the GPU entry point receives as push constants (one invocation per site).
pub const Push = extern struct {
    width: u32,
    height: u32,
    colors: Colors,
    /// 0 reconstruct, 1 clip.
    method: u32,
    /// The clip level of red, green and blue after white balance.
    clip: [3]f32,
    chroma: [3]f32,
    /// The lowest clip level: the white of the clip method.
    floor: f32,

    pub fn init(r: Reconstruction, m: Multipliers, cfa: raw.SensorImage.Cfa, width: u32, height: u32) Push {
        var clip: [3]f32 = undefined;
        for (&clip, m.rgb) |*o, f| o.* = f * clipped_level;
        return .{
            .width = width,
            .height = height,
            .colors = .init(cfa),
            .method = @intFromBool(r.method == .clip),
            .clip = clip,
            .chroma = r.chroma,
            .floor = @min(m.rgb[0], m.rgb[1], m.rgb[2]),
        };
    }
};

/// One of three values, chosen without indexing (the device reads a run-time index of the push
/// constants wrong).
inline fn pick(c: u32, a: f32, b: f32, d: f32) f32 {
    return if (c == 0) a else if (c == 1) b else d;
}

/// The value of site (x, y) of a mosaic read through `src.at(index)`; `p` points to a `Push`.
/// Both the CPU's path and the GPU entry point use it.
pub inline fn site(src: anytype, p: anytype, x: u32, y: u32) f32 {
    return siteIn(null, src, p, x, y);
}

/// `site`, where the pattern may be known when compiling (`colors.atIn`).
inline fn siteIn(comptime six: ?bool, src: anytype, p: anytype, x: u32, y: u32) f32 {
    const w = p.width;
    const v = src.at(y * w + x);
    if (p.method == 1) return @min(v, p.floor);
    const c = colors.atIn(six, &p.colors, x, y);
    if (!(v >= pick(c, p.clip[0], p.clip[1], p.clip[2]))) return v;
    var s0: f32 = 0;
    var s1: f32 = 0;
    var s2: f32 = 0;
    var n0: f32 = 0;
    var n1: f32 = 0;
    var n2: f32 = 0;
    const x1 = @min(x + 1, w - 1);
    const y1 = @min(y + 1, p.height - 1);
    var yy: u32 = if (y == 0) 0 else y - 1;
    while (yy <= y1) : (yy += 1) {
        var xx: u32 = if (x == 0) 0 else x - 1;
        while (xx <= x1) : (xx += 1) {
            const o = colors.atIn(six, &p.colors, xx, yy);
            const s = @max(src.at(yy * w + xx), 0);
            if (o == 0) {
                s0 += s;
                n0 += 1;
            } else if (o == 1) {
                s1 += s;
                n1 += 1;
            } else {
                s2 += s;
                n2 += 1;
            }
        }
    }
    // The means of the two other colours. A 3 × 3 neighbourhood holds every colour, but for a few
    // sites of an X-Trans mosaic's edge, cut short: there the colour found stands for both.
    var a = if (c == 0) s1 / @max(n1, 1) else s0 / @max(n0, 1);
    var b = if (c == 2) s1 / @max(n1, 1) else s2 / @max(n2, 1);
    if (six != false) {
        if ((if (c == 0) n1 else n0) == 0) a = b;
        if ((if (c == 2) n1 else n2) == 0) b = a;
    }
    return @max(v, 0.5 * (a + b) + pick(c, p.chroma[0], p.chroma[1], p.chroma[2]));
}

pub const Error = prepare.Error;

/// What `apply` needs of `image` for multipliers `m`: null when the method changes nothing (no
/// site clipped, for reconstruction; no method). Reads the whole camera's picture from its raw samples,
/// normalised as `prepare` does, in cells of the pattern's (`Cfa.cell`).
pub fn survey(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, m: Multipliers, asked: ?Method) Error!?Reconstruction {
    const method = asked orelse return null;
    if (method == .clip) return .{ .method = .clip };
    try image.validate(null);
    const cfa = image.cfa orelse {
        // Linear raw: a cell is a pixel. One value a pixel has no colour to rebuild.
        if (image.channels == 1) return null;
        if (image.channels != 3) return error.NotMosaic;
        return surveyCells(1, gpa, io, image, m, undefined);
    };
    if (image.channels != 1) return error.NotMosaic;
    return switch (cfa.cell() orelse return error.NotMosaic) {
        2 => surveyCells(2, gpa, io, image, m, cfa),
        else => surveyCells(3, gpa, io, image, m, cfa),
    };
}

/// `side`: of a cell, in sites; 1: the pixels of linear raw (`cfa` is not read).
fn surveyCells(comptime side: u32, gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, m: Multipliers, cfa: raw.SensorImage.Cfa) Error!?Reconstruction {
    const crop = image.crop;
    if (!image.active_area.contains(crop)) return error.OutOfBounds;
    const cw: usize = crop.width / side;
    const ch: usize = crop.height / side;
    if (cw == 0 or ch == 0) return null;

    const have_levels = image.black.levels.len != 0;
    const levels: []const f32 = if (have_levels) image.black.levels else &@as([Survey(side).channels]f32, @splat(0));
    const scale = try gpa.alloc(f32, levels.len);
    defer gpa.free(scale);
    for (scale, levels, 0..) |*o, level, k| {
        const span = image.white[k % Survey(side).channels] - level;
        if (!(span > 0)) return error.InvalidData;
        o.* = 1 / span;
    }
    // No raw sample below this can be clipped, whatever its black level: most are skipped by
    // one comparison of integers.
    var lowest: f32 = std.math.inf(f32);
    for (levels, 0..) |level, k| lowest = @min(lowest, clipped_level * (image.white[k % Survey(side).channels] - level) + level);
    var low_v: f32 = 0;
    for (image.black.delta_v) |d| low_v = @min(low_v, d);
    var low_h: f32 = 0;
    for (image.black.delta_h) |d| low_h = @min(low_h, d);
    const floor_raw: u16 = @intFromFloat(std.math.clamp(@floor(lowest + low_v + low_h - 1), 0, 65535));
    const n = cw * ch;
    const cells = try gpa.alloc(u8, 3 * n);
    defer gpa.free(cells);
    const rows = try gpa.alloc(RowSums, ch);
    defer gpa.free(rows);
    const S = Survey(side);
    var of: [2][S.sites]u2 = @splat(.{ 0, 1, 2 } ++ @as([S.sites - 3]u2, @splat(0)));
    if (side != 1) {
        const shifted = cfa.shifted(crop.x, crop.y);
        for (&of, 0..) |*cell, k| for (cell, 0..) |*o, i| {
            o.* = @intCast(shifted.at(@intCast(k * side + i % side), @intCast(i / side)));
        };
    }
    const ctx: S = .{
        .image = &image,
        .levels = levels,
        .scale = scale,
        .rows = if (have_levels) image.black.rows else 1,
        .columns = if (have_levels) image.black.columns else 1,
        .colors = of,
        .floor_raw = floor_raw,
        .factors = m.rgb,
        .width = cw,
        .height = ch,
        .flags = cells[0..n],
        .spread = cells[n..][0..n],
        .near = cells[2 * n ..][0..n],
        .sums = rows,
    };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), ch, 8);
    try core.parallel.forRange(io, ch, grain, &ctx, S.flagRows);
    for (rows) |r| {
        if (r.any) break;
    } else return null;
    try core.parallel.forRange(io, ch, grain, &ctx, S.spreadRows);
    try core.parallel.forRange(io, ch, grain, &ctx, S.spreadColumns);
    try core.parallel.forRange(io, ch, grain, &ctx, S.measureRows);

    // Row by row in order: the same sums on any number of threads.
    var sum: [3]f64 = @splat(0);
    var count: [3]u64 = @splat(0);
    for (rows) |r| for (&sum, &count, r.sum, r.count) |*s, *k, rs, rk| {
        s.* += rs;
        k.* += rk;
    };
    var r: Reconstruction = .{ .method = .reconstruct };
    for (&r.chroma, sum, count) |*o, s, k| o.* = if (k == 0) 0 else @floatCast(s / @as(f64, @floatFromInt(k)));
    return r;
}

const RowSums = struct {
    sum: [3]f64,
    count: [3]u64,
    any: bool,
};

/// The survey's work, on the cells of the camera's picture (its crop), row by row.
fn Survey(comptime side: u32) type {
    return struct {
        const Self = @This();
        /// Values a pixel of the image holds, and values in a cell.
        const channels = if (side == 1) 3 else 1;
        const sites = side * side * channels;

        image: *const raw.SensorImage,
        levels: []const f32,
        scale: []const f32,
        rows: usize,
        columns: usize,
        /// The colour of each site of a cell, row by row: of the first cell and of the one next
        /// to it. An X-Trans's 3 × 3 cells exchange red and blue at every step.
        colors: [2][sites]u2,
        /// Raw samples below this are not clipped.
        floor_raw: u16,
        factors: [3]f32,
        width: usize,
        height: usize,
        /// Which colours clipped in each cell; those spread along rows; then along columns too.
        flags: []u8,
        spread: []u8,
        near: []u8,
        sums: []RowSums,

        /// Value `i` of the cell at (cx, cy) of the crop, normalised: the same steps as `prepare`.
        fn site(s: *const Self, cx: usize, cy: usize, i: usize) f32 {
            const image = s.image;
            const c = i % channels;
            const ix = image.crop.x + side * cx + (i / channels) % side;
            const iy = image.crop.y + side * cy + (i / channels) / side;
            const ax = ix - image.active_area.x;
            const ay = iy - image.active_area.y;
            const at = ((ay % s.rows) * s.columns + ax % s.columns) * channels + c;
            var black = s.levels[at] + if (image.black.delta_v.len != 0) image.black.delta_v[ay] else 0;
            if (image.black.delta_h.len != 0) black += image.black.delta_h[ax];
            return prepare.site(@floatFromInt(image.pixels[(iy * @as(usize, image.width) + ix) * channels + c]), black, s.scale[at]);
        }

        fn flagRows(s: *const Self, begin: usize, end: usize) align(64) void {
            const image = s.image;
            const stride: usize = @as(usize, image.width) * channels;
            for (begin..end) |y| {
                var any: u8 = 0;
                const top = image.pixels[(image.crop.y + side * y) * stride + image.crop.x * channels ..];
                for (0..s.width) |x| {
                    var f: u8 = 0;
                    var most: u16 = 0;
                    inline for (0..side) |j| inline for (0..side * channels) |i| {
                        most = @max(most, top[j * stride + side * channels * x + i]);
                    };
                    if (most >= s.floor_raw) for (s.colors[(x + y) % 2], 0..) |c, i| {
                        if (s.site(x, y, i) >= clipped_level) f |= @as(u8, 1) << c;
                    };
                    s.flags[y * s.width + x] = f;
                    any |= f;
                }
                s.sums[y] = .{ .sum = @splat(0), .count = @splat(0), .any = any != 0 };
            }
        }

        fn spreadRows(s: *const Self, begin: usize, end: usize) align(64) void {
            const w = s.width;
            for (begin..end) |y| {
                const from = s.flags[y * w ..][0..w];
                const to = s.spread[y * w ..][0..w];
                @memcpy(to, from);
                for (1..border + 1) |k| {
                    if (k >= w) break;
                    for (to[k..], from[0 .. w - k]) |*o, f| o.* |= f;
                    for (to[0 .. w - k], from[k..]) |*o, f| o.* |= f;
                }
            }
        }

        fn spreadColumns(s: *const Self, begin: usize, end: usize) void {
            const w = s.width;
            for (begin..end) |y| {
                const to = s.near[y * w ..][0..w];
                @memset(to, 0);
                for (y -| border..@min(y + border + 1, s.height)) |k| {
                    for (to, s.spread[k * w ..][0..w]) |*o, f| o.* |= f;
                }
            }
        }

        /// Unclipped cells near a clipped area: how far each colour stands from the other two.
        fn measureRows(s: *const Self, begin: usize, end: usize) align(64) void {
            for (begin..end) |y| {
                var r = s.sums[y];
                for (0..s.width) |x| {
                    const at = y * s.width + x;
                    const near = s.near[at];
                    if (s.flags[at] != 0 or near == 0) continue;
                    var value: [3]f32 = @splat(0);
                    var n: [3]f32 = @splat(0);
                    for (s.colors[(x + y) % 2], 0..) |c, i| {
                        value[c] += s.site(x, y, i);
                        n[c] += 1;
                    }
                    for (&value, n, s.factors) |*v, k, f| v.* = v.* / k * f;
                    for (0..3) |c| {
                        if (near & (@as(u8, 1) << @intCast(c)) == 0) continue;
                        if (!(value[c] > dark_share * s.factors[c])) continue;
                        const others = value[0] + value[1] + value[2] - value[c];
                        r.sum[c] += value[c] - 0.5 * others;
                        r.count[c] += 1;
                    }
                }
                s.sums[y] = r;
            }
        }
    };
}

/// Rebuilds the clipped sites of `mosaic` (white-balanced by `m`) as `r` says. Only clipped
/// sites change, so only their new values are kept aside (by row) until every site has been read.
pub fn apply(gpa: std.mem.Allocator, io: std.Io, mosaic: *Mosaic, m: Multipliers, r: Reconstruction) Error!void {
    if (mosaic.width < 2 or mosaic.height < 2) return;
    return switch (mosaic.cfa.width == 6) {
        inline else => |six| applyTo(six, gpa, io, mosaic, m, r),
    };
}

fn applyTo(comptime six: bool, gpa: std.mem.Allocator, io: std.Io, mosaic: *Mosaic, m: Multipliers, r: Reconstruction) Error!void {
    const Rows = Context(six);
    const h = mosaic.height;
    const offsets = try gpa.alloc(usize, h + 1);
    defer gpa.free(offsets);
    var ctx: Rows = .{ .samples = mosaic.samples, .push = .init(r, m, mosaic.cfa, mosaic.width, h), .offsets = offsets, .values = &.{} };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), h, 16);
    if (r.method == .clip) return core.parallel.forRange(io, h, grain, &ctx, Rows.clipRows);
    try core.parallel.forRange(io, h, grain, &ctx, Rows.countRows);
    // Row y's sites go at offsets[y]: a count becomes where its row starts.
    var total: usize = 0;
    for (offsets[0..h]) |*o| {
        const k = o.*;
        o.* = total;
        total += k;
    }
    offsets[h] = total;
    if (total == 0) return;
    ctx.values = try gpa.alloc(f32, total);
    defer gpa.free(ctx.values);
    try core.parallel.forRange(io, h, grain, &ctx, Rows.rebuildRows);
    try core.parallel.forRange(io, h, grain, &ctx, Rows.writeRows);
}

fn Context(comptime six: bool) type {
    return struct {
        const Self = @This();

        samples: []f32,
        push: Push,
        /// Per row, its first clipped site in `values` (first its count).
        offsets: []usize,
        values: []f32,

        pub inline fn at(c: *const Self, i: u32) f32 {
            return c.samples[i];
        }

        fn clipped(c: *const Self, x: usize, y: usize) bool {
            const v = c.samples[y * c.push.width + x];
            const color = colors.atIn(six, &c.push.colors, @intCast(x), @intCast(y));
            return v >= pick(color, c.push.clip[0], c.push.clip[1], c.push.clip[2]);
        }

        fn clipRows(c: *const Self, begin: usize, end: usize) void {
            const w = c.push.width;
            for (c.samples[begin * w .. end * w]) |*v| v.* = @min(v.*, c.push.floor);
        }

        fn countRows(c: *const Self, begin: usize, end: usize) void {
            for (begin..end) |y| {
                var k: usize = 0;
                for (0..c.push.width) |x| k += @intFromBool(c.clipped(x, y));
                c.offsets[y] = k;
            }
        }

        /// Aligned: the same loop ran up to a tenth slower where the linker put it 16 bytes off.
        fn rebuildRows(c: *const Self, begin: usize, end: usize) align(64) void {
            for (begin..end) |y| {
                var at_value = c.offsets[y];
                for (0..c.push.width) |x| if (c.clipped(x, y)) {
                    c.values[at_value] = siteIn(six, c, &c.push, @intCast(x), @intCast(y));
                    at_value += 1;
                };
            }
        }

        fn writeRows(c: *const Self, begin: usize, end: usize) void {
            const w = c.push.width;
            for (begin..end) |y| {
                var at_value = c.offsets[y];
                for (0..w) |x| if (c.clipped(x, y)) {
                    c.samples[y * w + x] = c.values[at_value];
                    at_value += 1;
                };
            }
        }
    };
}

test {
    _ = @import("tests/highlights_test.zig");
}
