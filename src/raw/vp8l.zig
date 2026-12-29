//! Reads WebP's lossless pictures (VP8L), and the see-through part of its lossy ones, which is
//! coded the same way. The bytes are untrusted: every code, copy and size is checked.

const std = @import("std");
const Allocator = std.mem.Allocator;
const shrink = @import("shrink.zig");

pub const Error = shrink.Error;

pub const Picture = struct {
    width: u32,
    height: u32,
    /// Alpha, red, green, blue, the first in the highest bits.
    pixels: []u32,

    pub fn deinit(p: *Picture, gpa: Allocator) void {
        gpa.free(p.pixels);
        p.* = undefined;
    }
};

pub const Size = struct { width: u32, height: u32 };

/// The size `data` says it has.
pub fn size(data: []const u8) Error!Size {
    if (data.len < 5 or data[0] != 0x2f) return error.InvalidData;
    const v = std.mem.readInt(u32, data[1..5], .little);
    if (v >> 29 != 0) return error.Unsupported;
    return .{ .width = (v & 0x3fff) + 1, .height = (v >> 14 & 0x3fff) + 1 };
}

/// The picture in `data`.
pub fn decode(gpa: Allocator, data: []const u8) Error!Picture {
    const s = try size(data);
    return .{ .width = s.width, .height = s.height, .pixels = try decodeBody(gpa, data[5..], s.width, s.height) };
}

/// The pixels of a picture whose size is said elsewhere.
pub fn decodeBody(gpa: Allocator, data: []const u8, width: u32, height: u32) Error![]u32 {
    try shrink.check(width, height);
    var arena_: std.heap.ArenaAllocator = .init(gpa);
    defer arena_.deinit();
    const arena = arena_.allocator();
    var b: Bits = .{ .data = data };
    var list: [4]Transform = undefined;
    var n: usize = 0;
    // The width the picture is coded with: less when its colours are packed.
    var w = width;
    while (b.get(1) == 1) {
        const kind: Transform.Kind = @fromBackingInt(@intCast(b.get(2)));
        for (list[0..n]) |t| if (t.kind == kind) return error.InvalidData;
        var t: Transform = .{ .kind = kind, .width = w };
        switch (kind) {
            .predict, .cross_colour => {
                t.bits = @intCast(2 + b.get(3));
                t.data = try image(arena, arena, &b, squares(w, t.bits), squares(height, t.bits), false);
            },
            .subtract_green => {},
            .palette => {
                const colours = b.get(8) + 1;
                t.data = try image(arena, arena, &b, colours, 1, false);
                for (1..colours) |i| t.data[i] = add(t.data[i], t.data[i - 1]);
                t.bits = if (colours <= 2) 3 else if (colours <= 4) 2 else if (colours <= 16) 1 else 0;
                w = squares(w, t.bits);
            },
        }
        list[n] = t;
        n += 1;
    }
    const coded = try image(gpa, arena, &b, w, height, true);
    if (w == width) {
        errdefer gpa.free(coded);
        while (n > 0) {
            n -= 1;
            list[n].undo(coded, coded, height);
        }
        return coded;
    }
    defer gpa.free(coded);
    const out = try gpa.alloc(u32, @as(usize, width) * height);
    var px = coded;
    while (n > 0) {
        n -= 1;
        const to = if (list[n].kind == .palette) out else px;
        list[n].undo(px, to, height);
        px = to;
    }
    return out;
}

fn squares(side: u32, bits: u5) u32 {
    return ((side - 1) >> bits) + 1;
}

/// The bits, the lowest first. Past the end they are zeros, and `over` says so.
const Bits = struct {
    data: []const u8,
    at: usize = 0,
    acc: u64 = 0,
    have: u7 = 0,
    over: bool = false,

    /// At least 32 bits ready, or zeros after the last.
    inline fn fill(b: *Bits) void {
        if (b.have >= 32) return;
        if (b.at + 4 <= b.data.len) {
            b.acc |= @as(u64, std.mem.readInt(u32, b.data[b.at..][0..4], .little)) << @intCast(b.have);
            b.at += 4;
            b.have += 32;
        } else b.fillEnd();
    }

    fn fillEnd(b: *Bits) void {
        while (b.have < 32) {
            if (b.at < b.data.len) b.acc |= @as(u64, b.data[b.at]) << @intCast(b.have);
            // Bytes that are not there are counted, to know when one was used.
            b.at += 1;
            b.have += 8;
        }
        b.over = b.at > b.data.len and (b.at - b.data.len) * 8 > b.have;
    }

    inline fn skip(b: *Bits, n: u32) void {
        b.acc >>= @intCast(n);
        b.have -= @intCast(n);
    }

    fn get(b: *Bits, n: u32) u32 {
        b.fill();
        const v: u32 = @intCast(b.acc & ((@as(u64, 1) << @intCast(n)) - 1));
        b.skip(n);
        return v;
    }

    /// Whether more bits were used than there are.
    fn ended(b: *Bits) bool {
        return b.over or (b.at > b.data.len and (b.at - b.data.len) * 8 > b.have);
    }
};

const fast_bits = 8;

const Code = struct {
    /// By the next bits: the symbol, and the bits of its code; 0xff: a longer one.
    fast: [1 << fast_bits]packed struct(u32) { symbol: u16, len: u16 },
    count: [16]u16,
    /// The symbols by length, then by value.
    sorted: []const u16,

    const longer = 0xff;

    fn init(arena: Allocator, lens: []const u8) Error!Code {
        var c: Code = .{ .fast = @splat(.{ .symbol = 0, .len = longer }), .count = @splat(0), .sorted = &.{} };
        var used: usize = 0;
        var only: u16 = 0;
        for (lens, 0..) |l, s| if (l > 0) {
            c.count[l] += 1;
            used += 1;
            only = @intCast(s);
        };
        if (used == 0) return error.InvalidData;
        if (used == 1) {
            // Alone it takes no bits.
            c.fast = @splat(.{ .symbol = only, .len = 0 });
            return c;
        }
        var left: i32 = 1;
        var start: [17]u16 = @splat(0);
        for (1..16) |l| {
            left = left * 2 - c.count[l];
            if (left < 0) return error.InvalidData;
            start[l + 1] = start[l] + c.count[l];
        }
        if (left != 0) return error.InvalidData;
        const sorted = try arena.alloc(u16, used);
        for (lens, 0..) |l, s| if (l > 0) {
            sorted[start[l]] = @intCast(s);
            start[l] += 1;
        };
        c.sorted = sorted;
        var code: u32 = 0;
        var at: usize = 0;
        for (1..fast_bits + 1) |l| {
            for (0..c.count[l]) |_| {
                // The first bit of a code is read first: the lowest.
                var i: usize = @as(u16, @bitReverse(@as(u16, @intCast(code)))) >> @intCast(16 - l);
                while (i < c.fast.len) : (i += @as(usize, 1) << @intCast(l)) c.fast[i] = .{ .symbol = sorted[at], .len = @intCast(l) };
                code += 1;
                at += 1;
            }
            code <<= 1;
        }
        return c;
    }

    inline fn read(c: *const Code, b: *Bits) u16 {
        b.fill();
        const f = c.fast[@as(u8, @truncate(b.acc))];
        if (f.len != longer) {
            b.skip(f.len);
            return f.symbol;
        }
        return c.readLong(b);
    }

    fn readLong(c: *const Code, b: *Bits) u16 {
        var code: u32 = 0;
        var first: u32 = 0;
        var index: u32 = 0;
        for (1..16) |l| {
            code |= @intCast(b.acc >> @intCast(l - 1) & 1);
            const n = c.count[l];
            if (code < first + n) {
                b.skip(@intCast(l));
                return c.sorted[index + code - first];
            }
            index += n;
            first = (first + n) << 1;
            code <<= 1;
        }
        // The code has every string of 15 bits.
        unreachable;
    }
};

const max_symbols = 256 + 24 + (1 << 11);

fn readCode(arena: Allocator, b: *Bits, n: usize) Error!Code {
    var lens: [max_symbols]u8 = @splat(0);
    if (b.get(1) == 1) {
        const two = b.get(1) == 1;
        const first = b.get(if (b.get(1) == 1) 8 else 1);
        if (first >= n) return error.InvalidData;
        lens[first] = 1;
        if (two) {
            const second = b.get(8);
            if (second >= n) return error.InvalidData;
            lens[second] = 1;
        }
        return .init(arena, lens[0..n]);
    }
    const order = [19]u8{ 17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 };
    var own: [19]u8 = @splat(0);
    const sent = 4 + b.get(4);
    for (order[0..sent]) |s| own[s] = @intCast(b.get(3));
    const code: Code = try .init(arena, &own);
    // How many lengths are written; those after are 0.
    var tokens: usize = n;
    if (b.get(1) == 1) {
        tokens = 2 + b.get(2 + 2 * b.get(3));
        if (tokens > n) return error.InvalidData;
    }
    var i: usize = 0;
    var last: u8 = 8;
    while (i < n and tokens > 0) : (tokens -= 1) {
        const s = code.read(b);
        const run: struct { usize, u8 } = switch (s) {
            0...15 => .{ 1, @intCast(s) },
            16 => .{ 3 + b.get(2), last },
            17 => .{ 3 + b.get(3), 0 },
            else => .{ 11 + b.get(7), 0 },
        };
        if (run[0] > n - i or b.ended()) return error.InvalidData;
        @memset(lens[i..][0..run[0]], run[1]);
        i += run[0];
        if (s < 16 and s != 0) last = @intCast(s);
    }
    return .init(arena, lens[0..n]);
}

const Group = struct { green: Code, red: Code, blue: Code, alpha: Code, distance: Code };

/// Where a short distance points: rows up, pixels left (right when negative).
const near = blk: {
    @setEvalBranchQuota(20000);
    // By how far they are, then those straighter up first, left before right.
    const plane = "\x18\x07\x17\x19\x28\x06\x27\x29\x16\x1a\x26\x2a\x38\x05\x37\x39\x15\x1b\x36\x3a\x25\x2b\x48\x04\x47\x49\x14\x1c\x35\x3b\x46\x4a\x24\x2c\x58\x45\x4b\x34\x3c\x03" ++
        "\x57\x59\x13\x1d\x56\x5a\x23\x2d\x44\x4c\x55\x5b\x33\x3d\x68\x02\x67\x69\x12\x1e\x66\x6a\x22\x2e\x54\x5c\x43\x4d\x65\x6b\x32\x3e\x78\x01\x77\x79\x53\x5d\x11\x1f" ++
        "\x64\x6c\x42\x4e\x76\x7a\x21\x2f\x75\x7b\x31\x3f\x63\x6d\x52\x5e\x00\x74\x7c\x41\x4f\x10\x20\x62\x6e\x30\x73\x7d\x51\x5f\x40\x72\x7e\x61\x6f\x50\x71\x7f\x60\x70";
    if (plane.len != 120) @compileError("a distance is missing");
    var out: [120][2]i8 = undefined;
    for (&out, plane) |*o, p| o.* = .{ p >> 4, 8 - @as(i8, p & 15) };
    break :blk out;
};

/// The number a prefix symbol and its extra bits stand for.
inline fn number(b: *Bits, symbol: u32) u32 {
    if (symbol < 4) return symbol + 1;
    const extra = (symbol - 2) >> 1;
    return ((2 + (symbol & 1)) << @intCast(extra)) + b.get(extra) + 1;
}

/// Pixels coded with Huffman codes and copies; `main`: the codes can change over the picture.
fn image(gpa: Allocator, arena: Allocator, b: *Bits, width: u32, height: u32, main: bool) Error![]u32 {
    const cache_bits: u5 = if (b.get(1) == 1) @intCast(b.get(4)) else 0;
    if (cache_bits > 11) return error.InvalidData;
    var map: []const u32 = &.{};
    var map_bits: u5 = 0;
    var groups: usize = 1;
    if (main and b.get(1) == 1) {
        map_bits = @intCast(2 + b.get(3));
        const m = try image(arena, arena, b, squares(width, map_bits), squares(height, map_bits), false);
        for (m) |*g| {
            g.* = g.* >> 8 & 0xffff;
            groups = @max(groups, g.* + 1);
        }
        map = m;
    }
    // As they are read: a file can only say it has many.
    var codes: std.ArrayList(Group) = .empty;
    const cached: usize = if (cache_bits > 0) @as(usize, 1) << cache_bits else 0;
    for (0..groups) |_| {
        const g = try codes.addOne(arena);
        g.green = try readCode(arena, b, 256 + 24 + cached);
        g.red = try readCode(arena, b, 256);
        g.blue = try readCode(arena, b, 256);
        g.alpha = try readCode(arena, b, 256);
        g.distance = try readCode(arena, b, 40);
        if (b.ended()) return error.InvalidData;
    }
    const cache = try arena.alloc(u32, cached);
    @memset(cache, 0);

    const out = try gpa.alloc(u32, @as(usize, width) * height);
    errdefer gpa.free(out);
    const across = squares(width, map_bits);
    const mask = (@as(u32, 1) << map_bits) - 1;
    var x: u32 = 0;
    var y: u32 = 0;
    var i: usize = 0;
    // The pixels before this one are in the cache.
    var kept: usize = 0;
    var g: *const Group = &codes.items[0];
    while (i < out.len) {
        if (map.len > 0 and x & mask == 0) g = &codes.items[map[@as(usize, y >> map_bits) * across + (x >> map_bits)]];
        const s: u32 = g.green.read(b);
        if (s < 256) {
            const red: u32 = g.red.read(b);
            const blue: u32 = g.blue.read(b);
            const alpha: u32 = g.alpha.read(b);
            out[i] = alpha << 24 | red << 16 | s << 8 | blue;
            i += 1;
            x += 1;
            if (x == width) {
                x = 0;
                y += 1;
                // The end is looked for once a row: until then zeros are read.
                if (b.ended()) return error.InvalidData;
            }
        } else if (s < 256 + 24) {
            const len: usize = number(b, s - 256);
            const code = number(b, g.distance.read(b));
            const back: usize = if (code > near.len) code - near.len else blk: {
                const p = near[code - 1];
                break :blk @intCast(@max(1, @as(i64, p[0]) * width + p[1]));
            };
            if (back > i or len > out.len - i or b.ended()) return error.InvalidData;
            if (back >= len) @memcpy(out[i..][0..len], out[i - back ..][0..len]) else for (i..i + len) |k| {
                out[k] = out[k - back];
            }
            i += len;
            x = @intCast(i % width);
            y = @intCast(i / width);
            if (map.len > 0 and i < out.len) g = &codes.items[map[@as(usize, y >> map_bits) * across + (x >> map_bits)]];
        } else {
            for (out[kept..i]) |p| cache[hash(p, cache_bits)] = p;
            kept = i;
            out[i] = cache[s - 256 - 24];
            i += 1;
            x += 1;
            if (x == width) {
                x = 0;
                y += 1;
            }
        }
    }
    if (b.ended()) return error.InvalidData;
    return out;
}

inline fn hash(p: u32, bits: u5) usize {
    return (p *% 0x1e35a7bd) >> @intCast(@as(u6, 32) - bits);
}

const V = @Vector(4, u8);

/// Two pixels' channels added, each on its own.
inline fn add(a: u32, b: u32) u32 {
    return @bitCast(@as(V, @bitCast(a)) +% @as(V, @bitCast(b)));
}

inline fn mean(a: u32, b: u32) u32 {
    return (((a ^ b) & 0xfefefefe) >> 1) + (a & b);
}

const Transform = struct {
    kind: Kind,
    bits: u5 = 0,
    /// The width of what comes out of it.
    width: u32,
    data: []u32 = &.{},

    const Kind = enum(u2) { predict, cross_colour, subtract_green, palette };

    /// `in` as it was before the transform, into `out` (the same but for a palette).
    fn undo(t: *const Transform, in: []u32, out: []u32, height: u32) void {
        const w: usize = t.width;
        switch (t.kind) {
            .subtract_green => for (out) |*p| {
                const g = p.* >> 8 & 255;
                p.* = add(p.*, g << 16 | g);
            },
            .cross_colour => for (0..height) |y| {
                const row = out[y * w ..][0..w];
                const side = squares(t.width, t.bits);
                const elements = t.data[(y >> t.bits) * side ..][0..side];
                for (row, 0..) |*p, x| {
                    const e = elements[x >> t.bits];
                    const green = signed(p.* >> 8);
                    const red = (p.* >> 16) +% part(signed(e), green);
                    const blue = p.* +% part(signed(e >> 8), green) +% part(signed(e >> 16), signed(red));
                    p.* = (p.* & 0xff00ff00) | (red & 255) << 16 | (blue & 255);
                }
            },
            .palette => {
                const side = squares(t.width, t.bits);
                const depth = @as(u32, 8) >> t.bits;
                const mask = (@as(u32, 1) << @intCast(depth)) - 1;
                for (0..height) |y| {
                    // When nothing is packed `in` is `out`: each is read before it is written.
                    const from = in[y * side ..][0..side];
                    for (out[y * w ..][0..w], 0..) |*p, x| {
                        const index = from[x >> t.bits] >> 8 >> @intCast((x & ((@as(usize, 1) << t.bits) - 1)) * depth) & mask;
                        p.* = if (index < t.data.len) t.data[index] else 0;
                    }
                }
            },
            .predict => {
                out[0] = add(out[0], 0xff000000);
                for (1..w) |x| out[x] = add(out[x], out[x - 1]);
                const side = squares(t.width, t.bits);
                for (1..height) |y| {
                    out[y * w] = add(out[y * w], out[(y - 1) * w]);
                    var x: usize = 1;
                    while (x < w) {
                        const end = @min(w, ((x >> t.bits) + 1) << t.bits);
                        const mode: u4 = @truncate(t.data[(y >> t.bits) * side + (x >> t.bits)] >> 8);
                        switch (mode) {
                            inline else => |m| for (y * w + x..y * w + end) |i| {
                                out[i] = add(out[i], guess(m, out[i - 1], out[i - w], out[i - w - 1], out[i - w + 1]));
                            },
                        }
                        x = end;
                    }
                }
            },
        }
    }
};

inline fn signed(v: u32) i32 {
    return @as(i8, @bitCast(@as(u8, @truncate(v))));
}

inline fn part(a: i32, b: i32) u32 {
    return @bitCast((a * b) >> 5);
}

/// What a pixel is likely to be, from those left, above, above left and above right.
inline fn guess(comptime mode: u4, l: u32, t: u32, tl: u32, tr: u32) u32 {
    const W = @Vector(4, i16);
    return switch (mode) {
        0, 14, 15 => 0xff000000,
        1 => l,
        2 => t,
        3 => tr,
        4 => tl,
        5 => mean(mean(l, tr), t),
        6 => mean(l, tl),
        7 => mean(l, t),
        8 => mean(tl, t),
        9 => mean(t, tr),
        10 => mean(mean(l, tl), mean(t, tr)),
        11 => blk: {
            const c: W = @as(V, @bitCast(tl));
            const to_left = @reduce(.Add, @as(W, @intCast(@abs(@as(W, @as(V, @bitCast(t))) - c))));
            const to_above = @reduce(.Add, @as(W, @intCast(@abs(@as(W, @as(V, @bitCast(l))) - c))));
            break :blk if (to_left < to_above) l else t;
        },
        12 => limited(@as(W, @as(V, @bitCast(l))) + @as(W, @as(V, @bitCast(t))) - @as(W, @as(V, @bitCast(tl)))),
        13 => blk: {
            const m: W = @as(V, @bitCast(mean(l, t)));
            const d = m - @as(W, @as(V, @bitCast(tl)));
            // Halved toward zero.
            break :blk limited(m + ((d + @select(i16, d < @as(W, @splat(0)), @as(W, @splat(1)), @as(W, @splat(0)))) >> @splat(1)));
        },
    };
}

inline fn limited(v: @Vector(4, i16)) u32 {
    return @bitCast(@as(V, @intCast(@min(@max(v, @as(@Vector(4, i16), @splat(0))), @as(@Vector(4, i16), @splat(255))))));
}

test {
    _ = @import("tests/webp_test.zig");
}
