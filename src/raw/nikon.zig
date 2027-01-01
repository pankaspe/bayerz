//! Nikon NEF and NRW sensor data. A classic TIFF one of whose SubIFDs holds the samples, in one of
//! two families:
//! - uncompressed, in one strip or many, packed in half a dozen ways that change with the body;
//! - Nikon's own compression, lossless or not: differences from the sample two columns before,
//!   Huffman-coded with one of six fixed tables, then a curve back to the sensor's levels. The
//!   first values and the curve are in the maker note.
//! The small raw of two bodies is neither: pixels, brightness and two colours each pair of them
//! shares, already multiplied for a white and behind a curve.
//! Black, white balance and the picture's borders are in the maker note too.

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
const bit_reader = @import("bit_reader.zig");
const radial = @import("radial.zig");
const ycc = @import("ycc.zig");
const Cfa = SensorImage.Cfa;

/// Why the sensor data could not be decoded.
pub const Error = error{
    /// A layout Bayerz does not decode (yet).
    Unsupported,
    /// Missing or inconsistent fields, data outside the file, a corrupt stream.
    InvalidData,
    Canceled,
} || Allocator.Error;

/// Tags of Nikon's maker note.
pub const tag = struct {
    pub const iso: u16 = 0x0002;
    pub const white_balance: u16 = 0x000C;
    pub const color_balance_a: u16 = 0x0014;
    pub const black: u16 = 0x003D;
    pub const iso_info: u16 = 0x0025;
    /// Whether the camera corrected the distortion (the Coolpix).
    pub const distortion_control: u16 = 0x002B;
    pub const crop: u16 = 0x0045;
    /// Focal lengths and apertures: shortest, longest, then the widest aperture at each.
    pub const lens: u16 = 0x0084;
    pub const contrast_curve: u16 = 0x008C;
    pub const compression: u16 = 0x0093;
    pub const linearization: u16 = 0x0096;
    pub const color_balance: u16 = 0x0097;
    pub const shutter_count: u16 = 0x00A7;
};

comptime {
    Tiff.expectUniqueTags(tag);
}

/// In the raw IFD: a second maker note, of what the sensor data needs.
const raw_note: u16 = 0xC7D5;
/// In it, the lens's distortion.
const distortion: u16 = 0x0005;
/// The same on the Coolpix, a curve.
const distortion_curve: u16 = 0x0002;

/// TIFF's compression codes.
const codes = struct {
    const none = 1;
    const nikon = 34713;
};

/// Photometric interpretation of samples behind a colour filter array.
const cfa_photometric = 32803;

/// Whether the file is a NEF or an NRW: a TIFF of Nikon's with an IFD of sensor data.
pub fn isNef(m: Metadata) bool {
    const make = m.exif.make orelse return false;
    return m.tiff.kind == .tiff and !m.tiff.big and std.ascii.startsWithIgnoreCase(make, "nikon") and rawIfd(m) != null;
}

/// Whether the body is one of the compacts that write NRW.
pub fn isCoolpix(m: Metadata) bool {
    return std.ascii.startsWithIgnoreCase(m.exif.model orelse "", "coolpix");
}

/// The largest IFD of sensor data (one Coolpix has a small one as well).
fn rawIfd(m: Metadata) ?Tiff.Ifd {
    const T = Tiff.tag;
    const subs = m.ifd0.ints(T.sub_ifds, 8) orelse return null;
    var best: ?Tiff.Ifd = null;
    var most: u64 = 0;
    for (0..subs.len()) |k| {
        const ifd = m.tiff.ifd(subs.get(k), null) catch continue;
        if (ifd.int(T.photometric) != cfa_photometric) continue;
        const size = (ifd.int(T.image_width) orelse 0) *| (ifd.int(T.image_length) orelse 0);
        if (size > most) {
            most = size;
            best = ifd;
        }
    }
    return best;
}

/// The maker note of a file whose maker is Nikon. Three kinds: a TIFF of its own after ten bytes,
/// an IFD after eight, a bare IFD (the D1's).
pub fn note(m: Metadata) ?Tiff.Ifd {
    const make = m.exif.make orelse return null;
    if (!std.ascii.startsWithIgnoreCase(make, "nikon")) return null;
    const at = m.exif.maker_note orelse return null;
    if (!at.src.startsWith("Nikon\x00")) return m.tiff.ifd(at.offset, null) catch null;
    return noteAt(m.tiff.src, at.offset) orelse m.tiff.ifd(at.offset + 8, null) catch null;
}

/// The IFD of a note that is a TIFF of its own, ten bytes after `offset`. Its offsets may lead past
/// what the tag says is its length: they have the whole rest of the file.
fn noteAt(src: ByteSource, offset: u64) ?Tiff.Ifd {
    const head = src.slice(offset, 10) catch return null;
    if (!std.mem.startsWith(u8, head, "Nikon\x00")) return null;
    const rest = src.sub(offset + 10, src.len() - offset - 10) catch return null;
    const t = Tiff.open(rest, .{}, null) catch return null;
    return t.ifd(t.first_ifd, null) catch null;
}

/// The photosites that saw light and the picture, for the sensor sizes whose files do not say.
const Geometry = struct {
    size: [2]u32 = .{ 0, 0 },
    /// Only this body's, when others have a sensor of the same size with other borders.
    model: ?[]const u8 = null,
    /// Null when the size is not known: all of it.
    active: ?Rect = null,
    crop: Rect = .{},

    fn of(width: u32, height: u32, model: []const u8) Geometry {
        return for (geometries) |g| {
            if (g.size[0] == width and g.size[1] == height and (g.model == null or std.mem.eql(u8, g.model.?, model))) break g;
        } else .{};
    }

    /// The row after the last with light, of a sensor of `height`.
    fn bottom(g: Geometry, height: u32) u32 {
        return if (g.active) |a| a.y + a.height else height;
    }
};

/// The first that fits; the pictures are those of Adobe's DNG Converter.
const geometries = [_]Geometry{
    .{ .size = .{ 3034, 2024 }, .model = "NIKON D100", .active = .{ .x = 2, .y = 0, .width = 3032, .height = 2024 }, .crop = .{ .x = 13, .y = 12, .width = 3008, .height = 2000 } },
    .{ .size = .{ 2496, 1648 }, .active = .{ .x = 6, .y = 0, .width = 2482, .height = 1648 }, .crop = .{ .x = 16, .y = 9, .width = 2464, .height = 1632 } },
    .{ .size = .{ 2012, 1324 }, .active = .{ .x = 0, .y = 0, .width = 2012, .height = 1324 }, .crop = .{ .x = 6, .y = 6, .width = 2000, .height = 1312 } },
    .{ .size = .{ 3948, 2604 }, .active = .{ .x = 0, .y = 0, .width = 3948, .height = 2604 }, .crop = .{ .x = 12, .y = 6, .width = 3872, .height = 2592 } },
    .{ .size = .{ 4672, 3084 }, .active = .{ .x = 6, .y = 0, .width = 4644, .height = 3084 }, .crop = .{ .x = 24, .y = 6, .width = 4608, .height = 3072 } },
    .{ .size = .{ 3040, 2014 }, .active = .{ .x = 0, .y = 0, .width = 3040, .height = 2014 }, .crop = .{ .x = 15, .y = 7, .width = 3008, .height = 2000 } },
    .{ .size = .{ 3280, 2454 }, .active = .{ .x = 0, .y = 0, .width = 3280, .height = 2454 }, .crop = .{ .x = 5, .y = 1, .width = 3264, .height = 2448 } },
    .{ .size = .{ 3900, 2611 }, .active = .{ .x = 0, .y = 0, .width = 3900, .height = 2611 }, .crop = .{ .x = 14, .y = 9, .width = 3872, .height = 2592 } },
    .{ .size = .{ 3904, 2606 }, .active = .{ .x = 0, .y = 0, .width = 3904, .height = 2604 }, .crop = .{ .x = 12, .y = 6, .width = 3872, .height = 2592 } },
    .{ .size = .{ 3904, 2616 }, .model = "NIKON D200", .active = .{ .x = 1, .y = 0, .width = 3900, .height = 2616 }, .crop = .{ .x = 16, .y = 12, .width = 3872, .height = 2592 } },
    .{ .size = .{ 3904, 2616 }, .active = .{ .x = 0, .y = 0, .width = 3900, .height = 2613 }, .crop = .{ .x = 14, .y = 9, .width = 3872, .height = 2592 } },
    .{ .size = .{ 4032, 3024 }, .active = .{ .x = 0, .y = 0, .width = 4032, .height = 3024 }, .crop = .{ .x = 16, .y = 12, .width = 4000, .height = 3000 } },
    .{ .size = .{ 4288, 2844 }, .active = .{ .x = 2, .y = 0, .width = 4284, .height = 2844 }, .crop = .{ .x = 15, .y = 6, .width = 4256, .height = 2832 } },
    .{ .size = .{ 4320, 2868 }, .active = .{ .x = 0, .y = 0, .width = 4312, .height = 2868 }, .crop = .{ .x = 16, .y = 10, .width = 4288, .height = 2848 } },
    .{ .size = .{ 4352, 2868 }, .model = "NIKON D300", .active = .{ .x = 0, .y = 0, .width = 4320, .height = 2868 }, .crop = .{ .x = 15, .y = 10, .width = 4288, .height = 2848 } },
    .{ .size = .{ 4352, 2868 }, .model = "NIKON D300S", .active = .{ .x = 0, .y = 0, .width = 4320, .height = 2868 }, .crop = .{ .x = 15, .y = 10, .width = 4288, .height = 2848 } },
    .{ .size = .{ 4352, 2868 }, .active = .{ .x = 0, .y = 0, .width = 4310, .height = 2868 }, .crop = .{ .x = 11, .y = 10, .width = 4288, .height = 2848 } },
    .{ .size = .{ 4620, 3084 }, .active = .{ .x = 0, .y = 0, .width = 4620, .height = 3082 }, .crop = .{ .x = 6, .y = 6, .width = 4608, .height = 3072 } },
    .{ .size = .{ 4624, 3470 }, .active = .{ .x = 0, .y = 0, .width = 4624, .height = 3470 }, .crop = .{ .x = 8, .y = 7, .width = 4608, .height = 3456 } },
    .{ .size = .{ 4936, 3288 }, .active = .{ .x = 0, .y = 0, .width = 4936, .height = 3288 }, .crop = .{ .x = 4, .y = 4, .width = 4928, .height = 3280 } },
    .{ .size = .{ 4992, 3280 }, .active = .{ .x = 0, .y = 0, .width = 4948, .height = 3280 }, .crop = .{ .x = 8, .y = 8, .width = 4928, .height = 3264 } },
    .{ .size = .{ 4992, 3292 }, .active = .{ .x = 2, .y = 0, .width = 4940, .height = 3292 }, .crop = .{ .x = 8, .y = 6, .width = 4928, .height = 3280 } },
    .{ .size = .{ 5200, 3902 }, .active = .{ .x = 0, .y = 0, .width = 5200, .height = 3902 }, .crop = .{ .x = 8, .y = 7, .width = 5184, .height = 3888 } },
    .{ .size = .{ 5248, 3504 }, .active = .{ .x = 0, .y = 0, .width = 5248, .height = 3502 }, .crop = .{ .x = 8, .y = 8, .width = 5232, .height = 3488 } },
    .{ .size = .{ 5584, 3726 }, .active = .{ .x = 0, .y = 0, .width = 5584, .height = 3724 }, .crop = .{ .x = 8, .y = 7, .width = 5568, .height = 3712 } },
    .{ .size = .{ 6016, 4016 }, .active = .{ .x = 0, .y = 0, .width = 6016, .height = 4016 }, .crop = .{ .x = 8, .y = 8, .width = 6000, .height = 4000 } },
    .{ .size = .{ 6032, 4032 }, .active = .{ .x = 0, .y = 0, .width = 6032, .height = 4032 }, .crop = .{ .x = 8, .y = 8, .width = 6016, .height = 4016 } },
    .{ .size = .{ 6036, 4020 }, .active = .{ .x = 0, .y = 0, .width = 6036, .height = 4020 }, .crop = .{ .x = 18, .y = 10, .width = 6000, .height = 4000 } },
    .{ .size = .{ 6080, 4012 }, .active = .{ .x = 0, .y = 0, .width = 6034, .height = 4012 }, .crop = .{ .x = 8, .y = 6, .width = 6016, .height = 4000 } },
    .{ .size = .{ 6080, 4028 }, .active = .{ .x = 0, .y = 0, .width = 6034, .height = 4028 }, .crop = .{ .x = 8, .y = 6, .width = 6016, .height = 4016 } },
    .{ .size = .{ 6080, 4044 }, .active = .{ .x = 0, .y = 0, .width = 6080, .height = 4044 }, .crop = .{ .x = 15, .y = 6, .width = 6048, .height = 4032 } },
    .{ .size = .{ 7380, 4928 }, .active = .{ .x = 0, .y = 0, .width = 7372, .height = 4920 }, .crop = .{ .x = 12, .y = 8, .width = 7360, .height = 4912 } },
    .{ .size = .{ 7424, 4924 }, .active = .{ .x = 0, .y = 0, .width = 7378, .height = 4924 }, .crop = .{ .x = 8, .y = 6, .width = 7360, .height = 4912 } },
};

/// How the samples are laid.
pub const Layout = enum {
    /// 16-bit words in the file's byte order.
    words,
    /// 12 bits at the top of big-endian 16-bit words.
    high_words,
    /// 12 bits each, the first in the high bits.
    packed12,
    /// 12 bits each, ten in every sixteen bytes (the last byte empty): the D100.
    padded12,
    /// 12 bits each, the first in the high bits of little-endian 32-bit words.
    swapped12,
    /// 12 or 14 bits each, the first in the low bits; some bodies end rows on whole sixteen bytes.
    low12,
    low14,
    /// Nikon's compression.
    compressed,
    /// Pixels, not photosites: 12 bits each of two pixels' brightness and the two colours they share.
    small,

    /// Bytes in a row of `width` samples when `total` bytes hold `height` of them; null when they
    /// are not laid so.
    fn stride(l: Layout, width: u64, height: u64, total: u64) ?u64 {
        const bare: u64 = switch (l) {
            .words, .high_words => width * 2,
            .packed12, .low12 => if (width % 2 == 0) width / 2 * 3 else return null,
            .swapped12 => if (width % 8 == 0) width / 2 * 3 else return null,
            .padded12 => (width + 9) / 10 * 16,
            .low14 => (width * 14 + 7) / 8,
            .compressed, .small => return null,
        };
        if (total == bare * height) return bare;
        if (l != .low12 and l != .low14) return null;
        const whole = std.mem.alignForward(u64, bare, 16);
        return if (total == whole * height) whole else null;
    }
};

/// Most strips of one image: a row each, at the most.
const max_strips = limits.max_dimension;

/// The samples' place and layout, checked: sizes within limits, data within the file.
pub const Raw = struct {
    ifd: Tiff.Ifd,
    width: u32,
    height: u32,
    /// 12 or 14.
    bits: u4,
    layout: Layout,
    /// Null for the small raw, whose samples are pixels.
    cfa: ?Cfa,
    src: ByteSource,
    rows_per_strip: u32,
    offsets: Tiff.Ints,
    /// Bytes in a row, not compressed.
    stride: usize = 0,
    /// The even rows first, then the odd ones.
    interlaced: bool = false,
    geometry: Geometry,
    /// Of the compressed samples.
    data: []const u8 = &.{},
    coding: Coding = undefined,
};

/// Finds and checks the sensor data of the file whose metadata is `m`, `n` its maker note.
pub fn open(m: Metadata, n: ?Tiff.Ifd, diag: ?*Diagnostic) Error!Raw {
    const T = Tiff.tag;
    const src = m.tiff.src;
    const ifd = rawIfd(m) orelse return unsupported(diag, "nef without a raw ifd", null);
    const width = ifd.int(T.image_width) orelse return invalid(diag, "no image width", null);
    const height = ifd.int(T.image_length) orelse return invalid(diag, "no image length", null);
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension or width * height > limits.max_pixels) {
        Diagnostic.set(diag, .{ .reason = "sensor size out of limits", .value = width *| height, .expected = limits.max_pixels });
        return error.InvalidData;
    }
    const bits = ifd.int(T.bits_per_sample) orelse 0;
    if ((ifd.int(T.samples_per_pixel) orelse 1) != 1) return unsupported(diag, "nef with more than one sample a site", null);
    const offsets = ifd.ints(T.strip_offsets, max_strips) orelse return invalid(diag, "nef without strips", null);
    const counts = ifd.ints(T.strip_byte_counts, max_strips) orelse return invalid(diag, "nef without strips", null);
    if (offsets.len() == 0 or offsets.len() != counts.len()) return invalid(diag, "nef strips missing", offsets.len());
    var total: u64 = 0;
    for (0..counts.len()) |k| {
        if (!src.contains(offsets.get(k), counts.get(k))) return invalid(diag, "sensor data outside the file", offsets.get(k));
        total += counts.get(k);
    }
    const code = ifd.int(T.compression) orelse 0;
    if (code != codes.none and code != codes.nikon) return unsupported(diag, "nef compression not read yet", code);
    // The camera's small raw: brightness for each pixel and two colours for every two.
    const small = code == codes.nikon and bits == 12 and total == width * height * 3;
    if (small and (width % 2 != 0 or offsets.len() != 1)) return unsupported(diag, "nikon's small raw in an unknown layout", width);
    if (bits != 12 and bits != 14) return unsupported(diag, "nef bits per sample not 12 or 14", bits);
    const cfa = if (small) null else try pattern(ifd, diag);
    // Sites half as wide as tall: the picture would come out twice as wide.
    if (std.mem.eql(u8, trimmed(m.exif.model), "NIKON D1X")) return unsupported(diag, "nikon D1X's oblong photosites not developed yet", null);

    var r: Raw = .{
        .ifd = ifd,
        .width = @intCast(width),
        .height = @intCast(height),
        .bits = @intCast(bits),
        .layout = .compressed,
        .cfa = cfa,
        .src = src,
        .rows_per_strip = @intCast(@min(height, ifd.int(T.rows_per_strip) orelse height)),
        .offsets = offsets,
        .geometry = .of(@intCast(width), @intCast(height), trimmed(m.exif.model)),
    };
    if (r.rows_per_strip == 0 or std.math.divCeil(u64, height, r.rows_per_strip) catch unreachable != offsets.len()) {
        return invalid(diag, "nef strips do not add up to its height", offsets.len());
    }
    if (small) {
        r.layout = .small;
        r.stride = @intCast(width * 3);
        _ = src.slice(offsets.get(0), counts.get(0)) catch return invalid(diag, "sensor data outside the file", offsets.get(0));
        return r;
    }
    // A compressed picture may happen to be as long as a packed one: the note tells them apart.
    const compressed = code == codes.nikon and if (n) |e| switch (e.int(tag.compression) orelse 0) {
        1, 3, 4 => true,
        else => false,
    } else false;
    if (if (compressed) null else packing(r, code, total, m)) |found| {
        r.layout = found.layout;
        r.stride = @intCast(found.stride);
        // The last sixteen bytes of a row have a few columns more than the file says.
        if (found.layout == .padded12) r.width = @intCast(found.stride / 16 * 10);
        const model = trimmed(m.exif.model);
        r.interlaced = std.mem.eql(u8, model, "E8400") or std.mem.eql(u8, model, "E8800");
        for (0..counts.len()) |k| {
            const rows = @min(r.rows_per_strip, height - k * r.rows_per_strip);
            if (counts.get(k) < rows * r.stride) return invalid(diag, "sensor data too short for its size", offsets.get(k));
            // Read here: the rows are taken from many threads.
            _ = src.slice(offsets.get(k), rows * r.stride) catch return invalid(diag, "sensor data outside the file", offsets.get(k));
        }
        return r;
    }
    if (code == codes.none) return unsupported(diag, "nef packing not known", total);
    if (offsets.len() != 1) return unsupported(diag, "compressed nef in many strips", offsets.len());
    const e = (n orelse return unsupported(diag, "nef without a maker note", null));
    if (e.find(tag.linearization) == null) return unsupported(diag, "nikon high efficiency raw not read yet", e.int(tag.compression));
    r.data = src.slice(offsets.get(0), counts.get(0)) catch return invalid(diag, "sensor data outside the file", offsets.get(0));
    // Two bits a sample at least: nothing is allocated for a file that cannot hold its image.
    if (r.data.len < width * height / 4) return invalid(diag, "sensor data too short for its size", offsets.get(0));
    r.coding = try .read(e, r.bits, diag);
    return r;
}

fn pattern(ifd: Tiff.Ifd, diag: ?*Diagnostic) Error!Cfa {
    const b = ifd.bytes(Tiff.tag.cfa_pattern, 8) orelse return unsupported(diag, "nef without a colour filter pattern", null);
    var cfa: Cfa = .{ .width = 2, .height = 2, .colors = @splat(0) };
    // Some Coolpix write the pattern's size before it.
    @memcpy(cfa.colors[0..4], if (b.len == 4) b[0..4] else if (b.len == 8) b[4..8] else return unsupported(diag, "nef colour filter pattern not bayer", b.len));
    if (!cfa.isBayer()) return unsupported(diag, "nef colour filter pattern not bayer", null);
    return cfa;
}

fn trimmed(s: ?[]const u8) []const u8 {
    return std.mem.trimEnd(u8, s orelse "", " ");
}

/// The packing of samples that are not compressed, by how many bytes they take; null when they
/// are none of these.
fn packing(r: Raw, code: u64, total: u64, m: Metadata) ?struct { layout: Layout, stride: u64 } {
    const coolpix = isCoolpix(m);
    const candidates: []const Layout = if (code == codes.none)
        (if (r.bits == 14) &.{.words} else if (coolpix) &.{ .swapped12, .words } else &.{.packed12})
    else if (r.bits == 14)
        &.{.low14}
    else if (coolpix)
        &.{.high_words}
    else
        &.{ .low12, .padded12 };
    for (candidates) |l| {
        if (l.stride(r.width, r.height, total)) |n| return .{ .layout = l, .stride = n };
    }
    return null;
}

/// Decodes the samples of `r`, over `io`'s threads where they are not compressed. They come from
/// `pixels`; the caller owns the result.
pub fn decode(gpa: Allocator, pixels: Allocator, io: std.Io, r: Raw, diag: ?*Diagnostic) Error!SensorImage {
    if (r.layout == .small) return decodeSmall(pixels, io, r);
    const image: SensorImage = .{
        .width = r.width,
        .height = r.height,
        .cfa = r.cfa,
        .pixels = try pixels.alloc(u16, @as(usize, r.width) * r.height),
    };
    errdefer pixels.free(image.pixels);
    if (r.layout == .compressed) {
        const curve = try gpa.create([curve_len]u16);
        defer gpa.destroy(curve);
        r.coding.fill(curve);
        decodeCompressed(r.coding, curve, r.data, r.width, r.geometry.bottom(r.height), image.pixels) catch return invalid(diag, "compressed sensor data corrupt", null);
    } else {
        const job: Rows = .{ .raw = &r, .out = image.pixels };
        try core.parallel.forRange(io, r.height, rows_per_task, &job, Rows.run);
    }
    return image;
}

fn decodeSmall(pixels: Allocator, io: std.Io, r: Raw) Error!SensorImage {
    const image: SensorImage = .{
        .width = r.width,
        .height = r.height,
        .channels = 3,
        .cfa = null,
        .pixels = try pixels.alloc(u16, @as(usize, r.width) * r.height * 3),
    };
    errdefer pixels.free(image.pixels);
    const job: SmallRows = .{ .raw = &r, .out = .{ .width = r.width, .height = r.height, .sampling = .half, .pixels = image.pixels } };
    try core.parallel.forRange(io, r.height, rows_per_task, &job, SmallRows.run);
    const curve = Small.levels();
    try job.out.finish(io, Small{ .curve = &curve });
    return image;
}

const SmallRows = struct {
    raw: *const Raw,
    out: ycc.Picture,

    /// Two pixels in six bytes: their brightness, then the colours they share, 12 bits each.
    fn run(job: *const SmallRows, begin: usize, end: usize) void {
        const r = job.raw;
        for (begin..end) |y| {
            const in = r.src.slice(r.offsets.get(0) + y * r.stride, r.stride) catch unreachable; // checked in open
            for (0..r.width / 2) |k| {
                const v = std.mem.readInt(u48, in[k * 6 ..][0..6], .little);
                var unit: [4]u16 = undefined;
                for (&unit, 0..) |*o, i| o.* = @intCast(v >> @intCast(i * 12) & 0xFFF);
                job.out.put(&unit, k * 2, y);
            }
        }
    }
};

/// The small raw's pixels as light. Both the colours' weights and the curve were measured, the same
/// on the two bodies that write it.
pub const Small = struct {
    curve: *const [top * steps + 1]u16,

    /// Where brightness stops, and what the curve gives there.
    const top = 2048;
    pub const white = 65535;
    /// Colours are counted from here.
    const zero = 2048;
    /// The curve's entries for each level.
    const steps = 4;
    /// The light of every 64th level.
    const knots = [_]u16{
        0,     353,   722,   1124,  1573,  2086,  2676,  3356,  4137,  5029,  6040,
        7177,  8445,  9847,  11385, 13060, 14870, 16814, 18891, 21097, 23432, 25896,
        28489, 31218, 34090, 37120, 40326, 43736, 47388, 51326, 55612, 60319, 65535,
    };

    pub fn levels() [top * steps + 1]u16 {
        const last = knots.len - 1;
        const span = top * steps / last;
        var out: [top * steps + 1]u16 = undefined;
        for (&out, 0..) |*o, i| {
            const k: usize = @min(i / span, last - 1);
            const u = @as(f32, @floatFromInt(i - k * span)) / span;
            const b: f32 = knots[k];
            const c: f32 = knots[k + 1];
            // Past the ends the curve goes straight on.
            const a = if (k == 0) 2 * b - c else @as(f32, knots[k - 1]);
            const d = if (k + 2 > last) 2 * c - b else @as(f32, knots[k + 2]);
            const v = b + 0.5 * u * (c - a + u * (2 * a - 5 * b + 4 * c - d + u * (3 * (b - c) + d - a)));
            o.* = @intFromFloat(@round(std.math.clamp(v, 0, white)));
        }
        return out;
    }

    pub inline fn rgb(s: Small, y: u16, blue: u16, red: u16) [3]u16 {
        const b = @as(i32, blue) - zero;
        const r = @as(i32, red) - zero;
        return .{
            s.light(y, 50 * b + 5732 * r),
            s.light(y, -1365 * b - 2938 * r),
            s.light(y, 7260 * b - 26 * r),
        };
    }

    /// The light of `y` and a colour's part, in 4096ths of a level.
    inline fn light(s: Small, y: u16, part: i32) u16 {
        const at = (@as(i32, y) * 4096 + part + 512) >> 10;
        return s.curve[@intCast(std.math.clamp(at, 0, top * steps))];
    }
};

const rows_per_task = 64;

const Rows = struct {
    raw: *const Raw,
    out: []u16,

    fn run(job: *const Rows, begin: usize, end: usize) void {
        const r = job.raw;
        const w: usize = r.width;
        for (begin..end) |y| {
            const k = if (r.interlaced) y / 2 + y % 2 * ((r.height + 1) / 2) else y;
            const at = r.offsets.get(k / r.rows_per_strip) + k % r.rows_per_strip * r.stride;
            const in = r.src.slice(at, r.stride) catch unreachable; // checked in open
            unpack(r.layout, r.ifd.tiff.endian, in, job.out[y * w ..][0..w]);
        }
    }
};

/// One row of `layout`.
pub fn unpack(layout: Layout, endian: std.builtin.Endian, in: []const u8, out: []u16) void {
    switch (layout) {
        .words => for (out, 0..) |*o, k| {
            o.* = std.mem.readInt(u16, in[k * 2 ..][0..2], endian);
        },
        .high_words => for (out, 0..) |*o, k| {
            o.* = std.mem.readInt(u16, in[k * 2 ..][0..2], .big) >> 4;
        },
        .packed12 => for (0..out.len / 2) |k| {
            const v = std.mem.readInt(u24, in[k * 3 ..][0..3], .big);
            out[k * 2] = @intCast(v >> 12);
            out[k * 2 + 1] = @intCast(v & 0xFFF);
        },
        .padded12 => for (out, 0..) |*o, k| {
            const v = std.mem.readInt(u24, in[k / 10 * 16 + k % 10 / 2 * 3 ..][0..3], .big);
            o.* = @intCast(if (k % 2 == 0) v >> 12 else v & 0xFFF);
        },
        .swapped12 => for (0..out.len / 8) |k| {
            // Eight samples in three words.
            var v: u96 = 0;
            for (0..3) |i| v = v << 32 | std.mem.readInt(u32, in[k * 12 + i * 4 ..][0..4], .little);
            for (0..8) |i| out[k * 8 + i] = @intCast(v >> @intCast(84 - i * 12) & 0xFFF);
        },
        .low12, .low14 => {
            var bits: bit_reader.Lsb = .init(in);
            const n: u6 = if (layout == .low12) 12 else 14;
            for (out) |*o| o.* = @intCast(bits.read(n));
        },
        .compressed, .small => unreachable,
    }
}

/// Entries of a curve: every value 14 bits have.
const curve_len = 1 << 14;

/// How the compressed samples of a file are coded, from its linearization table.
pub const Coding = struct {
    /// The first two values of even rows, then of odd rows.
    first: [4]u16,
    table: u8,
    /// The row from which the next table is used (the first bodies' lossy files); 0 is none.
    split: u32 = 0,
    /// The curve's points, big-endian or little as the note, `step` levels apart; none is the
    /// identity.
    points: []const u8 = &.{},
    endian: std.builtin.Endian = .big,
    step: u32 = 1,

    /// Reads the table in the note `n` for samples of `bits`.
    pub fn read(n: Tiff.Ifd, bits: u4, diag: ?*Diagnostic) Error!Coding {
        const e = n.find(tag.linearization).?;
        const b = n.prefix(e, 1 << 16) orelse return invalid(diag, "nef linearization table outside the file", null);
        if (b.len < 12) return invalid(diag, "nef linearization table too short", b.len);
        const endian = n.tiff.endian;
        const word = struct {
            fn at(bytes: []const u8, k: usize, order: std.builtin.Endian) u16 {
                return std.mem.readInt(u16, bytes[k..][0..2], order);
            }
        }.at;
        const kind = b[0];
        var out: Coding = .{ .first = undefined, .table = if (bits == 14) 3 else 0, .endian = endian };
        for (&out.first, 0..) |*o, k| o.* = word(b, 2 + k * 2, endian);
        if (kind == lossless) {
            out.table += 2;
            return out;
        }
        if (kind != lossy) return unsupported(diag, "nef compression not read yet", kind);
        const count: u32 = word(b, 10, endian);
        var levels_n: u32 = @as(u32, 1) << bits;
        switch (b[1]) {
            // Points spread over the levels; from 0x40 on over a quarter of them, in 12 bits.
            0x20, 0x40 => {
                if (count < 2) return invalid(diag, "nef curve without points", count);
                if (b[1] == 0x40) levels_n /= 4;
                out.step = levels_n / (count - 1);
                if (out.step == 0) return invalid(diag, "nef curve with too many points", count);
                if (b.len >= split_at + 2) out.split = word(b, split_at, endian);
            },
            // One a level, the levels being fewer than the bits allow.
            0x10 => {
                if (count < 2 or count > curve_len) return invalid(diag, "nef curve without points", count);
            },
            else => return unsupported(diag, "nef compression not read yet", b[1]),
        }
        if (b.len < 12 + count * 2) return invalid(diag, "nef linearization table too short", b.len);
        out.points = b[12..][0 .. count * 2];
        return out;
    }

    const lossless = 0x46;
    const lossy = 0x44;
    /// Where the row of `split` is.
    const split_at = 562;

    fn point(c: Coding, k: usize) u32 {
        return std.mem.readInt(u16, c.points[@min(k * 2, c.points.len - 2)..][0..2], c.endian);
    }

    /// The highest value the curve gives; null when it is the identity.
    pub fn highest(c: Coding) ?u16 {
        if (c.points.len == 0) return null;
        return @intCast(c.point(c.points.len / 2 - 1));
    }

    /// The curve, from coded values to the sensor's; past its end, its last value.
    pub fn fill(c: Coding, out: *[curve_len]u16) void {
        if (c.points.len == 0) {
            for (out, 0..) |*o, k| o.* = @intCast(k);
            return;
        }
        for (out, 0..) |*o, k| {
            const i = k / c.step;
            const f: u32 = @intCast(k % c.step);
            o.* = @intCast((c.point(i) * (c.step - f) + c.point(i + 1) * f) / c.step);
        }
    }
};

/// One of Nikon's six fixed tables: how many codes of each length, then what they stand for: the
/// difference's bits in the low half, how many of the lowest of them are left out in the high.
const Codes = struct { counts: [16]u8, symbols: []const u8 };

/// Lossy, lossy after the split, lossless: of 12 bits, then of 14.
const tables = [6]Codes{
    .{ .counts = .{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 2, 0, 0, 0, 0, 0, 0 }, .symbols = &.{ 5, 4, 3, 6, 2, 7, 1, 0, 8, 9, 11, 10, 12, 0 } },
    .{ .counts = .{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 2, 0, 0, 0, 0, 0, 0 }, .symbols = &.{ 0x39, 0x5A, 0x38, 0x27, 0x16, 5, 4, 3, 2, 1, 0, 11, 12, 12 } },
    .{ .counts = .{ 0, 1, 4, 2, 3, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, .symbols = &.{ 5, 4, 6, 3, 7, 2, 8, 1, 9, 0, 10, 11, 12 } },
    .{ .counts = .{ 0, 1, 4, 3, 1, 1, 1, 1, 1, 2, 0, 0, 0, 0, 0, 0 }, .symbols = &.{ 5, 6, 4, 7, 8, 3, 9, 2, 1, 0, 10, 11, 12, 13, 14 } },
    .{ .counts = .{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 1, 2, 0, 0, 0, 0, 0 }, .symbols = &.{ 8, 0x5C, 0x4B, 0x3A, 0x29, 7, 6, 5, 4, 3, 2, 1, 0, 13, 14 } },
    .{ .counts = .{ 0, 1, 4, 2, 2, 3, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0 }, .symbols = &.{ 7, 6, 8, 5, 9, 4, 10, 3, 11, 12, 2, 0, 1, 13, 14 } },
};

/// Bits looked up at once: the longest code is of 12.
const look_bits = 14;

const Look = packed struct(u32) {
    /// Bits taken by the code and what follows it, when all within `look_bits`; 0 otherwise.
    whole: u8,
    /// The difference, when `whole` is not 0; what the code stands for otherwise.
    value: i16,
    /// Bits of the code alone.
    code: u8,
};

/// The lookup of table `t`: every `look_bits` bits that may come next.
fn lookup(t: Codes) [1 << look_bits]Look {
    var out: [1 << look_bits]Look = undefined;
    var at: usize = 0;
    var k: usize = 0;
    for (t.counts, 1..) |count, length| {
        for (0..count) |_| {
            const symbol = t.symbols[k];
            k += 1;
            const len = symbol & 15;
            const extra = len - (symbol >> 4);
            const n = @as(usize, 1) << @intCast(look_bits - length);
            for (out[at..][0..n], 0..) |*o, i| {
                if (length + extra <= look_bits) {
                    const rest = i >> @intCast(look_bits - length - extra);
                    o.* = .{ .whole = @intCast(length + extra), .value = @intCast(difference(symbol, @intCast(rest))), .code = @intCast(length) };
                } else o.* = .{ .whole = 0, .value = symbol, .code = @intCast(length) };
            }
            at += n;
        }
    }
    std.debug.assert(at == out.len and k == t.symbols.len); // complete, all six
    return out;
}

/// The difference of `symbol` whose written bits are `rest`: the ones left out are half their
/// range, the sign is as in lossless JPEG.
pub inline fn difference(symbol: u8, rest: u32) i32 {
    const len: u5 = @intCast(symbol & 15);
    const left_out: u5 = @intCast(symbol >> 4);
    if (len == 0) return 0;
    const v: i32 = @intCast(((rest << 1) + 1) << left_out >> 1);
    if (v >> (len - 1) & 1 != 0) return v;
    return v - (@as(i32, 1) << len) + @intFromBool(left_out == 0);
}

/// Decodes Nikon's compression into `out`, rows of `width`. The rows from `needed` on may be missing.
fn decodeCompressed(c: Coding, curve: *const [curve_len]u16, data: []const u8, width: usize, needed: usize, out: []u16) error{Corrupt}!void {
    var table = lookup(tables[c.table]);
    var bits: bit_reader.Msb = .init(data);
    var first: [2][2]i32 = .{ .{ c.first[0], c.first[1] }, .{ c.first[2], c.first[3] } };
    for (0..out.len / width) |y| {
        const row = out[y * width ..][0..width];
        if (c.split != 0 and y == c.split) table = lookup(tables[c.table + 1]);
        const up = &first[y % 2];
        var left: [2]i32 = up.*;
        for (row, 0..) |*o, x| {
            left[x % 2] += next(&table, &bits);
            if (x < 2) up[x] = left[x];
            // Differences of 15 bits cannot take it out of range before the check below.
            if (left[x % 2] != std.math.clamp(left[x % 2], std.math.minInt(i16), std.math.maxInt(i16))) return error.Corrupt;
            o.* = curve[@intCast(std.math.clamp(left[x % 2], 0, curve_len - 1))];
        }
        if (bits.overrun()) {
            if (y < needed) return error.Corrupt;
            @memset(out[y * width ..], 0);
            return;
        }
    }
}

inline fn next(table: *const [1 << look_bits]Look, bits: *bit_reader.Msb) i32 {
    const l = table[bits.peek(look_bits)];
    if (l.whole != 0) {
        bits.skip(@intCast(l.whole));
        return l.value;
    }
    bits.skip(@intCast(l.code));
    const symbol: u8 = @intCast(l.value);
    return difference(symbol, bits.read(@intCast((symbol & 15) - (symbol >> 4))));
}

/// The picture and the photosites it may borrow from.
pub const Areas = struct { active: Rect, crop: Rect };

pub fn areas(n: ?Tiff.Ifd, r: Raw) Areas {
    const sensor: Rect = .sized(r.width, r.height);
    const none: Areas = if (r.geometry.active) |a| .{ .active = a, .crop = r.geometry.crop } else .{ .active = sensor, .crop = sensor };
    const v = four(n orelse return none, tag.crop) orelse return none;
    const crop: Rect = .{ .x = v[0], .y = v[1], .width = v[2], .height = v[3] };
    if (crop.isEmpty() or !sensor.contains(crop)) return none;
    return .{ .active = sensor, .crop = crop };
}

/// What developing the samples needs; null where the file does not say.
pub const Levels = struct {
    /// Red, green on red rows, green on blue rows, blue.
    black: ?[4]u32 = null,
    white: u32,
    /// The multipliers of red, green and blue.
    wb: ?[3]f64 = null,
};

pub fn levels(n: ?Tiff.Ifd, r: Raw) Levels {
    var out: Levels = .{ .white = (@as(u32, 1) << r.bits) - 1 };
    if (r.layout == .compressed) if (r.coding.highest()) |h| {
        out.white = @min(out.white, h);
    };
    if (r.layout == .small) return .{ .black = @splat(0), .white = Small.white, .wb = if (n) |e| whiteBalance(e) else null };
    const ifd = n orelse return out;
    if (four(ifd, tag.black)) |b| {
        // Counted in 14 bits, whatever the samples'.
        var v = b;
        for (&v) |*x| x.* >>= 14 - r.bits;
        out.black = v;
    }
    out.wb = whiteBalance(ifd);
    return out;
}

fn whiteBalance(ifd: Tiff.Ifd) ?[3]f64 {
    // Red and blue, for a green of the third (1 on every body).
    if (ifd.reals(tag.white_balance, 4)) |v| if (v.len() >= 3) {
        if (multipliers(.{ v.get(0), v.get(2), v.get(1) })) |wb| return wb;
    };
    // The bodies before it: in a table of colours, not yet ciphered.
    if (ifd.find(tag.color_balance)) |e| if (ifd.prefix(e, 256)) |b| if (b.len >= 80) {
        const Place = struct { version: *const [4]u8, at: usize, order: [3]usize };
        for ([_]Place{
            .{ .version = "0100", .at = 72, .order = .{ 0, 2, 1 } },
            .{ .version = "0102", .at = 10, .order = .{ 0, 1, 3 } },
            .{ .version = "0103", .at = 20, .order = .{ 0, 1, 2 } },
        }) |p| if (std.mem.eql(u8, b[0..4], p.version)) {
            var v: [3]f64 = undefined;
            for (&v, p.order) |*o, k| o.* = @floatFromInt(std.mem.readInt(u16, b[p.at + k * 2 ..][0..2], ifd.tiff.endian));
            return multipliers(v);
        };
        if (std.mem.eql(u8, b[0..4], "0205")) if (ifd.int(tag.shutter_count)) |count| {
            // The D50's is ciphered.
            var plain: [8]u8 = b[18..26].*;
            decipher(@truncate(count), 14, &plain);
            var v: [4]f64 = undefined;
            for (&v, 0..) |*o, k| o.* = @floatFromInt(std.mem.readInt(u16, plain[k * 2 ..][0..2], ifd.tiff.endian));
            return multipliers(.{ v[0], v[1], v[3] });
        };
    };
    // The first Coolpix: in 256ths of green, big-endian whatever the file.
    if (ifd.find(tag.color_balance_a)) |e| if (ifd.prefix(e, 2560)) |b| if (b.len == 2560) {
        const red = std.mem.readInt(u16, b[1248..1250], .big);
        const blue = std.mem.readInt(u16, b[1250..1252], .big);
        return multipliers(.{ @floatFromInt(red), 256, @floatFromInt(blue) });
    };
    return null;
}

/// Undoes the D50's cipher on `bytes`, `skip` bytes into the ciphered part: a stream grown from a
/// constant of the model's and one that the number of shots picks, each byte XORed with it.
fn decipher(count: u32, skip: usize, bytes: []u8) void {
    const c: [4]u8 = @bitCast(count);
    const step: u8 = 0xEF;
    var key = keys[c[0] ^ c[1] ^ c[2] ^ c[3]];
    var k: u8 = 0x60;
    for (0..skip + bytes.len) |i| {
        key +%= step *% k;
        k +%= 1;
        if (i >= skip) bytes[i - skip] ^= key;
    }
}

const keys = [256]u8{
    0xA7, 0xBC, 0xC9, 0xAD, 0x91, 0xDF, 0x85, 0xE5, 0xD4, 0x78, 0xD5, 0x17, 0x46, 0x7C, 0x29, 0x4C,
    0x4D, 0x03, 0xE9, 0x25, 0x68, 0x11, 0x86, 0xB3, 0xBD, 0xF7, 0x6F, 0x61, 0x22, 0xA2, 0x26, 0x34,
    0x2A, 0xBE, 0x1E, 0x46, 0x14, 0x68, 0x9D, 0x44, 0x18, 0xC2, 0x40, 0xF4, 0x7E, 0x5F, 0x1B, 0xAD,
    0x0B, 0x94, 0xB6, 0x67, 0xB4, 0x0B, 0xE1, 0xEA, 0x95, 0x9C, 0x66, 0xDC, 0xE7, 0x5D, 0x6C, 0x05,
    0xDA, 0xD5, 0xDF, 0x7A, 0xEF, 0xF6, 0xDB, 0x1F, 0x82, 0x4C, 0xC0, 0x68, 0x47, 0xA1, 0xBD, 0xEE,
    0x39, 0x50, 0x56, 0x4A, 0xDD, 0xDF, 0xA5, 0xF8, 0xC6, 0xDA, 0xCA, 0x90, 0xCA, 0x01, 0x42, 0x9D,
    0x8B, 0x0C, 0x73, 0x43, 0x75, 0x05, 0x94, 0xDE, 0x24, 0xB3, 0x80, 0x34, 0xE5, 0x2C, 0xDC, 0x9B,
    0x3F, 0xCA, 0x33, 0x45, 0xD0, 0xDB, 0x5F, 0xF5, 0x52, 0xC3, 0x21, 0xDA, 0xE2, 0x22, 0x72, 0x6B,
    0x3E, 0xD0, 0x5B, 0xA8, 0x87, 0x8C, 0x06, 0x5D, 0x0F, 0xDD, 0x09, 0x19, 0x93, 0xD0, 0xB9, 0xFC,
    0x8B, 0x0F, 0x84, 0x60, 0x33, 0x1C, 0x9B, 0x45, 0xF1, 0xF0, 0xA3, 0x94, 0x3A, 0x12, 0x77, 0x33,
    0x4D, 0x44, 0x78, 0x28, 0x3C, 0x9E, 0xFD, 0x65, 0x57, 0x16, 0x94, 0x6B, 0xFB, 0x59, 0xD0, 0xC8,
    0x22, 0x36, 0xDB, 0xD2, 0x63, 0x98, 0x43, 0xA1, 0x04, 0x87, 0x86, 0xF7, 0xA6, 0x26, 0xBB, 0xD6,
    0x59, 0x4D, 0xBF, 0x6A, 0x2E, 0xAA, 0x2B, 0xEF, 0xE6, 0x78, 0xB6, 0x4E, 0xE0, 0x2F, 0xDC, 0x7C,
    0xBE, 0x57, 0x19, 0x32, 0x7E, 0x2A, 0xD0, 0xB8, 0xBA, 0x29, 0x00, 0x3C, 0x52, 0x7D, 0xA8, 0x49,
    0x3B, 0x2D, 0xEB, 0x25, 0x49, 0xFA, 0xA3, 0xAA, 0x39, 0xA7, 0xC5, 0xA7, 0x50, 0x11, 0x36, 0xFB,
    0xC6, 0x67, 0x4A, 0xF5, 0xA5, 0x12, 0x65, 0x7E, 0xB0, 0xDF, 0xAF, 0x4E, 0xB3, 0x61, 0x7F, 0x2F,
};

fn multipliers(v: [3]f64) ?[3]f64 {
    for (v) |x| if (!(x > 0 and x < 1 << 20)) return null;
    return v;
}

fn four(ifd: Tiff.Ifd, t: u16) ?[4]u32 {
    const v = ifd.ints(t, 4) orelse return null;
    if (v.len() != 4) return null;
    var out: [4]u32 = undefined;
    for (&out, 0..) |*o, k| o.* = std.math.cast(u32, v.get(k)) orelse return null;
    return out;
}

/// The ISO of the first bodies, which leave it out of the Exif: the second of two.
pub fn sensitivity(n: Tiff.Ifd) ?u32 {
    const v = n.ints(tag.iso, 2) orelse return null;
    if (v.len() != 2 or v.get(1) == 0) return null;
    return std.math.cast(u32, v.get(1));
}

/// How many stops under the sensor's own sensitivities the photo was taken (Lo 0.3 to Lo 1): the
/// camera made that by exposing more.
pub fn pulledStops(n: Tiff.Ifd) f64 {
    const b = n.bytes(tag.iso_info, 64) orelse return 0;
    if (b.len < 6) return 0;
    return switch (std.mem.readInt(u16, b[4..6], .big)) {
        0x201 => 1.0 / 3.0,
        0x202 => 0.5,
        0x203 => 2.0 / 3.0,
        0x204 => 1,
        else => 0,
    };
}

/// What a note says of the lens: shortest and longest focal length, the widest aperture at each.
/// Null without one that says (all zeros).
pub fn lensRange(n: Tiff.Ifd) ?[4]f64 {
    const v = n.reals(tag.lens, 4) orelse return null;
    if (v.len() != 4) return null;
    var out: [4]f64 = undefined;
    for (&out, 0..) |*o, k| {
        const x = v.get(k);
        if (!(x > 0 and x < 10000)) return null;
        o.* = @round(x * 10) / 10;
    }
    return out;
}

/// The distortion a mirrorless body recorded for its lens, when the camera corrected its own JPEG:
/// a point at radius r of the corrected picture is at r·(1 + k3·r² + k2·r³ + k1·r⁴) in the
/// recorded one, r = 1 at the corner of `crop` (found from the corrections Adobe's converter writes
/// for these files, within a pixel).
pub fn lens(r: Raw, main: ?Tiff.Ifd, crop: Rect) SensorImage.Lens {
    const e = r.ifd.find(raw_note) orelse return .{};
    if (e.isInline() or crop.isEmpty()) return .{};
    const n = noteAt(r.src, e.offset) orelse return .{};
    const b = n.bytes(distortion, 1 << 10) orelse return curved(n, main orelse return .{}, crop);
    if (b.len < 0x2C) return .{};
    // 0 no lens, 1 on, 2 off, 3 on whatever the setting.
    if (b[4] != 1 and b[4] != 3) return .{};
    var k: [3]f64 = undefined;
    for (&k, 0..) |*o, i| {
        const f = b[0x14 + i * 8 ..];
        const under = std.mem.readInt(i32, f[4..8], n.tiff.endian);
        if (under == 0) return .{};
        o.* = @as(f64, @floatFromInt(std.mem.readInt(i32, f[0..4], n.tiff.endian))) / @as(f64, @floatFromInt(under));
        if (@abs(o.*) > 1) return .{};
    }
    if (std.mem.allEqual(f64, &k, 0)) return .{};
    var factors: [129]f64 = undefined;
    for (&factors, 0..) |*o, i| {
        const x = @as(f64, @floatFromInt(i)) / (factors.len - 1);
        o.* = 1 + x * x * (k[2] + x * (k[1] + x * k[0]));
    }
    const w: f64 = @floatFromInt(crop.width);
    const h: f64 = @floatFromInt(crop.height);
    const out: SensorImage.Lens = .{ .distortion = radial.fit(.{ .values = &factors }, @min(w, h) / std.math.hypot(w, h)) };
    return if (out.valid()) out else .{};
}

/// Points of `curved`, from the centre to the corner.
const curve_points = 17;

/// The distortion of a Coolpix: in per cent, how much nearer or farther than its place in the
/// corrected picture a point is recorded, by the radius it is recorded at, in sixteenths of the way to
/// the corner. Past the corner of a barrel the curve is left empty.
fn curved(n: Tiff.Ifd, main: Tiff.Ifd, crop: Rect) SensorImage.Lens {
    const switched = main.bytes(tag.distortion_control, 64) orelse return .{};
    if (switched.len < 5 or switched[4] != 1) return .{};
    const b = n.bytes(distortion_curve, 1 << 10) orelse return .{};
    if (b.len < 8 + curve_points * 8 or !std.mem.startsWith(u8, b, "0100") or b[6] != curve_points) return .{};
    var values: [curve_points]f64 = @splat(1);
    for (&values, 0..) |*o, k| {
        const f = b[8 + k * 8 ..];
        const under = std.mem.readInt(i32, f[4..8], n.tiff.endian);
        if (under == 0) break;
        o.* = 1 + @as(f64, @floatFromInt(std.mem.readInt(i32, f[0..4], n.tiff.endian))) / @as(f64, @floatFromInt(under)) / 100;
        if (!(o.* > 0.5 and o.* < 1.5)) return .{};
    }
    var count: usize = curve_points;
    while (count > 0 and values[count - 1] == 1) count -= 1;
    if (count < 8) return .{};
    var factors: [129]f64 = undefined;
    for (&factors, 0..) |*o, i| {
        const r = @as(f64, @floatFromInt(i)) / (factors.len - 1);
        o.* = 1;
        for (0..24) |_| {
            const x = r * o.* * (curve_points - 1);
            // Past the last point the slope goes on.
            const k: usize = @min(@as(usize, @intFromFloat(@min(x, curve_points))), count - 2);
            o.* = values[k] + (values[k + 1] - values[k]) * (@min(x, curve_points) - @as(f64, @floatFromInt(k)));
        }
    }
    const out: SensorImage.Lens = .{ .distortion = radial.fitUncropped(.{ .values = &factors }, radial.shortOf(crop)) };
    return if (out.valid()) out else .{};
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
    _ = @import("tests/nikon_test.zig");
}
