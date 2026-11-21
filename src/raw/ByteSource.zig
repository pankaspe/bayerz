//! A bounded, read-only view of a file's bytes. Every read is range-checked without
//! overflow: reading outside the file is an error, never undefined behaviour. Offsets are
//! u64, as in the file formats, so a hostile 64-bit offset is rejected, not truncated.

const std = @import("std");
const Endian = std.builtin.Endian;
const PagedFile = @import("PagedFile.zig");
const ByteSource = @This();

/// The bytes: all of them, or, with a pager, a region the pager fills on demand.
bytes: []const u8,
/// Reads the bytes a slice covers before it is returned; null when they are all in memory.
pager: ?*PagedFile = null,

pub const Error = error{
    /// Reading outside the source.
    OutOfBounds,
    /// The bytes are inside the source but could not be read from the file.
    ReadFailed,
};

/// A source over `bytes`.
pub fn init(bytes: []const u8) ByteSource {
    return .{ .bytes = bytes };
}

/// Size in bytes.
pub fn len(src: ByteSource) u64 {
    return src.bytes.len;
}

/// `length` bytes at `offset`.
pub fn slice(src: ByteSource, offset: u64, length: u64) Error![]const u8 {
    if (offset > src.bytes.len or length > src.bytes.len - offset) return error.OutOfBounds;
    // Both fit in usize: they are bounded by bytes.len.
    if (src.pager) |p| {
        @branchHint(.unlikely); // parsers slice often; most slices are of loaded bytes
        // A sub-source's bytes start inside the pager's region.
        const base = @intFromPtr(src.bytes.ptr) - @intFromPtr(p.region.ptr);
        try p.load(base + @as(usize, @intCast(offset)), @intCast(length));
    }
    return src.bytes[@intCast(offset)..][0..@intCast(length)];
}

/// Whether `length` bytes at `offset` lie within the source, without reading them.
pub fn contains(src: ByteSource, offset: u64, length: u64) bool {
    return offset <= src.bytes.len and length <= src.bytes.len - offset;
}

/// Everything from `offset` to the end.
pub fn tail(src: ByteSource, offset: u64) Error![]const u8 {
    if (offset > src.bytes.len) return error.OutOfBounds;
    return src.slice(offset, src.bytes.len - offset);
}

/// A source over `length` bytes at `offset`: offsets in it are relative to `offset`.
/// Nothing is read until it is sliced.
pub fn sub(src: ByteSource, offset: u64, length: u64) Error!ByteSource {
    if (!src.contains(offset, length)) return error.OutOfBounds;
    return .{ .bytes = src.bytes[@intCast(offset)..][0..@intCast(length)], .pager = src.pager };
}

/// The integer of type `T` at `offset`, in `endian` byte order.
pub fn int(src: ByteSource, comptime T: type, offset: u64, endian: Endian) Error!T {
    const bytes = try src.slice(offset, @sizeOf(T));
    return std.mem.readInt(T, bytes[0..@sizeOf(T)], endian);
}

/// Whether the source starts with `prefix`.
pub fn startsWith(src: ByteSource, prefix: []const u8) bool {
    const head = src.slice(0, prefix.len) catch return false;
    return std.mem.eql(u8, head, prefix);
}

/// A cursor at `offset`, reading forward in `endian` order.
pub fn cursor(src: ByteSource, offset: u64, endian: Endian) Cursor {
    return .{ .src = src, .pos = offset, .endian = endian };
}

/// Sequential reading over a `ByteSource`. The position may be set anywhere; reads check it.
pub const Cursor = struct {
    /// What is read.
    src: ByteSource,
    /// Offset of the next read.
    pos: u64,
    /// Byte order of `int`.
    endian: Endian,

    /// The next integer of type `T`.
    pub fn int(c: *Cursor, comptime T: type) Error!T {
        const v = try c.src.int(T, c.pos, c.endian);
        c.pos += @sizeOf(T);
        return v;
    }

    /// The next `length` bytes.
    pub fn bytes(c: *Cursor, length: u64) Error![]const u8 {
        const b = try c.src.slice(c.pos, length);
        c.pos += length;
        return b;
    }

    /// Moves forward `length` bytes, which must exist.
    pub fn skip(c: *Cursor, length: u64) Error!void {
        _ = try c.bytes(length);
    }

    /// Bytes left after the position (0 when it is past the end).
    pub fn remaining(c: Cursor) u64 {
        return c.src.len() -| c.pos;
    }
};

const testing = std.testing;

test "slice is bounds-checked, including overflowing arguments" {
    const src: ByteSource = .init("abcdef");
    try testing.expectEqualStrings("cd", try src.slice(2, 2));
    try testing.expectEqualStrings("", try src.slice(6, 0));
    try testing.expectError(error.OutOfBounds, src.slice(5, 2));
    try testing.expectError(error.OutOfBounds, src.slice(7, 0));
    try testing.expectError(error.OutOfBounds, src.slice(std.math.maxInt(u64), 1));
    try testing.expectError(error.OutOfBounds, src.slice(1, std.math.maxInt(u64)));
    try testing.expectError(error.OutOfBounds, src.tail(7));
    try testing.expectEqualStrings("ef", try src.tail(4));
}

test contains {
    const src: ByteSource = .init("abcdef");
    try testing.expect(src.contains(0, 6));
    try testing.expect(src.contains(6, 0));
    try testing.expect(!src.contains(5, 2));
    try testing.expect(!src.contains(std.math.maxInt(u64), 1));
    try testing.expect(!src.contains(1, std.math.maxInt(u64)));
}

test "int reads both byte orders" {
    const src: ByteSource = .init(&.{ 0x12, 0x34, 0x56, 0x78 });
    try testing.expectEqual(@as(u16, 0x1234), try src.int(u16, 0, .big));
    try testing.expectEqual(@as(u16, 0x3412), try src.int(u16, 0, .little));
    try testing.expectEqual(@as(u32, 0x78563412), try src.int(u32, 0, .little));
    try testing.expectError(error.OutOfBounds, src.int(u32, 1, .big));
}

test "sub sources are relative and bounded" {
    const src: ByteSource = .init("0123456789");
    const s = try src.sub(3, 4);
    try testing.expectEqualStrings("3456", s.bytes);
    try testing.expectEqualStrings("45", try s.slice(1, 2));
    try testing.expectError(error.OutOfBounds, s.slice(3, 2));
    try testing.expectError(error.OutOfBounds, src.sub(8, 3));
}

test Cursor {
    const src: ByteSource = .init(&.{ 0x49, 0x49, 0x2a, 0x00, 0x08, 0x00, 0x00, 0x00 });
    var c = src.cursor(0, .little);
    try testing.expectEqualStrings("II", try c.bytes(2));
    try testing.expectEqual(@as(u16, 42), try c.int(u16));
    try testing.expectEqual(@as(u32, 8), try c.int(u32));
    try testing.expectEqual(@as(u64, 0), c.remaining());
    try testing.expectError(error.OutOfBounds, c.int(u8));

    c.pos = std.math.maxInt(u64) - 1; // a hostile position: reads fail, nothing wraps
    try testing.expectError(error.OutOfBounds, c.int(u32));
    try testing.expectEqual(@as(u64, 0), c.remaining());
}

test "fuzz: no read can escape the source" {
    try @import("bz_core").testing.fuzzParser(struct {
        fn parse(_: std.mem.Allocator, bytes: []const u8) !void {
            if (bytes.len < 9) return;
            const src: ByteSource = .init(bytes[9..]);
            const offset = std.mem.readInt(u64, bytes[0..8], .little);
            const length: u64 = bytes[8];
            if (src.slice(offset, length)) |s| {
                try testing.expect(s.len == length);
            } else |_| {}
            var c = src.cursor(offset, .big);
            while (true) _ = c.int(u32) catch break;
        }
    }.parse, &.{});
}
