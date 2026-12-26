//! TIFF writer: grey, RGB or CMYK (separated, ink set CMYK), 8 or 16 bits, little-endian, one directory, chunky samples in
//! strips. Strips are stored raw or as independent zlib streams (compression 8, "Deflate", with
//! the horizontal predictor), compressed in parallel: the file does not depend on the number
//! of threads.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Writer = Io.Writer;
const builtin = @import("builtin");
const core = @import("bz_core");
const deflate = @import("deflate.zig");
const Raster = @import("Raster.zig");
const color_mod = @import("color.zig");
const Color = color_mod.Color;
const exif = @import("exif.zig");

pub const Compression = enum { none, deflate };

pub const Options = struct {
    compression: Compression = .deflate,
    /// Used when compressing.
    level: deflate.Level = .default,
    /// The ICC profile is embedded when `.icc`; `.srgb` and `.untagged` write nothing (TIFF
    /// has no short form: readers assume sRGB).
    color: Color = .untagged,
    /// Written in the directory (camera, owner) and in EXIF and GPS directories it points to;
    /// the picture's size set from the raster.
    metadata: ?*const exif.Fields = null,
    /// Threads to use; null for one per CPU.
    threads: ?usize = null,
};

pub const Error = Raster.Error || Color.Error || exif.Error || error{TooLarge} || Allocator.Error || Writer.Error || Io.Cancelable;

/// Bytes of samples in a strip, about. Fixed, so the file is the same on every machine.
const strip_target = 256 << 10;

const tag = struct {
    const width = 256;
    const height = 257;
    const bits_per_sample = 258;
    const compression = 259;
    const photometric = 262;
    const strip_offsets = 273;
    const samples_per_pixel = 277;
    const rows_per_strip = 278;
    const strip_byte_counts = 279;
    const x_resolution = 282;
    const y_resolution = 283;
    const planar_configuration = 284;
    const resolution_unit = 296;
    const predictor = 317;
    const ink_set = 332;
    const icc_profile = 34675;
};
const type_short = 3;
const type_long = 4;
const type_rational = 5;
const type_undefined = 7;

pub fn encode(gpa: Allocator, io: Io, w: *Writer, raster: Raster, options: Options) Error!void {
    try raster.validate();
    try options.color.validate();
    const height: usize = raster.height;
    const row_bytes = raster.rowBytes();
    const strip_rows = @max(1, strip_target / row_bytes);
    const strips = (height + strip_rows - 1) / strip_rows;
    const compressed = options.compression == .deflate;

    var job: Job = .{
        .raster = raster,
        .level = options.level,
        .compressed = compressed,
        .strip_rows = strip_rows,
        .out = undefined,
        .workers = undefined,
    };
    job.out = try gpa.alloc(Strip, strips);
    defer gpa.free(job.out);
    var made_strips: usize = 0;
    defer for (job.out[0..made_strips]) |s| gpa.free(s.buf);
    for (job.out, 0..) |*s, i| {
        const rows = @min(strip_rows, height - i * strip_rows);
        // Compressed: room for the zlib stream and a pad byte. Raw strips are written from the raster.
        s.* = .{ .rows = rows, .buf = if (compressed) try gpa.alloc(u8, deflate.boundSize(rows * row_bytes) + 8) else &.{} };
        made_strips += 1;
    }
    if (compressed) {
        const cpus = options.threads orelse core.parallel.cpuCount();
        const workers = @max(1, @min(cpus, strips));
        job.workers = try gpa.alloc(Worker, workers);
        defer gpa.free(job.workers);
        var made: usize = 0;
        defer for (job.workers[0..made]) |*wk| wk.deinit(gpa);
        for (job.workers) |*wk| {
            wk.* = try .init(gpa, strip_rows * row_bytes);
            made += 1;
        }
        try core.parallel.forWorkers(io, workers, &job, Job.work);
    }

    // Where everything goes.
    const spp = raster.channels.count();
    const icc: []const u8 = switch (options.color) {
        .icc => |i| i.data,
        else => &.{},
    };
    var pos: u64 = 8;
    const bits_offset = pos;
    if (spp > 1) pos += 2 * spp;
    const resolution_offset = pos; // 72 / 1, for each direction
    pos += 16;
    const icc_offset = pos;
    pos += even(icc.len);
    var meta: ?exif.Block = null;
    defer if (meta) |*m| m.deinit(gpa);
    if (options.metadata) |m| {
        var own = m.*;
        own.width = null; // TIFF says it in its own tags
        own.height = null;
        own.jpeg = false;
        meta = try exif.block(gpa, &own, std.math.cast(u32, pos) orelse return error.TooLarge);
        pos += meta.?.bytes.len;
    }
    for (job.out) |*s| {
        s.offset = pos;
        s.size = if (compressed) s.len else s.rows * row_bytes;
        pos += even(s.size);
    }
    const table_offset = pos; // strip offsets, then strip byte counts
    if (strips > 1) pos += 8 * strips;
    const ifd_offset = pos;
    const meta_entries: []const exif.Entry = if (meta) |*m| m.entries() else &.{};
    const cmyk = raster.channels == .cmyk;
    const entry_count: u16 = 13 + @as(u16, @intFromBool(compressed)) + @as(u16, @intFromBool(cmyk)) + @as(u16, @intFromBool(icc.len != 0)) + @as(u16, @intCast(meta_entries.len));
    pos += 2 + 12 * @as(u64, entry_count) + 4;
    if (pos > std.math.maxInt(u32)) return error.TooLarge;

    // The file.
    var header: [8]u8 = .{ 'I', 'I', 0x2a, 0, 0, 0, 0, 0 };
    std.mem.writeInt(u32, header[4..8], @intCast(ifd_offset), .little);
    try w.writeAll(&header);
    if (spp > 1) {
        var bits: [8]u8 = undefined;
        for (0..spp) |k| std.mem.writeInt(u16, bits[k * 2 ..][0..2], @backingInt(raster.depth()), .little);
        try w.writeAll(bits[0 .. 2 * spp]);
    }
    for (0..2) |_| {
        try writeInt(w, u32, 72);
        try writeInt(w, u32, 1);
    }
    try w.writeAll(icc);
    try padTo(w, icc.len);
    if (meta) |m| try w.writeAll(m.bytes);
    for (job.out, 0..) |*s, i| {
        if (compressed) {
            try w.writeAll(s.buf[0..s.len]);
        } else {
            try writeRawStrip(w, raster, i * strip_rows, s.rows);
        }
        try padTo(w, s.size);
    }
    if (strips > 1) {
        for (job.out) |s| try writeInt(w, u32, @intCast(s.offset));
        for (job.out) |s| try writeInt(w, u32, @intCast(s.size));
    }

    // The directory, sorted by tag.
    var entries: [16 + exif.ifd0_max]exif.Entry = undefined;
    var n: usize = 0;
    const add = struct {
        fn f(list: []exif.Entry, at: *usize, t: u16, kind: u16, count: u32, value: u32) void {
            list[at.*] = .{ .tag = t, .type = kind, .count = count, .value = undefined };
            std.mem.writeInt(u32, &list[at.*].value, value, .little);
            at.* += 1;
        }
    }.f;
    add(&entries, &n, tag.width, type_long, 1, raster.width);
    add(&entries, &n, tag.height, type_long, 1, raster.height);
    add(&entries, &n, tag.bits_per_sample, type_short, @intCast(spp), if (spp > 1) @intCast(bits_offset) else @backingInt(raster.depth()));
    add(&entries, &n, tag.compression, type_short, 1, if (compressed) 8 else 1);
    add(&entries, &n, tag.photometric, type_short, 1, photometric(raster.channels));
    add(&entries, &n, tag.strip_offsets, type_long, @intCast(strips), if (strips > 1) @intCast(table_offset) else @intCast(job.out[0].offset));
    add(&entries, &n, tag.samples_per_pixel, type_short, 1, @intCast(spp));
    add(&entries, &n, tag.rows_per_strip, type_long, 1, @intCast(strip_rows));
    add(&entries, &n, tag.strip_byte_counts, type_long, @intCast(strips), if (strips > 1) @intCast(table_offset + 4 * strips) else @intCast(job.out[0].size));
    add(&entries, &n, tag.x_resolution, type_rational, 1, @intCast(resolution_offset));
    add(&entries, &n, tag.y_resolution, type_rational, 1, @intCast(resolution_offset + 8));
    add(&entries, &n, tag.planar_configuration, type_short, 1, 1);
    add(&entries, &n, tag.resolution_unit, type_short, 1, 2); // inches
    if (compressed) add(&entries, &n, tag.predictor, type_short, 1, 2);
    if (cmyk) add(&entries, &n, tag.ink_set, type_short, 1, 1);
    if (icc.len != 0) add(&entries, &n, tag.icc_profile, type_undefined, @intCast(icc.len), @intCast(icc_offset));
    for (meta_entries) |e| {
        entries[n] = e;
        n += 1;
    }
    std.debug.assert(n == entry_count);
    std.mem.sort(exif.Entry, entries[0..n], {}, struct {
        fn lt(_: void, a: exif.Entry, b: exif.Entry) bool {
            return a.tag < b.tag;
        }
    }.lt);
    try writeInt(w, u16, entry_count);
    for (entries[0..n]) |e| try exif.writeEntry(w, e);
    try writeInt(w, u32, 0); // no next directory
}

/// Grey (black is 0), RGB, or separated.
fn photometric(c: Raster.Channels) u32 {
    return switch (c) {
        .grey => 1,
        .rgb => 2,
        .cmyk => 5,
    };
}

fn even(n: usize) usize {
    return n + (n & 1);
}

fn padTo(w: *Writer, n: usize) Writer.Error!void {
    if (n & 1 != 0) try w.writeByte(0);
}

fn writeInt(w: *Writer, comptime T: type, v: T) Writer.Error!void {
    var b: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &b, v, .little);
    try w.writeAll(&b);
}

/// One directory entry; `value` is the value itself when it fits in 4 bytes, else the offset.
/// `rows` rows from `first`, as the file has them (little-endian samples).
fn writeRawStrip(w: *Writer, raster: Raster, first: usize, rows: usize) Writer.Error!void {
    const n = raster.rowSamples();
    switch (raster.samples) {
        .@"8" => |s| try w.writeAll(s[first * n ..][0 .. rows * n]),
        .@"16" => |s| {
            const part = s[first * n ..][0 .. rows * n];
            if (builtin.cpu.arch.endian() == .little) return w.writeAll(std.mem.sliceAsBytes(part));
            var buf: [4096]u8 = undefined;
            var k: usize = 0;
            while (k < part.len) {
                const m: usize = @min(part.len - k, buf.len / 2);
                for (part[k..][0..m], 0..) |v, i| std.mem.writeInt(u16, buf[i * 2 ..][0..2], v, .little);
                try w.writeAll(buf[0 .. m * 2]);
                k += m;
            }
        },
    }
}

const Strip = struct {
    rows: usize,
    /// The compressed strip: a zlib stream.
    buf: []u8,
    len: usize = 0,
    offset: u64 = 0,
    size: usize = 0,
};

const Worker = struct {
    scratch: *deflate.Scratch,
    /// The strip with the predictor applied, as bytes of the file.
    bytes: []u8,

    fn init(gpa: Allocator, strip_bytes: usize) Allocator.Error!Worker {
        const scratch = try deflate.Scratch.create(gpa);
        errdefer scratch.destroy(gpa);
        return .{ .scratch = scratch, .bytes = try gpa.alloc(u8, strip_bytes) };
    }

    fn deinit(wk: *Worker, gpa: Allocator) void {
        gpa.free(wk.bytes);
        wk.scratch.destroy(gpa);
    }
};

const Job = struct {
    raster: Raster,
    level: deflate.Level,
    compressed: bool,
    strip_rows: usize,
    out: []Strip,
    workers: []Worker,
    next: std.atomic.Value(usize) = .init(0),

    fn work(job: *Job, worker: usize) void {
        while (true) {
            const i = job.next.fetchAdd(1, .monotonic);
            if (i >= job.out.len) return;
            job.strip(&job.workers[worker], i);
        }
    }

    fn strip(job: *Job, wk: *Worker, index: usize) void {
        const s = &job.out[index];
        const r = job.raster;
        const n = r.rowSamples();
        const spp = r.channels.count();
        const first = index * job.strip_rows;
        const bytes: []u8 = switch (r.samples) {
            .@"8" => |src| blk: {
                const dst = wk.bytes[0 .. s.rows * n];
                for (0..s.rows) |y| differenceRow(u8, dst[y * n ..][0..n], src[(first + y) * n ..][0..n], spp);
                break :blk dst;
            },
            .@"16" => |src| blk: {
                const dst = wk.bytes[0 .. s.rows * n * 2];
                for (0..s.rows) |y| differenceRow16(dst[y * n * 2 ..][0 .. n * 2], src[(first + y) * n ..][0..n], spp);
                break :blk dst;
            },
        };
        s.buf[0..2].* = deflate.zlibHeader(job.level);
        const len = deflate.compress(wk.scratch, job.level, s.buf[2..], bytes, 0, true);
        std.mem.writeInt(u32, s.buf[2 + len ..][0..4], std.hash.Adler32.hash(bytes), .big);
        s.len = 2 + len + 4;
    }
};

/// The horizontal predictor: each sample minus the one `spp` before it in the row.
fn differenceRow(comptime T: type, dst: []T, src: []const T, spp: usize) void {
    @memcpy(dst[0..spp], src[0..spp]);
    for (dst[spp..], src[spp..], src[0 .. src.len - spp]) |*d, v, left| d.* = v -% left;
}

/// The same for 16-bit samples, written little-endian.
fn differenceRow16(dst: []u8, src: []const u16, spp: usize) void {
    for (src[0..spp], 0..) |v, i| std.mem.writeInt(u16, dst[i * 2 ..][0..2], v, .little);
    for (src[spp..], src[0 .. src.len - spp], spp..) |v, left, i| {
        std.mem.writeInt(u16, dst[i * 2 ..][0..2], v -% left, .little);
    }
}

const testing = std.testing;

/// A reader for what we write, for the tests: the first directory's values as a table, and
/// the strips rebuilt into raw samples (std inflates, the predictor is undone here).
const Decoded = struct {
    width: u32,
    height: u32,
    bits: u16,
    spp: u16,
    compression: u16,
    photometric: u16,
    rows_per_strip: u32,
    strips: usize,
    icc_len: u32,
    predictor: u16,
    /// Little-endian samples, rows packed.
    pixels: []u8,

    fn deinit(d: Decoded, gpa: Allocator) void {
        gpa.free(d.pixels);
    }
};

fn decode(gpa: Allocator, file: []const u8) !Decoded {
    try testing.expectEqualSlices(u8, "II\x2a\x00", file[0..4]);
    const ifd = std.mem.readInt(u32, file[4..8], .little);
    try testing.expect(ifd % 2 == 0);
    const count = std.mem.readInt(u16, file[ifd..][0..2], .little);
    var d: Decoded = .{ .width = 0, .height = 0, .bits = 0, .spp = 0, .compression = 1, .photometric = 0, .rows_per_strip = 0, .strips = 0, .icc_len = 0, .predictor = 1, .pixels = &.{} };
    var offsets: []const u8 = &.{};
    var counts: []const u8 = &.{};
    var last_tag: u16 = 0;
    for (0..count) |k| {
        const e = file[ifd + 2 + k * 12 ..][0..12];
        const id = std.mem.readInt(u16, e[0..2], .little);
        const kind = std.mem.readInt(u16, e[2..4], .little);
        const n = std.mem.readInt(u32, e[4..8], .little);
        const raw_value = std.mem.readInt(u32, e[8..12], .little);
        try testing.expect(id > last_tag); // sorted, as the specification asks
        last_tag = id;
        const size: usize = n * @as(usize, if (kind == type_short) 2 else if (kind == type_long) 4 else if (kind == type_rational) 8 else 1);
        // The data of the entry: inline in the entry, or at an even offset.
        const data: []const u8 = if (size <= 4) e[8..][0..size] else blk: {
            try testing.expect(raw_value % 2 == 0);
            break :blk file[raw_value..][0..size];
        };
        const first: u32 = if (kind == type_short) std.mem.readInt(u16, data[0..2], .little) else if (kind == type_long) std.mem.readInt(u32, data[0..4], .little) else 0;
        switch (id) {
            tag.width => d.width = first,
            tag.height => d.height = first,
            tag.bits_per_sample => {
                d.bits = @intCast(first);
                for (0..n) |c| try testing.expectEqual(@as(u16, @intCast(first)), std.mem.readInt(u16, data[c * 2 ..][0..2], .little));
            },
            tag.compression => d.compression = @intCast(first),
            tag.photometric => d.photometric = @intCast(first),
            tag.strip_offsets => {
                d.strips = n;
                offsets = data;
            },
            tag.samples_per_pixel => d.spp = @intCast(first),
            tag.rows_per_strip => d.rows_per_strip = first,
            tag.strip_byte_counts => counts = data,
            tag.x_resolution, tag.y_resolution => {
                try testing.expectEqual(@as(u32, 72), std.mem.readInt(u32, data[0..4], .little));
                try testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, data[4..8], .little));
            },
            tag.resolution_unit => try testing.expectEqual(@as(u32, 2), first),
            tag.planar_configuration => try testing.expectEqual(@as(u32, 1), first),
            tag.predictor => d.predictor = @intCast(first),
            tag.icc_profile => d.icc_len = n,
            tag.ink_set => try testing.expectEqual(@as(u32, 1), first),
            else => return error.UnexpectedTag,
        }
    }
    try testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, file[ifd + 2 + count * 12 ..][0..4], .little));
    try testing.expectEqual(file.len, ifd + 2 + count * 12 + 4);

    const bytes_per_sample: usize = d.bits / 8;
    const row_bytes = d.width * d.spp * bytes_per_sample;
    const pixels = try gpa.alloc(u8, row_bytes * d.height);
    errdefer gpa.free(pixels);
    for (0..d.strips) |i| {
        const off = std.mem.readInt(u32, offsets[i * 4 ..][0..4], .little);
        const len = std.mem.readInt(u32, counts[i * 4 ..][0..4], .little);
        try testing.expect(off % 2 == 0);
        const first_row = i * d.rows_per_strip;
        const rows = @min(d.rows_per_strip, d.height - first_row);
        const dst = pixels[first_row * row_bytes ..][0 .. rows * row_bytes];
        if (d.compression == 1) {
            try testing.expectEqual(dst.len, len);
            @memcpy(dst, file[off..][0..len]);
        } else {
            var in: Io.Reader = .fixed(file[off..][0..len]);
            var dec: std.compress.flate.Decompress = .init(&in, .zlib, &.{});
            const plain = try dec.reader.allocRemaining(gpa, .unlimited);
            defer gpa.free(plain);
            try testing.expectEqual(dst.len, plain.len);
            @memcpy(dst, plain);
            if (d.predictor == 2) {
                const spp: usize = d.spp;
                for (0..rows) |y| {
                    const row = dst[y * row_bytes ..][0..row_bytes];
                    var x: usize = spp;
                    while (x < d.width * spp) : (x += 1) {
                        if (bytes_per_sample == 1) {
                            row[x] +%= row[x - spp];
                        } else {
                            const v = std.mem.readInt(u16, row[x * 2 ..][0..2], .little) +% std.mem.readInt(u16, row[(x - spp) * 2 ..][0..2], .little);
                            std.mem.writeInt(u16, row[x * 2 ..][0..2], v, .little);
                        }
                    }
                }
            }
        }
    }
    d.pixels = pixels;
    return d;
}

fn expectTiff(file: []const u8, raster: Raster, compression: Compression) !void {
    const d = try decode(testing.allocator, file);
    defer d.deinit(testing.allocator);
    try testing.expectEqual(raster.width, d.width);
    try testing.expectEqual(raster.height, d.height);
    try testing.expectEqual(@as(u16, @backingInt(raster.depth())), d.bits);
    try testing.expectEqual(@as(u16, @intCast(raster.channels.count())), d.spp);
    try testing.expectEqual(@as(u16, @intCast(photometric(raster.channels))), d.photometric);
    try testing.expectEqual(@as(u16, if (compression == .deflate) 8 else 1), d.compression);
    switch (raster.samples) {
        .@"8" => |s| try testing.expectEqualSlices(u8, s, d.pixels),
        .@"16" => |s| {
            try testing.expectEqual(s.len * 2, d.pixels.len);
            for (s, 0..) |v, i| try testing.expectEqual(v, std.mem.readInt(u16, d.pixels[i * 2 ..][0..2], .little));
        },
    }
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
        inline else => |s, t| {
            const max: u32 = if (t == .@"8") 255 else 65535;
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

test "every format and compression reads back exactly" {
    const gpa = testing.allocator;
    for ([_]Raster.Channels{ .grey, .rgb, .cmyk }) |channels| {
        for ([_]Raster.Depth{ .@"8", .@"16" }) |bits| {
            // Tall enough for several strips, narrow enough to be fast.
            var pic = try testPicture(gpa, 83, 1300, channels, bits, 6);
            defer pic.deinit(gpa);
            for ([_]Compression{ .none, .deflate }) |c| {
                var out: Writer.Allocating = .init(gpa);
                defer out.deinit();
                try encode(gpa, testing.io, &out.writer, pic.raster(), .{ .compression = c });
                try expectTiff(out.written(), pic.raster(), c);
            }
        }
    }
}

test "one strip, tiny images, and the same file whatever the threads" {
    const gpa = testing.allocator;
    for ([_]struct { u32, u32 }{ .{ 1, 1 }, .{ 2, 1 }, .{ 5, 3 } }) |size| {
        var pic = try testPicture(gpa, size[0], size[1], .rgb, .@"16", 1);
        defer pic.deinit(gpa);
        for ([_]Compression{ .none, .deflate }) |c| {
            var out: Writer.Allocating = .init(gpa);
            defer out.deinit();
            try encode(gpa, testing.io, &out.writer, pic.raster(), .{ .compression = c });
            try expectTiff(out.written(), pic.raster(), c);
        }
    }
    var pic = try testPicture(gpa, 300, 700, .rgb, .@"16", 2);
    defer pic.deinit(gpa);
    var reference: ?[]u8 = null;
    defer if (reference) |r| gpa.free(r);
    for ([_]usize{ 1, 3, 8 }) |threads| {
        var out: Writer.Allocating = .init(gpa);
        defer out.deinit();
        try encode(gpa, testing.io, &out.writer, pic.raster(), .{ .threads = threads });
        if (reference) |r| {
            try testing.expectEqualSlices(u8, r, out.written());
        } else {
            reference = try gpa.dupe(u8, out.written());
        }
    }
}

test "an ICC profile is embedded" {
    const gpa = testing.allocator;
    var pic = try testPicture(gpa, 9, 7, .rgb, .@"8", 3);
    defer pic.deinit(gpa);
    var profile: [128]u8 = undefined;
    for ([_]Compression{ .none, .deflate }) |c| {
        var out: Writer.Allocating = .init(gpa);
        defer out.deinit();
        try encode(gpa, testing.io, &out.writer, pic.raster(), .{ .compression = c, .color = .{ .icc = .{ .data = color_mod.testProfile(&profile) } } });
        const d = try decode(gpa, out.written());
        defer d.deinit(gpa);
        try testing.expectEqual(@as(u32, 128), d.icc_len);
        try testing.expect(std.mem.indexOf(u8, out.written(), profile[0..]) != null);
    }
}

test "failing allocations end cleanly" {
    const Run = struct {
        fn run(gpa: Allocator, pic: Raster, c: Compression) !void {
            var out: Writer.Allocating = .init(gpa);
            defer out.deinit();
            encode(gpa, testing.io, &out.writer, pic, .{ .compression = c, .threads = 2 }) catch |err| switch (err) {
                error.WriteFailed => return error.OutOfMemory, // an allocating writer fails only so
                else => |e| return e,
            };
        }
    };
    var pic = try testPicture(testing.allocator, 60, 900, .rgb, .@"16", 2);
    defer pic.deinit(testing.allocator);
    for ([_]Compression{ .none, .deflate }) |c| {
        try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{ pic.raster(), c });
    }
}

fn fuzzOne(gpa: Allocator, bytes: []const u8) anyerror!void {
    if (bytes.len < 5) return;
    const width: u32 = 1 + bytes[0] % 40;
    const height: u32 = 1 + bytes[1] % 40;
    const channels: Raster.Channels = switch (bytes[2] % 3) {
        0 => .grey,
        1 => .rgb,
        else => .cmyk,
    };
    const bits: Raster.Depth = if (bytes[2] & 2 == 0) .@"8" else .@"16";
    var pic = try testPicture(gpa, width, height, channels, bits, std.mem.readInt(u32, bytes[0..4], .little));
    defer pic.deinit(gpa);
    switch (pic.samples) {
        .@"8" => |s| for (bytes[4..], 0..) |b, i| {
            if (i < s.len) s[i] = b;
        },
        .@"16" => |s| for (bytes[4..], 0..) |b, i| {
            if (i < s.len) s[i] = @as(u16, b) << 8 | b;
        },
    }
    const compression: Compression = if (bytes[3] & 1 == 0) .none else .deflate;
    var out: Writer.Allocating = .init(gpa);
    defer out.deinit();
    try encode(gpa, core.testing.fuzz_io, &out.writer, pic.raster(), .{ .compression = compression, .threads = 2 });
    expectTiff(out.written(), pic.raster(), compression) catch @panic("the TIFF written does not read back");
}

test "fuzz: any samples read back exactly" {
    try core.testing.fuzzParser(fuzzOne, &.{
        &.{ 7, 9, 1, 1, 1, 2, 3, 4, 5, 6, 7 },
        &.{ 30, 30, 3, 0, 255, 0, 255, 0, 255, 0, 255, 0 },
    });
}
