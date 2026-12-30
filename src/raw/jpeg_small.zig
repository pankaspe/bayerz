//! Reads a baseline JPEG at an eighth of its size: each 8 × 8 block becomes one pixel, its
//! mean, which is the block's DC coefficient, so no inverse transform is done; the other
//! coefficients are decoded only to be skipped. Enough to measure a camera's colours.
//!
//! Huffman-coded, 8-bit, one scan holding every component (grey, YCbCr, or RGB when an Adobe
//! marker says so), any sampling factors from 1 to 4, restart intervals. Progressive,
//! arithmetic-coded, lossless and 12-bit files are refused. The bytes are untrusted: every
//! length, table and code is checked, and a size is refused before anything is allocated for it.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Error = error{
    /// Not a JPEG, or damaged.
    InvalidData,
    /// A JPEG of a kind not read here (progressive, 12-bit, four components, too large).
    Unsupported,
} || Allocator.Error;

/// A picture read small: RGB, three bytes a pixel, row after row.
pub const Small = struct {
    width: u32,
    height: u32,
    pixels: []u8,

    pub fn deinit(s: *Small, gpa: Allocator) void {
        gpa.free(s.pixels);
        s.* = undefined;
    }
};

/// Most pixels of a small picture: an original of some 268 megapixels.
pub const max_pixels: u64 = 1 << 22;

/// `bytes` read at an eighth of their size (each side rounded up).
pub fn decode(gpa: Allocator, bytes: []const u8) Error!Small {
    var r: Reader = .{ .bytes = bytes };
    return r.read(gpa);
}

const max_components = 3;

const Component = struct {
    id: u8,
    h: u8,
    v: u8,
    quant: u8,
    dc_table: u8 = 0,
    ac_table: u8 = 0,
    /// Each block's mean, 0-255, over the whole padded grid of this component.
    plane: []u8 = &.{},
    /// Blocks in a row of `plane`.
    stride: usize = 0,
    pred: i32 = 0,
};

const Reader = struct {
    bytes: []const u8,
    pos: usize = 0,
    /// The first coefficient of each quantization table, null until defined.
    quant: [4]?u16 = @splat(null),
    dc: [4]?Huffman = @splat(null),
    ac: [4]?Huffman = @splat(null),
    restart: u16 = 0,
    /// An Adobe marker's transform: 0 says three components are RGB.
    adobe_transform: ?u8 = null,
    width: u32 = 0,
    height: u32 = 0,
    components: [max_components]Component = undefined,
    count: u8 = 0,

    fn byte(r: *Reader) Error!u8 {
        if (r.pos >= r.bytes.len) return error.InvalidData;
        defer r.pos += 1;
        return r.bytes[r.pos];
    }

    fn word(r: *Reader) Error!u16 {
        const hi = try r.byte();
        return @as(u16, hi) << 8 | try r.byte();
    }

    /// The body of the segment starting at `pos` (its length read and checked).
    fn segment(r: *Reader) Error![]const u8 {
        const len = try r.word();
        if (len < 2 or len - 2 > r.bytes.len - r.pos) return error.InvalidData;
        defer r.pos += len - 2;
        return r.bytes[r.pos..][0 .. len - 2];
    }

    fn read(r: *Reader, gpa: Allocator) Error!Small {
        if (r.bytes.len < 4 or r.bytes[0] != 0xff or r.bytes[1] != 0xd8) return error.InvalidData;
        r.pos = 2;
        defer for (r.components[0..r.count]) |c| gpa.free(c.plane);
        while (true) {
            if (try r.byte() != 0xff) return error.InvalidData;
            var m = try r.byte();
            while (m == 0xff) m = try r.byte();
            switch (m) {
                0xc0, 0xc1 => try r.frame(try r.segment()),
                0xc2, 0xc3, 0xc5...0xc7, 0xc9...0xcb, 0xcd...0xcf => return error.Unsupported,
                0xc4 => try r.tables(try r.segment()),
                0xdb => try r.quantization(try r.segment()),
                0xdd => {
                    const s = try r.segment();
                    if (s.len != 2) return error.InvalidData;
                    r.restart = std.mem.readInt(u16, s[0..2], .big);
                },
                0xee => r.adobe(try r.segment()),
                0xda => {
                    try r.scan(gpa, try r.segment());
                    return r.picture(gpa);
                },
                0xd9, 0xd8, 0xd0...0xd7, 0x01, 0x00 => return error.InvalidData,
                else => _ = try r.segment(),
            }
        }
    }

    fn frame(r: *Reader, s: []const u8) Error!void {
        if (r.count != 0) return error.InvalidData;
        if (s.len < 6) return error.InvalidData;
        if (s[0] != 8) return error.Unsupported;
        const height = std.mem.readInt(u16, s[1..3], .big);
        const width = std.mem.readInt(u16, s[3..5], .big);
        const n = s[5];
        if (width == 0) return error.InvalidData;
        // A height given later (DNL) is not read here.
        if (height == 0) return error.Unsupported;
        if (n == 0) return error.InvalidData;
        if (n == 2 or n > max_components) return error.Unsupported;
        if (s.len != 6 + 3 * @as(usize, n)) return error.InvalidData;
        for (0..n) |i| {
            const c = s[6 + 3 * i ..][0..3];
            const h = c[1] >> 4;
            const v = c[1] & 15;
            if (h < 1 or h > 4 or v < 1 or v > 4 or c[2] > 3) return error.InvalidData;
            for (r.components[0..i]) |o| if (o.id == c[0]) return error.InvalidData;
            r.components[i] = .{ .id = c[0], .h = h, .v = v, .quant = c[2] };
        }
        const small = (@as(u64, width) + 7) / 8 * ((@as(u64, height) + 7) / 8);
        if (small > max_pixels) return error.Unsupported;
        r.width = width;
        r.height = height;
        r.count = n;
        // One component is coded block by block whatever its factors say.
        if (n == 1) {
            r.components[0].h = 1;
            r.components[0].v = 1;
        }
    }

    fn quantization(r: *Reader, s: []const u8) Error!void {
        var i: usize = 0;
        while (i < s.len) {
            const pq = s[i] >> 4;
            const tq = s[i] & 15;
            if (pq > 1 or tq > 3) return error.InvalidData;
            const size: usize = if (pq == 0) 64 else 128;
            if (s.len - i - 1 < size) return error.InvalidData;
            const first: u16 = if (pq == 0) s[i + 1] else std.mem.readInt(u16, s[i + 1 ..][0..2], .big);
            if (first == 0) return error.InvalidData;
            r.quant[tq] = first;
            i += 1 + size;
        }
    }

    fn tables(r: *Reader, s: []const u8) Error!void {
        var i: usize = 0;
        while (i < s.len) {
            if (s.len - i < 17) return error.InvalidData;
            const tc = s[i] >> 4;
            const th = s[i] & 15;
            if (tc > 1 or th > 3) return error.InvalidData;
            const counts = s[i + 1 ..][0..16];
            var total: usize = 0;
            for (counts) |c| total += c;
            if (total > 256 or s.len - i - 17 < total) return error.InvalidData;
            const h = try Huffman.init(counts, s[i + 17 ..][0..total]);
            if (tc == 0) r.dc[th] = h else r.ac[th] = h;
            i += 17 + total;
        }
    }

    fn adobe(r: *Reader, s: []const u8) void {
        if (s.len >= 12 and std.mem.eql(u8, s[0..5], "Adobe")) r.adobe_transform = s[11];
    }

    fn scan(r: *Reader, gpa: Allocator, s: []const u8) Error!void {
        if (r.count == 0) return error.InvalidData;
        if (s.len < 1) return error.InvalidData;
        const n = s[0];
        // Every component in the one scan: a file in several scans is not read here.
        if (n != r.count) return error.Unsupported;
        if (s.len != 4 + 2 * @as(usize, n)) return error.InvalidData;
        var order: [max_components]u8 = undefined;
        for (0..n) |i| {
            const id = s[1 + 2 * i];
            const t = s[2 + 2 * i];
            const k = for (r.components[0..r.count], 0..) |c, j| {
                if (c.id == id) break j;
            } else return error.InvalidData;
            for (order[0..i]) |o| if (o == k) return error.InvalidData;
            order[i] = @intCast(k);
            const c = &r.components[k];
            c.dc_table = t >> 4;
            c.ac_table = t & 15;
            if (c.dc_table > 3 or c.ac_table > 3) return error.InvalidData;
            if (r.dc[c.dc_table] == null or r.ac[c.ac_table] == null or r.quant[c.quant] == null) return error.InvalidData;
        }
        const tail = s[1 + 2 * @as(usize, n) ..];
        if (tail[0] != 0 or tail[1] != 63 or tail[2] != 0) return error.InvalidData;

        var hmax: usize = 1;
        var vmax: usize = 1;
        for (r.components[0..r.count]) |c| {
            hmax = @max(hmax, c.h);
            vmax = @max(vmax, c.v);
        }
        const mcux = (@as(usize, r.width) + 8 * hmax - 1) / (8 * hmax);
        const mcuy = (@as(usize, r.height) + 8 * vmax - 1) / (8 * vmax);
        // Every plane's blocks: within a small multiple of the picture's.
        for (r.components[0..r.count]) |*c| {
            c.stride = mcux * c.h;
            c.plane = try gpa.alloc(u8, c.stride * mcuy * c.v);
        }

        var bits: Bits = .{ .bytes = r.bytes, .pos = r.pos };
        var next_restart: u3 = 0;
        var left = r.restart;
        for (0..mcuy) |my| for (0..mcux) |mx| {
            if (r.restart != 0) {
                if (left == 0) {
                    try bits.restart(next_restart);
                    next_restart +%= 1;
                    for (r.components[0..r.count]) |*c| c.pred = 0;
                    left = r.restart;
                }
                left -= 1;
            }
            for (order[0..n]) |k| {
                const c = &r.components[k];
                const dc = &r.dc[c.dc_table].?;
                const ac = &r.ac[c.ac_table].?;
                const q: i32 = r.quant[c.quant].?;
                for (0..c.v) |by| for (0..c.h) |bx| {
                    const diff = try block(&bits, dc, ac);
                    c.pred = std.math.add(i32, c.pred, diff) catch return error.InvalidData;
                    // The mean is the coefficient over 8, around 128.
                    const mean = @divFloor(@as(i64, c.pred) * q + 4, 8) + 128;
                    c.plane[(my * c.v + by) * c.stride + mx * c.h + bx] = @intCast(std.math.clamp(mean, 0, 255));
                };
            }
        };
        r.pos = bits.pos;
    }

    fn picture(r: *Reader, gpa: Allocator) Error!Small {
        const w: usize = (r.width + 7) / 8;
        const h: usize = (r.height + 7) / 8;
        const out = try gpa.alloc(u8, w * h * 3);
        var hmax: usize = 1;
        var vmax: usize = 1;
        for (r.components[0..r.count]) |c| {
            hmax = @max(hmax, c.h);
            vmax = @max(vmax, c.v);
        }
        const rgb = r.count == 3 and r.adobe_transform == @as(u8, 0);
        for (0..h) |y| for (0..w) |x| {
            var s: [max_components]f32 = undefined;
            for (r.components[0..r.count], 0..) |c, i| {
                const cx = x * c.h / hmax;
                const cy = y * c.v / vmax;
                s[i] = @floatFromInt(c.plane[cy * c.stride + cx]);
            }
            const o = out[(y * w + x) * 3 ..][0..3];
            if (r.count == 1) {
                @memset(o, @intFromFloat(s[0]));
            } else if (rgb) {
                for (o, s) |*d, v| d.* = @intFromFloat(v);
            } else {
                const cb = s[1] - 128;
                const cr = s[2] - 128;
                const v = [3]f32{ s[0] + 1.402 * cr, s[0] - 0.344136 * cb - 0.714136 * cr, s[0] + 1.772 * cb };
                for (o, v) |*d, e| d.* = @intFromFloat(std.math.clamp(@round(e), 0, 255));
            }
        };
        return .{ .width = @intCast(w), .height = @intCast(h), .pixels = out };
    }
};

/// One block's DC difference; its other coefficients read past.
fn block(bits: *Bits, dc: *const Huffman, ac: *const Huffman) Error!i32 {
    const s = try dc.decode(bits);
    if (s > 11) return error.InvalidData;
    const diff = extend(bits.get(@intCast(s)), @intCast(s));
    var k: usize = 1;
    while (k < 64) {
        const rs = try ac.decode(bits);
        const run = rs >> 4;
        const size: u4 = @intCast(rs & 15);
        if (size == 0) {
            if (run != 15) break;
            k += 16;
            continue;
        }
        k += run;
        bits.skip(size);
        k += 1;
    }
    if (k > 64) return error.InvalidData;
    return diff;
}

/// A coefficient's value from its `s` extra bits `v`.
pub fn extend(v: u32, s: u5) i32 {
    if (s == 0) return 0;
    const half = @as(u32, 1) << (s - 1);
    return if (v >= half) @intCast(v) else @as(i32, @intCast(v)) - @as(i32, @intCast((half << 1) - 1));
}

/// The entropy-coded bits, their stuffed bytes undone. At a marker, zeros follow (as libjpeg
/// reads a damaged file): the scan ends where the blocks do.
pub const Bits = struct {
    bytes: []const u8,
    pos: usize,
    acc: u64 = 0,
    /// Bits in `acc`, from its top.
    n: u7 = 0,
    at_marker: bool = false,
    /// Zeros put in `acc` past the last bits there were.
    padded: u32 = 0,

    fn fill(b: *Bits) void {
        if (b.pos + 8 <= b.bytes.len and !b.at_marker) {
            const v = std.mem.readInt(u64, b.bytes[b.pos..][0..8], .big);
            // No byte of 0xFF among them (a zero byte in the complement): as they are.
            const c = ~v;
            if ((c -% 0x0101010101010101) & ~c & 0x8080808080808080 == 0) {
                const take: u7 = (64 - b.n) / 8;
                if (take == 0) return;
                const kept = v >> @intCast(64 - 8 * take) << @intCast(64 - 8 * take);
                b.acc |= std.math.shr(u64, kept, b.n);
                b.n += 8 * take;
                b.pos += take;
                return;
            }
        }
        while (b.n <= 56) {
            var v: u8 = 0;
            if (!b.at_marker) {
                if (b.pos >= b.bytes.len) {
                    b.at_marker = true;
                } else if (b.bytes[b.pos] != 0xff) {
                    v = b.bytes[b.pos];
                    b.pos += 1;
                } else if (b.pos + 1 < b.bytes.len and b.bytes[b.pos + 1] == 0) {
                    v = 0xff;
                    b.pos += 2;
                } else b.at_marker = true;
            }
            if (b.at_marker) b.padded +|= 8;
            b.acc |= @as(u64, v) << @intCast(56 - b.n);
            b.n += 8;
        }
    }

    pub fn peek(b: *Bits, k: u5) u32 {
        if (b.n < k) b.fill();
        if (k == 0) return 0;
        return @intCast(b.acc >> @intCast(64 - @as(u7, k)));
    }

    pub fn skip(b: *Bits, k: u5) void {
        if (b.n < k) b.fill();
        b.acc = std.math.shl(u64, b.acc, k);
        b.n -= k;
    }

    pub fn get(b: *Bits, k: u5) u32 {
        const v = b.peek(k);
        b.skip(k);
        return v;
    }

    /// Whether bits were read that the file does not have.
    pub fn ended(b: *const Bits) bool {
        return b.padded > b.n;
    }

    /// To the restart marker `m` in a file that may be damaged, whatever lies before it skipped;
    /// false when it is lost: the next one is left for its own turn (as libjpeg does).
    pub fn resync(b: *Bits, m: u3) bool {
        b.acc = 0;
        b.n = 0;
        b.padded = 0;
        b.at_marker = true;
        while (b.pos + 1 < b.bytes.len) {
            const code = b.bytes[b.pos + 1];
            if (b.bytes[b.pos] != 0xff or code == 0 or code == 0xff) {
                b.pos += 1;
                continue;
            }
            if (code < 0xd0 or code > 0xd7) return false;
            switch (@as(u3, @intCast(code - 0xd0)) -% m) {
                // One of those to come.
                1, 2 => return false,
                // One already due.
                6, 7 => b.pos += 2,
                else => {
                    b.pos += 2;
                    b.at_marker = false;
                    return true;
                },
            }
        }
        return false;
    }

    /// Past restart marker `m`, the bits before it dropped.
    pub fn restart(b: *Bits, m: u3) Error!void {
        b.acc = 0;
        b.n = 0;
        b.padded = 0;
        // Fill bytes before a marker are allowed.
        while (b.pos + 1 < b.bytes.len and b.bytes[b.pos] == 0xff and b.bytes[b.pos + 1] == 0xff) b.pos += 1;
        if (b.pos + 1 >= b.bytes.len or b.bytes[b.pos] != 0xff or b.bytes[b.pos + 1] != 0xd0 + @as(u8, m)) return error.InvalidData;
        b.pos += 2;
        b.at_marker = false;
    }
};

/// A Huffman table: codes of up to 9 bits looked up at once, longer ones by length.
pub const Huffman = struct {
    const fast_bits = 9;
    /// By the next `fast_bits` bits: the code's length (0: longer) and its value.
    fast: [1 << fast_bits]struct { len: u8, value: u8 },
    /// For each length, the largest code (exclusive bound: −1 when none) and where its values start.
    max_code: [17]i32,
    offset: [17]i32,
    values: [256]u8,

    pub fn init(counts: *const [16]u8, values: []const u8) Error!Huffman {
        var h: Huffman = .{ .fast = @splat(.{ .len = 0, .value = 0 }), .max_code = @splat(-1), .offset = @splat(0), .values = @splat(0) };
        @memcpy(h.values[0..values.len], values);
        var code: u32 = 0;
        var k: usize = 0;
        for (counts, 1..) |count, len| {
            h.offset[len] = @as(i32, @intCast(k)) - @as(i32, @intCast(code));
            for (0..count) |_| {
                // Codes of a length must fit in it.
                if (code >= (@as(u32, 1) << @intCast(len))) return error.InvalidData;
                if (len <= fast_bits) {
                    const shift: u4 = @intCast(fast_bits - len);
                    const first = code << shift;
                    for (first..first + (@as(u32, 1) << shift)) |i| h.fast[i] = .{ .len = @intCast(len), .value = values[k] };
                }
                code += 1;
                k += 1;
            }
            h.max_code[len] = if (count > 0) @intCast(code) else -1;
            code <<= 1;
        }
        return h;
    }

    pub inline fn decode(h: *const Huffman, b: *Bits) Error!u8 {
        const f = h.fast[b.peek(fast_bits)];
        if (f.len != 0) {
            b.skip(@intCast(f.len));
            return f.value;
        }
        const bits = b.peek(16);
        for (fast_bits + 1..17) |len| {
            const code: i32 = @intCast(bits >> @intCast(16 - len));
            if (code < h.max_code[len]) {
                b.skip(@intCast(len));
                return h.values[@intCast(code + h.offset[len])];
            }
        }
        return error.InvalidData;
    }
};

test {
    _ = @import("tests/jpeg_small_test.zig");
}
