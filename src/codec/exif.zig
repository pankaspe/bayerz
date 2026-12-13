//! EXIF writer: what a photo says about itself (camera, lens, shooting data, place), written
//! as TIFF directories, little-endian: a whole stream for JPEG's APP1 and PNG's eXIf, or a
//! block of directories placed inside a TIFF file of the caller's (`block`).

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Rational = struct { numerator: u32, denominator: u32 };
pub const SRational = struct { numerator: i32, denominator: i32 };

/// Where the photo was taken.
pub const Gps = struct {
    /// Degrees, minutes, seconds.
    latitude: [3]Rational,
    /// 'N' or 'S'.
    latitude_ref: u8,
    longitude: [3]Rational,
    /// 'E' or 'W'.
    longitude_ref: u8,
    /// Metres.
    altitude: ?Rational = null,
    below_sea_level: bool = false,
    /// UTC hours, minutes, seconds.
    time: ?[3]Rational = null,
    /// UTC, "YYYY:MM:DD".
    date: ?[]const u8 = null,
};

/// The fields written; those null are left out. Texts: at most `max_text` bytes, no NUL.
pub const Fields = struct {
    make: ?[]const u8 = null,
    model: ?[]const u8 = null,
    software: ?[]const u8 = null,
    artist: ?[]const u8 = null,
    copyright: ?[]const u8 = null,
    /// "YYYY:MM:DD HH:MM:SS".
    date_time_original: ?[]const u8 = null,
    /// "+HH:MM".
    offset_time_original: ?[]const u8 = null,
    /// Seconds.
    exposure_time: ?Rational = null,
    f_number: ?Rational = null,
    /// Over 65 535 is written as 65 535, as EXIF says.
    iso: ?u32 = null,
    /// EV.
    exposure_bias: ?SRational = null,
    /// Millimetres.
    focal_length: ?Rational = null,
    focal_length_35mm: ?u16 = null,
    exposure_program: ?u16 = null,
    metering_mode: ?u16 = null,
    flash: ?u16 = null,
    white_balance: ?u16 = null,
    body_serial_number: ?[]const u8 = null,
    lens_make: ?[]const u8 = null,
    lens_model: ?[]const u8 = null,
    lens_serial_number: ?[]const u8 = null,
    /// 1 for sRGB, 0xFFFF for any other space (EXIF's "uncalibrated").
    color_space: ?u16 = null,
    /// The picture's size, in pixels (JPEG's and PNG's encoders set it; TIFF has its own).
    width: ?u32 = null,
    height: ?u32 = null,
    gps: ?Gps = null,
    /// Set by the JPEG encoder: the fields EXIF asks of a JPEG (YCbCr, chroma centred).
    jpeg: bool = false,
};

/// Longest text written.
pub const max_text = 255;
/// Longest stream: what one JPEG APP1 segment holds after its "Exif\0\0".
pub const max_stream = 65533 - 6;

pub const Error = Allocator.Error || error{
    /// A text too long or holding a NUL, or a GPS reference that is not a letter it can be.
    InvalidMetadata,
    TooLarge,
};

/// One entry of a directory, its value field resolved (the value itself when it fits, else
/// the offset of its data), little-endian.
pub const Entry = struct {
    tag: u16,
    type: u16,
    count: u32,
    value: [4]u8,
};

/// IFD0's entries and the bytes they point to, laid out at an offset of a TIFF file.
pub const Block = struct {
    /// To be written at the offset given to `block`.
    bytes: []u8,
    /// For IFD0, sorted by tag; merge them with the file's own.
    ifd0: [ifd0_max]Entry = undefined,
    ifd0_len: usize = 0,

    pub fn entries(b: *const Block) []const Entry {
        return b.ifd0[0..b.ifd0_len];
    }

    pub fn deinit(b: *Block, gpa: Allocator) void {
        gpa.free(b.bytes);
        b.* = undefined;
    }
};

/// Most entries a block gives IFD0.
pub const ifd0_max = 10;

/// Checks what the writer relies on.
pub fn validate(f: *const Fields) Error!void {
    inline for (.{ "make", "model", "software", "artist", "copyright", "date_time_original", "offset_time_original", "body_serial_number", "lens_make", "lens_model", "lens_serial_number" }) |name| {
        if (@field(f, name)) |t| try checkText(t);
    }
    if (f.gps) |g| {
        if (g.latitude_ref != 'N' and g.latitude_ref != 'S') return error.InvalidMetadata;
        if (g.longitude_ref != 'E' and g.longitude_ref != 'W') return error.InvalidMetadata;
        if (g.date) |d| try checkText(d);
    }
}

fn checkText(t: []const u8) Error!void {
    if (t.len > max_text or std.mem.indexOfScalar(u8, t, 0) != null) return error.InvalidMetadata;
}

/// The directories of `f` for a TIFF file, their bytes at `base` of it (an even offset).
pub fn block(gpa: Allocator, f: *const Fields, base: u32) Error!Block {
    try validate(f);
    std.debug.assert(base & 1 == 0);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();

    var ifd0: Dir = .{};
    try ifd0.ascii(a, 0x010F, f.make);
    try ifd0.ascii(a, 0x0110, f.model);
    try ifd0.short(a, 0x0112, 1); // the picture is written upright
    try ifd0.ascii(a, 0x0131, f.software);
    try ifd0.ascii(a, 0x013B, f.artist);
    if (f.jpeg) try ifd0.short(a, 0x0213, 1);
    try ifd0.ascii(a, 0x8298, f.copyright);

    var exif: Dir = .{};
    try exif.rational(a, 0x829A, f.exposure_time);
    try exif.rational(a, 0x829D, f.f_number);
    try exif.short(a, 0x8822, f.exposure_program);
    if (f.iso) |v| try exif.short(a, 0x8827, @intCast(@min(v, 65535)));
    try exif.add(0x9000, type_undefined, 4, "0232");
    try exif.ascii(a, 0x9003, f.date_time_original);
    try exif.ascii(a, 0x9011, f.offset_time_original);
    if (f.jpeg) try exif.add(0x9101, type_undefined, 4, &.{ 1, 2, 3, 0 });
    if (f.exposure_bias) |v| try exif.add(0x9204, type_srational, 1, try pair(a, i32, v.numerator, v.denominator));
    try exif.short(a, 0x9207, f.metering_mode);
    try exif.short(a, 0x9209, f.flash);
    try exif.rational(a, 0x920A, f.focal_length);
    try exif.add(0xA000, type_undefined, 4, "0100");
    try exif.short(a, 0xA001, f.color_space);
    try exif.long(a, 0xA002, f.width);
    try exif.long(a, 0xA003, f.height);
    try exif.short(a, 0xA403, f.white_balance);
    try exif.short(a, 0xA405, f.focal_length_35mm);
    try exif.ascii(a, 0xA431, f.body_serial_number);
    try exif.ascii(a, 0xA433, f.lens_make);
    try exif.ascii(a, 0xA434, f.lens_model);
    try exif.ascii(a, 0xA435, f.lens_serial_number);

    var gps: Dir = .{};
    if (f.gps) |g| {
        try gps.add(0x0000, type_byte, 4, &.{ 2, 3, 0, 0 });
        try gps.add(0x0001, type_ascii, 2, try a.dupe(u8, &.{ g.latitude_ref, 0 }));
        try gps.add(0x0002, type_rational, 3, try rationals(a, &g.latitude));
        try gps.add(0x0003, type_ascii, 2, try a.dupe(u8, &.{ g.longitude_ref, 0 }));
        try gps.add(0x0004, type_rational, 3, try rationals(a, &g.longitude));
        if (g.altitude) |alt| {
            try gps.add(0x0005, type_byte, 1, try a.dupe(u8, &.{@intFromBool(g.below_sea_level)}));
            try gps.rational(a, 0x0006, alt);
        }
        if (g.time) |t| try gps.add(0x0007, type_rational, 3, try rationals(a, &t));
        try gps.ascii(a, 0x001D, g.date);
    }

    // Where each part goes: IFD0's data, then the EXIF directory, then the GPS one.
    const exif_at = base + ifd0.dataSize();
    const gps_at = exif_at + exif.size();
    const end = gps_at + if (f.gps != null) gps.size() else 0;
    var le: [4]u8 = undefined;
    std.mem.writeInt(u32, &le, exif_at, .little);
    try ifd0.add(0x8769, type_long, 1, try a.dupe(u8, &le));
    if (f.gps != null) {
        std.mem.writeInt(u32, &le, gps_at, .little);
        try ifd0.add(0x8825, type_long, 1, try a.dupe(u8, &le));
    }

    var out: Block = .{ .bytes = try gpa.alloc(u8, end - base) };
    errdefer gpa.free(out.bytes);
    var w: std.Io.Writer = .fixed(out.bytes);
    ifd0.sort();
    var data_at = base;
    for (ifd0.items[0..ifd0.len], 0..) |e, k| {
        out.ifd0[k] = e.resolve(&data_at);
        if (e.data.len > 4) writeData(&w, e.data) catch unreachable;
    }
    out.ifd0_len = ifd0.len;
    exif.write(&w, exif_at) catch unreachable;
    if (f.gps != null) gps.write(&w, gps_at) catch unreachable;
    std.debug.assert(w.end == out.bytes.len);
    return out;
}

/// `f` as a whole little-endian TIFF stream: header, `block`, then IFD0. Owned by the caller.
pub fn stream(gpa: Allocator, f: *const Fields) Error![]u8 {
    var b = try block(gpa, f, 8);
    defer b.deinit(gpa);
    const entries = b.entries();
    const ifd_at = 8 + b.bytes.len;
    const len = ifd_at + 2 + 12 * entries.len + 4;
    if (len > max_stream) return error.TooLarge;
    const out = try gpa.alloc(u8, len);
    errdefer gpa.free(out);
    var w: std.Io.Writer = .fixed(out);
    w.writeAll(&.{ 'I', 'I', 0x2a, 0 }) catch unreachable;
    w.writeInt(u32, @intCast(ifd_at), .little) catch unreachable;
    w.writeAll(b.bytes) catch unreachable;
    w.writeInt(u16, @intCast(entries.len), .little) catch unreachable;
    for (entries) |e| writeEntry(&w, e) catch unreachable;
    w.writeInt(u32, 0, .little) catch unreachable;
    return out;
}

/// `stream` of `f` with the picture's size set from `raster`; null without `f`.
pub fn forRaster(gpa: Allocator, f: ?*const Fields, raster: anytype, jpeg: bool) Error!?[]u8 {
    var sized = (f orelse return null).*;
    sized.width = raster.width;
    sized.height = raster.height;
    sized.jpeg = jpeg;
    return try stream(gpa, &sized);
}

/// Writes one directory entry.
pub fn writeEntry(w: *std.Io.Writer, e: Entry) std.Io.Writer.Error!void {
    try w.writeInt(u16, e.tag, .little);
    try w.writeInt(u16, e.type, .little);
    try w.writeInt(u32, e.count, .little);
    try w.writeAll(&e.value);
}

const type_byte = 1;
const type_ascii = 2;
const type_short = 3;
const type_long = 4;
const type_rational = 5;
const type_undefined = 7;
const type_srational = 10;

/// A directory being made: entries with their data, little-endian.
const Dir = struct {
    items: [24]Raw = undefined,
    len: usize = 0,

    const Raw = struct {
        tag: u16,
        type: u16,
        count: u32,
        data: []const u8,

        /// Its entry, the data (when it does not fit) at `data_at`, which moves past it.
        fn resolve(r: Raw, data_at: *u32) Entry {
            var e: Entry = .{ .tag = r.tag, .type = r.type, .count = r.count, .value = @splat(0) };
            if (r.data.len <= 4) {
                @memcpy(e.value[0..r.data.len], r.data);
            } else {
                std.mem.writeInt(u32, &e.value, data_at.*, .little);
                data_at.* += @intCast(even(r.data.len));
            }
            return e;
        }
    };

    fn add(d: *Dir, tag: u16, kind: u16, count: u32, data: []const u8) Allocator.Error!void {
        d.items[d.len] = .{ .tag = tag, .type = kind, .count = count, .data = data };
        d.len += 1;
    }

    fn ascii(d: *Dir, a: Allocator, tag: u16, text: ?[]const u8) Allocator.Error!void {
        const t = text orelse return;
        const data = try a.alloc(u8, t.len + 1);
        @memcpy(data[0..t.len], t);
        data[t.len] = 0;
        try d.add(tag, type_ascii, @intCast(data.len), data);
    }

    fn short(d: *Dir, a: Allocator, tag: u16, v: ?u16) Allocator.Error!void {
        const data = try a.alloc(u8, 2);
        std.mem.writeInt(u16, data[0..2], v orelse return, .little);
        try d.add(tag, type_short, 1, data);
    }

    fn long(d: *Dir, a: Allocator, tag: u16, v: ?u32) Allocator.Error!void {
        const data = try a.alloc(u8, 4);
        std.mem.writeInt(u32, data[0..4], v orelse return, .little);
        try d.add(tag, type_long, 1, data);
    }

    fn rational(d: *Dir, a: Allocator, tag: u16, v: ?Rational) Allocator.Error!void {
        const r = v orelse return;
        try d.add(tag, type_rational, 1, try pair(a, u32, r.numerator, r.denominator));
    }

    fn sort(d: *Dir) void {
        std.mem.sort(Raw, d.items[0..d.len], {}, struct {
            fn lt(_: void, x: Raw, y: Raw) bool {
                return x.tag < y.tag;
            }
        }.lt);
    }

    /// Bytes of the data that does not fit in the entries.
    fn dataSize(d: *const Dir) u32 {
        var n: usize = 0;
        for (d.items[0..d.len]) |r| if (r.data.len > 4) {
            n += even(r.data.len);
        };
        return @intCast(n);
    }

    /// Bytes of the whole directory, its data included.
    fn size(d: *const Dir) u32 {
        return @intCast(2 + 12 * d.len + 4 + d.dataSize());
    }

    /// The directory at `at`, its data right after it.
    fn write(d: *Dir, w: *std.Io.Writer, at: u32) std.Io.Writer.Error!void {
        d.sort();
        try w.writeInt(u16, @intCast(d.len), .little);
        var data_at: u32 = at + @as(u32, @intCast(2 + 12 * d.len + 4));
        for (d.items[0..d.len]) |r| try writeEntry(w, r.resolve(&data_at));
        try w.writeInt(u32, 0, .little); // no next directory
        for (d.items[0..d.len]) |r| if (r.data.len > 4) try writeData(w, r.data);
    }
};

fn writeData(w: *std.Io.Writer, data: []const u8) std.Io.Writer.Error!void {
    try w.writeAll(data);
    if (data.len & 1 != 0) try w.writeByte(0);
}

fn pair(a: Allocator, comptime T: type, n: T, d: T) Allocator.Error![]const u8 {
    const data = try a.alloc(u8, 8);
    std.mem.writeInt(T, data[0..4], n, .little);
    std.mem.writeInt(T, data[4..8], d, .little);
    return data;
}

fn rationals(a: Allocator, rs: *const [3]Rational) Allocator.Error![]const u8 {
    const data = try a.alloc(u8, 24);
    for (rs, 0..) |r, k| {
        std.mem.writeInt(u32, data[k * 8 ..][0..4], r.numerator, .little);
        std.mem.writeInt(u32, data[k * 8 + 4 ..][0..4], r.denominator, .little);
    }
    return data;
}

fn even(n: usize) usize {
    return n + (n & 1);
}

test {
    _ = @import("tests/exif_test.zig");
}
