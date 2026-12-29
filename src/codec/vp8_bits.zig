//! VP8's binary coder and what is written with it: the tokens of a block's levels, the
//! prediction modes, and the probabilities that make them short. The same walk over a block
//! counts, bounds or writes, by the sink it is given.

const std = @import("std");
const tables = @import("vp8_tables.zig");
const Mode = @import("vp8_block.zig").Mode;

/// What a block holds, which decides its probabilities.
pub const Kind = enum(u2) {
    /// Luma without its means, written apart.
    after_means,
    /// The transform of a macroblock's 16 means.
    means,
    chroma,
    /// Luma, means included.
    whole,

    /// Its first coefficient written.
    pub fn first(k: Kind) usize {
        return if (k == .after_means) 1 else 0;
    }
};

/// The band of each coefficient, in the order they are written.
pub const band = [16]u8{ 0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7 };

/// The largest level a token can say.
pub const max_level = 2047;

// Tokens: 0 to 4 are their own level, then six classes of larger ones, each with the first
// level it holds and the probabilities of the bits that tell which.
const tokens = 11;
const class_from = [6]u16{ 5, 7, 11, 19, 35, 67 };
const class_bits = [6][]const u8{
    &.{159},
    &.{ 165, 145 },
    &.{ 173, 148, 140 },
    &.{ 176, 155, 140, 135 },
    &.{ 180, 157, 141, 134, 130 },
    &.{ 254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129 },
};

/// The token of each level.
pub const token_of: [max_level + 1]u8 = blk: {
    @setEvalBranchQuota(100_000);
    var out: [max_level + 1]u8 = undefined;
    for (&out, 0..) |*t, level| {
        if (level < 5) {
            t.* = level;
        } else {
            var c = 5;
            while (level < class_from[c]) c -= 1;
            t.* = 5 + c;
        }
    }
    break :blk out;
};

/// Bits of a choice with probability `p` / 256.
fn bitsOf(p: f64) f64 {
    return -@log2(p / 256);
}

/// The bits of each choice, by the probability (of 256) that it is false.
const choice_bits: [256][2]f32 = blk: {
    @setEvalBranchQuota(100_000);
    var out: [256][2]f32 = undefined;
    out[0] = .{ 8, 8 };
    for (out[1..], 1..) |*o, p| o.* = .{ @floatCast(bitsOf(p)), @floatCast(bitsOf(256 - p)) };
    break :blk out;
};

/// The bits of a level that do not depend on the picture: its sign, and which of its class it is.
pub const fixed_bits: [max_level + 1]f32 = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: [max_level + 1]f32 = undefined;
    out[0] = 0;
    for (out[1..], 1..) |*o, level| {
        o.* = 1;
        if (level >= 5) {
            const c = token_of[level] - 5;
            const rest = level - class_from[c];
            const n = class_bits[c].len;
            for (class_bits[c], 0..) |p, i| o.* += choice_bits[p][rest >> (n - 1 - i) & 1];
        }
    }
    break :blk out;
};

/// The nodes of the token tree passed for each token after it is known that the block goes on:
/// the node, and the way taken.
const paths = [tokens][]const [2]u8{
    &.{.{ 1, 0 }},
    &.{ .{ 1, 1 }, .{ 2, 0 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 0 }, .{ 4, 0 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 0 }, .{ 4, 1 }, .{ 5, 0 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 0 }, .{ 4, 1 }, .{ 5, 1 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 0 }, .{ 7, 0 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 0 }, .{ 7, 1 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 1 }, .{ 8, 0 }, .{ 9, 0 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 1 }, .{ 8, 0 }, .{ 9, 1 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 1 }, .{ 8, 1 }, .{ 10, 0 } },
    &.{ .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 1 }, .{ 8, 1 }, .{ 10, 1 } },
};

/// Bits of every token under a set of probabilities.
pub const Costs = struct {
    /// By kind of block, band and context.
    of: [4][8][3]Entry,

    pub const Entry = struct {
        /// That the block ends here, and that it does not.
        end: f32,
        more: f32,
        token: [tokens]f32,
    };

    pub fn set(c: *Costs, p: *const tables.Probabilities) void {
        for (&c.of, p) |*kind, kind_p| for (kind, kind_p) |*b, band_p| for (b, band_p) |*e, nodes| {
            e.end = choice_bits[nodes[0]][0];
            e.more = choice_bits[nodes[0]][1];
            for (&e.token, paths) |*t, path| {
                t.* = 0;
                for (path) |step| t.* += choice_bits[nodes[step[0]]][step[1]];
            }
        };
    }
};

/// The probability (of 256, 1 to 255) of false, from how often each came.
pub fn probability(falses: u64, trues: u64) u8 {
    const n = falses + trues;
    if (n == 0) return 128;
    return @intCast(std.math.clamp((falses * 256 + n / 2) / n, 1, 255));
}

/// The walk over a block's levels, for any sink with `node` and `bit`: whether it held any.
inline fn walk(sink: anytype, kind: Kind, context: u2, levels: *const [16]i16) bool {
    const v: @Vector(16, i16) = levels.*;
    const some: u16 = @bitCast(v != @as(@Vector(16, i16), @splat(0)));
    var n = kind.first();
    var c: u2 = context;
    if (some == 0) {
        sink.node(kind, band[n], c, 0, false);
        return false;
    }
    const last: usize = 15 - @clz(some);
    var after_zero = false;
    while (true) : (n += 1) {
        const b = band[n];
        if (!after_zero) sink.node(kind, b, c, 0, true);
        const level: u16 = @abs(levels[n]);
        if (level == 0) {
            sink.node(kind, b, c, 1, false);
            c = 0;
            after_zero = true;
            continue;
        }
        sink.node(kind, b, c, 1, true);
        sink.node(kind, b, c, 2, level > 1);
        if (level > 1) {
            sink.node(kind, b, c, 3, level > 4);
            if (level <= 4) {
                sink.node(kind, b, c, 4, level > 2);
                if (level > 2) sink.node(kind, b, c, 5, level > 3);
            } else {
                const class = token_of[level] - 5;
                sink.node(kind, b, c, 6, class > 1);
                if (class <= 1) {
                    sink.node(kind, b, c, 7, class == 1);
                } else {
                    sink.node(kind, b, c, 8, class > 3);
                    sink.node(kind, b, c, if (class > 3) 10 else 9, class % 2 == 1);
                }
                const rest = level - class_from[class];
                var i = class_bits[class].len;
                for (class_bits[class]) |p| {
                    i -= 1;
                    sink.bit(p, rest >> @intCast(i) & 1 == 1);
                }
            }
        }
        sink.bit(128, levels[n] < 0);
        c = if (level == 1) 1 else 2;
        after_zero = false;
        if (n == last) {
            if (n < 15) sink.node(kind, band[n + 1], c, 0, false);
            return true;
        }
    }
}

/// How often each node of the token trees went each way.
pub const Counts = struct {
    of: [4][8][3][11][2]u32 = @splat(@splat(@splat(@splat(@splat(0))))),
    /// The most the bits outside the trees can take.
    others: f64 = 0,

    pub fn add(c: *Counts, o: *const Counts) void {
        const n = 4 * 8 * 3 * 11 * 2;
        const a: *[n]u32 = @ptrCast(&c.of);
        const b: *const [n]u32 = @ptrCast(&o.of);
        for (a, b) |*x, y| x.* += y;
        c.others += o.others;
    }

    inline fn node(c: *Counts, kind: Kind, b: u8, context: u2, n: u8, way: bool) void {
        c.of[@backingInt(kind)][b][context][n][@intFromBool(way)] += 1;
    }

    inline fn bit(c: *Counts, p: u8, way: bool) void {
        c.others += most_bits[p][@intFromBool(way)];
    }

    pub fn block(c: *Counts, kind: Kind, context: u2, levels: *const [16]i16) bool {
        return walk(c, kind, context, levels);
    }

    /// The probabilities changed where these counts save more bits than saying so takes.
    pub fn fit(c: *const Counts, p: *tables.Probabilities) void {
        for (p, &c.of, tables.update) |*pk, *ck, uk| for (pk, ck, uk) |*pb, *cb, ub| for (pb, cb, ub) |*pc, *cc, uc| for (pc, cc, uc) |*now, *n, u| {
            const new = probability(n[0], n[1]);
            const falses: f64 = @floatFromInt(n[0]);
            const trues: f64 = @floatFromInt(n[1]);
            const kept = falses * choice_bits[now.*][0] + trues * choice_bits[now.*][1] + choice_bits[u][0];
            const changed = falses * choice_bits[new][0] + trues * choice_bits[new][1] + choice_bits[u][1] + 8;
            if (changed < kept) now.* = new;
        };
    }

    /// Bytes enough to write what was counted.
    pub fn bound(c: *const Counts, p: *const tables.Probabilities) usize {
        var sum: Bound = .{ .bits = c.others };
        for (p, &c.of) |*pk, *ck| for (pk, ck) |*pb, *cb| for (pb, cb) |*pc, *cc| for (pc, cc) |now, *n| {
            sum.bits += @as(f64, @floatFromInt(n[0])) * most_bits[now][0] + @as(f64, @floatFromInt(n[1])) * most_bits[now][1];
        };
        return sum.bytes();
    }
};

/// The share of a range (128 to 255) given to false.
inline fn split(range: u32, p: u8) u32 {
    return 1 + (((range - 1) * p) >> 8);
}

/// The most bits a choice can take, whatever the range it meets.
const most_bits: [256][2]f64 = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: [256][2]f64 = @splat(@splat(0));
    for (out[1..], 1..) |*o, p| {
        // The least share of the range each way.
        var least: [2]f64 = .{ 1, 1 };
        for (128..256) |range| {
            const s = split(range, p);
            least[0] = @min(least[0], @as(f64, s) / range);
            least[1] = @min(least[1], @as(f64, range - s) / range);
        }
        // A hair more, for the sums' rounding.
        o.* = .{ -@log2(least[0]) + 1e-6, -@log2(least[1]) + 1e-6 };
    }
    break :blk out;
};

/// Counts the most bits what is written can take.
pub const Bound = struct {
    bits: f64 = 0,

    pub fn bit(b: *Bound, p: u8, way: bool) void {
        b.bits += most_bits[p][@intFromBool(way)];
    }

    pub fn flag(b: *Bound, v: bool) void {
        b.bit(128, v);
    }

    pub fn number(b: *Bound, comptime n: u8, v: u32) void {
        inline for (0..n) |i| b.bit(128, v >> (n - 1 - i) & 1 == 1);
    }

    pub fn bytes(b: Bound) usize {
        return @as(usize, @intFromFloat(b.bits / 8)) + 16;
    }
};

/// The binary coder: each choice narrows an interval in proportion to its probability.
pub const Writer = struct {
    out: []u8,
    at: usize = 0,
    /// The interval's lower end: `held` bits waiting, then the 8 the range is measured in.
    low: u64 = 0,
    held: u6 = 0,
    range: u32 = 255,
    probabilities: ?*const tables.Probabilities = null,

    pub inline fn bit(w: *Writer, p: u8, way: bool) void {
        const s = split(w.range, p);
        if (way) {
            w.low += s;
            w.range -= s;
        } else w.range = s;
        const shift: u5 = @intCast(@clz(@as(u8, @intCast(w.range))));
        w.range <<= shift;
        w.low <<= shift;
        w.held += shift;
        if (w.held >= 32) w.put();
    }

    /// 4 bytes out, a carry handed back to those before.
    fn put(w: *Writer) void {
        const rest: u6 = w.held - 24;
        const top = w.low >> rest;
        if (top >> 32 != 0) w.carry();
        std.mem.writeInt(u32, w.out[w.at..][0..4], @truncate(top), .big);
        w.at += 4;
        w.low &= (@as(u64, 1) << rest) - 1;
        w.held -= 32;
    }

    fn carry(w: *Writer) void {
        var i = w.at;
        while (true) {
            i -= 1;
            w.out[i] +%= 1;
            if (w.out[i] != 0) return;
        }
    }

    pub fn flag(w: *Writer, v: bool) void {
        w.bit(128, v);
    }

    pub fn number(w: *Writer, comptime n: u8, v: u32) void {
        inline for (0..n) |i| w.bit(128, v >> (n - 1 - i) & 1 == 1);
    }

    inline fn node(w: *Writer, kind: Kind, b: u8, context: u2, n: u8, way: bool) void {
        w.bit(w.probabilities.?[@backingInt(kind)][b][context][n], way);
    }

    pub fn block(w: *Writer, kind: Kind, context: u2, levels: *const [16]i16) bool {
        return walk(w, kind, context, levels);
    }

    /// The bytes written, once the last are out.
    pub fn finish(w: *Writer) usize {
        var n: usize = @as(usize, w.held) + 8;
        if (w.low >> @intCast(n) != 0) {
            w.carry();
            w.low &= (@as(u64, 1) << @intCast(n)) - 1;
        }
        while (n > 0) {
            const take = @min(n, 8);
            n -= take;
            w.out[w.at] = @truncate(w.low >> @intCast(n) << @intCast(8 - take));
            w.at += 1;
        }
        return w.at;
    }
};

// --- The modes.

const Luma = @import("vp8.zig").Luma;

/// The ways taken at each node for a macroblock's luma, chroma, and a block's mode.
const luma_paths = [5][]const [2]u8{
    &.{ .{ 0, 1 }, .{ 1, 0 }, .{ 2, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 0 }, .{ 2, 1 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 3, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 3, 1 } },
    &.{.{ 0, 0 }},
};
const luma_nodes = [4]u8{ 145, 156, 163, 128 };
const chroma_paths = [4][]const [2]u8{
    &.{.{ 0, 0 }},
    &.{ .{ 0, 1 }, .{ 1, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 } },
};
const chroma_nodes = [3]u8{ 142, 114, 183 };
const block_paths = [10][]const [2]u8{
    &.{.{ 0, 0 }},
    &.{ .{ 0, 1 }, .{ 1, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 0 }, .{ 4, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 0 }, .{ 4, 1 }, .{ 5, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 0 }, .{ 4, 1 }, .{ 5, 1 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 1 }, .{ 7, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 1 }, .{ 7, 1 }, .{ 8, 0 } },
    &.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 }, .{ 6, 1 }, .{ 7, 1 }, .{ 8, 1 } },
};

fn pathBits(path: []const [2]u8, nodes: []const u8) f32 {
    var sum: f32 = 0;
    for (path) |step| sum += choice_bits[nodes[step[0]]][step[1]];
    return sum;
}

fn putPath(w: anytype, path: []const [2]u8, nodes: []const u8) void {
    for (path) |step| w.bit(nodes[step[0]], step[1] == 1);
}

pub fn lumaBits(l: Luma) f32 {
    return pathBits(luma_paths[@backingInt(l)], &luma_nodes);
}

pub fn chromaBits(l: Luma) f32 {
    return pathBits(chroma_paths[@backingInt(l)], &chroma_nodes);
}

const all_block_bits: [10][10][10]f32 = blk: {
    @setEvalBranchQuota(100_000);
    var out: [10][10][10]f32 = undefined;
    for (&out, tables.block_modes) |*a, ta| for (a, ta) |*l, nodes| for (l, block_paths) |*o, path| {
        o.* = pathBits(path, &nodes);
    };
    break :blk out;
};

/// The bits of each mode of a block between two others.
pub fn blockBits(above: Mode, left: Mode) *const [10]f32 {
    return &all_block_bits[@backingInt(above)][@backingInt(left)];
}

pub fn putLuma(w: anytype, l: Luma) void {
    putPath(w, luma_paths[@backingInt(l)], &luma_nodes);
}

pub fn putChroma(w: anytype, l: Luma) void {
    putPath(w, chroma_paths[@backingInt(l)], &chroma_nodes);
}

pub fn putBlockMode(w: anytype, above: Mode, left: Mode, mode: Mode) void {
    putPath(w, block_paths[@backingInt(mode)], &tables.block_modes[@backingInt(above)][@backingInt(left)]);
}
