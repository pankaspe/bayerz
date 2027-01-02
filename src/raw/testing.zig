//! Test helpers for bz_raw: synthetic files built by the tests themselves, so no real
//! RAW file has to live in the repository.
//!
//! Only reference these from tests and test tools.

const std = @import("std");
const SensorImage = @import("SensorImage.zig");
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
    /// The camera's presets: 3000 K, 4000 K, 5300 K, 6000 K, 7500 K.
    pub const wb_presets = [5][4]u16{ .{ 338, 862, 256, 256 }, .{ 536, 698, 256, 256 }, .{ 562, 472, 256, 256 }, .{ 602, 424, 256, 256 }, .{ 658, 376, 256, 256 } };
    pub const black_levels = [4]u16{ 255, 254, 254, 255 };
    pub const color_matrix = [9]i16{ 380, -96, -28, -40, 344, -48, 4, -64, 316 };
    pub const valid_bits = 12;
    /// Left, top, width, height.
    pub const crop = [4]u32{ 12, 12, 5184, 3888 };
    /// The 17 mm f/1.8's distortion and falloff (ImageProcessing 0x150a, 0x0801).
    pub const distortion = [4]f32{ -0.0757730454206467, -0.00604655733332038, 0.00558952707797289, 1 };
    pub const vignetting = [16]u16{ 8195, 8250, 8497, 8825, 9234, 9771, 10366, 11078, 11975, 13033, 14367, 16017, 18110, 20796, 24205, 29785 };
    /// EXIF CFAPattern, little-endian: 2 × 2, RGGB.
    pub const cfa_pattern = "\x02\x00\x02\x00\x00\x01\x01\x02";
    /// A JPEG's header, 3200 × 2400 baseline (the OM-1's preview size), and its end.
    pub const preview = "\xff\xd8\xff\xc0\x00\x11\x08\x09\x60\x0c\x80\x03\x01\x22\x00\x02\x11\x01\x03\x11\x01\xff\xd9";
};

/// A small ORF shaped like an OM-1 file: "IIRO" header, IFD0 with the camera fields, an EXIF
/// IFD whose maker note ("OM SYSTEM" style) has Equipment, CameraSettings and
/// ImageProcessing IFDs. No sensor data. Owned by the caller.
pub fn omSystemOrf(gpa: Allocator) Allocator.Error![]u8 {
    return orfFile(gpa, null, 5220, 3912, om1.crop);
}

fn orfFile(gpa: Allocator, stream: ?[]const u8, width: u32, height: u32, crop: [4]u32) Allocator.Error![]u8 {
    const one = [_][]const u8{stream orelse ""};
    return orfWith(gpa, width, height, .{ .strips = if (stream != null) &one else &.{}, .crop = crop });
}

/// What `orfWith` varies from an OM-1 file.
pub const OrfOptions = struct {
    /// The sensor data, a slice per strip; none for a file of metadata only.
    strips: []const []const u8 = &.{},
    crop: [4]u32 = om1.crop,
    valid_bits: u16 = om1.valid_bits,
    /// ImageProcessing's calibration numbers, written when given.
    sensor_calibration: ?[2]u16 = null,
    /// ImageProcessing's stream header count and 14-bit black levels, written when given.
    stream_header: ?u16 = null,
    black_levels_14bit: ?[4]u16 = null,
    /// CameraSettings' DriveMode and StackedImage, written when given.
    drive_mode: ?[]const u16 = null,
    stacked: ?[2]u32 = null,
    /// DateTimeOriginal, when another than the OM-1's.
    taken: []const u8 = om1.date_time_original,
};

/// `omSystemOrf`'s metadata with the given sensor size and `o`'s changes. Owned by the caller.
pub fn orfWith(gpa: Allocator, width: u32, height: u32, o: OrfOptions) Allocator.Error![]u8 {
    const note = try olympusNoteWith(gpa, .little, .om_system, o);
    defer gpa.free(note);
    const taken = try std.mem.concat(gpa, u8, &.{ o.taken, "\x00" });
    defer gpa.free(taken);

    var b: TiffBuilder = try .initMagic(gpa, .little, "IIRO");
    defer b.deinit();
    const exif = try b.ifd(&.{
        .{ .tag = 0x829A, .value = .{ .rationals = &.{.{ 1, 2000 }} } },
        .{ .tag = 0x829D, .value = .{ .rationals = &.{.{ 56, 10 }} } },
        .{ .tag = 0x8822, .value = .{ .shorts = &.{3} } },
        .{ .tag = 0x8827, .value = .{ .shorts = &.{200} } },
        .{ .tag = 0x9003, .value = .{ .ascii = taken } },
        .{ .tag = 0x9011, .value = .{ .ascii = om1.offset_time_original ++ "\x00" } },
        .{ .tag = 0x9204, .value = .{ .srationals = &.{.{ 7, 10 }} } },
        .{ .tag = 0x9207, .value = .{ .shorts = &.{3} } },
        .{ .tag = 0x9209, .value = .{ .shorts = &.{16} } },
        .{ .tag = 0x920A, .value = .{ .rationals = &.{.{ 250, 10 }} } },
        .{ .tag = 0x927C, .value = .{ .undef = note } },
        .{ .tag = 0xA001, .value = .{ .shorts = &.{0xFFFF} } },
        .{ .tag = 0xA302, .value = .{ .undef = om1.cfa_pattern } },
        .{ .tag = 0xA403, .value = .{ .shorts = &.{1} } },
        .{ .tag = 0xA434, .value = .{ .ascii = om1.lens_model ++ "\x00" } },
    });
    var offsets: std.ArrayList(u32) = .empty;
    defer offsets.deinit(gpa);
    var counts: std.ArrayList(u32) = .empty;
    defer counts.deinit(gpa);
    for (o.strips) |d| {
        try offsets.append(gpa, @intCast(try b.blob(d)));
        try counts.append(gpa, @intCast(d.len));
    }
    const has_data = o.strips.len > 0;
    var fields: std.ArrayList(TiffBuilder.Field) = .empty;
    defer fields.deinit(gpa);
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x0100, .value = .{ .longs = &.{width} } },
        .{ .tag = 0x0101, .value = .{ .longs = &.{height} } },
    });
    if (has_data) try fields.appendSlice(gpa, &.{
        .{ .tag = 0x0102, .value = .{ .shorts = &.{16} } },
        .{ .tag = 0x0103, .value = .{ .shorts = &.{1} } },
    });
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x010F, .value = .{ .ascii = om1.make ++ "\x00" } },
        .{ .tag = 0x0110, .value = .{ .ascii = om1.model ++ "\x00" } },
    });
    if (has_data) try fields.appendSlice(gpa, &.{
        .{ .tag = 0x0111, .value = .{ .longs = offsets.items } },
        .{ .tag = 0x0112, .value = .{ .shorts = &.{8} } },
        .{ .tag = 0x0117, .value = .{ .longs = counts.items } },
    }) else try fields.append(gpa, .{ .tag = 0x0112, .value = .{ .shorts = &.{8} } });
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x0131, .value = .{ .ascii = om1.software ++ "\x00" } },
        .{ .tag = 0x8769, .value = .{ .longs = &.{@intCast(exif)} } },
    });
    const ifd0 = try b.ifd(fields.items);
    b.setFirstIfd(ifd0);
    return b.finish();
}

/// The maker note of `omSystemOrf`, in either byte order, with an "OM SYSTEM" (16-byte) or
/// "OLYMPUS" (12-byte) header. Owned by the caller.
pub fn olympusNote(gpa: Allocator, comptime endian: Endian, style: NoteStyle) Allocator.Error![]u8 {
    return olympusNoteWith(gpa, endian, style, .{});
}

pub const NoteStyle = enum { om_system, olympus };

fn olympusNoteWith(gpa: Allocator, comptime endian: Endian, style: NoteStyle, o: OrfOptions) Allocator.Error![]u8 {
    const crop = o.crop;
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
    var settings_fields: std.ArrayList(TiffBuilder.Field) = .empty;
    defer settings_fields.deinit(gpa);
    try settings_fields.appendSlice(gpa, &.{
        .{ .tag = 0x0100, .value = .{ .longs = &.{1} } },
        .{ .tag = 0x0101, .value = .{ .longs = &.{@intCast(preview)} } },
        .{ .tag = 0x0102, .value = .{ .longs = &.{om1.preview.len} } },
        .{ .tag = 0x050c, .value = .{ .shorts = &.{0} } },
    });
    if (o.drive_mode) |d| try settings_fields.append(gpa, .{ .tag = 0x0600, .value = .{ .shorts = d } });
    if (o.stacked) |*v| try settings_fields.append(gpa, .{ .tag = 0x0804, .value = .{ .longs = v } });
    const settings = try b.ifd(settings_fields.items);
    var matrix: [9]u16 = undefined;
    for (&matrix, om1.color_matrix) |*m, c| m.* = @bitCast(c); // stored as SHORT
    var fields: std.ArrayList(TiffBuilder.Field) = .empty;
    defer fields.deinit(gpa);
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x0100, .value = .{ .shorts = &om1.wb_rb_levels } },
        .{ .tag = 0x0102, .value = .{ .shorts = &om1.wb_presets[0] } },
        .{ .tag = 0x0106, .value = .{ .shorts = &om1.wb_presets[1] } },
        .{ .tag = 0x010a, .value = .{ .shorts = &om1.wb_presets[2] } },
        .{ .tag = 0x010b, .value = .{ .shorts = &om1.wb_presets[3] } },
        .{ .tag = 0x010d, .value = .{ .shorts = &om1.wb_presets[4] } },
        .{ .tag = 0x0200, .value = .{ .shorts = &matrix } },
        .{ .tag = 0x0600, .value = .{ .shorts = &om1.black_levels } },
    });
    if (o.black_levels_14bit) |*v| try fields.append(gpa, .{ .tag = 0x0606, .value = .{ .shorts = v } });
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x0611, .value = .{ .shorts = &.{ o.valid_bits, 0 } } },
        .{ .tag = 0x0612, .value = .{ .shorts = &.{ @intCast(crop[0]), 0 } } },
        .{ .tag = 0x0613, .value = .{ .shorts = &.{ @intCast(crop[1]), 0 } } },
        .{ .tag = 0x0614, .value = .{ .longs = &.{crop[2]} } },
        .{ .tag = 0x0615, .value = .{ .longs = &.{crop[3]} } },
    });
    if (o.stream_header) |*v| try fields.append(gpa, .{ .tag = 0x0653, .value = .{ .shorts = v[0..1] } });
    try fields.append(gpa, .{ .tag = 0x0801, .value = .{ .shorts = &om1.vignetting } });
    if (o.sensor_calibration) |*v| try fields.append(gpa, .{ .tag = 0x0805, .value = .{ .shorts = v } });
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x150a, .value = .{ .floats = &om1.distortion } },
    });
    const processing = try b.ifd(fields.items);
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

/// A small ORF with Olympus-compressed sensor data: `omSystemOrf`'s metadata with the given
/// sensor size, the samples in one strip and an image area 2 sites in from each edge (the
/// OM-1's when the sensor is too small for it). Owned by the caller.
pub fn compressedOrf(gpa: Allocator, pixels: []const u16, width: u32, height: u32) (Allocator.Error || error{Unencodable})![]u8 {
    const stream = try olympusCompress(gpa, pixels, width, height);
    defer gpa.free(stream);
    const crop: [4]u32 = if (width > 4 and height > 4) .{ 2, 2, width - 4, height - 4 } else om1.crop;
    return orfFile(gpa, stream, width, height, crop);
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

/// Lossless JPEG options for `losslessJpeg`.
pub const LjpegOptions = struct {
    width: u16,
    height: u16,
    components: u8 = 1,
    precision: u8 = 16,
    predictor: u3 = 1,
    point_transform: u4 = 0,
    /// Lines between restart markers; 0 for none.
    restart_lines: u16 = 0,
    /// Of `subsampledJpeg`: the first component's factors, and whether each brightness is told from
    /// the one before it in the stream, not from the one on its left.
    factors: u8 = 0x11,
    stream: bool = false,
};

/// Three components whose colours are shared, as a lossless JPEG: `units` holds, for each two
/// (`factors` 0x21) or four (0x22) pixels, their brightness row by row and the two colours.
pub fn subsampledJpeg(gpa: Allocator, units: []const u16, o: LjpegOptions) Allocator.Error![]u8 {
    std.debug.assert(o.components == 3 and o.factors != 0x11);
    return losslessJpeg(gpa, units, o);
}

/// Encodes `values` (`width * height * components`, components side by side, each below
/// 2^(precision - point_transform)) as a lossless JPEG, written apart from `ljpeg` so that a
/// shared mistake cannot hide. Two Huffman tables, used alternately by the components; the
/// second has codes longer than 11 bits. Owned by the caller.
pub fn losslessJpeg(gpa: Allocator, values: []const u16, o: LjpegOptions) Allocator.Error![]u8 {
    const tables = [2]struct { counts: [16]u8, symbols: [17]u8 }{
        .{ .counts = .{ 0, 0, 0, 0, 17, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, .symbols = .{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 } },
        .{ .counts = .{ 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 0 }, .symbols = .{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 } },
    };
    // Canonical codes (T.81 Annex C) of every symbol, per table.
    var codes: [2][17]struct { code: u32, len: u6 } = undefined;
    for (tables, 0..) |t, ti| {
        var code: u32 = 0;
        var k: usize = 0;
        for (t.counts, 1..) |n, len| {
            for (0..n) |_| {
                codes[ti][t.symbols[k]] = .{ .code = code, .len = @intCast(len) };
                code += 1;
                k += 1;
            }
            code <<= 1;
        }
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const seg = struct {
        fn be16(list: *std.ArrayList(u8), a: Allocator, v: usize) Allocator.Error!void {
            try list.appendSlice(a, &.{ @intCast(v >> 8), @truncate(v) });
        }
    };
    try out.appendSlice(gpa, &.{ 0xFF, 0xD8, 0xFF, 0xC4 });
    try seg.be16(&out, gpa, 2 + 2 * (1 + 16 + 17));
    for (tables, 0..) |t, ti| {
        try out.append(gpa, @intCast(ti));
        try out.appendSlice(gpa, &t.counts);
        try out.appendSlice(gpa, &t.symbols);
    }
    try out.appendSlice(gpa, &.{ 0xFF, 0xC3 });
    try seg.be16(&out, gpa, 8 + 3 * @as(usize, o.components));
    try out.append(gpa, o.precision);
    try seg.be16(&out, gpa, o.height);
    try seg.be16(&out, gpa, o.width);
    try out.append(gpa, o.components);
    for (0..o.components) |c| try out.appendSlice(gpa, &.{ @intCast(c + 1), if (c == 0) o.factors else 0x11, 0 });
    if (o.restart_lines != 0) {
        try out.appendSlice(gpa, &.{ 0xFF, 0xDD, 0, 4 });
        try seg.be16(&out, gpa, @as(usize, o.restart_lines) * o.width);
    }
    try out.appendSlice(gpa, &.{ 0xFF, 0xDA });
    try seg.be16(&out, gpa, 6 + 2 * @as(usize, o.components));
    try out.append(gpa, o.components);
    for (0..o.components) |c| try out.appendSlice(gpa, &.{ @intCast(c + 1), @intCast((c % 2) << 4) });
    try out.appendSlice(gpa, &.{ o.predictor, 0, o.point_transform });

    var w: StuffedBits = .{ .gpa = gpa, .out = &out };
    const put = struct {
        /// `v` as a difference from `pred`, with table `t`.
        fn put(bits: *StuffedBits, all: *const @TypeOf(codes), t: usize, v: i32, pred: i32) Allocator.Error!void {
            var d: i32 = @mod(v - pred, 65536);
            if (d > 32768) d -= 65536;
            const size: u6 = if (d == 0) 0 else @intCast(32 - @clz(@as(u32, @intCast(@abs(d)))));
            const code = all[t][@min(size, 16)];
            try bits.put(code.code, code.len);
            if (size > 0 and size < 16) {
                const extra: u32 = @intCast(if (d > 0) d else d + (@as(i32, 1) << @intCast(size)) - 1);
                try bits.put(extra, size);
            }
        }
    }.put;
    if (o.factors != 0x11) {
        const lights: usize = if (o.factors == 0x22) 4 else 2;
        const n = lights + 2;
        const across = o.width / 2;
        const start: u16 = @as(u16, 1) << @intCast(o.precision - 1);
        for (0..values.len / n) |k| {
            const u = values[k * n ..][0..n];
            const left: ?[]const u16 = if (k % across != 0) values[(k - 1) * n ..][0..n] else null;
            // At the start of a line, the first unit of the line before.
            const up: ?[]const u16 = if (k >= across) values[(k - across) * n ..][0..n] else null;
            for (0..lights) |i| {
                const from: u16 = if (i == 0)
                    (if (left) |l| l[if (o.stream) lights - 1 else 1] else if (up) |v| v[0] else start)
                else if (i == 2 and !o.stream)
                    (if (left) |l| l[3] else u[0])
                else
                    u[i - 1];
                try put(&w, &codes, 0, u[i], from);
            }
            for (0..2) |c| {
                const from = if (left orelse up) |v| v[lights + c] else start;
                try put(&w, &codes, (c + 1) % 2, u[lights + c], from);
            }
        }
        try w.padWithOnes();
        try out.appendSlice(gpa, &.{ 0xFF, 0xD9 });
        return out.toOwnedSlice(gpa);
    }
    const comps: usize = o.components;
    const line = @as(usize, o.width) * comps;
    const initial: i32 = @as(i32, 1) << @intCast(o.precision - o.point_transform - 1);
    var first = true;
    var marker: u8 = 0;
    for (0..o.height) |y| {
        if (o.restart_lines != 0 and y != 0 and y % o.restart_lines == 0) {
            try w.padWithOnes();
            try out.appendSlice(gpa, &.{ 0xFF, 0xD0 + marker });
            marker = (marker + 1) % 8;
            first = true;
        }
        for (0..line) |i| {
            const c = i % comps;
            const x = i / comps;
            const v: i32 = values[y * line + i];
            const pred: i32 = if (x == 0)
                (if (first) initial else values[(y - 1) * line + i])
            else if (first or o.predictor == 1)
                values[y * line + i - comps]
            else blk: {
                const a: i32 = values[y * line + i - comps];
                const b: i32 = values[(y - 1) * line + i];
                const cc: i32 = values[(y - 1) * line + i - comps];
                break :blk switch (o.predictor) {
                    2 => b,
                    3 => cc,
                    4 => a + b - cc,
                    5 => a + @divFloor(b - cc, 2),
                    6 => b + @divFloor(a - cc, 2),
                    else => @divFloor(a + b, 2),
                };
            };
            try put(&w, &codes, c % 2, v, pred);
        }
        first = false;
    }
    try w.padWithOnes();
    try out.appendSlice(gpa, &.{ 0xFF, 0xD9 });
    return out.toOwnedSlice(gpa);
}

/// MSB-first bits with JPEG byte stuffing (0xFF is followed by 0x00).
const StuffedBits = struct {
    gpa: Allocator,
    out: *std.ArrayList(u8),
    acc: u32 = 0,
    n: u6 = 0,

    fn put(w: *StuffedBits, value: u32, bits: u6) Allocator.Error!void {
        for (0..bits) |k| {
            w.acc = (w.acc << 1) | ((value >> @intCast(bits - 1 - k)) & 1);
            w.n += 1;
            if (w.n == 8) {
                const byte: u8 = @truncate(w.acc);
                try w.out.append(w.gpa, byte);
                if (byte == 0xFF) try w.out.append(w.gpa, 0x00);
                w.acc = 0;
                w.n = 0;
            }
        }
    }

    fn padWithOnes(w: *StuffedBits) Allocator.Error!void {
        if (w.n > 0) try w.put(0xFF, 8 - w.n);
    }
};

/// What `dngFile` writes.
pub const DngOptions = struct {
    width: u32,
    height: u32,
    bits: u5 = 16,
    /// 1: a 2×2 RGGB colour filter array; 3: linear raw.
    samples: u8 = 1,
    /// With one sample: a monochrome sensor's linear raw instead of the array.
    grey: bool = false,
    compression: enum { none, lossless_jpeg } = .none,
    /// Tile size; strips when null.
    tile: ?[2]u32 = null,
    rows_per_strip: ?u32 = null,
    predictor: u3 = 1,
    /// Lossless JPEG lines of half the chunk's width with twice the components, as some
    /// converters write them.
    split_lines: bool = false,
    endian: Endian = .little,
    /// More fields for the raw IFD (levels, linearization, areas...).
    extra: []const TiffBuilder.Field = &.{},
    /// More fields for IFD0 (colour, camera model...).
    ifd0_extra: []const TiffBuilder.Field = &.{},
    /// An EXIF and a GPS IFD with these fields, when given.
    exif: []const TiffBuilder.Field = &.{},
    gps: []const TiffBuilder.Field = &.{},
};

/// A DNG: IFD0 a 16×16 RGB thumbnail with DNGVersion, its SubIFD the raw image holding
/// `values` (`width * height * samples`, each below 2^bits). Owned by the caller.
pub fn dngFile(gpa: Allocator, values: []const u16, o: DngOptions) (Allocator.Error || error{Unencodable})![]u8 {
    var b: TiffBuilder = try .init(gpa, o.endian, false);
    defer b.deinit();
    const cw: u32 = if (o.tile) |t| t[0] else o.width;
    const ch: u32 = if (o.tile) |t| t[1] else (o.rows_per_strip orelse o.height);
    const across = (o.width + cw - 1) / cw;
    const down = (o.height + ch - 1) / ch;
    const s: usize = o.samples;

    var offsets: std.ArrayList(u32) = .empty;
    defer offsets.deinit(gpa);
    var counts: std.ArrayList(u32) = .empty;
    defer counts.deinit(gpa);
    var chunk: std.ArrayList(u16) = .empty;
    defer chunk.deinit(gpa);
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    for (0..down) |dy| for (0..across) |dx| {
        // The chunk's values; tiles overhanging the image are padded with zeros.
        const rows: usize = if (o.tile != null) ch else @min(ch, o.height - dy * ch);
        chunk.clearRetainingCapacity();
        for (0..rows) |y| for (0..cw) |x| for (0..s) |c| {
            const iy = dy * ch + y;
            const ix = dx * cw + x;
            try chunk.append(gpa, if (iy < o.height and ix < o.width) values[(iy * o.width + ix) * s + c] else 0);
        };
        bytes.clearRetainingCapacity();
        switch (o.compression) {
            .none => for (0..rows) |y| {
                var bw: BitWriter = .{ .gpa = gpa };
                defer bw.out.deinit(gpa);
                for (chunk.items[y * cw * s ..][0 .. cw * s]) |v| switch (o.bits) {
                    8 => try bw.out.append(gpa, @intCast(v)),
                    16 => {
                        var two: [2]u8 = undefined;
                        std.mem.writeInt(u16, &two, v, o.endian);
                        try bw.out.appendSlice(gpa, &two);
                    },
                    else => try bw.put(v, o.bits),
                };
                try bw.flush(); // every row starts on a byte
                try bytes.appendSlice(gpa, bw.out.items);
            },
            .lossless_jpeg => {
                const lines_split = o.split_lines and cw % 2 == 0;
                const jpeg = try losslessJpeg(gpa, chunk.items, .{
                    .width = @intCast(if (lines_split) cw / 2 else cw),
                    .height = @intCast(rows),
                    .components = @intCast(if (lines_split) s * 2 else s),
                    .precision = @max(2, o.bits),
                    .predictor = o.predictor,
                });
                defer gpa.free(jpeg);
                try bytes.appendSlice(gpa, jpeg);
            },
        }
        try offsets.append(gpa, @intCast(try b.blob(bytes.items)));
        try counts.append(gpa, @intCast(bytes.items.len));
    };

    var fields: std.ArrayList(TiffBuilder.Field) = .empty;
    defer fields.deinit(gpa);
    const bits_values = [4]u16{ o.bits, o.bits, o.bits, o.bits };
    try fields.appendSlice(gpa, &.{
        .{ .tag = 254, .value = .{ .longs = &.{0} } },
        .{ .tag = 256, .value = .{ .longs = &.{o.width} } },
        .{ .tag = 257, .value = .{ .longs = &.{o.height} } },
        .{ .tag = 258, .value = .{ .shorts = bits_values[0..s] } },
        .{ .tag = 259, .value = .{ .shorts = &.{@as(u16, if (o.compression == .none) 1 else 7)} } },
        .{ .tag = 262, .value = .{ .shorts = &.{@as(u16, if (o.samples == 1 and !o.grey) 32803 else 34892)} } },
        .{ .tag = 277, .value = .{ .shorts = &.{o.samples} } },
    });
    if (o.samples == 1 and !o.grey) try fields.appendSlice(gpa, &.{
        .{ .tag = 33421, .value = .{ .shorts = &.{ 2, 2 } } },
        .{ .tag = 33422, .value = .{ .bytes = &.{ 0, 1, 1, 2 } } },
    });
    if (o.tile) |t| {
        try fields.appendSlice(gpa, &.{
            .{ .tag = 322, .value = .{ .longs = &.{t[0]} } },
            .{ .tag = 323, .value = .{ .longs = &.{t[1]} } },
            .{ .tag = 324, .value = .{ .longs = offsets.items } },
            .{ .tag = 325, .value = .{ .longs = counts.items } },
        });
    } else {
        try fields.appendSlice(gpa, &.{
            .{ .tag = 273, .value = .{ .longs = offsets.items } },
            .{ .tag = 278, .value = .{ .longs = &.{ch} } },
            .{ .tag = 279, .value = .{ .longs = counts.items } },
        });
    }
    try fields.appendSlice(gpa, o.extra);
    const raw_ifd = try b.ifd(fields.items);

    const thumb = try b.blob(&(@as([16 * 16 * 3]u8, @splat(128))));
    fields.clearRetainingCapacity();
    try fields.appendSlice(gpa, &.{
        .{ .tag = 254, .value = .{ .longs = &.{1} } },
        .{ .tag = 256, .value = .{ .shorts = &.{16} } },
        .{ .tag = 257, .value = .{ .shorts = &.{16} } },
        .{ .tag = 258, .value = .{ .shorts = &.{ 8, 8, 8 } } },
        .{ .tag = 259, .value = .{ .shorts = &.{1} } },
        .{ .tag = 262, .value = .{ .shorts = &.{2} } },
        .{ .tag = 271, .value = .{ .ascii = "Bayerz\x00" } },
        .{ .tag = 273, .value = .{ .longs = &.{@intCast(thumb)} } },
        .{ .tag = 277, .value = .{ .shorts = &.{3} } },
        .{ .tag = 279, .value = .{ .longs = &.{16 * 16 * 3} } },
        .{ .tag = 330, .value = .{ .ifds = &.{raw_ifd} } },
        .{ .tag = 50706, .value = .{ .bytes = &.{ 1, 4, 0, 0 } } },
    });
    try fields.appendSlice(gpa, o.ifd0_extra);
    var exif_at: [1]u32 = undefined;
    var gps_at: [1]u32 = undefined;
    if (o.exif.len != 0) {
        exif_at[0] = @intCast(try b.ifd(o.exif));
        try fields.append(gpa, .{ .tag = 34665, .value = .{ .longs = &exif_at } });
    }
    if (o.gps.len != 0) {
        gps_at[0] = @intCast(try b.ifd(o.gps));
        try fields.append(gpa, .{ .tag = 34853, .value = .{ .longs = &gps_at } });
    }
    const ifd0 = try b.ifd(fields.items);
    b.setFirstIfd(ifd0);
    return b.finish();
}

pub const FlatJpegOptions = struct {
    width: u16,
    height: u16,
    /// 1 or 3.
    components: u8 = 3,
    /// The first component's sampling factors; the others' are 1 × 1.
    h: u8 = 1,
    v: u8 = 1,
    /// MCUs between restart markers; 0: none.
    restart: u16 = 0,
    /// An Adobe marker saying the three components are RGB.
    rgb: bool = false,
};

/// A baseline JPEG whose every block is flat, of the mean given in `planes` (one per component,
/// laid out as `jpeg_small` keeps them: rows of `mcux * h` blocks, `mcuy * v` rows), written
/// apart from any encoder: quantization 1, a DC table of 4-bit codes, an AC table whose one
/// code is the end of block. Owned by the caller.
pub fn flatJpeg(gpa: Allocator, planes: []const []const u8, o: FlatJpegOptions) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const be16 = struct {
        fn f(list: *std.ArrayList(u8), a: Allocator, v: usize) Allocator.Error!void {
            try list.appendSlice(a, &.{ @intCast(v >> 8), @truncate(v) });
        }
    }.f;
    try out.appendSlice(gpa, &.{ 0xFF, 0xD8 });
    if (o.rgb) {
        try out.appendSlice(gpa, &.{ 0xFF, 0xEE, 0, 14 });
        try out.appendSlice(gpa, "Adobe");
        try out.appendSlice(gpa, &.{ 0, 100, 0, 0, 0, 0, 0 });
    }
    // Quantization: every entry 1.
    try out.appendSlice(gpa, &.{ 0xFF, 0xDB, 0, 67, 0 });
    try out.appendNTimes(gpa, 1, 64);
    // DC: twelve 4-bit codes, for 0 to 11; AC: one 1-bit code, the end of block.
    try out.appendSlice(gpa, &.{ 0xFF, 0xC4 });
    try be16(&out, gpa, 2 + 17 + 12 + 17 + 1);
    try out.appendSlice(gpa, &.{ 0x00, 0, 0, 0, 12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
    try out.appendSlice(gpa, &.{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 });
    try out.appendSlice(gpa, &.{ 0x10, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x00 });
    if (o.restart != 0) {
        try out.appendSlice(gpa, &.{ 0xFF, 0xDD, 0, 4 });
        try be16(&out, gpa, o.restart);
    }
    try out.appendSlice(gpa, &.{ 0xFF, 0xC0 });
    try be16(&out, gpa, 8 + 3 * @as(usize, o.components));
    try out.append(gpa, 8);
    try be16(&out, gpa, o.height);
    try be16(&out, gpa, o.width);
    try out.append(gpa, o.components);
    for (0..o.components) |c| try out.appendSlice(gpa, &.{ @intCast(c + 1), if (c == 0) o.h << 4 | o.v else 0x11, 0 });
    try out.appendSlice(gpa, &.{ 0xFF, 0xDA });
    try be16(&out, gpa, 6 + 2 * @as(usize, o.components));
    try out.append(gpa, o.components);
    for (0..o.components) |c| try out.appendSlice(gpa, &.{ @intCast(c + 1), 0x00 });
    try out.appendSlice(gpa, &.{ 0, 63, 0 });

    const one = o.components == 1;
    const h: usize = if (one) 1 else o.h;
    const v: usize = if (one) 1 else o.v;
    const mcux = (@as(usize, o.width) + 8 * h - 1) / (8 * h);
    const mcuy = (@as(usize, o.height) + 8 * v - 1) / (8 * v);
    var acc: u32 = 0;
    var nbits: u5 = 0;
    const Bits = struct {
        fn put(list: *std.ArrayList(u8), a: Allocator, accp: *u32, n: *u5, value: u32, len: u5) Allocator.Error!void {
            var i = len;
            while (i > 0) {
                i -= 1;
                accp.* = accp.* << 1 | ((value >> i) & 1);
                n.* += 1;
                if (n.* == 8) {
                    const byte: u8 = @intCast(accp.* & 0xff);
                    try list.append(a, byte);
                    if (byte == 0xff) try list.append(a, 0);
                    accp.* = 0;
                    n.* = 0;
                }
            }
        }
    };
    var pred: [3]i32 = @splat(0);
    var restart_n: u8 = 0;
    var mcu: usize = 0;
    for (0..mcuy) |my| for (0..mcux) |mx| {
        if (o.restart != 0 and mcu > 0 and mcu % o.restart == 0) {
            if (nbits > 0) try Bits.put(&out, gpa, &acc, &nbits, 0xff, 8 - nbits);
            try out.appendSlice(gpa, &.{ 0xFF, 0xD0 + restart_n });
            restart_n = (restart_n + 1) % 8;
            pred = @splat(0);
        }
        mcu += 1;
        for (0..o.components) |c| {
            const ch: usize = if (c == 0) h else 1;
            const cv: usize = if (c == 0) v else 1;
            const stride = mcux * ch;
            for (0..cv) |by| for (0..ch) |bx| {
                const mean: i32 = planes[c][(my * cv + by) * stride + mx * ch + bx];
                const coef = (mean - 128) * 8;
                const diff = coef - pred[c];
                pred[c] = coef;
                const mag: u32 = @abs(diff);
                const size: u5 = if (mag == 0) 0 else @intCast(32 - @clz(mag));
                try Bits.put(&out, gpa, &acc, &nbits, size, 4);
                if (size > 0) {
                    const bits: u32 = if (diff >= 0) @intCast(diff) else @intCast(diff + (@as(i32, 1) << size) - 1);
                    try Bits.put(&out, gpa, &acc, &nbits, bits, size);
                }
                try Bits.put(&out, gpa, &acc, &nbits, 0, 1);
            };
        }
    };
    if (nbits > 0) try Bits.put(&out, gpa, &acc, &nbits, 0xff, 8 - nbits);
    try out.appendSlice(gpa, &.{ 0xFF, 0xD9 });
    return out.toOwnedSlice(gpa);
}

/// The layouts `rw2Data` writes, by Panasonic's raw format.
pub const Rw2Layout = enum { format4, format5_12, format5_14, format6_12, format6_14, format7_12, format7_14, format8, old_words, old_chunks };

/// Panasonic's samples per 16-byte chunk.
fn rw2PerChunk(layout: Rw2Layout) u32 {
    return switch (layout) {
        .format4, .format6_12 => 14,
        .format6_14 => 11,
        .format5_12, .format7_12, .old_chunks => 10,
        .format5_14, .format7_14 => 9,
        .format8 => 2,
        .old_words => 8, // sixteen bytes too
    };
}

/// RW2 sensor data for `pixels` (rows of `width`), as the file stores it: the inverse of
/// `rw2.decode`'s layouts, written apart from them so that a shared mistake cannot hide.
/// Formats 4 and 5 fill whole blocks of 0x4000 bytes, each stored with its two parts swapped;
/// 6 and 7 are rows of chunks. Format 4 codes every value as a step of at most 127 from the
/// last of its parity, at scale 1; format 6 as a step of −128 to 127 above a base of 128 at
/// 12 bits, −512 to 511 above 512 at 14. Fails with `error.Unencodable`
/// on samples a layout cannot express that way, or a width not of whole chunks. Owned by the
/// caller.
pub fn rw2Data(gpa: Allocator, layout: Rw2Layout, pixels: []const u16, width: u32) (Allocator.Error || error{Unencodable})![]u8 {
    const per = rw2PerChunk(layout);
    if (layout == .format8 or width % per != 0 or pixels.len % width != 0) return error.Unencodable;
    const chunks = pixels.len / per;
    // In reading order (formats 4 and 5), whole blocks.
    const blocks = layout == .format4 or layout == .format5_12 or layout == .format5_14;
    const size = if (!blocks) chunks * 16 else std.mem.alignForward(usize, chunks * 16, 0x4000);
    const out = try gpa.alloc(u8, size);
    errdefer gpa.free(out);
    @memset(out, 0);
    switch (layout) {
        .format8 => unreachable,
        .old_words => for (pixels, 0..) |v, k| std.mem.writeInt(u16, out[k * 2 ..][0..2], v << 4, .little),
        .format5_12, .format5_14, .format7_12, .format7_14, .old_chunks => {
            const bits: u7 = if (layout == .format5_14 or layout == .format7_14) 14 else 12;
            for (0..chunks) |c| {
                var v: u128 = 0;
                for (0..per) |k| v |= @as(u128, pixels[c * per + k]) << @intCast(k * bits);
                std.mem.writeInt(u128, out[c * 16 ..][0..16], v, .little);
            }
        },
        .format6_12, .format6_14 => for (0..chunks) |c| {
            const wide = layout == .format6_14;
            const first_bits: u7 = if (wide) 14 else 12;
            const step_bits: u7 = if (wide) 10 else 8;
            const base: i64 = if (wide) 0x200 else 0x80;
            var w: FieldWriter = .{};
            var last: [2]u32 = .{ 0, 0 };
            for (0..per) |i| {
                const target = @as(u32, pixels[c * per + i]) + 15;
                if (i % 3 == 2) w.put(0, 2); // scale 1
                if (i < 2) {
                    if (target == 15 or target >> @intCast(first_bits) != 0) return error.Unencodable;
                    w.put(target, first_bits);
                } else {
                    // Added to the last value less the base: needs a last value above it.
                    const step = @as(i64, target) - last[i & 1] + base;
                    if (last[i & 1] <= base or step < 0 or step >> @intCast(step_bits) != 0) return error.Unencodable;
                    w.put(@intCast(step), step_bits);
                }
                last[i & 1] = target;
            }
            std.mem.writeInt(u128, out[c * 16 ..][0..16], w.v, .little);
        },
        .format4 => {
            var w: Format4Writer = .{ .out = out };
            for (0..pixels.len / width) |y| {
                const row = pixels[y * width ..][0..width];
                var last: [2]i64 = .{ 0, 0 };
                for (row, 0..) |v, x| {
                    const i = x % 14;
                    if (i % 3 == 2) w.put(0, 2); // scale 1
                    if (i < 2) {
                        // A first value: its high 8 bits (not zero), then its low 4.
                        if (v >> 4 == 0 or v > 0xFFF) return error.Unencodable;
                        w.put(v >> 4, 8);
                        w.put(v & 15, 4);
                    } else {
                        // A step: the last value less 128, plus 1 to 255 (the last at least 128).
                        const step = @as(i64, v) - last[i & 1] + 128;
                        if (last[i & 1] < 128 or step < 1 or step > 255) return error.Unencodable;
                        w.put(@intCast(step), 8);
                    }
                    last[i & 1] = v;
                }
            }
        },
    }
    if (blocks) {
        // Reading order back to the file's: each block's second part first.
        var tmp: [0x4000]u8 = undefined;
        var at: usize = 0;
        while (at < out.len) : (at += 0x4000) {
            const b = out[at..][0..0x4000];
            @memcpy(&tmp, b);
            @memcpy(b[0x1FF8..], tmp[0 .. 0x4000 - 0x1FF8]);
            @memcpy(b[0..0x1FF8], tmp[0x4000 - 0x1FF8 ..]);
        }
    }
    return out;
}

/// Fields from the top of a 128-bit chunk down.
const FieldWriter = struct {
    v: u128 = 0,
    left: u8 = 128,

    fn put(w: *FieldWriter, value: u32, bits: u7) void {
        w.left -= bits;
        w.v |= @as(u128, value) << @intCast(w.left);
    }
};

/// Format 4's bits: each block of 0x4000 bytes read in 16-byte chunks, each chunk taken as a
/// little-endian number from its top bit down.
const Format4Writer = struct {
    out: []u8,
    /// Bits written so far.
    written: usize = 0,

    fn put(w: *Format4Writer, value: u32, bits: u6) void {
        for (0..bits) |k| {
            // The k-th bit from the top of the value goes to the next bit down of its chunk.
            const bit = (value >> @intCast(bits - 1 - k)) & 1;
            const chunk = w.written / 128;
            const in_chunk = 127 - w.written % 128;
            if (bit != 0) w.out[chunk * 16 + in_chunk / 8] |= @as(u8, 1) << @intCast(in_chunk % 8);
            w.written += 1;
        }
    }
};

/// Format 8's code as the GH6 writes it: each symbol's length and bits.
pub const rw2_huffman_lengths = [17]u16{ 10, 11, 8, 9, 7, 4, 4, 3, 3, 2, 3, 3, 4, 5, 6, 12, 12 };
pub const rw2_huffman_codes = [17]u16{ 0x3FE, 0x7FE, 0xFE, 0x1FE, 0x7E, 0xE, 0xC, 4, 2, 0, 3, 5, 0xD, 0x1E, 0x3E, 0xFFE, 0xFFF };

/// Format 8's stripes for `pixels` (rows of `width`, an even count), side by side with
/// `widths` (even, summing to `width`), stripe after stripe in the result; `bits[k]` gets
/// each stripe's length in bits. Every site is coded as a difference from the same site of
/// the quad before (top left, bottom left, top right, bottom right), a row's first quad from
/// the first two rows up, the very first from `initial`: k bits for a difference of k bits,
/// a negative one less 1 and without its sign, as JPEG does. Bits fill each byte from its
/// lowest up, each field from its highest down. Owned by the caller.
pub fn rw2Huffman(gpa: Allocator, pixels: []const u16, width: u32, widths: []const u32, initial: [4]u16, bits: []u64) (Allocator.Error || error{Unencodable})![]u8 {
    const height = pixels.len / width;
    if (height % 2 != 0) return error.Unencodable;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var left: usize = 0;
    for (widths, 0..) |w, s| {
        if (w % 2 != 0) return error.Unencodable;
        var stream: BitStream = .{};
        defer stream.bytes.deinit(gpa);
        var first: [4]i64 = .{ initial[0], initial[1], initial[2], initial[3] };
        var y: usize = 0;
        while (y < height) : (y += 2) {
            var last = first;
            var x: usize = 0;
            while (x < w) : (x += 2) {
                const at = y * width + left + x;
                const quad = [4]i64{ pixels[at], pixels[at + 1], pixels[at + width], pixels[at + width + 1] };
                for ([4]usize{ 0, 2, 1, 3 }) |slot| {
                    const d = quad[slot] - last[slot];
                    const k: u6 = if (d == 0) 0 else @intCast(64 - @clz(@abs(d)));
                    try stream.put(gpa, rw2_huffman_codes[k], @intCast(rw2_huffman_lengths[k]));
                    if (k != 0) {
                        const v: u64 = if (d > 0) @intCast(d) else @intCast(d + (@as(i64, 1) << k) - 1);
                        try stream.put(gpa, v, k);
                    }
                }
                last = quad;
                if (x == 0) first = quad;
            }
        }
        bits[s] = stream.count;
        try out.appendSlice(gpa, stream.bytes.items);
        left += w;
    }
    if (left != width) return error.Unencodable;
    return out.toOwnedSlice(gpa);
}

/// Bits from each byte's lowest up; a value from its highest bit down.
const BitStream = struct {
    bytes: std.ArrayList(u8) = .empty,
    count: u64 = 0,

    fn put(b: *BitStream, gpa: Allocator, value: u64, n: u6) Allocator.Error!void {
        var k = n;
        while (k > 0) {
            k -= 1;
            if (b.count % 8 == 0) try b.bytes.append(gpa, 0);
            if ((value >> k) & 1 != 0) b.bytes.items[b.bytes.items.len - 1] |= @as(u8, 1) << @intCast(b.count % 8);
            b.count += 1;
        }
    }
};

/// What `rw2File` writes besides the samples.
pub const Rw2Options = struct {
    layout: Rw2Layout = .format4,
    make: []const u8 = "Panasonic",
    model: []const u8 = "DC-TEST",
    /// Left, top, right, bottom (exclusive): the sensor borders and the camera's crop.
    borders: ?[4]u16 = null,
    crop: ?[4]u16 = null,
    /// Panasonic's pattern code: 1 RGGB, 2 GRBG, 3 GBRG, 4 BGGR.
    cfa: u16 = 1,
    /// Red, green, blue as written.
    black: [3]u16 = .{ 128, 129, 130 },
    /// The sensitivity; none written when null.
    iso: ?u16 = null,
    /// Red, green, blue multipliers; none written when null.
    wb: ?[3]u16 = .{ 512, 256, 384 },
    /// Format 8: the stripes' widths (one stripe when empty), first predictions, range and
    /// tone curve (shift codes, starts; none written when null).
    stripes: []const u32 = &.{},
    initial: [4]u16 = @splat(0),
    range: u16 = 0xFFFF,
    /// Format 8: the depth the file says.
    bits: u16 = 16,
    curve: ?struct { [6]u32, [6]u16 } = null,
    /// Tag 0x119's 16 words (the distortion); none written when null.
    distortion: ?[16]i16 = null,
    /// The maker note's fields, in a JpgFromRaw's EXIF; no JpgFromRaw when null.
    maker_note: ?[]const TiffBuilder.Field = null,
};

/// A small JPEG (a frame header only) whose EXIF holds a Panasonic maker note of `fields`.
/// Owned by the caller.
pub fn panasonicJpeg(gpa: Allocator, fields: []const TiffBuilder.Field) Allocator.Error![]u8 {
    var n: TiffBuilder = try .initHeader(gpa, .little, "Panasonic\x00\x00\x00");
    defer n.deinit();
    _ = try n.ifd(fields);
    const note = try n.finish();
    defer gpa.free(note);
    var b: TiffBuilder = try .init(gpa, .little, false);
    defer b.deinit();
    const exif = try b.ifd(&.{.{ .tag = 0x927C, .value = .{ .undef = note } }});
    b.setFirstIfd(try b.ifd(&.{.{ .tag = 0x8769, .value = .{ .longs = &.{@intCast(exif)} } }}));
    const tiff = try b.finish();
    defer gpa.free(tiff);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, "\xff\xd8\xff\xe1");
    var len: [2]u8 = undefined;
    std.mem.writeInt(u16, &len, @intCast(2 + 6 + tiff.len), .big);
    try out.appendSlice(gpa, &len);
    try out.appendSlice(gpa, "Exif\x00\x00");
    try out.appendSlice(gpa, tiff);
    try out.appendSlice(gpa, om1.preview[2..]);
    return out.toOwnedSlice(gpa);
}

/// The GH5 with the 12-60 mm at 27 mm: tag 0x119 as the camera wrote it.
pub const gh5_distortion = [16]i16{ -31872, -20298, 104, 477, -312, -160, 240, -20479, 86, 154, 434, 107, 3240, 654, -14400, -8506 };

/// Format 8's array tag: a 16-bit count, then `values` of `T`, zeros to `len` bytes.
fn rw2Array(gpa: Allocator, comptime T: type, values: []const T, len: usize) Allocator.Error![]u8 {
    const out = try gpa.alloc(u8, len);
    @memset(out, 0);
    std.mem.writeInt(u16, out[0..2], @intCast(values.len), .little);
    for (values, 0..) |v, k| std.mem.writeInt(T, out[2 + k * @sizeOf(T) ..][0..@sizeOf(T)], v, .little);
    return out;
}

/// A small RW2 ("IIU" header) with `rw2Data`'s samples. Owned by the caller.
pub fn rw2File(gpa: Allocator, pixels: []const u16, width: u32, o: Rw2Options) (Allocator.Error || error{Unencodable})![]u8 {
    const widths: []const u32 = if (o.stripes.len == 0) &.{width} else o.stripes;
    var stripe_bits: [12]u64 = undefined;
    if (widths.len > stripe_bits.len) return error.Unencodable;
    const data = if (o.layout == .format8)
        try rw2Huffman(gpa, pixels, width, widths, o.initial, &stripe_bits)
    else
        try rw2Data(gpa, o.layout, pixels, width);
    defer gpa.free(data);
    const height: u32 = @intCast(pixels.len / width);
    var b: TiffBuilder = try .initMagic(gpa, .little, "IIU\x00");
    defer b.deinit();
    const offset: u32 = @intCast(try b.blob(data));
    const format: u16, const bits: u16 = switch (o.layout) {
        .format4 => .{ 4, 12 },
        .format5_12 => .{ 5, 12 },
        .format5_14 => .{ 5, 14 },
        .format6_12 => .{ 6, 12 },
        .format6_14 => .{ 6, 14 },
        .format7_12 => .{ 7, 12 },
        .format7_14 => .{ 7, 14 },
        .format8 => .{ 8, o.bits },
        .old_words, .old_chunks => .{ 0, 12 },
    };
    const make = try std.mem.concat(gpa, u8, &.{ o.make, "\x00" });
    defer gpa.free(make);
    const model = try std.mem.concat(gpa, u8, &.{ o.model, "\x00" });
    defer gpa.free(model);
    var fields: std.ArrayList(TiffBuilder.Field) = .empty;
    defer fields.deinit(gpa);
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x02, .value = .{ .shorts = &.{@intCast(width)} } },
        .{ .tag = 0x03, .value = .{ .shorts = &.{@intCast(height)} } },
    });
    if (o.borders) |r| for (0..4) |k| {
        // Tags 4 to 7: top, left, bottom, right.
        const v = [4]u16{ r[1], r[0], r[3], r[2] };
        try fields.append(gpa, .{ .tag = @intCast(4 + k), .value = .{ .shorts = (&v[k])[0..1] } });
    };
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x09, .value = .{ .shorts = &.{o.cfa} } },
        .{ .tag = 0x0A, .value = .{ .shorts = &.{bits} } },
    });
    if (o.iso) |*v| try fields.append(gpa, .{ .tag = 0x17, .value = .{ .shorts = v[0..1] } });
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x1C, .value = .{ .shorts = o.black[0..1] } },
        .{ .tag = 0x1D, .value = .{ .shorts = o.black[1..2] } },
        .{ .tag = 0x1E, .value = .{ .shorts = o.black[2..3] } },
    });
    if (o.wb) |wb| try fields.appendSlice(gpa, &.{
        .{ .tag = 0x24, .value = .{ .shorts = wb[0..1] } },
        .{ .tag = 0x25, .value = .{ .shorts = wb[1..2] } },
        .{ .tag = 0x26, .value = .{ .shorts = wb[2..3] } },
    });
    if (format != 0) try fields.append(gpa, .{ .tag = 0x2D, .value = .{ .shorts = &.{format} } });
    const jpeg: ?[]u8 = if (o.maker_note) |f| try panasonicJpeg(gpa, f) else null;
    defer if (jpeg) |j| gpa.free(j);
    if (jpeg) |j| try fields.append(gpa, .{ .tag = 0x2E, .value = .{ .undef = j } });
    if (o.crop) |r| for (0..4) |k| {
        // Tags 0x2F to 0x32: top, left, bottom, right.
        const v = [4]u16{ r[1], r[0], r[3], r[2] };
        try fields.append(gpa, .{ .tag = @intCast(0x2F + k), .value = .{ .shorts = (&v[k])[0..1] } });
    };
    var arrays: std.ArrayList([]u8) = .empty;
    defer {
        for (arrays.items) |a| gpa.free(a);
        arrays.deinit(gpa);
    }
    if (o.layout == .format8) {
        var offsets: [12]u32 = undefined;
        var lefts: [12]u32 = undefined;
        var sizes: [12]u32 = undefined;
        var w16: [12]u16 = undefined;
        var h16: [12]u16 = undefined;
        var at: u32 = offset;
        var left: u32 = 0;
        for (widths, 0..) |w, k| {
            offsets[k] = at;
            lefts[k] = left;
            sizes[k] = @intCast(stripe_bits[k]);
            w16[k] = @intCast(w);
            h16[k] = @intCast(height);
            at += @intCast((stripe_bits[k] + 7) / 8);
            left += w;
        }
        const n = widths.len;
        var pairs: [17]u32 = undefined;
        for (&pairs, rw2_huffman_lengths, rw2_huffman_codes) |*p, l, c| p.* = l | @as(u32, c) << 16;
        const curve: struct { [6]u32, [6]u16 } = o.curve orelse .{ @splat(0x10000), @splat(0) };
        var starts: [6]u32 = undefined;
        for (&starts, curve[1]) |*p, v| p.* = @as(u32, v) << 16;
        try arrays.ensureTotalCapacity(gpa, 9);
        arrays.appendAssumeCapacity(try rw2Array(gpa, u32, &curve[0], 26));
        arrays.appendAssumeCapacity(try rw2Array(gpa, u32, &starts, 26));
        arrays.appendAssumeCapacity(try rw2Array(gpa, u32, &pairs, 70));
        arrays.appendAssumeCapacity(try rw2Array(gpa, u16, &@as([17]u16, @splat(0)), 36));
        arrays.appendAssumeCapacity(try rw2Array(gpa, u32, offsets[0..n], 50));
        arrays.appendAssumeCapacity(try rw2Array(gpa, u32, lefts[0..n], 50));
        arrays.appendAssumeCapacity(try rw2Array(gpa, u32, sizes[0..n], 50));
        arrays.appendAssumeCapacity(try rw2Array(gpa, u16, w16[0..n], 26));
        arrays.appendAssumeCapacity(try rw2Array(gpa, u16, h16[0..n], 26));
        const a = arrays.items;
        try fields.appendSlice(gpa, &.{
            .{ .tag = 0x39, .value = .{ .undef = a[0] } },
            .{ .tag = 0x3A, .value = .{ .undef = a[1] } },
            .{ .tag = 0x3B, .value = .{ .shorts = (&o.range)[0..1] } },
            .{ .tag = 0x3C, .value = .{ .shorts = o.initial[0..1] } },
            .{ .tag = 0x3D, .value = .{ .shorts = o.initial[1..2] } },
            .{ .tag = 0x3E, .value = .{ .shorts = o.initial[2..3] } },
            .{ .tag = 0x3F, .value = .{ .shorts = o.initial[3..4] } },
            .{ .tag = 0x40, .value = .{ .undef = a[2] } },
            .{ .tag = 0x41, .value = .{ .undef = a[3] } },
            .{ .tag = 0x42, .value = .{ .shorts = &.{@intCast(n)} } },
            .{ .tag = 0x44, .value = .{ .undef = a[4] } },
            .{ .tag = 0x45, .value = .{ .undef = a[5] } },
            .{ .tag = 0x46, .value = .{ .undef = a[6] } },
            .{ .tag = 0x47, .value = .{ .undef = a[7] } },
            .{ .tag = 0x48, .value = .{ .undef = a[8] } },
        });
    }
    try fields.appendSlice(gpa, &.{
        .{ .tag = 0x010F, .value = .{ .ascii = make } },
        .{ .tag = 0x0110, .value = .{ .ascii = model } },
        .{ .tag = 0x0112, .value = .{ .shorts = &.{1} } },
        .{ .tag = if (format != 0) 0x0118 else 0x0111, .value = .{ .longs = &.{offset} } },
        .{ .tag = if (format != 0) 0xFFFE else 0x0117, .value = .{ .longs = &.{@intCast(data.len)} } },
    });
    var words: [32]u8 = undefined;
    if (o.distortion) |d| {
        for (d, 0..) |v, k| std.mem.writeInt(i16, words[2 * k ..][0..2], v, .little);
        try fields.append(gpa, .{ .tag = 0x0119, .value = .{ .undef = &words } });
    }
    b.setFirstIfd(try b.ifd(fields.items));
    return b.finish();
}

/// The layouts `arwData` writes.
pub const ArwLayout = enum { plain16, packed12, blocks, tiles, columns };

/// ARW sensor data for `pixels` (rows of `width`), as the file stores it: the inverse of
/// `sony.decode`'s layouts, written apart from them so that a shared mistake cannot hide.
/// `blocks` takes 11-bit values; a block whose values need steps wider than one and are not
/// on them is `Unencodable`. `tiles` gives one tile of the whole picture.
pub fn arwData(gpa: Allocator, layout: ArwLayout, pixels: []const u16, width: u32) (Allocator.Error || error{Unencodable})![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const height = pixels.len / width;
    switch (layout) {
        .plain16 => for (pixels) |p| try out.appendSlice(gpa, &.{ @truncate(p), @intCast(p >> 8) }),
        .packed12 => for (0..pixels.len / 2) |k| {
            const a = pixels[k * 2];
            const b = pixels[k * 2 + 1];
            if (a > 0xFFF or b > 0xFFF) return error.Unencodable;
            try out.appendSlice(gpa, &.{ @truncate(a), @intCast(a >> 8 | (b & 0xF) << 4), @intCast(b >> 4) });
        },
        .blocks => for (0..pixels.len / 32) |pair| for (0..2) |parity| {
            var v: [16]u16 = undefined;
            for (&v, 0..) |*o, i| o.* = pixels[pair * 32 + i * 2 + parity];
            const at_max = std.mem.indexOfMax(u16, &v);
            // Another place than the highest's, even when all are equal.
            var at_min: usize = if (at_max == 0) 1 else 0;
            for (v, 0..) |x, i| if (i != at_max and x < v[at_min]) {
                at_min = i;
            };
            const max = v[at_max];
            const min = v[at_min];
            if (max > 0x7FF) return error.Unencodable;
            var step: u16 = 1;
            while (step < 16 and (max - min) / step >= 128) step *= 2;
            var word: u128 = max | @as(u128, min) << 11 | @as(u128, at_max) << 22 | @as(u128, at_min) << 26;
            var at: u7 = 30;
            for (v, 0..) |x, i| {
                if (i == at_max or i == at_min) continue;
                if ((x - min) % step != 0) return error.Unencodable;
                word |= @as(u128, (x - min) / step) << at;
                at +|= 7;
            }
            var b: [16]u8 = undefined;
            std.mem.writeInt(u128, &b, word, .little);
            try out.appendSlice(gpa, &b);
        },
        .tiles => {
            const quads = try gpa.alloc(u16, pixels.len);
            defer gpa.free(quads);
            for (pixels, 0..) |p, k| {
                const x = k % width;
                const y = k / width;
                quads[(y / 2 * (width / 2) + x / 2) * 4 + y % 2 * 2 + x % 2] = p;
            }
            out.deinit(gpa);
            out = .empty;
            return losslessJpeg(gpa, quads, .{ .width = @intCast(width / 2), .height = @intCast(height / 2), .components = 4, .precision = 14 });
        },
        .columns => {
            var w: BitWriter = .{ .gpa = gpa };
            errdefer w.out.deinit(gpa);
            var last: i32 = 0;
            for (0..width) |c| for (0..height) |k| {
                // Even rows, then odd ones, from the last column.
                const evens = (height + 1) / 2;
                const y = if (k < evens) k * 2 else (k - evens) * 2 + 1;
                const p: i32 = pixels[y * width + (width - 1 - c)];
                const d = p - last;
                last = p;
                const n: u5 = @intCast(32 - @clz(@abs(d)));
                switch (n) {
                    0 => try w.put(0b011, 3),
                    1 => try w.put(0b11, 2),
                    2 => try w.put(0b10, 2),
                    3 => try w.put(0b010, 3),
                    else => try w.put(1, n - 1),
                }
                if (n > 0) try w.put(@intCast(if (d > 0) d else d + (@as(i32, 1) << n) - 1), n);
            };
            try w.flush();
            // A last code may be looked for past its bits.
            try w.out.appendSlice(gpa, &.{ 0, 0 });
            return w.out.toOwnedSlice(gpa);
        },
    }
    return out.toOwnedSlice(gpa);
}

/// What `arwFile` writes besides the samples.
pub const ArwOptions = struct {
    layout: ArwLayout = .plain16,
    model: []const u8 = "ILCE-7M4\x00",
    /// More fields for the raw IFD, and in place of the ciphered part's.
    extra: []const TiffBuilder.Field = &.{},
    exif: []const TiffBuilder.Field = &.{},
    /// Fields of the ciphered IFD, each of more than four bytes; none: no such part.
    private: []const TiffBuilder.Field = &.{},
    tone_curve: [4]u16 = .{ 8000, 10400, 12900, 14100 },
    compression: ?u16 = null,
    samples: u16 = 1,
    /// Tiles ready made, side by side and then down, and their sides; in place of the pixels.
    tiles: []const []const u8 = &.{},
    tile: [2]u32 = .{ 0, 0 },
};

pub const arw_key = 0x3e01be63;

/// A small ARW: IFD0 with Sony's name, its SubIFD the raw image, and the ciphered part.
pub fn arwFile(gpa: Allocator, pixels: []const u16, width: u32, o: ArwOptions) (Allocator.Error || error{Unencodable})![]u8 {
    const height: u32 = @intCast(pixels.len / width);
    const data = if (o.tiles.len != 0) try gpa.dupe(u8, o.tiles[0]) else try arwData(gpa, o.layout, pixels, width);
    defer gpa.free(data);
    var b: TiffBuilder = try .init(gpa, .little, false);
    defer b.deinit();
    const at: u32 = @intCast(try b.blob(data));
    const places = try gpa.alloc(u32, @max(1, o.tiles.len) * 2);
    defer gpa.free(places);
    const offsets = places[0 .. places.len / 2];
    const counts = places[places.len / 2 ..];
    offsets[0] = at;
    counts[0] = @intCast(data.len);
    if (o.tiles.len != 0) for (o.tiles[1..], offsets[1..], counts[1..]) |t, *to, *n| {
        to.* = @intCast(try b.blob(t));
        n.* = @intCast(t.len);
    };

    var fields: std.ArrayList(TiffBuilder.Field) = .empty;
    defer fields.deinit(gpa);
    // The first bodies state eight rows fewer than they store.
    const stated = if (o.layout == .columns) height - 8 else height;
    const code: u16 = o.compression orelse switch (o.layout) {
        .plain16 => 1,
        .tiles => 7,
        else => 32767,
    };
    try fields.appendSlice(gpa, &.{
        .{ .tag = 256, .value = .{ .longs = &.{width} } },
        .{ .tag = 257, .value = .{ .longs = &.{stated} } },
        .{ .tag = 259, .value = .{ .shorts = &.{code} } },
        .{ .tag = 277, .value = .{ .shorts = &.{o.samples} } },
        .{ .tag = 33422, .value = .{ .bytes = &.{ 0, 1, 1, 2 } } },
    });
    if (o.layout == .blocks) try fields.append(gpa, .{ .tag = 0x7010, .value = .{ .shorts = &o.tone_curve } });
    if (o.layout == .tiles) try fields.appendSlice(gpa, &.{
        .{ .tag = 322, .value = .{ .longs = &.{if (o.tiles.len != 0) o.tile[0] else width} } },
        .{ .tag = 323, .value = .{ .longs = &.{if (o.tiles.len != 0) o.tile[1] else height} } },
        .{ .tag = 324, .value = .{ .longs = offsets } },
        .{ .tag = 325, .value = .{ .longs = counts } },
    }) else try fields.appendSlice(gpa, &.{
        .{ .tag = 273, .value = .{ .longs = &.{at} } },
        .{ .tag = 279, .value = .{ .longs = &.{@intCast(data.len)} } },
    });
    try fields.appendSlice(gpa, o.extra);
    const raw_ifd = try b.ifd(fields.items);

    fields.clearRetainingCapacity();
    var private_at: [4]u8 = @splat(0);
    if (o.private.len != 0) {
        const from = b.len();
        _ = try b.ifd(o.private);
        while ((b.len() - from) % 4 != 0) try b.out.append(gpa, 0);
        const part = b.out.items[@intCast(from)..];
        arwCipher(part);
        const pointer = try b.ifd(&.{
            .{ .tag = 0x7200, .value = .{ .longs = &.{@intCast(from)} } },
            .{ .tag = 0x7201, .value = .{ .longs = &.{@intCast(b.len() - from)} } },
            .{ .tag = 0x7221, .value = .{ .longs = &.{arw_key} } },
        });
        std.mem.writeInt(u32, &private_at, @intCast(pointer), .little);
    }
    var exif_at: [1]u32 = undefined;
    try fields.appendSlice(gpa, &.{
        .{ .tag = 271, .value = .{ .ascii = "SONY\x00" } },
        .{ .tag = 272, .value = .{ .ascii = o.model } },
        .{ .tag = 330, .value = .{ .longs = &.{@intCast(raw_ifd)} } },
    });
    if (o.exif.len != 0) {
        exif_at[0] = @intCast(try b.ifd(o.exif));
        try fields.append(gpa, .{ .tag = 34665, .value = .{ .longs = &exif_at } });
    }
    try fields.append(gpa, .{ .tag = 0xC634, .value = .{ .bytes = &private_at } });
    b.setFirstIfd(try b.ifd(fields.items));
    return b.finish();
}

/// Sony's cipher with `arw_key`, the whole key stream made first: k[n] = k[n - 127] ^ k[n - 63]
/// after the first 127 words.
fn arwCipher(data: []u8) void {
    var k: [2048]u32 = undefined;
    var seed: u32 = arw_key;
    for (k[0..4]) |*w| {
        seed = seed *% 48828125 +% 1;
        w.* = seed;
    }
    k[3] = k[3] << 1 | (k[0] ^ k[2]) >> 31;
    for (4..127) |i| k[i] = (k[i - 4] ^ k[i - 2]) << 1 | (k[i - 3] ^ k[i - 1]) >> 31;
    for (127..k.len) |i| k[i] = k[i - 127] ^ k[i - 63];
    for (0..data.len / 4) |i| {
        const w = k[127 + i];
        for (data[i * 4 ..][0..4], 0..) |*c, j| c.* ^= @truncate(w >> @intCast(24 - 8 * j));
    }
}

/// What `cr2File` writes besides the samples.
pub const Cr2Options = struct {
    model: []const u8 = "Canon EOS 70D\x00",
    /// Slices before the last, their width, the last one's; null leaves the field out.
    slices: ?[3]u16 = null,
    components: u8 = 2,
    precision: u8 = 14,
    /// Fields of the raw IFD, in place of the usual pattern (RGGB) and kind (whole size).
    raw: []const TiffBuilder.Field = &.{
        .{ .tag = 0xC5E0, .value = .{ .longs = &.{1} } },
        .{ .tag = 0xC6C5, .value = .{ .longs = &.{1} } },
    },
    iso: u16 = 200,
    /// The size of the camera's own picture.
    size: [2]u32 = .{ 0, 0 },
    /// Fields of Canon's maker note.
    note: []const TiffBuilder.Field = &.{},
    /// Samples ready made, in place of the pixels'.
    jpeg: ?[]const u8 = null,
};

/// A small CR2: four IFDs in a chain, the last with the samples in slices as a lossless JPEG, and
/// Canon's maker note.
pub fn cr2File(gpa: Allocator, pixels: []const u16, width: u32, o: Cr2Options) Allocator.Error![]u8 {
    const height = pixels.len / width;
    // The samples in the order of the stream.
    const stream = try gpa.alloc(u16, pixels.len);
    defer gpa.free(stream);
    const s: [3]u16 = o.slices orelse .{ 0, 0, @intCast(width) };
    var n: usize = 0;
    if (o.jpeg == null) for (0..s[0] + 1) |k| {
        const left = k * s[1];
        const wide: usize = if (k < s[0]) s[1] else s[2];
        for (0..height) |y| {
            @memcpy(stream[n..][0..wide], pixels[y * width + left ..][0..wide]);
            n += wide;
        }
    };
    std.debug.assert(o.jpeg != null or n == stream.len);
    const jpeg = if (o.jpeg) |j| try gpa.dupe(u8, j) else try losslessJpeg(gpa, stream, .{
        .width = @intCast(width / o.components),
        .height = @intCast(height),
        .components = o.components,
        .precision = o.precision,
    });
    defer gpa.free(jpeg);

    var b: TiffBuilder = try .initHeader(gpa, .little, "II*\x00\x00\x00\x00\x00CR\x02\x00\x00\x00\x00\x00");
    defer b.deinit();
    const at: u32 = @intCast(try b.blob(jpeg));
    const note_at = if (o.note.len == 0) 0 else try b.ifd(o.note);
    const exif_at: u32 = @intCast(try b.ifd(&.{
        .{ .tag = 0x8827, .value = .{ .shorts = &.{o.iso} } },
        .{ .tag = 0x927C, .value = .{ .undef = "a maker note" } },
        .{ .tag = 0xA002, .value = .{ .longs = o.size[0..1] } },
        .{ .tag = 0xA003, .value = .{ .longs = o.size[1..2] } },
    }));
    if (o.note.len != 0) b.setField(exif_at, 1, note_at);
    const first = try b.ifd(&.{
        .{ .tag = 271, .value = .{ .ascii = "Canon\x00" } },
        .{ .tag = 272, .value = .{ .ascii = o.model } },
        .{ .tag = 34665, .value = .{ .longs = &.{exif_at} } },
    });
    b.setFirstIfd(first);
    var last = first;
    for (0..2) |_| {
        const small = try b.ifd(&.{.{ .tag = 259, .value = .{ .shorts = &.{6} } }});
        b.setNext(last, small);
        last = small;
    }
    var fields: std.ArrayList(TiffBuilder.Field) = .empty;
    defer fields.deinit(gpa);
    try fields.appendSlice(gpa, &.{
        .{ .tag = 259, .value = .{ .shorts = &.{6} } },
        .{ .tag = 273, .value = .{ .longs = &.{at} } },
        .{ .tag = 279, .value = .{ .longs = &.{@intCast(jpeg.len)} } },
    });
    if (o.slices) |*v| try fields.append(gpa, .{ .tag = 0xC640, .value = .{ .shorts = v } });
    try fields.appendSlice(gpa, o.raw);
    b.setNext(last, try b.ifd(fields.items));
    return b.finish();
}

/// How `nefFile` lays the samples; the names are `nikon.Layout`'s.
pub const NefLayout = enum { words, high_words, packed12, padded12, swapped12, low12, low14, compressed };

/// Nikon's six Huffman tables as codes, for the encoder: number of codes by length, what each says.
const nef_tables = [6]struct { []const u8, []const u8 }{
    .{ &.{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 1 }, &.{ 5, 4, 3, 6, 2, 7, 1, 0, 8, 9, 11, 10, 12 } },
    .{ &.{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 2 }, &.{ 0x39, 0x5A, 0x38, 0x27, 0x16, 5, 4, 3, 2, 1, 0, 11, 12, 12 } },
    .{ &.{ 0, 1, 4, 2, 3, 1, 2 }, &.{ 5, 4, 6, 3, 7, 2, 8, 1, 9, 0, 10, 11, 12 } },
    .{ &.{ 0, 1, 4, 3, 1, 1, 1, 1, 1, 2 }, &.{ 5, 6, 4, 7, 8, 3, 9, 2, 1, 0, 10, 11, 12, 13, 14 } },
    .{ &.{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 1, 2 }, &.{ 8, 0x5C, 0x4B, 0x3A, 0x29, 7, 6, 5, 4, 3, 2, 1, 0, 13, 14 } },
    .{ &.{ 0, 1, 4, 2, 2, 3, 1, 2 }, &.{ 7, 6, 8, 5, 9, 4, 10, 3, 11, 12, 2, 0, 1, 13, 14 } },
};

/// `values` (before the camera's curve) in Nikon's compression: with table `table`, the one after it
/// from row `split` on (0: never). `first` are the values the first two columns are told from.
pub fn nefCompress(gpa: Allocator, values: []const u16, width: usize, table: usize, split: usize, first: [4]u16) (Allocator.Error || error{Unencodable})![]u8 {
    var w: BitWriter = .{ .gpa = gpa };
    errdefer w.out.deinit(gpa);
    var up: [4]i32 = undefined;
    for (&up, first) |*o, v| o.* = v;
    for (0..values.len / width) |y| {
        const t = nef_tables[if (split != 0 and y >= split) table + 1 else table];
        for (0..width) |x| {
            const v: i32 = values[y * width + x];
            const before: i32 = if (x < 2) up[y % 2 * 2 + x] else values[y * width + x - 2];
            if (x < 2) up[y % 2 * 2 + x] = v;
            const d = v - before;
            const len: u8 = if (d == 0) 0 else @intCast(32 - @clz(@abs(d)));
            // The code of the first symbol that says `len` and leaves nothing out.
            var code: u32 = 0;
            var k: usize = 0;
            const put = for (t[0], 1..) |count, length| {
                const hit = for (0..count) |i| {
                    if (t[1][k + i] == len) break i;
                } else null;
                if (hit) |i| {
                    try w.put(code + i, @intCast(length));
                    break true;
                }
                k += count;
                code = (code + count) << 1;
            } else false;
            if (!put) return error.Unencodable;
            if (len != 0) {
                const low: i32 = if (d < 0) d + (@as(i32, 1) << @intCast(len)) - 1 else d;
                try w.put(@intCast(low), @intCast(len));
            }
        }
    }
    try w.flush();
    return w.out.toOwnedSlice(gpa);
}

/// `pixels` packed as `layout`, row after row.
fn nefPack(gpa: Allocator, layout: NefLayout, endian: Endian, pixels: []const u16, width: usize) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var y: usize = 0;
    while (y < pixels.len) : (y += width) {
        const row = pixels[y..][0..width];
        const from = out.items.len;
        switch (layout) {
            .words, .high_words => for (row) |v| {
                var b: [2]u8 = undefined;
                if (layout == .words) std.mem.writeInt(u16, &b, v, endian) else std.mem.writeInt(u16, &b, v << 4, .big);
                try out.appendSlice(gpa, &b);
            },
            .packed12, .padded12, .swapped12 => {
                var w: BitWriter = .{ .gpa = gpa };
                defer w.out.deinit(gpa);
                for (row, 0..) |v, x| {
                    try w.put(v, 12);
                    if (layout == .padded12 and x % 10 == 9) try w.put(0, 8);
                }
                try w.flush();
                if (layout == .padded12) while (w.out.items.len % 16 != 0) try w.out.append(gpa, 0);
                if (layout == .swapped12) for (0..w.out.items.len / 4) |k| std.mem.reverse(u8, w.out.items[k * 4 ..][0..4]);
                try out.appendSlice(gpa, w.out.items);
            },
            .low12, .low14 => {
                var held: u64 = 0;
                var n: u6 = 0;
                for (row) |v| {
                    held |= @as(u64, v) << n;
                    n += if (layout == .low12) 12 else 14;
                    while (n >= 8) : (n -= 8) {
                        try out.append(gpa, @truncate(held));
                        held >>= 8;
                    }
                }
                if (n != 0) try out.append(gpa, @truncate(held));
                while ((out.items.len - from) % 16 != 0) try out.append(gpa, 0);
            },
            .compressed => unreachable,
        }
    }
    return out.toOwnedSlice(gpa);
}

/// What `nefFile` writes besides the samples.
pub const NefOptions = struct {
    model: []const u8 = "NIKON D7\x00",
    endian: Endian = .big,
    bits: u16 = 14,
    layout: NefLayout = .compressed,
    /// TIFF's code; null is the layout's usual one.
    code: ?u32 = null,
    rows_per_strip: u32 = 0,
    /// Compressed samples ready made, in place of the pixels'.
    data: ?[]const u8 = null,
    cfa: []const u8 = &.{ 0, 1, 1, 2 },
    /// Fields of the maker note.
    note: []const TiffBuilder.Field = &.{},
    /// How the note starts: a TIFF of its own, an IFD after eight bytes, a bare IFD.
    style: enum { tiff, after, bare } = .tiff,
    /// Whether the Exif says ISO 200.
    exif_iso: bool = true,
    /// Fields of the raw IFD's own note (0xC7D5).
    raw_note: []const TiffBuilder.Field = &.{},
};

/// A note that is a TIFF of its own after "Nikon", its offsets counted from that TIFF.
fn nefNote(gpa: Allocator, endian: Endian, fields: []const TiffBuilder.Field) Allocator.Error![]u8 {
    var b: TiffBuilder = try .init(gpa, endian, false);
    defer b.deinit();
    b.setFirstIfd(try b.ifd(fields));
    return std.mem.concat(gpa, u8, &.{ "Nikon\x00\x02\x10\x00\x00", b.out.items });
}

/// A small NEF: a picture's IFD first, the samples in its second SubIFD, Nikon's maker note.
pub fn nefFile(gpa: Allocator, pixels: []const u16, width: u32, o: NefOptions) (Allocator.Error || error{Unencodable})![]u8 {
    const height: u32 = @intCast(pixels.len / width);
    const data = if (o.data) |d| try gpa.dupe(u8, d) else if (o.layout == .compressed)
        try nefCompress(gpa, pixels, width, if (o.bits == 14) 5 else 2, 0, .{ 8, 8, 8, 8 })
    else
        try nefPack(gpa, o.layout, o.endian, pixels, width);
    defer gpa.free(data);
    const rows = if (o.rows_per_strip == 0) height else o.rows_per_strip;
    const strips = (height + rows - 1) / rows;
    const stride: u32 = @intCast(data.len / height);

    var b: TiffBuilder = try .init(gpa, o.endian, false);
    defer b.deinit();
    const start: u32 = @intCast(try b.blob(data));
    const offsets = try gpa.alloc(u32, strips * 2);
    defer gpa.free(offsets);
    const counts = offsets[strips..];
    for (offsets[0..strips], counts, 0..) |*at, *n, k| {
        at.* = start + @as(u32, @intCast(k)) * rows * stride;
        n.* = if (strips == 1) @intCast(data.len) else @min(rows, height - @as(u32, @intCast(k)) * rows) * stride;
    }
    const inner = try nefNote(gpa, o.endian, o.raw_note);
    defer gpa.free(inner);
    const note = try nefNote(gpa, o.endian, o.note);
    defer gpa.free(note);

    const small = try b.ifd(&.{.{ .tag = 262, .value = .{ .shorts = &.{6} } }});
    const code: u32 = o.code orelse switch (o.layout) {
        .words, .packed12, .swapped12 => 1,
        else => 34713,
    };
    const raw = try b.ifd(&.{
        .{ .tag = 256, .value = .{ .longs = &.{width} } },
        .{ .tag = 257, .value = .{ .longs = &.{height} } },
        .{ .tag = 258, .value = .{ .shorts = &.{o.bits} } },
        .{ .tag = 259, .value = .{ .longs = &.{code} } },
        .{ .tag = 262, .value = .{ .shorts = &.{32803} } },
        .{ .tag = 273, .value = .{ .longs = offsets[0..strips] } },
        .{ .tag = 278, .value = .{ .longs = &.{rows} } },
        .{ .tag = 279, .value = .{ .longs = counts } },
        .{ .tag = 33422, .value = .{ .bytes = o.cfa } },
        .{ .tag = 0xC7D5, .value = .{ .undef = inner } },
    });
    // The maker note's field points to an IFD written before it, or carries the whole note.
    var after: u32 = 0;
    if (o.style != .tiff) {
        after = @intCast(try b.blob("Nikon\x00\x01\x00"));
        _ = try b.ifd(o.note);
        if (o.style == .bare) after += 8;
    }
    const exif_at: u32 = @intCast(try b.ifd(&.{
        .{ .tag = if (o.exif_iso) 0x8827 else 0x8828, .value = .{ .shorts = &.{200} } },
        .{ .tag = 0x927C, .value = .{ .undef = if (o.style == .tiff) note else "a maker note" } },
    }));
    if (o.style != .tiff) b.setField(exif_at, 1, after);
    b.setFirstIfd(try b.ifd(&.{
        .{ .tag = 271, .value = .{ .ascii = if (std.mem.startsWith(u8, o.model, "COOLPIX")) "NIKON\x00" else "NIKON CORPORATION\x00" } },
        .{ .tag = 272, .value = .{ .ascii = o.model } },
        .{ .tag = 330, .value = .{ .longs = &.{ @intCast(small), @intCast(raw) } } },
        .{ .tag = 34665, .value = .{ .longs = &.{exif_at} } },
    }));
    return b.finish();
}

/// A Huffman code: its bits, and those of the difference after it.
pub const PairCode = [2]u5;

/// `values` as differences from two columns before (the first two of a row: from two rows above, 0
/// at first), coded with `codes` in the order of their values.
pub fn pairCompress(gpa: Allocator, values: []const u16, width: usize, codes: []const PairCode) (Allocator.Error || error{Unencodable})![]u8 {
    var w: BitWriter = .{ .gpa = gpa };
    errdefer w.out.deinit(gpa);
    for (values, 0..) |v, k| {
        const x = k % width;
        const before: i32 = if (x >= 2) values[k - 2] else if (k >= 2 * width) values[k - 2 * width] else 0;
        const d = @as(i32, v) - before;
        const size: u5 = if (d == 0) 0 else @intCast(32 - @clz(@abs(d)));
        var code: u32 = 0; // left-aligned in 16 bits
        const length = for (codes) |c| {
            if (c[1] == size) break c[0];
            code += @as(u32, 1) << @intCast(16 - c[0]);
        } else return error.Unencodable;
        try w.put(code >> @intCast(16 - length), length);
        if (size != 0) try w.put(@intCast(if (d < 0) d + (@as(i32, 1) << size) - 1 else d), size);
    }
    try w.flush();
    return w.out.toOwnedSlice(gpa);
}

/// A complete code of fifteen sizes, in the order of the codes.
pub const pef_codes = [15]PairCode{
    .{ 2, 5 }, .{ 3, 4 }, .{ 3, 6 },  .{ 3, 3 },  .{ 3, 7 },  .{ 4, 2 },   .{ 4, 8 },   .{ 5, 1 },
    .{ 5, 0 }, .{ 6, 9 }, .{ 7, 10 }, .{ 8, 11 }, .{ 9, 12 }, .{ 10, 13 }, .{ 10, 14 },
};

/// The maker note's table of the first `count` sizes of `pef_codes`.
pub fn pefTable(gpa: Allocator, endian: Endian, count: usize) Allocator.Error![]u8 {
    const out = try gpa.alloc(u8, 14 + count * 3);
    @memset(out, 0);
    std.mem.writeInt(u16, out[0..2], @intCast((count + 4) % 16), endian);
    var at: u16 = 0; // of 4096
    for (pef_codes) |c| {
        if (c[1] < count) {
            std.mem.writeInt(u16, out[14 + @as(usize, c[1]) * 2 ..][0..2], at, endian);
            out[14 + count * 2 + c[1]] = c[0];
        }
        at += @as(u16, 1) << @intCast(12 - c[0]);
    }
    return out;
}

/// What `pefFile` writes besides the samples.
pub const PefOptions = struct {
    make: []const u8 = "PENTAX\x00",
    model: []const u8 = "PENTAX K9\x00",
    endian: Endian = .big,
    bits: u16 = 12,
    layout: enum { words, packed12, compressed } = .compressed,
    /// TIFF's code; null is the layout's usual one.
    code: ?u16 = null,
    /// Samples ready made, in place of the pixels'.
    data: ?[]const u8 = null,
    /// The pattern as the Exif has it; null leaves it out.
    cfa: ?[4]u8 = .{ 0, 1, 1, 2 },
    /// Fields of the maker note, besides the code table.
    note: []const TiffBuilder.Field = &.{},
    table: ?[]const u8 = null,
    /// How the note starts: offsets from the file's start, or from its own.
    style: enum { aoc, pentax } = .pentax,
    /// The name before a note of style `pentax`.
    head: []const u8 = "PENTAX \x00",
};

/// A small PEF. Owned by the caller.
pub fn pefFile(gpa: Allocator, pixels: []const u16, width: u32, o: PefOptions) (Allocator.Error || error{Unencodable})![]u8 {
    const height: u32 = @intCast(pixels.len / width);
    const data = if (o.data) |d| try gpa.dupe(u8, d) else switch (o.layout) {
        .compressed => try pairCompress(gpa, pixels, width, &pef_codes),
        .words => try nefPack(gpa, .words, o.endian, pixels, width),
        .packed12 => try nefPack(gpa, .packed12, o.endian, pixels, width),
    };
    defer gpa.free(data);
    const table = try pefTable(gpa, o.endian, if (o.bits == 14) 15 else 13);
    defer gpa.free(table);
    var note: std.ArrayList(TiffBuilder.Field) = .empty;
    defer note.deinit(gpa);
    try note.append(gpa, .{ .tag = 0x05, .value = .{ .longs = &.{0x12345} } }); // the model's number
    try note.appendSlice(gpa, o.note);
    if (o.layout == .compressed) try note.append(gpa, .{ .tag = 0x220, .value = .{ .undef = o.table orelse table } });
    const mark = if (o.endian == .big) "MM" else "II";

    var b: TiffBuilder = try .init(gpa, o.endian, false);
    defer b.deinit();
    const start: u32 = @intCast(try b.blob(data));
    var exif: [2]TiffBuilder.Field = undefined;
    var cfa: [8]u8 = .{ 0, 2, 0, 2, 0, 0, 0, 0 };
    if (o.endian == .little) cfa[0..4].* = .{ 2, 0, 2, 0 };
    if (o.cfa) |c| cfa[4..8].* = c;
    exif[1] = .{ .tag = if (o.cfa != null) 0xA302 else 0xA3FF, .value = .{ .undef = &cfa } };
    var exif_at: u32 = undefined;
    if (o.style == .pentax) {
        const head = try std.mem.concat(gpa, u8, &.{ o.head, mark });
        defer gpa.free(head);
        var n: TiffBuilder = .{ .gpa = gpa, .endian = o.endian, .big = false };
        defer n.deinit();
        try n.out.appendSlice(gpa, head);
        _ = try n.ifd(note.items);
        exif[0] = .{ .tag = 0x927C, .value = .{ .undef = n.out.items } };
        exif_at = @intCast(try b.ifd(&exif));
    } else {
        // The note's IFD in place, its values after it: the tag's length covers the head only.
        const head = try std.mem.concat(gpa, u8, &.{ "AOC\x00", mark });
        defer gpa.free(head);
        const at: u32 = @intCast(try b.blob(head));
        _ = try b.ifd(note.items);
        exif[0] = .{ .tag = 0x927C, .value = .{ .undef = "a maker note" } };
        exif_at = @intCast(try b.ifd(&exif));
        b.setField(exif_at, 0, at);
    }
    b.setFirstIfd(try b.ifd(&.{
        .{ .tag = 256, .value = .{ .longs = &.{width} } },
        .{ .tag = 257, .value = .{ .longs = &.{height} } },
        .{ .tag = 258, .value = .{ .shorts = &.{o.bits} } },
        .{ .tag = 259, .value = .{ .shorts = &.{o.code orelse switch (o.layout) {
            .words => @as(u16, 1),
            .packed12 => 32773,
            .compressed => 65535,
        }} } },
        .{ .tag = 262, .value = .{ .shorts = &.{if (o.cfa != null) 32803 else 34892} } },
        .{ .tag = 271, .value = .{ .ascii = o.make } },
        .{ .tag = 272, .value = .{ .ascii = o.model } },
        .{ .tag = 273, .value = .{ .longs = &.{start} } },
        .{ .tag = 279, .value = .{ .longs = &.{@intCast(data.len)} } },
        .{ .tag = 34665, .value = .{ .longs = &.{exif_at} } },
    }));
    return b.finish();
}

/// Bits from the high end of little-endian 32-bit words, as Samsung packs them.
fn swapWords(gpa: Allocator, w: *BitWriter) Allocator.Error!void {
    try w.flush();
    while (w.out.items.len % 4 != 0) try w.out.append(gpa, 0);
    for (0..w.out.items.len / 4) |k| std.mem.reverse(u8, w.out.items[k * 4 ..][0..4]);
}

/// Bits a signed number needs; 0 for 0.
fn signedBits(v: i32) u6 {
    return if (v == 0) 0 else 33 - @as(u6, @intCast(@clz(if (v < 0) ~v else v)));
}

fn putSigned(w: *BitWriter, v: i32, n: u6) Allocator.Error!void {
    if (n != 0) try w.put(@as(u32, @bitCast(v)) & ((@as(u32, 1) << @intCast(n)) - 1), n);
}

/// The samples in Samsung's first compression, and each row's place: every other block told from
/// above, sizes written whole or, when they are one off the last, by a step.
fn srwRows(gpa: Allocator, pixels: []const u16, width: usize) Allocator.Error!struct { []u8, []u32 } {
    const height = pixels.len / width;
    const whole = std.mem.alignForward(usize, width, 16);
    // The greens of each pair of rows side by side, then whole blocks.
    const px = try gpa.alloc(i32, whole * height);
    defer gpa.free(px);
    @memset(px, 128);
    for (pixels, 0..) |v, k| {
        const y = k / width;
        const x = k % width;
        const swap = y ^ 1 < height and x ^ 1 < width and (y ^ x) & 1 != 0;
        px[(if (swap) y ^ 1 else y) * whole + (if (swap) x ^ 1 else x)] = v;
    }
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const places = try gpa.alloc(u32, height);
    errdefer gpa.free(places);
    for (places, 0..) |*place, y| {
        place.* = @intCast(out.items.len);
        var w: BitWriter = .{ .gpa = gpa };
        defer w.out.deinit(gpa);
        var len: [4]u6 = @splat(if (y < 2) 7 else 4);
        var x: usize = 0;
        while (x < whole) : (x += 16) {
            const up = y >= 2 and x / 16 % 2 == 1;
            var d: [16]i32 = undefined;
            var need: [4]u6 = @splat(0);
            for (&d, 0..) |*o, k| {
                const c = k % 8 * 2 + k / 8; // even columns, then odd ones
                const before = if (up) px[(y - 1 - k / 8) * whole + x + c] else if (x != 0) px[y * whole + x + k / 8 - 2] else 128;
                o.* = px[y * whole + x + c] - before;
                need[k / 4] = @max(need[k / 4], signedBits(o.*));
            }
            try w.put(@intFromBool(up), 1);
            for (need, len) |n, l| try w.put(if (n == l) 0 else if (n == l + 1) 1 else if (n + 1 == l) 2 else 3, 2);
            for (need, &len) |n, *l| {
                if (n != l.* and n != l.* + 1 and n + 1 != l.*) try w.put(n, 4);
                l.* = n;
            }
            for (d, 0..) |v, k| try putSigned(&w, v, len[k / 4]);
        }
        try swapWords(gpa, &w);
        try out.appendSlice(gpa, w.out.items);
    }
    return .{ try out.toOwnedSlice(gpa), places };
}

/// The samples in the NX1's compression without loss; `options` as in the file (bit 0: sizes for
/// every block, 1: one of two directions, 2: no scale). Directions change from block to block.
pub fn srwBlocks(gpa: Allocator, pixels: []const u16, width: usize, options: u8) (Allocator.Error || error{Unencodable})![]u8 {
    if (width % 16 != 0) return error.Unencodable;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, &.{ 0, 0, 0, 0, 0, 0, 0, 0, 0, options, 0, 0, 50, 0 });
    const from = [_][2]i32{ .{ -4, -4 }, .{ -2, -2 }, .{ -2, 0 }, .{ 0, 0 }, .{ 0, 2 }, .{ 2, 2 }, .{ 4, 4 } };
    for (0..pixels.len / width) |y| {
        while (out.items.len % 16 != 0) try out.append(gpa, 0);
        var w: BitWriter = .{ .gpa = gpa };
        defer w.out.deinit(gpa);
        const row = pixels[y * width ..][0..width];
        var mode: usize = 7;
        var x: usize = 0;
        while (x < width) : (x += 16) {
            if (options & 4 == 0 and x % 64 == 0) try w.put(0, 2);
            const inside = x != 0 and x + 16 < width;
            const want: usize = if (y < 2) 7 else if (inside and options & 2 == 0) (x / 16 + y) % 7 else if (x / 16 % 2 == 0) 3 else 7;
            if (options & 2 != 0) {
                try w.put(@intFromBool(want == 3), 1);
            } else {
                try w.put(@intFromBool(want == mode), 1);
                if (want != mode) try w.put(want, 3);
            }
            mode = want;
            var d: [16]i32 = undefined;
            var need: [4]u6 = @splat(0);
            for (&d, 0..) |*o, k| {
                // Even columns first on even rows, odd ones first on odd rows.
                const c = x + k % 8 * 2 + (k / 8 + y) % 2;
                const before: i32 = if (want == 7) (if (x != 0) row[x - 2 + c % 2] else 50) else blk: {
                    const green = c % 2 == y % 2;
                    const above = pixels[(y - @as(usize, if (green) 1 else 2)) * width ..][0..width];
                    const at = @as(i32, @intCast(c)) + (if (!green) @as(i32, 0) else if (y % 2 == 1) @as(i32, -1) else 1);
                    break :blk (@as(i32, above[@intCast(at + from[want][0])]) + above[@intCast(at + from[want][1])] + 1) >> 1;
                };
                o.* = row[c] - before;
                need[k / 4] = @max(need[k / 4], signedBits(o.*));
            }
            if (options & 1 == 0) try w.put(0, 1);
            try w.put(0xFF, 8);
            for (need) |n| try w.put(n, 4);
            for (d, 0..) |v, k| try putSigned(&w, v, need[k / 4]);
        }
        try swapWords(gpa, &w);
        try out.appendSlice(gpa, w.out.items);
    }
    return out.toOwnedSlice(gpa);
}

/// The codes of Samsung's Huffman-coded files.
pub const srw_codes = [_]PairCode{
    .{ 3, 4 }, .{ 3, 7 }, .{ 2, 6 }, .{ 2, 5 }, .{ 4, 3 }, .{ 6, 0 }, .{ 7, 9 }, .{ 8, 10 }, .{ 9, 11 }, .{ 10, 12 }, .{ 10, 13 }, .{ 5, 1 }, .{ 4, 8 }, .{ 4, 2 },
};

/// What `srwFile` writes besides the samples.
pub const SrwOptions = struct {
    model: []const u8 = "NX9\x00",
    endian: Endian = .big,
    bits: u16 = 12,
    layout: enum { words, packed12, rows, huffman, blocks } = .rows,
    code: ?u32 = null,
    data: ?[]const u8 = null,
    options: u8 = 0,
    cfa: []const u8 = &.{ 1, 0, 2, 1 },
    /// Fields of the maker note.
    note: []const TiffBuilder.Field = &.{},
};

/// A small SRW: the samples in the second SubIFD. Owned by the caller.
pub fn srwFile(gpa: Allocator, pixels: []const u16, width: u32, o: SrwOptions) (Allocator.Error || error{Unencodable})![]u8 {
    const height: u32 = @intCast(pixels.len / width);
    var places: []u32 = &.{};
    defer gpa.free(places);
    const data = if (o.data) |d| try gpa.dupe(u8, d) else switch (o.layout) {
        .words => try nefPack(gpa, .words, .little, pixels, width),
        .packed12 => blk: {
            const out = try gpa.alloc(u8, pixels.len / 2 * 3);
            for (0..pixels.len / 2) |k| std.mem.writeInt(u24, out[k * 3 ..][0..3], pixels[k * 2] | @as(u24, pixels[k * 2 + 1]) << 12, .little);
            break :blk out;
        },
        .rows => blk: {
            const made = try srwRows(gpa, pixels, width);
            places = made[1];
            break :blk made[0];
        },
        .huffman => try pairCompress(gpa, pixels, width, &srw_codes),
        .blocks => try srwBlocks(gpa, pixels, width, o.options),
    };
    defer gpa.free(data);
    var b: TiffBuilder = try .init(gpa, o.endian, false);
    defer b.deinit();
    const start: u32 = @intCast(try b.blob(data));
    var list: u32 = 0;
    if (places.len != 0) {
        const bytes = try gpa.alloc(u8, places.len * 4);
        defer gpa.free(bytes);
        for (places, 0..) |p, k| std.mem.writeInt(u32, bytes[k * 4 ..][0..4], p, .little);
        list = @intCast(try b.blob(bytes));
    }
    var n: TiffBuilder = .{ .gpa = gpa, .endian = o.endian, .big = false };
    defer n.deinit();
    _ = try n.ifd(o.note);
    const exif_at: u32 = @intCast(try b.ifd(&.{.{ .tag = 0x927C, .value = .{ .undef = n.out.items } }}));
    const small = try b.ifd(&.{.{ .tag = 259, .value = .{ .shorts = &.{6} } }});
    const raw = try b.ifd(&.{
        .{ .tag = 256, .value = .{ .longs = &.{width} } },
        .{ .tag = 257, .value = .{ .longs = &.{height} } },
        .{ .tag = 258, .value = .{ .shorts = &.{o.bits} } },
        .{ .tag = 259, .value = .{ .longs = &.{o.code orelse switch (o.layout) {
            .words => @as(u32, 32769),
            .packed12, .rows => 32770,
            .huffman => 32772,
            .blocks => 32773,
        }} } },
        .{ .tag = 273, .value = .{ .longs = &.{start} } },
        .{ .tag = 279, .value = .{ .longs = &.{@intCast(data.len)} } },
        .{ .tag = 33422, .value = .{ .bytes = o.cfa } },
        .{ .tag = if (list != 0) 0xA010 else 0xA0FF, .value = .{ .longs = &.{list} } },
    });
    b.setFirstIfd(try b.ifd(&.{
        .{ .tag = 271, .value = .{ .ascii = "SAMSUNG\x00" } },
        .{ .tag = 272, .value = .{ .ascii = o.model } },
        .{ .tag = 330, .value = .{ .longs = &.{ @intCast(small), @intCast(raw) } } },
        .{ .tag = 34665, .value = .{ .longs = &.{exif_at} } },
    }));
    return b.finish();
}

/// How `crxCompress` lays the samples.
pub const CrxOptions = struct {
    /// Times the wavelet is applied.
    levels: u2 = 0,
    /// Two tiles side by side, the first this wide; null is one tile.
    tile_width: ?u32 = null,
    bits: u4 = 14,
    /// Steps by the place in the picture (later cameras'), all standing for `step`.
    by_place: bool = false,
    /// What the coefficients, all multiples of it, are divided by.
    step: u8 = 1,
    /// The first subband as it is, not as differences.
    plain: bool = false,
};

/// The data of a CR3's track: the sensor's `pixels`, RGGB, compressed, after their directory. Allocated
/// from `arena`, like all it takes.
pub fn crxCompress(arena: Allocator, pixels: []const u16, width: usize, o: CrxOptions) Allocator.Error!struct { data: []u8, directory: u32 } {
    const height = pixels.len / width;
    const w = width / 2;
    const h = height / 2;
    var planes: [4][]i32 = undefined;
    for (&planes, 0..) |*p, k| {
        p.* = try arena.alloc(i32, w * h);
        for (p.*, 0..) |*v, i| v.* = @as(i32, pixels[(i / w * 2 + k / 2) * width + i % w * 2 + k % 2]) - (@as(i32, 1) << (o.bits - 1));
    }
    const mark: u16 = if (o.by_place) 0xFF10 else 0xFF00;
    var directory: std.ArrayList(u8) = .empty;
    var body: std.ArrayList(u8) = .empty;
    const cut = (o.tile_width orelse width) / 2;
    const tiles: usize = if (cut == w) 1 else 2;
    // Each plane's subbands over the whole picture, from the largest: across, down, both; then the
    // smallest picture.
    var whole: [4][10]Grid = undefined;
    for (&whole, planes) |*bands, p| {
        var g: Grid = .{ .width = w, .values = p };
        for (0..o.levels) |l| {
            // Down first: it is undone last.
            const down = try forward53(arena, try g.turned(arena));
            const low = try forward53(arena, try down[0].turned(arena));
            const high = try forward53(arena, try down[1].turned(arena));
            bands[3 * l] = low[1];
            bands[3 * l + 1] = high[0];
            bands[3 * l + 2] = high[1];
            g = low[0];
        }
        bands[3 * @as(usize, o.levels)] = g;
    }
    for (0..tiles) |t| {
        var tile: std.ArrayList(u8) = .empty;
        var under: std.ArrayList(u8) = .empty;
        const left = t * cut;
        const wide = if (t + 1 == tiles) w - left else cut;
        var steps_size: usize = 0;
        if (o.by_place) {
            const steps = try crxSteps(arena, wide, h);
            steps_size = steps.len;
            try tile.appendSlice(arena, steps);
            // Two bytes that say nothing.
            try tile.appendSlice(arena, "\xAA\xAA");
        }
        for (whole, 0..) |bands, p| {
            var plane: std.ArrayList(u8) = .empty;
            var heads: std.ArrayList(u8) = .empty;
            const count = 3 * @as(usize, o.levels) + 1;
            for (0..count) |k| {
                // The file has them from the smallest picture up.
                const level: usize = if (k == 0) o.levels -| 1 else o.levels - 1 - (k - 1) / 3;
                const g = bands[if (k == 0) count - 1 else 3 * level + (k - 1) % 3];
                const high = k != 0 and (k - 1) % 3 != 1;
                const range = crxColumns(left, wide, if (o.levels == 0) 0 else level + 1, high, t != 0, t + 1 != tiles, o.levels);
                const coded = try crxBand(arena, g, range, k == 0 and !o.plain, if (o.levels == 0 or o.by_place) .none else .moves, o.step);
                const unused: usize = 3;
                try plane.appendSlice(arena, coded);
                try plane.appendSlice(arena, "\xFF\xFF\xFF");
                try beInts(arena, &heads, .{ mark + 3, @as(u16, if (o.by_place) 16 else 8), @as(u32, @intCast(coded.len + unused)) });
                if (o.by_place) {
                    try beInts(arena, &heads, .{ @as(u16, @intCast(k << 12)), @as(u16, 0), @as(u32, o.step), @as(u16, unused), @as(u16, 0) });
                } else {
                    // From a step of 1, moved at every line where there is a wavelet.
                    const moves: u32 = @intFromBool(o.levels != 0);
                    try beInts(arena, &heads, .{@as(u32, @intCast(k << 28)) | moves << 27 | 4 << 19 | @as(u32, unused)});
                }
            }
            try tile.appendSlice(arena, plane.items);
            try beInts(arena, &under, .{ mark + 2, @as(u16, 8), @as(u32, @intCast(plane.items.len)), @as(u32, @intCast(p << 28 | @as(usize, @intFromBool(!o.plain)) << 27)) });
            try under.appendSlice(arena, heads.items);
        }
        try beInts(arena, &directory, .{ mark + 1, @as(u16, if (o.by_place) 16 else 8), @as(u32, @intCast(tile.items.len)), @as(u16, @intCast(t)) });
        if (o.by_place) {
            try beInts(arena, &directory, .{ @as(u16, 0x4000), @as(u32, @intCast(steps_size)), @as(u16, 2), @as(u16, 0) });
        } else try beInts(arena, &directory, .{@as(u16, 0)});
        try directory.appendSlice(arena, under.items);
        try body.appendSlice(arena, tile.items);
    }
    const size: u32 = @intCast(directory.items.len);
    try directory.appendSlice(arena, body.items);
    return .{ .data = directory.items, .directory = size };
}

fn beInts(arena: Allocator, out: *std.ArrayList(u8), values: anytype) Allocator.Error!void {
    inline for (values) |v| {
        var b: [@sizeOf(@TypeOf(v))]u8 = undefined;
        std.mem.writeInt(@TypeOf(v), &b, v, .big);
        try out.appendSlice(arena, &b);
    }
}

const Grid = struct {
    width: usize,
    values: []i32,

    fn turned(g: Grid, arena: Allocator) Allocator.Error!Grid {
        const height = g.values.len / g.width;
        const out = try arena.alloc(i32, g.values.len);
        for (g.values, 0..) |v, i| out[i % g.width * height + i / g.width] = v;
        return .{ .width = height, .values = out };
    }
};

/// The 5/3 wavelet along the lines, mirrored at both ends: the low halves and the high ones.
fn forward53(arena: Allocator, g: Grid) Allocator.Error![2]Grid {
    const n = g.width;
    const height = g.values.len / n;
    const low: Grid = .{ .width = (n + 1) / 2, .values = try arena.alloc(i32, (n + 1) / 2 * height) };
    const high: Grid = .{ .width = n / 2, .values = try arena.alloc(i32, n / 2 * height) };
    for (0..height) |y| {
        const in = g.values[y * n ..][0..n];
        const l = low.values[y * low.width ..][0..low.width];
        const h = high.values[y * high.width ..][0..high.width];
        for (h, 0..) |*o, k| o.* = in[2 * k + 1] - ((in[2 * k] + in[if (2 * k + 2 < n) 2 * k + 2 else 2 * k]) >> 1);
        for (l, 0..) |*o, k| o.* = in[2 * k] + ((h[if (k == 0) 0 else k - 1] + h[@min(k, h.len - 1)] + 2) >> 2);
    }
    return .{ low, high };
}

/// The columns of a subband that a tile holds: those its samples come from, and one more low one
/// where it is had for nothing (not in the last level).
fn crxColumns(left: usize, wide: usize, level: usize, high: bool, has_left: bool, has_right: bool, levels: usize) [2]usize {
    var n = wide;
    var from = left;
    for (0..level) |l| {
        const is_last = l + 1 == level;
        from /= 2;
        if (is_last and high) {
            const before = @intFromBool(has_left);
            return .{ from - before, n / 2 + before + @intFromBool(has_right) };
        }
        n = if (has_right) n / 2 + 1 else (n + 1) / 2;
        if (has_right and l + 1 != levels) n |= 1;
    }
    return .{ from, n };
}

const crx_run_bits = [32]u6{ 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 9, 10, 11, 12, 13, 14, 15 };

const CrxCoder = struct {
    w: BitWriter,
    k: u5 = 0,
    state: u5 = 0,

    fn put(c: *CrxCoder, v: u32, k: u5, escape: u32, wide: u6) Allocator.Error!void {
        const q = v >> k;
        const zeros = @min(q, escape);
        for (0..zeros) |_| try c.w.put(0, 1);
        try c.w.put(1, 1);
        if (q >= escape) try c.w.put(v, wide) else try c.w.put(v & (@as(u32, 1) << k) - 1, k);
    }

    fn next(k: u5, v: u32) u5 {
        var out = k;
        if (v < @as(u32, 1) << k >> 1) out -= 1;
        if (v >> k > 2) out += 1;
        if (v >> k > 5) out += 1;
        return out;
    }

    fn run(c: *CrxCoder, n: usize, most: usize) Allocator.Error!void {
        if (n == 0) return c.w.put(0, 1);
        try c.w.put(1, 1);
        var done: usize = 1;
        while (true) {
            const bits = crx_run_bits[c.state];
            const more = @as(usize, 1) << @intCast(bits);
            if (done + more <= n) {
                try c.w.put(1, 1);
                done += more;
                if (c.state < 31) c.state += 1;
                if (done == most) return;
            } else if (n == most) {
                return c.w.put(1, 1);
            } else {
                try c.w.put(0, 1);
                try c.w.put(n - done, bits);
                if (c.state > 0) c.state -= 1;
                return;
            }
        }
    }
};

fn zigzag(v: i32) u32 {
    return @bitCast((v << 1) ^ (v >> 31));
}

fn middle(a: i32, b: i32, c: i32) i32 {
    return @max(@min(a, b), @min(@max(a, b), a + b - c));
}

fn crxBand(arena: Allocator, g: Grid, columns: [2]usize, predicted: bool, steps: enum { none, moves }, step: u8) Allocator.Error![]u8 {
    const height = g.values.len / g.width;
    const n = columns[1];
    var c: CrxCoder = .{ .w = .{ .gpa = arena } };
    var up = try arena.alloc(i32, n + 1);
    var now = try arena.alloc(i32, n + 1);
    @memset(up, 0);
    @memset(now, 0);
    const ks = try arena.alloc(u5, n);
    @memset(ks, 0);
    var step_k: u5 = 0;
    for (0..height) |y| {
        if (steps == .moves) {
            // Between two steps that are both 1.
            const v = zigzag(if (y % 2 == 0) 1 else -1);
            try c.put(v, step_k, 23, 8);
            step_k = CrxCoder.next(step_k, v);
        }
        for (now[1..], g.values[y * g.width + columns[0] ..][0..n]) |*o, v| {
            std.debug.assert(@rem(v, step) == 0);
            o.* = @divExact(v, step);
        }
        now[0] = if (predicted) up[1] else 0;
        var x: usize = 0;
        while (x < n) {
            const last = x + 1 == n;
            const a = now[x];
            var guess: i32 = if (!predicted) 0 else if (y == 0) a else middle(a, up[x + 1], up[x]);
            const flat = !last and (if (predicted and y != 0) a == up[x + 1] and a == up[x + 2] else if (predicted) a == 0 else a == 0 and up[x + 1] == 0 and up[x + 2] == 0);
            if (flat) {
                var len: usize = 0;
                while (x + len < n and now[x + len + 1] == a) len += 1;
                try c.run(len, n - x);
                if (!predicted) @memset(ks[x..][0..len], 0);
                x += len;
                if (x == n) break;
                guess = if (predicted and y != 0) up[x + 1] else 0;
            }
            const v = zigzag(now[x + 1] - guess) - @intFromBool(flat and !predicted);
            try c.put(v, c.k, 41, 21);
            const ends = x + 1 == n;
            if (predicted) {
                c.k = @min(15, CrxCoder.next(c.k, if (y == 0 or ends) v else (v + 2 * @abs(up[x + 2] - up[x + 1])) >> 1));
            } else {
                c.k = CrxCoder.next(c.k, v);
                c.k = if (!ends and @as(i32, ks[x + 1]) - c.k > 1) c.k + 1 else @min(15, c.k);
                ks[x] = c.k;
            }
            x += 1;
        }
        std.mem.swap([]i32, &up, &now);
    }
    try c.w.flush();
    return c.w.out.items;
}

/// A grid of steps, 4 or 5 at random: both stand for 1.
fn crxSteps(arena: Allocator, width: usize, height: usize) Allocator.Error![]u8 {
    const n = (width + 7) / 8;
    var c: CrxCoder = .{ .w = .{ .gpa = arena } };
    var prng: std.Random.DefaultPrng = .init(5);
    var up = try arena.alloc(i32, n + 1);
    var now = try arena.alloc(i32, n + 1);
    @memset(up, 0);
    @memset(now, 0);
    for (0..(height + 1) / 2) |y| {
        now[0] = if (y == 0) 0 else up[1];
        for (0..n) |x| {
            now[x + 1] = prng.random().uintAtMost(u1, 1);
            const v = zigzag(now[x + 1] - if (y == 0) now[x] else middle(now[x], up[x + 1], up[x]));
            try c.put(v, c.k, 23, 8);
            c.k = @min(7, CrxCoder.next(c.k, if (y == 0 or x + 1 == n) v else (v + 2 * @abs(up[x + 2] - up[x + 1])) >> 1));
        }
        std.mem.swap([]i32, &up, &now);
    }
    try c.w.flush();
    return c.w.out.items;
}

/// What `cr3File` writes besides the samples.
pub const Cr3Options = struct {
    model: []const u8 = "Canon EOS R5\x00",
    crx: CrxOptions = .{},
    iso: u16 = 200,
    /// The size of the camera's own picture.
    size: [2]u32 = .{ 0, 0 },
    /// First and last column and row of the picture.
    borders: ?[4]u16 = null,
    /// Fields of Canon's maker note, and of the one with the colour table.
    note: []const TiffBuilder.Field = &.{},
    colors: []const TiffBuilder.Field = &.{},
    /// More fields of the first box's IFD.
    first: []const TiffBuilder.Field = &.{},
    thumbnail: []const u8 = "",
    middle: []const u8 = "",
    full: []const u8 = "",
};

/// `content` in a box of `kind` (a `uuid` with its id).
pub fn boxOf(arena: Allocator, kind: []const u8, content: []const []const u8) Allocator.Error![]u8 {
    const inner = try std.mem.concat(arena, u8, content);
    const out = try std.mem.concat(arena, u8, &.{ "\x00\x00\x00\x00", kind, inner });
    std.mem.writeInt(u32, out[0..4], @intCast(out.len), .big);
    return out;
}

/// Big-endian integers, one after the other.
fn beBytes(arena: Allocator, values: anytype) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try beInts(arena, &out, values);
    return out.items;
}

fn oneIfd(arena: Allocator, fields: []const TiffBuilder.Field) Allocator.Error![]u8 {
    var b: TiffBuilder = try .init(arena, .little, false);
    b.setFirstIfd(try b.ifd(fields));
    return b.finish();
}

/// A small CR3: Canon's boxes, a track for the camera's JPEG, one for a small raw, the raw's, a
/// second one as large, and the records with the colour table. The caller frees it.
pub fn cr3File(gpa: Allocator, pixels: []const u16, width: u32, o: Cr3Options) Allocator.Error![]u8 {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const height: u32 = @intCast(pixels.len / width);
    const crx = try crxCompress(arena, pixels, width, o.crx);
    const layout = try beBytes(arena, .{
        @as(u32, 0xFFFF0030),  @as(u16, if (o.crx.by_place) 0x200 else 0x100), @as(u16, 0),
        width,                 height,                                         o.crx.tile_width orelse width,
        height,                @as(u8, o.crx.bits),                            @as(u8, 0x40),
        @as(u8, o.crx.levels), @as(u8, 0),                                     crx.directory,
        @as(u32, 0),
    });
    const b: [4]u16 = o.borders orelse .{ 0, 0, @as(u16, @intCast(width - 1)), @as(u16, @intCast(height - 1)) };
    const areas = try beBytes(arena, .{ @as(u32, 0), @as(u16, @intCast(width)), @as(u16, @intCast(height)), @as(u32, 0x10002), @as(u32, 0x10000), b[0], b[1], b[2], b[3] });

    const table = try oneIfd(arena, o.colors);
    var records: std.ArrayList(u8) = .empty;
    try records.appendSlice(arena, "\x10\x00\x00\x00\x03\x00\x00\x00\x01\x00\xff\xff\xff\xff\xff\xff");
    var head: [20]u8 = @splat(0);
    std.mem.writeInt(u32, head[0..4], @intCast(20 + table.len), .little);
    head[4] = 8;
    std.mem.writeInt(u32, head[12..16], @intCast(8 + table.len), .little);
    std.mem.writeInt(u32, head[16..20], 0x927C, .little);
    try records.appendSlice(arena, &head);
    try records.appendSlice(arena, table);

    const own = try boxOf(arena, "uuid\x85\xc0\xb6\x87\x82\x0f\x11\xe0\x81\x11\xf4\xce\x46\x2b\x6a\x48", &.{
        try boxOf(arena, "CNCV", &.{"CanonCR3"}),
        try boxOf(arena, "CMT1", &.{try oneIfd(arena, try std.mem.concat(arena, TiffBuilder.Field, &.{ &.{
            .{ .tag = 271, .value = .{ .ascii = "Canon\x00" } },
            .{ .tag = 272, .value = .{ .ascii = o.model } },
            .{ .tag = 274, .value = .{ .shorts = &.{6} } },
        }, o.first }))}),
        try boxOf(arena, "CMT2", &.{try oneIfd(arena, &.{
            .{ .tag = 0x8827, .value = .{ .shorts = &.{o.iso} } },
            .{ .tag = 0xA002, .value = .{ .longs = o.size[0..1] } },
            .{ .tag = 0xA003, .value = .{ .longs = o.size[1..2] } },
        })}),
        try boxOf(arena, "CMT3", &.{try oneIfd(arena, o.note)}),
        try boxOf(arena, "THMB", &.{ try beBytes(arena, .{ @as(u32, 0), @as(u32, 0), @as(u32, @intCast(o.thumbnail.len)), @as(u32, 0) }), o.thumbnail }),
    });
    const start = try boxOf(arena, "ftyp", &.{"crx \x00\x00\x00\x01"});
    const preview = try boxOf(arena, "uuid\xea\xf4\x2b\x5e\x1c\x98\x4b\x88\xb9\xfb\xb7\xdc\x40\x6e\x4d\x16", &.{
        "\x00\x00\x00\x00\x00\x00\x00\x01",
        try boxOf(arena, "PRVW", &.{ try beBytes(arena, .{ @as(u32, 0), @as(u32, 0), @as(u32, 0), @as(u32, @intCast(o.middle.len)) }), o.middle }),
    });
    const samples = [_][]const u8{ o.full, "small", crx.data, "other", records.items };
    // The offsets are the same length whatever they are: made once to know the size, then again.
    var moov: []u8 = &.{};
    for (0..2) |_| {
        var at: u64 = start.len + moov.len + preview.len + 8;
        var tracks: [samples.len][]u8 = undefined;
        for (&tracks, samples, 0..) |*t, s, k| {
            const entry = switch (k) {
                0 => try boxOf(arena, "CRAW", &.{ &@as([82]u8, @splat(0)), try boxOf(arena, "JPEG", &.{"\x00\x00\x00\x00"}) }),
                4 => try boxOf(arena, "CTMD", &.{"\x00\x00\x00\x00"}),
                else => blk: {
                    const l = try arena.dupe(u8, layout);
                    if (k == 1) std.mem.writeInt(u32, l[8..12], 2, .big);
                    break :blk try boxOf(arena, "CRAW", &.{ &@as([82]u8, @splat(0)), try boxOf(arena, "CMP1", &.{l}), try boxOf(arena, "CDI1", &.{ "\x00\x00\x00\x00", try boxOf(arena, "IAD1", &.{areas}) }) });
                },
            };
            const one: u32 = 1;
            // The first track lists its sizes, the others state the one of all.
            const sizes = if (k == 0) try beBytes(arena, .{ @as(u32, 0), @as(u32, 0), one, @as(u32, @intCast(s.len)) }) else try beBytes(arena, .{ @as(u32, 0), @as(u32, @intCast(s.len)), one });
            const table_box = try boxOf(arena, "stbl", &.{
                try boxOf(arena, "stsd", &.{ "\x00\x00\x00\x00\x00\x00\x00\x01", entry }),
                try boxOf(arena, "stsz", &.{sizes}),
                try boxOf(arena, "co64", &.{try beBytes(arena, .{ @as(u32, 0), one, at })}),
            });
            t.* = try boxOf(arena, "trak", &.{try boxOf(arena, "mdia", &.{try boxOf(arena, "minf", &.{table_box})})});
            at += s.len;
        }
        moov = try boxOf(arena, "moov", &.{ own, tracks[0], tracks[1], tracks[2], tracks[3], tracks[4] });
    }
    return std.mem.concat(gpa, u8, &.{ start, moov, preview, try boxOf(arena, "mdat", &samples) });
}

// --- Fujifilm ------------------------------------------------------------------------------

pub const FujiOptions = struct {
    bits: u5 = 14,
    /// Null: lossless. Otherwise the half step of each group of six rows, in every strip.
    steps: ?[]const u8 = null,
    cfa: SensorImage.Cfa = .bayer("RGGB"),
};

/// The X-Trans pattern of most bodies, from the sensor's corner.
pub const xtrans: SensorImage.Cfa = .xtrans;

/// Fujifilm's compression of `pixels` (rows of `width`), header included. What a decoder must give
/// back, with loss, is put in `pixels`.
pub fn fujiCompress(arena: Allocator, pixels: []u16, width: usize, o: FujiOptions) Allocator.Error![]u8 {
    const height = pixels.len / width;
    const strips = (width + 767) / 768;
    const groups = height / 6;
    const x_trans = o.cfa.width == 6;
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "IS");
    try beInts(arena, &out, .{
        @as(u8, @intFromBool(o.steps == null)), @as(u8, if (x_trans) 16 else 0),  @as(u8, o.bits),
        @as(u16, @intCast(height)),             @as(u16, @intCast(strips * 768)), @as(u16, @intCast(width)),
        @as(u16, 768),                          @as(u8, @intCast(strips)),        @as(u16, @intCast(groups)),
    });
    const parts = try arena.alloc([]const u8, strips);
    for (parts, 0..) |*p, i| p.* = try fujiStrip(arena, pixels, width, i * 768, o);
    for (parts) |p| try beInts(arena, &out, .{@as(u32, @intCast(p.len))});
    while (out.items.len % 16 != 0) try out.append(arena, 0);
    if (o.steps) |steps| for (parts) |_| {
        try out.appendSlice(arena, steps[0..groups]);
        while (out.items.len % 16 != 0) try out.append(arena, 0);
    };
    for (parts) |p| try out.appendSlice(arena, p);
    return out.items;
}

const FujiContext = struct { sum: i32, count: i32 };

/// The coder of a strip, written from the description of the format and not from the decoder: lines
/// are numbered by colour, `lines[colour][n + 2]` the nth of the group.
const FujiCoder = struct {
    arena: Allocator,
    top: i32,
    max_bits: u32,
    half: i32 = 0,
    width: usize,
    lines: [3][8][514]i32 = @splat(@splat(@splat(0))),
    main: [3][2][41]FujiContext = undefined,
    fine: [3][3][2][5]FujiContext = undefined,
    out: std.ArrayList(u8) = .empty,
    bits: u64 = 0,
    count: u6 = 0,

    fn put(c: *FujiCoder, value: u32, n: u32) Allocator.Error!void {
        var left = n;
        while (left > 0) {
            left -= 1;
            c.bits = c.bits << 1 | (@as(u64, value) >> @intCast(left) & 1);
            c.count += 1;
            if (c.count == 8) {
                try c.out.append(c.arena, @truncate(c.bits));
                c.count = 0;
            }
        }
    }

    fn values(top: i32, half: i32) i32 {
        return @divTrunc(top + 2 * half, 2 * half + 1) + 1;
    }

    fn start(top: i32, half: i32) FujiContext {
        return .{ .sum = @max(2, (values(top, half) + 32) >> 6), .count = 1 };
    }

    fn level(c: *const FujiCoder, v: i32, half: i32) i32 {
        const bounds = [4]i32{ half + 1, 3 * half + 0x12, 5 * half + 0x43, 7 * half + 0x114 };
        var n: i32 = 0;
        for (bounds) |b| if (@abs(v) >= b and b <= c.top) {
            n += 1;
        };
        return if (v < 0) -n else n;
    }

    /// Codes `v`, gives what the decoder will have.
    fn sample(c: *FujiCoder, k: usize, odd: usize, guess: i32, p: i32, q: i32, v: i32) Allocator.Error!i32 {
        const spread: i32 = @intCast(@abs(p) + @abs(q));
        var half = c.half;
        var place: i32 = undefined;
        const context = for (0..3) |i| {
            const h: i32 = @intCast(i);
            if (c.half > h and spread <= 5 + h) {
                half = h;
                place = 3 * c.level(p, h) + c.level(q, h);
                break &c.fine[i][k][odd][@abs(place)];
            }
        } else blk: {
            place = 9 * c.level(p, half) + c.level(q, half);
            break :blk &c.main[k][odd][@abs(place)];
        };
        const step = 2 * half + 1;
        const total = values(c.top, half);
        const off = v - guess;
        var d: i32 = @intCast((@abs(off) + @as(u32, @intCast(half))) / @as(u32, @intCast(step)));
        if ((off < 0) != (place < 0)) d = -d;
        if (d < -@divTrunc(total, 2)) d += total;
        if (d > @divTrunc(total - 1, 2)) d -= total;
        const code: u32 = @intCast(if (d < 0) -2 * d - 1 else 2 * d);

        var length: u32 = 0;
        while (length < 15 and context.count << @intCast(length) < context.sum) length += 1;
        const plain: u32 = std.math.log2_int_ceil(u32, @intCast(total));
        const limit = c.max_bits - plain - 1;
        if (code >> @intCast(length) < limit) {
            try c.put(0, code >> @intCast(length));
            try c.put(1, 1);
            try c.put(code, length);
        } else {
            try c.put(0, limit);
            try c.put(1, 1);
            try c.put(code - 1, plain);
        }
        context.sum += @intCast(@abs(d));
        if (context.count == 64) {
            context.sum >>= 1;
            context.count >>= 1;
        }
        context.count += 1;

        var made = guess + (if (place < 0) -d else d) * step;
        if (made < -half) made += total * step else if (made > c.top + half) made -= total * step;
        return std.math.clamp(made, 0, c.top);
    }

    /// Codes place `x` of line `n` of `colour`, whose value is `v`; null: no photosite there.
    fn place_(c: *FujiCoder, k: usize, colour: usize, n: usize, x: usize, v: ?i32) Allocator.Error!void {
        const now = &c.lines[colour][n + 2];
        const up = &c.lines[colour][n + 1];
        const i = x + 1;
        if (x % 2 == 0) {
            const b = up[i];
            const f = c.lines[colour][n][i];
            var three = [3]i32{ up[i - 1], f, up[i + 1] };
            const dist = [3]u32{ @abs(three[0] - b), @abs(f - b), @abs(three[2] - b) };
            const out_: usize = if (dist[0] > dist[1] and dist[0] > dist[2]) 0 else if (dist[2] > dist[0] and dist[2] > dist[1]) 2 else 1;
            three[out_] = 0;
            const guess = (three[0] + three[1] + three[2] + 2 * b) >> 2;
            now[i] = if (v) |s| try c.sample(k, 0, guess, b - f, up[i - 1] - b, s) else guess;
        } else {
            const b = up[i];
            const a = now[i - 1];
            const peak = (b > up[i - 1] and b > up[i + 1]) or (b < up[i - 1] and b < up[i + 1]);
            const guess = if (peak) (a + now[i + 1] + 2 * b) >> 2 else (a + now[i + 1]) >> 1;
            now[i] = try c.sample(k, 1, guess, b - up[i - 1], up[i - 1] - a, v.?);
        }
    }
};

fn fujiStrip(arena: Allocator, pixels: []u16, width: usize, left: usize, o: FujiOptions) Allocator.Error![]const u8 {
    const x_trans = o.cfa.width == 6;
    const across: usize = if (x_trans) 512 else 384;
    const c = try arena.create(FujiCoder);
    c.* = .{ .arena = arena, .top = (@as(i32, 1) << o.bits) - 1, .max_bits = 4 * @as(u32, o.bits), .width = across };
    for (&c.fine, 0..) |*f, h| for (f) |*pair| for (pair) |*s| {
        s.* = @splat(FujiCoder.start(c.top, @intCast(h)));
    };
    c.main = @splat(@splat(@splat(FujiCoder.start(c.top, 0))));
    const used = @min(768, width - left);
    for (0..pixels.len / width / 6) |g| {
        if (o.steps) |s| if (g == 0 or s[g] != s[g - 1]) {
            c.half = s[g];
            c.main = @splat(@splat(@splat(FujiCoder.start(c.top, c.half))));
        };
        // Each photosite to its colour's line; places with none stay null.
        var lines: [3][6][512]?i32 = @splat(@splat(@splat(null)));
        var from: [3][6][512]?*u16 = @splat(@splat(@splat(null)));
        for (0..6) |y| for (0..768) |x| {
            const colour = o.cfa.at(@intCast(x), @intCast(y));
            const n = if (colour == 1) y else y / 2;
            const at = if (x_trans) x / 6 * 4 + ([6]usize{ 0, 1, 1, 2, 3, 3 })[x % 6] else x / 2;
            // Past the last column: any value does.
            if (x < used) from[colour][n][at] = &pixels[(g * 6 + y) * width + left + x];
            lines[colour][n][at] = if (from[colour][n][at]) |p| p.* else 7;
        };
        const order = [6][2][2]usize{ .{ .{ 0, 0 }, .{ 1, 0 } }, .{ .{ 1, 1 }, .{ 2, 0 } }, .{ .{ 0, 1 }, .{ 1, 2 } }, .{ .{ 1, 3 }, .{ 2, 1 } }, .{ .{ 0, 2 }, .{ 1, 4 } }, .{ .{ 1, 5 }, .{ 2, 2 } } };
        for (order, 0..) |pair, k| {
            for (pair) |l| {
                const now = &c.lines[l[0]][l[1] + 2];
                now[0] = c.lines[l[0]][l[1] + 1][1];
                now[across + 1] = c.lines[l[0]][l[1] + 1][across];
            }
            for (0..across / 2 + 4) |i| {
                if (i < across / 2) for (pair) |l| try c.place_(k % 3, l[0], l[1], 2 * i, lines[l[0]][l[1]][2 * i]);
                if (i >= 4) for (pair) |l| try c.place_(k % 3, l[0], l[1], 2 * (i - 4) + 1, lines[l[0]][l[1]][2 * (i - 4) + 1]);
            }
        }
        for (from, 0..) |colour, l| for (colour, 0..) |row, n| for (row, 0..) |maybe, x| if (maybe) |p| {
            p.* = @intCast(c.lines[l][n + 2][x + 1]);
        };
        for (&c.lines, [3]usize{ 3, 6, 3 }) |*l, n| {
            l[0] = l[n];
            l[1] = l[n + 1];
        }
    }
    if (c.count != 0) try c.put(0, 8 - @as(u32, c.count));
    return c.out.items;
}

pub const RafOptions = struct {
    model: []const u8 = "X-A2\x00",
    iso: u16 = 200,
    /// How the samples are packed; null: in 16-bit words with no directory.
    packing: ?enum { words, low12, high12, high14, compressed } = .words,
    fuji: FujiOptions = .{},
    /// Top, left, height and width of the picture.
    crop: ?[4]u16 = null,
    black: []const u32 = &.{ 0, 0, 0, 0 },
    /// Green, red, blue.
    wb: [3]u32 = .{ 302, 604, 453 },
    /// Stops, a fraction.
    bias: [2]i16 = .{ 0, 100 },
    distortion: []const [2]i32 = &.{},
    vignetting: []const [2]i32 = &.{},
    /// Bytes of the record of the pattern (Bayer).
    layout: [4]u8 = .{ 0x0A, 0x0B, 0x09, 0x08 },
    note: []const TiffBuilder.Field = &.{},
    /// The samples twice, as the sensors that take two frames.
    twice: bool = false,
};

/// A small RAF: its JPEG with the EXIF, the records, the sensor data. The caller frees it.
pub fn rafFile(gpa: Allocator, pixels: []u16, width: u32, o: RafOptions) Allocator.Error![]u8 {
    var state: std.heap.ArenaAllocator = .init(gpa);
    defer state.deinit();
    const arena = state.allocator();
    const height: u32 = @intCast(pixels.len / width);

    var b: TiffBuilder = try .init(arena, .little, false);
    const exif = try b.ifd(&.{.{ .tag = 0x8827, .value = .{ .shorts = &.{o.iso} } }});
    b.setFirstIfd(try b.ifd(&.{
        .{ .tag = 271, .value = .{ .ascii = "FUJIFILM\x00" } },
        .{ .tag = 272, .value = .{ .ascii = o.model } },
        .{ .tag = 274, .value = .{ .shorts = &.{6} } },
        .{ .tag = 34665, .value = .{ .longs = &.{@intCast(exif)} } },
    }));
    const tiff = try b.finish();
    var jpeg: std.ArrayList(u8) = .empty;
    try jpeg.appendSlice(arena, "\xff\xd8\xff\xe1");
    try beInts(arena, &jpeg, .{@as(u16, @intCast(tiff.len + 8))});
    try jpeg.appendSlice(arena, "Exif\x00\x00");
    try jpeg.appendSlice(arena, tiff);
    try jpeg.appendSlice(arena, "\xff\xc0\x00\x11\x08\x00\x40\x00\x60\x03\x01\x22\x00\x02\x11\x01\x03\x11\x01\xff\xd9");

    var list: std.ArrayList(u8) = .empty;
    const crop: [4]u16 = o.crop orelse .{ 0, 0, @intCast(height), @intCast(width) };
    try beInts(arena, &list, .{ @as(u32, if (o.fuji.cfa.width == 6) 6 else 5), @as(u16, 0x100), @as(u16, 4), @as(u16, @intCast(height)), @as(u16, @intCast(width)) });
    try beInts(arena, &list, .{ @as(u16, 0x110), @as(u16, 4), crop[0], crop[1], @as(u16, 0x111), @as(u16, 4), crop[2], crop[3], @as(u16, 0x130), @as(u16, 4) });
    try list.appendSlice(arena, &o.layout);
    if (o.fuji.cfa.width == 6) {
        try beInts(arena, &list, .{ @as(u16, 0x131), @as(u16, 36) });
        for (0..36) |k| try list.append(arena, o.fuji.cfa.colors[35 - k]);
    }
    try beInts(arena, &list, .{ @as(u16, 0x9650), @as(u16, 4), @as(u16, @bitCast(o.bias[0])), @as(u16, @bitCast(o.bias[1])) });

    var samples: std.ArrayList(u8) = .empty;
    if (o.packing) |p| switch (p) {
        .words => for (pixels) |v| try samples.appendSlice(arena, &std.mem.toBytes(std.mem.nativeToLittle(u16, v))),
        .low12, .high12 => {
            var i: usize = 0;
            while (i < pixels.len) : (i += 8) {
                var v: u96 = 0;
                for (pixels[i..][0..8], 0..) |s, k| v |= @as(u96, s) << @intCast(if (p == .low12) 12 * k else 84 - 12 * k);
                for (0..3) |k| {
                    const word: u32 = @truncate(v >> @intCast(if (p == .low12) 32 * k else 64 - 32 * k));
                    try samples.appendSlice(arena, &std.mem.toBytes(std.mem.nativeToLittle(u32, word)));
                }
            }
        },
        .high14 => {
            var i: usize = 0;
            while (i < pixels.len) : (i += 16) {
                var v: u224 = 0;
                for (pixels[i..][0..16]) |s| v = v << 14 | s;
                for (0..7) |k| try samples.appendSlice(arena, &std.mem.toBytes(std.mem.nativeToLittle(u32, @as(u32, @truncate(v >> @intCast(192 - 32 * k))))));
            }
        },
        .compressed => try samples.appendSlice(arena, try fujiCompress(arena, pixels, width, o.fuji)),
    } else for (pixels) |v| try samples.appendSlice(arena, &std.mem.toBytes(std.mem.nativeToLittle(u16, v)));

    var data: []const u8 = samples.items;
    if (o.packing != null) {
        // The offset is as long whatever it is: made twice.
        var at: u32 = 0;
        for (0..2) |_| {
            var d: TiffBuilder = try .init(arena, .little, false);
            var fields: std.ArrayList(TiffBuilder.Field) = .empty;
            try fields.appendSlice(arena, &.{
                .{ .tag = 0xF001, .value = .{ .longs = &.{width} } },
                .{ .tag = 0xF002, .value = .{ .longs = &.{height} } },
                .{ .tag = 0xF003, .value = .{ .longs = &.{@as(u32, o.fuji.bits)} } },
                .{ .tag = 0xF006, .value = .{ .longs = &.{@as(u32, @intFromBool(o.packing.? == .high12))} } },
                .{ .tag = 0xF007, .value = .{ .longs = &.{at} } },
                .{ .tag = 0xF008, .value = .{ .longs = &.{@as(u32, @intCast(samples.items.len))} } },
                .{ .tag = 0xF00A, .value = .{ .longs = o.black } },
            });
            if (o.distortion.len != 0) try fields.append(arena, .{ .tag = 0xF00B, .value = .{ .srationals = o.distortion } });
            try fields.append(arena, .{ .tag = 0xF00E, .value = .{ .longs = &o.wb } });
            if (o.vignetting.len != 0) try fields.append(arena, .{ .tag = 0xF010, .value = .{ .srationals = o.vignetting } });
            const inner = try d.ifd(fields.items);
            d.setFirstIfd(try d.ifd(&.{.{ .tag = 0xF000, .value = .{ .ifds = &.{inner} } }}));
            const head = try d.finish();
            at = @intCast(head.len);
            data = try std.mem.concat(arena, u8, &.{ head, samples.items });
        }
    }

    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "FUJIFILMCCD-RAW 0201FF109502");
    try out.appendNTimes(arena, 0, 84 - out.items.len);
    const first: u32 = 148;
    const second: u32 = first + @as(u32, @intCast(jpeg.items.len));
    const third: u32 = second + @as(u32, @intCast(list.items.len));
    try beInts(arena, &out, .{ first, second - first, second, third - second, third, @as(u32, @intCast(data.len)) });
    try out.appendNTimes(arena, 0, first - out.items.len);
    if (o.twice) {
        std.mem.writeInt(u32, out.items[128..132], third + @as(u32, @intCast(data.len)), .big);
        std.mem.writeInt(u32, out.items[132..136], @intCast(data.len), .big);
    }
    return std.mem.concat(gpa, u8, &.{ out.items, jpeg.items, list.items, data, if (o.twice) data else "" });
}

/// A lens table for `RafOptions` on 600 × 400: a value of -10·r² at eleven radii.
pub const fuji_curve = curve: {
    var c: [23][2]i32 = undefined;
    c[0] = .{ 32778, 1000 }; // 360.56 / 11
    for (0..11) |k| {
        c[1 + k] = .{ k, 10 };
        c[12 + k] = .{ -@as(i32, k * k), 10 };
    }
    break :curve c;
};

/// The same, of light: 100 at the centre, 50 at the corner.
pub const fuji_light = curve: {
    var c = fuji_curve;
    for (0..11) |k| c[12 + k] = .{ 100 - 5 * @as(i32, k), 1 };
    break :curve c;
};
