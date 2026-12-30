//! Reads WebP's lossy pictures: one key frame of VP8 (RFC 6386), its loop filter and its colour
//! brought to full size as libwebp does, so the pixels are the same. The bytes are untrusted:
//! every length is checked; data cut short reads as zeros.

const std = @import("std");
const Allocator = std.mem.Allocator;
const tables = @import("bz_codec").vp8_tables;
const shrink = @import("shrink.zig");

pub const Error = shrink.Error;
pub const Size = struct { width: u32, height: u32 };

/// The size `data` says it has.
pub fn size(data: []const u8) Error!Size {
    if (data.len < 10) return error.InvalidData;
    const t = std.mem.readInt(u24, data[0..3], .little);
    // A key frame, of a version there is, shown.
    if (t & 1 != 0 or t >> 1 & 7 > 3 or t >> 4 & 1 == 0) return error.InvalidData;
    if (!std.mem.eql(u8, data[3..6], &.{ 0x9d, 0x01, 0x2a })) return error.InvalidData;
    // The two bits above are a size to show it at, which nothing follows.
    const s: Size = .{ .width = std.mem.readInt(u16, data[6..8], .little) & 0x3fff, .height = std.mem.readInt(u16, data[8..10], .little) & 0x3fff };
    try shrink.check(s.width, s.height);
    return s;
}

/// The arithmetic coder read back, many bits at a time.
const Bits = struct {
    data: []const u8,
    at: usize = 0,
    value: u64 = 0,
    /// The range less one.
    range: u32 = 254,
    /// Bits ready beyond the eight being looked at; negative: more are to be loaded.
    have: i32 = -8,

    fn load(b: *Bits) void {
        if (b.at + 4 <= b.data.len) {
            b.value = b.value << 32 | std.mem.readInt(u32, b.data[b.at..][0..4], .big);
            b.at += 4;
            b.have += 32;
            return;
        }
        b.value <<= 8;
        if (b.at < b.data.len) {
            b.value |= b.data[b.at];
            b.at += 1;
        }
        b.have += 8;
    }

    inline fn read(b: *Bits, p: u8) u1 {
        if (b.have < 0) b.load();
        const split = (b.range * p) >> 8;
        const at: u6 = @intCast(b.have);
        var range = b.range;
        var out: u1 = 0;
        if (b.value >> at > split) {
            range -= split;
            b.value -= @as(u64, split + 1) << at;
            out = 1;
        } else range = split + 1;
        const shift: u5 = @intCast(@clz(@as(u8, @intCast(range))));
        b.have -= shift;
        b.range = (range << shift) - 1;
        return out;
    }

    fn number(b: *Bits, n: usize) u32 {
        var v: u32 = 0;
        for (0..n) |_| v = v << 1 | b.read(128);
        return v;
    }

    fn signed(b: *Bits, n: usize) i32 {
        const v: i32 = @intCast(b.number(n));
        return if (b.read(128) == 1) -v else v;
    }

    fn optional(b: *Bits, n: usize) i32 {
        return if (b.read(128) == 1) b.signed(n) else 0;
    }
};

const dc_mode = 0;
const v_mode = 1;
const h_mode = 2;
const tm_mode = 3;
const b_mode = 4;

const bands = [17]u8{ 0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7, 0 };
const zigzag = [16]u8{ 0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15 };

/// Which blocks beside a macroblock had coefficients, and how they were predicted.
const Context = struct { luma: [4]u8 = @splat(0), chroma: [2][2]u8 = @splat(@splat(0)), means: u8 = 0, modes: [4]u8 = @splat(0) };

/// A segment's steps: first coefficient and others, of luma, of its means, of chroma.
const Steps = struct { luma: [2]i32, means: [2]i32, chroma: [2]i32 };

/// How a macroblock's edges are smoothed; a limit of 0: not at all.
const Smoothing = struct { limit: u8 = 0, inside: u8 = 0, uneven: u8 = 0, inner: bool = false };

/// Reads a block's coefficients in its own order; how many were gone through.
fn coefficients(b: *Bits, p: *const [8][3][11]u8, first: usize, context: u8, step: [2]i32, out: *[16]i16) usize {
    var n = first;
    var q: *const [11]u8 = &p[bands[n]][context];
    while (n < 16) {
        if (b.read(q[0]) == 0) return n;
        while (b.read(q[1]) == 0) {
            n += 1;
            if (n == 16) return 16;
            q = &p[bands[n]][0];
        }
        const after = &p[bands[n + 1]];
        var v: i32 = 1;
        if (b.read(q[2]) == 0) q = &after[1] else {
            v = large(b, q);
            q = &after[2];
        }
        if (b.read(128) == 1) v = -v;
        // As wide as the format's own arithmetic.
        out[zigzag[n]] = @truncate(v * step[@intFromBool(n > 0)]);
        n += 1;
    }
    return 16;
}

/// A coefficient of 2 or more.
fn large(b: *Bits, q: *const [11]u8) i32 {
    if (b.read(q[3]) == 0) {
        if (b.read(q[4]) == 0) return 2;
        return 3 + @as(i32, b.read(q[5]));
    }
    if (b.read(q[6]) == 0) {
        if (b.read(q[7]) == 0) return 5 + @as(i32, b.read(159));
        const v = 7 + 2 * @as(i32, b.read(165));
        return v + b.read(145);
    }
    const extra = [4][]const u8{ &.{ 173, 148, 140 }, &.{ 176, 155, 140, 135 }, &.{ 180, 157, 141, 134, 130 }, &.{ 254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129 } };
    const high: usize = b.read(q[8]);
    const kind = 2 * high + b.read(q[9 + high]);
    var v: i32 = 0;
    for (extra[kind]) |p| v = v * 2 + b.read(p);
    return v + 3 + (@as(i32, 8) << @intCast(kind));
}

inline fn clip(v: i32) u8 {
    return @intCast(std.math.clamp(v, 0, 255));
}

// Sound files stay far from 32 bits; a damaged one may give anything.
inline fn mul1(v: i32) i32 {
    return ((v *% 20091) >> 16) + v;
}

inline fn mul2(v: i32) i32 {
    return (v *% 35468) >> 16;
}

fn inverseMeans(c: *const [16]i16) [16]i16 {
    var t: [16]i32 = undefined;
    for (0..4) |i| {
        const a = @as(i32, c[i]) + c[12 + i];
        const b = @as(i32, c[4 + i]) + c[8 + i];
        const d = @as(i32, c[4 + i]) - c[8 + i];
        const e = @as(i32, c[i]) - c[12 + i];
        t[i] = a + b;
        t[4 + i] = d + e;
        t[8 + i] = a - b;
        t[12 + i] = e - d;
    }
    var o: [16]i16 = undefined;
    for (0..4) |i| {
        const r = t[i * 4 ..][0..4];
        const a = r[0] + 3 + r[3];
        const b = r[1] + r[2];
        const d = r[1] - r[2];
        const e = r[0] + 3 - r[3];
        o[i * 4 ..][0..4].* = .{ @truncate((a + b) >> 3), @truncate((d + e) >> 3), @truncate((a - b) >> 3), @truncate((e - d) >> 3) };
    }
    return o;
}

/// A plane, and what stands for the pixels above and left of it.
const Plane = struct {
    px: []u8,
    stride: usize,

    /// The `n` pixels above (`x`, `y`).
    fn above(p: Plane, comptime n: usize, x: usize, y: usize) [n]u8 {
        return if (y == 0) @splat(127) else p.px[(y - 1) * p.stride + x ..][0..n].*;
    }

    fn left(p: Plane, comptime n: usize, x: usize, y: usize) [n]u8 {
        var out: [n]u8 = @splat(129);
        if (x > 0) for (&out, 0..) |*o, i| {
            o.* = p.px[(y + i) * p.stride + x - 1];
        };
        return out;
    }

    fn corner(p: Plane, x: usize, y: usize) u8 {
        return if (y == 0) 127 else if (x == 0) 129 else p.px[(y - 1) * p.stride + x - 1];
    }

    fn whole(p: Plane, comptime n: usize, x: usize, y: usize, mode: u8) void {
        const a = p.above(n, x, y);
        const l = p.left(n, x, y);
        switch (mode) {
            dc_mode => {
                var sum: u32 = 0;
                var count: u32 = 0;
                if (y > 0) {
                    for (a) |v| sum += v;
                    count += n;
                }
                if (x > 0) {
                    for (l) |v| sum += v;
                    count += n;
                }
                const mean: u8 = if (count == 0) 128 else @intCast((sum + count / 2) / count);
                for (0..n) |r| @memset(p.px[(y + r) * p.stride + x ..][0..n], mean);
            },
            v_mode => for (0..n) |r| {
                p.px[(y + r) * p.stride + x ..][0..n].* = a;
            },
            h_mode => for (0..n) |r| @memset(p.px[(y + r) * p.stride + x ..][0..n], l[r]),
            else => slope(n, p.px[y * p.stride + x ..], p.stride, a, l, p.corner(x, y)),
        }
    }

    inline fn slope(comptime n: usize, out: []u8, stride: usize, a: [n]u8, l: [n]u8, c: u8) void {
        const W = @Vector(n, i16);
        const from = @as(W, @as(@Vector(n, u8), a)) - @as(W, @splat(c));
        for (0..n) |r| {
            const v = @min(@max(from + @as(W, @splat(l[r])), @as(W, @splat(0))), @as(W, @splat(255)));
            out[r * stride ..][0..n].* = @as(@Vector(n, u8), @intCast(v));
        }
    }

    /// Adds what the coefficients stand for to a 4 × 4 block.
    fn add(p: Plane, x: usize, y: usize, c: *const [16]i16) void {
        const out = p.px[y * p.stride + x ..];
        const s = p.stride;
        var t: [16]i32 = undefined;
        for (0..4) |i| {
            const a = @as(i32, c[i]) + c[8 + i];
            const b = @as(i32, c[i]) - c[8 + i];
            const d = mul2(c[4 + i]) - mul1(c[12 + i]);
            const e = mul1(c[4 + i]) + mul2(c[12 + i]);
            t[i] = a + e;
            t[4 + i] = b + d;
            t[8 + i] = b - d;
            t[12 + i] = a - e;
        }
        for (0..4) |r| {
            const v = t[r * 4 ..][0..4];
            const a = v[0] + 4 + v[2];
            const b = v[0] + 4 - v[2];
            const d = mul2(v[1]) - mul1(v[3]);
            const e = mul1(v[1]) + mul2(v[3]);
            const o = out[r * s ..][0..4];
            o.* = .{ clip(o[0] + ((a + e) >> 3)), clip(o[1] + ((b + d) >> 3)), clip(o[2] + ((b - d) >> 3)), clip(o[3] + ((a - e) >> 3)) };
        }
    }

    /// Predicts a 4 × 4 block; `a`: the eight pixels above it.
    fn part(p: Plane, x: usize, y: usize, mode: u8, a: *const [8]u8) void {
        const s = p.stride;
        const l = p.left(4, x, y);
        // Up the left side, the corner, along the top.
        const e: [13]u32 = .{ l[3], l[2], l[1], l[0], p.corner(x, y), a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7] };
        const out = p.px[y * s + x ..];
        switch (mode) {
            0 => {
                var sum: u32 = 4;
                for (e[0..4]) |v| sum += v;
                for (e[5..9]) |v| sum += v;
                for (0..4) |r| @memset(out[r * s ..][0..4], @intCast(sum >> 3));
            },
            1 => slope(4, out, s, a[0..4].*, l, @intCast(e[4])),
            2 => {
                const row: [4]u8 = .{ three(&e, 4), three(&e, 5), three(&e, 6), three(&e, 7) };
                for (0..4) |r| out[r * s ..][0..4].* = row;
            },
            3 => {
                for (0..3) |r| @memset(out[r * s ..][0..4], three(&e, 2 - r));
                @memset(out[3 * s ..][0..4], @intCast((e[1] + 3 * e[0] + 2) >> 2));
            },
            4 => {
                var d: [7]u8 = undefined;
                for (d[0..6], 0..) |*v, i| v.* = three(&e, 5 + i);
                d[6] = @intCast((e[11] + 3 * e[12] + 2) >> 2);
                for (0..4) |r| out[r * s ..][0..4].* = d[r..][0..4].*;
            },
            5 => {
                var d: [7]u8 = undefined;
                for (&d, 0..) |*v, i| v.* = three(&e, i);
                for (0..4) |r| out[r * s ..][0..4].* = d[3 - r ..][0..4].*;
            },
            6 => {
                out[0..4].* = .{ two(&e, 4), two(&e, 5), two(&e, 6), two(&e, 7) };
                out[s..][0..4].* = .{ three(&e, 3), three(&e, 4), three(&e, 5), three(&e, 6) };
                out[2 * s ..][0..4].* = .{ three(&e, 2), out[0], out[1], out[2] };
                out[3 * s ..][0..4].* = .{ three(&e, 1), out[s], out[s + 1], out[s + 2] };
            },
            7 => {
                out[0..4].* = .{ two(&e, 5), two(&e, 6), two(&e, 7), two(&e, 8) };
                out[s..][0..4].* = .{ three(&e, 5), three(&e, 6), three(&e, 7), three(&e, 8) };
                // The last two do not follow the others.
                out[2 * s ..][0..4].* = .{ out[1], out[2], out[3], three(&e, 9) };
                out[3 * s ..][0..4].* = .{ out[s + 1], out[s + 2], out[s + 3], three(&e, 10) };
            },
            8 => {
                const d: [10]u8 = .{ two(&e, 0), three(&e, 0), two(&e, 1), three(&e, 1), two(&e, 2), three(&e, 2), two(&e, 3), three(&e, 3), three(&e, 4), three(&e, 5) };
                for (0..4) |r| out[r * s ..][0..4].* = d[6 - 2 * r ..][0..4].*;
            },
            else => {
                const last: u8 = l[3];
                const d: [10]u8 = .{ two(&e, 2), three(&e, 1), two(&e, 1), three(&e, 0), two(&e, 0), @intCast((e[1] + 3 * e[0] + 2) >> 2), last, last, last, last };
                for (0..4) |r| out[r * s ..][0..4].* = d[2 * r ..][0..4].*;
            },
        }
    }
};

/// The mean of `e[i]` and the one after.
inline fn two(e: *const [13]u32, i: usize) u8 {
    return @intCast((e[i] + e[i + 1] + 1) >> 1);
}

/// Of three from `e[i]`, the middle one counted twice.
inline fn three(e: *const [13]u32, i: usize) u8 {
    return @intCast((e[i] + 2 * e[i + 1] + e[i + 2] + 2) >> 2);
}

/// A frame decoded, its colour still at half the size.
pub const Frame = struct {
    width: u32,
    height: u32,
    y: Plane,
    u: Plane,
    v: Plane,
    memory: []u8,

    pub fn deinit(f: *Frame, gpa: Allocator) void {
        gpa.free(f.memory);
        f.* = undefined;
    }

    /// Row `y` in RGB, `out` as wide as the picture: its colour from the nearest four of the
    /// smaller planes, the closer the more.
    pub fn row(f: *const Frame, y: usize, out: []u8) void {
        const w: usize = f.width;
        const luma = f.y.px[y * f.y.stride ..][0..w];
        const last = (f.height - 1) / 2;
        const near = y / 2;
        const far = if (y % 2 == 1) @min(near + 1, last) else near -| 1;
        const s = f.u.stride;
        const n = (w + 1) / 2;
        const u: [2][]const u8 = .{ f.u.px[near * s ..][0..n], f.u.px[far * s ..][0..n] };
        const v: [2][]const u8 = .{ f.v.px[near * s ..][0..n], f.v.px[far * s ..][0..n] };
        out[0..3].* = colour(luma[0], side(u, 0), side(v, 0));
        for (1..n) |i| {
            const cu = between(u, i);
            const cv = between(v, i);
            out[(2 * i - 1) * 3 ..][0..3].* = colour(luma[2 * i - 1], cu[0], cv[0]);
            if (2 * i < w) out[2 * i * 3 ..][0..3].* = colour(luma[2 * i], cu[1], cv[1]);
        }
        if (w % 2 == 0) out[(w - 1) * 3 ..][0..3].* = colour(luma[w - 1], side(u, n - 1), side(v, n - 1));
    }

    inline fn side(c: [2][]const u8, i: usize) u32 {
        return (3 * @as(u32, c[0][i]) + c[1][i] + 2) >> 2;
    }

    /// The two between samples `i - 1` and `i`.
    inline fn between(c: [2][]const u8, i: usize) [2]u32 {
        const a: u32 = c[0][i - 1];
        const b: u32 = c[0][i];
        const d: u32 = c[1][i - 1];
        const e: u32 = c[1][i];
        const sum = a + b + d + e + 8;
        return .{ (((sum + 2 * (b + d)) >> 3) + a) >> 1, (((sum + 2 * (a + e)) >> 3) + b) >> 1 };
    }

    inline fn colour(y: u8, u: u32, v: u32) [3]u8 {
        const l: i32 = @intCast(@as(u32, y) * 19077 >> 8);
        const cu: i32 = @intCast(u);
        const cv: i32 = @intCast(v);
        return .{
            clip((l + (cv * 26149 >> 8) - 14234) >> 6),
            clip((l - (cu * 6419 >> 8) - (cv * 13320 >> 8) + 8708) >> 6),
            clip((l + (cu * 33050 >> 8) - 17685) >> 6),
        };
    }
};

/// The frame in `data`.
pub fn decode(gpa: Allocator, data: []const u8) Error!Frame {
    const s = try size(data);
    const columns: usize = (s.width + 15) / 16;
    const rows: usize = (s.height + 15) / 16;
    const modes_len: usize = std.mem.readInt(u24, data[0..3], .little) >> 5;
    var b: Bits = .{ .data = data[10..][0..@min(modes_len, data.len - 10)] };

    _ = b.number(2);
    const segmented = b.number(1) == 1;
    var own_map = false;
    var absolute = true;
    var segment_index: [4]i32 = @splat(0);
    var segment_level: [4]i32 = @splat(0);
    var split: [3]u8 = @splat(255);
    if (segmented) {
        own_map = b.number(1) == 1;
        if (b.number(1) == 1) {
            absolute = b.number(1) == 1;
            for (&segment_index) |*v| v.* = b.optional(7);
            for (&segment_level) |*v| v.* = b.optional(6);
        }
        if (own_map) for (&split) |*p| if (b.number(1) == 1) {
            p.* = @intCast(b.number(8));
        };
    }
    const simple = b.number(1) == 1;
    const level: i32 = @intCast(b.number(6));
    const sharpness: u8 = @intCast(b.number(3));
    const by_mode = b.number(1) == 1;
    var for_key: i32 = 0;
    var for_blocks: i32 = 0;
    if (by_mode and b.number(1) == 1) for (0..8) |i| {
        const v = b.optional(6);
        if (i == 0) for_key = v;
        if (i == 4) for_blocks = v;
    };
    const parts_count = @as(usize, 1) << @intCast(b.number(2));
    const index: i32 = @intCast(b.number(7));
    var delta: [5]i32 = undefined;
    for (&delta) |*d| d.* = b.optional(4);
    _ = b.number(1);
    var steps: [4]Steps = undefined;
    var smoothing: [4][2]Smoothing = undefined;
    for (&steps, &smoothing, 0..) |*t, *m, i| {
        const q = if (!segmented) index else if (absolute) segment_index[i] else index + segment_index[i];
        t.* = .{
            .luma = .{ tables.dc_step[stepAt(q + delta[0])], tables.ac_step[stepAt(q)] },
            .means = .{ @as(i32, tables.dc_step[stepAt(q + delta[1])]) * 2, @max(8, @divFloor(@as(i32, tables.ac_step[stepAt(q + delta[2])]) * 155, 100)) },
            .chroma = .{ @min(132, tables.dc_step[stepAt(q + delta[3])]), tables.ac_step[stepAt(q + delta[4])] },
        };
        for (m, 0..) |*o, blocks| {
            var l = if (!segmented) level else if (absolute) segment_level[i] else level + segment_level[i];
            if (by_mode) l += for_key + if (blocks == 1) for_blocks else 0;
            o.* = smoothingOf(if (level == 0) 0 else @intCast(std.math.clamp(l, 0, 63)), sharpness);
            o.inner = blocks == 1;
        }
    }
    var probabilities = tables.start;
    for (&probabilities, tables.update) |*pk, uk| for (pk, uk) |*pb, ub| for (pb, ub) |*pc, uc| for (pc, uc) |*p, u| if (b.read(u) == 1) {
        p.* = @intCast(b.number(8));
    };
    const skips = b.number(1) == 1;
    const full: u8 = if (skips) @intCast(b.number(8)) else 0;

    var parts: [8]Bits = undefined;
    const sizes = 10 + modes_len;
    if (sizes + 3 * (parts_count - 1) > data.len) return error.InvalidData;
    var from = sizes + 3 * (parts_count - 1);
    for (parts[0..parts_count], 0..) |*p, i| {
        const left = data.len - from;
        const len = if (i + 1 < parts_count) @min(left, std.mem.readInt(u24, data[sizes + 3 * i ..][0..3], .little)) else left;
        p.* = .{ .data = data[from..][0..len] };
        from += len;
    }

    const luma_len = columns * rows * 256;
    const memory = try gpa.alloc(u8, luma_len / 2 * 3);
    errdefer gpa.free(memory);
    const y_plane: Plane = .{ .px = memory[0..luma_len], .stride = columns * 16 };
    const planes = [2]Plane{ .{ .px = memory[luma_len..][0 .. luma_len / 4], .stride = columns * 8 }, .{ .px = memory[luma_len / 4 * 5 ..], .stride = columns * 8 } };
    const above = try gpa.alloc(Context, columns);
    defer gpa.free(above);
    @memset(above, .{});
    const smooth = try gpa.alloc(Smoothing, columns * rows);
    defer gpa.free(smooth);

    for (0..rows) |r| {
        var left: Context = .{};
        const t = &parts[r % parts_count];
        for (0..columns) |column| {
            const up = &above[column];
            var segment: usize = 0;
            if (own_map) segment = if (b.read(split[0]) == 0) b.read(split[1]) else 2 + @as(usize, b.read(split[2]));
            const empty = skips and b.read(full) == 1;
            const luma = lumaMode(&b);
            var modes: [16]u8 = undefined;
            if (luma == b_mode) {
                for (&modes, 0..) |*m, i| {
                    const a = if (i < 4) up.modes[i] else modes[i - 4];
                    const l = if (i % 4 == 0) left.modes[i / 4] else modes[i - 1];
                    m.* = blockMode(&b, &tables.block_modes[a][l]);
                }
            } else modes = @splat(switch (luma) {
                dc_mode => 0,
                v_mode => 2,
                h_mode => 3,
                else => 1,
            });
            for (0..4) |i| {
                up.modes[i] = modes[12 + i];
                left.modes[i] = modes[i * 4 + 3];
            }
            const chroma: u8 = if (b.read(142) == 0) dc_mode else if (b.read(114) == 0) v_mode else if (b.read(183) == 0) h_mode else tm_mode;

            const q = &steps[segment];
            var c: [24][16]i16 = @splat(@splat(0));
            // The blocks with something to add.
            var some: u32 = 0;
            if (empty) {
                for ([_]*Context{ up, &left }) |x| {
                    x.luma = @splat(0);
                    x.chroma = @splat(@splat(0));
                    if (luma != b_mode) x.means = 0;
                }
            } else {
                const first: usize = @intFromBool(luma != b_mode);
                if (luma != b_mode) {
                    var m: [16]i16 = @splat(0);
                    const any: u8 = @intFromBool(coefficients(t, &probabilities[1], 0, up.means + left.means, q.means, &m) > 0);
                    up.means = any;
                    left.means = any;
                    for (inverseMeans(&m), 0..) |v, i| c[i][0] = v;
                }
                const p = &probabilities[if (luma == b_mode) 3 else 0];
                for (0..16) |i| {
                    const n = coefficients(t, p, first, up.luma[i % 4] + left.luma[i / 4], q.luma, &c[i]);
                    const any: u8 = @intFromBool(n > first);
                    up.luma[i % 4] = any;
                    left.luma[i / 4] = any;
                    if (n > 1 or c[i][0] != 0) some |= @as(u32, 1) << @intCast(i);
                }
                for (&up.chroma, &left.chroma, 0..) |*a, *l, k| for (0..4) |i| {
                    const o = &c[16 + k * 4 + i];
                    const n = coefficients(t, &probabilities[2], 0, a[i % 2] + l[i / 2], q.chroma, o);
                    const any: u8 = @intFromBool(n > 0);
                    a[i % 2] = any;
                    l[i / 2] = any;
                    if (n > 1 or o[0] != 0) some |= @as(u32, 1) << @intCast(16 + k * 4 + i);
                };
            }
            const m = &smooth[r * columns + column];
            m.* = smoothing[segment][@intFromBool(luma == b_mode)];
            m.inner = m.inner or some != 0;

            const x0 = column * 16;
            const y0 = r * 16;
            if (luma == b_mode) {
                // Right of the macroblock: the row above it, for every row of its blocks.
                const beyond: [4]u8 = if (r == 0) @splat(127) else if (column + 1 == columns) @splat(y_plane.px[(y0 - 1) * y_plane.stride + x0 + 15]) else y_plane.above(4, x0 + 16, y0);
                for (0..16) |i| {
                    const x = x0 + i % 4 * 4;
                    const y = y0 + i / 4 * 4;
                    const a: [8]u8 = if (i % 4 == 3) y_plane.above(4, x, y) ++ beyond else y_plane.above(8, x, y);
                    y_plane.part(x, y, modes[i], &a);
                    if (some >> @intCast(i) & 1 == 1) y_plane.add(x, y, &c[i]);
                }
            } else {
                y_plane.whole(16, x0, y0, luma);
                for (0..16) |i| if (some >> @intCast(i) & 1 == 1) y_plane.add(x0 + i % 4 * 4, y0 + i / 4 * 4, &c[i]);
            }
            for (planes, 0..) |p, k| {
                p.whole(8, x0 / 2, y0 / 2, chroma);
                for (0..4) |i| if (some >> @intCast(16 + k * 4 + i) & 1 == 1) p.add(x0 / 2 + i % 2 * 4, y0 / 2 + i / 2 * 4, &c[16 + k * 4 + i]);
            }
        }
    }

    // After all of it: pixels are predicted from those not smoothed yet.
    if (level > 0) for (0..rows) |r| for (0..columns) |column| {
        const m = smooth[r * columns + column];
        if (m.limit == 0) continue;
        if (simple) {
            smoothSides(0, 16, 16, y_plane, column, r, m);
        } else {
            smoothSides(1, 16, 16, y_plane, column, r, m);
            for (planes) |p| smoothSides(1, 8, 8, p, column, r, m);
        }
    };
    return .{ .width = s.width, .height = s.height, .y = y_plane, .u = planes[0], .v = planes[1], .memory = memory };
}

fn stepAt(q: i32) usize {
    return @intCast(std.math.clamp(q, 0, 127));
}

fn lumaMode(b: *Bits) u8 {
    if (b.read(145) == 0) return b_mode;
    if (b.read(156) == 0) return if (b.read(163) == 0) dc_mode else v_mode;
    return if (b.read(128) == 0) h_mode else tm_mode;
}

const block_tree = [_]i8{ 0, 2, -1, 4, -2, 6, 8, 12, -3, 10, -5, -6, -4, 14, -7, 16, -8, -9 };

fn blockMode(b: *Bits, p: *const [9]u8) u8 {
    var i: usize = 0;
    while (true) {
        const n = block_tree[i + b.read(p[i / 2])];
        if (n <= 0) return @intCast(-n);
        i = @intCast(n);
    }
}

fn smoothingOf(level: u8, sharpness: u8) Smoothing {
    if (level == 0) return .{};
    var inside = level;
    if (sharpness > 0) inside = @min(inside >> if (sharpness > 4) 2 else 1, 9 - sharpness);
    inside = @max(1, inside);
    return .{ .limit = 2 * level + inside, .inside = inside, .uneven = if (level >= 40) 2 else if (level >= 15) 1 else 0 };
}

/// Smooths the edges of a macroblock in a plane, `n` pixels a side: those it shares with the
/// ones before and, where there is something in it, those between its blocks.
fn smoothSides(comptime kind: u1, comptime n: usize, comptime run: usize, p: Plane, column: usize, r: usize, m: Smoothing) void {
    const from = r * n * p.stride + column * n;
    if (column > 0) edge(kind, true, run, p.px, from, 1, p.stride, m.limit + 4, m);
    if (m.inner) {
        var i: usize = 4;
        while (i < n) : (i += 4) edge(kind, false, run, p.px, from + i, 1, p.stride, m.limit, m);
    }
    if (r > 0) edge(kind, true, run, p.px, from, p.stride, 1, m.limit + 4, m);
    if (m.inner) {
        var i: usize = 4;
        while (i < n) : (i += 4) edge(kind, false, run, p.px, from + i * p.stride, p.stride, 1, m.limit, m);
    }
}

/// `run` places along an edge, `along` apart, at once; `over`: from one side of it to the other.
fn edge(comptime kind: u1, comptime outer: bool, comptime run: usize, px: []u8, from: usize, over: usize, along: usize, limit: u8, m: Smoothing) void {
    const W = @Vector(run, i16);
    const B = @Vector(run, bool);
    const reach = if (kind == 0) 2 else 4;
    var s: [2 * reach]W = undefined;
    const base = from - reach * over;
    if (along == 1) {
        for (&s, 0..) |*v, i| v.* = @as(@Vector(run, u8), px[base + i * over ..][0..run].*);
    } else {
        var t: [2 * reach][run]i16 = undefined;
        for (0..run) |k| {
            const line = px[base + k * along ..][0 .. 2 * reach];
            for (&t, line) |*v, x| v[k] = x;
        }
        for (&s, t) |*v, x| v.* = x;
    }
    const p1 = s[reach - 2];
    const p0 = s[reach - 1];
    const q0 = s[reach];
    const q1 = s[reach + 1];
    var on: B = @as(W, @splat(4)) * apart(p0, q0) + apart(p1, q1) <= @as(W, @splat(2 * @as(i16, limit) + 1));
    if (kind == 1) {
        const inside: W = @splat(m.inside);
        inline for (.{ .{ 0, 1 }, .{ 1, 2 }, .{ 2, 3 }, .{ 4, 5 }, .{ 5, 6 }, .{ 6, 7 } }) |d| on = both(run, on, apart(s[d[0]], s[d[1]]) <= inside);
    }
    if (!@reduce(.Or, on)) return;
    // Where the two sides differ much within themselves only the nearest pixels are touched.
    const most: W = @splat(m.uneven);
    const uneven: B = if (kind == 0) @splat(true) else @select(bool, apart(p1, p0) > most, @as(B, @splat(true)), apart(q1, q0) > most);
    const three_: W = @splat(3);
    const step = three_ * (q0 - p0);
    var o = s;
    // The nearest two.
    const a = step + limitTo(p1 - q1, 127);
    const a1 = limitTo((a + @as(W, @splat(4))) >> @splat(3), 15);
    const a2 = limitTo((a + three_) >> @splat(3), 15);
    if (kind == 0) {
        o[reach - 1] = pixel(p0 + a2);
        o[reach] = pixel(q0 - a1);
    } else if (outer) {
        const w = limitTo(a, 127);
        const half: W = @splat(63);
        const b1 = (@as(W, @splat(27)) * w + half) >> @splat(7);
        const b2 = (@as(W, @splat(18)) * w + half) >> @splat(7);
        const b3 = (@as(W, @splat(9)) * w + half) >> @splat(7);
        o[1] = @select(i16, uneven, s[1], pixel(s[1] + b3));
        o[2] = @select(i16, uneven, p1, pixel(p1 + b2));
        o[3] = pixel(p0 + @select(i16, uneven, a2, b1));
        o[4] = pixel(q0 - @select(i16, uneven, a1, b1));
        o[5] = @select(i16, uneven, q1, pixel(q1 - b2));
        o[6] = @select(i16, uneven, s[6], pixel(s[6] - b3));
    } else {
        const c1 = limitTo((step + @as(W, @splat(4))) >> @splat(3), 15);
        const c2 = limitTo((step + three_) >> @splat(3), 15);
        const c3 = (c1 + @as(W, @splat(1))) >> @splat(1);
        o[2] = @select(i16, uneven, p1, pixel(p1 + c3));
        o[3] = pixel(p0 + @select(i16, uneven, a2, c2));
        o[4] = pixel(q0 - @select(i16, uneven, a1, c1));
        o[5] = @select(i16, uneven, q1, pixel(q1 - c3));
    }
    for (&o, s) |*v, x| v.* = @select(i16, on, v.*, x);
    if (along == 1) {
        for (o, 0..) |v, i| px[base + i * over ..][0..run].* = @as(@Vector(run, u8), @intCast(v));
    } else {
        var t: [2 * reach][run]i16 = undefined;
        for (&t, o) |*v, x| v.* = x;
        for (0..run) |k| {
            const line = px[base + k * along ..][0 .. 2 * reach];
            for (t, line) |v, *x| x.* = @intCast(v[k]);
        }
    }
}

inline fn both(comptime n: usize, a: @Vector(n, bool), b: @Vector(n, bool)) @Vector(n, bool) {
    return @select(bool, a, b, @as(@Vector(n, bool), @splat(false)));
}

inline fn apart(a: anytype, b: @TypeOf(a)) @TypeOf(a) {
    return @max(a, b) - @min(a, b);
}

/// Within -`most` - 1 and `most`.
inline fn limitTo(v: anytype, comptime most: i16) @TypeOf(v) {
    const W = @TypeOf(v);
    return @min(@max(v, @as(W, @splat(-most - 1))), @as(W, @splat(most)));
}

inline fn pixel(v: anytype) @TypeOf(v) {
    const W = @TypeOf(v);
    return @min(@max(v, @as(W, @splat(0))), @as(W, @splat(255)));
}

test "coefficients no writer makes are added without a panic" {
    var px: [16]u8 = @splat(128);
    const p: Plane = .{ .px = &px, .stride = 4 };
    var c: [16]i16 = undefined;
    for ([_][2]i16{ .{ 32767, 32767 }, .{ -32768, -32768 }, .{ 32767, -32768 }, .{ -32768, 32767 } }) |v| {
        for (0..4) |every| {
            for (&c, 0..) |*o, i| o.* = v[(i >> @intCast(every)) % 2];
            p.add(0, 0, &c);
        }
    }
    // The one that went over: the second column alone.
    c = @splat(0);
    for ([_]usize{ 1, 5, 9, 13 }) |i| c[i] = 32660;
    p.add(0, 0, &c);
}
