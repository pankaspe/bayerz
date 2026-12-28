//! Olympus ORF sensor data. Current cameras (OM-1 and the E-M series) store 12-bit samples
//! (14-bit on the OM-3's hand-held High Res) with Olympus' lossless compression: per sample,
//! a sign and two low bits, a unary-coded high part and an adaptive number of plain bits,
//! added to a prediction from the neighbours two pixels away (same CFA colour). One bit
//! stream, no restart points, after a short header whose length the maker note gives.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Tiff = @import("Tiff.zig");
const Metadata = @import("Metadata.zig");
const SensorImage = @import("SensorImage.zig");
const Msb = @import("bit_reader.zig").Msb;
const olympus = @import("olympus.zig");

/// Why the sensor data could not be decoded.
pub const Error = error{
    /// A layout Bayerz does not decode (yet): uncompressed, packed, several strips.
    Unsupported,
    /// Missing or inconsistent fields, data outside the file, a corrupt stream.
    InvalidData,
} || Allocator.Error;

/// Bytes before the compressed stream when the maker note does not say.
pub const default_header = 7;
/// The longest header taken as real.
const max_header = 16;
/// The fewest bits one compressed sample takes: 3 + 1 (unary) + 2.
const min_bits_per_sample = 6;

/// Most strips an uncompressed ORF may have.
const max_strips = 4096;
/// Pixels in one padded group of the 12-bit packed layout, and its bytes (15 + 1 pad).
const packed_group = 10;
const packed_group_bytes = 16;

/// Decodes the sensor data of the ORF whose metadata is `m`. The caller owns the result.
/// Three layouts, told apart by the data's size: Olympus' compression (most bodies), 12-bit
/// packed with a pad byte every ten pixels (E-M5 II High Res) and plain 16-bit samples, the
/// data in the top bits (E-1, E-10, E-20).
pub fn decode(gpa: Allocator, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const ifd = m.ifd0;
    const T = Tiff.tag;
    const width = ifd.int(T.image_width) orelse return invalid(diag, "no image width", null);
    const height = ifd.int(T.image_length) orelse return invalid(diag, "no image length", null);
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension or width * height > limits.max_pixels) {
        Diagnostic.set(diag, .{ .reason = "sensor size out of limits", .value = width *| height, .expected = limits.max_pixels });
        return error.InvalidData;
    }
    const offsets = ifd.ints(T.strip_offsets, max_strips) orelse return unsupported(diag, "no strips of sensor data", null);
    const counts = ifd.ints(T.strip_byte_counts, max_strips) orelse return unsupported(diag, "no strips of sensor data", null);
    if (offsets.len() != counts.len()) return invalid(diag, "strip offsets and counts differ in number", null);
    const bits = ifd.int(T.bits_per_sample) orelse 0;
    const compression = ifd.int(T.compression) orelse 0;
    if (compression != 1 or bits != 16) {
        Diagnostic.set(diag, .{ .reason = "orf layout not supported yet", .value = compression, .expected = 1 });
        return error.Unsupported;
    }
    var total: u64 = 0;
    for (0..offsets.len()) |k| {
        if (!m.tiff.src.contains(offsets.get(k), counts.get(k))) return invalid(diag, "sensor data outside the file", offsets.get(k));
        total += counts.get(k); // no overflow: each count is within the file
    }
    const samples = width * height;
    const s = if (m.olympus_note) |note| note.summary() else olympus.Summary{};

    const Layout = enum { compressed, packed12, plain16 };
    const layout: Layout = if (total == samples * 2)
        .plain16
    else if (offsets.len() == 1 and total * 5 == samples * 8 and width % packed_group == 0)
        .packed12
    else if (offsets.len() == 1 and total < samples * 2)
        .compressed
    else {
        Diagnostic.set(diag, .{ .reason = "orf layout not supported yet", .value = total, .expected = samples * 2 });
        return error.Unsupported;
    };
    const first = m.tiff.src.slice(offsets.get(0), counts.get(0)) catch return invalid(diag, "sensor data outside the file", offsets.get(0));

    var image: SensorImage = .{ .width = @intCast(width), .height = @intCast(height), .pixels = undefined };
    switch (layout) {
        .compressed => {
            const header = s.stream_header orelse default_header;
            if (header > max_header) return unsupported(diag, "orf stream header not understood", header);
            // 12-bit streams, 14-bit on bodies that say so; fewer valid bits only lower white.
            const max: u16 = if (s.valid_bits == 14) 0x3FFF else 0xFFF;
            if (first.len < header + samples * min_bits_per_sample / 8) {
                return invalid(diag, "sensor data too short for its size", offsets.get(0));
            }
            image.pixels = try gpa.alloc(u16, @intCast(samples));
            errdefer gpa.free(image.pixels);
            decompress(first[@intCast(header)..], image.width, image.height, max, image.pixels) catch |err| switch (err) {
                error.Truncated => return invalid(diag, "compressed sensor data ends early", offsets.get(0)),
                error.OutOfRange => return invalid(diag, "compressed sensor data decodes out of its bit depth", offsets.get(0)),
            };
        },
        .packed12 => {
            image.pixels = try gpa.alloc(u16, @intCast(samples));
            unpack12(first, image.pixels);
        },
        .plain16 => {
            const valid = s.valid_bits orelse 12;
            if (valid < 8 or valid > 16) return unsupported(diag, "orf sample depth not supported", valid);
            image.pixels = try gpa.alloc(u16, @intCast(samples));
            errdefer gpa.free(image.pixels);
            var at: usize = 0;
            for (0..offsets.len()) |k| {
                const strip = m.tiff.src.slice(offsets.get(k), counts.get(k)) catch return invalid(diag, "sensor data outside the file", offsets.get(k));
                at += plain(strip, m.tiff.endian, @intCast(16 - valid), image.pixels[at..]);
            }
            // Odd strip lengths drop a byte each: fewer samples than the picture holds.
            if (at != samples) return invalid(diag, "sensor strips end mid-sample", offsets.get(0));
        },
    }
    return image;
}

/// The 12-bit packed layout: each three bytes, read little-endian, hold two samples (the
/// low twelve bits first); a pad byte follows every ten samples. `data` holds exactly
/// `out.len` samples.
pub fn unpack12(data: []const u8, out: []u16) void {
    std.debug.assert(out.len % packed_group == 0 and data.len == out.len / packed_group * packed_group_bytes);
    var g: usize = 0;
    while (g * packed_group < out.len) : (g += 1) {
        const in = data[g * packed_group_bytes ..][0 .. packed_group_bytes - 1];
        const o = out[g * packed_group ..][0..packed_group];
        for (0..packed_group / 2) |k| {
            const v = std.mem.readInt(u24, in[k * 3 ..][0..3], .little);
            o[k * 2] = @intCast(v & 0xFFF);
            o[k * 2 + 1] = @intCast(v >> 12);
        }
    }
}

/// 16-bit samples in `endian`, shifted down by `shift`, into `out` from its start; returns
/// how many were written (a strip's odd last byte is ignored).
fn plain(strip: []const u8, endian: std.builtin.Endian, shift: u4, out: []u16) usize {
    const n = @min(strip.len / 2, out.len);
    for (out[0..n], 0..) |*o, k| o.* = std.mem.readInt(u16, strip[k * 2 ..][0..2], endian) >> shift;
    return n;
}

fn invalid(diag: ?*Diagnostic, reason: []const u8, offset: ?u64) error{InvalidData} {
    Diagnostic.set(diag, .{ .reason = reason, .offset = offset });
    return error.InvalidData;
}

fn unsupported(diag: ?*Diagnostic, reason: []const u8, offset: ?u64) error{Unsupported} {
    Diagnostic.set(diag, .{ .reason = reason, .offset = offset });
    return error.Unsupported;
}

/// Per column parity: the adaptive state of the coder.
const Carry = struct {
    /// The last magnitude read.
    magnitude: i64 = 0,
    /// A running average of the differences.
    average: i64 = 0,
    /// How many small magnitudes in a row.
    run: i64 = 0,
};

/// Decodes `width * height` samples, none above `max`, from the compressed stream `data`
/// (after its header) into `out`. No allocation.
pub fn decompress(data: []const u8, width: u32, height: u32, max: u16, out: []u16) error{ Truncated, OutOfRange }!void {
    std.debug.assert(out.len == @as(usize, width) * height);
    var r: Msb = .init(data);
    for (0..height) |y| {
        // The coder adapts separately to the even and the odd columns, row by row.
        var carries: [2]Carry = .{ .{}, .{} };
        const row = out[y * width ..][0..width];
        if (y < 2) {
            for (row, 0..) |*v, x| {
                const d = sample(&r, &carries[x & 1]);
                v.* = try checked(max, if (x < 2) d else row[x - 2] + d);
            }
        } else {
            const up = out[(y - 2) * width ..][0..width];
            var x: usize = 0;
            while (x < @min(2, width)) : (x += 1) row[x] = try checked(max, up[x] + sample(&r, &carries[x & 1]));
            // From here x is even: the pair is (even column, odd column).
            while (x + 1 < width) : (x += 2) {
                inline for (0..2) |p| {
                    const d = sample(&r, &carries[p]);
                    row[x + p] = try checked(max, predict(row[x + p - 2], up[x + p], up[x + p - 2]) + d);
                }
            }
            if (x < width) row[x] = try checked(max, predict(row[x - 2], up[x], up[x - 2]) + sample(&r, &carries[0]));
        }
        if (r.overrun()) return error.Truncated;
    }
}

/// The next coded difference, as added to the prediction: `(diff << 2) | low`.
inline fn sample(r: *Msb, c: *Carry) i64 {
    // Plain bits that follow: at least 2 (4 after small values), more for large ones.
    const i: u5 = if (c.run < 3) 2 else 0;
    const m16: u16 = @truncate(@as(u64, @bitCast(c.magnitude)));
    const bitlen: u5 = 16 - @as(u5, @intCast(@clz(m16)));
    const nbits: u5 = @max(2 + i, bitlen -| i);

    // Most samples fit one 32-bit window: 3 head bits, the unary high part (at most 12),
    // up to 16 plain bits.
    const win = r.peek(32);
    const head = win >> 29;
    const lz: u32 = @clz(win << 3);
    var high: u32 = undefined;
    var bits: u32 = undefined;
    if (lz < 12) {
        const used: u5 = @intCast(3 + lz + 1);
        high = lz;
        bits = (win << used) >> @intCast(@as(u6, 32) - nbits);
        r.skip(@as(u6, used) + nbits);
    } else {
        r.skip(3 + 12);
        high = r.read(@intCast(@as(u6, 16) - nbits)) >> 1;
        bits = r.read(nbits);
    }
    c.magnitude = (@as(i64, high) << nbits) | bits;
    const diff = (if (head & 4 != 0) ~c.magnitude else c.magnitude) + c.average;
    c.average = (diff * 3 + c.average) >> 5;
    c.run = if (c.magnitude > 16) 0 else c.run + 1;
    return (diff << 2) | (head & 3);
}

inline fn checked(max: u16, value: i64) error{OutOfRange}!u16 {
    if (@as(u64, @bitCast(value)) > max) return error.OutOfRange;
    return @intCast(value);
}

/// The prediction from the samples two columns left (`w`), two rows up (`n`) and both
/// (`nw`): same CFA colour.
inline fn predict(west: u16, north: u16, north_west: u16) i64 {
    // Without branches (they are unpredictable here): every candidate, then selects.
    const w: i64 = west;
    const n: i64 = north;
    const nw: i64 = north_west;
    const dw = @abs(w - nw);
    const dn = @abs(n - nw);
    const between = (nw - w) * (n - nw) > 0; // nw strictly between w and n
    const gradient = if (@max(dw, dn) > 32) w + n - nw else (w + n) >> 1;
    const edge = if (dw > dn) w else n;
    return if (between) gradient else edge;
}

test {
    _ = @import("tests/orf_test.zig");
}
