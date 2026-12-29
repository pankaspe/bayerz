//! A plain reader of lossless WebP's bitstream, for the tests: every feature of the format our
//! writer uses, checked as it goes, no care for speed.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Picture = struct {
    width: usize,
    height: usize,
    /// `0xAARRGGBB`.
    pixels: []u32,
};

pub const Error = Allocator.Error || error{Invalid};

const Bits = struct {
    data: []const u8,
    at: usize = 0,

    fn get(b: *Bits, n: usize) Error!u32 {
        var v: u32 = 0;
        for (0..n) |i| {
            if (b.at >= b.data.len * 8) return error.Invalid;
            v |= @as(u32, b.data[b.at / 8] >> @intCast(b.at % 8) & 1) << @intCast(i);
            b.at += 1;
        }
        return v;
    }
};

/// A canonical code read bit by bit.
const Code = struct {
    lens: [280]u8 = @splat(0),
    count: [16]u16 = @splat(0),
    sorted: [280]u16 = undefined,
    /// The only symbol, which takes no bits.
    lone: ?u16 = null,

    fn build(c: *Code, n: usize) Error!void {
        var used: usize = 0;
        for (c.lens[0..n], 0..) |l, s| if (l > 0) {
            c.count[l] += 1;
            used += 1;
            c.lone = @intCast(s);
        };
        if (used == 0) return error.Invalid;
        if (used == 1) return;
        c.lone = null;
        var full: u32 = 0;
        for (c.count[1..], 1..) |k, l| full += @as(u32, k) << @intCast(15 - l);
        if (full != 1 << 15) return error.Invalid;
        var k: usize = 0;
        for (1..16) |l| for (c.lens[0..n], 0..) |x, s| if (x == l) {
            c.sorted[k] = @intCast(s);
            k += 1;
        };
    }

    fn read(c: *const Code, b: *Bits) Error!u16 {
        if (c.lone) |s| return s;
        var code: u32 = 0;
        var first: u32 = 0;
        var index: u32 = 0;
        for (1..16) |l| {
            code |= try b.get(1);
            const n = c.count[l];
            if (code < first + n) return c.sorted[index + code - first];
            index += n;
            first = (first + n) << 1;
            code <<= 1;
        }
        return error.Invalid;
    }
};

fn readCode(b: *Bits, n: usize) Error!Code {
    var c: Code = .{};
    if (try b.get(1) == 1) {
        const two = try b.get(1) == 1;
        const first = try b.get(if (try b.get(1) == 1) 8 else 1);
        if (first >= n) return error.Invalid;
        c.lens[first] = 1;
        if (two) {
            const second = try b.get(8);
            if (second >= n or second == first) return error.Invalid;
            c.lens[second] = 1;
        }
        try c.build(n);
        return c;
    }
    const order = [19]u8{ 17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 };
    var own: Code = .{};
    const sent = 4 + try b.get(4);
    for (order[0..sent]) |s| own.lens[s] = @intCast(try b.get(3));
    try own.build(19);
    if (try b.get(1) != 0) return error.Invalid; // our writer always sends every length
    var i: usize = 0;
    var last: u8 = 8;
    while (i < n) {
        const s = try own.read(b);
        const run: struct { usize, u8 } = switch (s) {
            0...15 => .{ 1, @intCast(s) },
            16 => .{ 3 + try b.get(2), last },
            17 => .{ 3 + try b.get(3), 0 },
            else => .{ 11 + try b.get(7), 0 },
        };
        if (i + run[0] > n) return error.Invalid;
        @memset(c.lens[i..][0..run[0]], run[1]);
        i += run[0];
        if (run[1] != 0) last = run[1];
    }
    try c.build(n);
    return c;
}

fn value(b: *Bits, symbol: u32) Error!u32 {
    if (symbol < 4) return symbol + 1;
    const extra = (symbol - 2) >> 1;
    return (@as(u32, 2 + (symbol & 1)) << @intCast(extra)) + try b.get(extra) + 1;
}

fn squares(side: usize, bits: usize) usize {
    return std.math.divCeil(usize, side, @as(usize, 1) << @intCast(bits)) catch unreachable;
}

fn readImage(a: Allocator, b: *Bits, width: usize, height: usize, main: bool) Error![]u32 {
    if (try b.get(1) != 0) return error.Invalid; // a colour cache: never written
    var bits: usize = 0;
    var map: ?[]u32 = null;
    var groups: usize = 1;
    if (main and try b.get(1) == 1) {
        bits = 2 + try b.get(3);
        map = try readImage(a, b, squares(width, bits), squares(height, bits), false);
        for (map.?) |*g| {
            g.* = g.* >> 8 & 0xffff;
            groups = @max(groups, g.* + 1);
        }
    }
    const codes = try a.alloc([5]Code, groups);
    for (codes) |*g| for (g, [_]usize{ 280, 256, 256, 256, 40 }) |*c, n| {
        c.* = try readCode(b, n);
    };
    const out = try a.alloc(u32, width * height);
    var i: usize = 0;
    while (i < out.len) {
        const g = &codes[if (map) |m| m[(i / width >> @intCast(bits)) * squares(width, bits) + (i % width >> @intCast(bits))] else 0];
        const s = try g[0].read(b);
        if (s < 256) {
            const red: u32 = try g[1].read(b);
            const blue: u32 = try g[2].read(b);
            const alpha: u32 = try g[3].read(b);
            out[i] = alpha << 24 | red << 16 | @as(u32, s) << 8 | blue;
            i += 1;
            continue;
        }
        const len = try value(b, s - 256);
        const code = try value(b, try g[4].read(b));
        const distance = switch (code) {
            1 => width,
            2 => 1,
            3...120 => return error.Invalid, // never written
            else => code - 120,
        };
        if (distance > i or len > out.len - i) return error.Invalid;
        for (0..len) |_| {
            out[i] = out[i - distance];
            i += 1;
        }
    }
    return out;
}

fn channels(p: u32) [4]i32 {
    return .{ @intCast(p >> 24), @intCast(p >> 16 & 255), @intCast(p >> 8 & 255), @intCast(p & 255) };
}

fn pack(c: [4]i32) u32 {
    var p: u32 = 0;
    for (c) |v| p = p << 8 | @as(u32, @intCast(v & 255));
    return p;
}

fn mean(a: u32, b: u32) u32 {
    var o: [4]i32 = undefined;
    for (&o, channels(a), channels(b)) |*v, x, y| v.* = @divFloor(x + y, 2);
    return pack(o);
}

fn predict(mode: u32, l: u32, t: u32, tl: u32, tr: u32) Error!u32 {
    const a = channels(l);
    const b = channels(t);
    const c = channels(tl);
    var o: [4]i32 = undefined;
    return switch (mode) {
        0 => 0xff000000,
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
            var to_left: u32 = 0;
            var to_above: u32 = 0;
            for (a, b, c) |x, y, z| {
                const p = x + y - z;
                to_left += @abs(p - x);
                to_above += @abs(p - y);
            }
            break :blk if (to_left < to_above) l else t;
        },
        12 => blk: {
            for (&o, a, b, c) |*v, x, y, z| v.* = std.math.clamp(x + y - z, 0, 255);
            break :blk pack(o);
        },
        13 => blk: {
            for (&o, channels(mean(l, t)), c) |*v, x, z| v.* = std.math.clamp(x + @divTrunc(x - z, 2), 0, 255);
            break :blk pack(o);
        },
        else => error.Invalid,
    };
}

fn signed(v: u32) i32 {
    return @as(i8, @bitCast(@as(u8, @truncate(v))));
}

/// The picture in `data`; everything in `a`, an arena.
pub fn read(a: Allocator, data: []const u8) Error!Picture {
    var b: Bits = .{ .data = data };
    if (try b.get(8) != 0x2f) return error.Invalid;
    const width: usize = 1 + try b.get(14);
    const height: usize = 1 + try b.get(14);
    if (try b.get(1) != 0 or try b.get(3) != 0) return error.Invalid;
    const Transform = struct { kind: u32, bits: usize = 0, image: []u32 = &.{} };
    var list: [4]Transform = undefined;
    var n: usize = 0;
    while (try b.get(1) == 1) {
        if (n == 4) return error.Invalid;
        list[n] = .{ .kind = try b.get(2) };
        for (list[0..n]) |t| if (t.kind == list[n].kind) return error.Invalid;
        switch (list[n].kind) {
            0, 1 => {
                const bits = 2 + try b.get(3);
                list[n].bits = bits;
                list[n].image = try readImage(a, &b, squares(width, bits), squares(height, bits), false);
            },
            2 => {},
            else => return error.Invalid,
        }
        n += 1;
    }
    const px = try readImage(a, &b, width, height, true);
    // Nothing after the picture but the last byte's own bits.
    if ((b.at + 7) / 8 != data.len) return error.Invalid;
    while (n > 0) {
        n -= 1;
        const t = list[n];
        for (px, 0..) |*p, i| {
            const x = i % width;
            const y = i / width;
            const e = if (t.kind == 2) 0 else t.image[(y >> @intCast(t.bits)) * squares(width, t.bits) + (x >> @intCast(t.bits))];
            var c = channels(p.*);
            switch (t.kind) {
                0 => {
                    const q = if (i == 0) 0xff000000 else if (y == 0) px[i - 1] else if (x == 0) px[i - width] else try predict(e >> 8 & 255, px[i - 1], px[i - width], px[i - width - 1], px[i - width + 1]);
                    for (&c, channels(q)) |*v, z| v.* += z;
                },
                1 => {
                    c[1] += signed(e) * signed(p.* >> 8) >> 5;
                    c[3] += signed(e >> 8) * signed(p.* >> 8) >> 5;
                    c[3] += signed(e >> 16) * signed(@intCast(c[1] & 255)) >> 5;
                },
                else => {
                    c[1] += c[2];
                    c[3] += c[2];
                },
            }
            p.* = pack(c);
        }
    }
    return .{ .width = width, .height = height, .pixels = px };
}
