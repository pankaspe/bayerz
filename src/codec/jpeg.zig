//! Baseline JPEG writer: grey or YCbCr, 8-bit precision, one interleaved scan, Huffman coding
//! with the tables of the standard or tables made for the image, chroma at full size or halved
//! in both directions.
//!
//! The image is cut into bands of whole MCU rows, each coded on its own thread into its own
//! piece of the scan, closed by a restart marker; DC prediction restarts at each. The bands
//! are fixed by the image, not by the machine, so the file is the same whatever the number of
//! threads. With the tables made for the image there are two passes over each band (the first
//! counts symbols, the second writes them): the transform is cheaper than keeping its result.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Writer = Io.Writer;
const core = @import("bz_core");
const huffman = @import("huffman.zig");
const dct = @import("jpeg_dct.zig");
const tables = @import("jpeg_tables.zig");
const Raster = @import("Raster.zig");
const Color = @import("color.zig").Color;
const exif = @import("exif.zig");

pub const Subsampling = enum {
    /// Every pixel has its own colour.
    @"4:4:4",
    /// One colour per 2 × 2 pixels (the mean of the four).
    @"4:2:0",
};

pub const Options = struct {
    /// 1 to 100, as libjpeg reads it: 50 is the standard's tables, 100 divides by 1.
    quality: u8 = 90,
    subsampling: Subsampling = .@"4:4:4",
    /// Huffman tables made for this image: files about 5 to 10 % smaller, for one more pass over
    /// the pixels.
    optimize: bool = true,
    /// An ICC profile is embedded when `.icc`; nothing is written for `.srgb` and `.untagged`
    /// (JPEG readers assume sRGB).
    color: Color = .untagged,
    /// Written in an APP1 segment, the picture's size set from the raster.
    metadata: ?*const exif.Fields = null,
    /// Pixels in a band, about: how the image is cut for the threads, and where restart markers
    /// fall, so it is part of what decides the bytes of the file.
    band_pixels: u32 = 128 << 10,
    /// Threads to use; null for one per CPU. With more than one, `gpa` is called from several
    /// threads (`std.heap.smp_allocator` and the standard debug and testing allocators allow it).
    threads: ?usize = null,
};

pub const Error = Raster.Error || Color.Error || exif.Error || error{InvalidQuality} || Allocator.Error || Writer.Error || Io.Cancelable;

const V = dct.V;
const Block = dct.Block;

// --- Geometry.

const Geometry = struct {
    width: usize,
    height: usize,
    /// 1 (grey), 3 (YCbCr) or 4 (CMYK, Adobe's inverted form).
    components: usize,
    /// Samples of luma per sample of chroma, in each direction: 1 or 2.
    sub: usize,
    /// Size of an MCU in pixels, both ways.
    mcu: usize,
    mcus_x: usize,
    mcus_y: usize,
    /// Width of the padded luma plane, and of the chroma planes.
    luma_w: usize,
    chroma_w: usize,
    band_mcu_rows: usize,
    bands: usize,

    fn init(r: Raster, subsampling: Subsampling, band_pixels: usize) Geometry {
        const components = r.channels.count();
        const sub: usize = if (components == 3 and subsampling == .@"4:2:0") 2 else 1;
        const mcu = 8 * sub;
        const mcus_x = (@as(usize, r.width) + mcu - 1) / mcu;
        const mcus_y = (@as(usize, r.height) + mcu - 1) / mcu;
        const per_row = mcus_x * mcu * mcu;
        // The restart interval counts MCUs in 16 bits.
        const band_mcu_rows = @max(1, @min(band_pixels / per_row, 65535 / mcus_x));
        return .{
            .width = r.width,
            .height = r.height,
            .components = components,
            .sub = sub,
            .mcu = mcu,
            .mcus_x = mcus_x,
            .mcus_y = mcus_y,
            .luma_w = mcus_x * mcu,
            .chroma_w = mcus_x * 8,
            .band_mcu_rows = band_mcu_rows,
            .bands = (mcus_y + band_mcu_rows - 1) / band_mcu_rows,
        };
    }

    /// Blocks in an MCU.
    fn blocksPerMcu(g: Geometry) usize {
        return switch (g.components) {
            1 => 1,
            4 => 4,
            else => g.sub * g.sub + 2,
        };
    }
};

// --- Huffman tables.

/// A table as the file states it, with room for the largest.
const Spec = struct {
    counts: [16]u8 = @splat(0),
    symbols: [256]u8 = undefined,
    n: usize = 0,

    fn fromStandard(s: tables.HuffSpec) Spec {
        var out: Spec = .{ .counts = s.counts, .n = s.symbols.len };
        @memcpy(out.symbols[0..s.symbols.len], s.symbols);
        return out;
    }

    /// A table for symbols with the frequencies `freq`, in codes of at most 16 bits that leave
    /// the all-ones code unused (a decoder may take it for padding). It is made with one more
    /// symbol, of frequency 1 and the longest code, which is then dropped.
    fn optimal(freq: []const u32) Spec {
        var with_dummy: [257]u32 = undefined;
        with_dummy[0] = 1;
        @memcpy(with_dummy[1..][0..freq.len], freq);
        var lens: [257]u8 = undefined;
        huffman.lengths(with_dummy[0 .. freq.len + 1], 16, lens[0 .. freq.len + 1]);
        var out: Spec = .{};
        for (1..17) |len| {
            for (freq, 0..) |_, sym| {
                if (lens[sym + 1] == len) {
                    out.symbols[out.n] = @intCast(sym);
                    out.n += 1;
                    out.counts[len - 1] += 1;
                }
            }
        }
        return out;
    }
};

/// The codes of a table, to write.
const Encoder = struct {
    code: [256]u16 = @splat(0),
    len: [256]u8 = @splat(0),

    fn init(spec: Spec) Encoder {
        var e: Encoder = .{};
        var code: u32 = 0;
        var k: usize = 0;
        for (spec.counts, 1..) |count, len| {
            for (0..count) |_| {
                e.code[spec.symbols[k]] = @intCast(code);
                e.len[spec.symbols[k]] = @intCast(len);
                code += 1;
                k += 1;
            }
            code <<= 1;
        }
        return e;
    }
};

// --- Bits out and symbol counting: the two things a block can be coded into.

/// Coded size of a coefficient: its bit length, and the bits that follow the code.
inline fn magnitude(v: i32) struct { size: u5, bits: u32 } {
    const a: u32 = @abs(v);
    const size: u5 = @intCast(32 - @clz(a));
    const adjusted: u32 = @bitCast(v - @intFromBool(v < 0));
    return .{ .size = size, .bits = adjusted & ((@as(u32, 1) << size) - 1) };
}

const BitSink = struct {
    out: []u8,
    len: usize = 0,
    acc: u64 = 0,
    n: u6 = 0,
    dc: *const [2]Encoder,
    ac: *const [2]Encoder,

    inline fn put(s: *BitSink, value: u32, bits: u8) void {
        const count: u6 = @intCast(bits);
        s.acc = (s.acc << count) | value;
        s.n += count;
        if (s.n >= 32) {
            const v: u32 = @truncate(s.acc >> (s.n - 32));
            s.n -= 32;
            // Any byte of 0xff needs a zero after it.
            const t = ~v;
            if (((t -% 0x01010101) & ~t & 0x80808080) != 0) {
                var shift: u6 = 24;
                while (true) {
                    const byte: u8 = @truncate(v >> @intCast(shift));
                    s.out[s.len] = byte;
                    s.len += 1;
                    if (byte == 0xff) {
                        s.out[s.len] = 0;
                        s.len += 1;
                    }
                    if (shift == 0) break;
                    shift -= 8;
                }
            } else {
                std.mem.writeInt(u32, s.out[s.len..][0..4], v, .big);
                s.len += 4;
            }
        }
    }

    inline fn dcDiff(s: *BitSink, tbl: u1, diff: i32) void {
        const m = magnitude(diff);
        const e = &s.dc[tbl];
        s.put((@as(u32, e.code[m.size]) << m.size) | m.bits, e.len[m.size] + m.size);
    }

    inline fn acValue(s: *BitSink, tbl: u1, run: usize, v: i32) void {
        const m = magnitude(v);
        const sym = run << 4 | m.size;
        const e = &s.ac[tbl];
        s.put((@as(u32, e.code[sym]) << m.size) | m.bits, e.len[sym] + m.size);
    }

    inline fn symbol(s: *BitSink, tbl: u1, sym: u8) void {
        const e = &s.ac[tbl];
        s.put(e.code[sym], e.len[sym]);
    }

    /// Pads the last byte with ones, as the standard says, and writes out what is held.
    fn finish(s: *BitSink) void {
        const pad: u5 = @intCast((8 - s.n % 8) % 8);
        if (pad != 0) s.put((@as(u32, 1) << pad) - 1, pad);
        while (s.n >= 8) {
            s.n -= 8;
            const byte: u8 = @truncate(s.acc >> s.n);
            s.out[s.len] = byte;
            s.len += 1;
            if (byte == 0xff) {
                s.out[s.len] = 0;
                s.len += 1;
            }
        }
    }
};

const Histogram = struct {
    dc: [2][12]u32 = @splat(@splat(0)),
    ac: [2][256]u32 = @splat(@splat(0)),

    inline fn dcDiff(s: *Histogram, tbl: u1, diff: i32) void {
        s.dc[tbl][magnitude(diff).size] += 1;
    }

    inline fn acValue(s: *Histogram, tbl: u1, run: usize, v: i32) void {
        s.ac[tbl][run << 4 | magnitude(v).size] += 1;
    }

    inline fn symbol(s: *Histogram, tbl: u1, sym: u8) void {
        s.ac[tbl][sym] += 1;
    }
};

/// Codes one quantized block with the sink: the difference of its DC to the last one of its
/// component, then the non-zero AC coefficients in zigzag order as (run of zeros, value).
inline fn codeBlock(sink: anytype, tbl: u1, blk: *const Block, pred: *i32) void {
    const order = comptime zigzagInBlock();
    var z: [64]i16 = undefined;
    inline for (0..64) |k| z[k] = blk[order[k]];
    const dc: i32 = z[0];
    sink.dcDiff(tbl, dc - pred.*);
    pred.* = dc;

    const nonzero: @Vector(64, bool) = @as(@Vector(64, i16), z) != @as(@Vector(64, i16), @splat(0));
    var mask: u64 = @as(u64, @bitCast(nonzero)) & ~@as(u64, 1);
    var last: usize = 0;
    while (mask != 0) {
        const at: usize = @ctz(mask);
        var run = at - last - 1;
        while (run >= 16) : (run -= 16) sink.symbol(tbl, 0xf0);
        sink.acValue(tbl, run, z[at]);
        last = at;
        mask &= mask - 1;
    }
    if (last != 63) sink.symbol(tbl, 0x00);
}

fn zigzagInBlock() [64]usize {
    var out: [64]usize = undefined;
    for (&out, tables.zigzag) |*o, n| o.* = dct.blockIndex(n);
    return out;
}

// --- Converting the pixels.

const Pass = enum { count, write };

/// What a worker keeps between bands.
const Worker = struct {
    /// The band's planes in `f32`, centred on zero: luma, and the two chroma (or the four inks).
    planes: [4][]f32,
    /// Two rows of full-size chroma, to halve (4:2:0).
    chroma_rows: [2][2][]f32,
    /// Where the band's bits go before they are copied to their exact size.
    out: []u8,
    histogram: Histogram = .{},

    fn init(gpa: Allocator, g: Geometry) Allocator.Error!Worker {
        var w: Worker = .{
            .planes = .{ &.{}, &.{}, &.{}, &.{} },
            .chroma_rows = .{ .{ &.{}, &.{} }, .{ &.{}, &.{} } },
            .out = &.{},
        };
        errdefer w.deinit(gpa);
        w.planes[0] = try gpa.alloc(f32, g.band_mcu_rows * g.mcu * g.luma_w);
        if (g.components > 1) {
            const size = g.band_mcu_rows * 8 * g.chroma_w;
            for (w.planes[1..g.components]) |*p| p.* = try gpa.alloc(f32, size);
        }
        if (g.sub == 2) {
            for (&w.chroma_rows) |*pair| {
                for (pair) |*row| row.* = try gpa.alloc(f32, g.luma_w);
            }
        }
        // The fullest a block can be is 1665 bits; every 0xff costs a byte more.
        const blocks = g.band_mcu_rows * g.mcus_x * g.blocksPerMcu();
        w.out = try gpa.alloc(u8, blocks * 420 + 64);
        return w;
    }

    fn deinit(w: *Worker, gpa: Allocator) void {
        for (w.planes) |p| gpa.free(p);
        for (w.chroma_rows) |pair| for (pair) |row| gpa.free(row);
        gpa.free(w.out);
    }
};

inline fn splat(x: f32) V {
    return @splat(x);
}

/// 8 samples as `f32` on the scale 0 to 255.
inline fn toFloat(comptime T: type, v: @Vector(8, T)) V {
    const wide: @Vector(8, u32) = v;
    const f: V = @floatFromInt(wide);
    return if (T == u16) f * splat(1.0 / 257.0) else f;
}

fn deinterleaveMask(comptime channel: usize) @Vector(8, i32) {
    var m: [8]i32 = undefined;
    for (0..8) |i| m[i] = @intCast(i * 3 + channel);
    return m;
}

/// Converts one row of `src` (RGB, `width` pixels) to level-shifted Y, Cb, Cr in the three
/// arrays (`padded` values each, the last pixel repeated past the width).
fn convertRow(comptime T: type, src: []const T, width: usize, padded: usize, y: []f32, cb: []f32, cr: []f32) void {
    var x0: usize = 0;
    while (x0 < padded) : (x0 += 8) {
        var chunk: [24]T = undefined;
        if (x0 + 8 <= width) {
            chunk = src[x0 * 3 ..][0..24].*;
        } else {
            for (0..8) |i| {
                const x = @min(x0 + i, width - 1);
                chunk[i * 3 ..][0..3].* = src[x * 3 ..][0..3].*;
            }
        }
        const packed_rgb: @Vector(24, T) = chunk;
        const r = toFloat(T, @shuffle(T, packed_rgb, undefined, deinterleaveMask(0)));
        const g = toFloat(T, @shuffle(T, packed_rgb, undefined, deinterleaveMask(1)));
        const b = toFloat(T, @shuffle(T, packed_rgb, undefined, deinterleaveMask(2)));
        y[x0..][0..8].* = splat(0.299) * r + splat(0.587) * g + splat(0.114) * b - splat(128);
        cb[x0..][0..8].* = splat(-0.168736) * r + splat(-0.331264) * g + splat(0.5) * b;
        cr[x0..][0..8].* = splat(0.5) * r + splat(-0.418688) * g + splat(-0.081312) * b;
    }
}

/// One row of CMYK as four planes, inverted as Adobe writes them (255 is no ink).
fn convertCmykRow(comptime T: type, src: []const T, width: usize, padded: usize, planes: [4][]f32) void {
    for (0..padded) |x| {
        const at = @min(x, width - 1) * 4;
        inline for (0..4) |c| {
            const v: f32 = @floatFromInt(src[at + c]);
            planes[c][x] = 127 - (if (T == u16) v / 257 else v);
        }
    }
}

fn convertGreyRow(comptime T: type, src: []const T, width: usize, padded: usize, y: []f32) void {
    var x0: usize = 0;
    while (x0 < padded) : (x0 += 8) {
        var chunk: [8]T = undefined;
        if (x0 + 8 <= width) {
            chunk = src[x0..][0..8].*;
        } else {
            for (0..8) |i| chunk[i] = src[@min(x0 + i, width - 1)];
        }
        y[x0..][0..8].* = toFloat(T, chunk) - splat(128);
    }
}

fn evenMask() @Vector(8, i32) {
    return .{ 0, 2, 4, 6, 8, 10, 12, 14 };
}

fn oddMask() @Vector(8, i32) {
    return .{ 1, 3, 5, 7, 9, 11, 13, 15 };
}

/// The mean of each 2 × 2 of two rows, `out.len` values.
fn halve(top: []const f32, bottom: []const f32, out: []f32) void {
    var x: usize = 0;
    while (x < out.len) : (x += 8) {
        const t: @Vector(16, f32) = top[x * 2 ..][0..16].*;
        const b: @Vector(16, f32) = bottom[x * 2 ..][0..16].*;
        const sum = @shuffle(f32, t, undefined, evenMask()) + @shuffle(f32, t, undefined, oddMask()) +
            @shuffle(f32, b, undefined, evenMask()) + @shuffle(f32, b, undefined, oddMask());
        out[x..][0..8].* = sum * splat(0.25);
    }
}

const Job = struct {
    raster: Raster,
    g: Geometry,
    /// Quantizers (luma, chroma) for `dct.forward`.
    quant: [2][8]V,
    pass: Pass = .count,
    dc: [2]Encoder = undefined,
    ac: [2]Encoder = undefined,
    gpa: Allocator,
    workers: []Worker,
    bands: []Band,
    next: std.atomic.Value(usize) = .init(0),

    fn work(job: *Job, worker: usize) void {
        while (true) {
            const b = job.next.fetchAdd(1, .monotonic);
            if (b >= job.bands.len) return;
            job.band(&job.workers[worker], b);
        }
    }

    fn band(job: *Job, wk: *Worker, index: usize) void {
        switch (job.raster.samples) {
            inline else => |src, tag| switch (job.pass) {
                inline else => |pass| job.bandOf(if (tag == .@"8") u8 else u16, pass, wk, index, src),
            },
        }
    }

    fn bandOf(job: *Job, comptime T: type, comptime pass: Pass, wk: *Worker, index: usize, src: []const T) void {
        const g = job.g;
        const first_mcu_row = index * g.band_mcu_rows;
        const mcu_rows = @min(g.band_mcu_rows, g.mcus_y - first_mcu_row);
        job.planes(T, wk, first_mcu_row * g.mcu, mcu_rows * g.mcu, src);

        var preds: [4]i32 = @splat(0);
        var bits: BitSink = .{ .out = wk.out, .dc = &job.dc, .ac = &job.ac };
        const sink = if (pass == .write) &bits else &wk.histogram;
        const luma_w = g.luma_w;
        const chroma_w = g.chroma_w;
        for (0..mcu_rows) |my| {
            for (0..g.mcus_x) |mx| {
                const x0 = mx * g.mcu;
                const y0 = my * g.mcu;
                // Luma blocks of the MCU, in raster order.
                for (0..g.sub) |by| {
                    for (0..g.sub) |bx| {
                        const blk = blockAt(wk.planes[0], luma_w, x0 + bx * 8, y0 + by * 8, &job.quant[0]);
                        codeBlock(sink, 0, &blk, &preds[0]);
                    }
                }
                if (g.components == 3) {
                    for (1..3) |c| {
                        const blk = blockAt(wk.planes[c], chroma_w, mx * 8, my * 8, &job.quant[1]);
                        codeBlock(sink, 1, &blk, &preds[c]);
                    }
                } else if (g.components == 4) {
                    // Inks are not colour differences: luma's tables for all four.
                    for (1..4) |c| {
                        const blk = blockAt(wk.planes[c], chroma_w, mx * 8, my * 8, &job.quant[0]);
                        codeBlock(sink, 0, &blk, &preds[c]);
                    }
                }
            }
        }
        if (pass == .write) {
            bits.finish();
            job.bands[index].data = job.gpa.dupe(u8, bits.out[0..bits.len]) catch {
                job.bands[index].failed = true;
                return;
            };
        }
    }

    /// Fills the worker's planes with the rows `first` to `first + rows` of the padded image.
    fn planes(job: *Job, comptime T: type, wk: *Worker, first: usize, rows: usize, src: []const T) void {
        const g = job.g;
        const row_len = g.width * g.components;
        for (0..rows) |yy| {
            const y = @min(first + yy, g.height - 1);
            const row = src[y * row_len ..][0..row_len];
            const luma = wk.planes[0][yy * g.luma_w ..][0..g.luma_w];
            if (g.components == 1) {
                convertGreyRow(T, row, g.width, g.luma_w, luma);
            } else if (g.components == 4) {
                var p: [4][]f32 = undefined;
                for (&p, wk.planes) |*o, plane| o.* = plane[yy * g.luma_w ..][0..g.luma_w];
                convertCmykRow(T, row, g.width, g.luma_w, p);
            } else if (g.sub == 1) {
                const cb = wk.planes[1][yy * g.chroma_w ..][0..g.luma_w];
                const cr = wk.planes[2][yy * g.chroma_w ..][0..g.luma_w];
                convertRow(T, row, g.width, g.luma_w, luma, cb, cr);
            } else {
                const parity = yy & 1;
                convertRow(T, row, g.width, g.luma_w, luma, wk.chroma_rows[0][parity], wk.chroma_rows[1][parity]);
                if (parity == 1) {
                    const out = (yy / 2) * g.chroma_w;
                    halve(wk.chroma_rows[0][0], wk.chroma_rows[0][1], wk.planes[1][out..][0..g.chroma_w]);
                    halve(wk.chroma_rows[1][0], wk.chroma_rows[1][1], wk.planes[2][out..][0..g.chroma_w]);
                }
            }
        }
    }
};

/// The quantized transform of the 8 × 8 block at (`x`, `y`) of a plane.
inline fn blockAt(plane: []const f32, stride: usize, x: usize, y: usize, q: *const [8]V) Block {
    var rows: [8]V = undefined;
    inline for (0..8) |r| rows[r] = plane[(y + r) * stride + x ..][0..8].*;
    return dct.forward(&rows, q);
}

const Band = struct {
    /// The band's part of the scan, exact size.
    data: []u8 = &.{},
    failed: bool = false,
};

// --- The file.

pub fn encode(gpa: Allocator, io: Io, w: *Writer, raster: Raster, options: Options) Error!void {
    try raster.validate();
    try options.color.validate();
    switch (options.color) {
        .icc => |icc| if (icc.data.len > max_icc) return error.InvalidProfile,
        else => {},
    }
    if (options.quality < 1 or options.quality > 100) return error.InvalidQuality;
    const metadata = try exif.forRaster(gpa, options.metadata, raster, true);
    defer if (metadata) |m| gpa.free(m);
    const g = Geometry.init(raster, options.subsampling, @max(options.band_pixels, 1));

    // Quantization tables, in zigzag order for the file and as vectors for the transform.
    const luma_q = tables.scaledQuant(tables.luma_quant_zigzag, options.quality);
    const chroma_q = tables.scaledQuant(tables.chroma_quant_zigzag, options.quality);
    var job: Job = .{
        .raster = raster,
        .g = g,
        .quant = .{ quantizer(luma_q), quantizer(chroma_q) },
        .gpa = gpa,
        .workers = undefined,
        .bands = undefined,
    };
    const cpus = options.threads orelse core.parallel.cpuCount();
    const workers = @max(1, @min(cpus, g.bands));
    job.bands = try gpa.alloc(Band, g.bands);
    defer gpa.free(job.bands);
    @memset(job.bands, .{});
    defer for (job.bands) |b| gpa.free(b.data);
    job.workers = try gpa.alloc(Worker, workers);
    defer gpa.free(job.workers);
    var made: usize = 0;
    defer for (job.workers[0..made]) |*wk| wk.deinit(gpa);
    for (job.workers) |*wk| {
        wk.* = try .init(gpa, g);
        made += 1;
    }

    // The Huffman tables: the standard's, or counted.
    var dc_spec: [2]Spec = .{ .fromStandard(tables.dc_luma), .fromStandard(tables.dc_chroma) };
    var ac_spec: [2]Spec = .{ .fromStandard(tables.ac_luma), .fromStandard(tables.ac_chroma) };
    if (options.optimize) {
        job.pass = .count;
        try core.parallel.forWorkers(io, workers, &job, Job.work);
        var total: Histogram = .{};
        for (job.workers) |wk| {
            for (0..2) |t| {
                for (&total.dc[t], wk.histogram.dc[t]) |*a, v| a.* += v;
                for (&total.ac[t], wk.histogram.ac[t]) |*a, v| a.* += v;
            }
        }
        for (0..if (g.components == 3) 2 else 1) |t| {
            dc_spec[t] = .optimal(&total.dc[t]);
            ac_spec[t] = .optimal(&total.ac[t]);
        }
        job.next.store(0, .monotonic);
    }
    for (0..2) |t| {
        job.dc[t] = .init(dc_spec[t]);
        job.ac[t] = .init(ac_spec[t]);
    }
    job.pass = .write;
    try core.parallel.forWorkers(io, workers, &job, Job.work);
    for (job.bands) |b| if (b.failed) return error.OutOfMemory;

    // Headers.
    try w.writeAll(&.{ 0xff, 0xd8 });
    if (g.components == 4) {
        // Adobe's marker: version 100, no flags, transform 0 (the samples are CMYK as they are).
        try w.writeAll(&.{ 0xff, 0xee, 0, 14, 'A', 'd', 'o', 'b', 'e', 0, 100, 0, 0, 0, 0, 0 });
    } else try w.writeAll(&.{ 0xff, 0xe0, 0, 16, 'J', 'F', 'I', 'F', 0, 1, 1, 0, 0, 1, 0, 1, 0, 0 });
    if (metadata) |m| {
        try w.writeAll(&.{ 0xff, 0xe1 });
        try writeInt(w, u16, @intCast(2 + 6 + m.len));
        try w.writeAll("Exif\x00\x00");
        try w.writeAll(m);
    }
    switch (options.color) {
        .icc => |icc| try writeIcc(w, icc.data),
        else => {},
    }
    try writeQuant(w, 0, luma_q);
    if (g.components == 3) try writeQuant(w, 1, chroma_q);
    // Start of frame.
    const sof_len: u16 = 8 + 3 * @as(u16, @intCast(g.components));
    try w.writeAll(&.{ 0xff, 0xc0 });
    try writeInt(w, u16, sof_len);
    try w.writeByte(8);
    try writeInt(w, u16, @intCast(g.height));
    try writeInt(w, u16, @intCast(g.width));
    try w.writeByte(@intCast(g.components));
    if (g.components == 1) {
        try w.writeAll(&.{ 1, 0x11, 0 });
    } else if (g.components == 4) {
        try w.writeAll(&.{ 1, 0x11, 0, 2, 0x11, 0, 3, 0x11, 0, 4, 0x11, 0 });
    } else {
        try w.writeAll(&.{ 1, @as(u8, @intCast(g.sub)) << 4 | @as(u8, @intCast(g.sub)), 0, 2, 0x11, 1, 3, 0x11, 1 });
    }
    for (0..if (g.components == 3) 2 else 1) |t| {
        try writeHuffman(w, 0x00 | @as(u8, @intCast(t)), dc_spec[t]);
        try writeHuffman(w, 0x10 | @as(u8, @intCast(t)), ac_spec[t]);
    }
    if (g.bands > 1) {
        try w.writeAll(&.{ 0xff, 0xdd, 0, 4 });
        try writeInt(w, u16, @intCast(g.band_mcu_rows * g.mcus_x));
    }
    // Start of scan.
    try w.writeAll(&.{ 0xff, 0xda });
    try writeInt(w, u16, 6 + 2 * @as(u16, @intCast(g.components)));
    try w.writeByte(@intCast(g.components));
    if (g.components == 1) {
        try w.writeAll(&.{ 1, 0x00 });
    } else if (g.components == 4) {
        try w.writeAll(&.{ 1, 0x00, 2, 0x00, 3, 0x00, 4, 0x00 });
    } else {
        try w.writeAll(&.{ 1, 0x00, 2, 0x11, 3, 0x11 });
    }
    try w.writeAll(&.{ 0, 63, 0 });

    // The scan: the bands, a restart marker between two.
    for (job.bands, 0..) |b, i| {
        try w.writeAll(b.data);
        if (i + 1 < job.bands.len) try w.writeAll(&.{ 0xff, 0xd0 + @as(u8, @intCast(i % 8)) });
    }
    try w.writeAll(&.{ 0xff, 0xd9 });
}

fn quantizer(q_zigzag: [64]u8) [8]V {
    var natural: [64]u8 = undefined;
    for (q_zigzag, tables.zigzag) |v, n| natural[n] = v;
    return dct.quantizer(natural);
}

fn writeInt(w: *Writer, comptime T: type, v: T) Writer.Error!void {
    var b: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &b, v, .big);
    try w.writeAll(&b);
}

fn writeQuant(w: *Writer, id: u8, q_zigzag: [64]u8) Writer.Error!void {
    try w.writeAll(&.{ 0xff, 0xdb, 0, 67, id });
    try w.writeAll(&q_zigzag);
}

fn writeHuffman(w: *Writer, class_and_id: u8, spec: Spec) Writer.Error!void {
    try w.writeAll(&.{ 0xff, 0xc4 });
    try writeInt(w, u16, @intCast(2 + 1 + 16 + spec.n));
    try w.writeByte(class_and_id);
    try w.writeAll(&spec.counts);
    try w.writeAll(spec.symbols[0..spec.n]);
}

/// The largest profile APP2 segments can carry: 255 pieces of 65 519 bytes (the piece count is
/// one byte).
const max_icc = 255 * 65519;

/// The profile in as many APP2 segments as it takes (65 519 bytes each at most).
fn writeIcc(w: *Writer, profile: []const u8) Writer.Error!void {
    const chunk = 65519;
    const count = (profile.len + chunk - 1) / chunk;
    var rest = profile;
    for (0..count) |i| {
        const n = @min(rest.len, chunk);
        try w.writeAll(&.{ 0xff, 0xe2 });
        try writeInt(w, u16, @intCast(2 + 12 + 2 + n));
        try w.writeAll("ICC_PROFILE\x00");
        try w.writeAll(&.{ @intCast(i + 1), @intCast(count) });
        try w.writeAll(rest[0..n]);
        rest = rest[n..];
    }
}

const testing = std.testing;

// --- A reader of baseline JPEG, for the tests: Huffman decoding, dequantization, a plain IDCT,
// upsampling by repetition, and the colour conversion of JFIF.

const Decoded = struct {
    width: usize,
    height: usize,
    channels: usize,
    /// 8-bit samples, rows packed, RGB, grey or CMYK (0 no ink).
    pixels: []u8,
    /// Adobe's marker seen, with transform 0.
    adobe: bool = false,
    restart_interval: usize,
    markers_seen: usize,
    sampling: u8,
    huffman_tables: usize,
    icc_len: usize,

    fn deinit(d: Decoded, gpa: Allocator) void {
        gpa.free(d.pixels);
    }
};

const HuffDecoder = struct {
    /// First code, first index and count at each length, as in the standard's decoding procedure.
    min_code: [17]i32 = @splat(-1),
    max_code: [18]i32 = @splat(-1),
    first_index: [17]usize = @splat(0),
    symbols: [256]u8 = undefined,

    fn init(counts: [16]u8, symbols: []const u8) HuffDecoder {
        var d: HuffDecoder = .{};
        @memcpy(d.symbols[0..symbols.len], symbols);
        var code: i32 = 0;
        var k: usize = 0;
        for (1..17) |len| {
            d.first_index[len] = k;
            d.min_code[len] = code;
            code += counts[len - 1];
            k += counts[len - 1];
            d.max_code[len] = if (counts[len - 1] == 0) -1 else code - 1;
            code <<= 1;
        }
        return d;
    }
};

const BitReader = struct {
    data: []const u8,
    pos: usize = 0,
    acc: u32 = 0,
    n: u5 = 0,
    /// Set on meeting a marker: no more bits come from here.
    hit_marker: bool = false,

    fn bit(r: *BitReader) !u32 {
        if (r.n == 0) {
            if (r.pos >= r.data.len) return error.Truncated;
            const byte = r.data[r.pos];
            if (byte == 0xff) {
                const next = r.data[r.pos + 1];
                if (next != 0) return error.UnexpectedMarker;
                r.pos += 2;
            } else {
                r.pos += 1;
            }
            r.acc = byte;
            r.n = 8;
        }
        r.n -= 1;
        return (r.acc >> r.n) & 1;
    }

    fn bits(r: *BitReader, count: u5) !i32 {
        var v: i32 = 0;
        for (0..count) |_| v = (v << 1) | @as(i32, @intCast(try r.bit()));
        return v;
    }

    fn decode(r: *BitReader, h: *const HuffDecoder) !u8 {
        var code: i32 = 0;
        for (1..17) |len| {
            code = (code << 1) | @as(i32, @intCast(try r.bit()));
            if (h.max_code[len] >= 0 and code <= h.max_code[len] and code >= h.min_code[len]) {
                return h.symbols[h.first_index[len] + @as(usize, @intCast(code - h.min_code[len]))];
            }
        }
        return error.BadCode;
    }

    fn extend(v: i32, size: u5) i32 {
        if (size == 0) return 0;
        return if (v < (@as(i32, 1) << (size - 1))) v - (@as(i32, 1) << size) + 1 else v;
    }

    /// Drops the bits left in the byte (the padding) and reads the marker that must follow.
    fn restart(r: *BitReader, expected: u8) !void {
        r.n = 0;
        if (r.data[r.pos] != 0xff or r.data[r.pos + 1] != 0xd0 + expected) return error.MissingRestart;
        r.pos += 2;
    }
};

fn decode(gpa: Allocator, file: []const u8) !Decoded {
    var d: Decoded = .{ .width = 0, .height = 0, .channels = 0, .pixels = &.{}, .restart_interval = 0, .markers_seen = 0, .sampling = 0x11, .huffman_tables = 0, .icc_len = 0 };
    try testing.expectEqualSlices(u8, &.{ 0xff, 0xd8 }, file[0..2]);
    var quant: [4][64]u8 = undefined;
    var dc: [4]HuffDecoder = undefined;
    var ac: [4]HuffDecoder = undefined;
    var comp_quant: [4]u8 = undefined;
    var comp_table: [4]u8 = undefined;
    var pos: usize = 2;
    var scan_start: usize = 0;
    while (pos < file.len) {
        try testing.expectEqual(@as(u8, 0xff), file[pos]);
        const marker = file[pos + 1];
        const len: usize = std.mem.readInt(u16, file[pos + 2 ..][0..2], .big);
        const seg = file[pos + 4 ..][0 .. len - 2];
        switch (marker) {
            0xe0 => {},
            0xee => {
                try testing.expectEqualSlices(u8, "Adobe", seg[0..5]);
                try testing.expectEqual(@as(u8, 0), seg[11]);
                d.adobe = true;
            },
            0xe2 => d.icc_len += seg.len - 14,
            0xdb => {
                var i: usize = 0;
                while (i < seg.len) : (i += 65) {
                    try testing.expectEqual(@as(u8, 0), seg[i] >> 4);
                    quant[seg[i] & 3] = seg[i + 1 ..][0..64].*;
                }
            },
            0xc0 => {
                try testing.expectEqual(@as(u8, 8), seg[0]);
                d.height = std.mem.readInt(u16, seg[1..3], .big);
                d.width = std.mem.readInt(u16, seg[3..5], .big);
                d.channels = seg[5];
                for (0..d.channels) |c| {
                    if (c == 0) d.sampling = seg[7];
                    comp_quant[c] = seg[8 + c * 3];
                }
            },
            0xc4 => {
                var i: usize = 0;
                while (i < seg.len) {
                    const counts = seg[i + 1 ..][0..16].*;
                    var n: usize = 0;
                    for (counts) |c| n += c;
                    const h: HuffDecoder = .init(counts, seg[i + 17 ..][0..n]);
                    const id = seg[i] & 3;
                    if (seg[i] >> 4 == 0) dc[id] = h else ac[id] = h;
                    d.huffman_tables += 1;
                    i += 17 + n;
                }
            },
            0xdd => d.restart_interval = std.mem.readInt(u16, seg[0..2], .big),
            0xda => {
                for (0..d.channels) |c| comp_table[c] = seg[1 + c * 2 + 1];
                scan_start = pos + 2 + len;
                break;
            },
            else => return error.UnexpectedMarker,
        }
        pos += 2 + len;
    }
    try testing.expectEqualSlices(u8, &.{ 0xff, 0xd9 }, file[file.len - 2 ..]);

    // Decode the scan into planes of samples.
    const hs: usize = d.sampling >> 4;
    const mcu = 8 * hs;
    const mcus_x = (d.width + mcu - 1) / mcu;
    const mcus_y = (d.height + mcu - 1) / mcu;
    const luma_w = mcus_x * mcu;
    const luma_h = mcus_y * mcu;
    const chroma_w = mcus_x * 8;
    const chroma_size = chroma_w * mcus_y * 8;
    const planes = try gpa.alloc(f32, luma_w * luma_h + 3 * chroma_size);
    defer gpa.free(planes);
    const luma = planes[0 .. luma_w * luma_h];
    const cb = planes[luma.len..][0..chroma_size];
    const cr = planes[luma.len + chroma_size ..][0..chroma_size];
    const ink = planes[luma.len + 2 * chroma_size ..][0..chroma_size];

    var r: BitReader = .{ .data = file[0 .. file.len - 2], .pos = scan_start };
    var preds: [4]i32 = @splat(0);
    var mcus_done: usize = 0;
    var restart_count: usize = 0;
    for (0..mcus_y) |my| {
        for (0..mcus_x) |mx| {
            if (d.restart_interval != 0 and mcus_done != 0 and mcus_done % d.restart_interval == 0) {
                try r.restart(@intCast(restart_count % 8));
                restart_count += 1;
                preds = @splat(0);
            }
            mcus_done += 1;
            for (0..d.channels) |c| {
                const blocks: usize = if (c == 0) hs * hs else 1;
                for (0..blocks) |b| {
                    const tbl = comp_table[c] >> 4;
                    const q = &quant[comp_quant[c]];
                    var coef: [64]f32 = @splat(0);
                    const cat = try r.decode(&dc[tbl]);
                    preds[c] += BitReader.extend(try r.bits(@intCast(cat)), @intCast(cat));
                    coef[0] = @floatFromInt(preds[c] * q[0]);
                    var k: usize = 1;
                    while (k < 64) {
                        const sym = try r.decode(&ac[tbl]);
                        if (sym == 0) break;
                        if (sym == 0xf0) {
                            k += 16; // a run of 16 zeros
                            continue;
                        }
                        k += sym >> 4;
                        const size: u5 = @intCast(sym & 15);
                        const v = BitReader.extend(try r.bits(size), size);
                        coef[tables.zigzag[k]] = @floatFromInt(v * q[k]);
                        k += 1;
                    }
                    // A plain IDCT, then into the plane.
                    const cos_table = comptime blk: {
                        var t: [8][8]f32 = undefined;
                        for (0..8) |x| {
                            for (0..8) |u| t[x][u] = @cos((2.0 * @as(f32, @floatFromInt(x)) + 1) * @as(f32, @floatFromInt(u)) * std.math.pi / 16.0);
                        }
                        break :blk t;
                    };
                    const plane, const stride, const bx, const by = if (c == 0)
                        .{ luma, luma_w, mx * mcu + (b % hs) * 8, my * mcu + (b / hs) * 8 }
                    else
                        .{ if (c == 1) cb else if (c == 2) cr else ink, chroma_w, mx * 8, my * 8 };
                    for (0..8) |y| {
                        for (0..8) |x| {
                            var sum: f32 = 0;
                            for (0..8) |v| {
                                for (0..8) |u| {
                                    const cu: f32 = if (u == 0) @floatCast(std.math.sqrt1_2) else 1;
                                    const cv: f32 = if (v == 0) @floatCast(std.math.sqrt1_2) else 1;
                                    sum += cu * cv * coef[v * 8 + u] * cos_table[x][u] * cos_table[y][v];
                                }
                            }
                            plane[(by + y) * stride + bx + x] = sum / 4 + (if (c == 0 or d.channels == 4) @as(f32, 128) else 0);
                        }
                    }
                }
            }
        }
    }
    d.markers_seen = restart_count;
    // The file's own end: after the last MCU only padding bits and the end marker remain.
    try testing.expectEqual(file.len - 2, r.pos);

    const out = try gpa.alloc(u8, d.width * d.height * d.channels);
    for (0..d.height) |y| {
        for (0..d.width) |x| {
            const yy = luma[y * luma_w + x];
            if (d.channels == 1) {
                out[y * d.width + x] = clamp8(yy);
            } else if (d.channels == 4) {
                const at = y * chroma_w + x;
                const px = out[(y * d.width + x) * 4 ..][0..4];
                for (px, [4]f32{ yy, cb[at], cr[at], ink[at] }) |*o, v| o.* = 255 - clamp8(v);
            } else {
                const u = cb[(y / hs) * chroma_w + x / hs];
                const v = cr[(y / hs) * chroma_w + x / hs];
                const px = out[(y * d.width + x) * 3 ..][0..3];
                px[0] = clamp8(yy + 1.402 * v);
                px[1] = clamp8(yy - 0.344136 * u - 0.714136 * v);
                px[2] = clamp8(yy + 1.772 * u);
            }
        }
    }
    d.pixels = out;
    return d;
}

fn clamp8(v: f32) u8 {
    return @intFromFloat(std.math.clamp(@round(v), 0, 255));
}

/// PSNR in dB between a raster (8 or 16 bits, scaled to 8) and decoded samples.
fn psnr(raster: Raster, pixels: []const u8) f64 {
    var sum: f64 = 0;
    switch (raster.samples) {
        .@"8" => |s| for (s, pixels) |a, b| {
            const e = @as(f64, @floatFromInt(a)) - @as(f64, @floatFromInt(b));
            sum += e * e;
        },
        .@"16" => |s| for (s, pixels) |a, b| {
            const e = @as(f64, @floatFromInt(a)) / 257.0 - @as(f64, @floatFromInt(b));
            sum += e * e;
        },
    }
    const mse = sum / @as(f64, @floatFromInt(pixels.len));
    return if (mse == 0) 99 else 10 * std.math.log10(255.0 * 255.0 / mse);
}

/// A photograph-like picture: gradients, soft shapes and grain.
fn testPicture(gpa: Allocator, width: u32, height: u32, channels: Raster.Channels, bits: Raster.Depth, seed: u64) !Raster.Owned {
    const n = @as(usize, width) * height * channels.count();
    var prng = std.Random.DefaultPrng.init(seed);
    const rand = prng.random();
    const out: Raster.Owned = .{ .width = width, .height = height, .channels = channels, .samples = switch (bits) {
        .@"8" => .{ .@"8" = try gpa.alloc(u8, n) },
        .@"16" => .{ .@"16" = try gpa.alloc(u16, n) },
    } };
    switch (out.samples) {
        inline else => |s, t| {
            const max: f32 = if (t == .@"8") 255 else 65535;
            for (s, 0..) |*v, i| {
                const c = i % channels.count();
                const x: f32 = @floatFromInt((i / channels.count()) % width);
                const y: f32 = @floatFromInt((i / channels.count()) / width);
                const field = 0.5 + 0.25 * @sin(x / 23.0 + @as(f32, @floatFromInt(c))) + 0.2 * @cos(y / 17.0 - x / 41.0);
                const grain = (rand.float(f32) - 0.5) * 0.03;
                v.* = @intFromFloat(std.math.clamp((field + grain) * max, 0, max));
            }
        },
    }
    return out;
}

fn encodeToBytes(gpa: Allocator, raster: Raster, options: Options) ![]u8 {
    var out: Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    try encode(gpa, testing.io, &out.writer, raster, options);
    return out.toOwnedSlice();
}

test "every format reads back close to the original" {
    const gpa = testing.allocator;
    for ([_]Raster.Channels{ .grey, .rgb, .cmyk }) |channels| {
        for ([_]Raster.Depth{ .@"8", .@"16" }) |bits| {
            for ([_]Subsampling{ .@"4:4:4", .@"4:2:0" }) |sub| {
                // Not a multiple of the MCU either way, and tall enough for several bands.
                var pic = try testPicture(gpa, 77, 1000, channels, bits, 3);
                defer pic.deinit(gpa);
                for ([_]bool{ true, false }) |optimize| {
                    const file = try encodeToBytes(gpa, pic.raster(), .{ .quality = 95, .subsampling = sub, .optimize = optimize, .band_pixels = 8192 });
                    defer gpa.free(file);
                    const d = try decode(gpa, file);
                    defer d.deinit(gpa);
                    try testing.expectEqual(@as(usize, 77), d.width);
                    try testing.expectEqual(@as(usize, 1000), d.height);
                    try testing.expectEqual(channels.count(), d.channels);
                    try testing.expectEqual(channels == .cmyk, d.adobe);
                    try testing.expect(d.restart_interval != 0);
                    try testing.expect(d.markers_seen != 0);
                    const quality = psnr(pic.raster(), d.pixels);
                    try testing.expect(quality > 38);
                }
            }
        }
    }
}

test "quality moves size and fidelity the right way; optimized tables are smaller" {
    const gpa = testing.allocator;
    var pic = try testPicture(gpa, 200, 150, .rgb, .@"8", 9);
    defer pic.deinit(gpa);
    var last_size: usize = 0;
    var last_psnr: f64 = 0;
    for ([_]u8{ 30, 60, 90 }) |q| {
        const file = try encodeToBytes(gpa, pic.raster(), .{ .quality = q });
        defer gpa.free(file);
        const d = try decode(gpa, file);
        defer d.deinit(gpa);
        const p = psnr(pic.raster(), d.pixels);
        try testing.expect(file.len > last_size and p > last_psnr);
        last_size = file.len;
        last_psnr = p;
    }
    const standard = try encodeToBytes(gpa, pic.raster(), .{ .optimize = false });
    defer gpa.free(standard);
    const optimized = try encodeToBytes(gpa, pic.raster(), .{ .optimize = true });
    defer gpa.free(optimized);
    try testing.expect(optimized.len < standard.len);
}

test "the same file whatever the threads" {
    const gpa = testing.allocator;
    var pic = try testPicture(gpa, 300, 900, .rgb, .@"16", 4);
    defer pic.deinit(gpa);
    var reference: ?[]u8 = null;
    defer if (reference) |r| gpa.free(r);
    for ([_]usize{ 1, 2, 5, 16 }) |threads| {
        const file = try encodeToBytes(gpa, pic.raster(), .{ .threads = threads, .subsampling = .@"4:2:0", .band_pixels = 16384 });
        if (reference) |r| {
            defer gpa.free(file);
            try testing.expectEqualSlices(u8, r, file);
        } else {
            reference = file;
        }
    }
}

test "tiny pictures, flat and extreme values" {
    const gpa = testing.allocator;
    for ([_]struct { u32, u32 }{ .{ 1, 1 }, .{ 7, 3 }, .{ 8, 8 }, .{ 9, 17 }, .{ 33, 1 } }) |size| {
        for ([_]Raster.Channels{ .grey, .rgb }) |channels| {
            const n = size[0] * size[1] * channels.count();
            const samples = try gpa.alloc(u8, n);
            defer gpa.free(samples);
            // Black and white in a checker: the biggest coefficients there are.
            for (samples, 0..) |*s, i| s.* = if ((i / channels.count() + i / channels.count() / size[0]) % 2 == 0) 0 else 255;
            const r: Raster = .{ .width = size[0], .height = size[1], .channels = channels, .samples = .{ .@"8" = samples } };
            for ([_]u8{ 1, 100 }) |q| {
                for ([_]Subsampling{ .@"4:4:4", .@"4:2:0" }) |sub| {
                    const file = try encodeToBytes(gpa, r, .{ .quality = q, .subsampling = sub });
                    defer gpa.free(file);
                    const d = try decode(gpa, file);
                    d.deinit(gpa);
                }
            }
        }
    }
    // Flat grey: everything is DC.
    const flat: [192]u8 = @splat(128);
    const r: Raster = .{ .width = 8, .height = 8, .channels = .rgb, .samples = .{ .@"8" = &flat } };
    const file = try encodeToBytes(gpa, r, .{});
    defer gpa.free(file);
    const d = try decode(gpa, file);
    defer d.deinit(gpa);
    for (d.pixels) |p| try testing.expect(p >= 127 and p <= 129);
}

test "0xff bytes in the scan are stuffed" {
    const gpa = testing.allocator;
    // Noise at quality 100 makes long codes of mostly ones often enough.
    const n = 64 * 64 * 3;
    const samples = try gpa.alloc(u8, n);
    defer gpa.free(samples);
    var prng = std.Random.DefaultPrng.init(77);
    prng.random().bytes(samples);
    const r: Raster = .{ .width = 64, .height = 64, .channels = .rgb, .samples = .{ .@"8" = samples } };
    const file = try encodeToBytes(gpa, r, .{ .quality = 100, .optimize = false });
    defer gpa.free(file);
    var stuffed: usize = 0;
    var i: usize = 2;
    while (i + 1 < file.len - 2) : (i += 1) {
        if (file[i] == 0xff and file[i + 1] == 0x00) stuffed += 1;
    }
    try testing.expect(stuffed > 0);
    const d = try decode(gpa, file);
    d.deinit(gpa);
}

test "an ICC profile is embedded, in pieces if long" {
    const gpa = testing.allocator;
    var pic = try testPicture(gpa, 16, 16, .rgb, .@"8", 1);
    defer pic.deinit(gpa);
    const big = try gpa.alloc(u8, 150_000);
    defer gpa.free(big);
    @memset(big, 0);
    std.mem.writeInt(u32, big[0..4], @intCast(big.len), .big);
    big[36..40].* = "acsp".*;
    const file = try encodeToBytes(gpa, pic.raster(), .{ .color = .{ .icc = .{ .data = big } } });
    defer gpa.free(file);
    const d = try decode(gpa, file);
    defer d.deinit(gpa);
    try testing.expectEqual(@as(usize, 150_000), d.icc_len);
}

test "an ICC profile too long for APP2 segments is refused, the longest one is not" {
    const gpa = testing.allocator;
    var pic = try testPicture(gpa, 8, 8, .rgb, .@"8", 1);
    defer pic.deinit(gpa);
    for ([_]usize{ max_icc + 1, max_icc }) |len| {
        const profile = try gpa.alloc(u8, len);
        defer gpa.free(profile);
        @memset(profile, 0);
        std.mem.writeInt(u32, profile[0..4], @intCast(len), .big);
        profile[36..40].* = "acsp".*;
        var out: Writer.Allocating = .init(gpa);
        defer out.deinit();
        const result = encode(gpa, testing.io, &out.writer, pic.raster(), .{ .color = .{ .icc = .{ .data = profile } } });
        if (len > max_icc) {
            try testing.expectError(error.InvalidProfile, result);
        } else {
            try result;
            const d = try decode(gpa, out.written());
            defer d.deinit(gpa);
            try testing.expectEqual(len, d.icc_len);
        }
    }
}

test "refused: quality out of range, bad raster" {
    const gpa = testing.allocator;
    var pic = try testPicture(gpa, 8, 8, .rgb, .@"8", 1);
    defer pic.deinit(gpa);
    var out: Writer.Allocating = .init(gpa);
    defer out.deinit();
    try testing.expectError(error.InvalidQuality, encode(gpa, testing.io, &out.writer, pic.raster(), .{ .quality = 0 }));
    try testing.expectError(error.InvalidQuality, encode(gpa, testing.io, &out.writer, pic.raster(), .{ .quality = 101 }));
    var bad = pic.raster();
    bad.width = 9;
    try testing.expectError(error.InvalidRaster, encode(gpa, testing.io, &out.writer, bad, .{}));
}

test "optimal tables are valid for the standard's rules" {
    var prng = std.Random.DefaultPrng.init(5);
    const rand = prng.random();
    for (0..200) |_| {
        var freq: [256]u32 = @splat(0);
        const used = rand.intRangeAtMost(usize, 1, 256);
        for (0..used) |_| freq[rand.uintLessThan(usize, 256)] += rand.intRangeAtMost(u32, 1, if (rand.boolean()) 5 else 1 << 24);
        const spec = Spec.optimal(&freq);
        var kraft: u32 = 0;
        var total: usize = 0;
        for (spec.counts, 1..) |c, len| {
            kraft += @as(u32, c) << @intCast(16 - len);
            total += c;
        }
        var distinct: usize = 0;
        for (freq) |f| distinct += @intFromBool(f != 0);
        try testing.expectEqual(distinct, total);
        try testing.expectEqual(spec.n, total);
        try testing.expect(kraft < 65536); // not complete: the all-ones code stays free
        // Every used symbol is listed.
        for (freq, 0..) |f, s| {
            if (f != 0) try testing.expect(std.mem.indexOfScalar(u8, spec.symbols[0..spec.n], @intCast(s)) != null);
        }
    }
}

test "failing allocations end cleanly" {
    const Run = struct {
        fn run(gpa: Allocator, pic: Raster) !void {
            var out: Writer.Allocating = .init(gpa);
            defer out.deinit();
            // One thread: the failing allocator is not meant to be called from several.
            encode(gpa, testing.io, &out.writer, pic, .{ .threads = 1, .subsampling = .@"4:2:0" }) catch |err| switch (err) {
                error.WriteFailed => return error.OutOfMemory, // an allocating writer fails only so
                else => |e| return e,
            };
        }
    };
    var pic = try testPicture(testing.allocator, 40, 40, .rgb, .@"8", 2);
    defer pic.deinit(testing.allocator);
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{pic.raster()});
}

/// A raster out of bytes: the first four choose the size and format, the rest are the samples.
fn fuzzRaster(gpa: Allocator, bytes: []const u8) !?Raster.Owned {
    if (bytes.len < 5) return null;
    const width: u32 = 1 + bytes[0] % 40;
    const height: u32 = 1 + bytes[1] % 40;
    const channels: Raster.Channels = switch (bytes[2] % 3) {
        0 => .grey,
        1 => .rgb,
        else => .cmyk,
    };
    const bits: Raster.Depth = if (bytes[2] & 2 == 0) .@"8" else .@"16";
    const n = @as(usize, width) * height * channels.count();
    const rest = bytes[4..];
    const out: Raster.Owned = .{ .width = width, .height = height, .channels = channels, .samples = switch (bits) {
        .@"8" => .{ .@"8" = try gpa.alloc(u8, n) },
        .@"16" => .{ .@"16" = try gpa.alloc(u16, n) },
    } };
    switch (out.samples) {
        .@"8" => |s| for (s, 0..) |*v, i| {
            v.* = rest[i % rest.len] +% @as(u8, @truncate(i / rest.len));
        },
        .@"16" => |s| for (s, 0..) |*v, i| {
            v.* = @as(u16, rest[i % rest.len]) << 8 | rest[(i + 1) % rest.len];
        },
    }
    return out;
}

fn fuzzOne(gpa: Allocator, bytes: []const u8) anyerror!void {
    var pic = (try fuzzRaster(gpa, bytes)) orelse return;
    defer pic.deinit(gpa);
    const q: u8 = 1 + bytes[3] % 100;
    const sub: Subsampling = if (bytes[3] & 0x80 == 0) .@"4:4:4" else .@"4:2:0";
    const file = try encodeToBytes(gpa, pic.raster(), .{ .quality = q, .subsampling = sub, .optimize = bytes[3] & 0x40 == 0, .band_pixels = 256, .threads = 1 });
    defer gpa.free(file);
    // Whatever the samples, the file must be a valid scan of the right size.
    const d = decode(gpa, file) catch @panic("the JPEG written does not decode");
    defer d.deinit(gpa);
    if (d.width != pic.width or d.height != pic.height) @panic("the JPEG written has the wrong size");
}

test "fuzz: any samples give a decodable file" {
    try core.testing.fuzzParser(fuzzOne, &.{
        &.{ 7, 9, 1, 0x95, 1, 2, 3, 4, 5, 6, 7 },
        &.{ 30, 30, 3, 0xc5, 255, 0, 255, 0, 255, 0, 255, 0 },
        &.{ 12, 3, 0, 100, 17 },
    });
}
