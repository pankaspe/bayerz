//! Reads the first picture of a TIFF file into RGB, whole or averaged down while read: grey,
//! RGB or by a palette, in strips or tiles, its channels together or apart, 1 to 32 bits a
//! sample, whole numbers or floating point; plain, LZW, deflate, PackBits or JPEG. What is
//! see-through is laid on white. Inks (CMYK), Lab and the colour filter arrays of RAW files are
//! refused. The bytes are untrusted: every offset, count and code is checked, and a size is
//! refused before anything is allocated for it. What cannot be read of it stays black.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Endian = std.builtin.Endian;
const ByteSource = @import("ByteSource.zig");
const Tiff = @import("Tiff.zig");
const Metadata = @import("Metadata.zig");
const Inflate = @import("Inflate.zig");
const jpeg = @import("jpeg.zig");
const shrink = @import("shrink.zig");
const tag = Tiff.tag;

pub const Error = shrink.Error;
pub const Picture = shrink.Picture;

/// Most strips or tiles.
const max_parts = 1 << 22;
/// Most samples a pixel has, those not looked at included.
const max_samples = 16;
const max_profile = 1 << 22;
const icc_profile: u16 = 34675;

/// Whether a TIFF read as a RAW's is a finished picture instead: its first directory holds the
/// whole picture in finished colours, and nothing in it is a sensor's.
pub fn isPicture(m: Metadata) bool {
    if (m.tiff.kind != .tiff and m.tiff.kind != .big_tiff) return false;
    if (m.cr3 != null or m.raf != null) return false;
    const i = m.ifd0;
    if (i.find(tag.dng_version) != null) return false;
    // A preview or a mask, the picture elsewhere.
    if ((i.int(tag.new_subfile_type) orelse 0) & 5 != 0) return false;
    // Cameras put their sensor's data in a directory below, or say it by their note.
    if (i.find(tag.sub_ifds)) |e| if (i.pointers(e, 64)) |at| for (0..at.len()) |k| {
        const s = m.tiff.ifd(at.get(k), null) catch continue;
        const p = s.int(tag.photometric) orelse return false;
        if (p > 8) return false;
    };
    // The old way with JPEG: only cameras' previews.
    if (i.int(tag.compression) == 6) return false;
    const p = i.int(tag.photometric) orelse return false;
    return p <= 8 and p != 4 and i.find(tag.image_width) != null and (i.find(tag.strip_offsets) != null or i.find(tag.tile_offsets) != null);
}

/// The colour profile of `bytes`, in them; null when it has none.
pub fn profile(bytes: []const u8) Error!?[]const u8 {
    const i = try firstIfd(bytes);
    return i.bytes(icc_profile, max_profile);
}

fn firstIfd(bytes: []const u8) Error!Tiff.Ifd {
    const t = Tiff.open(.init(bytes), .{}, null) catch return error.InvalidData;
    return t.ifd(t.first_ifd, null) catch return error.InvalidData;
}

const Compression = enum { none, lzw, deflate, packbits, jpeg };
const Format = enum { whole, float };

const Layout = struct {
    ifd: Tiff.Ifd,
    width: u32,
    height: u32,
    bits: u8,
    format: Format,
    /// Samples a pixel has in the file.
    samples: u8,
    channels: shrink.Channels,
    premultiplied: bool = false,
    /// 0 is white.
    inverted: bool = false,
    /// By entry, eight bits a channel.
    palette: ?[256][3]u8 = null,
    /// JPEG strips hold luma and chroma.
    ycc: bool = false,
    compression: Compression,
    predictor: u8,
    /// Each channel in strips or tiles of its own.
    apart: bool,
    tiled: bool,
    /// The size of a strip or tile.
    part_w: u32,
    part_h: u32,
    /// The bits of each byte written the lowest first.
    turned: bool,
    offsets: Tiff.Ints,
    lengths: ?Tiff.Ints,

    fn read(i: Tiff.Ifd) Error!Layout {
        const width = i.int(tag.image_width) orelse return error.InvalidData;
        const height = i.int(tag.image_length) orelse return error.InvalidData;
        try shrink.check(width, height);
        const samples = i.int(tag.samples_per_pixel) orelse 1;
        if (samples == 0) return error.InvalidData;
        if (samples > max_samples or width * height * samples > 4 * shrink.max_pixels) return error.Unsupported;
        var bits: u64 = 1;
        if (i.ints(tag.bits_per_sample, max_samples)) |b| {
            bits = b.get(0);
            for (1..b.len()) |k| if (b.get(k) != bits) return error.Unsupported;
        }
        var format: Format = .whole;
        if (i.int(tag.sample_format)) |f| switch (f) {
            1, 4 => {},
            3 => format = .float,
            else => return error.Unsupported,
        };
        switch (bits) {
            1, 2, 4, 8 => if (format == .float) return error.Unsupported,
            16, 32 => {},
            24 => if (format != .float) return error.Unsupported,
            else => return error.Unsupported,
        }
        const compression: Compression = switch (i.int(tag.compression) orelse 1) {
            1 => .none,
            5 => .lzw,
            7 => .jpeg,
            8, 32946 => .deflate,
            32773 => .packbits,
            else => return error.Unsupported,
        };
        var l: Layout = .{
            .ifd = i,
            .width = @intCast(width),
            .height = @intCast(height),
            .bits = @intCast(bits),
            .format = format,
            .samples = @intCast(samples),
            .channels = undefined,
            .compression = compression,
            .predictor = 1,
            .apart = samples > 1 and i.int(tag.planar_configuration) == 2,
            .tiled = i.find(tag.tile_offsets) != null,
            .part_w = @intCast(width),
            .part_h = @intCast(height),
            .turned = i.int(tag.fill_order) == 2,
            .offsets = undefined,
            .lengths = null,
        };
        var colours: u8 = 1;
        switch (i.int(tag.photometric) orelse return error.InvalidData) {
            0 => l.inverted = true,
            1 => {},
            2 => colours = 3,
            3 => {
                if (bits > 8) return error.Unsupported;
                l.palette = try paletteOf(i, @as(u32, 1) << @intCast(bits));
            },
            6 => {
                if (compression != .jpeg) return error.Unsupported;
                colours = 3;
                l.ycc = true;
            },
            else => return error.Unsupported,
        }
        if (samples < colours) return error.InvalidData;
        l.channels = if (colours == 1) .grey else .rgb;
        // Only the first of the samples beyond the colours can say what shows through.
        if (samples > colours and l.palette == null) if (i.int(tag.extra_samples)) |e| if (e == 1 or e == 2) {
            l.channels = if (colours == 1) .grey_alpha else .rgb_alpha;
            l.premultiplied = e == 1;
        };
        if (compression == .jpeg) {
            if (bits != 8 or l.apart or l.palette != null or samples != colours) return error.Unsupported;
        } else if (compression == .lzw or compression == .deflate) switch (i.int(tag.predictor) orelse 1) {
            1 => {},
            2 => if (bits < 8 or bits == 24) return error.Unsupported else {
                l.predictor = 2;
            },
            3 => if (format != .float) return error.InvalidData else {
                l.predictor = 3;
            },
            else => return error.Unsupported,
        };
        if (l.tiled) {
            const w = i.int(tag.tile_width) orelse return error.InvalidData;
            const h = i.int(tag.tile_length) orelse return error.InvalidData;
            if (w == 0 or h == 0) return error.InvalidData;
            if (w > shrink.max_pixels or h > shrink.max_pixels or w * h > shrink.max_pixels) return error.Unsupported;
            l.part_w = @intCast(w);
            l.part_h = @intCast(h);
        } else if (i.int(tag.rows_per_strip)) |n| {
            if (n == 0) return error.InvalidData;
            l.part_h = @intCast(@min(n, height));
        }
        const across: u64 = (l.width - 1) / l.part_w + 1;
        const down: u64 = (l.height - 1) / l.part_h + 1;
        // More parts, or more of them out of the picture, than any writer makes.
        if (across * down * (if (l.apart) samples else 1) > max_parts) return error.Unsupported;
        if (across * l.part_w * down * l.part_h * samples > 8 * shrink.max_pixels) return error.Unsupported;
        l.offsets = i.ints(if (l.tiled) tag.tile_offsets else tag.strip_offsets, max_parts) orelse return error.InvalidData;
        l.lengths = i.ints(if (l.tiled) tag.tile_byte_counts else tag.strip_byte_counts, max_parts);
        return l;
    }

    fn paletteOf(i: Tiff.Ifd, n: u32) Error![256][3]u8 {
        const map = i.ints(tag.color_map, 3 * 256) orelse return error.InvalidData;
        if (map.len() < 3 * n) return error.InvalidData;
        // Sixteen bits an entry, but some writers put eight.
        var most: u64 = 0;
        for (0..3 * n) |k| most = @max(most, map.get(k));
        var p: [256][3]u8 = @splat(@splat(0));
        for (p[0..n], 0..) |*e, k| for (e, 0..) |*v, c| {
            const x: u32 = @min(65535, map.get(c * n + k));
            v.* = @intCast(if (most > 255) (x + 128) / 257 else x);
        };
        return p;
    }

    /// Samples beside each other in a row of a part.
    fn together(l: *const Layout) usize {
        return if (l.apart) 1 else l.samples;
    }

    /// Bytes of a row of a part.
    fn rowBytes(l: *const Layout) usize {
        return (@as(usize, l.part_w) * l.together() * l.bits + 7) / 8;
    }

    /// The compressed bytes of part `k`, as far as the file holds them.
    fn part(l: *const Layout, k: usize) ?[]const u8 {
        if (k >= l.offsets.len()) return null;
        const src = l.ifd.tiff.src;
        const at = l.offsets.get(k);
        if (at >= src.len()) return null;
        const left = src.len() - at;
        const said: ?u64 = if (l.lengths) |n| if (k < n.len()) n.get(k) else null else null;
        const plain = @as(u64, l.rowBytes()) * l.part_h;
        // Nothing sound takes twice its room packed, but for what is said before it.
        const n = if (l.compression == .none) plain else @min(said orelse left, 2 * plain + 4096);
        return src.slice(at, @min(n, left)) catch null;
    }
};

/// The picture in `bytes`, its longer side at least `box` when the file's is (0: whole).
pub fn decode(gpa: Allocator, bytes: []const u8, box: u32) Error!Picture {
    const l: Layout = try .read(try firstIfd(bytes));
    return if (l.bits <= 8) decodeAs(u8, gpa, &l, box) else decodeAs(u16, gpa, &l, box);
}

fn decodeAs(comptime T: type, gpa: Allocator, l: *const Layout, box: u32) Error!Picture {
    var out: shrink.Shrink(T) = try .init(gpa, l.width, l.height, box);
    errdefer out.deinit(gpa);
    const good = if (l.compression == .jpeg)
        if (T == u8) try jpegParts(gpa, l, &out) else unreachable
    else if (l.tiled) try tiles(T, gpa, l, &out) else try strips(T, gpa, l, &out);
    if (!good) return error.InvalidData;
    return out.finish(gpa);
}

/// Rows straight from their strips, however tall these are.
fn strips(comptime T: type, gpa: Allocator, l: *const Layout, out: *shrink.Shrink(T)) Error!bool {
    const planes: usize = if (l.apart) l.channels.count() else 1;
    var streams: [4]Stream = @splat(.{ .kind = l.compression, .turned = l.turned });
    defer for (&streams) |*s| s.deinit(gpa);
    const rows: Rows = try .init(gpa, l);
    defer rows.deinit(gpa);
    const line = try gpa.alloc(T, @as(usize, l.width) * l.samples);
    defer gpa.free(line);
    const down = (l.height - 1) / l.part_h + 1;
    var good = false;
    for (0..l.height) |y| {
        const strip = y / l.part_h;
        var whole = true;
        for (streams[0..planes], 0..) |*s, p| {
            if (y % l.part_h == 0) try s.start(gpa, l.part(p * down + strip) orelse &.{});
            if (rows.next(T, l, s)) |row| spread(T, l, row, line, p) else whole = false;
        }
        if (whole) finishRow(T, l, line, out.line()) else @memset(out.line(), 0);
        good = good or whole;
        out.push();
    }
    return good;
}

/// A row of tiles at a time.
fn tiles(comptime T: type, gpa: Allocator, l: *const Layout, out: *shrink.Shrink(T)) Error!bool {
    const planes: usize = if (l.apart) l.channels.count() else 1;
    var stream: Stream = .{ .kind = l.compression, .turned = l.turned };
    defer stream.deinit(gpa);
    const rows: Rows = try .init(gpa, l);
    defer rows.deinit(gpa);
    const n = @as(usize, l.width) * l.samples;
    const block = try gpa.alloc(T, n * @min(l.part_h, l.height));
    defer gpa.free(block);
    const across = (l.width - 1) / l.part_w + 1;
    const down = (l.height - 1) / l.part_h + 1;
    var good = false;
    for (0..down) |ty| {
        const height = @min(l.part_h, l.height - ty * l.part_h);
        @memset(block, 0);
        for (0..planes) |p| for (0..across) |tx| {
            try stream.start(gpa, l.part((p * down + ty) * across + tx) orelse continue);
            const x = tx * l.part_w;
            const w = @min(l.part_w, l.width - x);
            for (0..height) |y| {
                const row = rows.next(T, l, &stream) orelse break;
                spread(T, l, row[0 .. w * l.together()], block[y * n + x * l.samples ..][0 .. w * l.samples], p);
                good = true;
            }
        };
        for (0..height) |y| {
            finishRow(T, l, block[y * n ..][0..n], out.line());
            out.push();
        }
    }
    return good;
}

/// Each part a JPEG of its own, its tables shared by all.
fn jpegParts(gpa: Allocator, l: *const Layout, out: *shrink.Shrink(u8)) Error!bool {
    const across = (l.width - 1) / l.part_w + 1;
    const down = (l.height - 1) / l.part_h + 1;
    const n = @as(usize, l.width) * 3;
    const block = try gpa.alloc(u8, n * @min(l.part_h, l.height));
    defer gpa.free(block);
    var tables = l.ifd.bytes(tag.jpeg_tables, 1 << 20) orelse &.{};
    if (tables.len >= 4) tables = tables[2 .. tables.len - 2] else tables = &.{};
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    var good = false;
    for (0..down) |ty| {
        const height = @min(l.part_h, l.height - ty * l.part_h);
        @memset(block, 0);
        for (0..across) |tx| {
            const data = l.part(ty * across + tx) orelse continue;
            if (data.len < 4 or data[0] != 0xff or data[1] != 0xd8) continue;
            file.clearRetainingCapacity();
            try file.appendSlice(gpa, "\xff\xd8");
            try file.appendSlice(gpa, tables);
            try file.appendSlice(gpa, data[2..]);
            const said = jpeg.info(file.items) catch continue;
            // No larger than its place, but for whole blocks.
            if (@as(u64, said.width) > @as(u64, l.part_w) + 16 or @as(u64, said.height) > @as(u64, l.part_h) + 16) continue;
            // The TIFF says whether they are luma and chroma, not the JPEG.
            var p = jpeg.decodeAs(gpa, file.items, .full, !l.ycc) catch |err| switch (err) {
                error.InvalidData => continue,
                else => return err,
            };
            defer p.deinit(gpa);
            const x = tx * l.part_w;
            const w = @min(p.width, l.width - x);
            for (0..@min(height, p.height)) |y| @memcpy(block[y * n + x * 3 ..][0 .. w * 3], p.pixels[y * p.width * 3 ..][0 .. w * 3]);
            good = true;
        }
        for (0..height) |y| {
            const line = out.line();
            @memcpy(line, block[y * n ..][0..n]);
            if (l.inverted) for (line) |*v| {
                v.* = 255 - v.*;
            };
            out.push();
        }
    }
    return good;
}

/// A row of a part put where its samples go among the pixels'.
fn spread(comptime T: type, l: *const Layout, row: []const T, line: []T, plane: usize) void {
    if (!l.apart) return @memcpy(line, row[0..line.len]);
    for (0..line.len / l.samples) |x| line[x * l.samples + plane] = row[x];
}

/// A row of pixels as the file holds them, as RGB.
fn finishRow(comptime T: type, l: *const Layout, line: []T, out: []T) void {
    if (l.palette) |*p| {
        if (T != u8) unreachable;
        for (0..l.width) |x| out[x * 3 ..][0..3].* = p[line[x * l.samples]];
        return;
    }
    if (l.inverted) for (0..l.width) |x| {
        const v = &line[x * l.samples];
        v.* = std.math.maxInt(T) - v.*;
    };
    shrink.toRgb(T, line, l.samples, l.channels, l.premultiplied, out);
}

/// Room to turn a part's rows into samples.
const Rows = struct {
    bytes: []u8,
    /// The bytes of a floating point row, put together from those apart.
    other: []u8,
    values: []u16,
    small: []u8,

    fn init(gpa: Allocator, l: *const Layout) Allocator.Error!Rows {
        const n = @as(usize, l.part_w) * l.together();
        const bytes = try gpa.alloc(u8, l.rowBytes());
        errdefer gpa.free(bytes);
        const other = try gpa.alloc(u8, if (l.predictor == 3) bytes.len else 0);
        errdefer gpa.free(other);
        const values = try gpa.alloc(u16, if (l.bits > 8) n else 0);
        errdefer gpa.free(values);
        return .{ .bytes = bytes, .other = other, .values = values, .small = try gpa.alloc(u8, if (l.bits <= 8) n else 0) };
    }

    fn deinit(r: *const Rows, gpa: Allocator) void {
        gpa.free(r.bytes);
        gpa.free(r.other);
        gpa.free(r.values);
        gpa.free(r.small);
    }

    /// The next row of the part in `s`; null when it ends before it.
    fn next(r: *const Rows, comptime T: type, l: *const Layout, s: *Stream) ?[]const T {
        if (s.read(r.bytes) != r.bytes.len) return null;
        const n = l.together();
        const endian = l.ifd.tiff.endian;
        if (T == u8) {
            if (l.bits == 8) {
                if (l.predictor == 2) for (n..r.bytes.len) |i| {
                    r.bytes[i] +%= r.bytes[i - n];
                };
                return r.bytes;
            }
            const most = (@as(u16, 1) << @intCast(l.bits)) - 1;
            for (r.small, 0..) |*v, i| {
                const bit = i * l.bits;
                const x = (r.bytes[bit / 8] >> @intCast(8 - l.bits - bit % 8)) & @as(u8, @intCast(most));
                v.* = if (l.palette != null) x else @intCast(@as(u16, x) * 255 / most);
            }
            return r.small;
        }
        if (l.predictor == 2) switch (l.bits) {
            // Whole numbers whatever they stand for.
            inline 16, 32 => |bits| {
                const U = @Int(.unsigned, bits);
                const size = bits / 8;
                var last: [max_samples]U = @splat(0);
                for (0..r.values.len) |i| {
                    const b = r.bytes[i * size ..][0..size];
                    last[i % n] +%= std.mem.readInt(U, b, endian);
                    std.mem.writeInt(U, b, last[i % n], endian);
                }
            },
            else => {},
        };
        if (l.format == .whole) {
            for (r.values, 0..) |*v, i| v.* = if (l.bits == 16)
                std.mem.readInt(u16, r.bytes[i * 2 ..][0..2], endian)
            else
                @intCast(std.mem.readInt(u32, r.bytes[i * 4 ..][0..4], endian) >> 16);
            return r.values;
        }
        const size = l.bits / 8;
        var bytes = r.bytes;
        var order = endian;
        if (l.predictor == 3) {
            // The bytes of each weight together, the heaviest first, each less the one before.
            for (n..bytes.len) |i| bytes[i] +%= bytes[i - n];
            for (0..r.values.len) |i| for (0..size) |b| {
                r.other[i * size + b] = bytes[b * r.values.len + i];
            };
            bytes = r.other;
            order = .big;
        }
        for (r.values, 0..) |*v, i| {
            const b = bytes[i * size ..][0..size];
            const x: f32 = switch (size) {
                2 => @as(f16, @bitCast(std.mem.readInt(u16, b[0..2], order))),
                3 => fromFloat24(std.mem.readInt(u24, b[0..3], order)),
                else => @bitCast(std.mem.readInt(u32, b[0..4], order)),
            };
            // Not a number: black.
            v.* = if (x > 0) @intFromFloat(@min(x, 1) * 65535 + 0.5) else 0;
        }
        return r.values;
    }
};

/// Seven bits of exponent, sixteen of fraction.
fn fromFloat24(v: u24) f32 {
    const e: i32 = @intCast(v >> 16 & 0x7f);
    const f: f32 = @floatFromInt(v & 0xffff);
    const sign: f32 = if (v >> 23 == 1) -1 else 1;
    if (e == 0x7f) return if (f == 0) sign * std.math.inf(f32) else std.math.nan(f32);
    if (e == 0) return sign * std.math.ldexp(f, -62 - 16);
    return sign * std.math.ldexp(f + 65536, e - 63 - 16);
}

/// A part's bytes, decompressed as they are asked for.
const Stream = struct {
    kind: Compression,
    turned: bool,
    /// A turned part's bytes, turned back.
    back: std.ArrayList(u8) = .empty,
    data: []const u8 = &.{},
    inflate: ?*Inflate = null,
    lzw: ?*Lzw = null,
    /// PackBits: bytes left of a run, and the one it repeats (null: as they are).
    run: usize = 0,
    repeated: ?u8 = null,

    fn deinit(s: *Stream, gpa: Allocator) void {
        s.back.deinit(gpa);
        if (s.inflate) |i| i.destroy(gpa);
        if (s.lzw) |z| gpa.destroy(z);
    }

    fn start(s: *Stream, gpa: Allocator, given: []const u8) Allocator.Error!void {
        var data = given;
        if (s.turned) {
            try s.back.resize(gpa, data.len);
            for (s.back.items, data) |*o, v| o.* = @bitReverse(v);
            data = s.back.items;
        }
        s.data = data;
        s.run = 0;
        switch (s.kind) {
            .deflate => {
                if (s.inflate == null) s.inflate = try .create(gpa);
                s.inflate.?.start(data);
            },
            .lzw => {
                if (s.lzw == null) s.lzw = try gpa.create(Lzw);
                s.lzw.?.start(data);
            },
            else => {},
        }
    }

    /// The next bytes into `out`; how many there were.
    fn read(s: *Stream, out: []u8) usize {
        return switch (s.kind) {
            .none => {
                const n = @min(out.len, s.data.len);
                @memcpy(out[0..n], s.data[0..n]);
                s.data = s.data[n..];
                return n;
            },
            .deflate => s.inflate.?.read(out),
            .lzw => s.lzw.?.read(out),
            .packbits => s.unpack(out),
            .jpeg => unreachable,
        };
    }

    fn unpack(s: *Stream, out: []u8) usize {
        var n: usize = 0;
        while (n < out.len) {
            if (s.run == 0) {
                if (s.data.len < 2) break;
                const head: i8 = @bitCast(s.data[0]);
                s.data = s.data[1..];
                if (head == -128) continue;
                if (head >= 0) {
                    s.run = @as(usize, @intCast(head)) + 1;
                    s.repeated = null;
                } else {
                    s.run = 1 + @as(usize, @abs(head));
                    s.repeated = s.data[0];
                    s.data = s.data[1..];
                }
            }
            var take = @min(s.run, out.len - n);
            if (s.repeated) |b| @memset(out[n..][0..take], b) else {
                take = @min(take, s.data.len);
                if (take == 0) break;
                @memcpy(out[n..][0..take], s.data[0..take]);
                s.data = s.data[take..];
            }
            s.run -= take;
            n += take;
        }
        return n;
    }
};

/// TIFF's LZW: codes of 9 to 12 bits, the highest first, made longer one code early.
const Lzw = struct {
    data: []const u8,
    at: usize,
    acc: u64,
    have: u7,
    /// By code: the code it goes on from, its last and first byte, its length.
    prefix: [4096]u16,
    suffix: [4096]u8,
    first: [4096]u8,
    length: [4096]u16,
    next: u16,
    bits: u5,
    previous: ?u16,
    /// A string made and not all given yet.
    string: [4096]u8,
    from: usize,
    to: usize,
    ended: bool,

    const clear = 256;
    const end = 257;

    fn start(z: *Lzw, data: []const u8) void {
        z.data = data;
        z.at = 0;
        z.acc = 0;
        z.have = 0;
        z.from = 0;
        z.to = 0;
        z.ended = false;
        for (0..256) |i| {
            z.prefix[i] = 0;
            z.suffix[i] = @intCast(i);
            z.first[i] = @intCast(i);
            z.length[i] = 1;
        }
        z.reset();
    }

    fn reset(z: *Lzw) void {
        z.next = 258;
        z.bits = 9;
        z.previous = null;
    }

    fn code(z: *Lzw) ?u16 {
        if (z.have < z.bits) {
            while (z.have <= 56 and z.at < z.data.len) : (z.at += 1) {
                z.acc = z.acc << 8 | z.data[z.at];
                z.have += 8;
            }
            if (z.have < z.bits) return null;
        }
        z.have -= z.bits;
        return @intCast(z.acc >> @intCast(z.have) & ((@as(u64, 1) << @intCast(z.bits)) - 1));
    }

    fn read(z: *Lzw, out: []u8) usize {
        var n: usize = 0;
        while (n < out.len) {
            if (z.from == z.to) {
                if (z.ended or !z.more()) {
                    z.ended = true;
                    break;
                }
                continue;
            }
            const take = @min(z.to - z.from, out.len - n);
            @memcpy(out[n..][0..take], z.string[z.from..][0..take]);
            z.from += take;
            n += take;
        }
        return n;
    }

    /// The string of the next code; false at the end or at a code that cannot be.
    fn more(z: *Lzw) bool {
        const c = z.code() orelse return false;
        if (c == end) return false;
        if (c == clear) {
            z.reset();
            return true;
        }
        const before = z.previous orelse {
            if (c > 255) return false;
            z.string[0] = @intCast(c);
            z.from = 0;
            z.to = 1;
            z.previous = c;
            return true;
        };
        if (c > z.next or (c == z.next and z.next == 4096)) return false;
        if (z.next < 4096) {
            z.prefix[z.next] = before;
            // A code not made yet is the string before with its own first byte again.
            z.suffix[z.next] = z.first[if (c == z.next) before else c];
            z.first[z.next] = z.first[before];
            z.length[z.next] = z.length[before] + 1;
            z.next += 1;
            if (z.next + 1 >= @as(u32, 1) << z.bits and z.bits < 12) z.bits += 1;
        }
        const len = z.length[c];
        var i: usize = len;
        var k = c;
        while (i > 0) {
            i -= 1;
            z.string[i] = z.suffix[k];
            k = z.prefix[k];
        }
        z.from = 0;
        z.to = len;
        z.previous = c;
        return true;
    }
};

test {
    _ = @import("tests/tiff_picture_test.zig");
}
