//! Sony ARW sensor data. A classic TIFF whose first SubIFD holds the samples; six layouts:
//! - uncompressed 16-bit words, 14 bits used (every body since the A7 II that offers it);
//! - 12-bit pairs packed in three bytes (A700, A850, A900 "RAW");
//! - Sony's lossy compression (most files): 16 samples of one colour in 16 bytes, 11 bits for the
//!   highest and the lowest and 7 for the others, then a tone curve back to 14 bits;
//! - lossless JPEG tiles, each JPEG pixel a 2×2 quad (A1 and later);
//! - the smaller lossless ones (M, S): tiles of pixels, not photosites, brightness and two shared
//!   colours, red and blue already multiplied by the white balance;
//! - the first bodies' differences, Huffman-coded column by column from the right (A100 to A390).
//! Black, white and white balance may be only in a part of the file Sony ciphers with a key it
//! keeps beside it (`Private`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Rect = core.Rect;
const Tiff = @import("Tiff.zig");
const ByteSource = @import("ByteSource.zig");
const Exif = @import("Exif.zig");
const Metadata = @import("Metadata.zig");
const SensorImage = @import("SensorImage.zig");
const Msb = @import("bit_reader.zig").Msb;
const ljpeg = @import("ljpeg.zig");
const ycc = @import("ycc.zig");
const radial = @import("radial.zig");
const Cfa = SensorImage.Cfa;

/// Why the sensor data could not be decoded.
pub const Error = error{
    /// A layout Bayerz does not decode (yet).
    Unsupported,
    /// Missing or inconsistent fields, data outside the file, a corrupt stream.
    InvalidData,
    Canceled,
} || Allocator.Error;

/// Sony's own tags in the raw IFD and in the ciphered part.
pub const tag = struct {
    pub const tone_curve: u16 = 0x7010;
    pub const distortion_setting: u16 = 0x7036;
    pub const distortion: u16 = 0x7037;
    // Where the ciphered IFD is, how long, and its key.
    pub const private_offset: u16 = 0x7200;
    pub const private_length: u16 = 0x7201;
    pub const private_key: u16 = 0x7221;
    pub const black: u16 = 0x7310;
    pub const wb_rggb: u16 = 0x7313;
    /// How bright the photo is meant to open, 128 as its sensitivity says: 64, a stop less, at ISO 50.
    pub const brightness: u16 = 0x7316;
    // The R1's.
    pub const black_grbg: u16 = 0x7300;
    pub const wb_grbg: u16 = 0x7303;
    pub const crop: u16 = 0x74C3;
    /// In IFD0: DNGPrivateData, here the offset of the IFD that names the ciphered one.
    pub const private: u16 = 0xC634;
};

comptime {
    Tiff.expectUniqueTags(tag);
}

/// Sony's compression codes.
const compression = struct {
    const none = 1;
    const lossless_jpeg = 7;
    const sony = 32767;
    /// The A7 V's lossy compression.
    const sony_new = 32766;
};

/// Whether the file is an ARW (or the R1's SR2): a TIFF of Sony's with its private data, which
/// a picture made from one does not keep.
pub fn isArw(m: Metadata) bool {
    const make = m.exif.make orelse return false;
    return m.tiff.kind == .tiff and std.ascii.startsWithIgnoreCase(make, "sony") and m.ifd0.find(tag.private) != null;
}

/// The layouts read here.
pub const Layout = enum {
    plain16,
    packed12,
    /// Sony's lossy compression, a byte a sample.
    blocks,
    /// Lossless JPEG tiles.
    tiles,
    /// Lossless JPEG tiles of pixels: brightness and two shared colours.
    small,
    /// The first bodies' column by column differences.
    columns,
};

/// Most tiles of one image.
const max_tiles = 1 << 16;
/// Samples (and bytes) in a pair of blocks: one of each colour of a row.
const block_pair = 32;
/// Rows the first bodies' files leave out of their stated height.
const hidden_rows = 8;
/// The A100's sensor data: no IFD of its own, the size is the model's.
const a100_size = [2]u32{ 3881, 2608 };
const a100_crop: Rect = .{ .x = 4, .y = 4, .width = 3872, .height = 2592 };

fn isA100(m: Metadata) bool {
    return std.mem.eql(u8, m.exif.model orelse return false, "DSLR-A100");
}

/// The samples' place and layout, checked: sizes within limits, data within the file.
pub const Raw = struct {
    /// Null for the A100.
    ifd: ?Tiff.Ifd,
    width: u32,
    height: u32,
    layout: Layout,
    cfa: Cfa,
    /// Of the one strip; empty for tiles.
    data: []const u8 = &.{},
    tile: [2]u32 = .{ 0, 0 },
    offsets: Tiff.Ints = undefined,
    counts: Tiff.Ints = undefined,
    src: ByteSource,
    /// Of `plain16`'s words.
    endian: std.builtin.Endian = .little,

    fn across(r: Raw) u32 {
        return std.math.divCeil(u32, r.width, r.tile[0]) catch unreachable;
    }

    fn down(r: Raw) u32 {
        return std.math.divCeil(u32, r.height, r.tile[1]) catch unreachable;
    }
};

/// Finds and checks the sensor data of the ARW whose metadata is `m`.
pub fn open(m: Metadata, diag: ?*Diagnostic) Error!Raw {
    const T = Tiff.tag;
    const src = m.tiff.src;
    const at = (m.ifd0.ints(T.sub_ifds, 8) orelse return unsupported(diag, "arw without a raw ifd", null)).get(0);
    if (isA100(m)) {
        // The pointer leads straight to the samples, up to the end of the file.
        const data = src.tail(at) catch return invalid(diag, "sensor data outside the file", at);
        const r: Raw = .{ .ifd = null, .width = a100_size[0], .height = a100_size[1], .layout = .columns, .cfa = .bayer("GRBG"), .data = data, .src = src };
        try plausibleColumns(r, diag);
        return r;
    }
    const ifd = m.tiff.ifd(at, diag) catch return error.InvalidData;
    const width = ifd.int(T.image_width) orelse return invalid(diag, "no image width", null);
    const height = ifd.int(T.image_length) orelse return invalid(diag, "no image length", null);
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension - hidden_rows or
        width * (height + hidden_rows) > limits.max_pixels)
    {
        Diagnostic.set(diag, .{ .reason = "sensor size out of limits", .value = width *| height, .expected = limits.max_pixels });
        return error.InvalidData;
    }
    const code = ifd.int(T.compression) orelse 0;
    if (code == compression.sony_new) return unsupported(diag, "sony's newer lossy raw not read yet", code);
    const samples_per_pixel = ifd.int(T.samples_per_pixel) orelse 1;
    if (samples_per_pixel == 3 and code == compression.lossless_jpeg) {
        var r: Raw = .{ .ifd = ifd, .width = @intCast(width), .height = @intCast(height), .layout = .small, .cfa = undefined, .src = src };
        if (width % 2 != 0 or height % 2 != 0) return invalid(diag, "arw small raw not of whole units", width);
        try openTiles(&r, ifd, diag);
        return r;
    }
    if (samples_per_pixel != 1) return unsupported(diag, "arw with more than one sample a site", samples_per_pixel);
    const pattern = ifd.bytes(T.cfa_pattern, 4) orelse return unsupported(diag, "arw colour filter pattern not bayer", null);
    var cfa: Cfa = .{ .width = 2, .height = 2, .colors = @splat(0) };
    if (pattern.len != 4) return unsupported(diag, "arw colour filter pattern not bayer", null);
    @memcpy(cfa.colors[0..4], pattern);
    if (!cfa.isBayer()) return unsupported(diag, "arw colour filter pattern not bayer", null);

    var r: Raw = .{ .ifd = ifd, .width = @intCast(width), .height = @intCast(height), .layout = undefined, .cfa = cfa, .src = src };
    if (code == compression.lossless_jpeg) {
        r.layout = .tiles;
        try openTiles(&r, ifd, diag);
        return r;
    }
    const offsets = ifd.ints(T.strip_offsets, 1) orelse return unsupported(diag, "arw sensor data not in one strip", null);
    const counts = ifd.ints(T.strip_byte_counts, 1) orelse return unsupported(diag, "arw sensor data not in one strip", null);
    const size = counts.get(0);
    const samples = width * height;
    r.data = src.slice(offsets.get(0), size) catch return invalid(diag, "sensor data outside the file", offsets.get(0));
    switch (code) {
        compression.none => {
            if (size < samples * 2) return invalid(diag, "sensor data too short for its size", offsets.get(0));
            r.layout = .plain16;
            // The R1 writes them the other way round from the rest of its file.
            if (std.mem.eql(u8, m.exif.model orelse "", "DSC-R1")) r.endian = .big;
        },
        compression.sony => if (size == samples) {
            if (width % block_pair != 0) return unsupported(diag, "arw width not whole blocks", width);
            r.layout = .blocks;
        } else if (size * 2 == samples * 3 and width % 2 == 0) {
            r.layout = .packed12;
        } else {
            r.layout = .columns;
            r.height += hidden_rows;
            try plausibleColumns(r, diag);
        },
        else => return unsupported(diag, "arw compression not read yet", code),
    }
    return r;
}

/// Every sample of the column layout takes two bits at least.
fn plausibleColumns(r: Raw, diag: ?*Diagnostic) error{InvalidData}!void {
    if (r.data.len < @as(u64, r.width) * r.height / 4) return invalid(diag, "sensor data too short for its size", null);
}

fn openTiles(r: *Raw, ifd: Tiff.Ifd, diag: ?*Diagnostic) Error!void {
    const T = Tiff.tag;
    const w = ifd.int(T.tile_width) orelse return unsupported(diag, "lossless arw without tiles", null);
    const h = ifd.int(T.tile_length) orelse return unsupported(diag, "lossless arw without tiles", null);
    if (w == 0 or h == 0 or w % 2 != 0 or h % 2 != 0 or w > std.mem.alignForward(u32, r.width, 16) or h > std.mem.alignForward(u32, r.height, 16)) {
        return invalid(diag, "arw tiles do not fit the image", w);
    }
    r.tile = .{ @intCast(w), @intCast(h) };
    r.offsets = ifd.ints(T.tile_offsets, max_tiles) orelse return invalid(diag, "arw without tile offsets", null);
    r.counts = ifd.ints(T.tile_byte_counts, max_tiles) orelse return invalid(diag, "arw without tile byte counts", null);
    const n = @as(u64, r.across()) * r.down();
    if (r.offsets.len() < n or r.counts.len() < n) return invalid(diag, "arw tiles missing", n);
    for (0..@intCast(n)) |k| {
        // A bit a sample at least: nothing is allocated for a file that cannot hold its image.
        if (r.counts.get(k) < w * h / 8) return invalid(diag, "arw tile too short", r.offsets.get(k));
        _ = r.src.slice(r.offsets.get(k), r.counts.get(k)) catch return invalid(diag, "arw tile outside the file", r.offsets.get(k));
    }
}

/// Decodes the samples of `r`, over `io`'s threads where the layout allows it (all but
/// `columns`). The samples come from `pixels`, the working memory from `gpa`; the caller owns
/// the result.
pub fn decode(gpa: Allocator, pixels: Allocator, io: std.Io, r: Raw, diag: ?*Diagnostic) Error!SensorImage {
    const channels: u8 = if (r.layout == .small) 3 else 1;
    const image: SensorImage = .{
        .width = r.width,
        .height = r.height,
        .channels = channels,
        .cfa = if (r.layout == .small) null else r.cfa,
        .pixels = try pixels.alloc(u16, @as(usize, r.width) * r.height * channels),
    };
    errdefer pixels.free(image.pixels);
    switch (r.layout) {
        .plain16, .packed12, .blocks => {
            const curve = if (r.layout == .blocks) try toneCurve(r.ifd.?, diag) else undefined;
            const job: Rows = .{ .raw = &r, .curve = &curve, .out = image.pixels };
            try core.parallel.forRange(io, r.height, rows_per_task, &job, Rows.run);
        },
        .tiles => try decodeTiles(gpa, io, r, .full, image.pixels, diag),
        .small => {
            const sampling = try smallSampling(r, diag);
            try decodeTiles(gpa, io, r, sampling, image.pixels, diag);
            const picture: ycc.Picture = .{ .width = r.width, .height = r.height, .sampling = sampling, .pixels = image.pixels };
            try picture.finish(io, Colours{});
        },
        .columns => decodeColumns(r.data, r.width, r.height, image.pixels) catch return invalid(diag, "compressed sensor data corrupt", null),
    }
    return image;
}

const rows_per_task = 64;

/// The layouts whose rows stand alone.
const Rows = struct {
    raw: *const Raw,
    curve: *const [2048]u16,
    out: []u16,

    fn run(job: *const Rows, begin: usize, end: usize) void {
        const r = job.raw;
        const w: usize = r.width;
        for (begin..end) |y| {
            const out = job.out[y * w ..][0..w];
            switch (r.layout) {
                .plain16 => {
                    const in = r.data[y * w * 2 ..][0 .. w * 2];
                    for (out, 0..) |*o, k| o.* = std.mem.readInt(u16, in[k * 2 ..][0..2], r.endian);
                },
                .packed12 => unpackPairs(r.data[y * w / 2 * 3 ..][0 .. w / 2 * 3], out),
                .blocks => unpackBlocks(r.data[y * w ..][0..w], job.curve, out),
                .tiles, .small, .columns => unreachable,
            }
        }
    }
};

/// Two 12-bit samples in each three bytes, read little-endian, the first in the low bits.
pub fn unpackPairs(in: []const u8, out: []u16) void {
    std.debug.assert(out.len % 2 == 0 and in.len == out.len / 2 * 3);
    for (0..out.len / 2) |k| {
        const v = std.mem.readInt(u24, in[k * 3 ..][0..3], .little);
        out[k * 2] = @intCast(v & 0xFFF);
        out[k * 2 + 1] = @intCast(v >> 12);
    }
}

/// One row of the lossy layout: per 32 columns a block of the even ones, then one of the odd
/// ones. `curve` takes the 11-bit values to 14 bits.
pub fn unpackBlocks(in: []const u8, curve: *const [2048]u16, out: []u16) void {
    std.debug.assert(in.len == out.len and out.len % block_pair == 0);
    var at: usize = 0;
    while (at < out.len) : (at += block_pair) {
        for (0..2) |parity| {
            const b = in[at + parity * 16 ..][0..16];
            const head = std.mem.readInt(u32, b[0..4], .little);
            const max = head & 0x7FF;
            const min = head >> 11 & 0x7FF;
            const at_max = head >> 22 & 0xF;
            const at_min = head >> 26 & 0xF;
            // The 7-bit steps are scaled so that they span from the lowest to the highest.
            const span = max -| min;
            const sh: u5 = if (span < 0x80) 0 else if (span < 0x100) 1 else if (span < 0x200) 2 else if (span < 0x400) 3 else 4;
            // The steps from bit 30: eight in the word from byte 3, six in the last word.
            const low = std.mem.readInt(u64, b[3..11], .little) >> 6;
            const high = std.mem.readInt(u64, b[8..16], .little) >> 22;
            const o = out[at + parity ..];
            var step: u6 = 0;
            for (0..16) |i| {
                const v = if (i == at_max) max else if (i == at_min) min else v: {
                    // A fifteenth step (both marks on one sample) is not in the block.
                    const d: u32 = if (step < 8) @truncate(low >> (step * 7)) else if (step < 14) @truncate(high >> ((step - 8) * 7)) else 0;
                    step += 1;
                    break :v @min(0x7FF, ((d & 0x7F) << sh) + min);
                };
                o[i * 2] = curve[v];
            }
        }
    }
}

/// The curve from 11-bit values to 14 bits: steps of 1 up to the first of the tag's four bends,
/// doubling at each.
fn toneCurve(ifd: Tiff.Ifd, diag: ?*Diagnostic) Error![2048]u16 {
    const v = ifd.ints(tag.tone_curve, 4) orelse return unsupported(diag, "compressed arw without its tone curve", null);
    if (v.len() != 4) return unsupported(diag, "compressed arw without its tone curve", null);
    var bends: [4]u16 = undefined;
    for (&bends, 0..) |*k, i| k.* = @intCast(v.get(i) >> 2 & 0xFFF);
    return curveOf(bends);
}

/// `toneCurve` from bends counted at 12 bits.
pub fn curveOf(bends: [4]u16) [2048]u16 {
    var out: [2048]u16 = undefined;
    var value: u32 = 0;
    var slope: u5 = 0;
    for (0..4096) |i| {
        while (slope < 4 and i > bends[slope]) slope += 1;
        if (i > 0) value += @as(u32, 1) << slope;
        if (i % 2 == 0) out[i / 2] = @intCast(value); // at most 4095 × 16
    }
    return out;
}

/// The column layout: from the last column to the first, the even rows and then the odd ones,
/// each sample a difference from the one before (12 bits).
pub fn decodeColumns(data: []const u8, width: u32, height: u32, out: []u16) error{Corrupt}!void {
    std.debug.assert(out.len == @as(usize, width) * height);
    var r: Msb = .init(data);
    var sum: i32 = 0;
    var x: usize = width;
    while (x > 0) {
        x -= 1;
        for (0..2) |parity| {
            var y: usize = parity;
            while (y < height) : (y += 2) {
                sum += difference(&r);
                if (sum < 0 or sum > 0xFFF) return error.Corrupt;
                out[y * width + x] = @intCast(sum);
            }
        }
        if (r.overrun()) return error.Corrupt;
    }
}

/// A code for the number of bits (11: 1, 10: 2, 011: 0, 010: 3, 001: 4, then a zero more for each
/// further one), those bits, and their sign as in lossless JPEG.
inline fn difference(r: *Msb) i32 {
    const top = r.peek(15);
    const zeros: u6 = @clz(@as(u15, @intCast(top)));
    const code: u6, const n: u6 = switch (top >> 12) {
        6, 7 => .{ 2, 1 },
        4, 5 => .{ 2, 2 },
        3 => .{ 3, 0 },
        2 => .{ 3, 3 },
        1 => .{ 3, 4 },
        else => .{ @min(zeros + 1, 15), zeros + 2 },
    };
    r.skip(code);
    if (n == 0) return 0;
    const v: i32 = @intCast(r.read(n)); // n ≤ 17
    return if (v >> @intCast(n - 1) == 0) v - (@as(i32, 1) << @intCast(n)) + 1 else v;
}

/// `sampling`: how a small raw's tiles share their colours; `full` for the mosaic's.
fn decodeTiles(gpa: Allocator, io: std.Io, r: Raw, sampling: ljpeg.Sampling, out: []u16, diag: ?*Diagnostic) Error!void {
    const n = r.across() * r.down();
    const tile_samples = @as(usize, r.tile[0]) * r.tile[1];
    // Together the scratch tiles are no larger than the image (or are one tile).
    const workers = @min(core.parallel.cpuCount(), n, @max(1, out.len / tile_samples));
    const scratch = try gpa.alloc(u16, tile_samples * workers);
    defer gpa.free(scratch);
    const Job = struct {
        raw: *const Raw,
        sampling: ljpeg.Sampling,
        out: []u16,
        scratch: []u16,
        tiles: usize,
        next: std.atomic.Value(usize) = .init(0),
        /// 1 + a tile that failed; 0 while none did.
        failed: std.atomic.Value(usize) = .init(0),

        fn run(job: *@This(), worker: usize) void {
            const each = @as(usize, job.raw.tile[0]) * job.raw.tile[1];
            const buf = job.scratch[worker * each ..][0..each];
            while (job.failed.load(.monotonic) == 0) {
                const k = job.next.fetchAdd(1, .monotonic);
                if (k >= job.tiles) return;
                oneTile(job.raw.*, job.sampling, k, buf, job.out, null) catch job.failed.store(k + 1, .monotonic);
            }
        }
    };
    var job: Job = .{ .raw = &r, .sampling = sampling, .out = out, .scratch = scratch, .tiles = n };
    try core.parallel.forWorkers(io, workers, &job, Job.run);
    const failed = job.failed.load(.monotonic);
    if (failed != 0) {
        // That tile again, alone, for the reason.
        try oneTile(r, sampling, failed - 1, scratch[0..tile_samples], out, diag);
        return invalid(diag, "arw tile failed to decode", null);
    }
}

fn oneTile(r: Raw, sampling: ljpeg.Sampling, k: usize, scratch: []u16, out: []u16, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!void {
    return if (r.layout == .small) decodeSmallTile(r, sampling, k, scratch, out, diag) else decodeTile(r, k, scratch, out, diag);
}

/// How a small raw shares its colours, as its first tile says.
fn smallSampling(r: Raw, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!ljpeg.Sampling {
    const data = r.src.slice(r.offsets.get(0), r.counts.get(0)) catch unreachable; // checked in open
    const d = try ljpeg.Decoder.initSubsampled(data, diag);
    if (d.frame.sampling == .full) return unsupported(diag, "arw small raw without shared colours", null);
    return d.frame.sampling;
}

/// Decodes tile `k` of a small raw: its units, in their place in `out`.
fn decodeSmallTile(r: Raw, sampling: ljpeg.Sampling, k: usize, scratch: []u16, out: []u16, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!void {
    const data = r.src.slice(r.offsets.get(k), r.counts.get(k)) catch unreachable; // checked in open
    const d = try ljpeg.Decoder.initSubsampled(data, diag);
    if (d.frame.width != r.tile[0] or d.frame.height != r.tile[1] or d.frame.sampling != sampling) {
        return unsupported(diag, "arw small raw's tiles differ", r.offsets.get(k));
    }
    const picture: ycc.Picture = .{ .width = r.width, .height = r.height, .sampling = d.frame.sampling, .pixels = out };
    const left = k % r.across() * r.tile[0];
    const top = k / r.across() * r.tile[1];
    const line = d.unitLineLen();
    // Two lines of units, in the room of a tile's sites: no camera's tiles are a few rows high.
    if (scratch.len < 2 * line) return unsupported(diag, "arw small raw's tiles too low", r.tile[1]);
    var row = scratch[0..line];
    var up = scratch[line..][0..line];
    var it = d.units(.place);
    const rows = d.frame.sampling.rows();
    for (0..r.tile[1] / rows) |y| {
        try it.next(row, up, diag);
        picture.put(row, left, top + y * rows);
        std.mem.swap([]u16, &row, &up);
    }
}

/// Brightness and colours to red, green and blue: JPEG's own, the colours' zero at half of 15 bits.
const Colours = struct {
    pub inline fn rgb(_: Colours, brightness: u16, first: u16, second: u16) [3]u16 {
        const y: f32 = @floatFromInt(brightness);
        const cb = @as(f32, @floatFromInt(first)) - 16384;
        const cr = @as(f32, @floatFromInt(second)) - 16384;
        return .{ whole(y + 1.402 * cr), whole(y - 0.344136 * cb - 0.714136 * cr), whole(y + 1.772 * cb) };
    }

    inline fn whole(v: f32) u16 {
        return @intFromFloat(std.math.clamp(v, 0, 65535) + 0.5);
    }
};

/// Decodes tile `k` into its place in `out`: four components, the quad's sites row by row.
fn decodeTile(r: Raw, k: usize, scratch: []u16, out: []u16, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!void {
    const data = r.src.slice(r.offsets.get(k), r.counts.get(k)) catch unreachable; // checked in open
    const d = try ljpeg.Decoder.init(data, diag);
    const tw: usize = r.tile[0];
    const th: usize = r.tile[1];
    if (d.frame.components != 4 or @as(usize, d.frame.width) * 2 != tw or @as(usize, d.frame.height) * 2 != th) {
        return unsupported(diag, "arw tile not of 2×2 quads", r.offsets.get(k));
    }
    try d.decode(scratch, diag);
    const left = k % r.across() * tw;
    const top = k / r.across() * th;
    const w = @min(tw, r.width - left); // tiles may overhang
    const h = @min(th, r.height - top);
    for (0..h) |y| {
        const line = scratch[y / 2 * tw * 2 ..][0 .. tw * 2];
        const row = out[(top + y) * r.width + left ..][0..w];
        const in = line[y % 2 * 2 ..];
        for (0..w / 2) |q| {
            row[q * 2] = in[q * 4];
            row[q * 2 + 1] = in[q * 4 + 1];
        }
        if (w % 2 == 1) row[w - 1] = in[w / 2 * 4];
    }
}

/// What the ciphered part says; null where it says nothing. Levels in 14 bits, colours in the
/// order red, green on red rows, green on blue rows, blue.
pub const Private = struct {
    black: ?[4]u32 = null,
    wb: ?[4]u32 = null,
    /// Red, green, blue under each of the camera's lights, by `WhitePreset`.
    presets: [SensorImage.white_preset_count]?[3]u32 = @splat(null),
    /// The picture the camera meant: left, top, right, bottom.
    crop: ?[4]u32 = null,
};

/// Longest ciphered part read; the cameras' are up to 57 KB.
const max_private = 1 << 16;

/// The tags of the camera's own white balances, by `WhitePreset`: current bodies, the oldest.
const preset_tags = [2][SensorImage.white_preset_count]u16{
    .{ 0x7820, 0x7821, 0x7825, 0x7822, 0x7826, 0x7823 },
    .{ 0x7480, 0x7481, 0x7485, 0x7482, 0x7486, 0x7483 },
};

/// Reads the ciphered part of the ARW whose metadata is `m`; empty when there is none.
pub fn private(m: Metadata) Private {
    const none: Private = .{};
    const at = m.ifd0.bytes(tag.private, 4) orelse return none;
    if (at.len != 4) return none;
    const start = std.mem.readInt(u32, at[0..4], m.tiff.endian);
    if (isA100(m)) return minolta(m.tiff.src, start);
    const p = m.tiff.ifd(start, null) catch return none;
    const offset = p.int(tag.private_offset) orelse return none;
    const length = p.int(tag.private_length) orelse return none;
    const key = p.bytes(tag.private_key, 4) orelse return none;
    if (key.len != 4) return none;
    const n = @min(length, max_private) & ~@as(u64, 3);
    const data = m.tiff.src.slice(offset, n) catch return none;
    var buf: [max_private]u8 = undefined;
    const plain = buf[0..data.len];
    decipher(data, std.mem.readInt(u32, key[0..4], m.tiff.endian), plain);
    // An IFD whose offsets count from the file's start.
    const table: Table = .{ .bytes = plain, .base = offset, .endian = m.tiff.endian };
    var out: Private = .{
        .black = table.ints(4, tag.black) orelse fromGrbg(table.ints(4, tag.black_grbg)),
        .wb = table.ints(4, tag.wb_rggb) orelse fromGrbg(table.ints(4, tag.wb_grbg)),
        .crop = table.ints(4, tag.crop),
    };
    for (&out.presets, 0..) |*o, k| o.* = table.ints(3, preset_tags[0][k]) orelse table.ints(3, preset_tags[1][k]);
    return out;
}

/// The R1's order: green, red, blue, green.
fn fromGrbg(v: ?[4]u32) ?[4]u32 {
    const g = v orelse return null;
    return .{ g[1], g[0], g[3], g[2] };
}

/// The A100's private data is a Minolta one: blocks of a name, a length and that many bytes,
/// little-endian here. Only its white balance is read.
fn minolta(src: ByteSource, start: u64) Private {
    const head = src.slice(start, 4) catch return .{};
    if (!std.mem.eql(u8, head, "\x00MRI")) return .{};
    const size = src.int(u32, start + 4, .little) catch return .{};
    var at = start + 8;
    const end = at + size;
    for (0..16) |_| {
        if (at >= end) break;
        const name = src.slice(at, 4) catch break;
        const length = src.int(u32, at + 4, .little) catch break;
        if (std.mem.eql(u8, name, "\x00WBG")) {
            // Four scales, then red, green, green, blue.
            var wb: [4]u32 = undefined;
            for (&wb, 0..) |*o, k| o.* = src.int(u16, at + 12 + k * 2, .little) catch return .{};
            return .{ .wb = wb };
        }
        at += 8 + @as(u64, length);
    }
    return .{};
}

/// The deciphered IFD: only arrays of whole numbers are read.
const Table = struct {
    bytes: []const u8,
    base: u64,
    endian: std.builtin.Endian,

    /// The `n` (more than two) SHORT, SSHORT or LONG values of `wanted`, none negative.
    fn ints(t: Table, comptime n: usize, wanted: u16) ?[n]u32 {
        comptime std.debug.assert(n > 2); // fewer would be inside the entry
        if (t.bytes.len < 2) return null;
        const count = std.mem.readInt(u16, t.bytes[0..2], t.endian);
        for (0..count) |k| {
            const at = 2 + k * 12;
            if (at + 12 > t.bytes.len) return null;
            const e = t.bytes[at..][0..12];
            if (std.mem.readInt(u16, e[0..2], t.endian) != wanted) continue;
            const kind = std.mem.readInt(u16, e[2..4], t.endian);
            const size: usize = switch (kind) {
                3, 8 => 2,
                4 => 4,
                else => return null,
            };
            if (std.mem.readInt(u32, e[4..8], t.endian) != n) return null;
            const from = std.math.sub(u64, std.mem.readInt(u32, e[8..12], t.endian), t.base) catch return null;
            if (from + n * size > t.bytes.len) return null;
            var out: [n]u32 = undefined;
            for (&out, 0..) |*o, i| {
                const b = t.bytes[@intCast(from + i * size)..];
                o.* = if (size == 4) std.mem.readInt(u32, b[0..4], t.endian) else std.mem.readInt(u16, b[0..2], t.endian);
                if (kind == 8 and o.* > 0x7FFF) return null;
            }
            return out;
        }
        return null;
    }
};

/// What developing the samples needs, at the depth of their layout.
pub const Levels = struct {
    /// Red, green on red rows, green on blue rows, blue.
    black: [4]u32,
    white: u32,
    /// The as-shot multipliers of red, green and blue; null when the file does not say.
    wb: ?[3]f64 = null,
    presets: [SensorImage.white_preset_count]?[3]f64 = @splat(null),
    /// What a small raw's red and blue were multiplied by, green 1.
    balance: ?[3]f64 = null,
};

/// Black in the small raws.
const small_black = 1024;

/// The black of the bodies that do not state one, in 14 bits.
const usual_black = 512;

pub fn levels(r: Raw, p: Private) Levels {
    var out: Levels = .{ .black = @splat(usual_black), .white = 0x3FFF };
    if (r.ifd) |ifd| if (four(ifd, tag.black)) |b| {
        out.black = b;
    } else if (p.black) |b| {
        out.black = b;
    };
    switch (r.layout) {
        // A clipped site reads 16372 or a little around it, the curve's steps being wide there.
        .blocks => out.white = 16300,
        .packed12 => {
            for (&out.black) |*b| b.* = (b.* +| 2) / 4;
            out.white = 0xFFF;
        },
        // The camera has taken the black away already, whatever it states.
        .columns => {
            out.black = @splat(0);
            out.white = 0xFFF;
        },
        .plain16, .tiles => {},
        // A bit more to count with, green one for one, and as many above black.
        // A black not below white stays, to be refused.
        .small => if (out.black[0] < out.white) {
            out.white = out.white - out.black[0] + small_black;
            out.black = @splat(small_black);
        },
    }
    const wb = (if (r.ifd) |ifd| four(ifd, tag.wb_rggb) else null) orelse p.wb;
    if (wb) |v| out.wb = multipliers(.{ v[0], v[1], v[3] });
    if (r.layout == .small) if (out.wb) |v| {
        out.balance = .{ v[0] / v[1], 1, v[2] / v[1] };
    };
    for (&out.presets, p.presets) |*o, preset| if (preset) |v| {
        o.* = multipliers(v);
    };
    return out;
}

/// The stops the file itself asks to open the photo by, mostly 0: under 0 at the sensitivities
/// the camera makes by exposing more. Null for the bodies that do not write it, or a value out of reason.
pub fn brightnessStops(r: Raw) ?f64 {
    const v = (r.ifd orelse return null).int(tag.brightness) orelse return null;
    if (v < 32 or v > 512) return null;
    return std.math.log2(@as(f64, @floatFromInt(v)) / 128);
}

fn four(ifd: Tiff.Ifd, t: u16) ?[4]u32 {
    const v = ifd.ints(t, 4) orelse return null;
    if (v.len() != 4) return null;
    var out: [4]u32 = undefined;
    for (&out, 0..) |*o, k| o.* = std.math.cast(u32, v.get(k)) orelse return null;
    return out;
}

fn multipliers(v: [3]u32) ?[3]f64 {
    var out: [3]f64 = undefined;
    for (&out, v) |*o, x| {
        if (x == 0) return null;
        o.* = @floatFromInt(x);
    }
    return out;
}

/// The photosites to use and the picture the camera meant.
pub const Areas = struct {
    active: Rect,
    crop: Rect,
    /// The picture before an aspect ratio set in the camera cut it.
    full: Rect,
};

pub fn areas(m: Metadata, r: Raw, p: Private) Areas {
    const T = Tiff.tag;
    const sensor: Rect = .sized(r.width, r.height);
    const stated: ?Rect = if (r.ifd) |ifd| stated: {
        if (pair(ifd, T.default_crop_origin)) |o| if (pair(ifd, T.default_crop_size)) |s| {
            break :stated .{ .x = o[0], .y = o[1], .width = s[0], .height = s[1] };
        };
        const c = p.crop orelse break :stated null;
        if (c[2] <= c[0] or c[3] <= c[1]) break :stated null;
        break :stated .{ .x = c[0], .y = c[1], .width = c[2] - c[0], .height = c[3] - c[1] };
    } else a100_crop;
    var crop = stated orelse return .{ .active = sensor, .crop = sensor, .full = sensor };
    if (crop.isEmpty() or !sensor.contains(crop)) return .{ .active = sensor, .crop = sensor, .full = sensor };
    // Beyond the picture a margin as wide as the one before it; past that the columns are
    // padding (copies, or nothing at all).
    const active: Rect = .sized(
        @min(r.width, crop.x + crop.width + crop.x),
        @min(r.height, crop.y + crop.height + crop.y),
    );
    const full = crop;
    // Another aspect ratio set in the camera: one side shorter, in the middle.
    if (m.exif.exif_ifd) |x| {
        const w = x.int(Exif.tag.pixel_x_dimension) orelse 0;
        const h = x.int(Exif.tag.pixel_y_dimension) orelse 0;
        if (w == crop.width and h < crop.height and h > crop.height / 2) {
            crop.y += @intCast((crop.height - h) / 4 * 2);
            crop.height = @intCast(h);
        } else if (h == crop.height and w < crop.width and w > crop.width / 2) {
            crop.x += @intCast((crop.width - w) / 4 * 2);
            crop.width = @intCast(w);
        }
    }
    return .{ .active = active, .crop = crop, .full = full };
}

fn pair(ifd: Tiff.Ifd, t: u16) ?[2]u32 {
    const v = ifd.reals(t, 2) orelse return null;
    if (v.len() != 2) return null;
    var out: [2]u32 = undefined;
    for (&out, 0..) |*o, k| {
        const x = v.get(k);
        if (!(x >= 0 and x <= limits.max_dimension)) return null;
        o.* = @intFromFloat(@round(x));
    }
    return out;
}

/// Most knots of a lens table.
const max_knots = 16;

/// The lens correction in the raw IFD: how much a point moves, from the centre of the whole
/// picture `full` to its corner, when the camera corrected its own JPEG. The light falloff the
/// file also describes is not here: the samples come with it undone (measured on the cameras'
/// JPEGs), and so do Adobe's DNGs of these files.
pub fn lens(ifd: Tiff.Ifd, full: Rect, crop: Rect) SensorImage.Lens {
    if (!used(ifd, tag.distortion_setting) or full.isEmpty() or crop.isEmpty()) return .{};
    const k = knots(ifd, tag.distortion) orelse return .{};
    // A point at radius r of the corrected picture is at r·(1 + d / 2^14) in the recorded.
    var d: [max_knots]f64 = undefined;
    for (d[0..k.len], k.values[0..k.len]) |*o, v| o.* = 1 + @as(f64, @floatFromInt(v)) / 16384;
    // Radius 1 of the table is the whole picture's corner; of `Lens`, the crop's.
    const unit = diagonal(crop) / diagonal(full);
    const short = @as(f64, @floatFromInt(@min(crop.width, crop.height))) / diagonal(crop);
    const out: SensorImage.Lens = .{ .distortion = radial.fit(.{ .values = d[0..k.len], .unit = unit }, short) };
    return if (out.valid()) out else .{};
}

fn diagonal(r: Rect) f64 {
    return std.math.hypot(@as(f64, @floatFromInt(r.width)), @as(f64, @floatFromInt(r.height)));
}

/// Whether the setting `t` is on: 0 is off, 255 and 511 no lens that says.
fn used(ifd: Tiff.Ifd, t: u16) bool {
    const v = ifd.int(t) orelse return false;
    return v & 0xFF != 0 and v & 0xFF != 0xFF;
}

const Knots = struct { len: usize, values: [max_knots]i32 };

/// A lens table: how many knots, then their values.
fn knots(ifd: Tiff.Ifd, t: u16) ?Knots {
    const v = ifd.reals(t, 1 + max_knots) orelse return null;
    const n = v.get(0);
    if (!(n >= 4 and n <= max_knots) or @as(f64, @floatFromInt(v.len())) <= n) return null;
    var out: Knots = .{ .len = @intFromFloat(n), .values = @splat(0) };
    for (out.values[0..out.len], 1..) |*o, k| {
        const x = v.get(k);
        if (!(@abs(x) <= 32768)) return null;
        o.* = @intFromFloat(x);
    }
    return out;
}

/// Undoes (or makes: it is its own inverse) Sony's cipher: a stream of words grown from `key`,
/// each XORed with one of the data. Both the same length, a multiple of four.
pub fn decipher(in: []const u8, key: u32, out: []u8) void {
    std.debug.assert(in.len == out.len and in.len % 4 == 0);
    var pad: [128]u32 = undefined;
    var k = key;
    for (pad[0..4]) |*p| {
        k = k *% 48828125 +% 1;
        p.* = k;
    }
    pad[3] = pad[3] << 1 | (pad[0] ^ pad[2]) >> 31;
    for (4..127) |i| pad[i] = (pad[i - 4] ^ pad[i - 2]) << 1 | (pad[i - 3] ^ pad[i - 1]) >> 31;
    pad[127] = 0;
    for (0..in.len / 4) |i| {
        const p = i + 127;
        pad[p & 127] = pad[(p + 1) & 127] ^ pad[(p + 65) & 127];
        std.mem.writeInt(u32, out[i * 4 ..][0..4], std.mem.readInt(u32, in[i * 4 ..][0..4], .big) ^ pad[p & 127], .big);
    }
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
    _ = @import("tests/sony_test.zig");
}
