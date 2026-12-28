//! Lossless JPEG (ITU T.81 process 14, SOF3), as DNG and several raw formats store sensor
//! data: 2 to 16-bit samples, 1 to 4 components sampled 1×1 in one interleaved scan, Huffman
//! coding, predictors 1 to 7, point transform, restart intervals of whole lines; and, for who asks
//! (`initSubsampled`), brightness and two colours the pixels share. Every length, table and code is
//! checked; no allocation.

const std = @import("std");
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const Huffman = @import("Huffman.zig");
const Jpeg = @import("bit_reader.zig").Jpeg;

/// Why a stream was refused.
pub const Error = error{
    /// Valid JPEG that is not a lossless one this decoder reads (baseline, subsampled, ...).
    Unsupported,
    /// Broken headers, tables or codes, or data that ends early.
    InvalidData,
};

const max_components = 4;
/// Most tables a stream defines: four are used, and each one costs far more to prepare than to
/// write down.
const max_tables = 16;

/// How many pixels share their two colours.
pub const Sampling = enum {
    /// None: every component has a sample a pixel.
    full,
    /// Two side by side (4:2:2).
    half,
    /// Two by two (4:2:0).
    quarter,

    /// The rows of pixels a unit spans.
    pub fn rows(s: Sampling) u2 {
        return if (s == .quarter) 2 else 1;
    }

    /// The samples of a unit: the brightness of its pixels, then their two colours.
    pub fn unit(s: Sampling) u3 {
        return if (s == .quarter) 6 else 4;
    }
};

/// The size of the decoded image.
pub const Frame = struct {
    /// Samples per line, of each component.
    width: u16,
    /// Lines.
    height: u16,
    components: u8,
    /// Bits per sample.
    precision: u8,
    sampling: Sampling = .full,

    /// Samples in the whole image, all components.
    pub fn samples(f: Frame) usize {
        const pixels = @as(usize, f.width) * f.height;
        return switch (f.sampling) {
            .full => pixels * f.components,
            .half => pixels * 2,
            .quarter => pixels / 2 * 3,
        };
    }
};

/// A stream whose headers have been read: ready to decode.
pub const Decoder = struct {
    frame: Frame,
    tables: [4]?Huffman = @splat(null),
    /// Huffman table of each component.
    table_of: [max_components]u2 = @splat(0),
    predictor: u3,
    point_transform: u4,
    /// Lines between restart markers; 0 for none.
    restart_lines: u32,
    /// The entropy-coded data, from the first byte after the scan header.
    scan: []const u8,

    /// Reads the headers of `data`, up to the scan. Refuses a subsampled image.
    pub fn init(data: []const u8, diag: ?*Diagnostic) Error!Decoder {
        const d = try initSubsampled(data, diag);
        if (d.frame.sampling != .full) return unsupported(diag, "subsampled lossless jpeg", null);
        return d;
    }

    /// Reads the headers of `data`, up to the scan. An image whose `frame.sampling` is not `full`
    /// is read with `units` only.
    pub fn initSubsampled(data: []const u8, diag: ?*Diagnostic) Error!Decoder {
        if (data.len < 4 or data[0] != 0xFF or data[1] != 0xD8) return invalid(diag, "not a jpeg", 0);
        var d: Decoder = .{ .frame = undefined, .predictor = 1, .point_transform = 0, .restart_lines = 0, .scan = &.{} };
        var have_frame = false;
        var ids: [max_components]u8 = undefined;
        var restart_interval: u32 = 0;
        var defined: usize = 0;
        var at: usize = 2;
        while (true) {
            // Fill bytes (0xFF) may come before a marker.
            while (at + 1 < data.len and data[at] == 0xFF and data[at + 1] == 0xFF) at += 1;
            if (at + 4 > data.len or data[at] != 0xFF) return invalid(diag, "lossless jpeg cut in its headers", at);
            const marker = data[at + 1];
            if (marker == 0xD9) return invalid(diag, "lossless jpeg without a scan", at);
            const length = std.mem.readInt(u16, data[at + 2 ..][0..2], .big);
            if (length < 2 or at + 2 + length > data.len) return invalid(diag, "lossless jpeg segment out of the data", at);
            const seg = data[at + 4 ..][0 .. length - 2];
            const seg_at = at;
            at += 2 + @as(usize, length);
            switch (marker) {
                0xC4 => { // DHT
                    var p: usize = 0;
                    while (p < seg.len) {
                        if (p + 17 > seg.len) return invalid(diag, "broken huffman table", seg_at);
                        if (seg[p] >> 4 != 0 or seg[p] & 0x0F > 3) return unsupported(diag, "huffman table not of a lossless jpeg", seg_at);
                        const counts = seg[p + 1 ..][0..16];
                        var total: usize = 0;
                        for (counts) |c| total += c;
                        if (p + 17 + total > seg.len) return invalid(diag, "broken huffman table", seg_at);
                        defined += 1;
                        if (defined > max_tables) return invalid(diag, "too many huffman tables", seg_at);
                        d.tables[seg[p] & 0x0F] = Huffman.init(counts, seg[p + 17 ..][0..total]) catch
                            return invalid(diag, "impossible huffman codes", seg_at);
                        p += 17 + total;
                    }
                },
                0xC3 => { // SOF3
                    if (seg.len < 6) return invalid(diag, "broken lossless jpeg frame", seg_at);
                    var f: Frame = .{
                        .precision = seg[0],
                        .height = std.mem.readInt(u16, seg[1..3], .big),
                        .width = std.mem.readInt(u16, seg[3..5], .big),
                        .components = seg[5],
                    };
                    if (f.precision < 2 or f.precision > 16 or f.width == 0 or f.height == 0 or
                        f.components == 0 or f.components > max_components or seg.len < 6 + @as(usize, f.components) * 3)
                    {
                        return unsupported(diag, "lossless jpeg frame not read here", seg_at);
                    }
                    for (0..f.components) |c| {
                        ids[c] = seg[6 + c * 3];
                        const factors = seg[7 + c * 3];
                        if (factors == 0x11) continue;
                        if (c != 0 or f.components != 3) return unsupported(diag, "subsampled lossless jpeg", seg_at);
                        f.sampling = switch (factors) {
                            0x21 => .half,
                            0x22 => .quarter,
                            else => return unsupported(diag, "subsampled lossless jpeg", seg_at),
                        };
                        if (f.width % 2 != 0 or f.height % f.sampling.rows() != 0) return unsupported(diag, "subsampled lossless jpeg not of whole units", seg_at);
                    }
                    d.frame = f;
                    have_frame = true;
                },
                0xDD => { // DRI
                    if (seg.len < 2) return invalid(diag, "broken restart interval", seg_at);
                    restart_interval = std.mem.readInt(u16, seg[0..2], .big);
                },
                0xDA => { // SOS
                    if (!have_frame or seg.len < 1 or seg[0] != d.frame.components or seg.len < 1 + @as(usize, seg[0]) * 2 + 3) {
                        return unsupported(diag, "scan not of all the components", seg_at);
                    }
                    for (0..d.frame.components) |c| {
                        if (seg[1 + c * 2] != ids[c]) return unsupported(diag, "scan not of all the components", seg_at);
                        const t = seg[2 + c * 2] >> 4;
                        if (t > 3 or d.tables[t] == null) return invalid(diag, "scan without its huffman table", seg_at);
                        d.table_of[c] = @intCast(t);
                    }
                    const rest = seg[1 + @as(usize, d.frame.components) * 2 ..];
                    if (rest[0] < 1 or rest[0] > 7) return unsupported(diag, "unknown lossless jpeg predictor", seg_at);
                    d.predictor = @intCast(rest[0]);
                    const pt = rest[2] & 0x0F;
                    if (pt >= d.frame.precision) return invalid(diag, "point transform over the precision", seg_at);
                    d.point_transform = @intCast(pt);
                    if (d.frame.sampling != .full and (d.predictor != 1 or pt != 0 or restart_interval != 0)) {
                        return unsupported(diag, "subsampled lossless jpeg with restarts or another predictor", seg_at);
                    }
                    if (restart_interval != 0) {
                        if (restart_interval % d.frame.width != 0) return unsupported(diag, "lossless jpeg restarting inside lines", seg_at);
                        d.restart_lines = restart_interval / d.frame.width;
                    }
                    d.scan = data[at..];
                    // Every sample takes a bit at least: a few bytes cannot claim a huge frame.
                    if (d.frame.samples() > d.scan.len * 8) return invalid(diag, "lossless jpeg too short for its frame", seg_at);
                    return d;
                },
                0xC0...0xC2, 0xC5...0xC7, 0xC9...0xCB, 0xCD...0xCF => return unsupported(diag, "jpeg that is not lossless", seg_at),
                else => {}, // APPn, COM, DQT...: skipped
            }
        }
    }

    /// Decodes the whole image into `out` (`frame.samples()` values), line by line, the
    /// components of each pixel side by side.
    pub fn decode(d: *const Decoder, out: []u16, diag: ?*Diagnostic) Error!void {
        std.debug.assert(out.len == d.frame.samples() and d.frame.sampling == .full);
        const line = d.lineLen();
        var it = d.lines();
        for (0..d.frame.height) |y| {
            try it.next(out[y * line ..][0..line], if (y == 0) &.{} else out[(y - 1) * line ..][0..line], diag);
        }
        if (d.point_transform != 0) {
            for (out) |*v| v.* <<= d.point_transform;
        }
    }

    /// Samples in a line, all components.
    pub fn lineLen(d: *const Decoder) usize {
        return @as(usize, d.frame.width) * d.frame.components;
    }

    /// The image a line at a time, for a caller that keeps only the last one.
    pub fn lines(d: *const Decoder) Lines {
        var l: Lines = .{ .d = d, .scan = d.scan, .r = .init(d.scan), .tables = undefined };
        for (0..d.frame.components) |c| l.tables[c] = &d.tables[d.table_of[c]].?;
        return l;
    }

    /// Samples in a line of units of a subsampled image.
    pub fn unitLineLen(d: *const Decoder) usize {
        return @as(usize, d.frame.width) / 2 * d.frame.sampling.unit();
    }

    /// A subsampled image, a line of units at a time.
    pub fn units(d: *const Decoder, order: Order) Units {
        std.debug.assert(d.frame.sampling != .full);
        var u: Units = .{ .d = d, .r = .init(d.scan), .order = order, .tables = undefined };
        for (&u.tables, d.table_of[0..3]) |*t, k| t.* = &d.tables[k].?;
        return u;
    }
};

/// Which brightness each one of a unit is predicted from.
pub const Order = enum {
    /// The one on its left; a unit's second row, at the start of a line, the one above.
    place,
    /// The one before it in the stream (Canon).
    stream,
};

/// Where the decoding of a subsampled image has got to.
pub const Units = struct {
    d: *const Decoder,
    r: Jpeg,
    order: Order,
    tables: [3]*const Huffman,
    first: bool = true,

    /// Decodes the next line of units into `row` (`unitLineLen()` values: of each unit the
    /// brightness of its pixels, row by row, then the two colours); `up` is the line before
    /// (anything for the first). At most `frame.height / sampling.rows()` calls.
    pub fn next(u: *Units, row: []u16, up: []const u16, diag: ?*Diagnostic) Error!void {
        std.debug.assert(row.len == u.d.unitLineLen() and (u.first or up.len == row.len));
        switch (u.d.frame.sampling) {
            .full => unreachable,
            inline else => |s| switch (u.order) {
                inline else => |o| u.line(s, o, row, up) catch return invalid(diag, "broken huffman code", null),
            },
        }
        u.first = false;
        if (u.r.overrun()) return invalid(diag, "lossless jpeg data ends early", null);
    }

    fn line(u: *Units, comptime sampling: Sampling, comptime order: Order, row: []u16, up: []const u16) Huffman.DecodeError!void {
        const n = comptime sampling.unit();
        const cb = n - 2;
        // The reader in registers for the line.
        var r = u.r;
        // What the unit before left: its brightness on each row, its colours.
        const initial = @as(u16, 1) << @intCast(u.d.frame.precision - 1);
        var top: u16 = if (u.first) initial else up[0];
        var bottom: u16 = undefined;
        var colours: [2]u16 = if (u.first) @splat(initial) else up[cb..][0..2].*;
        var i: usize = 0;
        while (i < row.len) : (i += n) {
            const o = row[i..][0..n];
            o[0] = try after(&r, u.tables[0], top);
            o[1] = try after(&r, u.tables[0], o[0]);
            top = o[1];
            if (sampling == .quarter) {
                o[2] = try after(&r, u.tables[0], if (order == .stream) o[1] else if (i == 0) o[0] else bottom);
                o[3] = try after(&r, u.tables[0], o[2]);
                bottom = o[3];
                if (order == .stream) top = o[3];
            }
            inline for (0..2) |c| {
                colours[c] = try after(&r, u.tables[1 + c], colours[c]);
                o[cb + c] = colours[c];
            }
        }
        u.r = r;
    }

    inline fn after(r: *Jpeg, table: *const Huffman, from: u16) Huffman.DecodeError!u16 {
        const diff = try table.decodeDiff(r);
        return @truncate(@as(u32, @bitCast(@as(i32, from) +% diff)));
    }
};

/// Where the decoding of an image has got to.
pub const Lines = struct {
    d: *const Decoder,
    scan: []const u8,
    r: Jpeg,
    tables: [max_components]*const Huffman,
    y: u32 = 0,
    /// The next line predicts from the initial value: the first, or after a restart.
    first: bool = true,

    /// Decodes the next line into `row` (`lineLen()` values, the point transform not undone);
    /// `up` is the line before, as decoded (anything for the first). At most `frame.height`
    /// calls.
    pub fn next(l: *Lines, row: []u16, up: []const u16, diag: ?*Diagnostic) Error!void {
        const d = l.d;
        const comps: usize = d.frame.components;
        std.debug.assert(row.len == d.lineLen() and (l.y == 0 or up.len == row.len));
        if (d.restart_lines != 0 and l.y != 0 and l.y % d.restart_lines == 0) {
            if (l.r.overrun()) return invalid(diag, "lossless jpeg data ends early", null);
            l.scan = afterRestart(l.scan, l.r.marker_pos orelse l.r.pos) orelse return invalid(diag, "restart marker missing", null);
            l.r = .init(l.scan);
            l.first = true;
        }
        // The reader in registers for the line.
        var r = l.r;
        const tables = &l.tables;
        const initial: i32 = @as(i32, 1) << @intCast(d.frame.precision - d.point_transform - 1);
        // The first pixel: from the initial value on a first line, else from above.
        for (0..comps) |c| {
            const diff = tables[c].decodeDiff(&r) catch return invalid(diag, "broken huffman code", null);
            const base: i32 = if (l.first) initial else up[c];
            row[c] = @truncate(@as(u32, @bitCast(base +% diff)));
        }
        if (l.first or d.predictor == 1) {
            // From the left: DNG's predictor, and every first line. The hot loop, with the
            // component count known at compile time.
            switch (comps) {
                inline 1...max_components => |n| leftRow(n, &r, tables, row) catch return invalid(diag, "broken huffman code", null),
                else => unreachable,
            }
        } else {
            var c: usize = 0;
            for (comps..row.len) |i| {
                const diff = tables[c].decodeDiff(&r) catch return invalid(diag, "broken huffman code", null);
                c = if (c + 1 == comps) 0 else c + 1;
                const a: i32 = row[i - comps];
                const b: i32 = up[i];
                const cc: i32 = up[i - comps];
                const p: i32 = switch (d.predictor) {
                    2 => b,
                    3 => cc,
                    4 => a + b - cc,
                    5 => a + ((b - cc) >> 1),
                    6 => b + ((a - cc) >> 1),
                    else => (a + b) >> 1,
                };
                row[i] = @truncate(@as(u32, @bitCast(p +% diff)));
            }
        }
        l.first = false;
        l.y += 1;
        if (r.overrun()) return invalid(diag, "lossless jpeg data ends early", null);
        l.r = r;
    }
};

/// Decodes the rest of `row` (after its first pixel) predicting from the left, `n`
/// components side by side.
inline fn leftRow(comptime n: usize, r: *Jpeg, tables: *const [max_components]*const Huffman, row: []u16) Huffman.DecodeError!void {
    var i: usize = n;
    while (i < row.len) : (i += n) {
        inline for (0..n) |c| {
            const diff = try tables[c].decodeDiff(r);
            row[i + c] = @truncate(@as(u32, @bitCast(@as(i32, row[i + c - n]) +% diff)));
        }
    }
}

/// The data after the next restart marker (RST0..RST7) at or after `at`.
fn afterRestart(data: []const u8, at: usize) ?[]const u8 {
    var i = at;
    while (i + 1 < data.len) : (i += 1) {
        if (data[i] == 0xFF and data[i + 1] >= 0xD0 and data[i + 1] <= 0xD7) return data[i + 2 ..];
    }
    return null;
}

fn invalid(diag: ?*Diagnostic, reason: []const u8, offset: ?u64) error{InvalidData} {
    Diagnostic.set(diag, .{ .reason = reason, .offset = offset });
    return error.InvalidData;
}

fn unsupported(diag: ?*Diagnostic, reason: []const u8, offset: ?u64) error{Unsupported} {
    Diagnostic.set(diag, .{ .reason = reason, .offset = offset });
    return error.Unsupported;
}

test {
    _ = @import("tests/ljpeg_test.zig");
}
