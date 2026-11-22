//! PNG row filters, encoding side. Every filter reads only the raw rows (the byte to the left in
//! the same row, the rows above), never its own output, so each is a straight vector loop.
//! Each also returns a score, the sum of the filtered bytes taken as signed values, a cheap guess
//! of how well the row will compress: the lower, the better.

const std = @import("std");

pub const Kind = enum(u8) { none = 0, sub = 1, up = 2, average = 3, paeth = 4 };

const lanes = std.simd.suggestVectorLength(u8) orelse 16;
const V = @Vector(lanes, u8);

/// Sums the signed magnitude of bytes, a vector at a time. Lanes are 16 bits wide and
/// folded into 32 before they can overflow.
const Score = struct {
    acc: @Vector(lanes, u16) = @splat(0),
    total: u32 = 0,
    pending: u32 = 0,

    inline fn add(s: *Score, v: V) void {
        const signed: @Vector(lanes, i8) = @bitCast(v);
        s.acc += @as(@Vector(lanes, u16), @abs(signed));
        s.pending += 1;
        if (s.pending == 256) s.fold();
    }

    inline fn addByte(s: *Score, b: u8) void {
        s.total += @abs(@as(i8, @bitCast(b)));
    }

    fn fold(s: *Score) void {
        s.total += @reduce(.Add, @as(@Vector(lanes, u32), s.acc));
        s.acc = @splat(0);
        s.pending = 0;
    }

    fn result(s: *Score) u32 {
        s.fold();
        return s.total;
    }
};

inline fn load(s: []const u8, i: usize) V {
    return s[i..][0..lanes].*;
}

inline fn paethByte(a: u8, b: u8, c: u8) u8 {
    const p: i32 = @as(i32, a) + b - c;
    const pa = @abs(p - a);
    const pb = @abs(p - b);
    const pc = @abs(p - c);
    return if (pa <= pb and pa <= pc) a else if (pb <= pc) b else c;
}

inline fn paethVec(a: V, b: V, c: V) V {
    const W = @Vector(lanes, i16);
    const wa: W = a;
    const wb: W = b;
    const wc: W = c;
    const pa = @abs(wb - wc);
    const pb = @abs(wa - wc);
    const pc = @abs(wa + wb - wc - wc);
    const use_a = (pa <= pb) & (pa <= pc);
    const use_b = pb <= pc;
    return @select(u8, use_a, a, @select(u8, use_b, b, c));
}

/// Filters `cur` (one row of raw bytes) into `dst` (the same length, without the type byte)
/// against the row above, `prev` (zeros for the first row), for pixels of `bpp` bytes.
/// Returns the score of the result.
pub fn apply(kind: Kind, bpp: usize, cur: []const u8, prev: []const u8, dst: []u8) u32 {
    std.debug.assert(cur.len == prev.len and cur.len == dst.len and bpp >= 1 and cur.len >= bpp);
    return switch (kind) {
        inline else => |k| run(k, bpp, cur, prev, dst),
    };
}

fn run(comptime kind: Kind, bpp: usize, cur: []const u8, prev: []const u8, dst: []u8) u32 {
    var score: Score = .{};
    const n = cur.len;
    // The first pixel has nothing to its left: left and upper-left are 0.
    for (0..bpp) |i| {
        const b: u8 = switch (kind) {
            .none, .sub => cur[i],
            .up, .paeth => cur[i] -% prev[i],
            .average => cur[i] -% prev[i] / 2,
        };
        dst[i] = b;
        score.addByte(b);
    }
    var i: usize = bpp;
    while (i + lanes <= n) : (i += lanes) {
        const c = load(cur, i);
        const out: V = switch (kind) {
            .none => c,
            .sub => c -% load(cur, i - bpp),
            .up => c -% load(prev, i),
            .average => blk: {
                const a = load(cur, i - bpp);
                const b = load(prev, i);
                // The floor of (a + b) / 2 without leaving 8 bits.
                break :blk c -% ((a & b) + ((a ^ b) >> @as(V, @splat(1))));
            },
            .paeth => c -% paethVec(load(cur, i - bpp), load(prev, i), load(prev, i - bpp)),
        };
        dst[i..][0..lanes].* = out;
        score.add(out);
    }
    while (i < n) : (i += 1) {
        const b: u8 = switch (kind) {
            .none => cur[i],
            .sub => cur[i] -% cur[i - bpp],
            .up => cur[i] -% prev[i],
            .average => cur[i] -% @as(u8, @intCast((@as(u32, cur[i - bpp]) + prev[i]) >> 1)),
            .paeth => cur[i] -% paethByte(cur[i - bpp], prev[i], prev[i - bpp]),
        };
        dst[i] = b;
        score.addByte(b);
    }
    return score.result();
}

const testing = std.testing;

/// The straightforward unfilter of the specification: the reference the tests invert with.
pub fn unfilter(kind: Kind, bpp: usize, row: []u8, prev: []const u8) void {
    for (row, 0..) |*b, i| {
        const a: u8 = if (i >= bpp) row[i - bpp] else 0;
        const up = prev[i];
        const c: u8 = if (i >= bpp) prev[i - bpp] else 0;
        const predicted: u8 = switch (kind) {
            .none => 0,
            .sub => a,
            .up => up,
            .average => @intCast((@as(u32, a) + up) >> 1),
            .paeth => paethByte(a, up, c),
        };
        b.* +%= predicted;
    }
}

test "every filter inverts, for every pixel size and length" {
    var prng = std.Random.DefaultPrng.init(9);
    const rand = prng.random();
    var cur: [300]u8 = undefined;
    var prev: [300]u8 = undefined;
    var dst: [300]u8 = undefined;
    var back: [300]u8 = undefined;
    for ([_]usize{ 1, 2, 3, 6 }) |bpp| {
        for ([_]usize{ 6, 7, 31, 32, 33, 63, 64, 65, 97, 300 }) |n| {
            rand.bytes(&cur);
            rand.bytes(&prev);
            // Smooth rows too: where the filters actually bite.
            if (n % 2 == 1) for (cur[0..n], 0..) |*b, k| {
                b.* = @truncate(k / bpp);
                prev[k] = b.* +% 3;
            };
            for ([_]Kind{ .none, .sub, .up, .average, .paeth }) |kind| {
                const score = apply(kind, bpp, cur[0..n], prev[0..n], dst[0..n]);
                @memcpy(back[0..n], dst[0..n]);
                unfilter(kind, bpp, back[0..n], prev[0..n]);
                try testing.expectEqualSlices(u8, cur[0..n], back[0..n]);
                var expected: u32 = 0;
                for (dst[0..n]) |b| expected += @abs(@as(i8, @bitCast(b)));
                try testing.expectEqual(expected, score);
            }
        }
    }
}

test "the score of a long row does not overflow" {
    // 70 000 bytes of -128: more than 256 vectors, each lane past 16 bits unless folded.
    const cur = try testing.allocator.alloc(u8, 70_000);
    defer testing.allocator.free(cur);
    const prev = try testing.allocator.alloc(u8, 70_000);
    defer testing.allocator.free(prev);
    const dst = try testing.allocator.alloc(u8, 70_000);
    defer testing.allocator.free(dst);
    @memset(cur, 0x80);
    @memset(prev, 0);
    try testing.expectEqual(@as(u32, 128 * 70_000), apply(.up, 3, cur, prev, dst));
}
