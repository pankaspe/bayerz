//! PNG writer: grey or RGB, 8 or 16 bits. The image is cut into bands of rows. Each band is
//! filtered and compressed on its own thread (it still matches into the 32 KiB before it, see
//! `deflate`) and becomes its own IDAT chunks, so the work, the CRCs included, runs in
//! parallel and the output is the same whatever the number of threads. Allocation happens
//! before the threads start.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Writer = Io.Writer;
const core = @import("bz_core");
const deflate = @import("deflate.zig");
const filter = @import("png_filter.zig");
const Raster = @import("Raster.zig");
const color_mod = @import("color.zig");
const Color = color_mod.Color;
const exif = @import("exif.zig");

pub const Filter = enum {
    /// Each row gets the filter that scores best.
    adaptive,
    none,
    sub,
    up,
    average,
    paeth,
};

pub const Options = struct {
    level: deflate.Level = .default,
    filter: Filter = .adaptive,
    color: Color = .untagged,
    /// Written in an eXIf chunk, the picture's size set from the raster.
    metadata: ?*const exif.Fields = null,
    /// Threads to use; null for one per CPU.
    threads: ?usize = null,
};

pub const Error = Raster.Error || Color.Error || exif.Error || Allocator.Error || Writer.Error || Io.Cancelable || error{
    /// PNG holds grey and RGB only.
    CmykUnsupported,
};

const signature = "\x89PNG\r\n\x1a\n";

/// Bytes of filtered data in a band, about: small enough to balance the threads and bound the
/// memory, large enough that matching into the band before it costs little. Fixed, so the
/// file does not depend on the number of threads (or on the machine).
const band_target = 1 << 20;

pub fn encode(gpa: Allocator, io: Io, w: *Writer, raster: Raster, options: Options) Error!void {
    try raster.validate();
    if (raster.channels == .cmyk) return error.CmykUnsupported;
    try options.color.validate();
    const metadata = try exif.forRaster(gpa, options.metadata, raster, false);
    defer if (metadata) |m| gpa.free(m);
    const height: usize = raster.height;
    const row_bytes = raster.rowBytes();
    const stride = row_bytes + 1;
    const bpp = raster.channels.count() * @as(usize, if (raster.depth() == .@"16") 2 else 1);

    // Geometry of the bands.
    const cpus = options.threads orelse core.parallel.cpuCount();
    const band_rows = @max(1, band_target / stride);
    const bands = (height + band_rows - 1) / band_rows;
    const history_rows = (window_bytes + stride - 1) / stride;
    const workers = @max(1, @min(cpus, bands));

    var job: Job = .{
        .raster = raster,
        .level = options.level,
        .kind = options.filter,
        .bpp = bpp,
        .stride = stride,
        .band_rows = band_rows,
        .history_rows = history_rows,
        .bands = undefined,
        .workers = undefined,
    };
    job.bands = try gpa.alloc(Band, bands);
    defer gpa.free(job.bands);
    var made_bands: usize = 0;
    defer for (job.bands[0..made_bands]) |b| gpa.free(b.buf);
    for (job.bands, 0..) |*b, i| {
        const rows = @min(band_rows, height - i * band_rows);
        // Chunk header, zlib header, data, zlib trailer, CRC.
        b.* = .{ .buf = try gpa.alloc(u8, 8 + 2 + deflate.boundSize(rows * stride) + 4 + 4), .rows = rows };
        made_bands += 1;
    }
    job.workers = try gpa.alloc(Worker, workers);
    defer gpa.free(job.workers);
    var made_workers: usize = 0;
    defer for (job.workers[0..made_workers]) |*wk| wk.deinit(gpa);
    for (job.workers) |*wk| {
        wk.* = try .init(gpa, (band_rows + history_rows) * stride, row_bytes);
        made_workers += 1;
    }

    try core.parallel.forWorkers(io, workers, &job, Job.work);

    // The checksum of the whole stream, and the end of the last chunk.
    var adler = job.bands[0].adler;
    for (job.bands[1..]) |b| adler = deflate.adlerCombine(adler, b.adler, b.rows * stride);
    const last = &job.bands[bands - 1];
    std.mem.writeInt(u32, last.buf[8 + last.len ..][0..4], adler, .big);
    last.len += 4;
    last.crc.update(last.buf[8 + last.len - 4 ..][0..4]);

    // The file.
    try w.writeAll(signature);
    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], raster.width, .big);
    std.mem.writeInt(u32, ihdr[4..8], raster.height, .big);
    ihdr[8] = if (raster.depth() == .@"16") 16 else 8;
    ihdr[9] = if (raster.channels == .rgb) 2 else 0;
    ihdr[10] = 0; // deflate
    ihdr[11] = 0; // adaptive filtering
    ihdr[12] = 0; // not interlaced
    try writeChunk(w, "IHDR", &ihdr);
    try writeColorChunks(gpa, w, options.color);
    if (metadata) |m| try writeChunk(w, "eXIf", m);
    for (job.bands) |*b| {
        std.mem.writeInt(u32, b.buf[0..4], @intCast(b.len), .big);
        b.buf[4..8].* = "IDAT".*;
        std.mem.writeInt(u32, b.buf[8 + b.len ..][0..4], b.crc.final(), .big);
        try w.writeAll(b.buf[0 .. 8 + b.len + 4]);
    }
    try writeChunk(w, "IEND", "");
}

/// How far back a match may reach.
const window_bytes = 32768;

const Crc = std.hash.crc.@"CRC-32/ISO-HDLC";

/// One band: its rows, and what its worker made of them.
const Band = struct {
    /// The IDAT chunk: 8 bytes of header, `len` bytes of data, 4 of CRC (room kept past it for
    /// the checksum that closes the zlib stream, in the last band).
    buf: []u8,
    rows: usize,
    len: usize = 0,
    crc: Crc = .init(),
    adler: u32 = 1,
};

const Worker = struct {
    scratch: *deflate.Scratch,
    /// The filtered rows of the band and of the rows before it that stand for the history.
    filtered: []u8,
    /// Five rows of working room, cut up as the fields below.
    mem: []u8,
    /// Raw bytes of the current and the previous row (16-bit samples swapped to big-endian);
    /// 8-bit rows are used straight from the raster.
    rows: [2][]u8,
    /// The rows the adaptive filter tries, one holding the best so far.
    candidate: [2][]u8,
    /// The row of zeros above the first row.
    zero: []u8,

    fn init(gpa: Allocator, filtered_len: usize, n: usize) Allocator.Error!Worker {
        const scratch = try deflate.Scratch.create(gpa);
        errdefer scratch.destroy(gpa);
        const filtered = try gpa.alloc(u8, filtered_len);
        errdefer gpa.free(filtered);
        const mem = try gpa.alloc(u8, n * 5);
        @memset(mem[4 * n ..], 0);
        return .{
            .scratch = scratch,
            .filtered = filtered,
            .mem = mem,
            .rows = .{ mem[0..n], mem[n .. 2 * n] },
            .candidate = .{ mem[2 * n .. 3 * n], mem[3 * n .. 4 * n] },
            .zero = mem[4 * n ..],
        };
    }

    fn deinit(wk: *Worker, gpa: Allocator) void {
        gpa.free(wk.mem);
        gpa.free(wk.filtered);
        wk.scratch.destroy(gpa);
    }
};

const Job = struct {
    raster: Raster,
    level: deflate.Level,
    kind: Filter,
    bpp: usize,
    stride: usize,
    band_rows: usize,
    history_rows: usize,
    bands: []Band,
    workers: []Worker,
    next: std.atomic.Value(usize) = .init(0),

    fn work(job: *Job, worker: usize) void {
        while (true) {
            const b = job.next.fetchAdd(1, .monotonic);
            if (b >= job.bands.len) return;
            job.band(&job.workers[worker], b);
        }
    }

    /// Raw bytes of row `y`, in PNG's byte order.
    fn rowBytes(job: *const Job, wk: *Worker, y: usize, slot: u1) []const u8 {
        const n = job.raster.rowSamples();
        switch (job.raster.samples) {
            .@"8" => |s| return s[y * n ..][0..n],
            .@"16" => |s| {
                const dst = wk.rows[slot];
                const src = s[y * n ..][0..n];
                for (src, 0..) |v, i| std.mem.writeInt(u16, dst[i * 2 ..][0..2], v, .big);
                return dst;
            },
        }
    }

    fn band(job: *Job, wk: *Worker, index: usize) void {
        const b = &job.bands[index];
        const stride = job.stride;
        const first = index * job.band_rows;
        // Rows before the band are filtered again, only to be matched against: they must come
        // out exactly as the previous band's did, which they do, as a row's filter depends on
        // the raw rows only.
        const from = first -| job.history_rows;
        var slot: u1 = 0;
        var prev: []const u8 = undefined;
        if (from > 0) {
            prev = job.rowBytes(wk, from - 1, slot);
            slot ^= 1;
        } else {
            prev = wk.zero;
        }
        for (from..first + b.rows) |y| {
            const cur = job.rowBytes(wk, y, slot);
            job.filterRow(wk, cur, prev, wk.filtered[(y - from) * stride ..][0..stride]);
            prev = cur;
            slot ^= 1;
        }
        const data = wk.filtered[0 .. (first + b.rows - from) * stride];
        const start = (first - from) * stride;
        b.adler = std.hash.Adler32.hash(data[start..]);

        const payload = b.buf[8..];
        var len: usize = 0;
        if (index == 0) {
            payload[0..2].* = deflate.zlibHeader(job.level);
            len = 2;
        }
        len += deflate.compress(wk.scratch, job.level, payload[len..], data, start, index == job.bands.len - 1);
        b.len = len;
        b.crc = .init();
        b.crc.update("IDAT");
        b.crc.update(payload[0..len]);
    }

    /// Writes the filter type and the filtered `cur` into `out`.
    fn filterRow(job: *const Job, wk: *Worker, cur: []const u8, prev: []const u8, out: []u8) void {
        const bpp = job.bpp;
        const kinds = [_]filter.Kind{ .none, .sub, .up, .average, .paeth };
        switch (job.kind) {
            .adaptive => {
                var best_score: u32 = std.math.maxInt(u32);
                var best: filter.Kind = .none;
                var trying: u1 = 0;
                for (kinds) |k| {
                    const score = filter.apply(k, bpp, cur, prev, wk.candidate[trying]);
                    if (score < best_score) {
                        best_score = score;
                        best = k;
                        trying ^= 1; // keep this one, try the next into the other
                    }
                }
                out[0] = @backingInt(best);
                @memcpy(out[1..], wk.candidate[trying ^ 1]);
            },
            inline else => |tag| {
                const k: filter.Kind = comptime switch (tag) {
                    .adaptive => unreachable,
                    .none => .none,
                    .sub => .sub,
                    .up => .up,
                    .average => .average,
                    .paeth => .paeth,
                };
                out[0] = @backingInt(k);
                _ = filter.apply(k, bpp, cur, prev, out[1..]);
            },
        }
    }
};

fn writeChunk(w: *Writer, kind: *const [4]u8, data: []const u8) Writer.Error!void {
    var header: [8]u8 = undefined;
    std.mem.writeInt(u32, header[0..4], @intCast(data.len), .big);
    header[4..8].* = kind.*;
    var crc: Crc = .init();
    crc.update(kind);
    crc.update(data);
    var trailer: [4]u8 = undefined;
    std.mem.writeInt(u32, &trailer, crc.final(), .big);
    try w.writeAll(&header);
    try w.writeAll(data);
    try w.writeAll(&trailer);
}

fn writeColorChunks(gpa: Allocator, w: *Writer, color: Color) (Allocator.Error || Writer.Error)!void {
    switch (color) {
        .untagged => {},
        .srgb => {
            try writeChunk(w, "sRGB", &.{0}); // perceptual intent
            // What the specification asks for next to sRGB, for decoders that read neither.
            try writeChunk(w, "gAMA", &.{ 0x00, 0x00, 0xb1, 0x8f }); // 45455
            try writeChunk(w, "cHRM", &.{
                0x00, 0x00, 0x7a, 0x26, 0x00, 0x00, 0x80, 0x84, // white 0.3127 0.3290
                0x00, 0x00, 0xfa, 0x00, 0x00, 0x00, 0x80, 0xe8, // red 0.64 0.33
                0x00, 0x00, 0x75, 0x30, 0x00, 0x00, 0xea, 0x60, // green 0.30 0.60
                0x00, 0x00, 0x3a, 0x98, 0x00, 0x00, 0x17, 0x70, // blue 0.15 0.06
            });
        },
        .icc => |profile| {
            const z = try deflate.zlibCompress(gpa, .default, profile.data);
            defer gpa.free(z);
            const name = profile.name();
            const data = try gpa.alloc(u8, name.len + 2 + z.len);
            defer gpa.free(data);
            @memcpy(data[0..name.len], name);
            data[name.len] = 0; // end of the name
            data[name.len + 1] = 0; // deflate
            @memcpy(data[name.len + 2 ..], z);
            try writeChunk(w, "iCCP", data);
        },
    }
}

const testing = std.testing;

/// What a PNG reader gets from a file of ours: the tests' own, minimal decoder (std inflates).
const Decoded = struct {
    width: u32,
    height: u32,
    bit_depth: u8,
    colour_type: u8,
    /// Raw rows, unfiltered, big-endian samples.
    pixels: []u8,
    chunk_kinds: [][4]u8,

    fn deinit(d: Decoded, gpa: Allocator) void {
        gpa.free(d.pixels);
        gpa.free(d.chunk_kinds);
    }
};

fn decode(gpa: Allocator, file: []const u8) !Decoded {
    try testing.expectEqualSlices(u8, signature, file[0..8]);
    var pos: usize = 8;
    var kinds: std.ArrayList([4]u8) = .empty;
    errdefer kinds.deinit(gpa);
    var idat: std.ArrayList(u8) = .empty;
    defer idat.deinit(gpa);
    var width: u32 = 0;
    var height: u32 = 0;
    var depth: u8 = 0;
    var colour: u8 = 0;
    var ended = false;
    while (pos < file.len) {
        const len = std.mem.readInt(u32, file[pos..][0..4], .big);
        const kind = file[pos + 4 ..][0..4];
        const data = file[pos + 8 ..][0..len];
        const crc = std.mem.readInt(u32, file[pos + 8 + len ..][0..4], .big);
        try testing.expectEqual(Crc.hash(file[pos + 4 ..][0 .. 4 + len]), crc);
        try kinds.append(gpa, kind.*);
        if (std.mem.eql(u8, kind, "IHDR")) {
            width = std.mem.readInt(u32, data[0..4], .big);
            height = std.mem.readInt(u32, data[4..8], .big);
            depth = data[8];
            colour = data[9];
        } else if (std.mem.eql(u8, kind, "IDAT")) {
            try idat.appendSlice(gpa, data);
        } else if (std.mem.eql(u8, kind, "IEND")) {
            ended = true;
        }
        pos += 12 + len;
    }
    try testing.expect(ended);
    try testing.expectEqual(file.len, pos);

    var in: Io.Reader = .fixed(idat.items);
    var dec: std.compress.flate.Decompress = .init(&in, .zlib, &.{});
    const filtered = try dec.reader.allocRemaining(gpa, .unlimited);
    defer gpa.free(filtered);
    const channels: usize = if (colour == 2) 3 else 1;
    const bpp = channels * depth / 8;
    const row_bytes = width * bpp;
    try testing.expectEqual((row_bytes + 1) * height, filtered.len);
    const pixels = try gpa.alloc(u8, row_bytes * height);
    errdefer gpa.free(pixels);
    const zero = try gpa.alloc(u8, row_bytes);
    defer gpa.free(zero);
    @memset(zero, 0);
    for (0..height) |y| {
        const row = pixels[y * row_bytes ..][0..row_bytes];
        @memcpy(row, filtered[y * (row_bytes + 1) + 1 ..][0..row_bytes]);
        const prev = if (y == 0) zero else pixels[(y - 1) * row_bytes ..][0..row_bytes];
        filter.unfilter(@fromBackingInt(@intCast(filtered[y * (row_bytes + 1)])), bpp, row, prev);
    }
    return .{ .width = width, .height = height, .bit_depth = depth, .colour_type = colour, .pixels = pixels, .chunk_kinds = try kinds.toOwnedSlice(gpa) };
}

/// A picture with smooth areas, edges and some grain.
fn testPicture(gpa: Allocator, width: u32, height: u32, channels: Raster.Channels, bits: Raster.Depth, seed: u64) !Raster.Owned {
    const n = @as(usize, width) * height * channels.count();
    var prng = std.Random.DefaultPrng.init(seed);
    const rand = prng.random();
    const out: Raster.Owned = .{ .width = width, .height = height, .channels = channels, .samples = switch (bits) {
        .@"8" => .{ .@"8" = try gpa.alloc(u8, n) },
        .@"16" => .{ .@"16" = try gpa.alloc(u16, n) },
    } };
    switch (out.samples) {
        inline else => |s, tag| {
            const max: u32 = if (tag == .@"8") 255 else 65535;
            for (s, 0..) |*v, i| {
                const x = (i / channels.count()) % width;
                const y = (i / channels.count()) / width;
                const base = (x * 3 + y * 2 + (i % channels.count()) * 40) * max / 1000 % max;
                const edge: u32 = if ((x / 17 + y / 11) % 2 == 0) max / 8 else 0;
                v.* = @intCast(@min(max, base + edge + rand.uintLessThan(u32, max / 64 + 1)));
            }
        },
    }
    return out;
}

fn expectPng(file: []const u8, raster: Raster) !void {
    const d = try decode(testing.allocator, file);
    defer d.deinit(testing.allocator);
    try testing.expectEqual(raster.width, d.width);
    try testing.expectEqual(raster.height, d.height);
    try testing.expectEqual(@as(u8, @backingInt(raster.depth())), d.bit_depth);
    try testing.expectEqual(@as(u8, if (raster.channels == .rgb) 2 else 0), d.colour_type);
    switch (raster.samples) {
        .@"8" => |s| try testing.expectEqualSlices(u8, s, d.pixels),
        .@"16" => |s| {
            try testing.expectEqual(s.len * 2, d.pixels.len);
            for (s, 0..) |v, i| try testing.expectEqual(v, std.mem.readInt(u16, d.pixels[i * 2 ..][0..2], .big));
        },
    }
}

test "every format, level and filter reads back exactly" {
    const gpa = testing.allocator;
    for ([_]Raster.Channels{ .grey, .rgb }) |channels| {
        for ([_]Raster.Depth{ .@"8", .@"16" }) |bits| {
            var pic = try testPicture(gpa, 91, 53, channels, bits, 4);
            defer pic.deinit(gpa);
            for ([_]deflate.Level{ .store, .fast, .default, .best }) |level| {
                for ([_]Filter{ .adaptive, .none, .sub, .up, .average, .paeth }) |f| {
                    var out: Writer.Allocating = .init(gpa);
                    defer out.deinit();
                    try encode(gpa, testing.io, &out.writer, pic.raster(), .{ .level = level, .filter = f });
                    try expectPng(out.written(), pic.raster());
                }
            }
        }
    }
}

test "bands: the same file whatever the threads, and valid across band borders" {
    const gpa = testing.allocator;
    // Large enough for several bands, narrow so history spans several rows.
    var pic = try testPicture(gpa, 700, 1500, .rgb, .@"16", 8);
    defer pic.deinit(gpa);
    var reference: ?[]u8 = null;
    defer if (reference) |r| gpa.free(r);
    for ([_]usize{ 1, 2, 3, 8 }) |threads| {
        var out: Writer.Allocating = .init(gpa);
        defer out.deinit();
        try encode(gpa, testing.io, &out.writer, pic.raster(), .{ .threads = threads, .color = .srgb });
        try expectPng(out.written(), pic.raster());
        if (reference) |r| {
            try testing.expectEqualSlices(u8, r, out.written());
        } else {
            reference = try gpa.dupe(u8, out.written());
        }
    }
}

test "chunks: sRGB, ICC, none" {
    const gpa = testing.allocator;
    var pic = try testPicture(gpa, 8, 8, .rgb, .@"8", 1);
    defer pic.deinit(gpa);
    var out: Writer.Allocating = .init(gpa);
    defer out.deinit();
    try encode(gpa, testing.io, &out.writer, pic.raster(), .{ .color = .srgb });
    var d = try decode(gpa, out.written());
    try testing.expectEqual(6, d.chunk_kinds.len); // IHDR sRGB gAMA cHRM IDAT IEND
    try testing.expectEqualStrings("sRGB", &d.chunk_kinds[1]);
    d.deinit(gpa);

    out.clearRetainingCapacity();
    try encode(gpa, testing.io, &out.writer, pic.raster(), .{});
    d = try decode(gpa, out.written());
    try testing.expectEqual(3, d.chunk_kinds.len); // IHDR IDAT IEND
    d.deinit(gpa);

    out.clearRetainingCapacity();
    var profile: [128]u8 = undefined;
    try encode(gpa, testing.io, &out.writer, pic.raster(), .{ .color = .{ .icc = .{ .data = color_mod.testProfile(&profile) } } });
    d = try decode(gpa, out.written());
    defer d.deinit(gpa);
    try testing.expectEqualStrings("iCCP", &d.chunk_kinds[1]);
}

test "a raster that does not fit is refused" {
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const bad: Raster = .{ .width = 2, .height = 2, .channels = .rgb, .samples = .{ .@"8" = &.{ 1, 2, 3 } } };
    try testing.expectError(error.InvalidRaster, encode(testing.allocator, testing.io, &out.writer, bad, .{}));
}

test "failing allocations end cleanly" {
    const Run = struct {
        fn run(gpa: Allocator, pic: Raster) !void {
            var out: Writer.Allocating = .init(gpa);
            defer out.deinit();
            // The only way an allocating writer fails is by running out of memory.
            encode(gpa, testing.io, &out.writer, pic, .{ .color = .srgb, .threads = 2 }) catch |err| switch (err) {
                error.WriteFailed => return error.OutOfMemory,
                else => |e| return e,
            };
        }
    };
    var pic = try testPicture(testing.allocator, 40, 30, .rgb, .@"16", 2);
    defer pic.deinit(testing.allocator);
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{pic.raster()});
}

fn fuzzOne(gpa: Allocator, bytes: []const u8) anyerror!void {
    if (bytes.len < 5) return;
    const width: u32 = 1 + bytes[0] % 40;
    const height: u32 = 1 + bytes[1] % 40;
    const channels: Raster.Channels = if (bytes[2] & 1 == 0) .grey else .rgb;
    const bits: Raster.Depth = if (bytes[2] & 2 == 0) .@"8" else .@"16";
    var pic = try testPicture(gpa, width, height, channels, bits, std.mem.readInt(u32, bytes[0..4], .little));
    defer pic.deinit(gpa);
    // Overwrite the start with the bytes themselves: any values, not only smooth ones.
    switch (pic.samples) {
        .@"8" => |s| for (bytes[4..], 0..) |b, i| {
            if (i < s.len) s[i] = b;
        },
        .@"16" => |s| for (bytes[4..], 0..) |b, i| {
            if (i < s.len) s[i] = @as(u16, b) << 8 | b;
        },
    }
    const levels = [_]deflate.Level{ .store, .fast, .default, .best };
    const filters = [_]Filter{ .adaptive, .none, .sub, .up, .average, .paeth };
    var out: Writer.Allocating = .init(gpa);
    defer out.deinit();
    try encode(gpa, core.testing.fuzz_io, &out.writer, pic.raster(), .{ .level = levels[bytes[3] % 4], .filter = filters[bytes[3] / 4 % 6], .threads = 2 });
    expectPng(out.written(), pic.raster()) catch @panic("the PNG written does not read back");
}

test "fuzz: any samples read back exactly" {
    try core.testing.fuzzParser(fuzzOne, &.{
        &.{ 7, 9, 1, 5, 1, 2, 3, 4, 5, 6, 7 },
        &.{ 30, 30, 3, 0, 255, 0, 255, 0, 255, 0, 255, 0 },
    });
}
