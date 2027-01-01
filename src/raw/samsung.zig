//! Samsung SRW sensor data. A TIFF whose third SubIFD holds the samples, in one of four ways told
//! by its compression:
//! - 32769: 16-bit little-endian words, or 12 bits each packed;
//! - 32770 without a list of rows: 12 bits packed;
//! - 32770 with one: rows found through a list of their places, sixteen samples at a time, each told from
//!   the one before or above by a difference of as many bits as the block says;
//! - 32772: Huffman-coded differences from two columns before (`pairs`);
//! - 32773: blocks of sixteen told from the left or from above along seven directions, with or
//!   without loss (NX1, NX500).
//! Borders, black and white balance are in the maker note, some of it with a key added.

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
const radial = @import("radial.zig");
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

/// Tags of Samsung's maker note.
pub const tag = struct {
    /// The sensor, then the photosites with light: left, top, right, bottom (excluded).
    pub const lens: u16 = 0xA003;
    pub const areas: u16 = 0xA010;
    pub const smart_range: u16 = 0xA012;
    pub const key: u16 = 0xA020;
    pub const white_balance: u16 = 0xA021;
    pub const black: u16 = 0xA028;
    /// The lens's distortion, and the one the camera corrected (zeros when it did not).
    pub const distortion: u16 = 0xA050;
    pub const corrected: u16 = 0xA057;
};

comptime {
    Tiff.expectUniqueTags(tag);
}

/// In the raw IFD: where the list of the rows' places is.
const row_places: u16 = 0xA010;

const codes = struct {
    const plain = 32769;
    const rows = 32770;
    const huffman = 32772;
    const blocks = 32773;
};

/// How the samples are laid.
pub const Layout = enum {
    /// 16-bit little-endian words.
    words,
    /// 12 bits each, the first in the low bits, or (`high_first`) in the high ones.
    packed12,
    rows,
    huffman,
    blocks,
};

/// Whether the file is an SRW: a TIFF of Samsung's with an IFD of sensor data in its own ways.
pub fn isSrw(m: Metadata) bool {
    const make = m.exif.make orelse return false;
    return m.tiff.kind == .tiff and !m.tiff.big and std.ascii.startsWithIgnoreCase(make, "samsung") and rawIfd(m) != null;
}

fn rawIfd(m: Metadata) ?Tiff.Ifd {
    const subs = m.ifd0.ints(Tiff.tag.sub_ifds, 8) orelse return null;
    for (0..subs.len()) |k| {
        const ifd = m.tiff.ifd(subs.get(k), null) catch continue;
        switch (ifd.int(Tiff.tag.compression) orelse continue) {
            codes.plain, codes.rows, codes.huffman, codes.blocks => return ifd,
            else => {},
        }
    }
    return null;
}

/// The samples' place and layout, checked: sizes within limits, data within the file.
pub const Raw = struct {
    width: u32,
    height: u32,
    /// 12 or 14.
    bits: u4,
    layout: Layout,
    high_first: bool = false,
    cfa: Cfa,
    data: []const u8,
    /// `rows`: where each starts, a little-endian 32-bit word from the start of `data`.
    places: []const u8 = &.{},
};

/// Finds and checks the sensor data of the file whose metadata is `m`.
pub fn open(m: Metadata, diag: ?*Diagnostic) Error!Raw {
    const T = Tiff.tag;
    const src = m.tiff.src;
    const ifd = rawIfd(m) orelse return unsupported(diag, "srw without a raw ifd", null);
    const width = ifd.int(T.image_width) orelse return invalid(diag, "no image width", null);
    const height = ifd.int(T.image_length) orelse return invalid(diag, "no image length", null);
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension or width * height > limits.max_pixels) {
        Diagnostic.set(diag, .{ .reason = "sensor size out of limits", .value = width *| height, .expected = limits.max_pixels });
        return error.InvalidData;
    }
    const bits = ifd.int(T.bits_per_sample) orelse 0;
    if (bits != 12 and bits != 14) return unsupported(diag, "srw bits per sample not 12 or 14", bits);
    const offset = ifd.int(T.strip_offsets) orelse return invalid(diag, "srw without its strip", null);
    const count = ifd.int(T.strip_byte_counts) orelse return invalid(diag, "srw without its strip", null);
    const data = src.slice(offset, count) catch return invalid(diag, "sensor data outside the file", offset);
    const b = ifd.bytes(T.cfa_pattern, 4) orelse return unsupported(diag, "srw without a colour filter pattern", null);
    var cfa: Cfa = .{ .width = 2, .height = 2, .colors = @splat(0) };
    if (b.len != 4) return unsupported(diag, "srw colour filter pattern not bayer", b.len);
    @memcpy(cfa.colors[0..4], b);
    if (!cfa.isBayer()) return unsupported(diag, "srw colour filter pattern not bayer", null);
    const known = geometryOf(width, height);
    if (known) |g| if (g.cfa) |real| {
        cfa = real;
    };

    var r: Raw = .{
        .width = @intCast(width),
        .height = @intCast(height),
        .bits = @intCast(bits),
        .layout = undefined,
        .high_first = if (known) |g| g.high_first else false,
        .cfa = cfa,
        .data = data,
    };
    switch (ifd.int(T.compression) orelse 0) {
        codes.plain => r.layout = if (count == width * height * 2)
            .words
        else if (bits == 12 and width % 2 == 0 and count == width * height / 2 * 3)
            .packed12
        else
            return unsupported(diag, "srw packing not known", count),
        codes.rows => if (ifd.int(row_places)) |at| {
            r.layout = .rows;
            r.places = src.slice(at, height * 4) catch return invalid(diag, "srw without the places of its rows", at);
        } else if (bits == 12 and width % 2 == 0 and count >= width * height / 2 * 3) {
            r.layout = .packed12;
        } else return unsupported(diag, "srw packing not known", count),
        codes.huffman => r.layout = .huffman,
        codes.blocks => {
            if (width % 16 != 0) return unsupported(diag, "srw width not whole blocks", width);
            r.layout = .blocks;
        },
        else => unreachable, // rawIfd takes no other
    }
    // Half a bit a sample at least: nothing is allocated for a file that cannot hold its image.
    if (data.len < width * height / 16) return invalid(diag, "sensor data too short for its size", offset);
    return r;
}

/// Decodes the samples of `r`, over `io`'s threads where rows stand alone. They come from
/// `pixels`; the caller owns the result.
pub fn decode(gpa: Allocator, pixels: Allocator, io: std.Io, r: Raw, diag: ?*Diagnostic) Error!SensorImage {
    const image: SensorImage = .{
        .width = r.width,
        .height = r.height,
        .cfa = r.cfa,
        .pixels = try pixels.alloc(u16, @as(usize, r.width) * r.height),
    };
    errdefer pixels.free(image.pixels);
    switch (r.layout) {
        .words, .packed12 => {
            const job: Rows = .{ .raw = &r, .out = image.pixels };
            try core.parallel.forRange(io, r.height, rows_per_task, &job, Rows.run);
        },
        .rows => {
            const lines = try gpa.alloc(u16, 3 * std.mem.alignForward(usize, r.width, 16));
            defer gpa.free(lines);
            decodeRows(r, lines, image.pixels) catch return corrupt(diag);
        },
        .huffman => {
            const table = try gpa.create(pairs.Table);
            defer gpa.destroy(table);
            fixedTable(table);
            pairs.decode(table, r.data, r.width, r.bits, image.pixels) catch return corrupt(diag);
        },
        .blocks => decodeBlocks(r, image.pixels) catch return corrupt(diag),
    }
    return image;
}

fn corrupt(diag: ?*Diagnostic) error{InvalidData} {
    return invalid(diag, "compressed sensor data corrupt", null);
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
            switch (job.raw.layout) {
                .words => for (out, 0..) |*o, k| {
                    o.* = std.mem.readInt(u16, in[k * 2 ..][0..2], .little);
                },
                .packed12 => for (0..w / 2) |k| {
                    const v = std.mem.readInt(u24, in[k * 3 ..][0..3], if (job.raw.high_first) .big else .little);
                    out[k * 2 + @intFromBool(job.raw.high_first)] = @intCast(v & 0xFFF);
                    out[k * 2 + @intFromBool(!job.raw.high_first)] = @intCast(v >> 12);
                },
                else => unreachable,
            }
        }
    }
};

/// The codes of `huffman`: bits of each, bits of the difference; in the order of their values.
const fixed_codes = [_][2]u5{
    .{ 3, 4 },  .{ 3, 7 },  .{ 2, 6 },   .{ 2, 5 },   .{ 4, 3 }, .{ 6, 0 }, .{ 7, 9 },
    .{ 8, 10 }, .{ 9, 11 }, .{ 10, 12 }, .{ 10, 13 }, .{ 5, 1 }, .{ 4, 8 }, .{ 4, 2 },
};

fn fixedTable(t: *pairs.Table) void {
    t.* = .{};
    // Counted in the longest code's units.
    var at: u32 = 0;
    for (fixed_codes) |c| {
        const free = t.add(at >> @intCast(10 - c[0]), c[0], c[1]);
        std.debug.assert(free);
        at += @as(u32, 1) << @intCast(10 - c[0]);
    }
    std.debug.assert(at == 1 << 10);
}

/// Bits from the high end of little-endian 32-bit words.
const Words = struct {
    data: []const u8,
    /// Next word's place.
    pos: usize = 0,
    cache: u64 = 0,
    fill: u7 = 0,
    /// Words read past the end, as zeros.
    missing: u32 = 0,

    /// `n` bits, 0 to 16.
    inline fn read(r: *Words, n: u5) u32 {
        if (r.fill < n) {
            const word: u32 = if (r.pos + 4 <= r.data.len) std.mem.readInt(u32, r.data[r.pos..][0..4], .little) else blk: {
                r.missing +|= 1;
                break :blk 0;
            };
            r.pos += 4;
            r.cache = r.cache << 32 | word;
            r.fill += 32;
        }
        r.fill -= @intCast(n);
        return @intCast(r.cache >> @intCast(r.fill) & ((@as(u64, 1) << n) - 1));
    }

    fn overrun(r: Words) bool {
        return @as(u64, r.missing) * 32 > r.fill;
    }
};

/// `n` bits of `v` as a signed number.
inline fn signed(v: u32, n: u5) i32 {
    if (n == 0) return 0;
    const s: i32 = @intCast(v);
    return if (v >> (n - 1) != 0) s - (@as(i32, 1) << n) else s;
}

/// Bits of a difference, changed by what the block says; more than 16 is corrupt.
inline fn sized(n: i32) error{Corrupt}!u8 {
    return if (n >= 0 and n <= 16) @intCast(n) else error.Corrupt;
}

/// `lines` holds the last three rows, in whole blocks: the picture's may end within one.
fn decodeRows(r: Raw, lines: []u16, out: []u16) error{Corrupt}!void {
    const w: usize = r.width;
    const whole = lines.len / 3;
    const top = (@as(i32, 1) << r.bits) - 1;
    for (0..r.height) |y| {
        const at = std.mem.readInt(u32, r.places[y * 4 ..][0..4], .little);
        if (at > r.data.len) return error.Corrupt;
        var bits: Words = .{ .data = r.data[at..] };
        const line = lines[y % 3 * whole ..][0..whole];
        // Greens swap columns from a row to the next: an odd column's colour is two rows above.
        const above = [2][]const u16{ lines[(y + 2) % 3 * whole ..][0..whole], lines[(y + 1) % 3 * whole ..][0..whole] };
        // Bits of the differences: two for each half of the even columns, then of the odd ones.
        var len: [4]u8 = @splat(if (y < 2) 7 else 4);
        var x: usize = 0;
        while (x < whole) : (x += 16) {
            const upwards = bits.read(1) != 0;
            if (upwards and y < 2) return error.Corrupt;
            var op: [4]u32 = undefined;
            for (&op) |*o| o.* = bits.read(2);
            for (op, &len) |o, *l| l.* = switch (o) {
                3 => @intCast(bits.read(4)),
                2 => try sized(@as(i32, l.*) - 1),
                1 => try sized(@as(i32, l.*) + 1),
                else => l.*,
            };
            for ([2]usize{ 0, 1 }) |odd| for (0..8) |k| {
                const c = x + k * 2 + odd;
                const n = len[odd * 2 + k / 4];
                const p: i32 = if (upwards) above[odd][c] else if (x != 0) line[x + odd - 2] else 128;
                const v = p + signed(bits.read(@intCast(n)), @intCast(n));
                if (v < 0 or v > top) return error.Corrupt;
                line[c] = @intCast(v);
            };
        }
        if (bits.overrun()) return error.Corrupt;
        @memcpy(out[y * w ..][0..w], line[0..w]);
    }
    // Written with the greens of each pair of rows side by side.
    var y: usize = 0;
    while (y + 1 < r.height) : (y += 2) {
        var x: usize = 0;
        while (x + 1 < w) : (x += 2) std.mem.swap(u16, &out[y * w + x + 1], &out[(y + 1) * w + x]);
    }
}

fn decodeBlocks(r: Raw, out: []u16) error{Corrupt}!void {
    const w: usize = r.width;
    const top = (@as(i32, 1) << r.bits) - 1;
    if (r.data.len < head_len) return error.Corrupt;
    const options = r.data[9];
    const start: i32 = std.mem.readInt(u16, r.data[12..14], .little);
    if (start > top) return error.Corrupt;
    var pos: usize = head_len;
    // Kept from block to block when it says so.
    var len: [4]u8 = @splat(0);
    for (0..r.height) |y| {
        pos = std.mem.alignForward(usize, pos, 16);
        if (pos >= r.data.len) return error.Corrupt;
        var bits: Words = .{ .data = r.data[pos..] };
        var scale: i32 = 0;
        var from: u32 = 7;
        // The last two sizes of each colour's differences: red, green, blue.
        var last: [3][2]u8 = @splat(@splat(if (y < 2) 7 else 4));
        var x: usize = 0;
        while (x < w) : (x += 16) {
            if (options & 4 == 0 and x % 64 == 0) {
                const i = bits.read(2);
                scale = if (i < 3) scale + ([3]i32{ 0, -2, 2 })[i] else @intCast(bits.read(12));
                if (scale < 0 or scale > 4095) return error.Corrupt;
            }
            if (options & 2 != 0) {
                from = 7 - 4 * bits.read(1);
            } else if (bits.read(1) == 0) from = bits.read(3);
            if (options & 1 != 0 or bits.read(1) == 0) {
                var op: [4]u32 = undefined;
                for (&op) |*o| o.* = bits.read(2);
                for (op, &len, 0..) |o, *l, c| {
                    const i = (y % 2 << 1 | c % 2) % 3;
                    l.* = switch (o) {
                        0 => last[i][0],
                        1 => try sized(@as(i32, last[i][0]) + 1),
                        2 => try sized(@as(i32, last[i][0]) - 1),
                        else => @intCast(bits.read(4)),
                    };
                    last[i] = .{ last[i][1], l.* };
                }
            }
            for (0..16) |c| {
                const col = x + (((c & 7) << 1) ^ (c >> 3) ^ (y & 1));
                const p: i32 = if (from == 7 or y < 2)
                    (if (x != 0) out[y * w + x - 2 + col % 2] else start)
                else blk: {
                    // Greens are above on the row before, a column aside; red and blue two rows before.
                    const green = col % 2 == y % 2;
                    const row = if (green) y - 1 else y - 2;
                    const aside: i64 = if (!green) 0 else if (y % 2 == 1) -1 else 1;
                    const at = @as(i64, @intCast(col)) + aside;
                    // The first is never right of the second.
                    if (at + near[from][0] < 0 or at + near[from][1] >= w) return error.Corrupt;
                    const above = out[row * w ..][0..w];
                    break :blk (@as(i32, above[@intCast(at + near[from][0])]) + above[@intCast(at + near[from][1])] + 1) >> 1;
                };
                const n = len[c >> 2];
                const d = signed(bits.read(@intCast(n)), @intCast(n));
                const v = p + d * (scale * 2 + 1) + scale;
                // With loss, a clipped sample may come out a little past the top.
                if (scale == 0 and (v < 0 or v > top)) return error.Corrupt;
                out[y * w + col] = @intCast(std.math.clamp(v, 0, top));
            }
        }
        if (bits.overrun()) return error.Corrupt;
        pos += bits.pos;
    }
}

/// Bytes before the first row of `blocks`.
const head_len = 14;

/// The two columns, from the sample's, whose mean tells it, for each direction.
const near = [7][2]i64{ .{ -4, -4 }, .{ -2, -2 }, .{ -2, 0 }, .{ 0, 0 }, .{ 0, 2 }, .{ 2, 2 }, .{ 4, 4 } };

/// The picture and the photosites it may borrow from.
pub const Areas = struct { active: Rect, crop: Rect };

/// By sensor size, as Adobe's DNG Converter has them; the pattern too where files state a wrong one, and
/// whether packed samples start from the high bits, which no field tells.
const Geometry = struct { size: [2]u32, active: Rect, crop: Rect, cfa: ?Cfa = null, high_first: bool = false };

const geometries = [_]Geometry{
    .{ .size = .{ 3688, 2780 }, .active = .{ .x = 0, .y = 2, .width = 3682, .height = 2760 }, .crop = .{ .x = 16, .y = 18, .width = 3648, .height = 2736 } },
    .{ .size = .{ 3728, 2781 }, .active = .{ .x = 0, .y = 2, .width = 3718, .height = 2778 }, .crop = .{ .x = 36, .y = 22, .width = 3648, .height = 2736 } },
    .{ .size = .{ 4176, 3058 }, .active = .{ .x = 0, .y = 0, .width = 4070, .height = 3046 }, .crop = .{ .x = 44, .y = 34, .width = 4000, .height = 3000 } },
    .{ .size = .{ 4704, 3124 }, .active = .{ .x = 8, .y = 2, .width = 4686, .height = 3122 }, .crop = .{ .x = 20, .y = 12, .width = 4592, .height = 3056 }, .high_first = true },
    .{ .size = .{ 5536, 3714 }, .active = .{ .x = 0, .y = 0, .width = 5536, .height = 3696 }, .crop = .{ .x = 52, .y = 28, .width = 5472, .height = 3648 }, .cfa = .bayer("GRBG") },
    .{ .size = .{ 5546, 3714 }, .active = .{ .x = 0, .y = 0, .width = 5546, .height = 3696 }, .crop = .{ .x = 52, .y = 28, .width = 5472, .height = 3648 }, .cfa = .bayer("GRBG") },
    .{ .size = .{ 5600, 3714 }, .active = .{ .x = 64, .y = 18, .width = 5504, .height = 3672 }, .crop = .{ .x = 96, .y = 42, .width = 5472, .height = 3648 }, .cfa = .bayer("GRBG") },
    .{ .size = .{ 5632, 3720 }, .active = .{ .x = 46, .y = 2, .width = 5528, .height = 3670 }, .crop = .{ .x = 81, .y = 17, .width = 5472, .height = 3648 } },
    .{ .size = .{ 5664, 3710 }, .active = .{ .x = 120, .y = 28, .width = 5496, .height = 3672 }, .crop = .{ .x = 132, .y = 40, .width = 5472, .height = 3648 }, .cfa = .bayer("RGGB") },
    .{ .size = .{ 6496, 4336 }, .active = .{ .x = 0, .y = 0, .width = 6480, .height = 4320 }, .crop = .{ .x = 0, .y = 0, .width = 6480, .height = 4320 } },
};

fn geometryOf(width: u64, height: u64) ?Geometry {
    return for (geometries) |g| {
        if (g.size[0] == width and g.size[1] == height) break g;
    } else null;
}

pub fn areas(note: ?Tiff.Ifd, r: Raw) Areas {
    if (geometryOf(r.width, r.height)) |g| return .{ .active = g.active, .crop = g.crop };
    const sensor: Rect = .sized(r.width, r.height);
    const none: Areas = .{ .active = sensor, .crop = sensor };
    const n = note orelse return none;
    const v = n.ints(tag.areas, 8) orelse return none;
    if (v.len() != 8) return none;
    var c: [4]u32 = undefined;
    for (&c, 4..) |*o, k| o.* = std.math.cast(u32, v.get(k)) orelse return none;
    if (c[2] <= c[0] or c[3] <= c[1] or c[2] > r.width or c[3] > r.height) return none;
    const lit: Rect = .{ .x = c[0], .y = c[1], .width = c[2] - c[0], .height = c[3] - c[1] };
    return .{ .active = lit, .crop = lit };
}

/// What developing the samples needs; null where the file does not say.
pub const Levels = struct {
    /// Red, green on red rows, green on blue rows, blue.
    black: ?[4]u32 = null,
    /// The multipliers of red, green and blue.
    wb: ?[3]f64 = null,
    /// Taken a stop darker than asked, to save the highlights (Smart Range).
    saved_highlights: bool = false,
};

pub fn levels(note: ?Tiff.Ifd) Levels {
    const n = note orelse return .{};
    var out: Levels = .{};
    if (keyed(n, tag.black)) |b| out.black = b;
    if (keyed(n, tag.white_balance)) |v| {
        var wb: [4]f64 = undefined;
        for (&wb, v) |*o, x| {
            if (x == 0 or x >= 1 << 20) return out;
            o.* = @floatFromInt(x);
        }
        out.wb = .{ wb[0], (wb[1] + wb[2]) / 2, wb[3] };
    }
    out.saved_highlights = n.int(tag.smart_range) == 1;
    return out;
}

/// Four values, the first of the key's taken off each.
fn keyed(n: Tiff.Ifd, t: u16) ?[4]u32 {
    const key = n.ints(tag.key, 11) orelse return null;
    const v = n.ints(t, 4) orelse return null;
    if (key.len() != 11 or v.len() != 4) return null;
    var out: [4]u32 = undefined;
    for (&out, 0..) |*o, k| o.* = std.math.cast(u32, std.math.sub(u64, v.get(k), key.get(k)) catch return null) orelse return null;
    return out;
}

/// The lens's distortion, when the camera corrected it: a point at r pixels from the centre is
/// recorded at r·(1 + a·r² + b·r⁴). Numbers in pairs, a value and its power of ten: one, a, b, zero.
/// Checked on the cameras' own JPEGs. The NX1 and NX500 correct theirs without saying it here.
pub fn lens(note: ?Tiff.Ifd, crop: Rect) SensorImage.Lens {
    const n = note orelse return .{};
    if (crop.isEmpty()) return .{};
    // The first bodies have the one field only. Each is added the key from a place of its own.
    const e, const from: usize = if (n.find(tag.corrected)) |c| .{ c, 2 } else .{ n.find(tag.distortion) orelse return .{}, 0 };
    const key = n.ints(tag.key, 11) orelse return .{};
    const b = n.prefix(e, 32) orelse return .{};
    if (b.len != 32 or key.len() != 11) return .{};
    var v: [8]i32 = undefined;
    for (&v, 0..) |*o, k| {
        const added = std.math.cast(i32, key.get((from + k) % 11)) orelse return .{};
        o.* = std.mem.readInt(i32, b[k * 4 ..][0..4], n.tiff.endian) +% added;
    }
    if (v[0] != 1 or v[1] != 0) return .{};
    var c: [2]f64 = undefined;
    for (&c, 1..) |*o, k| {
        const power = v[k * 2 + 1];
        if (power < -40 or power > 0) return .{};
        o.* = @as(f64, @floatFromInt(v[k * 2])) * std.math.pow(f64, 10, @floatFromInt(power));
    }
    if (c[0] == 0 and c[1] == 0) return .{};
    const reach = radial.halfDiagonal(crop);
    var factors: [129]f64 = undefined;
    for (&factors, 0..) |*o, k| {
        const r = reach * @as(f64, @floatFromInt(k)) / (factors.len - 1);
        o.* = 1 + r * r * (c[0] + r * r * c[1]);
    }
    const out: SensorImage.Lens = .{ .distortion = radial.fitUncropped(.{ .values = &factors }, radial.shortOf(crop)) };
    return if (out.valid()) out else .{};
}

/// The name of the lens: a number in the note.
pub fn lensName(m: Metadata) ?[]const u8 {
    const number = (makerNote(m) orelse return null).int(tag.lens) orelse return null;
    return lens_names.samsung(std.math.cast(u16, number) orelse return null);
}

/// The maker note of a file whose maker is Samsung: an IFD, its offsets counted from its start.
pub fn makerNote(m: Metadata) ?Tiff.Ifd {
    const make = m.exif.make orelse return null;
    if (!std.ascii.startsWithIgnoreCase(make, "samsung")) return null;
    const at = m.exif.maker_note orelse return null;
    const t: Tiff = .headless(at.src, m.tiff.endian, 0);
    return t.ifd(0, null) catch null;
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
    _ = @import("tests/samsung_test.zig");
}
