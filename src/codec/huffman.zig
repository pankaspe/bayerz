//! Huffman codes with a length limit, from symbol frequencies: what deflate (limit 15, and 7
//! for the code-length code) and JPEG (limit 16) both need. The code is canonical, so only the
//! lengths are stored in a file.

const std = @import("std");

/// Most symbols a table may have (deflate's literal/length alphabet has 286, JPEG's 256
/// plus the one that reserves the all-ones code).
pub const max_symbols = 320;

/// Sets `lens[i]` to the code length of symbol `i` (0 if `freq[i]` is 0). Lengths never exceed
/// `max_len`; the code is optimal unless the limit has to bend the tree, then close to it.
/// A single used symbol gets length 1. `freq.len` and `lens.len` are equal, at most
/// `max_symbols`, and the used symbols must fit in `max_len` bits.
pub fn lengths(freq: []const u32, max_len: u5, lens: []u8) void {
    std.debug.assert(freq.len == lens.len and freq.len <= max_symbols);
    @memset(lens, 0);

    // Used symbols, least frequent first (ties by symbol: the result is deterministic).
    var order: [max_symbols]u16 = undefined;
    var n: usize = 0;
    for (freq, 0..) |f, s| {
        if (f != 0) {
            order[n] = @intCast(s);
            n += 1;
        }
    }
    if (n == 0) return;
    if (n == 1) {
        lens[order[0]] = 1;
        return;
    }
    std.debug.assert(n <= @as(usize, 1) << max_len);
    const Ctx = struct {
        freq: []const u32,
        fn less(c: @This(), a: u16, b: u16) bool {
            const fa = c.freq[a];
            const fb = c.freq[b];
            return if (fa != fb) fa < fb else a < b;
        }
    };
    std.sort.pdq(u16, order[0..n], Ctx{ .freq = freq }, Ctx.less);

    // Huffman's tree by two queues: the leaves (sorted) and the inner nodes (born sorted).
    var inner_weight: [max_symbols]u64 = undefined;
    var inner_parent: [max_symbols]u16 = undefined;
    var leaf_parent: [max_symbols]u16 = undefined;
    var leaf_next: usize = 0;
    var inner_next: usize = 0;
    var inner_count: usize = 0;
    while (inner_count < n - 1) : (inner_count += 1) {
        var weight: u64 = 0;
        for (0..2) |_| {
            const take_leaf = leaf_next < n and (inner_next >= inner_count or freq[order[leaf_next]] <= inner_weight[inner_next]);
            if (take_leaf) {
                weight += freq[order[leaf_next]];
                leaf_parent[leaf_next] = @intCast(inner_count);
                leaf_next += 1;
            } else {
                weight += inner_weight[inner_next];
                inner_parent[inner_next] = @intCast(inner_count);
                inner_next += 1;
            }
        }
        inner_weight[inner_count] = weight;
    }
    // Depths: the root is the last inner node, parents always come after their children.
    var inner_depth: [max_symbols]u8 = undefined;
    inner_depth[n - 2] = 0;
    var i = n - 2;
    while (i > 0) {
        i -= 1;
        inner_depth[i] = inner_depth[inner_parent[i]] + 1;
    }
    // How many leaves at each depth, with deeper ones counted at the limit. The overflow to
    // repair counts every node below the limit, inner ones too.
    var count: [33]u32 = @splat(0);
    var overflow: u32 = 0;
    for (0..n) |l| {
        const depth: u32 = inner_depth[leaf_parent[l]] + 1;
        count[@min(depth, max_len)] += 1;
        overflow += @intFromBool(depth > max_len);
    }
    for (inner_depth[0 .. n - 1]) |depth| overflow += @intFromBool(depth > max_len);
    // Leaves shortened to the limit over-fill the code. Each round turns one leaf above the
    // limit into an inner node (it and a leaf from the limit move one level down) and drops
    // one leaf from the limit; that absorbs two units of overflow.
    while (overflow > 0) {
        var bits: usize = max_len - 1;
        while (count[bits] == 0) bits -= 1;
        count[bits] -= 1;
        count[bits + 1] += 2;
        count[max_len] -= 1;
        overflow -|= 2;
    }
    // The least frequent symbols take the longest codes.
    var len: usize = max_len;
    var left = count[len];
    for (order[0..n]) |sym| {
        while (left == 0) {
            len -= 1;
            left = count[len];
        }
        lens[sym] = @intCast(len);
        left -= 1;
    }
}

/// The canonical codes for `lens`, most significant bit first (JPEG's order). A deflate
/// writer sends bits least significant first, so it reverses each code (`reversed`).
pub fn codes(lens: []const u8, out: []u16) void {
    std.debug.assert(lens.len == out.len);
    var count: [17]u16 = @splat(0);
    for (lens) |l| count[l] += 1;
    count[0] = 0;
    var next: [17]u16 = undefined;
    var code: u32 = 0;
    for (1..17) |l| {
        code = (code + count[l - 1]) << 1;
        next[l] = @truncate(code);
    }
    for (lens, out) |l, *c| {
        if (l == 0) {
            c.* = 0;
        } else {
            c.* = next[l];
            next[l] += 1;
        }
    }
}

/// The low `len` bits of `code`, in reverse order.
pub fn reversed(code: u16, len: u8) u16 {
    return @bitReverse(code) >> @intCast(16 - @as(u8, @max(len, 1)));
}

const testing = std.testing;

/// The Kraft sum of a code, scaled to 2^16: 65536 for a complete code.
fn kraft(lens: []const u8) u32 {
    var sum: u32 = 0;
    for (lens) |l| {
        if (l != 0) sum += @as(u32, 1) << @intCast(16 - l);
    }
    return sum;
}

fn cost(freq: []const u32, lens: []const u8) u64 {
    var total: u64 = 0;
    for (freq, lens) |f, l| total += @as(u64, f) * l;
    return total;
}

test "the classic example" {
    // 45 13 12 16 9 5: lengths 1 3 3 3 4 4, cost 224.
    const freq = [_]u32{ 45, 13, 12, 16, 9, 5 };
    var lens: [6]u8 = undefined;
    lengths(&freq, 15, &lens);
    try testing.expectEqualSlices(u8, &.{ 1, 3, 3, 3, 4, 4 }, &lens);
    try testing.expectEqual(@as(u64, 224), cost(&freq, &lens));
}

test "few symbols" {
    var lens: [4]u8 = undefined;
    lengths(&.{ 0, 0, 0, 0 }, 15, &lens);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, &lens);
    lengths(&.{ 0, 7, 0, 0 }, 15, &lens);
    try testing.expectEqualSlices(u8, &.{ 0, 1, 0, 0 }, &lens);
    lengths(&.{ 3, 7, 0, 0 }, 15, &lens);
    try testing.expectEqualSlices(u8, &.{ 1, 1, 0, 0 }, &lens);
}

test "a tree too deep is bent to the limit and stays complete" {
    // Fibonacci frequencies make the deepest possible tree.
    var freq: [40]u32 = undefined;
    freq[0] = 1;
    freq[1] = 1;
    for (2..freq.len) |k| freq[k] = freq[k - 1] + freq[k - 2];
    var lens: [40]u8 = undefined;
    for ([_]u5{ 15, 12, 7 }) |limit| {
        lengths(&freq, limit, &lens);
        for (lens) |l| try testing.expect(l >= 1 and l <= limit);
        try testing.expectEqual(@as(u32, 65536), kraft(&lens));
    }
}

test "random frequencies: complete, within the limit, never worse than a flat code" {
    var prng = std.Random.DefaultPrng.init(1);
    const rand = prng.random();
    for (0..400) |_| {
        const n = rand.intRangeAtMost(usize, 2, 286);
        var freq: [286]u32 = @splat(0);
        const shape = rand.uintLessThan(u8, 3);
        for (freq[0..n]) |*f| {
            if (rand.uintLessThan(u8, 4) == 0) continue;
            f.* = switch (shape) {
                0 => rand.intRangeAtMost(u32, 1, 100),
                1 => @as(u32, 1) << rand.uintLessThan(u5, 24),
                else => rand.intRangeAtMost(u32, 1, 1 << 20),
            };
        }
        var used: usize = 0;
        for (freq) |f| used += @intFromBool(f != 0);
        if (used < 2) continue;
        var lens: [286]u8 = undefined;
        lengths(&freq, 15, &lens);
        for (lens, freq) |l, f| {
            try testing.expect((l == 0) == (f == 0));
            try testing.expect(l <= 15);
        }
        try testing.expectEqual(@as(u32, 65536), kraft(&lens));
        var flat: u64 = 0;
        var total: u64 = 0;
        for (freq) |f| total += f;
        flat = total * std.math.log2_int_ceil(usize, used);
        try testing.expect(cost(&freq, &lens) <= flat);
    }
}

test "canonical codes" {
    // The example of the deflate specification: lengths 3 3 3 3 3 2 4 4.
    var out: [8]u16 = undefined;
    codes(&.{ 3, 3, 3, 3, 3, 2, 4, 4 }, &out);
    try testing.expectEqualSlices(u16, &.{ 0b010, 0b011, 0b100, 0b101, 0b110, 0b00, 0b1110, 0b1111 }, &out);
    try testing.expectEqual(@as(u16, 0b0001), reversed(0b1000, 4));
    try testing.expectEqual(@as(u16, 0b01), reversed(0b10, 2));
}
