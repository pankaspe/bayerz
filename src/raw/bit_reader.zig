//! Bit-level reading of compressed sensor data. One implementation for every format,
//! specialised at compile time by `Options`:
//!
//! - `order = .msb`: bits taken from the most significant end of each byte (JPEG, LJPEG,
//!   Olympus, Nikon, Canon); `.lsb`: from the least significant end (Panasonic, some Sony).
//! - `stuffing = .jpeg`: in entropy-coded JPEG data a 0xFF byte is followed by 0x00, which is
//!   dropped; 0xFF followed by anything else is a marker, where the data ends.
//!
//! Reading past the end never reads memory outside the input: missing bits read as zeros, and
//! `overrun()` reports whether any were consumed. Decoders check it (at the end of a row or of
//! the data), so a truncated file is an error, and the work done stays proportional to the
//! input: a hostile file cannot make a decoder spin on zeros forever.

const std = @import("std");

/// How bits are packed in the input.
pub const Options = struct {
    order: enum { msb, lsb },
    stuffing: enum { none, jpeg } = .none,
};

/// The most bits one `peek` or `read` may ask for.
pub const max_bits = 32;

/// A bit reader over a byte slice, specialised by `options`.
pub fn BitReader(comptime options: Options) type {
    if (options.stuffing == .jpeg and options.order != .msb) @compileError("JPEG stuffing implies MSB order");
    return struct {
        const Self = @This();

        /// The input.
        data: []const u8,
        /// Next byte of `data` to load into `cache`.
        pos: usize = 0,
        /// Up to 64 buffered bits: at the top (msb) or the bottom (lsb) of the word.
        cache: u64 = 0,
        /// Number of valid bits in `cache`.
        fill: u7 = 0,
        /// Zero bytes appended after the end of the data (or a JPEG marker).
        padding: u32 = 0,
        /// With JPEG stuffing: where the marker that ended the data is, if one did.
        marker_pos: ?usize = null,

        /// A reader at the start of `data`.
        pub fn init(data: []const u8) Self {
            return .{ .data = data };
        }

        /// The next `n` bits (1 to `max_bits`), without consuming them.
        pub inline fn peek(r: *Self, n: u6) u32 {
            std.debug.assert(n >= 1 and n <= max_bits);
            if (r.fill < n) r.refill();
            return switch (options.order) {
                .msb => @intCast(r.cache >> @intCast(@as(u7, 64) - n)),
                .lsb => @intCast(r.cache & ((@as(u64, 1) << n) - 1)),
            };
        }

        /// Consumes `n` bits (0 to `max_bits`), which a `peek` of at least `n` made available.
        pub inline fn skip(r: *Self, n: u6) void {
            std.debug.assert(n <= r.fill);
            switch (options.order) {
                .msb => r.cache <<= n,
                .lsb => r.cache >>= n,
            }
            r.fill -= n;
        }

        /// The next `n` bits (0 to `max_bits`), consumed.
        pub inline fn read(r: *Self, n: u6) u32 {
            if (n == 0) return 0;
            const v = r.peek(n);
            r.skip(n);
            return v;
        }

        /// Whether any padding bit (past the end of the data) has been consumed.
        pub inline fn overrun(r: Self) bool {
            return @as(u64, r.padding) * 8 > r.fill;
        }

        /// Discards the bits left in the current byte (after a restart marker, for example).
        pub fn alignToByte(r: *Self) void {
            r.skip(@intCast(r.fill % 8));
        }

        /// Loads bytes until at least 57 bits are buffered. Inline, so that the reader of a
        /// hot loop stays in registers; the rare byte-wise path is a call taking it by value.
        inline fn refill(r: *Self) void {
            if (r.pos + 8 <= r.data.len and (options.stuffing == .none or !hasFF(r.data[r.pos..][0..8]))) {
                // Fast path: one unaligned 8-byte load. Bits beyond the whole bytes taken are
                // ORed in early; the next refill ORs the same values again, which is harmless.
                const taken: u7 = (64 - r.fill) / 8;
                switch (options.order) {
                    .msb => {
                        const word = std.mem.readInt(u64, r.data[r.pos..][0..8], .big);
                        r.cache |= word >> @intCast(r.fill);
                    },
                    .lsb => {
                        const word = std.mem.readInt(u64, r.data[r.pos..][0..8], .little);
                        r.cache |= word << @intCast(r.fill);
                    },
                }
                r.pos += taken;
                r.fill += taken * 8;
                return;
            }
            // Fields one by one: the reader's address never leaves the caller.
            const next = refillBytes(r.data.ptr, r.data.len, r.pos, r.cache, r.fill, r.padding, r.marker_pos);
            r.pos = next.pos;
            r.cache = next.cache;
            r.fill = next.fill;
            r.padding = next.padding;
            r.marker_pos = next.marker_pos;
        }

        /// `refill` byte by byte: near the end of the data, or over a JPEG 0xFF.
        noinline fn refillBytes(ptr: [*]const u8, len: usize, pos: usize, cache: u64, fill: u7, padding: u32, marker_pos: ?usize) Self {
            var r: Self = .{ .data = ptr[0..len], .pos = pos, .cache = cache, .fill = fill, .padding = padding, .marker_pos = marker_pos };
            while (r.fill <= 56) r.pushByte(r.nextByte());
            return r;
        }

        fn pushByte(r: *Self, byte: u8) void {
            switch (options.order) {
                .msb => r.cache |= @as(u64, byte) << @intCast(56 - @as(u7, r.fill)),
                .lsb => r.cache |= @as(u64, byte) << @intCast(r.fill),
            }
            r.fill += 8;
        }

        fn nextByte(r: *Self) u8 {
            if (r.marker_pos != null or r.pos >= r.data.len) {
                r.padding +|= 1;
                return 0;
            }
            const byte = r.data[r.pos];
            if (options.stuffing == .jpeg and byte == 0xFF) {
                if (r.pos + 1 < r.data.len and r.data[r.pos + 1] == 0x00) {
                    r.pos += 2; // a stuffed 0xFF
                    return 0xFF;
                }
                r.marker_pos = r.pos; // a marker (or a lone 0xFF at the end): the data ends here
                r.padding +|= 1;
                return 0;
            }
            r.pos += 1;
            return byte;
        }
    };
}

/// Whether any of the 8 bytes is 0xFF (a stuffed byte or a marker), checked as one word.
inline fn hasFF(bytes: *const [8]u8) bool {
    const v = ~std.mem.readInt(u64, bytes, .little);
    return (v -% 0x0101010101010101) & ~v & 0x8080808080808080 != 0;
}

/// MSB-first, no stuffing.
pub const Msb = BitReader(.{ .order = .msb });
/// LSB-first, no stuffing.
pub const Lsb = BitReader(.{ .order = .lsb });
/// MSB-first with JPEG byte stuffing.
pub const Jpeg = BitReader(.{ .order = .msb, .stuffing = .jpeg });

const testing = std.testing;

test "msb: fields across byte boundaries" {
    // 1010_1100 0101_0011 1111_0000
    var r: Msb = .init(&.{ 0xAC, 0x53, 0xF0 });
    try testing.expectEqual(@as(u32, 0b101), r.read(3));
    try testing.expectEqual(@as(u32, 0b01100_0101), r.read(9));
    try testing.expectEqual(@as(u32, 0b0011_1111), r.read(8));
    try testing.expectEqual(@as(u32, 0), r.read(4));
    try testing.expect(!r.overrun());
    _ = r.read(1);
    try testing.expect(r.overrun());
}

test "lsb: fields across byte boundaries" {
    var r: Lsb = .init(&.{ 0xAC, 0x53 });
    try testing.expectEqual(@as(u32, 0b100), r.read(3)); // low bits of 0xAC first
    try testing.expectEqual(@as(u32, 0b10101), r.read(5));
    try testing.expectEqual(@as(u32, 0x53), r.read(8));
    try testing.expect(!r.overrun());
    _ = r.read(1);
    try testing.expect(r.overrun());
}

test "fast and slow refill agree, msb and lsb" {
    var bytes: [64]u8 = undefined;
    for (&bytes, 0..) |*b, i| b.* = @truncate(i *% 37 +% 11);
    inline for (.{ Msb, Lsb }) |R| {
        // Read the same stream with varied widths; compare against a bit-by-bit reference.
        var r: R = .init(&bytes);
        var ref: R = .init(&bytes);
        var width: u6 = 1;
        var total: usize = 0;
        while (total + width <= bytes.len * 8) : (width = width % 32 + 1) {
            const got = r.read(width);
            var want: u32 = 0;
            for (0..width) |i| {
                const bit = ref.read(1);
                want = if (R == Msb) (want << 1) | bit else want | (bit << @intCast(i));
            }
            try testing.expectEqual(want, got);
            total += width;
        }
        try testing.expect(!r.overrun());
    }
}

test "jpeg: stuffed 0xFF and markers" {
    // 0xFF 0x00 is the byte 0xFF; 0xFF 0xD9 (EOI) ends the data.
    var r: Jpeg = .init(&.{ 0x12, 0xFF, 0x00, 0x34, 0xFF, 0xD9, 0x56 });
    try testing.expectEqual(@as(u32, 0x12), r.read(8));
    try testing.expectEqual(@as(u32, 0xFF), r.read(8));
    try testing.expectEqual(@as(u32, 0x34), r.read(8));
    try testing.expect(!r.overrun());
    try testing.expectEqual(@as(?usize, 4), r.marker_pos);
    try testing.expectEqual(@as(u32, 0), r.read(8)); // the marker is not data
    try testing.expect(r.overrun());
}

test "jpeg: word-wide refills agree with the bytes unstuffed, then stop at a marker" {
    var prng: std.Random.DefaultPrng = .init(0xFF00);
    const random = prng.random();
    for (0..50) |_| {
        // Plain bytes with a stuffed 0xFF now and then, anywhere in an 8-byte window.
        var plain: [600]u8 = undefined;
        var stuffed: [1202]u8 = undefined;
        var n: usize = 0;
        for (&plain) |*b| {
            b.* = if (random.uintLessThan(u8, 16) == 0) 0xFF else random.uintLessThan(u8, 0xFF);
            stuffed[n] = b.*;
            n += 1;
            if (b.* == 0xFF) {
                stuffed[n] = 0x00;
                n += 1;
            }
        }
        stuffed[n..][0..2].* = .{ 0xFF, 0xD9 };
        var r: Jpeg = .init(stuffed[0 .. n + 2]);
        var ref: Msb = .init(&plain);
        var left: usize = plain.len * 8;
        while (left > 0) {
            const w: u6 = @intCast(@min(left, random.uintAtMost(u6, 31) + 1));
            try testing.expectEqual(ref.read(w), r.read(w));
            left -= w;
        }
        try testing.expect(!r.overrun());
        try testing.expectEqual(@as(u32, 0), r.read(8));
        try testing.expect(r.overrun());
        try testing.expectEqual(@as(?usize, n), r.marker_pos);
    }
}

test "jpeg: a lone 0xFF at the very end" {
    var r: Jpeg = .init(&.{ 0xAB, 0xFF });
    try testing.expectEqual(@as(u32, 0xAB), r.read(8));
    try testing.expect(!r.overrun());
    _ = r.read(8);
    try testing.expect(r.overrun());
}

test "empty input reads zeros and reports overrun" {
    var r: Msb = .init(&.{});
    try testing.expectEqual(@as(u32, 0), r.peek(32));
    try testing.expect(!r.overrun()); // peeking consumes nothing
    _ = r.read(1);
    try testing.expect(r.overrun());
}

test "alignToByte" {
    var r: Msb = .init(&.{ 0xF0, 0xAA });
    _ = r.read(3);
    r.alignToByte();
    try testing.expectEqual(@as(u32, 0xAA), r.read(8));
}

test "fuzz: any input, any widths, never out of bounds" {
    try @import("bz_core").testing.fuzzParser(struct {
        fn parse(_: std.mem.Allocator, bytes: []const u8) !void {
            if (bytes.len < 2) return;
            // Small inputs: many fast runs find more than few huge ones.
            const input = bytes[0..@min(bytes.len, 1024)];
            const widths = input[0..@min(input.len / 2, 64)];
            const data = input[widths.len..];
            inline for (.{ Msb, Lsb, Jpeg }) |R| {
                var r: R = .init(data);
                var steps: usize = 0;
                // At most (data + 1 word) bits are read: work stays proportional to the input.
                while (steps < data.len * 8 + 64) : (steps += 1) {
                    const w: u6 = @intCast(widths[steps % widths.len] % 32 + 1);
                    _ = r.read(w);
                    if (r.overrun()) break;
                }
            }
        }
    }.parse, &.{});
}
