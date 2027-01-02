//! Panasonic RW2 sensor data. IFD0 holds Panasonic's own tags (sensor size and borders,
//! pattern, levels, white balance) and the offset of the samples, stored in blocks of 0x4000
//! bytes whose two parts are swapped: the bytes from 0x1FF8 come first. Two layouts read here:
//! - format 4 (GH1 to GH5, G80…): groups of 14 samples in 128 bits, each a difference coded
//!   on 8 bits with a shared scale, read from the top of a 16-byte chunk;
//! - format 5 (G9, GH5S…): plain 12-bit (10 a chunk) or 14-bit (9 a chunk) samples, from the
//!   low bits of each little-endian 16-byte chunk;
//! - format 6 (GH5 II at 12 bits, S1/S1R/S1H at 14): 14 or 11 samples a chunk, no blocks;
//! - format 7 (S5): format 5's chunks, no blocks;
//! - before the formats had a number (LX1, FZ8, Leica D-LUX 3…): 12 bits at the top of 16-bit
//!   words, or format 7's chunks, told by how long the data is;
//! - format 8 (GH6, GH7, G9 II): vertical stripes, each its own bit stream of Huffman-coded
//!   differences, a 2×2 quad at a time.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Rect = core.Rect;
const Tiff = @import("Tiff.zig");
const Metadata = @import("Metadata.zig");
const SensorImage = @import("SensorImage.zig");
const ByteSource = @import("ByteSource.zig");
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
    /// The lens's distortion: 16 signed 16-bit words.
    pub const distortion: u16 = 0x119;
    // Format 8: the tone curve's shifts and starts, the range, the first predictions, the
    // code table, then the stripes (count, offsets, left columns, sizes in bits, widths,
    // heights).
    pub const curve_shifts: u16 = 0x39;
    pub const curve_starts: u16 = 0x3A;
    pub const range: u16 = 0x3B;
    pub const initial: u16 = 0x3C;
    pub const codes: u16 = 0x40;
    pub const code_shifts: u16 = 0x41;
    pub const stripe_count: u16 = 0x42;
    pub const stripe_offsets: u16 = 0x44;
    pub const stripe_lefts: u16 = 0x45;
    pub const stripe_bits: u16 = 0x46;
    pub const stripe_widths: u16 = 0x47;
    pub const stripe_heights: u16 = 0x48;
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
    /// Format 6, 14 bits: 11 samples a chunk, laid out as `stepped12` with wider fields.
    stepped14,
    /// Format 7: format 5's chunks of 10 12-bit or 9 14-bit samples, no blocks.
    rows12,
    rows14,
    /// The first bodies: 12 bits at the top of little-endian 16-bit words.
    high12,
    /// Format 8: Huffman-coded stripes of samples of up to 16 bits (`Summary.depth`).
    huffman16,

    /// Samples in one chunk.
    pub fn perChunk(l: Layout) u32 {
        return switch (l) {
            .coded12, .stepped12 => v4_group,
            .stepped14 => 11,
            .huffman16 => 2, // a quad's width
            .high12 => 8,
            .plain12, .rows12 => 10,
            .plain14, .rows14 => 9,
        };
    }

    /// The highest value a sample of this layout can carry.
    pub fn bits(l: Layout) u5 {
        return switch (l) {
            .plain14, .stepped14, .rows14 => 14,
            .huffman16 => 16,
            else => 12,
        };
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
    /// Of the first bodies' one strip.
    data_size: ?u64 = null,

    /// The layout of format `raw_format` at `bits` per sample, if read here.
    pub fn layout(s: Summary) ?Layout {
        if (s.data_size) |n| {
            const width = s.width orelse return null;
            const height = s.height orelse return null;
            if (n == width *| height *| 2) return .high12;
            return if (width % 10 == 0 and n == width / 10 * chunk *| height) .rows12 else null;
        }
        return switch (s.raw_format orelse return null) {
            4 => if ((s.bits orelse 12) == 12) .coded12 else null,
            5 => switch (s.bits orelse return null) {
                12 => .plain12,
                14 => .plain14,
                else => null,
            },
            6 => switch (s.bits orelse return null) {
                12 => .stepped12,
                14 => .stepped14,
                else => null,
            },
            7 => switch (s.bits orelse return null) {
                12 => .rows12,
                14 => .rows14,
                else => null,
            },
            8 => .huffman16,
            else => null,
        };
    }

    /// The bits of a decoded sample: the layout's own, but for format 8, whose files hold 12
    /// (S9, bursts), 14 (S1 II, S5 II) or 16 (GH6, GH7) and say which.
    pub fn depth(s: Summary, l: Layout) u5 {
        if (l == .huffman16) if (s.bits) |b| if (b >= 12 and b <= 16) return @intCast(b);
        return l.bits();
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
    if (s.data_offset == null) if (ifd0.int(Tiff.tag.strip_offsets)) |at| {
        s.data_offset = at;
        s.data_size = ifd0.int(Tiff.tag.strip_byte_counts);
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
/// formats 6 and 7. `width` must be a multiple of the samples per chunk but for format 4.
pub fn dataSize(layout: Layout, width: u64, height: u64) u64 {
    switch (layout) {
        .stepped12, .stepped14, .rows12, .rows14 => return width / layout.perChunk() * chunk * height,
        .high12 => return width * height * 2,
        else => {},
    }
    const chunks = std.math.divCeil(u64, width * height, layout.perChunk()) catch unreachable;
    return std.mem.alignForward(u64, chunks * chunk, block);
}

/// Decodes the sensor data of the RW2 whose metadata is `m`, format 8's stripes concurrently
/// through `io`. The caller owns the result.
pub fn decode(gpa: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const s = summary(m.ifd0);
    const width = s.width orelse return invalid(diag, "no sensor width", null);
    const height = s.height orelse return invalid(diag, "no sensor height", null);
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension or width * height > limits.max_pixels) {
        Diagnostic.set(diag, .{ .reason = "sensor size out of limits", .value = width *| height, .expected = limits.max_pixels });
        return error.InvalidData;
    }
    const layout = s.layout() orelse {
        Diagnostic.set(diag, .{ .reason = unread_format, .value = s.raw_format });
        return error.Unsupported;
    };
    if (layout == .huffman16) {
        const h = try huffmanParams(m.ifd0, @intCast(width), @intCast(height), diag);
        const image: SensorImage = .{ .width = @intCast(width), .height = @intCast(height), .pixels = try gpa.alloc(u16, @intCast(width * height)) };
        errdefer gpa.free(image.pixels);
        try decodeHuffman(io, h, m.tiff.src, image.pixels, image.width, diag);
        return image;
    }
    if (layout != .coded12 and layout != .high12 and width % layout.perChunk() != 0) {
        Diagnostic.set(diag, .{ .reason = "rw2 width not whole chunks", .value = width, .expected = layout.perChunk() });
        return error.Unsupported;
    }
    const offset = s.data_offset orelse return invalid(diag, "no raw data offset", null);
    const size = dataSize(layout, width, height);
    const data = m.tiff.src.slice(offset, size) catch return invalid(diag, "sensor data outside the file", offset);

    const image: SensorImage = .{ .width = @intCast(width), .height = @intCast(height), .pixels = try gpa.alloc(u16, @intCast(width * height)) };
    errdefer gpa.free(image.pixels);
    switch (layout) {
        .coded12 => decodeCoded(data, image.width, image.pixels),
        .plain12, .plain14, .rows12, .rows14, .stepped12, .stepped14 => unpackConcurrent(io, layout, data, image.pixels) catch return invalid(diag, "rw2 decode canceled", null),
        .high12 => for (image.pixels, 0..) |*o, k| {
            o.* = std.mem.readInt(u16, data[k * 2 ..][0..2], .little) >> 4;
        },
        .huffman16 => unreachable,
    }
    return image;
}

/// Why a format is refused, with the format as the value.
pub const unread_format = "rw2 raw format not read yet (4 to 8 are)";

/// The bytes of block `index` in reading order (its second part first), into `out`.
fn unswap(data: []const u8, index: usize, out: *[block]u8) void {
    const b = data[index * block ..][0..block];
    @memcpy(out[0 .. block - split], b[split..]);
    @memcpy(out[block - split ..], b[0..split]);
}

/// Formats 5 and 7: `out.len` samples of `layout` from `data`, at least
/// `dataSize(layout, out.len, 1)` bytes.
pub fn unpackPlain(layout: Layout, data: []const u8, out: []u16) void {
    const per = layout.perChunk();
    const n_bits = layout.bits();
    const mask: u128 = (@as(u128, 1) << n_bits) - 1;
    std.debug.assert(out.len % per == 0 and data.len >= dataSize(layout, out.len, 1));
    std.debug.assert(layout == .plain12 or layout == .plain14 or layout == .rows12 or layout == .rows14);
    if (layout == .rows12 or layout == .rows14) {
        for (0..out.len / per) |c| {
            var v = std.mem.readInt(u128, data[c * chunk ..][0..chunk], .little);
            for (out[c * per ..][0..per]) |*o| {
                o.* = @intCast(v & mask);
                v >>= n_bits;
            }
        }
        return;
    }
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

/// Blocks (format 5) or block-sized runs of chunks (6, 7) given to one task.
const blocks_per_task = 8;

/// Formats 5, 6 and 7 through `io`'s threads: each block of format 5 and each chunk of 6 and
/// 7 stands alone, so runs of 16 KiB are decoded apart.
pub fn unpackConcurrent(io: std.Io, layout: Layout, data: []const u8, out: []u16) std.Io.Cancelable!void {
    std.debug.assert(layout != .coded12 and layout != .huffman16);
    const Job = struct {
        layout: Layout,
        data: []const u8,
        out: []u16,

        fn run(job: *const @This(), begin: usize, end: usize) void {
            const per_block = block / chunk * job.layout.perChunk();
            const o = job.out[begin * per_block .. @min(end * per_block, job.out.len)];
            const d = job.data[begin * block ..];
            switch (job.layout) {
                .stepped12, .stepped14 => decodeStepped(job.layout, d, o),
                else => unpackPlain(job.layout, d, o),
            }
        }
    };
    const job: Job = .{ .layout = layout, .data = data, .out = out };
    const blocks = std.math.divCeil(usize, out.len, block / chunk * layout.perChunk()) catch unreachable;
    try core.parallel.forRange(io, blocks, blocks_per_task, &job, Job.run);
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

/// Format 6: `out.len` samples of `layout`, 14 (12 bits) or 11 (14 bits) a chunk. Per chunk
/// two first values of the full depth (one per parity), then groups of a 2-bit scale and three
/// values two bits shorter than the depth's steps (8 or 10 bits); a value is scaled and, for
/// small scales, added to the last nonzero one of its parity less a base. Results lose an
/// offset of 15, clamped at 0 and at the most the depth allows (12 bits: 0xFFF; 14: 0xFFFF).
pub fn decodeStepped(layout: Layout, data: []const u8, out: []u16) void {
    const wide = switch (layout) {
        .stepped12 => false,
        .stepped14 => true,
        else => unreachable,
    };
    const per = layout.perChunk();
    const first_bits: u7 = if (wide) 14 else 12;
    const step_bits: u7 = if (wide) 10 else 8;
    const base0: u32 = if (wide) 0x200 else 0x80;
    const compare: u32 = if (wide) 0x2000 else 0x800;
    const max: u32 = if (wide) 0xFFFF else 0xFFF;
    std.debug.assert(out.len % per == 0 and data.len >= out.len / per * chunk);
    for (0..out.len / per) |c| {
        var f: Fields = .{ .v = std.mem.readInt(u128, data[c * chunk ..][0..chunk], .little) };
        var first: [2]u32 = .{ 0, 0 };
        var nonzero: [2]u32 = .{ 0, 0 };
        var scale: u5 = 0;
        var base: u32 = 0;
        for (out[c * per ..][0..per], 0..) |*o, i| {
            if (i % 3 == 2) {
                const b: u5 = @intCast(f.next(2));
                scale = if (b == 3) 4 else b;
                base = base0 << scale;
            }
            const p = i & 1;
            var v = f.next(if (i < 2) first_bits else step_bits);
            if (first[p] != 0) {
                v <<= scale;
                if (base < compare and nonzero[p] > base) v += nonzero[p] - base;
                nonzero[p] = v;
            } else {
                first[p] = v;
                if (v != 0) nonzero[p] = v else v = nonzero[p];
            }
            o.* = @intCast(@min(v -| 15, max));
        }
    }
}

/// Symbols of format 8's code: symbol k is a difference of k bits.
pub const huffman_symbols = 17;
/// Stripes format 8's tags can hold.
pub const max_stripes = 12;

/// Format 8's parameters, from IFD0's tags 0x39 to 0x48.
pub const Huffman = struct {
    /// The tone curve: each segment's start and shift code.
    curve_starts: [6]u16 = @splat(0),
    curve_shifts: [6]u32 = @splat(0),
    /// The largest value, before and after the curve.
    range: u16,
    /// The first quad's predictions: top left, top right, bottom left, bottom right.
    initial: [4]u16 = @splat(0),
    /// Each symbol's code: its length in bits (1 to 16) and its bits.
    lengths: [huffman_symbols]u5,
    codes: [huffman_symbols]u16,
    stripes: [max_stripes]Stripe = undefined,
    stripe_count: u8,

    pub const Stripe = struct {
        /// Where its bits start in the file, and how many there are.
        offset: u64,
        bits: u64,
        /// Its first column and its width; it spans the sensor's height.
        left: u32,
        width: u32,
    };

    /// The value `v` stands for after the tone curve, as Panasonic's reference computes it.
    pub fn curve(h: Huffman, v: u16) u16 {
        var segment: usize = 0;
        while (segment < 5 and v >= h.curve_starts[segment + 1]) segment += 1;
        const code = h.curve_shifts[segment];
        const shift: u5 = @truncate(code);
        // Below its own segment's start (a first segment starting above 0) the difference
        // wraps, as the reference's unsigned arithmetic does.
        var d: u32 = v -% @as(u32, h.curve_starts[segment]);
        if (shift == 31) return if (segment == 5) h.range else 0;
        if (code & 0x10 != 0) {
            d <<= @intCast(code & 0xF);
        } else if (shift == 15) {
            return 0;
        } else if (shift != 0) {
            d = (d +% (@as(u32, 1) << (shift - 1))) >> shift;
        }
        return @intCast(@min(d, h.range));
    }

    /// Whether the curve changes nothing.
    pub fn flat(h: Huffman) bool {
        for (0..0x10000) |v| if (h.curve(@intCast(v)) != v) return false;
        return true;
    }
};

/// The bytes of format 8's array tag `t`: UNDEFINED, `len` bytes, a 16-bit count first.
fn arrayTag(ifd: Tiff.Ifd, t: u16, len: u64) ?[]const u8 {
    const e = ifd.find(t) orelse return null;
    if (e.type != .undef or e.count != len) return null;
    return ifd.data(e, len);
}

/// Format 8's parameters for a `width × height` sensor, checked: the stripes tile the
/// sensor from the left, their bits lie in the file, every code has a length.
pub fn huffmanParams(ifd: Tiff.Ifd, width: u32, height: u32, diag: ?*Diagnostic) Error!Huffman {
    const endian = ifd.tiff.endian;
    const range = ifd.int(tag.range) orelse return invalid(diag, "rw2 format 8 without its range", null);
    var h: Huffman = .{ .range = @truncate(range), .lengths = undefined, .codes = undefined, .stripe_count = 0 };
    if (arrayTag(ifd, tag.curve_shifts, 26)) |b| {
        for (0..@min(6, std.mem.readInt(u16, b[0..2], endian))) |k| h.curve_shifts[k] = std.mem.readInt(u32, b[2 + 4 * k ..][0..4], endian);
    }
    if (arrayTag(ifd, tag.curve_starts, 26)) |b| {
        // Pairs of 16-bit values: the second is the start.
        for (0..@min(6, std.mem.readInt(u16, b[0..2], endian))) |k| h.curve_starts[k] = std.mem.readInt(u16, b[4 + 4 * k ..][0..2], endian);
    }
    for (&h.initial, 0..) |*o, k| o.* = @truncate(ifd.int(tag.initial + @as(u16, @intCast(k))) orelse 0);

    const codes = arrayTag(ifd, tag.codes, 70) orelse return invalid(diag, "rw2 format 8 without its code table", null);
    if (std.mem.readInt(u16, codes[0..2], endian) < huffman_symbols) return invalid(diag, "rw2 format 8 code table incomplete", null);
    for (0..huffman_symbols) |k| {
        const length = std.mem.readInt(u16, codes[2 + 4 * k ..][0..2], endian);
        if (length == 0 or length > 16) return invalid(diag, "rw2 format 8 code length out of range", length);
        h.lengths[k] = @intCast(length);
        h.codes[k] = @intCast(@min(std.mem.readInt(u16, codes[4 + 4 * k ..][0..2], endian), 0xFFF) & ((@as(u32, 1) << @intCast(length)) - 1));
    }
    // Shifted codes carry fewer difference bits than their symbol; none seen in a file.
    if (arrayTag(ifd, tag.code_shifts, 36)) |b| {
        for (0..@min(huffman_symbols, std.mem.readInt(u16, b[0..2], endian))) |k| {
            if (std.mem.readInt(u16, b[2 + 2 * k ..][0..2], endian) != 0) {
                Diagnostic.set(diag, .{ .reason = "rw2 format 8 with shifted codes not read yet" });
                return error.Unsupported;
            }
        }
    }

    const count = ifd.int(tag.stripe_count) orelse return invalid(diag, "rw2 format 8 without stripes", null);
    if (count == 0 or count > max_stripes) return invalid(diag, "rw2 format 8 stripe count out of range", count);
    h.stripe_count = @intCast(count);
    const offsets = arrayTag(ifd, tag.stripe_offsets, 50);
    const lefts = arrayTag(ifd, tag.stripe_lefts, 50);
    const bits = arrayTag(ifd, tag.stripe_bits, 50);
    const widths = arrayTag(ifd, tag.stripe_widths, 26);
    const heights = arrayTag(ifd, tag.stripe_heights, 26);
    const arrays = [_]?[]const u8{ offsets, lefts, bits, widths, heights };
    for (arrays) |a| {
        const b = a orelse return invalid(diag, "rw2 format 8 stripe tags missing", null);
        if (std.mem.readInt(u16, b[0..2], endian) < count) return invalid(diag, "rw2 format 8 stripe tags missing", null);
    }
    var next: u32 = 0;
    for (h.stripes[0..h.stripe_count], 0..) |*st, k| {
        st.* = .{
            .offset = std.mem.readInt(u32, offsets.?[2 + 4 * k ..][0..4], endian),
            .left = std.mem.readInt(u32, lefts.?[2 + 4 * k ..][0..4], endian),
            .bits = std.mem.readInt(u32, bits.?[2 + 4 * k ..][0..4], endian),
            .width = std.mem.readInt(u16, widths.?[2 + 2 * k ..][0..2], endian),
        };
        const stripe_height = std.mem.readInt(u16, heights.?[2 + 2 * k ..][0..2], endian);
        // Side by side from the left, whole quads, the sensor's height.
        if (st.left != next or st.width == 0 or st.width % 2 != 0 or st.width > width - next or stripe_height != height or height % 2 != 0) {
            return invalid(diag, "rw2 format 8 stripes do not tile the sensor", st.left);
        }
        next += st.width;
        if (!ifd.tiff.src.contains(st.offset, std.math.divCeil(u64, st.bits, 8) catch unreachable)) {
            return invalid(diag, "rw2 format 8 stripe outside the file", st.offset);
        }
    }
    if (next != width) return invalid(diag, "rw2 format 8 stripes do not tile the sensor", next);
    return h;
}

/// For each value of a code's first 16 bits, its symbol; `huffman_symbols` when none.
pub fn huffmanTable(h: Huffman, table: *[0x10000]u8) void {
    for (table, 0..) |*o, v| {
        o.* = huffman_symbols;
        for (h.lengths, h.codes, 0..) |length, code, k| {
            if (v >> (16 - @as(u5, length)) == code) {
                o.* = @intCast(k);
                break;
            }
        }
    }
}

/// A bit stream read from each byte's lowest bit up, the next bits at the top of `bits`;
/// zeros past the data.
const LowFirst = struct {
    data: []const u8,
    at: usize = 0,
    bits: u64 = 0,
    count: u7 = 0,

    /// At least 32 bits in `bits`.
    fn fill(r: *LowFirst) void {
        if (r.count >= 32) return;
        var four: [4]u8 = @splat(0);
        if (r.at + 4 <= r.data.len) {
            four = r.data[r.at..][0..4].*;
        } else if (r.at < r.data.len) {
            @memcpy(four[0 .. r.data.len - r.at], r.data[r.at..]);
        }
        r.at += 4;
        const v: u64 = @bitReverse(std.mem.readInt(u32, &four, .little));
        r.bits |= v << @intCast(32 - r.count);
        r.count += 32;
    }

    fn skip(r: *LowFirst, n: u6) void {
        r.bits <<= n;
        r.count -= n;
    }
};

/// Format 8: every stripe of `h` from `src` into `out`, rows of `width`. A stripe codes two
/// rows at a time as 2×2 quads (top left, bottom left, top right, bottom right), each site a
/// difference from the same site of the quad before; a row's first quad from the first
/// quad two rows up.
pub fn decodeHuffman(io: std.Io, h: Huffman, src: ByteSource, out: []u16, width: u32, diag: ?*Diagnostic) Error!void {
    var table: [0x10000]u8 = undefined;
    huffmanTable(h, &table);
    const Job = struct {
        h: *const Huffman,
        table: *const [0x10000]u8,
        data: [max_stripes][]const u8,
        out: []u16,
        width: u32,
        curve: bool,
        failed: std.atomic.Value(usize) = .init(0),

        fn run(job: *@This(), begin: usize, end: usize) void {
            for (begin..end) |k| {
                decodeStripe(job.h.*, job.table, job.data[k], job.h.stripes[k], job.curve, job.out, job.width) catch {
                    _ = job.failed.cmpxchgStrong(0, k + 1, .monotonic, .monotonic);
                };
            }
        }
    };
    var job: Job = .{ .h = &h, .table = &table, .data = undefined, .out = out, .width = width, .curve = !h.flat() };
    // Sliced here, one by one: a paged source loads them.
    for (h.stripes[0..h.stripe_count], 0..) |st, k| {
        job.data[k] = src.slice(st.offset, std.math.divCeil(u64, st.bits, 8) catch unreachable) catch return invalid(diag, "rw2 format 8 stripe outside the file", st.offset);
    }
    core.parallel.forRange(io, h.stripe_count, 1, &job, Job.run) catch return invalid(diag, "rw2 decode canceled", null);
    const failed = job.failed.load(.monotonic);
    if (failed != 0) return invalid(diag, "rw2 format 8 code not in its table", h.stripes[failed - 1].offset);
}

/// One stripe of format 8 from `data` into its columns of `out`.
pub fn decodeStripe(h: Huffman, table: *const [0x10000]u8, data: []const u8, st: Huffman.Stripe, curve: bool, out: []u16, width: u32) error{InvalidData}!void {
    var r: LowFirst = .{ .data = data };
    const height = out.len / width;
    // Slots: top left, top right, bottom left, bottom right; coded 0, 2, 1, 3.
    var first: [4]i32 = undefined;
    for (&first, h.initial) |*f, v| f.* = v;
    const max: i32 = h.range;
    var y: usize = 0;
    while (y < height) : (y += 2) {
        var quad = first;
        const top = out[y * width + st.left ..][0..st.width];
        const bottom = out[(y + 1) * width + st.left ..][0..st.width];
        var x: usize = 0;
        while (x < st.width) : (x += 2) {
            inline for (.{ 0, 2, 1, 3 }) |slot| {
                r.fill();
                const k = table[@intCast(r.bits >> 48)];
                if (k == huffman_symbols) return error.InvalidData;
                r.skip(h.lengths[k]);
                var d: i32 = 0;
                if (k != 0) {
                    const v: i32 = @intCast(r.bits >> @intCast(64 - @as(u32, k)));
                    // A first bit of 0: the negative half, as in JPEG.
                    d = if (r.bits >> 63 != 0) v else v - (@as(i32, 1) << @intCast(k)) + 1;
                    r.skip(@intCast(k));
                }
                quad[slot] = std.math.clamp(quad[slot] + d, 0, max);
            }
            if (x == 0) first = quad;
            const v: [4]u16 = .{ @intCast(quad[0]), @intCast(quad[1]), @intCast(quad[2]), @intCast(quad[3]) };
            top[x] = if (curve) h.curve(v[0]) else v[0];
            top[x + 1] = if (curve) h.curve(v[1]) else v[1];
            bottom[x] = if (curve) h.curve(v[2]) else v[2];
            bottom[x + 1] = if (curve) h.curve(v[3]) else v[3];
        }
    }
}

/// Panasonic's distortion model, from tag 0x119's words: a point of the recorded picture at
/// radius u (in units of `unit` pixels from the sensor borders' centre) lies at radius
/// scale·u·(1 + a·u² + b·u⁴ + c·u⁶) in the corrected one. Matches what Adobe's converter
/// writes as a WarpRectilinear within 0.1 pixel.
pub const Distortion = struct {
    a: f64,
    b: f64,
    c: f64,
    scale: f64,
    /// Pixels in a unit of radius: the sensor's half-diagonal.
    unit: f64,

    /// The corrected radius of recorded radius `u`.
    pub fn forward(d: Distortion, u: f64) f64 {
        const uu = u * u;
        return d.scale * u * (1 + uu * (d.a + uu * (d.b + uu * d.c)));
    }

    /// The recorded radius of corrected radius `v`; null where the model folds back on
    /// itself before reaching it.
    pub fn inverse(d: Distortion, v: f64) ?f64 {
        if (v == 0) return 0;
        var hi = v / d.scale;
        var guard: usize = 0;
        while (d.forward(hi) < v) : (guard += 1) {
            if (guard == 8) return null;
            hi *= 2;
        }
        var lo: f64 = 0;
        for (0..60) |_| {
            const mid = (lo + hi) / 2;
            if (d.forward(mid) < v) lo = mid else hi = mid;
        }
        return (lo + hi) / 2;
    }
};

/// Tag 0x119's model, when the camera says the lens's distortion is to be corrected.
pub fn distortion(ifd0: Tiff.Ifd) ?Distortion {
    const b = ifd0.bytes(tag.distortion, 32) orelse return null;
    if (b.len != 32) return null;
    var w: [16]i16 = undefined;
    for (&w, 0..) |*o, k| o.* = std.mem.readInt(i16, b[2 * k ..][0..2], ifd0.tiff.endian);
    // Word 7's low four bits: the correction on (1) or off.
    if (w[7] & 0xF != 1 or w[12] <= 0) return null;
    const unit: f64 = 32768;
    const d: Distortion = .{
        .a = @as(f64, @floatFromInt(w[8])) / unit,
        .b = @as(f64, @floatFromInt(w[4])) / unit,
        .c = @as(f64, @floatFromInt(w[11])) / unit,
        .scale = 1 / (1 + @as(f64, @floatFromInt(w[5])) / unit),
        .unit = @floatFromInt(w[12]),
    };
    if (d.a == 0 and d.b == 0 and d.c == 0 and d.scale == 1) return null;
    return d;
}

/// The lens correction of a picture whose sensor borders are `active` and whose crop is
/// `crop`: tag 0x119's model turned into `SensorImage.Lens`'s (which maps the other way)
/// by least squares over the crop. Nothing when the tag is missing, off, or cannot be so.
pub fn lens(ifd0: Tiff.Ifd, active: Rect, crop: Rect) SensorImage.Lens {
    const d = distortion(ifd0) orelse return .{};
    return lensOf(d, active, crop);
}

/// `lens` from the model `d`.
pub fn lensOf(d: Distortion, active: Rect, crop: Rect) SensorImage.Lens {
    if (crop.width == 0 or crop.height == 0) return .{};
    // The optical centre, the borders' centre, in the crop's pixels.
    const cx = @as(f64, @floatFromInt(active.x)) + @as(f64, @floatFromInt(active.width)) / 2 - @as(f64, @floatFromInt(crop.x));
    const cy = @as(f64, @floatFromInt(active.y)) + @as(f64, @floatFromInt(active.height)) / 2 - @as(f64, @floatFromInt(crop.y));
    const w: f64 = @floatFromInt(crop.width);
    const h: f64 = @floatFromInt(crop.height);
    const centre: [2]f32 = .{ @floatCast(cx / w - 0.5), @floatCast(cy / h - 0.5) };
    const dx = @max(cx, w - cx);
    const dy = @max(cy, h - cy);
    // Radius 1 of the lens correction: the crop's farthest corner.
    const r_unit = @sqrt(dx * dx + dy * dy);
    const to_model = r_unit / d.unit;
    // recorded = s·r·(1 + k1·t² + k2·t⁴ + k3·t⁶), t = s·r: s from the slope at the centre,
    // k by least squares on (recorded / t − 1), each sample weighted by t (an error in
    // pixels), out to the corner.
    const s = 1 / d.scale;
    var ata: [3][3]f64 = @splat(@splat(0));
    var atb: [3]f64 = @splat(0);
    const samples = 256;
    for (1..samples + 1) |i| {
        const r = @as(f64, @floatFromInt(i)) / samples;
        const u = d.inverse(r * to_model) orelse return .{};
        const t = s * r;
        const y = u / to_model / t - 1;
        const t2 = t * t;
        const basis = [3]f64{ t2, t2 * t2, t2 * t2 * t2 };
        const weight = t * t;
        for (0..3) |a| {
            for (0..3) |b| ata[a][b] += weight * basis[a] * basis[b];
            atb[a] += weight * basis[a] * y;
        }
    }
    const k = core.linear.solve(3, ata, atb) orelse return .{};
    const out: SensorImage.Lens = .{ .distortion = .{ @floatCast(k[0]), @floatCast(k[1]), @floatCast(k[2]), @floatCast(s) }, .centre = centre };
    return if (out.valid()) out else .{};
}

fn invalid(diag: ?*Diagnostic, reason: []const u8, offset: ?u64) error{InvalidData} {
    Diagnostic.set(diag, .{ .reason = reason, .offset = offset });
    return error.InvalidData;
}

test {
    _ = @import("tests/rw2_test.zig");
}
