//! Fujifilm RAF sensor data: where the samples are and how they are packed, their levels and areas,
//! and the lens tables. The compressed kind is in `fuji_codec`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const Rect = core.Rect;
const Tiff = @import("Tiff.zig");
const Raf = @import("Raf.zig");
const Metadata = @import("Metadata.zig");
const SensorImage = @import("SensorImage.zig");
const Cfa = SensorImage.Cfa;
const codec = @import("fuji_codec.zig");
const radial = @import("radial.zig");

/// Why the sensor data could not be read.
pub const Error = codec.Error;

const rows_per_task = 64;

pub const Layout = union(enum) {
    /// 16-bit words, little-endian.
    words,
    /// 12 bits, the first sample in the low ones.
    low12,
    /// 12 bits in 32-bit little-endian words, the first sample in the high ones.
    high12,
    /// 14 bits, in the same way.
    high14,
    compressed: codec.Layout,
};

/// What there is to decode.
pub const Raw = struct {
    width: u32,
    height: u32,
    bits: u5,
    /// From the sensor's corner.
    cfa: Cfa,
    layout: Layout,
    data: []const u8,
};

/// Finds the sensor data of `r` and checks that it adds up.
pub fn open(r: Raf, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!Raw {
    const cfa = try pattern(r, diag);
    const f = r.frame orelse return older(r, cfa, diag);
    const offset = f.int(Raf.tag.offset) orelse return unsupported(diag, "raf without sensor data", null);
    const length = f.int(Raf.tag.length) orelse return unsupported(diag, "raf without sensor data", null);
    if (offset >= r.data.len()) return invalid(diag, "sensor data outside the file", offset);
    const data = r.data.slice(offset, @min(length, r.data.len() - offset)) catch return invalid(diag, "sensor data outside the file", offset);

    if (data.len >= codec.header_size and codec.isCompressed(data[0..codec.header_size])) {
        const l: codec.Layout = try .parse(data[0..codec.header_size], diag);
        // Half of the samples may be guessed, the others take a bit at least: nothing is allocated for
        // a file that cannot hold its image.
        if (data.len < @as(u64, l.width) * l.height / 16) return invalid(diag, "sensor data too short for its size", data.len);
        return .{ .width = l.width, .height = l.height, .bits = l.bits, .cfa = cfa, .layout = .{ .compressed = l }, .data = data[codec.header_size..] };
    }
    const width = f.int(Raf.tag.width) orelse 0;
    const height = f.int(Raf.tag.height) orelse 0;
    const bits = f.int(Raf.tag.bits) orelse 0;
    const n = try count(width, height, diag);
    if (bits != 12 and bits != 14 and bits != 16) return unsupported(diag, "raf bit depth not known", bits);
    const layout: Layout = if (data.len >= 2 * n)
        .words
    else if (bits == 12 and width % 8 == 0 and data.len >= n / 2 * 3)
        (if ((f.int(Raf.tag.high_first) orelse 0) != 0) .high12 else .low12)
    else if (bits == 14 and width % 16 == 0 and data.len >= n / 4 * 7)
        .high14
    else
        return unsupported(diag, "raf packed in a way not known", data.len);
    return .{ .width = @intCast(width), .height = @intCast(height), .bits = @intCast(bits), .cfa = cfa, .layout = layout, .data = data };
}

/// Before 2010 or so: no directory, words of 14 bits.
fn older(r: Raf, cfa: Cfa, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!Raw {
    const size = r.words(Raf.id.full_size, 2) orelse return unsupported(diag, "raf without its sizes", null);
    const n = try count(size[1], size[0], diag);
    const data = r.data.slice(0, r.data.len()) catch return invalid(diag, "sensor data outside the file", null);
    if (data.len < 2 * n) return unsupported(diag, "raf packed in a way not known", data.len);
    return .{ .width = size[1], .height = size[0], .bits = 14, .cfa = cfa, .layout = .words, .data = data };
}

fn count(width: u64, height: u64, diag: ?*Diagnostic) error{InvalidData}!usize {
    const l = core.limits;
    if (width == 0 or height == 0 or width > l.max_dimension or height > l.max_dimension or width * height > l.max_pixels) return invalid(diag, "sensor size out of limits", width);
    return @intCast(width * height);
}

/// The colours of the photosites, from the sensor's corner.
fn pattern(r: Raf, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!Cfa {
    if (r.record(Raf.id.xtrans, 36)) |b| {
        var c: Cfa = .{ .width = 6, .height = 6, .colors = @splat(0) };
        for (c.colors[0..36], 0..) |*o, k| o.* = b[35 - k];
        if (!codec.isXTrans(c)) return invalid(diag, "x-trans pattern not possible", null);
        return c;
    }
    const b = r.record(Raf.id.layout, 4) orelse return unsupported(diag, "raf without a colour filter pattern", null);
    // Photosites at 45 degrees.
    if (b[1] & 8 == 0) return unsupported(diag, "super ccd sensors are not read yet", null);
    // The S5500 gives it from another corner.
    if (r.frame == null) if (r.words(Raf.id.full_size, 2)) |size| if (size[0] == 1740 and size[1] == 2304) return .bayer("RGGB");
    return bayer(b[0..4].*) orelse unsupported(diag, "raf colour filter pattern not known", b[0]);
}

fn bayer(b: [4]u8) ?Cfa {
    var c: Cfa = .{ .width = 2, .height = 2, .colors = @splat(0) };
    // Two rows of greens on odd numbers, the other colour of each on the even one.
    for (c.colors[0..4], 0..) |*o, k| o.* = switch (b[k] & 7) {
        0 => 2,
        1, 3 => 1,
        2 => 0,
        else => return null,
    };
    return if (c.isBayer()) c else null;
}

/// Decodes `r` into samples from `pixels`.
pub fn decode(gpa: Allocator, pixels: Allocator, io: std.Io, r: Raw, diag: ?*Diagnostic) Error!SensorImage {
    const image: SensorImage = .{
        .width = r.width,
        .height = r.height,
        .cfa = r.cfa,
        .pixels = try pixels.alloc(u16, @as(usize, r.width) * r.height),
    };
    errdefer pixels.free(image.pixels);
    switch (r.layout) {
        .compressed => |l| try codec.decode(gpa, io, l, r.cfa, r.data, image.pixels, diag),
        else => {
            var job: Rows = .{ .raw = r, .out = image.pixels };
            try core.parallel.forRange(io, r.height, rows_per_task, &job, Rows.run);
        },
    }
    return image;
}

const Rows = struct {
    raw: Raw,
    out: []u16,

    fn run(s: *Rows, begin: usize, end: usize) void {
        const w = s.raw.width;
        for (begin..end) |y| {
            const out = s.out[y * w ..][0..w];
            switch (s.raw.layout) {
                .words => for (out, 0..) |*o, x| {
                    o.* = std.mem.readInt(u16, s.raw.data[2 * (y * w + x) ..][0..2], .little);
                },
                .low12 => {
                    const in = s.raw.data[y * w / 2 * 3 ..][0 .. w / 2 * 3];
                    for (0..w / 2) |k| {
                        const v = std.mem.readInt(u24, in[3 * k ..][0..3], .little);
                        out[2 * k] = @truncate(v & 0xFFF);
                        out[2 * k + 1] = @truncate(v >> 12);
                    }
                },
                .high12 => highFirst(12, s.raw.data[y * w / 2 * 3 ..][0 .. w / 2 * 3], out),
                .high14 => highFirst(14, s.raw.data[y * w / 4 * 7 ..][0 .. w / 4 * 7], out),
                .compressed => unreachable,
            }
        }
    }
};

/// Samples of `bits` in 32-bit little-endian words, from the high bits down.
fn highFirst(comptime bits: u16, in: []const u8, out: []u16) void {
    // The fewest words that hold whole samples: 8 of 12 bits, 16 of 14.
    const words = if (bits == 12) 3 else 7;
    const each = words * 32 / bits;
    for (0..out.len / each) |k| {
        var v: @Int(.unsigned, words * 32) = 0;
        for (0..words) |i| v = v << 32 | std.mem.readInt(u32, in[4 * (words * k + i) ..][0..4], .little);
        for (out[each * k ..][0..each], 0..) |*o, i| o.* = @as(@Int(.unsigned, bits), @truncate(v >> @intCast(words * 32 - bits * (i + 1))));
    }
}

/// The maker note, as an IFD: "FUJIFILM", then where its IFD is, from its own start.
pub fn note(m: Metadata) ?Tiff.Ifd {
    if (m.raf == null) return null;
    const src = (m.exif.maker_note orelse return null).src;
    if (!src.startsWith("FUJIFILM")) return null;
    const at = src.int(u32, 8, .little) catch return null;
    return Tiff.headless(src, .little, at).ifd(at, null) catch null;
}

/// What the file says of its samples.
pub const Levels = struct {
    /// Per place of the colour filter pattern, from the sensor's corner.
    black: [36]u32 = @splat(0),
    /// The multipliers of red, green and blue.
    wb: ?[3]f64 = null,
};

pub fn levels(raf: Raf, r: Raw) Levels {
    var out: Levels = .{};
    const places = @as(usize, r.cfa.width) * r.cfa.height;
    if (raf.frame) |f| {
        if (f.ints(Raf.tag.black, 36)) |v| if (v.len() == places) {
            for (out.black[0..places], 0..) |*o, k| o.* = std.math.lossyCast(u32, v.get(k));
        };
        if (f.ints(Raf.tag.white_balance, 3)) |v| if (v.len() == 3) {
            out.wb = multipliers(v.get(1), v.get(0), v.get(2));
        };
    } else if (raf.words(Raf.id.black, 4)) |v| {
        for (out.black[0..4], v) |*o, x| o.* = x;
    }
    // Green, red, green, blue.
    if (out.wb == null) if (raf.words(Raf.id.white_balance, 4)) |v| {
        out.wb = multipliers(v[1], v[0], v[3]);
    };
    return out;
}

fn multipliers(r: u64, g: u64, b: u64) ?[3]f64 {
    var out: [3]f64 = undefined;
    for (&out, [_]u64{ r, g, b }) |*o, v| {
        if (v == 0 or v > 1 << 20) return null;
        o.* = @floatFromInt(v);
    }
    return out;
}

pub const Areas = struct { active: Rect, crop: Rect };

/// Photosites with light taken around the picture, for the demosaic of its borders: as many as every
/// body has.
const margin = 6;

/// The photosites that saw light, and the camera's picture among them.
pub fn areas(raf: Raf, r: Raw) Areas {
    const whole: Rect = .sized(r.width, r.height);
    var crop = whole;
    if (raf.words(Raf.id.crop_origin, 2)) |at| if (raf.words(Raf.id.crop_size, 2)) |size| {
        const c: Rect = .{ .x = at[1], .y = at[0], .width = size[1], .height = size[0] };
        if (!c.isEmpty() and whole.contains(c)) crop = c;
    };
    // The S1 and the SL1000 say the whole sensor, a few photosites more than their JPEG.
    if (crop.width == 4624 and crop.height == 3470) crop = .{ .x = 8, .y = 7, .width = 4608, .height = 3456 };
    const left = crop.x - @min(crop.x, margin);
    const top = crop.y - @min(crop.y, margin);
    return .{ .crop = crop, .active = .{
        .x = left,
        .y = top,
        .width = @min(crop.x + crop.width + margin, r.width) - left,
        .height = @min(crop.y + crop.height + margin, r.height) - top,
    } };
}

/// How many stops darker than its sensitivity the photo was taken, to save the highlights (the
/// camera's dynamic range at 200 or 400 %); below 0 for one taken lighter (sensitivities under the
/// sensor's own).
pub fn savedStops(raf: Raf, r: Raw) f64 {
    const v = raf.words(Raf.id.exposure_bias, 2) orelse return 0;
    const bias: i16 = @bitCast(v[0]);
    if (v[1] == 0) return 0;
    // In stops, a fraction. The X-Trans bodies have one zero each size of sensor, the others their
    // own: there only whole stops count.
    if (r.cfa.isBayer()) {
        if (bias >= 0) return 0;
        return @floatFromInt(@min(3, @divFloor(-@as(i32, bias), v[1])));
    }
    const zero: f64 = if (r.width < 4500) 0.58 else 0.72;
    const stops = -@as(f64, @floatFromInt(bias)) / @as(f64, @floatFromInt(v[1])) - zero;
    // The fraction is of a third of a stop at the finest, written with two decimals.
    return if (@abs(stops) < 0.05) 0 else std.math.clamp(@round(stops * 100) / 100, -2, 3);
}

const max_knots = 32;

/// The lens's distortion and light falloff, from tables of a value per radius.
pub fn lens(raf: Raf, crop: Rect) SensorImage.Lens {
    const f = raf.frame orelse return .{};
    const w: f64 = @floatFromInt(crop.width);
    const h: f64 = @floatFromInt(crop.height);
    const corner = std.math.hypot(w, h) / 2;
    var out: SensorImage.Lens = .{};
    if (Curve.read(f, Raf.tag.distortion)) |c| if (!std.mem.allEqual(f64, c.values[0..c.len], 0)) {
        // By how much, in hundredths, a point is recorded farther out than it should be, at the
        // radius where it is recorded.
        var factors: [33]f64 = undefined;
        for (&factors, 0..) |*o, k| {
            const r = @as(f64, @floatFromInt(k)) / (factors.len - 1) * corner / c.reach;
            o.* = 1;
            for (0..24) |_| o.* = 1 + c.at(r * o.*) / 100;
        }
        out.distortion = radial.fit(.{ .values = &factors }, @min(w, h) / 2 / corner);
    };
    if (Curve.read(f, Raf.tag.vignetting)) |c| {
        // The light that is left, in hundredths.
        var gains: [SensorImage.Lens.knots]f32 = undefined;
        for (&gains, 0..) |*o, k| o.* = @floatCast(100 / c.at(@as(f64, @floatFromInt(k)) / (gains.len - 1) * corner / c.reach));
        if (std.mem.max(f32, &gains) > 1.001) out.vignetting = gains;
    }
    return if (out.valid()) out else .{};
}

/// A table of the lens: how many photosites from the centre to its radius 1, divided by the number of
/// knots; the radii; a value for each.
const Curve = struct {
    reach: f64,
    len: usize,
    radii: [max_knots]f64,
    values: [max_knots]f64,

    fn read(f: Tiff.Ifd, t: u16) ?Curve {
        const v = f.reals(t, 1 + 2 * max_knots) orelse return null;
        const n = (v.len() -| 1) / 2;
        if (n < 4 or v.len() != 1 + 2 * n) return null;
        var c: Curve = .{ .reach = v.get(0) * @as(f64, @floatFromInt(n)), .len = n, .radii = undefined, .values = undefined };
        if (!(c.reach > 100 and c.reach < 100_000)) return null;
        for (c.radii[0..n], c.values[0..n], 1..) |*r, *x, k| {
            r.* = v.get(k);
            x.* = v.get(n + k);
            if (!(r.* >= 0 and r.* < 4) or !(@abs(x.*) <= 1000)) return null;
            if (k > 1 and !(r.* > c.radii[k - 2])) return null;
        }
        return c;
    }

    /// The value at radius `r`; past the last knot, along the last slope.
    fn at(c: Curve, r: f64) f64 {
        var k: usize = 1;
        while (k + 1 < c.len and r > c.radii[k]) k += 1;
        const f = (r - c.radii[k - 1]) / (c.radii[k] - c.radii[k - 1]);
        return c.values[k - 1] + (c.values[k] - c.values[k - 1]) * @min(f, 2);
    }
};

fn invalid(diag: ?*Diagnostic, reason: []const u8, value: ?u64) error{InvalidData} {
    Diagnostic.set(diag, .{ .reason = reason, .value = value });
    return error.InvalidData;
}

fn unsupported(diag: ?*Diagnostic, reason: []const u8, value: ?u64) error{Unsupported} {
    Diagnostic.set(diag, .{ .reason = reason, .value = value });
    return error.Unsupported;
}

test {
    _ = @import("tests/fuji_test.zig");
}
