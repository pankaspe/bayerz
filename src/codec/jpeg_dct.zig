//! The forward DCT of JPEG, 8 × 8, in `f32` with the AAN factorisation (the one of libjpeg's
//! float DCT): 5 multiplications and 29 additions per 8 values, on all 8 columns at once with
//! vector arithmetic. The outputs are scaled by known factors; `quantizer` folds them into the
//! division by the quantization table, so the block comes out quantized.

const std = @import("std");

pub const V = @Vector(8, f32);

/// One quantized block: the coefficient of horizontal frequency `u` and vertical frequency `v`
/// is at `u * 8 + v` (the transpose of the usual layout: the transform ends with its
/// vectors indexed by `u`, and nothing is gained by turning them back).
pub const Block = [64]i16;

/// The position in a `Block` of the coefficient at natural (row-major) index `n`.
pub fn blockIndex(n: usize) usize {
    return (n % 8) * 8 + n / 8;
}

/// The factors of AAN's outputs: row `k` and column `k` of the DCT are `aan[k]` times too big
/// (and everything 8 times, for the unnormalised sum).
const aan = [8]f64{ 1.0, 1.387039845, 1.306562965, 1.175875602, 1.0, 0.785694958, 0.541196100, 0.275899379 };

/// What multiplies a transformed block to quantize it: for the quantization table `q` given in
/// natural order (row `v`, column `u`), lane `v` of vector `u` holds the reciprocal of
/// `q[v][u]` times the factors AAN leaves in.
pub fn quantizer(q: [64]u8) [8]V {
    var out: [8]V = undefined;
    for (0..8) |u| {
        var lanes: [8]f32 = undefined;
        for (0..8) |v| {
            const divisor = @as(f64, @floatFromInt(q[v * 8 + u])) * aan[v] * aan[u] * 8.0;
            lanes[v] = @floatCast(1.0 / divisor);
        }
        out[u] = lanes;
    }
    return out;
}

/// A 1-D DCT of the 8 vectors, element by element: each lane is its own transform.
inline fn dct8(d: *[8]V) void {
    const tmp0 = d[0] + d[7];
    const tmp7 = d[0] - d[7];
    const tmp1 = d[1] + d[6];
    const tmp6 = d[1] - d[6];
    const tmp2 = d[2] + d[5];
    const tmp5 = d[2] - d[5];
    const tmp3 = d[3] + d[4];
    const tmp4 = d[3] - d[4];

    // The even part.
    const tmp10 = tmp0 + tmp3;
    const tmp13 = tmp0 - tmp3;
    const tmp11 = tmp1 + tmp2;
    const tmp12 = tmp1 - tmp2;
    d[0] = tmp10 + tmp11;
    d[4] = tmp10 - tmp11;
    const z1 = (tmp12 + tmp13) * splat(0.707106781);
    d[2] = tmp13 + z1;
    d[6] = tmp13 - z1;

    // The odd part.
    const o10 = tmp4 + tmp5;
    const o11 = tmp5 + tmp6;
    const o12 = tmp6 + tmp7;
    const z5 = (o10 - o12) * splat(0.382683433);
    const z2 = splat(0.541196100) * o10 + z5;
    const z4 = splat(1.306562965) * o12 + z5;
    const z3 = o11 * splat(0.707106781);
    const z11 = tmp7 + z3;
    const z13 = tmp7 - z3;
    d[5] = z13 + z2;
    d[3] = z13 - z2;
    d[1] = z11 + z4;
    d[7] = z11 - z4;
}

inline fn splat(x: f32) V {
    return @splat(x);
}

/// The mask for one stage of the transpose of vectors `a` and `b`, `step` lanes apart.
fn transposeMask(comptime step: usize, comptime second: bool) @Vector(8, i32) {
    var m: [8]i32 = undefined;
    for (0..8) |c| {
        const low = c & step == 0;
        m[c] = if (!second)
            (if (low) @as(i32, @intCast(c)) else ~@as(i32, @intCast(c - step)))
        else
            (if (low) @as(i32, @intCast(c + step)) else ~@as(i32, @intCast(c)));
    }
    return m;
}

/// Transposes 8 vectors as an 8 × 8 matrix: three stages, each exchanging halves between
/// rows `step` apart.
inline fn transpose(m: *[8]V) void {
    inline for (.{ 1, 2, 4 }) |step| {
        inline for (0..8) |i| {
            if (i & step == 0) {
                const a = m[i];
                const b = m[i + step];
                m[i] = @shuffle(f32, a, b, transposeMask(step, false));
                m[i + step] = @shuffle(f32, a, b, transposeMask(step, true));
            }
        }
    }
}

/// Transforms 8 rows of 8 pixel values (already shifted to be centred on 0) and quantizes with
/// `q` (from `quantizer`). The result is in `Block` order.
pub fn forward(rows: *[8]V, q: *const [8]V) Block {
    dct8(rows);
    transpose(rows);
    dct8(rows);
    var out: Block = undefined;
    inline for (0..8) |u| {
        const scaled = @round(rows[u] * q[u]);
        const as_int: @Vector(8, i32) = @intFromFloat(scaled);
        const narrow: @Vector(8, i16) = @intCast(as_int);
        out[u * 8 ..][0..8].* = narrow;
    }
    return out;
}

const testing = std.testing;

test "transpose is a transpose" {
    var m: [8]V = undefined;
    for (&m, 0..) |*row, r| {
        var lanes: [8]f32 = undefined;
        for (&lanes, 0..) |*l, c| l.* = @floatFromInt(r * 8 + c);
        row.* = lanes;
    }
    transpose(&m);
    for (0..8) |r| {
        const lanes: [8]f32 = m[r];
        for (0..8) |c| try testing.expectEqual(@as(f32, @floatFromInt(c * 8 + r)), lanes[c]);
    }
}

/// The definition of the 2-D DCT-II as JPEG normalises it, in double precision.
fn referenceDct(x: [64]f64) [64]f64 {
    var out: [64]f64 = undefined;
    for (0..8) |v| {
        for (0..8) |u| {
            var sum: f64 = 0;
            for (0..8) |r| {
                for (0..8) |c| {
                    sum += x[r * 8 + c] *
                        @cos((2.0 * @as(f64, @floatFromInt(c)) + 1) * @as(f64, @floatFromInt(u)) * std.math.pi / 16.0) *
                        @cos((2.0 * @as(f64, @floatFromInt(r)) + 1) * @as(f64, @floatFromInt(v)) * std.math.pi / 16.0);
                }
            }
            const cu: f64 = if (u == 0) std.math.sqrt1_2 else 1;
            const cv: f64 = if (v == 0) std.math.sqrt1_2 else 1;
            out[v * 8 + u] = sum * cu * cv / 4.0;
        }
    }
    return out;
}

test "forward matches the definition, to within a fraction of a quantization step" {
    var prng = std.Random.DefaultPrng.init(21);
    const rand = prng.random();
    // Quantizing with all ones: the output is the rounded DCT.
    const ones: [64]u8 = @splat(1);
    const q = quantizer(ones);
    var worst: f64 = 0;
    for (0..300) |_| {
        var x: [64]f64 = undefined;
        var rows: [8]V = undefined;
        const smooth = rand.boolean();
        for (0..8) |r| {
            var lanes: [8]f32 = undefined;
            for (0..8) |c| {
                const v: f32 = if (smooth)
                    @as(f32, @floatFromInt(r * 9 + c * 5)) - 60 + rand.float(f32)
                else
                    rand.float(f32) * 255 - 128;
                lanes[c] = v;
                x[r * 8 + c] = v;
            }
            rows[r] = lanes;
        }
        const out = forward(&rows, &q);
        const ref = referenceDct(x);
        for (0..64) |n| {
            const err = @abs(@as(f64, @floatFromInt(out[blockIndex(n)])) - ref[n]);
            worst = @max(worst, err);
        }
    }
    // Rounding to an integer is off by 0.5 at most; the transform adds almost nothing.
    try testing.expect(worst < 0.51);
}

test "a flat block has only a DC term" {
    const q = quantizer(@splat(16));
    var rows: [8]V = @splat(@as(V, @splat(40)));
    const out = forward(&rows, &q);
    // DC of a flat block of 40 is 8 * 40 = 320, over 16.
    try testing.expectEqual(@as(i16, 20), out[0]);
    for (out[1..]) |c| try testing.expectEqual(@as(i16, 0), c);
}
