//! Reads a JPEG picture into RGB, whole or at a half, a quarter or an eighth of its size (the
//! transform itself made smaller, so a small picture costs less than a whole one).
//!
//! Baseline, extended and progressive files, Huffman-coded, 8-bit, grey or in three colours,
//! any sampling factors from 1 to 4, restart intervals, any split in scans. Arithmetic-coded,
//! lossless, 12-bit and four-colour (CMYK) files are refused. At full size the pixels are those
//! of libjpeg's default decoder. The bytes are untrusted: every length, table and code is
//! checked, and a size is refused before anything is allocated for it. A file cut short gives
//! what it holds, the rest flat.

const std = @import("std");
const Allocator = std.mem.Allocator;
const small = @import("jpeg_small.zig");
const Bits = small.Bits;
const Huffman = small.Huffman;

pub const Error = small.Error;

/// How large the picture is read.
pub const Scale = enum(u4) {
    full = 8,
    half = 4,
    quarter = 2,
    eighth = 1,

    /// `side` at this scale, rounded up.
    pub fn of(s: Scale, side: u32) u32 {
        return @intCast((@as(u64, side) * @backingInt(s) + 7) / 8);
    }

    /// The smallest scale at which a picture of `width` × `height` still covers `box` × `box`
    /// with its longer side.
    pub fn covering(width: u32, height: u32, box: u32) Scale {
        for ([_]Scale{ .eighth, .quarter, .half }) |s| if (s.of(@max(width, height)) >= box) return s;
        return .full;
    }
};

/// Most pixels of a file read.
pub const max_pixels: u64 = 1 << 27;
/// Most scans of a file: a progressive one has some ten.
const max_scans = 128;
/// Most coefficients gone over in a progressive file's scans, all together: some four times what
/// the largest picture's usual ten do.
const max_work: u64 = 1 << 33;
const max_components = 3;
/// Most bytes of a colour profile.
const max_profile = 1 << 22;

pub const Picture = struct {
    width: u32,
    height: u32,
    /// RGB, three bytes a pixel, row after row, in the file's own colour space.
    pixels: []u8,

    pub fn deinit(p: *Picture, gpa: Allocator) void {
        gpa.free(p.pixels);
        p.* = undefined;
    }
};

/// What a file says before its picture.
pub const Info = struct {
    width: u32,
    height: u32,
    /// The TIFF block of its EXIF segment, in the file's bytes.
    exif: ?[]const u8 = null,
};

/// The size and the EXIF block of `bytes`, nothing decoded.
pub fn info(bytes: []const u8) Error!Info {
    var r: Reader = .{ .bytes = bytes };
    try r.start();
    var exif: ?[]const u8 = null;
    while (true) switch (try r.marker()) {
        0xe1 => {
            const s = try r.segment();
            if (exif == null and s.len > 6 and std.mem.eql(u8, s[0..6], "Exif\x00\x00")) exif = s[6..];
        },
        0xc0...0xc2 => {
            try r.frame(try r.segment(), false);
            return .{ .width = r.width, .height = r.height, .exif = exif };
        },
        else => |m| try r.pass(m),
    };
}

/// The colour profile of `bytes` put together from its segments, owned by the caller; null
/// when it has none, or not all of it.
pub fn profile(gpa: Allocator, bytes: []const u8) Error!?[]u8 {
    const tag = "ICC_PROFILE\x00";
    var r: Reader = .{ .bytes = bytes };
    try r.start();
    var parts: [256][]const u8 = @splat(&.{});
    var count: u8 = 0;
    while (true) switch (try r.marker()) {
        0xe2 => {
            const s = try r.segment();
            if (s.len <= tag.len + 2 or !std.mem.eql(u8, s[0..tag.len], tag)) continue;
            const at = s[tag.len];
            const of = s[tag.len + 1];
            if (at == 0 or at > of or (count != 0 and of != count) or parts[at].len != 0) return null;
            count = of;
            parts[at] = s[tag.len + 2 ..];
        },
        0xda, 0xd9 => break,
        else => |m| try r.pass(m),
    };
    if (count == 0) return null;
    var total: usize = 0;
    for (parts[1..][0..count]) |p| {
        if (p.len == 0) return null;
        total += p.len;
    }
    if (total > max_profile) return null;
    const out = try gpa.alloc(u8, total);
    var at: usize = 0;
    for (parts[1..][0..count]) |p| {
        @memcpy(out[at..][0..p.len], p);
        at += p.len;
    }
    return out;
}

/// The picture in `bytes`, at `scale`.
pub fn decode(gpa: Allocator, bytes: []const u8, scale: Scale) Error!Picture {
    return decodeAs(gpa, bytes, scale, null);
}

/// As `decode`; `rgb`, when given, says whether three components are RGB, whatever the file does.
pub fn decodeAs(gpa: Allocator, bytes: []const u8, scale: Scale, rgb: ?bool) Error!Picture {
    var r: Reader = .{ .bytes = bytes, .scale = @backingInt(scale), .said_rgb = rgb };
    defer r.deinit(gpa);
    try r.read(gpa);
    return r.picture(gpa);
}

/// Where each coefficient, in the order they are written, lies in its block.
const zigzag: [64]u8 = blk: {
    var out: [64]u8 = undefined;
    var x: usize = 0;
    var y: usize = 0;
    for (&out) |*o| {
        o.* = y * 8 + x;
        if ((x + y) % 2 == 0) {
            if (x == 7) y += 1 else if (y == 0) x += 1 else {
                x += 1;
                y -= 1;
            }
        } else {
            if (y == 7) x += 1 else if (x == 0) y += 1 else {
                x -= 1;
                y += 1;
            }
        }
    }
    break :blk out;
};

const Block = [64]i16;

const Component = struct {
    id: u8,
    h: u8,
    v: u8,
    quant_id: u8,
    /// Its quantization, in a block's own order, as it was at its first scan.
    quant: [64]u16 = undefined,
    seen: bool = false,
    dc_table: u8 = 0,
    ac_table: u8 = 0,
    pred: i32 = 0,
    /// Samples a block gives on each side: 1, 2, 4 or 8.
    side: u8 = 8,
    /// Its blocks, across and down, padded to whole MCUs.
    across: usize = 0,
    down: usize = 0,
    /// Its own size in blocks, and in samples as read.
    blocks_x: usize = 0,
    blocks_y: usize = 0,
    width: usize = 0,
    height: usize = 0,
    /// Its samples, `across * side` in a row.
    plane: []u8 = &.{},
    /// A progressive file's coefficients.
    coefficients: []Block = &.{},
};

const Reader = struct {
    bytes: []const u8,
    pos: usize = 0,
    scale: u8 = 8,
    quant: [4]?[64]u16 = @splat(null),
    dc: [4]?Huffman = @splat(null),
    ac: [4]?Huffman = @splat(null),
    restart: u16 = 0,
    /// An Adobe marker's transform: 0 says three components are RGB.
    adobe_transform: ?u8 = null,
    /// A JFIF file is luma and chroma, whatever Adobe's marker says (libjpeg's rule).
    jfif: bool = false,
    said_rgb: ?bool = null,
    progressive: bool = false,
    width: u32 = 0,
    height: u32 = 0,
    components: [max_components]Component = undefined,
    count: u8 = 0,
    hmax: u8 = 1,
    vmax: u8 = 1,
    mcux: usize = 0,
    mcuy: usize = 0,
    /// Coefficients gone over (`max_work`).
    work: u64 = 0,
    /// Whether anything of the picture was read.
    decoded: bool = false,

    fn deinit(r: *Reader, gpa: Allocator) void {
        for (r.components[0..r.count]) |c| {
            gpa.free(c.plane);
            gpa.free(c.coefficients);
        }
    }

    fn start(r: *Reader) Error!void {
        if (r.bytes.len < 4 or r.bytes[0] != 0xff or r.bytes[1] != 0xd8) return error.InvalidData;
        r.pos = 2;
    }

    fn byte(r: *Reader) Error!u8 {
        if (r.pos >= r.bytes.len) return error.InvalidData;
        defer r.pos += 1;
        return r.bytes[r.pos];
    }

    /// The next marker, past what is written between two segments and belongs to none.
    fn marker(r: *Reader) Error!u8 {
        while (true) {
            while (try r.byte() != 0xff) {}
            var m = try r.byte();
            while (m == 0xff) m = try r.byte();
            if (m != 0) return m;
        }
    }

    /// The body of the segment starting at `pos` (its length read and checked).
    fn segment(r: *Reader) Error![]const u8 {
        const len = @as(usize, try r.byte()) << 8 | try r.byte();
        if (len < 2 or len - 2 > r.bytes.len - r.pos) return error.InvalidData;
        defer r.pos += len - 2;
        return r.bytes[r.pos..][0 .. len - 2];
    }

    /// Past the segment of marker `m`, which says nothing looked for.
    fn pass(r: *Reader, m: u8) Error!void {
        switch (m) {
            0xc3, 0xc5...0xc7, 0xc9...0xcb, 0xcd...0xcf => return error.Unsupported,
            // Alone, no segment after them.
            0xd0...0xd7, 0x01 => {},
            0xd8...0xda, 0x00 => return error.InvalidData,
            else => _ = try r.segment(),
        }
    }

    fn read(r: *Reader, gpa: Allocator) Error!void {
        try r.start();
        var scans: usize = 0;
        while (true) {
            const m = r.marker() catch |err| {
                // Cut short between two scans: what came before is the picture.
                if (scans > 0 and r.complete()) break;
                return err;
            };
            switch (m) {
                0xc0, 0xc1, 0xc2 => {
                    r.progressive = m == 0xc2;
                    try r.frame(try r.segment(), true);
                    try r.allocate(gpa);
                },
                0xc4 => try r.tables(try r.segment()),
                0xdb => try r.quantization(try r.segment()),
                0xdd => {
                    const s = try r.segment();
                    if (s.len != 2) return error.InvalidData;
                    r.restart = std.mem.readInt(u16, s[0..2], .big);
                },
                0xe0 => {
                    const s = try r.segment();
                    if (s.len >= 5 and std.mem.eql(u8, s[0..5], "JFIF\x00")) r.jfif = true;
                },
                0xee => {
                    const s = try r.segment();
                    if (s.len >= 12 and std.mem.eql(u8, s[0..5], "Adobe")) r.adobe_transform = s[11];
                },
                0xda => {
                    scans += 1;
                    if (scans > max_scans) return error.Unsupported;
                    try r.scan(try r.segment());
                    if (!r.progressive and r.complete()) break;
                    // What is left of the scan, up to the next marker.
                    while (r.pos + 1 < r.bytes.len) : (r.pos += 1) {
                        if (r.bytes[r.pos] != 0xff) continue;
                        switch (r.bytes[r.pos + 1]) {
                            0x00, 0xd0...0xd7, 0xff => {},
                            else => break,
                        }
                    } else r.pos = r.bytes.len;
                },
                0xd9 => break,
                else => try r.pass(m),
            }
        }
        if (!r.complete() or !r.decoded) return error.InvalidData;
        if (r.progressive) r.transform();
    }

    /// Whether every component had a scan.
    fn complete(r: *const Reader) bool {
        for (r.components[0..r.count]) |c| if (!c.seen) return false;
        return r.count > 0;
    }

    fn frame(r: *Reader, s: []const u8, planes: bool) Error!void {
        if (r.count != 0 or s.len < 6) return error.InvalidData;
        if (s[0] != 8) return error.Unsupported;
        const height = std.mem.readInt(u16, s[1..3], .big);
        const width = std.mem.readInt(u16, s[3..5], .big);
        const n = s[5];
        if (width == 0 or n == 0) return error.InvalidData;
        // A height given later (DNL) is not read here.
        if (height == 0) return error.Unsupported;
        r.width = width;
        r.height = height;
        if (!planes) return;
        if (n == 2 or n > max_components) return error.Unsupported;
        if (s.len != 6 + 3 * @as(usize, n)) return error.InvalidData;
        if (@as(u64, width) * height > max_pixels) return error.Unsupported;
        for (0..n) |i| {
            const c = s[6 + 3 * i ..][0..3];
            const h = c[1] >> 4;
            const v = c[1] & 15;
            if (h < 1 or h > 4 or v < 1 or v > 4 or c[2] > 3) return error.InvalidData;
            for (r.components[0..i]) |o| if (o.id == c[0]) return error.InvalidData;
            r.components[i] = .{ .id = c[0], .h = h, .v = v, .quant_id = c[2] };
        }
        // One component is coded block by block whatever its factors say.
        if (n == 1) {
            r.components[0].h = 1;
            r.components[0].v = 1;
        }
        r.count = n;
    }

    /// The planes (and a progressive file's coefficients) of the frame just read.
    fn allocate(r: *Reader, gpa: Allocator) Error!void {
        const all = r.components[0..r.count];
        for (all) |c| {
            r.hmax = @max(r.hmax, c.h);
            r.vmax = @max(r.vmax, c.v);
        }
        r.mcux = std.math.divCeil(usize, r.width, 8 * @as(usize, r.hmax)) catch unreachable;
        r.mcuy = std.math.divCeil(usize, r.height, 8 * @as(usize, r.vmax)) catch unreachable;
        for (all) |*c| {
            // A colour kept at half size needs no enlarging in a picture read at half size.
            c.side = r.scale;
            while (c.side < 8 and @as(u32, c.h) * c.side * 2 <= @as(u32, r.hmax) * r.scale and
                @as(u32, c.v) * c.side * 2 <= @as(u32, r.vmax) * r.scale) c.side *= 2;
            c.across = r.mcux * c.h;
            c.down = r.mcuy * c.v;
            const w = @as(usize, r.width) * c.h;
            const h = @as(usize, r.height) * c.v;
            c.blocks_x = std.math.divCeil(usize, w, 8 * @as(usize, r.hmax)) catch unreachable;
            c.blocks_y = std.math.divCeil(usize, h, 8 * @as(usize, r.vmax)) catch unreachable;
            c.width = std.math.divCeil(usize, w * c.side, 8 * @as(usize, r.hmax)) catch unreachable;
            c.height = std.math.divCeil(usize, h * c.side, 8 * @as(usize, r.vmax)) catch unreachable;
            c.plane = try gpa.alloc(u8, c.across * c.side * c.down * c.side);
            @memset(c.plane, 128);
            if (r.progressive) {
                c.coefficients = try gpa.alloc(Block, c.across * c.down);
                @memset(c.coefficients, @splat(0));
            }
        }
    }

    fn quantization(r: *Reader, s: []const u8) Error!void {
        var i: usize = 0;
        while (i < s.len) {
            const wide = s[i] >> 4;
            const id = s[i] & 15;
            if (wide > 1 or id > 3) return error.InvalidData;
            const size = @as(usize, 64) << @intCast(wide);
            if (s.len - i - 1 < size) return error.InvalidData;
            const from = s[i + 1 ..][0..size];
            var q: [64]u16 = undefined;
            for (zigzag, 0..) |z, k| {
                q[z] = if (wide == 0) from[k] else std.mem.readInt(u16, from[2 * k ..][0..2], .big);
                if (q[z] == 0) return error.InvalidData;
            }
            r.quant[id] = q;
            i += 1 + size;
        }
    }

    fn tables(r: *Reader, s: []const u8) Error!void {
        var i: usize = 0;
        while (i < s.len) {
            if (s.len - i < 17) return error.InvalidData;
            const class = s[i] >> 4;
            const id = s[i] & 15;
            if (class > 1 or id > 3) return error.InvalidData;
            const counts = s[i + 1 ..][0..16];
            var total: usize = 0;
            for (counts) |c| total += c;
            if (total > 256 or s.len - i - 17 < total) return error.InvalidData;
            const h = try Huffman.init(counts, s[i + 17 ..][0..total]);
            if (class == 0) r.dc[id] = h else r.ac[id] = h;
            i += 17 + total;
        }
    }

    fn scan(r: *Reader, s: []const u8) Error!void {
        if (r.count == 0 or s.len < 1) return error.InvalidData;
        const n = s[0];
        if (n == 0 or n > r.count or s.len != 4 + 2 * @as(usize, n)) return error.InvalidData;
        const tail = s[1 + 2 * @as(usize, n) ..];
        const part: Pass = .{ .first = tail[0], .last = tail[1], .high = @intCast(tail[2] >> 4), .low = @intCast(tail[2] & 15) };
        if (r.progressive) {
            if (part.first > part.last or part.last > 63 or part.low > 13) return error.InvalidData;
            if (part.high != 0 and part.high != part.low + 1) return error.InvalidData;
            // The first coefficients apart from the others, those one component at a time.
            if (part.first == 0 and part.last != 0) return error.InvalidData;
            if (part.first != 0 and n != 1) return error.InvalidData;
        } else if (tail[0] != 0 or tail[1] != 63 or tail[2] != 0) return error.InvalidData;

        var order: [max_components]*Component = undefined;
        for (0..n) |i| {
            const c = for (r.components[0..r.count]) |*c| {
                if (c.id == s[1 + 2 * i]) break c;
            } else return error.InvalidData;
            for (order[0..i]) |o| if (o == c) return error.InvalidData;
            order[i] = c;
            c.dc_table = s[2 + 2 * i] >> 4;
            c.ac_table = s[2 + 2 * i] & 15;
            if (c.dc_table > 3 or c.ac_table > 3) return error.InvalidData;
            const needs_dc = part.first == 0 and part.high == 0;
            if (needs_dc and r.dc[c.dc_table] == null) return error.InvalidData;
            if (part.last != 0 and r.ac[c.ac_table] == null) return error.InvalidData;
            if (!c.seen) {
                c.quant = r.quant[c.quant_id] orelse return error.InvalidData;
                c.seen = true;
            }
            c.pred = 0;
        }

        var bits: Bits = .{ .bytes = r.bytes, .pos = r.pos };
        defer r.pos = bits.pos;
        var next_restart: u3 = 0;
        var left = r.restart;
        var skip: u32 = 0;
        // A component alone is coded over its own blocks, not whole MCUs.
        const alone = n == 1;
        const across = if (alone) order[0].blocks_x else r.mcux;
        const down = if (alone) order[0].blocks_y else r.mcuy;
        if (r.progressive) {
            for (order[0..n]) |c| r.work += @as(u64, if (alone) across * down else c.across * c.down) * (part.last - part.first + 1);
            if (r.work > max_work) return error.Unsupported;
        }
        // The bits damaged, or over: what is left up to the next restart marker stays as it was.
        var lost = false;
        rows: for (0..down) |my| for (0..across) |mx| {
            if (r.restart != 0) {
                if (left == 0) {
                    lost = !bits.resync(next_restart);
                    next_restart +%= 1;
                    for (order[0..n]) |c| c.pred = 0;
                    skip = 0;
                    left = r.restart;
                }
                left -= 1;
            }
            if (lost) {
                if (r.restart == 0) break :rows;
                continue;
            }
            r.mcu(&bits, order[0..n], mx, my, part, &skip) catch |err| switch (err) {
                error.InvalidData => {
                    lost = true;
                    continue;
                },
                else => return err,
            };
            if (bits.ended()) lost = true else r.decoded = true;
        };
    }

    /// The blocks of the components of a scan at (`mx`, `my`).
    fn mcu(r: *Reader, bits: *Bits, order: []const *Component, mx: usize, my: usize, part: Pass, skip: *u32) Error!void {
        const alone = order.len == 1;
        for (order) |c| {
            const h: usize = if (alone) 1 else c.h;
            const v: usize = if (alone) 1 else c.v;
            for (0..v) |by| for (0..h) |bx| {
                const x = mx * h + bx;
                const y = my * v + by;
                if (r.progressive) {
                    try r.refine(bits, c, &c.coefficients[y * c.across + x], part, skip);
                } else {
                    var b: Block = @splat(0);
                    const last = try sequential(bits, &r.dc[c.dc_table].?, &r.ac[c.ac_table].?, &c.pred, &b);
                    put(c, x, y, &b, last);
                }
            };
        }
    }

    const Pass = struct { first: u8, last: u8, high: u4, low: u4 };

    /// One block's part in a progressive scan.
    fn refine(r: *Reader, bits: *Bits, c: *Component, b: *Block, p: Pass, skip: *u32) Error!void {
        if (p.first == 0) {
            if (p.high == 0) {
                const s = try r.dc[c.dc_table].?.decode(bits);
                if (s > 11) return error.InvalidData;
                c.pred +%= small.extend(bits.get(@intCast(s)), @intCast(s));
                b[0] = @truncate(c.pred << p.low);
            } else if (bits.get(1) != 0) b[0] |= @as(i16, 1) << p.low;
            return;
        }
        const ac = &r.ac[c.ac_table].?;
        var k: usize = p.first;
        if (p.high == 0) {
            if (skip.* > 0) {
                skip.* -= 1;
                return;
            }
            while (k <= p.last) {
                const rs = try ac.decode(bits);
                const run: u5 = @intCast(rs >> 4);
                const size: u5 = @intCast(rs & 15);
                if (size == 0) {
                    if (run == 15) {
                        k += 16;
                        continue;
                    }
                    skip.* = (@as(u32, 1) << run) - 1 + bits.get(run);
                    break;
                }
                k += run;
                if (k > p.last) return error.InvalidData;
                b[zigzag[k]] = @truncate(small.extend(bits.get(size), size) << p.low);
                k += 1;
            }
            return;
        }
        const one = @as(i16, 1) << p.low;
        if (skip.* == 0) {
            while (k <= p.last) {
                const rs = try ac.decode(bits);
                var run: i32 = rs >> 4;
                const size = rs & 15;
                var new: i16 = 0;
                if (size == 0) {
                    if (run != 15) {
                        const e: u5 = @intCast(run);
                        skip.* = (@as(u32, 1) << e) + bits.get(e);
                        break;
                    }
                } else if (size == 1) {
                    new = if (bits.get(1) != 0) one else -one;
                } else return error.InvalidData;
                // Past `run` coefficients still zero; those met that are not get a bit more.
                while (k <= p.last) : (k += 1) {
                    const at = &b[zigzag[k]];
                    if (at.* != 0) {
                        correct(bits, at, one);
                    } else {
                        run -= 1;
                        if (run < 0) break;
                    }
                }
                if (new != 0) {
                    if (k > p.last) return error.InvalidData;
                    b[zigzag[k]] = new;
                }
                k += 1;
            }
        }
        if (skip.* > 0) {
            while (k <= p.last) : (k += 1) {
                const at = &b[zigzag[k]];
                if (at.* != 0) correct(bits, at, one);
            }
            skip.* -= 1;
        }
    }

    fn correct(bits: *Bits, at: *i16, one: i16) void {
        if (bits.get(1) == 0 or at.* & one != 0) return;
        at.* = if (at.* > 0) at.* +% one else at.* -% one;
    }

    /// A progressive file's coefficients to samples.
    fn transform(r: *Reader) void {
        for (r.components[0..r.count]) |*c| {
            for (0..c.blocks_y) |y| for (0..c.blocks_x) |x| put(c, x, y, &c.coefficients[y * c.across + x], 63);
        }
    }

    fn picture(r: *Reader, gpa: Allocator) Error!Picture {
        const scale: Scale = @fromBackingInt(@intCast(r.scale));
        const w = scale.of(r.width);
        const h = scale.of(r.height);
        const out = try gpa.alloc(u8, @as(usize, w) * h * 3);
        errdefer gpa.free(out);
        // Room for a row of each component as wide as the picture (and an enlarged pair more).
        const room = @as(usize, w) + 2;
        const lines = try gpa.alloc(u8, room * r.count);
        defer gpa.free(lines);
        const sums = try gpa.alloc(u16, room);
        defer gpa.free(sums);
        const rgb = r.count == 3 and (r.said_rgb orelse if (r.jfif) false else if (r.adobe_transform) |t| t == 0 else r.components[0].id == 'R' and r.components[1].id == 'G' and r.components[2].id == 'B');
        for (0..h) |y| {
            var rows: [max_components][]const u8 = undefined;
            for (r.components[0..r.count], 0..) |*c, i|
                rows[i] = r.enlarged(c, y, w, lines[i * room ..][0..room], sums);
            const o = out[y * w * 3 ..][0 .. @as(usize, w) * 3];
            if (r.count == 1) {
                for (rows[0], 0..) |v, x| o[x * 3 ..][0..3].* = @splat(v);
            } else if (rgb) {
                for (rows[0], rows[1], rows[2], 0..) |a, b, c, x| o[x * 3 ..][0..3].* = .{ a, b, c };
            } else convert(rows[0], rows[1], rows[2], o);
        }
        return .{ .width = w, .height = h, .pixels = out };
    }

    /// Row `y` of component `c`, `w` samples, in its plane or enlarged into `line`.
    fn enlarged(r: *const Reader, c: *const Component, y: usize, w: usize, line: []u8, sums: []u16) []const u8 {
        const stride = c.across * c.side;
        const across = @as(usize, r.hmax) * r.scale;
        const down = @as(usize, r.vmax) * r.scale;
        const own_x = @as(usize, c.h) * c.side;
        const own_y = @as(usize, c.v) * c.side;
        const at = @min(y * own_y / down, c.height - 1);
        const row = c.plane[at * stride ..][0..c.width];
        const twice_x = across == 2 * own_x;
        const twice_y = down == 2 * own_y;
        if (across == own_x and down == own_y) return row[0..w];
        if ((twice_x and c.width > 2 and (twice_y or down == own_y)) or (twice_y and across == own_x)) {
            // Each new sample three parts its nearest and one the next, as libjpeg does.
            const other = if (!twice_y) row else blk: {
                const near = if (y % 2 == 0) at -| 1 else @min(at + 1, c.height - 1);
                break :blk c.plane[near * stride ..][0..c.width];
            };
            const n = c.width;
            if (!twice_x) {
                const bias: u16 = if (y % 2 == 0) 1 else 2;
                for (line[0..n], row, other) |*o, a, b| o.* = @intCast((@as(u16, a) * 3 + b + bias) >> 2);
            } else if (!twice_y) {
                line[0] = row[0];
                line[1] = @intCast((@as(u16, row[0]) * 3 + row[1] + 2) >> 2);
                for (1..n - 1) |x| {
                    const v = @as(u16, row[x]) * 3;
                    line[2 * x] = @intCast((v + row[x - 1] + 1) >> 2);
                    line[2 * x + 1] = @intCast((v + row[x + 1] + 2) >> 2);
                }
                line[2 * n - 2] = @intCast((@as(u16, row[n - 1]) * 3 + row[n - 2] + 1) >> 2);
                if (2 * n - 1 < line.len) line[2 * n - 1] = row[n - 1];
            } else {
                const s = sums[0..n];
                for (s, row, other) |*o, a, b| o.* = @as(u16, a) * 3 + b;
                line[0] = @intCast((s[0] * 4 + 8) >> 4);
                line[1] = @intCast((s[0] * 3 + s[1] + 7) >> 4);
                for (1..n - 1) |x| {
                    const v = s[x] * 3;
                    line[2 * x] = @intCast((v + s[x - 1] + 8) >> 4);
                    line[2 * x + 1] = @intCast((v + s[x + 1] + 7) >> 4);
                }
                line[2 * n - 2] = @intCast((s[n - 1] * 3 + s[n - 2] + 8) >> 4);
                if (2 * n - 1 < line.len) line[2 * n - 1] = @intCast((s[n - 1] * 4 + 7) >> 4);
            }
            return line[0..w];
        }
        for (line[0..w], 0..) |*o, x| o.* = row[@min(x * own_x / across, c.width - 1)];
        return line[0..w];
    }
};

/// YCbCr to RGB, full range.
fn convert(ys: []const u8, cbs: []const u8, crs: []const u8, out: []u8) void {
    const half = 1 << 15;
    for (ys, cbs, crs, 0..) |y_, cb_, cr_, x| {
        const y: i32 = y_;
        const cb = @as(i32, cb_) - 128;
        const cr = @as(i32, cr_) - 128;
        const v = [3]i32{
            y + ((91881 * cr + half) >> 16),
            y + ((-22554 * cb - 46802 * cr + half) >> 16),
            y + ((116130 * cb + half) >> 16),
        };
        for (out[x * 3 ..][0..3], v) |*o, e| o.* = @intCast(std.math.clamp(e, 0, 255));
    }
}

/// A block of a file that is not progressive, in its own order; the place of its last
/// coefficient that is not zero, as they are written.
fn sequential(bits: *Bits, dc: *const Huffman, ac: *const Huffman, pred: *i32, b: *Block) Error!usize {
    const s = try dc.decode(bits);
    if (s > 11) return error.InvalidData;
    pred.* +%= small.extend(bits.get(@intCast(s)), @intCast(s));
    b[0] = @truncate(pred.*);
    var last: usize = 0;
    var k: usize = 1;
    while (k < 64) {
        const rs = try ac.decode(bits);
        const run = rs >> 4;
        const size: u5 = @intCast(rs & 15);
        if (size == 0) {
            if (run != 15) break;
            k += 16;
            continue;
        }
        k += run;
        if (k > 63) return error.InvalidData;
        b[zigzag[k]] = @truncate(small.extend(bits.get(size), size));
        last = k;
        k += 1;
    }
    return last;
}

/// Block (`x`, `y`) of `c` to its samples; `last` its last coefficient not zero.
fn put(c: *Component, x: usize, y: usize, b: *const Block, last: usize) void {
    const stride = c.across * c.side;
    const out = c.plane[(y * stride + x) * c.side ..];
    if (last == 0 or c.side == 1) {
        // Flat: its mean.
        const v = sample((@as(i32, b[0]) *% c.quant[0] +% 4) >> 3);
        for (0..c.side) |i| @memset(out[i * stride ..][0..c.side], v);
        return;
    }
    switch (c.side) {
        8 => whole(b, &c.quant, out, stride),
        4 => reduced(4, b, &c.quant, out, stride),
        2 => reduced(2, b, &c.quant, out, stride),
        else => unreachable,
    }
}

fn sample(v: i32) u8 {
    return @intCast(std.math.clamp(v +| 128, 0, 255));
}

const V = @Vector(8, i32);

/// The inverse transform in integers, as libjpeg's accurate one. Values no encoder writes wrap.
fn whole(b: *const Block, q: *const [64]u16, out: []u8, stride: usize) void {
    var r: [8]V = undefined;
    for (&r, 0..) |*o, i| {
        const a: @Vector(8, i16) = b[i * 8 ..][0..8].*;
        const m: @Vector(8, u16) = q[i * 8 ..][0..8].*;
        o.* = @as(V, a) *% @as(V, m);
    }
    pass8(&r, 11);
    r = transposed(r);
    pass8(&r, 18);
    r = transposed(r);
    for (r, 0..) |v, i| {
        const c = std.math.clamp(v +| @as(V, @splat(128)), @as(V, @splat(0)), @as(V, @splat(255)));
        out[i * stride ..][0..8].* = @as(@Vector(8, u8), @intCast(c));
    }
}

fn pass8(r: *[8]V, comptime shift: u5) void {
    const k = struct {
        fn f(v: V, comptime c: i32) V {
            return v *% @as(V, @splat(c));
        }
    }.f;
    const e1 = k(r[2] +% r[6], 4433);
    const t2 = e1 -% k(r[6], 15137);
    const t3 = e1 +% k(r[2], 6270);
    const t0 = k(r[0] +% r[4], 1 << 13);
    const t1 = k(r[0] -% r[4], 1 << 13);
    const even = [4]V{ t0 +% t3, t1 +% t2, t1 -% t2, t0 -% t3 };

    const z5 = k(r[7] +% r[3] +% r[5] +% r[1], 9633);
    const z1 = k(r[7] +% r[1], -7373);
    const z2 = k(r[5] +% r[3], -20995);
    const z3 = k(r[7] +% r[3], -16069) +% z5;
    const z4 = k(r[5] +% r[1], -3196) +% z5;
    const odd = [4]V{
        k(r[1], 12299) +% z1 +% z4,
        k(r[3], 25172) +% z2 +% z3,
        k(r[5], 16819) +% z2 +% z4,
        k(r[7], 2446) +% z1 +% z3,
    };
    const round: V = @splat(@as(i32, 1) << (shift - 1));
    const by: @Vector(8, u5) = @splat(shift);
    for (0..4) |i| {
        r[i] = (even[i] +% odd[i] +% round) >> by;
        r[7 - i] = (even[i] -% odd[i] +% round) >> by;
    }
}

fn transposed(r: [8]V) [8]V {
    const lo = [8]i32{ 0, 1, 2, 3, -1, -2, -3, -4 };
    const hi = [8]i32{ 4, 5, 6, 7, -5, -6, -7, -8 };
    const even = [8]i32{ 0, -1, 2, -3, 4, -5, 6, -7 };
    const odd = [8]i32{ 1, -2, 3, -4, 5, -6, 7, -8 };
    const even2 = [8]i32{ 0, 1, -1, -2, 4, 5, -5, -6 };
    const odd2 = [8]i32{ 2, 3, -3, -4, 6, 7, -7, -8 };
    var a: [8]V = undefined;
    for (0..4) |i| {
        a[2 * i] = @shuffle(i32, r[2 * i], r[2 * i + 1], even);
        a[2 * i + 1] = @shuffle(i32, r[2 * i], r[2 * i + 1], odd);
    }
    var c: [8]V = undefined;
    for ([_]usize{ 0, 1, 4, 5 }) |i| {
        c[i] = @shuffle(i32, a[i], a[i + 2], even2);
        c[i + 2] = @shuffle(i32, a[i], a[i + 2], odd2);
    }
    var out: [8]V = undefined;
    for (0..4) |i| {
        out[i] = @shuffle(i32, c[i], c[i + 4], lo);
        out[i + 4] = @shuffle(i32, c[i], c[i + 4], hi);
    }
    return out;
}

/// The block at `n` samples a side, from its `n` × `n` lowest frequencies.
fn reduced(comptime n: usize, b: *const Block, q: *const [64]u16, out: []u8, stride: usize) void {
    const F = @Vector(n, f32);
    // For each frequency, its wave over the `n` samples.
    const waves: [n]F = comptime blk: {
        var w: [n]F = undefined;
        for (0..n) |u| {
            var line: [n]f32 = undefined;
            for (&line, 0..) |*o, x| {
                const angle = @as(f64, @floatFromInt((2 * x + 1) * u)) * std.math.pi / (2 * n);
                const norm: f64 = if (u == 0) @sqrt(1.0 / @as(f64, n)) else @sqrt(2.0 / @as(f64, n));
                o.* = @floatCast(@cos(angle) * norm * @sqrt(@as(f64, n) / 8.0));
            }
            w[u] = line;
        }
        break :blk w;
    };
    var rows: [n]F = @splat(@splat(0));
    for (0..n) |v| for (0..n) |u| {
        const c: f32 = @floatFromInt(@as(i32, b[v * 8 + u]) *% q[v * 8 + u]);
        rows[v] += waves[u] * @as(F, @splat(c));
    };
    inline for (0..n) |y| {
        var line: F = @splat(128);
        inline for (0..n) |v| line += rows[v] * @as(F, @splat(waves[v][y]));
        const o = out[y * stride ..][0..n];
        for (o, @as([n]f32, line)) |*d, v| d.* = @intFromFloat(std.math.clamp(@round(v), 0, 255));
    }
}

test {
    _ = @import("tests/jpeg_test.zig");
}
