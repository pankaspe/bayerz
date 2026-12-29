//! VP8's 4 × 4 blocks: their predictions, the transform both ways, and the choice of levels that
//! weighs the error left against the bits spent.

const std = @import("std");
const bits = @import("vp8_bits.zig");

/// How a 4 × 4 block is predicted from the pixels around it, in the format's order.
pub const Mode = enum(u8) {
    dc,
    true_motion,
    vertical,
    horizontal,
    left_down,
    right_down,
    vertical_right,
    vertical_left,
    horizontal_down,
    horizontal_up,
};

/// Coefficients row by row (the vertical frequency first), about twice an orthonormal
/// transform's.
pub const Coefficients = [16]f32;

/// Where each coefficient written is in its block.
pub const zigzag = [16]i32{ 0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15 };

/// A quantizer's steps, in the order the coefficients are written.
pub const Steps = struct {
    step: [16]f32,
    inverse: [16]f32,
    whole: [16]i32,

    pub fn of(dc: u32, ac: u32) Steps {
        var s: Steps = undefined;
        for (&s.step, &s.inverse, &s.whole, 0..) |*f, *i, *w, n| {
            const v = if (n == 0) dc else ac;
            f.* = @floatFromInt(v);
            i.* = 1 / f.*;
            w.* = @intCast(v);
        }
        return s;
    }
};

/// The 4 × 4 block `i` (in reading order) of a square of `side` pixels.
pub fn at(comptime side: usize, square: *const [side * side]u8, i: usize) @Vector(16, u8) {
    const n = side / 4;
    const from = i / n * 4 * side + i % n * 4;
    var out: [16]u8 = undefined;
    inline for (0..4) |k| out[k * 4 ..][0..4].* = square[from + k * side ..][0..4].*;
    return out;
}

/// What a prediction leaves of block `i`.
pub fn difference(comptime side: usize, source: *const [side * side]u8, predicted: *const [side * side]u8, i: usize) @Vector(16, i16) {
    return @as(@Vector(16, i16), at(side, source, i)) - @as(@Vector(16, i16), at(side, predicted, i));
}

const F = @Vector(4, f32);
const I = @Vector(4, i32);

fn transposed(comptime T: type, r: [4]@Vector(4, T)) [4]@Vector(4, T) {
    const low01 = @shuffle(T, r[0], r[1], [4]i32{ 0, -1, 1, -2 });
    const high01 = @shuffle(T, r[0], r[1], [4]i32{ 2, -3, 3, -4 });
    const low23 = @shuffle(T, r[2], r[3], [4]i32{ 0, -1, 1, -2 });
    const high23 = @shuffle(T, r[2], r[3], [4]i32{ 2, -3, 3, -4 });
    return .{
        @shuffle(T, low01, low23, [4]i32{ 0, 1, -1, -2 }),
        @shuffle(T, low01, low23, [4]i32{ 2, 3, -3, -4 }),
        @shuffle(T, high01, high23, [4]i32{ 0, 1, -1, -2 }),
        @shuffle(T, high01, high23, [4]i32{ 2, 3, -3, -4 }),
    };
}

const cosine = 1.3065629648763766;
const sine = 0.5411961001461970;

inline fn forward4(r: [4]F) [4]F {
    const s0 = r[0] + r[3];
    const s1 = r[1] + r[2];
    const d0 = r[0] - r[3];
    const d1 = r[1] - r[2];
    const c: F = @splat(cosine);
    const s: F = @splat(sine);
    return .{ s0 + s1, c * d0 + s * d1, s0 - s1, s * d0 - c * d1 };
}

/// The transform the reader's undoes.
pub fn forward(pixels: @Vector(16, i16)) Coefficients {
    const p: @Vector(16, f32) = @floatFromInt(@as(@Vector(16, i32), pixels));
    const all: [16]f32 = p;
    var r: [4]F = undefined;
    inline for (0..4) |i| r[i] = all[i * 4 ..][0..4].*;
    r = transposed(f32, forward4(r));
    r = transposed(f32, forward4(r));
    var out: Coefficients = undefined;
    inline for (0..4) |i| out[i * 4 ..][0..4].* = r[i] * @as(F, @splat(0.5));
    return out;
}

/// The transform of the 16 blocks' first coefficients.
pub fn forwardMeans(means: [16]f32) Coefficients {
    var r: [4]F = undefined;
    for (0..4) |i| r[i] = means[i * 4 ..][0..4].*;
    for (0..2) |_| {
        const a = r[0] + r[3];
        const b = r[1] + r[2];
        const c = r[1] - r[2];
        const d = r[0] - r[3];
        r = transposed(f32, .{ a + b, c + d, a - b, d - c });
    }
    var out: Coefficients = undefined;
    for (0..4) |i| out[i * 4 ..][0..4].* = r[i] * @as(F, @splat(0.5));
    return out;
}

pub fn inverseMeans(values: *const [16]i32) [16]i32 {
    var r: [4]I = undefined;
    for (0..4) |i| r[i] = values[i * 4 ..][0..4].*;
    for (0..2) |_| {
        const a = r[0] + r[3];
        const b = r[1] + r[2];
        const c = r[1] - r[2];
        const d = r[0] - r[3];
        r = transposed(i32, .{ a + b, c + d, a - b, d - c });
    }
    var out: [16]i32 = undefined;
    for (0..4) |i| out[i * 4 ..][0..4].* = (r[i] + @as(I, @splat(3))) >> @splat(3);
    return out;
}

/// One way of the reader's transform, its rounding included.
inline fn inverse4(r: [4]I) [4]I {
    const big: I = @splat(20091);
    const small: I = @splat(35468);
    const a = r[0] + r[2];
    const b = r[0] - r[2];
    const c = ((r[1] * small) >> @splat(16)) - (r[3] + ((r[3] * big) >> @splat(16)));
    const d = (r[1] + ((r[1] * big) >> @splat(16))) + ((r[3] * small) >> @splat(16));
    return .{ a + d, b + c, b - c, a - d };
}

/// The pixels a reader makes of a prediction and the coefficients read.
pub fn inverse(predicted: *const [16]u8, values: *const [16]i32) [16]u8 {
    var r: [4]I = undefined;
    inline for (0..4) |i| r[i] = values[i * 4 ..][0..4].*;
    r = transposed(i32, inverse4(r));
    r = transposed(i32, inverse4(r));
    var out: [16]u8 = undefined;
    inline for (0..4) |i| {
        const p: I = @as(@Vector(4, u8), predicted[i * 4 ..][0..4].*);
        const v = p + ((r[i] + @as(I, @splat(4))) >> @splat(3));
        out[i * 4 ..][0..4].* = @as(@Vector(4, u8), @intCast(@max(@as(I, @splat(0)), @min(@as(I, @splat(255)), v))));
    }
    return out;
}

/// Block `i` of `out` rebuilt.
pub fn rebuild(comptime side: usize, predicted: *const [side * side]u8, values: *const [16]i32, i: usize, out: *[side * side]u8) void {
    const new = inverse(&@as([16]u8, at(side, predicted, i)), values);
    const n = side / 4;
    const from = i / n * 4 * side + i % n * 4;
    inline for (0..4) |k| out[from + k * side ..][0..4].* = new[k * 4 ..][0..4].*;
}

pub const Prediction = [16]u8;

pub fn predictAll(e: *const [13]u8, out: *[10]Prediction) void {
    for (std.enums.values(Mode), out) |m, *o| o.* = predict(m, e);
}

/// The sum of what a prediction leaves in each pixel, whatever its sign.
pub fn distance(pixels: @Vector(16, u8), p: @Vector(16, u8)) f32 {
    const d = @as(@Vector(16, i16), pixels) - @as(@Vector(16, i16), p);
    return @floatFromInt(@reduce(.Add, @as(@Vector(16, u16), @abs(d))));
}

/// The prediction of a block from its edge: up its left side (4), the corner, and the 8 pixels
/// above and above to the right.
pub fn predict(mode: Mode, e: *const [13]u8) [16]u8 {
    const V = @Vector(16, i16);
    switch (mode) {
        .dc => {
            var sum: u32 = 4;
            for (e[0..4]) |v| sum += v;
            for (e[5..9]) |v| sum += v;
            return @splat(@intCast(sum >> 3));
        },
        .true_motion => {
            const wide: @Vector(13, i16) = @as(@Vector(13, u8), e.*);
            const across: V = @shuffle(i16, wide, undefined, blk: {
                var m: [16]i32 = undefined;
                for (&m, 0..) |*o, i| o.* = 5 + @as(i32, i % 4);
                break :blk m;
            });
            const down: V = @shuffle(i16, wide, undefined, blk: {
                var m: [16]i32 = undefined;
                for (&m, 0..) |*o, i| o.* = 3 - @as(i32, i / 4);
                break :blk m;
            });
            const v = across + down - @as(V, @splat(wide[4]));
            return @as(@Vector(16, u8), @intCast(@max(@as(V, @splat(0)), @min(@as(V, @splat(255)), v))));
        },
        else => {},
    }
    // The means of two and of three neighbours along the edge, its ends repeated.
    var line: [15]u16 = undefined;
    for (line[1..14], e) |*o, v| o.* = v;
    line[0] = e[0];
    line[14] = e[12];
    const L = @Vector(13, u16);
    const before: L = line[0..13].*;
    const here: L = line[1..14].*;
    const after: L = line[2..15].*;
    const three: @Vector(13, u8) = @intCast((before + here + here + after + @as(L, @splat(2))) >> @splat(2));
    // `two[i]` is between `e[i]` and `e[i + 1]`.
    const halves: @Vector(13, u8) = @intCast((here + after + @as(L, @splat(1))) >> @splat(1));
    // The lowest pixel to the left as it is comes last.
    const two = std.simd.join(halves, @as(@Vector(1, u8), @splat(e[0])));
    return switch (mode) {
        .dc, .true_motion => unreachable,
        inline else => |m| @shuffle(u8, three, two, places(m)),
    };
}

/// Where each pixel of a prediction comes from: three neighbours' mean around an edge pixel, or
/// (negative) two's.
fn places(comptime mode: Mode) [16]i32 {
    const t = struct {
        fn two(i: i32) i32 {
            return -1 - i;
        }
    }.two;
    return switch (mode) {
        .dc, .true_motion => unreachable,
        .vertical => .{ 5, 6, 7, 8, 5, 6, 7, 8, 5, 6, 7, 8, 5, 6, 7, 8 },
        // The lowest has nothing under it: the edge's end repeated.
        .horizontal => .{ 3, 3, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1, 0, 0, 0, 0 },
        .left_down => .{ 6, 7, 8, 9, 7, 8, 9, 10, 8, 9, 10, 11, 9, 10, 11, 12 },
        .right_down => .{ 4, 5, 6, 7, 3, 4, 5, 6, 2, 3, 4, 5, 1, 2, 3, 4 },
        .vertical_right => .{ t(4), t(5), t(6), t(7), 4, 5, 6, 7, 3, t(4), t(5), t(6), 2, 4, 5, 6 },
        .vertical_left => .{ t(5), t(6), t(7), t(8), 6, 7, 8, 9, t(6), t(7), t(8), 10, 7, 8, 9, 11 },
        .horizontal_down => .{ t(3), 4, 5, 6, t(2), 3, t(3), 4, t(1), 2, t(2), 3, t(0), 1, t(1), 2 },
        .horizontal_up => .{ t(2), 2, t(1), 1, t(1), 1, t(0), 0, t(0), 0, t(13), t(13), t(13), t(13), t(13), t(13) },
    };
}

/// What a block's levels cost: the squared error they leave and their bits.
pub const Coded = struct {
    score: f32,
    /// Any level but zero.
    filled: bool,
};

/// The levels of `c` with the least error (squared, times `spread`, in pixels) plus `lambda` a
/// bit: for each coefficient the two levels around it and zero, the path among them found by
/// dynamic programming over what each level makes of the next one's bits. `levels` come in the
/// order written, `values` are the coefficients a reader gets, where they belong.
pub fn quantize(costs: *const bits.Costs, comptime kind: bits.Kind, context: u2, c: *const Coefficients, steps: *const Steps, comptime spread: f32, lambda: f32, levels: *[16]i16, values: *[16]i32) Coded {
    const first = comptime kind.first();
    const natural: @Vector(16, f32) = c.*;
    const x = @shuffle(f32, natural, undefined, @as([16]i32, zigzag));
    const size: [16]f32 = @abs(x);
    const negative: u16 = @bitCast(x < @as(@Vector(16, f32), @splat(0)));
    const scaled_v = @abs(x) * @as(@Vector(16, f32), steps.inverse);
    const scaled: [16]f32 = scaled_v;
    levels.* = @splat(0);
    values.* = @splat(0);

    var none: f32 = 0;
    for (first..16) |n| none += size[n] * size[n];
    none *= spread;
    const table = &costs.of[@backingInt(kind)];
    const empty = none + lambda * table[bits.band[first]][context].end;

    // Past the last coefficient worth a level there are only zeros.
    const worth: @Vector(16, bool) = scaled_v > @as(@Vector(16, f32), @splat(0.5));
    const mask = @as(u16, @bitCast(worth)) & ~@as(u16, (1 << first) - 1);
    if (mask == 0) return .{ .score = empty, .filled = false };
    const last: usize = 15 - @clz(mask);

    // The best way to have written up to a coefficient, by what it leaves to the next: a zero, a
    // one, more.
    const far = std.math.inf(f32);
    var reached: [3]f32 = @splat(far);
    reached[context] = none;
    var came: [16][3]u8 = undefined;
    var with: [16][3]u16 = undefined;
    var best = empty;
    var best_n: usize = 16;
    var best_state: usize = 0;
    // After a zero the end cannot come: no bit says it does not. The first is no such case.
    var after_zero = false;
    for (first..last + 1) |n| {
        const t = &table[bits.band[n]];
        // The way in for a zero, and for a level by its kind.
        const more = [3]f32{ if (after_zero) 0 else t[0].more, t[1].more, t[2].more };
        var next: [3]f32 = @splat(far);
        for (0..3) |s| {
            const v = reached[s] + lambda * (more[s] + t[s].token[0]);
            if (v < next[0]) {
                next[0] = v;
                came[n][0] = @intCast(s);
            }
        }
        const low: u16 = @intFromFloat(@min(scaled[n], bits.max_level - 1));
        for ([2]u16{ low, low + 1 }) |level| {
            if (level == 0) continue;
            const f: f32 = @floatFromInt(level);
            if (f - scaled[n] > 0.65) continue;
            const v = f * steps.step[n];
            // Beside leaving it at zero.
            const saved = (v * v - 2 * v * size[n]) * spread + lambda * bits.fixed_bits[level];
            const token = bits.token_of[level];
            const state: usize = if (level == 1) 1 else 2;
            for (0..3) |s| {
                const sum = reached[s] + saved + lambda * (more[s] + t[s].token[token]);
                if (sum < next[state]) {
                    next[state] = sum;
                    came[n][state] = @intCast(s);
                    with[n][state] = level;
                }
            }
        }
        reached = next;
        after_zero = true;
        for (1..3) |s| {
            const ended = reached[s] + if (n < 15) lambda * table[bits.band[n + 1]][s].end else 0;
            if (ended < best) {
                best = ended;
                best_n = n;
                best_state = s;
            }
        }
    }
    if (best_n == 16) return .{ .score = empty, .filled = false };
    var n = best_n;
    var state = best_state;
    while (true) {
        if (state > 0) {
            const level: i32 = with[n][state];
            const signed = if (negative >> @intCast(n) & 1 == 1) -level else level;
            levels[n] = @intCast(signed);
            values[@intCast(zigzag[n])] = signed * steps.whole[n];
        }
        if (n == first) break;
        state = came[n][state];
        n -= 1;
    }
    return .{ .score = best, .filled = true };
}
