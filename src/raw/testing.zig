//! Test helpers for bz_raw: synthetic files built by the tests themselves, so no real
//! RAW file has to live in the repository.
//!
//! Only reference these from tests and test tools.

const std = @import("std");
const Endian = std.builtin.Endian;
const Allocator = std.mem.Allocator;

/// Writes a TIFF field by field, in either byte order, classic or BigTIFF, or after a custom
/// header (ORF, RW2). Values that do not fit in an entry are written right after its IFD.
/// Malformed entries can be written on purpose with `Value.raw`.
pub const TiffBuilder = struct {
    gpa: Allocator,
    out: std.ArrayList(u8) = .empty,
    endian: Endian,
    big: bool,

    /// The values of one field; count and type follow from the variant.
    pub const Value = union(enum) {
        bytes: []const u8,
        ascii: []const u8,
        undef: []const u8,
        shorts: []const u16,
        longs: []const u32,
        long8s: []const u64,
        sbytes: []const i8,
        sshorts: []const i16,
        slongs: []const i32,
        rationals: []const [2]u32,
        srationals: []const [2]i32,
        floats: []const f32,
        doubles: []const f64,
        /// IFD offsets (type IFD, or IFD8 in BigTIFF).
        ifds: []const u64,
        /// Anything, malformed included: `type` and `count` as given; `data` goes in the value
        /// field when it fits, otherwise after the IFD with its offset in the field.
        raw: struct { type: u16, count: u64, data: []const u8 },
    };

    /// One IFD entry.
    pub const Field = struct { tag: u16, value: Value };

    /// A TIFF (magic 42) or BigTIFF (magic 43) header, first IFD 0 until `setFirstIfd`.
    pub fn init(gpa: Allocator, endian: Endian, big: bool) Allocator.Error!TiffBuilder {
        var b: TiffBuilder = .{ .gpa = gpa, .endian = endian, .big = big };
        errdefer b.deinit();
        try b.out.appendSlice(gpa, if (endian == .little) "II" else "MM");
        try b.put(u16, if (big) 43 else 42);
        if (big) {
            try b.put(u16, 8);
            try b.put(u16, 0);
            try b.put(u64, 0);
        } else try b.put(u32, 0);
        return b;
    }

    /// A classic layout after a custom 4-byte start (byte order mark and magic, e.g. "IIRO").
    pub fn initMagic(gpa: Allocator, endian: Endian, magic: *const [4]u8) Allocator.Error!TiffBuilder {
        var b: TiffBuilder = .{ .gpa = gpa, .endian = endian, .big = false };
        errdefer b.deinit();
        try b.out.appendSlice(gpa, magic);
        try b.put(u32, 0);
        return b;
    }

    /// Frees the bytes (unless taken with `finish`).
    pub fn deinit(b: *TiffBuilder) void {
        b.out.deinit(b.gpa);
    }

    /// The file, owned by the caller (free with the builder's allocator).
    pub fn finish(b: *TiffBuilder) Allocator.Error![]u8 {
        return b.out.toOwnedSlice(b.gpa);
    }

    /// Current size, where the next write goes.
    pub fn len(b: *const TiffBuilder) u64 {
        return b.out.items.len;
    }

    /// Appends `data` (then a pad byte to keep offsets even); returns its offset.
    pub fn blob(b: *TiffBuilder, data: []const u8) Allocator.Error!u64 {
        const at = b.len();
        try b.out.appendSlice(b.gpa, data);
        if (b.out.items.len % 2 != 0) try b.out.append(b.gpa, 0);
        return at;
    }

    /// Appends an IFD with `fields` in the given order (unsorted on purpose is allowed),
    /// `next` 0, then the values that do not fit in their entries. Returns its offset.
    pub fn ifd(b: *TiffBuilder, fields: []const Field) Allocator.Error!u64 {
        const at = b.len();
        const entry_size: usize = if (b.big) 20 else 12;
        const slot: usize = if (b.big) 8 else 4;
        if (b.big) try b.put(u64, fields.len) else try b.put(u16, @intCast(fields.len));
        const table = b.out.items.len;
        try b.out.appendNTimes(b.gpa, 0, fields.len * entry_size + slot);

        var scratch: std.ArrayList(u8) = .empty;
        defer scratch.deinit(b.gpa);
        for (fields, 0..) |f, k| {
            scratch.clearRetainingCapacity();
            const type_count = try b.encode(&scratch, f.value);
            const e = table + k * entry_size;
            b.set(u16, e, f.tag);
            b.set(u16, e + 2, type_count.type);
            if (b.big) b.set(u64, e + 4, type_count.count) else b.set(u32, e + 4, @intCast(type_count.count));
            const field = e + @as(usize, if (b.big) 12 else 8);
            if (scratch.items.len <= slot) {
                @memcpy(b.out.items[field..][0..scratch.items.len], scratch.items);
            } else {
                const where = try b.blob(scratch.items);
                if (b.big) b.set(u64, field, where) else b.set(u32, field, @intCast(where));
            }
        }
        return at;
    }

    /// Sets the header's first-IFD offset.
    pub fn setFirstIfd(b: *TiffBuilder, offset: u64) void {
        if (b.big) b.set(u64, 8, offset) else b.set(u32, 4, @intCast(offset));
    }

    /// Sets the `next` link of the IFD at `ifd_at`.
    pub fn setNext(b: *TiffBuilder, ifd_at: u64, next: u64) void {
        const at: usize = @intCast(ifd_at);
        if (b.big) {
            const count = std.mem.readInt(u64, b.out.items[at..][0..8], b.endian);
            b.set(u64, at + 8 + @as(usize, @intCast(count)) * 20, next);
        } else {
            const count = std.mem.readInt(u16, b.out.items[at..][0..2], b.endian);
            b.set(u32, at + 2 + @as(usize, count) * 12, @intCast(next));
        }
    }

    const TypeCount = struct { type: u16, count: u64 };

    fn encode(b: *TiffBuilder, s: *std.ArrayList(u8), value: Value) Allocator.Error!TypeCount {
        const gpa = b.gpa;
        switch (value) {
            .bytes, .ascii, .undef => |v| {
                try s.appendSlice(gpa, v);
                return .{ .type = switch (value) {
                    .bytes => 1,
                    .ascii => 2,
                    else => 7,
                }, .count = v.len };
            },
            .shorts => |v| return .{ .type = 3, .count = try b.many(s, u16, v) },
            .longs => |v| return .{ .type = 4, .count = try b.many(s, u32, v) },
            .long8s => |v| return .{ .type = 16, .count = try b.many(s, u64, v) },
            .sbytes => |v| return .{ .type = 6, .count = try b.many(s, i8, v) },
            .sshorts => |v| return .{ .type = 8, .count = try b.many(s, i16, v) },
            .slongs => |v| return .{ .type = 9, .count = try b.many(s, i32, v) },
            .rationals => |v| {
                for (v) |r| _ = try b.many(s, u32, &r);
                return .{ .type = 5, .count = v.len };
            },
            .srationals => |v| {
                for (v) |r| _ = try b.many(s, i32, &r);
                return .{ .type = 10, .count = v.len };
            },
            .floats => |v| {
                for (v) |x| try b.putTo(s, u32, @bitCast(x));
                return .{ .type = 11, .count = v.len };
            },
            .doubles => |v| {
                for (v) |x| try b.putTo(s, u64, @bitCast(x));
                return .{ .type = 12, .count = v.len };
            },
            .ifds => |v| {
                for (v) |x| if (b.big) try b.putTo(s, u64, x) else try b.putTo(s, u32, @intCast(x));
                return .{ .type = if (b.big) 18 else 13, .count = v.len };
            },
            .raw => |r| {
                try s.appendSlice(gpa, r.data);
                return .{ .type = r.type, .count = r.count };
            },
        }
    }

    fn many(b: *TiffBuilder, s: *std.ArrayList(u8), comptime T: type, v: []const T) Allocator.Error!u64 {
        for (v) |x| try b.putTo(s, T, x);
        return v.len;
    }

    fn putTo(b: *TiffBuilder, s: *std.ArrayList(u8), comptime T: type, v: T) Allocator.Error!void {
        var buf: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &buf, v, b.endian);
        try s.appendSlice(b.gpa, &buf);
    }

    fn put(b: *TiffBuilder, comptime T: type, v: T) Allocator.Error!void {
        return b.putTo(&b.out, T, v);
    }

    fn set(b: *TiffBuilder, comptime T: type, at: usize, v: T) void {
        std.mem.writeInt(T, b.out.items[at..][0..@sizeOf(T)], v, b.endian);
    }
};
