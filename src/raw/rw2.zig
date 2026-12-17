//! Panasonic RW2 sensor data. IFD0 holds Panasonic's own tags (sensor size and borders,
//! pattern, levels, white balance) and the offset of the samples, stored in blocks of 0x4000
//! bytes whose two parts are swapped: the bytes from 0x1FF8 come first. Two layouts read here:
//! - format 4 (GH1 to GH5, G80…): groups of 14 samples in 128 bits, each a difference coded
//!   on 8 bits with a shared scale, read from the top of a 16-byte chunk;
//! - format 5 (G9, GH5S…): plain 12-bit (10 a chunk) or 14-bit (9 a chunk) samples, from the
//!   low bits of each little-endian 16-byte chunk.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Rect = core.Rect;
const Tiff = @import("Tiff.zig");
const Metadata = @import("Metadata.zig");
const SensorImage = @import("SensorImage.zig");
const Cfa = SensorImage.Cfa;

/// Why the sensor data could not be decoded.
pub const Error = error{
    /// A raw format Bayerz does not decode (yet).
    Unsupported,
    /// Missing or inconsistent fields, data outside the file.
    InvalidData,
} || Allocator.Error;

/// Panasonic's tags in an RW2's IFD0.
pub const tag = struct {
    pub const sensor_width: u16 = 0x02;
    pub const sensor_height: u16 = 0x03;
    pub const sensor_top_border: u16 = 0x04;
    pub const sensor_left_border: u16 = 0x05;
    pub const sensor_bottom_border: u16 = 0x06;
    pub const sensor_right_border: u16 = 0x07;
    pub const cfa_pattern: u16 = 0x09;
    pub const bits_per_sample: u16 = 0x0A;
    pub const red_balance: u16 = 0x11;
    pub const blue_balance: u16 = 0x12;
    pub const black_level_red: u16 = 0x1C;
    pub const black_level_green: u16 = 0x1D;
    pub const black_level_blue: u16 = 0x1E;
    pub const wb_red_level: u16 = 0x24;
    pub const wb_green_level: u16 = 0x25;
    pub const wb_blue_level: u16 = 0x26;
    pub const raw_format: u16 = 0x2D;
    pub const crop_top: u16 = 0x2F;
    pub const crop_left: u16 = 0x30;
    pub const crop_bottom: u16 = 0x31;
    pub const crop_right: u16 = 0x32;
    pub const raw_data_offset: u16 = 0x118;
};

/// Bytes in one block of sensor data.
pub const block = 0x4000;
/// Where a block's second part starts: that part is stored first.
const split = 0x1FF8;
/// Bytes in one chunk of samples.
const chunk = 16;
/// Samples in one chunk of format 4.
const v4_group = 14;

/// The layouts read here.
pub const Layout = enum {
    /// Format 4: 14 coded samples a chunk, 12 bits.
    coded12,
    /// Format 5: 10 plain 12-bit samples a chunk.
    plain12,
    /// Format 5: 9 plain 14-bit samples a chunk.
    plain14,
    /// Format 6, 12 bits: 14 samples a chunk, two first values and scaled steps; no blocks.
    stepped12,

    /// Samples in one chunk.
    pub fn perChunk(l: Layout) u32 {
        return switch (l) {
            .coded12, .stepped12 => v4_group,
            .plain12 => 10,
            .plain14 => 9,
        };
    }

    /// The highest value a sample of this layout can carry.
    pub fn bits(l: Layout) u5 {
        return if (l == .plain14) 14 else 12;
    }
};

/// What IFD0 says about the samples and how to develop them; null where it says nothing.
pub const Summary = struct {
    raw_format: ?u64 = null,
    bits: ?u64 = null,
    width: ?u64 = null,
    height: ?u64 = null,
    /// The sensor borders: the photosites that saw light.
    borders: ?Rect = null,
    /// The picture the camera meant (its aspect ratio): within the borders.
    crop: ?Rect = null,
    cfa: ?Cfa = null,
    /// Red, green, blue, as written.
    black: ?[3]u64 = null,
    /// The as-shot multipliers of red, green and blue.
    wb: ?[3]f64 = null,
    data_offset: ?u64 = null,

    /// The layout of format `raw_format` at `bits` per sample, if read here.
    pub fn layout(s: Summary) ?Layout {
        return switch (s.raw_format orelse return null) {
            4 => if ((s.bits orelse 12) == 12) .coded12 else null,
            5 => switch (s.bits orelse return null) {
                12 => .plain12,
                14 => .plain14,
                else => null,
            },
            6 => if (s.bits == 12) .stepped12 else null,
            else => null,
        };
    }
};

/// The summary of an RW2's IFD0.
pub fn summary(ifd0: Tiff.Ifd) Summary {
    var s: Summary = .{
        .raw_format = ifd0.int(tag.raw_format),
        .bits = ifd0.int(tag.bits_per_sample),
        .width = ifd0.int(tag.sensor_width),
        .height = ifd0.int(tag.sensor_height),
        .data_offset = ifd0.int(tag.raw_data_offset),
    };
    s.borders = rect(ifd0, .{ tag.sensor_left_border, tag.sensor_top_border, tag.sensor_right_border, tag.sensor_bottom_border });
    s.crop = rect(ifd0, .{ tag.crop_left, tag.crop_top, tag.crop_right, tag.crop_bottom });
    if (ifd0.int(tag.cfa_pattern)) |p| s.cfa = switch (p) {
        1 => Cfa.bayer("RGGB"),
        2 => Cfa.bayer("GRBG"),
        3 => Cfa.bayer("GBRG"),
        4 => Cfa.bayer("BGGR"),
        else => null,
    };
    if (ifd0.int(tag.black_level_red)) |r| if (ifd0.int(tag.black_level_green)) |g| if (ifd0.int(tag.black_level_blue)) |b| {
        s.black = .{ r, g, b };
    };
    if (ifd0.int(tag.wb_red_level)) |r| if (ifd0.int(tag.wb_green_level)) |g| if (ifd0.int(tag.wb_blue_level)) |b| {
        if (r != 0 and g != 0 and b != 0) s.wb = .{ @floatFromInt(r), @floatFromInt(g), @floatFromInt(b) };
    };
    // Older bodies: red and blue against green, in 256ths.
    if (s.wb == null) if (ifd0.int(tag.red_balance)) |r| if (ifd0.int(tag.blue_balance)) |b| {
        if (r != 0 and b != 0) s.wb = .{ @floatFromInt(r), 256, @floatFromInt(b) };
    };
    return s;
}

/// The rectangle from left, top, right, bottom (exclusive) tags; null unless all four are
/// there and in order.
fn rect(ifd: Tiff.Ifd, tags: [4]u16) ?Rect {
    var v: [4]u32 = undefined;
    for (&v, tags) |*o, t| o.* = std.math.cast(u32, ifd.int(t) orelse return null) orelse return null;
    if (v[2] <= v[0] or v[3] <= v[1]) return null;
    return .{ .x = v[0], .y = v[1], .width = v[2] - v[0], .height = v[3] - v[1] };
}

/// Bytes of sensor data `layout` needs for `width × height` samples: whole blocks but for
/// format 6. `width` must be a multiple of the samples per chunk but for format 4.
pub fn dataSize(layout: Layout, width: u64, height: u64) u64 {
    if (layout == .stepped12) return width / layout.perChunk() * chunk * height;
    const chunks = std.math.divCeil(u64, width * height, layout.perChunk()) catch unreachable;
    return std.mem.alignForward(u64, chunks * chunk, block);
}

/// Decodes the sensor data of the RW2 whose metadata is `m`. The caller owns the result.
pub fn decode(gpa: Allocator, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const s = summary(m.ifd0);
    const width = s.width orelse return invalid(diag, "no sensor width", null);
    const height = s.height orelse return invalid(diag, "no sensor height", null);
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension or width * height > limits.max_pixels) {
        Diagnostic.set(diag, .{ .reason = "sensor size out of limits", .value = width *| height, .expected = limits.max_pixels });
        return error.InvalidData;
    }
    const layout = s.layout() orelse {
        Diagnostic.set(diag, .{ .reason = "rw2 raw format not read yet (4 and 5 are)", .value = s.raw_format });
        return error.Unsupported;
    };
    if (layout != .coded12 and width % layout.perChunk() != 0) {
        Diagnostic.set(diag, .{ .reason = "rw2 width not whole chunks", .value = width, .expected = layout.perChunk() });
        return error.Unsupported;
    }
    const offset = s.data_offset orelse return invalid(diag, "no raw data offset", null);
    const size = dataSize(layout, width, height);
    const data = m.tiff.src.slice(offset, size) catch return invalid(diag, "sensor data outside the file", offset);

    const image: SensorImage = .{ .width = @intCast(width), .height = @intCast(height), .pixels = try gpa.alloc(u16, @intCast(width * height)) };
    switch (layout) {
        .coded12 => decodeCoded(data, image.width, image.pixels),
        .plain12, .plain14 => unpackPlain(layout, data, image.pixels),
        .stepped12 => decodeStepped(data, image.pixels),
    }
    return image;
}

/// The bytes of block `index` in reading order (its second part first), into `out`.
fn unswap(data: []const u8, index: usize, out: *[block]u8) void {
    const b = data[index * block ..][0..block];
    @memcpy(out[0 .. block - split], b[split..]);
    @memcpy(out[block - split ..], b[0..split]);
}

/// Format 5: `out.len` samples of `layout` from `data`, whole blocks of at least
/// `dataSize(layout, out.len, 1)` bytes.
pub fn unpackPlain(layout: Layout, data: []const u8, out: []u16) void {
    const per = layout.perChunk();
    const n_bits = layout.bits();
    const mask: u128 = (@as(u128, 1) << n_bits) - 1;
    std.debug.assert(layout != .coded12 and out.len % per == 0 and data.len >= dataSize(layout, out.len, 1));
    var buf: [block]u8 = undefined;
    const per_block = block / chunk;
    var at: usize = 0;
    var b: usize = 0;
    while (at < out.len) : (b += 1) {
        unswap(data, b, &buf);
        for (0..per_block) |c| {
            if (at == out.len) break;
            var v = std.mem.readInt(u128, buf[c * chunk ..][0..chunk], .little);
            for (out[at..][0..per]) |*o| {
                o.* = @intCast(v & mask);
                v >>= n_bits;
            }
            at += per;
        }
    }
}

/// The bit stream of format 4, as Panasonic's reference reads it: a position counting down
/// through the block's 0x20000 bits, chunks taken in order and each read from its top. A
/// read that crosses a chunk's lower end takes the next chunk's top bits along: odd, but
/// what every decoder of these files does.
const Bits = struct {
    data: []const u8,
    next: usize = 0,
    /// One block in reading order, and a zero byte for reads at its very end.
    buf: [block + 1]u8 = undefined,
    position: u32 = 0,

    fn get(b: *Bits, n: u5) u32 {
        if (b.position == 0) {
            // Past the data (a corrupt stream reads more than its share): zeros.
            if (b.next + block <= b.data.len) unswap(b.data, b.next / block, b.buf[0..block]) else @memset(&b.buf, 0);
            b.buf[block] = 0;
            b.next += block;
        }
        b.position = (b.position -% n) & 0x1FFFF;
        const byte = (b.position >> 3) ^ 0x3FF0;
        const v = @as(u32, b.buf[byte]) | @as(u32, b.buf[byte + 1]) << 8;
        return (v >> @intCast(b.position & 7)) & ((@as(u32, 1) << n) - 1);
    }
};

/// Format 4: `out.len` samples, rows of `width`, from whole blocks. Each group of 14 samples
/// starts afresh: per parity, a first value of 12 bits, then 8-bit steps at a scale of 1 to 16
/// that changes every third sample.
pub fn decodeCoded(data: []const u8, width: u32, out: []u16) void {
    std.debug.assert(out.len % width == 0);
    var bits: Bits = .{ .data = data };
    var row: usize = 0;
    while (row < out.len) : (row += width) {
        var pred: [2]i32 = .{ 0, 0 };
        var nonz: [2]u32 = .{ 0, 0 };
        var sh: u5 = 0;
        for (out[row..][0..width], 0..) |*o, col| {
            const i = col % v4_group;
            if (i == 0) {
                pred = .{ 0, 0 };
                nonz = .{ 0, 0 };
            }
            if (i % 3 == 2) sh = @as(u5, 4) >> @intCast(3 - bits.get(2));
            const p = i & 1;
            if (nonz[p] != 0) {
                const j = bits.get(8);
                if (j != 0) {
                    pred[p] -= @as(i32, 0x80) << sh;
                    if (pred[p] < 0 or sh == 4) pred[p] &= (@as(i32, 1) << sh) - 1;
                    pred[p] += @as(i32, @intCast(j)) << sh;
                }
            } else {
                nonz[p] = bits.get(8);
                if (nonz[p] != 0 or i > 11) pred[p] = @intCast(nonz[p] << 4 | bits.get(4));
            }
            // At most 4095 plus seven steps of 127 × 4 in a group: within 16 bits.
            o.* = @intCast(pred[p]);
        }
    }
}

/// Fields of a 16-byte chunk read from its top, the chunk a little-endian number.
const Fields = struct {
    v: u128,
    left: u8 = 128,

    fn next(f: *Fields, n: u7) u32 {
        f.left -= n;
        return @intCast((f.v >> @intCast(f.left)) & ((@as(u128, 1) << n) - 1));
    }
};

/// Format 6 at 12 bits: `out.len` samples, 14 a chunk. Per chunk two first values of 12 bits
/// (one per parity), then four groups of a 2-bit scale and three 8-bit values; a value is
/// scaled and, for small scales, added to the last nonzero one of its parity less a base.
/// Results lose an offset of 15, clamped at 0.
pub fn decodeStepped(data: []const u8, out: []u16) void {
    std.debug.assert(out.len % v4_group == 0 and data.len >= out.len / v4_group * chunk);
    for (0..out.len / v4_group) |c| {
        var f: Fields = .{ .v = std.mem.readInt(u128, data[c * chunk ..][0..chunk], .little) };
        var first: [2]u32 = .{ 0, 0 };
        var nonzero: [2]u32 = .{ 0, 0 };
        var scale: u5 = 0;
        var base: u32 = 0;
        for (out[c * v4_group ..][0..v4_group], 0..) |*o, i| {
            if (i % 3 == 2) {
                const b: u5 = @intCast(f.next(2));
                scale = if (b == 3) 4 else b;
                base = @as(u32, stepped_base) << scale;
            }
            const p = i & 1;
            var v = f.next(if (i < 2) 12 else 8);
            if (first[p] != 0) {
                v <<= scale;
                if (base < stepped_compare and nonzero[p] > base) v += nonzero[p] - base;
                nonzero[p] = v;
            } else {
                first[p] = v;
                if (v != 0) nonzero[p] = v else v = nonzero[p];
            }
            o.* = @intCast(@min(v -| 15, stepped_max));
        }
    }
}
const stepped_base = 0x80;
const stepped_compare = 0x800;
const stepped_max = 0xFFF;

fn invalid(diag: ?*Diagnostic, reason: []const u8, offset: ?u64) error{InvalidData} {
    Diagnostic.set(diag, .{ .reason = reason, .offset = offset });
    return error.InvalidData;
}

test {
    _ = @import("tests/rw2_test.zig");
}
