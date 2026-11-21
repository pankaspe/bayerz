//! Olympus ORF sensor data. Current cameras (OM-1 and the E-M series) store 12-bit samples
//! with Olympus' lossless compression: per sample, a sign and two low bits, a unary-coded
//! high part and an adaptive number of plain bits, added to a prediction from the
//! neighbours two pixels away (same CFA colour). One bit stream, no restart points.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Tiff = @import("Tiff.zig");
const Metadata = @import("Metadata.zig");
const SensorImage = @import("SensorImage.zig");
const Msb = @import("bit_reader.zig").Msb;

/// Why the sensor data could not be decoded.
pub const Error = error{
    /// A layout Bayerz does not decode (yet): uncompressed, packed, several strips.
    Unsupported,
    /// Missing or inconsistent fields, data outside the file, a corrupt stream.
    InvalidData,
} || Allocator.Error;

/// Bytes before the compressed stream.
const stream_header = 7;
/// The fewest bits one compressed sample takes: 3 + 1 (unary) + 2.
const min_bits_per_sample = 6;

/// Decodes the sensor data of the ORF whose metadata is `m`. The caller owns the result.
pub fn decode(gpa: Allocator, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const ifd = m.ifd0;
    const T = Tiff.tag;
    const width = ifd.int(T.image_width) orelse return invalid(diag, "no image width", null);
    const height = ifd.int(T.image_length) orelse return invalid(diag, "no image length", null);
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension or width * height > limits.max_pixels) {
        Diagnostic.set(diag, .{ .reason = "sensor size out of limits", .value = width *| height, .expected = limits.max_pixels });
        return error.InvalidData;
    }
    const offsets = ifd.ints(T.strip_offsets, 1) orelse return unsupported(diag, "not one strip of sensor data", null);
    const counts = ifd.ints(T.strip_byte_counts, 1) orelse return unsupported(diag, "not one strip of sensor data", null);
    const bits = ifd.int(T.bits_per_sample) orelse 0;
    const compression = ifd.int(T.compression) orelse 0;
    const data = m.tiff.src.slice(offsets.get(0), counts.get(0)) catch
        return invalid(diag, "sensor data outside the file", offsets.get(0));

    const samples = width * height;
    // Olympus marks its compressed data as uncompressed 16-bit: the size tells them apart.
    if (compression != 1 or bits != 16 or data.len >= samples * 2) {
        Diagnostic.set(diag, .{ .reason = "orf layout not supported yet", .value = data.len, .expected = samples });
        return error.Unsupported;
    }
    if (data.len < stream_header + samples * min_bits_per_sample / 8) {
        return invalid(diag, "sensor data too short for its size", offsets.get(0));
    }

    var image: SensorImage = .{ .width = @intCast(width), .height = @intCast(height), .pixels = undefined };
    image.pixels = try gpa.alloc(u16, @intCast(samples));
    errdefer gpa.free(image.pixels);
    decompress(data[stream_header..], image.width, image.height, image.pixels) catch |err| switch (err) {
        error.Truncated => return invalid(diag, "compressed sensor data ends early", offsets.get(0)),
        error.OutOfRange => return invalid(diag, "compressed sensor data decodes out of 12 bits", offsets.get(0)),
    };
    return image;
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

/// Decodes `width * height` samples from the compressed stream `data` (after its 7-byte
/// header) into `out`. No allocation.
pub fn decompress(data: []const u8, width: u32, height: u32, out: []u16) error{ Truncated, OutOfRange }!void {
    std.debug.assert(out.len == @as(usize, width) * height);
    var r: Msb = .init(data);
    for (0..height) |y| {
        // The coder adapts separately to the even and the odd columns, row by row.
        var carries: [2]Carry = .{ .{}, .{} };
        const row = out[y * width ..][0..width];
        if (y < 2) {
            for (row, 0..) |*v, x| {
                const d = sample(&r, &carries[x & 1]);
                v.* = try checked(if (x < 2) d else row[x - 2] + d);
            }
        } else {
            const up = out[(y - 2) * width ..][0..width];
            var x: usize = 0;
            while (x < @min(2, width)) : (x += 1) row[x] = try checked(up[x] + sample(&r, &carries[x & 1]));
            // From here x is even: the pair is (even column, odd column).
            while (x + 1 < width) : (x += 2) {
                inline for (0..2) |p| {
                    const d = sample(&r, &carries[p]);
                    row[x + p] = try checked(predict(row[x + p - 2], up[x + p], up[x + p - 2]) + d);
                }
            }
            if (x < width) row[x] = try checked(predict(row[x - 2], up[x], up[x - 2]) + sample(&r, &carries[0]));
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

inline fn checked(value: i64) error{OutOfRange}!u16 {
    if (@as(u64, @bitCast(value)) > 0xFFF) return error.OutOfRange;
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
