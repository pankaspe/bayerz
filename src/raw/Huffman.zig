//! Canonical Huffman decoding as defined by JPEG (ITU T.81 Annex C and F.2.2.3), the scheme of
//! lossless JPEG and of several raw formats.
//!
//! A table comes from untrusted data: 16 counts (codes of length 1 to 16) and the symbols in
//! code order. `init` rejects tables whose codes do not fit. Decoding uses a direct lookup on
//! the next `fast_bits` bits, which resolves most codes in one step; longer codes fall back to
//! the per-length search of the standard. No allocation.

const std = @import("std");
const Huffman = @This();

/// Codes up to this length are decoded with one table lookup.
pub const fast_bits = 11;

const DiffEntry = packed struct(u32) {
    /// Code length plus extra bits; 0 when they do not fit (or not a code).
    length: u8,
    diff: i24,
};

const FastEntry = packed struct(u16) {
    /// Code length; 0 when the code is longer than `fast_bits` (or not a code).
    length: u8,
    symbol: u8,
};

fast: [1 << fast_bits]FastEntry,
/// For lossless JPEG differences: when a code and its extra bits fit in `fast_bits`, the
/// difference and the bits they take, in one lookup; length 0 otherwise.
fast_diff: [1 << fast_bits]DiffEntry,
/// Per length 1..16: the largest code of that length, or -1 when there is none.
max_code: [17]i32,
/// Per length: index into `symbols` of the first code of that length, minus that code.
offset: [17]i32,
symbols: [256]u8,

/// Why a table is refused.
pub const TableError = error{InvalidHuffmanTable};
/// Why decoding failed.
pub const DecodeError = error{InvalidHuffmanCode};

/// A table from JPEG DHT data: `counts[i]` codes of length `i + 1`, then `symbols` in order.
pub fn init(counts: *const [16]u8, symbols: []const u8) TableError!Huffman {
    var total: usize = 0;
    for (counts) |c| total += c;
    if (total == 0 or total > 256 or total != symbols.len) return error.InvalidHuffmanTable;

    var h: Huffman = .{
        .fast = @splat(.{ .length = 0, .symbol = 0 }),
        .fast_diff = @splat(.{ .length = 0, .diff = 0 }),
        .max_code = @splat(-1),
        .offset = @splat(0),
        .symbols = @splat(0),
    };
    @memcpy(h.symbols[0..symbols.len], symbols);

    // Canonical codes (Annex C): consecutive within a length, doubled between lengths.
    var code: u32 = 0;
    var index: usize = 0;
    for (1..17) |length| {
        const count = counts[length - 1];
        if (count != 0) {
            // The codes of this length must fit in `length` bits.
            if (code + count > (@as(u32, 1) << @intCast(length))) return error.InvalidHuffmanTable;
            h.offset[length] = @as(i32, @intCast(index)) - @as(i32, @intCast(code));
            h.max_code[length] = @intCast(code + count - 1);
            if (length <= fast_bits) {
                for (0..count) |i| {
                    const c = code + @as(u32, @intCast(i));
                    // Every fast index whose top `length` bits are this code.
                    const shift: u5 = @intCast(fast_bits - length);
                    const first = c << shift;
                    const entry: FastEntry = .{ .length = @intCast(length), .symbol = symbols[index + i] };
                    @memset(h.fast[first..][0 .. @as(u32, 1) << shift], entry);
                    // Code and extra bits within the lookup: the whole difference at once.
                    const size = entry.symbol;
                    if (size <= 15 and length + size <= fast_bits) {
                        for (first..first + (@as(u32, 1) << shift)) |at| {
                            const extra: u32 = if (size == 0) 0 else @intCast((at >> @intCast(fast_bits - length - size)) & ((@as(u32, 1) << @intCast(size)) - 1));
                            h.fast_diff[at] = .{
                                .length = @intCast(length + size),
                                .diff = if (size == 0) 0 else @intCast(extend(extra, @intCast(size))),
                            };
                        }
                    }
                }
            }
            code += count;
            index += count;
        }
        code <<= 1;
    }
    return h;
}

/// The next symbol from `reader` (a `bit_reader.BitReader` with MSB order).
pub inline fn decode(h: *const Huffman, reader: anytype) DecodeError!u8 {
    const entry = h.fast[reader.peek(fast_bits)];
    if (entry.length != 0) {
        reader.skip(@intCast(entry.length));
        return entry.symbol;
    }
    // The reader stays with the caller (in registers): the long search sees only its bits.
    const long = h.decodeLong(reader.peek(16)) orelse return error.InvalidHuffmanCode;
    reader.skip(@intCast(long.length));
    return long.symbol;
}

/// The code longer than `fast_bits` at the top of 16 `bits`, if any.
fn decodeLong(h: *const Huffman, bits: u32) ?FastEntry {
    inline for (fast_bits + 1..17) |length| {
        const code: i32 = @intCast(bits >> (16 - length));
        if (code <= h.max_code[length]) {
            // code <= max_code implies the index is within the symbols given to `init`.
            return .{ .length = length, .symbol = h.symbols[@intCast(code + h.offset[length])] };
        }
    }
    return null;
}

/// The next difference value of lossless JPEG (and formats built on it): a Huffman symbol
/// giving the bit length `s`, then `s` bits, sign-extended as in T.81 F.2.2.1. Length 16 means
/// 32768 with no extra bits (T.81 H.1.2.2).
pub inline fn decodeDiff(h: *const Huffman, reader: anytype) DecodeError!i32 {
    const quick = h.fast_diff[reader.peek(fast_bits)];
    if (quick.length != 0) {
        reader.skip(@intCast(quick.length));
        return quick.diff;
    }
    const s = try h.decode(reader);
    return switch (s) {
        0 => 0,
        1...15 => extend(reader.read(@intCast(s)), @intCast(s)),
        16 => 32768,
        else => error.InvalidHuffmanCode,
    };
}

/// Sign extension of a `length`-bit value (T.81 F.2.2.1 "EXTEND"): values with the top bit
/// clear are negative.
pub inline fn extend(value: u32, length: u5) i32 {
    std.debug.assert(length >= 1 and length <= 16);
    const v: i32 = @intCast(value);
    const half: i32 = @as(i32, 1) << (length - 1);
    return if (v < half) v - (@as(i32, 1) << length) + 1 else v;
}

// --- Tests ---------------------------------------------------------------------------------

const testing = std.testing;
const bit_reader = @import("bit_reader.zig");

/// T.81 Table K.3: luminance DC differences.
const k3_counts = [16]u8{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0 };
const k3_symbols = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };

/// Writes MSB-first bits, for building test streams.
const BitWriter = struct {
    bytes: [4096]u8 = @splat(0),
    bit: usize = 0,

    fn write(w: *BitWriter, value: u32, length: u5) void {
        var i: u5 = length;
        while (i > 0) {
            i -= 1;
            if ((value >> i) & 1 == 1) w.bytes[w.bit / 8] |= @as(u8, 0x80) >> @intCast(w.bit % 8);
            w.bit += 1;
        }
    }

    fn written(w: *const BitWriter) []const u8 {
        return w.bytes[0 .. (w.bit + 7) / 8];
    }
};

const Code = struct { code: u32, length: u5 };

/// The canonical code of every symbol, computed independently of `init` (Annex C, figure C.1–C.2).
fn canonicalCodes(counts: *const [16]u8, symbols: []const u8) [256]Code {
    var out: [256]Code = undefined;
    var code: u32 = 0;
    var k: usize = 0;
    for (counts, 1..) |count, length| {
        for (0..count) |_| {
            out[symbols[k]] = .{ .code = code, .length = @intCast(length) };
            code += 1;
            k += 1;
        }
        code <<= 1;
    }
    return out;
}

test "T.81 table K.3 decodes its known codes" {
    const h = try init(&k3_counts, &k3_symbols);
    // 00 → 0, 010 → 1, 110 → 5, 1110 → 6, 111111110 → 11, padded with 1s.
    var w: BitWriter = .{};
    w.write(0b00, 2);
    w.write(0b010, 3);
    w.write(0b110, 3);
    w.write(0b1110, 4);
    w.write(0b111111110, 9);
    var r: bit_reader.Msb = .init(w.written());
    for ([_]u8{ 0, 1, 5, 6, 11 }) |want| try testing.expectEqual(want, try h.decode(&r));
}

test "codes longer than fast_bits use the slow path" {
    // One code of each length 1..15, two of length 16: the 16-bit codes are 1…10 and 1…11.
    var counts: [16]u8 = @splat(1);
    counts[15] = 2;
    var symbols: [17]u8 = undefined;
    for (&symbols, 0..) |*s, i| s.* = @intCast(100 + i);
    const h = try init(&counts, &symbols);
    const codes = canonicalCodes(&counts, &symbols);

    var w: BitWriter = .{};
    const sequence = [_]u8{ 116, 100, 115, 112, 101, 116, 110 };
    for (sequence) |s| w.write(codes[s].code, codes[s].length);
    var r: bit_reader.Msb = .init(w.written());
    for (sequence) |want| try testing.expectEqual(want, try h.decode(&r));
    try testing.expect(!r.overrun());
}

test "round trip: random tables and random symbols" {
    var prng: std.Random.DefaultPrng = .init(0xBA7E2);
    const random = prng.random();
    for (0..200) |_| {
        // A random valid table: fill lengths while code space remains (Kraft).
        var counts: [16]u8 = @splat(0);
        var space: u32 = 1; // free codes at the current length
        var total: usize = 0;
        for (0..16) |l| {
            space *= 2;
            const room: u32 = @min(space, 256 - total);
            const c: u32 = if (l == 15) room else random.uintAtMost(u32, room);
            counts[l] = @intCast(@min(c, 255));
            space -= counts[l];
            total += counts[l];
        }
        if (total == 0) continue;
        var symbols: [256]u8 = undefined;
        for (symbols[0..total], 0..) |*s, i| s.* = @intCast(i);
        random.shuffle(u8, symbols[0..total]);

        const h = try init(&counts, symbols[0..total]);
        const codes = canonicalCodes(&counts, symbols[0..total]);
        var w: BitWriter = .{};
        var sequence: [64]u8 = undefined;
        for (&sequence) |*s| {
            s.* = symbols[random.uintLessThan(usize, total)];
            w.write(codes[s.*].code, codes[s.*].length);
        }
        var r: bit_reader.Msb = .init(w.written());
        for (sequence) |want| try testing.expectEqual(want, try h.decode(&r));
        try testing.expect(!r.overrun());
    }
}

test "invalid tables are refused" {
    var counts: [16]u8 = @splat(0);
    counts[0] = 3; // three 1-bit codes cannot exist
    try testing.expectError(error.InvalidHuffmanTable, init(&counts, &.{ 1, 2, 3 }));
    try testing.expectError(error.InvalidHuffmanTable, init(&k3_counts, k3_symbols[0..11])); // count mismatch
    try testing.expectError(error.InvalidHuffmanTable, init(&@as([16]u8, @splat(0)), &.{}));
    var many: [16]u8 = @splat(0);
    many[15] = 255;
    many[14] = 2; // 257 symbols
    var symbols: [257]u8 = @splat(0);
    try testing.expectError(error.InvalidHuffmanTable, init(&many, &symbols));
}

test "a code that is not in the table is an error" {
    var counts: [16]u8 = @splat(0);
    counts[1] = 1; // one code: 00
    const h = try init(&counts, &.{7});
    var r: bit_reader.Msb = .init(&.{ 0xFF, 0xFF, 0xFF });
    try testing.expectError(error.InvalidHuffmanCode, h.decode(&r));
}

test extend {
    try testing.expectEqual(@as(i32, -1), extend(0, 1));
    try testing.expectEqual(@as(i32, 1), extend(1, 1));
    try testing.expectEqual(@as(i32, -7), extend(0, 3));
    try testing.expectEqual(@as(i32, -4), extend(3, 3));
    try testing.expectEqual(@as(i32, 4), extend(4, 3));
    try testing.expectEqual(@as(i32, 7), extend(7, 3));
    try testing.expectEqual(@as(i32, -65535), extend(0, 16));
    try testing.expectEqual(@as(i32, 65535), extend(65535, 16));
}

test decodeDiff {
    const h = try init(&k3_counts, &k3_symbols);
    var w: BitWriter = .{};
    w.write(0b00, 2); // s = 0 → 0
    w.write(0b100, 3); // s = 3 ...
    w.write(0b010, 3); // ... bits 010 → -5
    w.write(0b011, 3); // s = 2 ...
    w.write(0b11, 2); // ... bits 11 → 3
    var r: bit_reader.Msb = .init(w.written());
    try testing.expectEqual(@as(i32, 0), try h.decodeDiff(&r));
    try testing.expectEqual(@as(i32, -5), try h.decodeDiff(&r));
    try testing.expectEqual(@as(i32, 3), try h.decodeDiff(&r));
}

test "fuzz: tables and streams from untrusted bytes" {
    try @import("bz_core").testing.fuzzParser(struct {
        fn parse(_: std.mem.Allocator, bytes: []const u8) !void {
            if (bytes.len < 16) return;
            const counts = bytes[0..16];
            var total: usize = 0;
            for (counts) |c| total += c;
            if (bytes.len < 16 + total) return;
            const h = try init(counts, bytes[16..][0..total]);
            const stream = bytes[16 + total ..];
            var r: bit_reader.Jpeg = .init(stream[0..@min(stream.len, 1024)]);
            while (!r.overrun()) _ = try h.decodeDiff(&r);
        }
    }.parse, &.{});
}
