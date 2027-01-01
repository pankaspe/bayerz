//! Pentax PEF sensor data. A TIFF whose first IFD holds the samples: 16-bit words, 12 bits packed,
//! or Pentax's compression, Huffman-coded differences from two columns before (`pairs`) whose code
//! table is in the maker note. Black, white, white balance and, on the older bodies, the picture's
//! borders are in the note too.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Rect = core.Rect;
const Tiff = @import("Tiff.zig");
const ByteSource = @import("ByteSource.zig");
const Metadata = @import("Metadata.zig");
const SensorImage = @import("SensorImage.zig");
const pairs = @import("pairs.zig");
const lens_names = @import("lens_names.zig");
const Cfa = SensorImage.Cfa;

/// Why the sensor data could not be decoded.
pub const Error = error{
    /// A layout Bayerz does not decode (yet).
    Unsupported,
    /// Missing or inconsistent fields, data outside the file, a corrupt stream.
    InvalidData,
    Canceled,
} || Allocator.Error;

/// Tags of Pentax's maker note.
pub const tag = struct {
    /// The picture's left and top, its width and height.
    pub const crop_origin: u16 = 0x0038;
    pub const crop_size: u16 = 0x0039;
    /// The lens: two bytes, a series and a place in it.
    pub const lens: u16 = 0x003F;
    /// Whether the picture was taken a stop darker than asked, to save the highlights.
    pub const highlights: u16 = 0x0069;
    pub const white: u16 = 0x007E;
    pub const black: u16 = 0x0200;
    pub const white_balance: u16 = 0x0201;
    pub const codes: u16 = 0x0220;
    pub const pixel_shift: u16 = 0x0243;
};

comptime {
    Tiff.expectUniqueTags(tag);
}

/// TIFF's compression codes.
const compression = struct {
    const none = 1;
    /// PackBits' code: Pentax's word for 12 bits packed.
    const packed12 = 32773;
    const pentax = 65535;
};

/// Photometric interpretations: behind a colour filter array, and without one.
const cfa_photometric = 32803;
const linear_photometric = 34892;

/// Whether the file is a PEF: a TIFF with Pentax's maker note (some are Samsung's) and the sensor
/// data in its first IFD.
pub fn isPef(m: Metadata) bool {
    if (m.tiff.kind != .tiff or m.tiff.big or note(m) == null) return false;
    const p = m.ifd0.int(Tiff.tag.photometric) orelse return false;
    return p == cfa_photometric or p == linear_photometric or m.ifd0.int(Tiff.tag.compression) == compression.pentax;
}

/// The maker note. Two kinds: its offsets counted from the file's start, or from the note's.
pub fn note(m: Metadata) ?Tiff.Ifd {
    // The camera's own DNG keeps it among its private data.
    const at = m.exif.maker_note orelse return ownNote(.init(m.ifd0.bytes(Tiff.tag.dng_private_data, max_private) orelse return null));
    if (at.src.startsWith("AOC\x00")) {
        const order = orderOf(at.src.slice(4, 2) catch return null) orelse m.tiff.endian;
        const t: Tiff = .headless(m.tiff.src, order, at.offset + 6);
        return t.ifd(t.first_ifd, null) catch null;
    }
    return ownNote(at.src);
}

/// Bytes of a DNG's private data looked at, at most.
const max_private = 1 << 24;

/// The name of the lens: a number in the note.
pub fn lensName(m: Metadata) ?[]const u8 {
    const make = m.exif.make orelse return null;
    // Samsung sold some of Pentax's bodies as its own.
    for ([_][]const u8{ "pentax", "ricoh", "asahi", "samsung" }) |name| {
        if (std.ascii.startsWithIgnoreCase(make, name)) break;
    } else return null;
    const n = note(m) orelse return null;
    const b = n.prefix(n.find(tag.lens) orelse return null, 2) orelse return null;
    if (b.len < 2) return null;
    return lens_names.pentax(b[0], b[1]);
}

/// The note whose offsets count from its own start.
fn ownNote(src: ByteSource) ?Tiff.Ifd {
    // The names of those who sold the camera; the byte order comes right after.
    const head = for ([_][]const u8{ "PENTAX \x00", "SAMSUNG\x00", "RICOH\x00" }) |h| {
        if (src.startsWith(h)) break h.len;
    } else return null;
    const order = orderOf(src.slice(head, 2) catch return null) orelse return null;
    const t: Tiff = .headless(src, order, head + 2);
    return t.ifd(t.first_ifd, null) catch null;
}

fn orderOf(b: []const u8) ?std.builtin.Endian {
    if (std.mem.eql(u8, b, "II")) return .little;
    if (std.mem.eql(u8, b, "MM")) return .big;
    return null;
}

pub const Layout = enum { words, packed12, compressed };

/// The samples' place and layout, checked: sizes within limits, data within the file.
pub const Raw = struct {
    width: u32,
    height: u32,
    /// 12 or 14.
    bits: u4,
    layout: Layout,
    endian: std.builtin.Endian,
    /// Null: a monochrome sensor.
    cfa: ?Cfa,
    data: []const u8,
    /// The table of `compressed`.
    codes: Codes = .{},
};

/// The compression's code table: each code as the first of the 12-bit numbers it begins, and its
/// length; the size of the difference is its place in the list.
pub const Codes = struct {
    first: [15]u16 = undefined,
    length: [15]u8 = undefined,
    len: usize = 0,

    fn read(n: Tiff.Ifd, diag: ?*Diagnostic) Error!Codes {
        const e = n.find(tag.codes) orelse return unsupported(diag, "pef without a code table", null);
        const b = n.prefix(e, 256) orelse return invalid(diag, "pef code table outside the file", null);
        if (b.len < 14) return invalid(diag, "pef code table too short", b.len);
        const order = n.tiff.endian;
        var out: Codes = .{};
        const count = (@as(usize, std.mem.readInt(u16, b[0..2], order)) + 12) & 15;
        if (b.len < 14 + count * 3) return invalid(diag, "pef code table too short", b.len);
        out.len = count;
        for (0..count) |k| {
            out.first[k] = std.mem.readInt(u16, b[14 + k * 2 ..][0..2], order);
            out.length[k] = b[14 + count * 2 + k];
        }
        return out;
    }

    fn fill(c: Codes, t: *pairs.Table) error{Corrupt}!void {
        t.* = .{};
        for (c.first[0..c.len], c.length[0..c.len], 0..) |first, length, size| {
            if (length == 0 or length > 12 or first >> 12 != 0) return error.Corrupt;
            if (!t.add(first >> @intCast(12 - length), @intCast(length), @intCast(size))) return error.Corrupt;
        }
    }
};

/// Finds and checks the sensor data of the file whose metadata is `m`, `n` its maker note.
pub fn open(m: Metadata, n: ?Tiff.Ifd, diag: ?*Diagnostic) Error!Raw {
    const T = Tiff.tag;
    const src = m.tiff.src;
    const ifd = m.ifd0;
    const width = ifd.int(T.image_width) orelse return invalid(diag, "no image width", null);
    const height = ifd.int(T.image_length) orelse return invalid(diag, "no image length", null);
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension or width * height > limits.max_pixels) {
        Diagnostic.set(diag, .{ .reason = "sensor size out of limits", .value = width *| height, .expected = limits.max_pixels });
        return error.InvalidData;
    }
    const bits = ifd.int(T.bits_per_sample) orelse 0;
    if (bits != 12 and bits != 14 and bits != 16) return unsupported(diag, "pef bits per sample not 12, 14 or 16", bits);
    const cfa = if (ifd.int(T.photometric) == linear_photometric) null else m.exif.cfa_pattern orelse
        return unsupported(diag, "pef without a colour filter pattern", null);
    if (cfa) |c| if (!c.isBayer()) return unsupported(diag, "pef colour filter pattern not bayer", null);
    const offsets = ifd.ints(T.strip_offsets, 1) orelse return unsupported(diag, "pef not in one strip", null);
    const counts = ifd.ints(T.strip_byte_counts, 1) orelse return unsupported(diag, "pef not in one strip", null);
    if (offsets.len() != 1 or counts.len() != 1) return unsupported(diag, "pef not in one strip", offsets.len());
    const data = src.slice(offsets.get(0), counts.get(0)) catch return invalid(diag, "sensor data outside the file", offsets.get(0));
    var r: Raw = .{
        .width = @intCast(width),
        .height = @intCast(height),
        .bits = if (bits == 14) 14 else 12,
        .layout = .compressed,
        .endian = m.tiff.endian,
        .cfa = cfa,
        .data = data,
    };
    const code = ifd.int(T.compression) orelse 0;
    switch (code) {
        compression.pentax => {
            r.codes = try .read(n orelse return unsupported(diag, "pef without a maker note", null), diag);
            // A bit a sample at least: nothing is allocated for a file that cannot hold its image.
            if (data.len < width * height / 8) return invalid(diag, "sensor data too short for its size", data.len);
        },
        compression.none, compression.packed12 => if (data.len == width * height * 2) {
            r.layout = .words;
        } else if (r.bits == 12 and width % 2 == 0 and data.len >= width * height / 2 * 3) {
            r.layout = .packed12;
        } else return unsupported(diag, "pef packing not known", data.len),
        else => return unsupported(diag, "pef compression not read yet", code),
    }
    return r;
}

/// Decodes the samples of `r`, over `io`'s threads where they are not compressed. They come from
/// `pixels`; the caller owns the result.
pub fn decode(gpa: Allocator, pixels: Allocator, io: std.Io, r: Raw, diag: ?*Diagnostic) Error!SensorImage {
    const image: SensorImage = .{
        .width = r.width,
        .height = r.height,
        .cfa = r.cfa,
        .pixels = try pixels.alloc(u16, @as(usize, r.width) * r.height),
    };
    errdefer pixels.free(image.pixels);
    if (r.layout == .compressed) {
        const table = try gpa.create(pairs.Table);
        defer gpa.destroy(table);
        r.codes.fill(table) catch return invalid(diag, "pef code table corrupt", null);
        pairs.decode(table, r.data, r.width, r.bits, image.pixels) catch return invalid(diag, "compressed sensor data corrupt", null);
    } else {
        const job: Rows = .{ .raw = &r, .out = image.pixels };
        try core.parallel.forRange(io, r.height, rows_per_task, &job, Rows.run);
    }
    return image;
}

const rows_per_task = 64;

const Rows = struct {
    raw: *const Raw,
    out: []u16,

    fn run(job: *const Rows, begin: usize, end: usize) void {
        const w: usize = job.raw.width;
        const stride = if (job.raw.layout == .words) w * 2 else w / 2 * 3;
        for (begin..end) |y| {
            const in = job.raw.data[y * stride ..][0..stride];
            const out = job.out[y * w ..][0..w];
            if (job.raw.layout == .words) {
                for (out, 0..) |*o, k| o.* = std.mem.readInt(u16, in[k * 2 ..][0..2], job.raw.endian);
            } else for (0..w / 2) |k| {
                const v = std.mem.readInt(u24, in[k * 3 ..][0..3], .big);
                out[k * 2] = @intCast(v >> 12);
                out[k * 2 + 1] = @intCast(v & 0xFFF);
            }
        }
    }
};

/// The picture and the photosites it may borrow from.
pub const Areas = struct { active: Rect, crop: Rect };

/// By sensor size, as Adobe's DNG Converter has them: the newer bodies do not say, and the older
/// ones leave out the columns without light.
const geometries = [_]struct { size: [2]u32, active: Rect, crop: Rect }{
    .{ .size = .{ 3936, 2624 }, .active = .{ .x = 0, .y = 0, .width = 3888, .height = 2608 }, .crop = .{ .x = 8, .y = 8, .width = 3872, .height = 2592 } },
    .{ .size = .{ 4352, 2868 }, .active = .{ .x = 0, .y = 0, .width = 4309, .height = 2868 }, .crop = .{ .x = 10, .y = 10, .width = 4288, .height = 2848 } },
    .{ .size = .{ 4736, 3136 }, .active = .{ .x = 0, .y = 2, .width = 4684, .height = 3122 }, .crop = .{ .x = 10, .y = 10, .width = 4672, .height = 3104 } },
    .{ .size = .{ 4832, 3238 }, .active = .{ .x = 14, .y = 28, .width = 4800, .height = 3200 }, .crop = .{ .x = 14, .y = 28, .width = 4800, .height = 3200 } },
    .{ .size = .{ 4864, 3136 }, .active = .{ .x = 0, .y = 0, .width = 4688, .height = 3124 }, .crop = .{ .x = 8, .y = 8, .width = 4672, .height = 3104 } },
    .{ .size = .{ 4992, 3284 }, .active = .{ .x = 10, .y = 0, .width = 4950, .height = 3284 }, .crop = .{ .x = 22, .y = 10, .width = 4928, .height = 3264 } },
    .{ .size = .{ 5504, 3664 }, .active = .{ .x = 0, .y = 0, .width = 5491, .height = 3664 }, .crop = .{ .x = 10, .y = 4, .width = 5472, .height = 3648 } },
    .{ .size = .{ 6080, 4032 }, .active = .{ .x = 10, .y = 4, .width = 6028, .height = 4024 }, .crop = .{ .x = 16, .y = 16, .width = 6016, .height = 4000 } },
    .{ .size = .{ 6080, 4064 }, .active = .{ .x = 58, .y = 28, .width = 6022, .height = 4024 }, .crop = .{ .x = 66, .y = 32, .width = 6000, .height = 4000 } },
    .{ .size = .{ 6112, 4060 }, .active = .{ .x = 54, .y = 28, .width = 6028, .height = 4032 }, .crop = .{ .x = 60, .y = 44, .width = 6016, .height = 4000 } },
    .{ .size = .{ 6304, 4224 }, .active = .{ .x = 26, .y = 34, .width = 6224, .height = 4160 }, .crop = .{ .x = 54, .y = 58, .width = 6192, .height = 4128 } },
    .{ .size = .{ 7392, 4950 }, .active = .{ .x = 6, .y = 18, .width = 7376, .height = 4932 }, .crop = .{ .x = 14, .y = 28, .width = 7360, .height = 4912 } },
    .{ .size = .{ 7424, 5552 }, .active = .{ .x = 48, .y = 29, .width = 7328, .height = 5502 }, .crop = .{ .x = 80, .y = 59, .width = 7264, .height = 5440 } },
    .{ .size = .{ 8384, 6208 }, .active = .{ .x = 58, .y = 8, .width = 8256, .height = 6192 }, .crop = .{ .x = 58, .y = 8, .width = 8256, .height = 6192 } },
};

pub fn areas(n: ?Tiff.Ifd, r: Raw) Areas {
    for (geometries) |g| if (g.size[0] == r.width and g.size[1] == r.height) return .{ .active = g.active, .crop = g.crop };
    const sensor: Rect = .sized(r.width, r.height);
    const none: Areas = .{ .active = sensor, .crop = sensor };
    const ifd = n orelse return none;
    const at = two(ifd, tag.crop_origin) orelse return none;
    const size = two(ifd, tag.crop_size) orelse return none;
    const crop: Rect = .{ .x = at[0], .y = at[1], .width = size[0], .height = size[1] };
    if (crop.isEmpty() or !sensor.contains(crop)) return none;
    return .{ .active = sensor, .crop = crop };
}

/// What developing the samples needs; null where the file does not say.
pub const Levels = struct {
    /// Red, green on red rows, green on blue rows, blue.
    black: ?[4]u32 = null,
    white: ?u32 = null,
    /// The multipliers of red, green and blue.
    wb: ?[3]f64 = null,
    /// Taken a stop darker than asked, to save the highlights.
    saved_highlights: bool = false,
};

pub fn levels(n: ?Tiff.Ifd, cfa: ?Cfa) Levels {
    const ifd = n orelse return .{};
    var out: Levels = .{};
    if (four(ifd, tag.black)) |b| {
        // Written by place in the pattern, row by row.
        var by_colour = b;
        if (cfa) |c| if (c.isBayer()) for (b, 0..) |v, k| {
            const x: u32 = @intCast(k % 2);
            const y: u32 = @intCast(k / 2);
            // A green goes by the other colour of its row.
            const to: usize = switch (c.at(x, y)) {
                0 => 0,
                2 => 3,
                else => if (c.at(x ^ 1, y) == 0) 1 else 2,
            };
            by_colour[to] = v;
        };
        out.black = by_colour;
    }
    if (four(ifd, tag.white_balance)) |v| {
        if (v[0] != 0 and v[1] != 0 and v[2] != 0 and v[3] != 0) {
            out.wb = .{ @floatFromInt(v[0]), @as(f64, @floatFromInt(v[1] + v[2])) / 2, @floatFromInt(v[3]) };
        }
    }
    if (ifd.int(tag.white)) |w| if (w <= std.math.maxInt(u16)) {
        out.white = @intCast(w);
    };
    if (ifd.bytes(tag.highlights, 8)) |b| out.saved_highlights = b.len > 0 and b[0] == 1;
    return out;
}

/// Whether the photo is four frames, the sensor moved by a photosite between them.
pub fn pixelShift(n: Tiff.Ifd) bool {
    const b = n.bytes(tag.pixel_shift, 1024) orelse return false;
    return b.len > 0 and b[0] == 1;
}

fn two(ifd: Tiff.Ifd, t: u16) ?[2]u32 {
    return some(2, ifd, t);
}

fn four(ifd: Tiff.Ifd, t: u16) ?[4]u32 {
    return some(4, ifd, t);
}

/// `n` 16-bit numbers.
fn some(comptime n: usize, ifd: Tiff.Ifd, t: u16) ?[n]u32 {
    const v = ifd.ints(t, n) orelse return null;
    if (v.len() != n) return null;
    var out: [n]u32 = undefined;
    for (&out, 0..) |*o, k| o.* = std.math.cast(u16, v.get(k)) orelse return null;
    return out;
}

fn invalid(diag: ?*Diagnostic, reason: []const u8, value: ?u64) error{InvalidData} {
    Diagnostic.set(diag, .{ .reason = reason, .value = value });
    return error.InvalidData;
}

fn unsupported(diag: ?*Diagnostic, reason: []const u8, value: ?u64) error{Unsupported} {
    Diagnostic.set(diag, .{ .reason = reason, .value = value });
    return error.Unsupported;
}

test {
    _ = @import("tests/pentax_test.zig");
}
