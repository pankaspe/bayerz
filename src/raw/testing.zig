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

    /// A classic layout after `header`, with no first-IFD field: maker notes, whose offsets
    /// count from their own start.
    pub fn initHeader(gpa: Allocator, endian: Endian, header: []const u8) Allocator.Error!TiffBuilder {
        var b: TiffBuilder = .{ .gpa = gpa, .endian = endian, .big = false };
        errdefer b.deinit();
        try b.out.appendSlice(gpa, header);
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

    /// Sets the value field of entry `index` of the IFD at `ifd_at` (to patch a pointer once
    /// its target is written).
    pub fn setField(b: *TiffBuilder, ifd_at: u64, index: usize, value: u64) void {
        const at: usize = @intCast(ifd_at);
        if (b.big) b.set(u64, at + 8 + index * 20 + 12, value) else b.set(u32, at + 2 + index * 12 + 8, @intCast(value));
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

/// The values of `omSystemOrf`, as exiftool reads them from a real OM-1 file.
pub const om1 = struct {
    pub const make = "OM Digital Solutions";
    pub const model = "OM-1";
    pub const software = "Version 1.9";
    pub const date_time_original = "2026:08:31 16:34:10";
    pub const offset_time_original = "+01:00";
    pub const lens_model = "OLYMPUS M.12-100mm F4.0";
    pub const serial_number = "BJM000001";
    pub const lens_serial_number = "ACC000001";
    pub const wb_rb_levels = [4]u16{ 562, 472, 256, 256 };
    pub const black_levels = [4]u16{ 255, 254, 254, 255 };
    pub const color_matrix = [9]i16{ 380, -96, -28, -40, 344, -48, 4, -64, 316 };
    pub const preview = "\xff\xd8 a JPEG preview \xff\xd9";
};

/// A small ORF shaped like an OM-1 file: "IIRO" header, IFD0 with the camera fields, an EXIF
/// IFD whose maker note ("OM SYSTEM" style) has Equipment, CameraSettings and
/// ImageProcessing IFDs. Owned by the caller.
pub fn omSystemOrf(gpa: Allocator) Allocator.Error![]u8 {
    const note = try olympusNote(gpa, .little, .om_system);
    defer gpa.free(note);

    var b: TiffBuilder = try .initMagic(gpa, .little, "IIRO");
    defer b.deinit();
    const exif = try b.ifd(&.{
        .{ .tag = 0x829A, .value = .{ .rationals = &.{.{ 1, 2000 }} } },
        .{ .tag = 0x829D, .value = .{ .rationals = &.{.{ 56, 10 }} } },
        .{ .tag = 0x8822, .value = .{ .shorts = &.{3} } },
        .{ .tag = 0x8827, .value = .{ .shorts = &.{200} } },
        .{ .tag = 0x9003, .value = .{ .ascii = om1.date_time_original ++ "\x00" } },
        .{ .tag = 0x9011, .value = .{ .ascii = om1.offset_time_original ++ "\x00" } },
        .{ .tag = 0x9204, .value = .{ .srationals = &.{.{ 7, 10 }} } },
        .{ .tag = 0x9207, .value = .{ .shorts = &.{3} } },
        .{ .tag = 0x9209, .value = .{ .shorts = &.{16} } },
        .{ .tag = 0x920A, .value = .{ .rationals = &.{.{ 250, 10 }} } },
        .{ .tag = 0x927C, .value = .{ .undef = note } },
        .{ .tag = 0xA403, .value = .{ .shorts = &.{1} } },
        .{ .tag = 0xA434, .value = .{ .ascii = om1.lens_model ++ "\x00" } },
    });
    const ifd0 = try b.ifd(&.{
        .{ .tag = 0x0100, .value = .{ .longs = &.{5220} } },
        .{ .tag = 0x0101, .value = .{ .longs = &.{3912} } },
        .{ .tag = 0x010F, .value = .{ .ascii = om1.make ++ "\x00" } },
        .{ .tag = 0x0110, .value = .{ .ascii = om1.model ++ "\x00" } },
        .{ .tag = 0x0112, .value = .{ .shorts = &.{8} } },
        .{ .tag = 0x0131, .value = .{ .ascii = om1.software ++ "\x00" } },
        .{ .tag = 0x8769, .value = .{ .longs = &.{@intCast(exif)} } },
    });
    b.setFirstIfd(ifd0);
    return b.finish();
}

/// The maker note of `omSystemOrf`, in either byte order, with an "OM SYSTEM" (16-byte) or
/// "OLYMPUS" (12-byte) header. Owned by the caller.
pub fn olympusNote(gpa: Allocator, comptime endian: Endian, style: enum { om_system, olympus }) Allocator.Error![]u8 {
    const mark = if (endian == .little) "II" else "MM";
    const header = switch (style) {
        .om_system => "OM SYSTEM\x00\x00\x00" ++ mark ++ "\x04\x00",
        .olympus => "OLYMPUS\x00" ++ mark ++ "\x03\x00",
    };
    var b: TiffBuilder = try .initHeader(gpa, endian, header);
    defer b.deinit();
    // The main IFD comes right after the header; its pointers are patched once the sub-IFDs
    // exist.
    const main = try b.ifd(&.{
        .{ .tag = 0x0209, .value = .{ .undef = "OM SYSTEM CAMERA\x00" } },
        .{ .tag = 0x2010, .value = .{ .ifds = &.{0} } },
        .{ .tag = 0x2020, .value = .{ .ifds = &.{0} } },
        .{ .tag = 0x2040, .value = .{ .ifds = &.{0} } },
    });
    const pad = "        "; // the camera pads its serial number
    const equipment = try b.ifd(&.{
        .{ .tag = 0x0101, .value = .{ .ascii = om1.serial_number ++ pad ++ "\x00" } },
        .{ .tag = 0x0202, .value = .{ .ascii = om1.lens_serial_number ++ "\x00" } },
        .{ .tag = 0x0203, .value = .{ .ascii = om1.lens_model ++ "\x00" } },
    });
    const preview = try b.blob(om1.preview);
    const settings = try b.ifd(&.{
        .{ .tag = 0x0100, .value = .{ .longs = &.{1} } },
        .{ .tag = 0x0101, .value = .{ .longs = &.{@intCast(preview)} } },
        .{ .tag = 0x0102, .value = .{ .longs = &.{om1.preview.len} } },
    });
    var matrix: [9]u16 = undefined;
    for (&matrix, om1.color_matrix) |*m, c| m.* = @bitCast(c); // stored as SHORT
    const processing = try b.ifd(&.{
        .{ .tag = 0x0100, .value = .{ .shorts = &om1.wb_rb_levels } },
        .{ .tag = 0x0200, .value = .{ .shorts = &matrix } },
        .{ .tag = 0x0600, .value = .{ .shorts = &om1.black_levels } },
        .{ .tag = 0x0612, .value = .{ .shorts = &.{ 12, 0 } } },
        .{ .tag = 0x0613, .value = .{ .shorts = &.{ 12, 0 } } },
        .{ .tag = 0x0614, .value = .{ .longs = &.{5184} } },
        .{ .tag = 0x0615, .value = .{ .longs = &.{3888} } },
    });
    b.setField(main, 1, equipment);
    b.setField(main, 2, settings);
    b.setField(main, 3, processing);
    return b.finish();
}

/// Olympus-compresses `pixels` (12-bit, `width * height`), 7-byte header included: the
/// inverse of `orf.decompress`, written separately from it so that a shared mistake cannot
/// hide. Fails with `error.Unencodable` on samples the format cannot express. Owned by the
/// caller.
pub fn olympusCompress(gpa: Allocator, pixels: []const u16, width: u32, height: u32) (Allocator.Error || error{Unencodable})![]u8 {
    var w: BitWriter = .{ .gpa = gpa };
    errdefer w.out.deinit(gpa);
    try w.out.appendNTimes(gpa, 0, 7);
    for (0..height) |y| {
        var magnitude: [2]i64 = .{ 0, 0 };
        var average: [2]i64 = .{ 0, 0 };
        var run: [2]i64 = .{ 0, 0 };
        for (0..width) |x| {
            const p = x & 1;
            const i: u6 = if (run[p] < 3) 2 else 0;
            var nbits: u6 = 2 + i;
            while (nbits + i < 16 and (@as(u64, @as(u16, @truncate(@as(u64, @bitCast(magnitude[p]))))) >> @intCast(nbits + i)) != 0) nbits += 1;

            const at = y * width + x;
            const pred: i64 = if (y < 2 and x < 2) 0 else if (y < 2) pixels[at - 2] else if (x < 2) pixels[at - 2 * width] else blk: {
                const west: i64 = pixels[at - 2];
                const north: i64 = pixels[at - 2 * width];
                const nw: i64 = pixels[at - 2 * width - 2];
                const between = (west < nw and nw < north) or (north < nw and nw < west);
                if (between) break :blk if (@abs(west - nw) > 32 or @abs(north - nw) > 32) west + north - nw else (west + north) >> 1;
                break :blk if (@abs(west - nw) > @abs(north - nw)) west else north;
            };
            const v = @as(i64, pixels[at]) - pred;
            const low: u64 = @intCast(v & 3);
            const d = v >> 2;
            const t = d - average[p];
            const negative = t < 0;
            const mag: i64 = if (negative) -t - 1 else t;
            const high: u64 = @intCast(mag >> @intCast(nbits));
            try w.put(@as(u64, if (negative) 4 else 0) | low, 3);
            if (high < 12) {
                try w.put(1, @intCast(high + 1));
            } else {
                if ((high << 1) >> @intCast(16 - nbits) != 0) return error.Unencodable;
                try w.put(0, 12);
                try w.put(high << 1, @intCast(16 - nbits));
            }
            try w.put(@intCast(mag & ((@as(i64, 1) << @intCast(nbits)) - 1)), @intCast(nbits));
            magnitude[p] = mag;
            const diff = (if (negative) ~mag else mag) + average[p];
            average[p] = (diff * 3 + average[p]) >> 5;
            run[p] = if (mag > 16) 0 else run[p] + 1;
        }
    }
    try w.flush();
    return w.out.toOwnedSlice(gpa);
}

/// MSB-first bit writer for the test encoders.
const BitWriter = struct {
    gpa: Allocator,
    out: std.ArrayList(u8) = .empty,
    acc: u64 = 0,
    n: u6 = 0,

    fn put(w: *BitWriter, value: u64, bits: u6) Allocator.Error!void {
        for (0..bits) |k| {
            const bit = (value >> @intCast(bits - 1 - k)) & 1;
            w.acc = (w.acc << 1) | bit;
            w.n += 1;
            if (w.n == 8) {
                try w.out.append(w.gpa, @truncate(w.acc));
                w.acc = 0;
                w.n = 0;
            }
        }
    }

    fn flush(w: *BitWriter) Allocator.Error!void {
        if (w.n > 0) try w.put(0, 8 - w.n);
    }
};

/// A small ORF with Olympus-compressed sensor data: `omSystemOrf`'s metadata layout with
/// the given sensor size and samples in one strip. Owned by the caller.
pub fn compressedOrf(gpa: Allocator, pixels: []const u16, width: u32, height: u32) (Allocator.Error || error{Unencodable})![]u8 {
    const stream = try olympusCompress(gpa, pixels, width, height);
    defer gpa.free(stream);
    var b: TiffBuilder = try .initMagic(gpa, .little, "IIRO");
    defer b.deinit();
    const strip = try b.blob(stream);
    const ifd0 = try b.ifd(&.{
        .{ .tag = 0x0100, .value = .{ .longs = &.{width} } },
        .{ .tag = 0x0101, .value = .{ .longs = &.{height} } },
        .{ .tag = 0x0102, .value = .{ .shorts = &.{16} } },
        .{ .tag = 0x0103, .value = .{ .shorts = &.{1} } },
        .{ .tag = 0x010F, .value = .{ .ascii = om1.make ++ "\x00" } },
        .{ .tag = 0x0110, .value = .{ .ascii = om1.model ++ "\x00" } },
        .{ .tag = 0x0111, .value = .{ .longs = &.{@intCast(strip)} } },
        .{ .tag = 0x0117, .value = .{ .longs = &.{@intCast(stream.len)} } },
    });
    b.setFirstIfd(ifd0);
    return b.finish();
}

/// Plausible sensor samples: a smooth gradient with a fixed pseudo-random grain, 12-bit.
/// Owned by the caller.
pub fn sensorPattern(gpa: Allocator, width: u32, height: u32, seed: u64) Allocator.Error![]u16 {
    const px = try gpa.alloc(u16, @as(usize, width) * height);
    var prng: std.Random.DefaultPrng = .init(seed);
    const random = prng.random();
    for (px, 0..) |*p, k| {
        const x = k % width;
        const y = k / width;
        const base = 256 + (x * 7 + y * 3) % 3000 + (x & 1) * 400;
        p.* = @intCast(@min(4095, base + random.uintLessThan(u32, 64)));
    }
    return px;
}
