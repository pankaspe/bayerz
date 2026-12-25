//! Samples told by their difference from the one two columns before (the same colour), each
//! difference as in lossless JPEG: a Huffman code that says how many bits follow, then the bits.
//! The first two samples of a row are told from the same ones two rows above. Pentax's compression,
//! with the code table in the file, and one of Samsung's, with a fixed one.

const std = @import("std");
const bit_reader = @import("bit_reader.zig");

/// Bits looked up at once; no code is longer.
const look_bits = 14;
/// The most bits a difference may have.
pub const max_size = 15;

const Look = packed struct(u32) {
    /// Bits taken by the code and the difference, when all within `look_bits`; 0 otherwise.
    whole: u8 = 0,
    /// The difference, when `whole` is not 0; its size otherwise.
    value: i16 = 0,
    /// Bits of the code alone; 0 where no code leads.
    code: u8 = 0,
};

pub const Table = struct {
    looks: [1 << look_bits]Look = @splat(.{}),

    /// Gives the `length` bits (1 to `look_bits`) of `code` to differences of `size` bits (at most
    /// `max_size`). False when another code has taken them.
    pub fn add(t: *Table, code: u32, length: u5, size: u5) bool {
        std.debug.assert(length >= 1 and length <= look_bits and size <= max_size and code >> length == 0);
        const n = @as(usize, 1) << @intCast(look_bits - length);
        const place = t.looks[code * n ..][0..n];
        for (place) |l| if (l.code != 0) return false;
        for (place, 0..) |*o, i| {
            o.* = if (length + size <= look_bits) .{
                .whole = length + size,
                .value = @intCast(difference(size, @intCast(i >> @intCast(look_bits - length - size)))),
                .code = length,
            } else .{ .value = size, .code = length };
        }
        return true;
    }
};

/// The difference of `size` bits written as `bits`.
inline fn difference(size: u5, bits: u32) i32 {
    if (size == 0) return 0;
    const v: i32 = @intCast(bits);
    return if (v >> (size - 1) != 0) v else v - (@as(i32, 1) << size) + 1;
}

/// Decodes rows of `width` samples of `bits` bits into `out`.
pub fn decode(t: *const Table, data: []const u8, width: usize, bits: u5, out: []u16) error{Corrupt}!void {
    var r: bit_reader.Msb = .init(data);
    var first: [2][2]i32 = @splat(@splat(0));
    for (0..out.len / width) |y| {
        const up = &first[y % 2];
        var left: [2]i32 = up.*;
        for (out[y * width ..][0..width], 0..) |*o, x| {
            const v = left[x % 2] + try next(t, &r);
            left[x % 2] = v;
            if (x < 2) up[x] = v;
            // Below zero or past the bits.
            if (v >> bits != 0) return error.Corrupt;
            o.* = @intCast(v);
        }
        if (r.overrun()) return error.Corrupt;
    }
}

inline fn next(t: *const Table, r: *bit_reader.Msb) error{Corrupt}!i32 {
    const l = t.looks[r.peek(look_bits)];
    if (l.whole != 0) {
        r.skip(@intCast(l.whole));
        return l.value;
    }
    if (l.code == 0) return error.Corrupt;
    r.skip(@intCast(l.code));
    const size: u5 = @intCast(l.value);
    return difference(size, r.read(size));
}
