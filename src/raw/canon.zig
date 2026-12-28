//! Canon CR2 sensor data. A classic TIFF marked "CR" after its header, whose fourth IFD holds the
//! samples as one lossless JPEG. The JPEG's lines are not the sensor's: its samples, taken in
//! order, fill the sensor in vertical slices, each from top to bottom. Black, white, white balance
//! and the picture's borders are in Canon's maker note, at places that change with the model
//! (`Tables`).
//!
//! The small ones (sRAW, mRAW) hold pixels instead, brightness and two shared colours, in slices of
//! whole units: black taken off, each colour already multiplied for a white of the camera's
//! (`Levels.balance`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Rect = core.Rect;
const Tiff = @import("Tiff.zig");
const Exif = @import("Exif.zig");
const Metadata = @import("Metadata.zig");
const SensorImage = @import("SensorImage.zig");
const CameraDb = @import("CameraDb.zig");
const ljpeg = @import("ljpeg.zig");
const canon_lens = @import("canon_lens.zig");
const ycc = @import("ycc.zig");
const Cfa = SensorImage.Cfa;

/// Why the sensor data could not be decoded.
pub const Error = error{
    /// A layout Bayerz does not decode (yet).
    Unsupported,
    /// Missing or inconsistent fields, data outside the file, a corrupt stream.
    InvalidData,
    Canceled,
} || Allocator.Error;

/// Canon's own tags: in the raw IFD, then in the maker note.
pub const tag = struct {
    pub const cfa: u16 = 0xC5E0;
    pub const slices: u16 = 0xC640;
    pub const size_kind: u16 = 0xC6C5;
    pub const shot_info: u16 = 0x0004;
    pub const firmware: u16 = 0x0007;
    pub const model_id: u16 = 0x0010;
    pub const white_balances: u16 = 0x0029;
    pub const lens_model: u16 = 0x0095;
    pub const aspect: u16 = 0x009A;
    pub const sensor: u16 = 0x00E0;
    pub const color_data: u16 = 0x4001;
    pub const lens: u16 = 0x4015;
    pub const lighting: u16 = 0x4018;
};

comptime {
    Tiff.expectUniqueTags(tag);
}

/// Whether the file is a CR2.
pub fn isCr2(m: Metadata) bool {
    if (m.tiff.kind != .tiff or m.tiff.big) return false;
    const mark = m.tiff.src.slice(8, 3) catch return false;
    return std.mem.eql(u8, mark, "CR\x02");
}

/// The maker note of a file whose maker is Canon: an IFD without a header, its offsets the
/// file's.
pub fn note(m: Metadata) ?Tiff.Ifd {
    if (m.cr3) |c| return c.note;
    const make = m.exif.make orelse return null;
    if (!std.ascii.startsWithIgnoreCase(make, "canon")) return null;
    const at = m.exif.maker_note orelse return null;
    return m.tiff.ifd(at.offset, null) catch null;
}

/// The samples' place and layout, checked: sizes within limits, data within the file.
pub const Raw = struct {
    width: u32,
    height: u32,
    cfa: Cfa,
    /// How many vertical slices come before the last, and how wide each is; the last has the rest.
    slices: u32,
    slice: u32,
    jpeg: ljpeg.Decoder,
    /// Of the small ones: how their pixels become red, green and blue. `width` and `height` count
    /// pixels, the slices units.
    small: ?Small = null,
};

/// How the brightness and the colours of a small raw are written.
pub const Small = struct {
    /// Added to the brightness of the first bodies' black.
    offset: i32 = 0,
    /// The bodies from the 5D Mark II to the 60D: colours four times coarser, their zero this much
    /// above, and a matrix of their own.
    coarse: ?i32 = null,

    /// The bodies by Canon's number, `firmware` where the 5D Mark II's changed the zero.
    pub fn of(id: u64, firmware: []const u8, sampling: ljpeg.Sampling) Small {
        const s: i32 = if (sampling == .quarter) 3 else 1;
        const early = (s + 1) * 4;
        const late = s * 2;
        return switch (id) {
            0x8000_0218 => .{ .coarse = if (newer(firmware)) late else early }, // 5D Mark II
            // 7D, 50D, 1D Mark IV, 60D. The first two's shadows are purple with the early zero, which
            // other decoders give them.
            0x8000_0250, 0x8000_0261, 0x8000_0281, 0x8000_0287 => .{ .coarse = late },
            else => .{ .offset = if (id != 0 and id < 0x8000_0218) -512 else 0 },
        };
    }

    /// Whether a "Firmware Version 1.0.7" is after 1.0.6.
    fn newer(firmware: []const u8) bool {
        const from = std.mem.findAny(u8, firmware, "0123456789") orelse return false;
        var it = std.mem.splitScalar(u8, std.mem.trimEnd(u8, firmware[from..], "\x00 "), '.');
        for ([3]u32{ 1, 0, 6 }) |limit| {
            const v = std.fmt.parseInt(u32, it.next() orelse "0", 10) catch return false;
            if (v != limit) return v > limit;
        }
        return false;
    }

    pub inline fn rgb(s: Small, brightness: u16, first: u16, second: u16) [3]u16 {
        const y = @as(i32, brightness) + s.offset;
        const b = @as(i32, first) - 16384;
        const r = @as(i32, second) - 16384;
        if (s.coarse) |zero| {
            // A corrupt stream says colours past the 15 bits: 64 bits hold any.
            const cb: i64 = b * 4 + zero;
            const cr: i64 = r * 4 + zero;
            return .{
                ycc.sample(y + @as(i32, @intCast((50 * cb + 22929 * cr) >> 14))),
                ycc.sample(y + @as(i32, @intCast((-5640 * cb - 11751 * cr) >> 14))),
                ycc.sample(y + @as(i32, @intCast((29040 * cb - 101 * cr) >> 14))),
            };
        }
        return .{ ycc.sample(y + r), ycc.sample(y + ((-778 * b - (r << 11)) >> 12)), ycc.sample(y + b) };
    }
};

/// Where the note that has the colour table is.
pub fn colorNote(m: Metadata) ?Tiff.Ifd {
    if (m.cr3) |c| if (c.colors) |ifd| return ifd;
    return note(m);
}

/// The lens's corrections the camera made, for the picture `crop`.
pub fn lens(m: Metadata, crop: Rect, small: bool) SensorImage.Lens {
    const n = (if (m.cr3) |c| c.lens else null) orelse note(m) orelse return .{};
    const b = n.bytes(tag.lens, max_field) orelse return .{};
    const fixed = if (m.exif.model) |s| std.ascii.startsWithIgnoreCase(s, "canon powershot") else false;
    const rf = if (m.exif.lens_model) |s| std.mem.startsWith(u8, s, "RF") else false;
    return canon_lens.read(.{ .bytes = b, .endian = n.tiff.endian }, .{ .crop = crop, .small = small, .drawn = fixed or rf });
}

/// Finds and checks the sensor data of the CR2 whose metadata is `m`.
pub fn open(m: Metadata, diag: ?*Diagnostic) Error!Raw {
    const T = Tiff.tag;
    var buf: [4]Tiff.Ifd = undefined;
    const found = m.tiff.chain(&buf, null);
    if (found.ifds.len < 4) return unsupported(diag, "cr2 without a raw ifd", found.ifds.len);
    const ifd = found.ifds[3];
    const offset = ifd.int(T.strip_offsets) orelse return invalid(diag, "cr2 without sensor data", null);
    const size = ifd.int(T.strip_byte_counts) orelse return invalid(diag, "cr2 without sensor data", null);
    const data = m.tiff.src.slice(offset, size) catch return invalid(diag, "sensor data outside the file", offset);
    const d = try ljpeg.Decoder.initSubsampled(data, diag);
    if (d.frame.sampling != .full) return openSmall(m, ifd, d, diag);
    if (d.frame.components == 3) return unsupported(diag, "cr2 of three whole colours", null);
    if (d.point_transform != 0) return unsupported(diag, "cr2 with a point transform", d.point_transform);

    const samples: u64 = d.frame.samples();
    // How many slices of one width, that width, the last one's. The oldest have none.
    var width: u64 = d.lineLen();
    var slices: u64 = 0;
    var slice: u64 = 0;
    if (ifd.ints(tag.slices, 3)) |s| if (s.len() == 3) {
        const sum = s.get(0) *| s.get(1) +| s.get(2);
        // Two PowerShots (G16, S120) state one slice, narrower than their sensor.
        if (s.get(0) != 0 or (sum != 0 and samples % sum == 0)) {
            slices = s.get(0);
            slice = s.get(1);
            width = sum;
        }
    };
    if (width == 0 or width > limits.max_dimension or slices > width or samples > limits.max_pixels) return invalid(diag, "sensor size out of limits", width);
    if (samples % width != 0 or (slices != 0 and (slice == 0 or slices * slice == width))) return invalid(diag, "cr2 slices do not fit the sensor data", width);
    const height = samples / width;
    if (height > limits.max_dimension) return invalid(diag, "sensor size out of limits", height);
    if (ifd.int(T.image_width)) |w| if (w != width) return invalid(diag, "cr2 slices do not add up to its width", w);
    return .{
        .width = @intCast(width),
        .height = @intCast(height),
        .slices = @intCast(slices),
        .slice = @intCast(slice),
        .cfa = switch (ifd.int(tag.cfa) orelse 1) {
            1 => .bayer("RGGB"),
            2 => .bayer("BGGR"),
            3 => .bayer("GBRG"),
            4 => .bayer("GRBG"),
            else => |v| return unsupported(diag, "cr2 colour filter pattern not bayer", v),
        },
        .jpeg = d,
    };
}

/// The small raw `d`. Its JPEG's sides are not the picture's (only their product is): those are in
/// the maker note.
fn openSmall(m: Metadata, ifd: Tiff.Ifd, d: ljpeg.Decoder, diag: ?*Diagnostic) Error!Raw {
    const n = note(m) orelse return unsupported(diag, "canon small raw without a maker note", null);
    var width: u64 = d.frame.width;
    var height: u64 = d.frame.height;
    const pixels = width * height;
    if (shorts(n, tag.sensor)) |v| if (v.get(1)) |w| if (v.get(2)) |h| if (@as(u64, w) * h == pixels) {
        width = w;
        height = h;
    };
    const sampling = d.frame.sampling;
    if (width > limits.max_dimension or height > limits.max_dimension or pixels > limits.max_pixels) return invalid(diag, "sensor size out of limits", pixels);
    if (width % 2 != 0 or height % sampling.rows() != 0) return invalid(diag, "canon small raw not of whole units", width);
    // A bit a pixel at least: nothing is allocated for a file that cannot hold its image.
    if (d.scan.len < pixels / 8) return invalid(diag, "sensor data too short for its size", d.scan.len);
    const unit = sampling.unit();
    const line = width / 2 * unit;
    var slices: u64 = 0;
    var slice: u64 = 0;
    if (ifd.ints(tag.slices, 3)) |s| if (s.len() == 3 and s.get(0) != 0) {
        slices = s.get(0);
        slice = s.get(1);
        if (slice == 0 or slice % unit != 0 or slices > width or slices *| slice >= line or slices * slice +| s.get(2) != line) {
            return invalid(diag, "cr2 slices do not fit the sensor data", slice);
        }
    };
    if (levels(n).balance == null) return unsupported(diag, "canon small raw without its white balance", null);
    return .{
        .width = @intCast(width),
        .height = @intCast(height),
        .slices = @intCast(slices),
        .slice = @intCast(slice / unit),
        .cfa = undefined,
        .jpeg = d,
        .small = .of(n.int(tag.model_id) orelse 0, n.bytes(tag.firmware, 64) orelse "", sampling),
    };
}

/// Decodes the samples of `r`. They come from `pixels`, the working memory from `gpa`; the caller
/// owns the result.
pub fn decode(gpa: Allocator, pixels: Allocator, io: std.Io, r: Raw, diag: ?*Diagnostic) Error!SensorImage {
    if (r.small) |s| return decodeSmall(gpa, pixels, io, r, s, diag);
    const line = r.jpeg.lineLen();
    const buf = try gpa.alloc(u16, line * 2);
    defer gpa.free(buf);
    const image: SensorImage = .{
        .width = r.width,
        .height = r.height,
        .cfa = r.cfa,
        .pixels = try pixels.alloc(u16, @as(usize, r.width) * r.height),
    };
    errdefer pixels.free(image.pixels);
    var it = r.jpeg.lines();
    var to: Slices = .{ .width = r.width, .height = r.height, .slices = r.slices, .slice = r.slice };
    var row = buf[0..line];
    var up = buf[line..];
    for (0..r.jpeg.frame.height) |_| {
        try it.next(row, up, diag);
        var rest: []const u16 = row;
        while (rest.len != 0) {
            const run = to.take(rest.len);
            @memcpy(image.pixels[run.y * r.width + run.x ..][0..run.n], rest[0..run.n]);
            rest = rest[run.n..];
        }
        std.mem.swap([]u16, &row, &up);
    }
    std.debug.assert(to.left == r.width);
    return image;
}

fn decodeSmall(gpa: Allocator, pixels: Allocator, io: std.Io, r: Raw, small: Small, diag: ?*Diagnostic) Error!SensorImage {
    const line = r.jpeg.unitLineLen();
    const buf = try gpa.alloc(u16, line * 2);
    defer gpa.free(buf);
    const image: SensorImage = .{
        .width = r.width,
        .height = r.height,
        .channels = 3,
        .pixels = try pixels.alloc(u16, @as(usize, r.width) * r.height * 3),
    };
    errdefer pixels.free(image.pixels);
    const sampling = r.jpeg.frame.sampling;
    const picture: ycc.Picture = .{ .width = r.width, .height = r.height, .sampling = sampling, .pixels = image.pixels };
    var it = r.jpeg.units(.stream);
    var to: Slices = .{ .width = r.width / 2, .height = r.height / sampling.rows(), .slices = r.slices, .slice = r.slice };
    var row = buf[0..line];
    var up = buf[line..];
    for (0..r.jpeg.frame.height / sampling.rows()) |_| {
        try it.next(row, up, diag);
        var rest: []const u16 = row;
        while (rest.len != 0) {
            const run = to.take(rest.len / sampling.unit());
            picture.put(rest[0 .. run.n * sampling.unit()], run.x * 2, run.y * sampling.rows());
            rest = rest[run.n * sampling.unit() ..];
        }
        std.mem.swap([]u16, &row, &up);
    }
    std.debug.assert(to.left == r.width / 2);
    try picture.finish(io, small);
    return image;
}

/// Where samples (or units) in order go, over vertical slices.
const Slices = struct {
    width: usize,
    height: usize,
    /// Those before the last, and their width.
    slices: usize,
    slice: usize,
    /// Slices filled, and the first column of the one being filled (the width after the last).
    done: usize = 0,
    left: usize = 0,
    x: usize = 0,
    y: usize = 0,

    const Run = struct { x: usize, y: usize, n: usize };

    /// The place of as many of the next `most` as go side by side.
    fn take(s: *Slices, most: usize) Run {
        const wide = if (s.done < s.slices) s.slice else s.width - s.left;
        const run: Run = .{ .x = s.left + s.x, .y = s.y, .n = @min(most, wide - s.x) };
        s.x += run.n;
        if (s.x < wide) return run;
        s.x = 0;
        s.y += 1;
        if (s.y < s.height) return run;
        s.y = 0;
        s.left += wide;
        s.done += 1;
        return run;
    }
};

/// The picture and the photosites it may borrow from, from the maker note's borders.
pub const Areas = struct { active: Rect, crop: Rect };

pub fn areas(m: Metadata, n: ?Tiff.Ifd, width: u32, height: u32) Areas {
    const sensor: Rect = .sized(width, height);
    const none: Areas = .{ .active = sensor, .crop = sensor };
    const left, const top, const right, const bottom = borders(m, n) orelse return none;
    if (right <= left or bottom <= top or right >= width or bottom >= height) return none;
    const active: Rect = .{ .x = left, .y = top, .width = @as(u32, right) - left + 1, .height = @as(u32, bottom) - top + 1 };
    // Another aspect ratio set in the camera: a part of the picture, when the camera's own is that
    // part too (an S120 at 3:2 keeps its whole picture).
    var crop = active;
    const size: [2]?u64 = if (m.exif.exif_ifd) |x| .{ x.int(Exif.tag.pixel_x_dimension), x.int(Exif.tag.pixel_y_dimension) } else .{ null, null };
    if (if (n) |ifd| ifd.ints(tag.aspect, 16) else null) |a| if (a.len() >= 5 and a.get(1) == size[0] and a.get(2) == size[1]) {
        const c = [4]u64{ a.get(3), a.get(4), a.get(1), a.get(2) };
        if (c[2] != 0 and c[3] != 0 and c[0] +| c[2] <= active.width and c[1] +| c[3] <= active.height) {
            crop = .{ .x = left + @as(u32, @intCast(c[0])), .y = top + @as(u32, @intCast(c[1])), .width = @intCast(c[2]), .height = @intCast(c[3]) };
        }
    };
    return .{ .active = active, .crop = crop };
}

/// The first and the last column and row of the picture.
fn borders(m: Metadata, n: ?Tiff.Ifd) ?[4]u16 {
    var out: [4]u16 = undefined;
    // A CR3 says them beside the samples: right also for a part of the sensor.
    if (m.cr3) |c| if (c.raw) |r| if (r.areas) |b| if (b.len >= 24) {
        for (&out, 0..) |*o, k| o.* = std.mem.readInt(u16, b[16 + 2 * k ..][0..2], .big);
        return out;
    };
    // The size in bytes, the sensor's, two unknown, then these.
    const v = shorts(n orelse return null, tag.sensor) orelse return null;
    for (&out, 5..) |*o, k| o.* = v.get(k) orelse return null;
    return out;
}

/// What developing the samples needs; null where the file does not say.
pub const Levels = struct {
    /// Red, green on red rows, green on blue rows, blue.
    black: ?[4]u16 = null,
    white: ?u16 = null,
    /// These two count in 14 bits even when the samples have 12.
    fourteen_bits: bool = false,
    /// The multipliers of red, green and blue.
    wb: ?[3]f64 = null,
    presets: [SensorImage.white_preset_count]?[3]f64 = @splat(null),
    /// What a small raw's samples were multiplied by, red, green and blue.
    balance: ?[3]f64 = null,
};

/// Where a version of Canon's colour table has what: positions in 16-bit words.
const Table = struct {
    as_shot: u16,
    /// Daylight, then shade, cloudy, tungsten and fluorescent, `step` apart.
    daylight: u16,
    flash: u16,
    step: u16 = 5,
    black: ?u16 = null,
    white: ?u16 = null,
    /// Of the small raws: the multipliers that undo their white balance.
    small: ?u16 = null,
};

/// The table's layout, by its length and the version in its first word.
fn tableOf(length: u64, version: i16) ?Table {
    return switch (length) {
        582 => .{ .as_shot = 0x19, .daylight = 0x23, .flash = 0x3C },
        653 => .{ .as_shot = 0x22, .daylight = 0x27, .flash = 0x45 },
        796 => .{ .as_shot = 0x3F, .daylight = 0x4E, .flash = 0x6C, .black = 0xC4 },
        674, 692, 702, 1227, 1250, 1251, 1337, 1338, 1346 => .{
            .as_shot = 0x3F,
            .daylight = 0x53,
            .flash = 0x71,
            .black = switch (version) {
                4, 5 => 0x2B4,
                6, 7 => 0x2CB,
                9 => 0x2CF,
                else => 0xE7,
            },
            .white = switch (version) {
                4, 5 => 0x2B9,
                6, 7 => 0x2D0,
                9 => 0x2D4,
                else => null,
            },
            .small = 0x4E,
        },
        // The PowerShots and the M bodies: the white they state is not where their sensors clip.
        5120 => if (version == -4)
            .{ .as_shot = 0x47, .daylight = 0x67, .flash = 0x97, .step = 8, .black = 0x14D }
        else
            .{ .as_shot = 0x47, .daylight = 0x5B, .flash = 0x79, .black = 0x108 },
        1273, 1275 => .{ .as_shot = 0x3F, .daylight = 0x67, .flash = 0x85, .black = 0x1DF, .white = 0x1E4, .small = 0x62 },
        1312, 1313, 1316, 1506 => .{
            .as_shot = 0x3F,
            .daylight = 0x80,
            .flash = 0x9E,
            .black = if (version == 11) 0x2D8 else 0x1F8,
            .white = if (version == 11) 0x2DD else 0x1FD,
            .small = 0x7B,
        },
        1353, 1560, 1592, 1602 => .{
            .as_shot = 0x3F,
            .daylight = 0x85,
            .flash = 0xA3,
            .black = if (version == 14) 0x22C else 0x30A,
            .white = if (version == 14) 0x231 else 0x30F,
            .small = 0x80,
        },
        1816, 1820, 1824 => .{ .as_shot = 0x47, .daylight = 0x88, .flash = 0xA6, .black = 0x149, .white = 0x31D },
        2024, 3656 => .{ .as_shot = 0x55, .daylight = 0x96, .flash = 0xB4, .black = 0x157, .white = 0x32B },
        3973, 3778, 3447, 4528 => if (length == 3973 or (length == 3778 and version & 0xFF <= 0x40))
            .{ .as_shot = 0x69, .daylight = 0xCD, .flash = 0xEB, .black = 0x16B, .white = 0x281 }
        else
            .{ .as_shot = 0x69, .daylight = 0x6E, .flash = 0x87, .black = 0x17F, .white = 0x295 },
        else => null,
    };
}

pub fn levels(n: ?Tiff.Ifd) Levels {
    var out: Levels = .{};
    const ifd = n orelse return out;
    const e = ifd.find(tag.color_data) orelse return older(ifd);
    const v = shorts(ifd, tag.color_data) orelse return out;
    const t = tableOf(e.count, @bitCast(v.get(0) orelse return out)) orelse return out;
    out.wb = v.white(t.as_shot);
    out.fourteen_bits = e.count == 1227;
    // Daylight, cloudy, shade, tungsten, fluorescent, flash.
    const at = [SensorImage.white_preset_count]u16{ t.daylight, t.daylight + 2 * t.step, t.daylight + t.step, t.daylight + 3 * t.step, t.daylight + 4 * t.step, t.flash };
    for (&out.presets, at) |*o, k| o.* = v.white(k);
    if (t.small) |k| if (v.white(k)) |b| {
        out.balance = .{ 1024 / b[0], 1024 / b[1], 1024 / b[2] };
    };
    if (t.black) |k| if (v.four(k)) |b| {
        if (std.mem.min(u16, &b) != 0) out.black = b;
    };
    if (t.white) |k| if (v.get(k)) |w| {
        if (w != 0) out.white = w;
    };
    return out;
}

/// The G9's: four 32-bit words a light (green, red, blue, green), from the second of every
/// eight, in the order of the camera's setting.
fn older(ifd: Tiff.Ifd) Levels {
    var out: Levels = .{};
    const e = ifd.find(tag.white_balances) orelse return out;
    const b = ifd.prefix(e, 4 * 0x50) orelse return out;
    const lights = struct {
        bytes: []const u8,
        endian: std.builtin.Endian,
        fn at(l: @This(), k: usize) ?[3]f64 {
            const from = (2 + 8 * k) * 4;
            if (from + 16 > l.bytes.len) return null;
            var w: [4]u32 = undefined;
            for (&w, 0..) |*o, i| o.* = std.mem.readInt(u32, l.bytes[from + i * 4 ..][0..4], l.endian);
            return whole(.{ w[1], w[0], w[2] });
        }
    }{ .bytes = b, .endian = ifd.tiff.endian };
    const setting = if (shorts(ifd, tag.shot_info)) |s| s.get(7) orelse 0 else 0;
    // Auto, daylight, cloudy, tungsten, fluorescent, flash as the camera numbers its settings.
    out.wb = lights.at(switch (setting) {
        0...4 => setting,
        5 => 6,
        else => 0,
    });
    for (&out.presets, [_]?usize{ 1, 2, null, 3, 4, 6 }) |*o, k| if (k) |i| {
        o.* = lights.at(i);
    };
    return out;
}

/// The 16-bit words of a field, whatever type it is said to have.
const Words = struct {
    bytes: []const u8,
    endian: std.builtin.Endian,

    fn get(w: Words, k: usize) ?u16 {
        if (k * 2 + 2 > w.bytes.len) return null;
        return std.mem.readInt(u16, w.bytes[k * 2 ..][0..2], w.endian);
    }

    fn four(w: Words, k: usize) ?[4]u16 {
        var out: [4]u16 = undefined;
        for (&out, 0..) |*o, i| o.* = w.get(k + i) orelse return null;
        return out;
    }

    /// Red, green, green, blue.
    fn white(w: Words, k: usize) ?[3]f64 {
        const v = w.four(k) orelse return null;
        return whole(.{ v[0], v[1], v[3] });
    }
};

/// Longest field read; the colour tables are up to 10 KB.
const max_field = 1 << 14;

fn shorts(ifd: Tiff.Ifd, t: u16) ?Words {
    return .{ .bytes = ifd.bytes(t, max_field) orelse return null, .endian = ifd.tiff.endian };
}

fn whole(v: [3]u32) ?[3]f64 {
    var out: [3]f64 = undefined;
    for (&out, v) |*o, x| {
        if (x == 0 or x > 0x7FFF_FFFF) return null;
        o.* = @floatFromInt(x);
    }
    return out;
}

/// The black of a body that does not state it, by pattern position from the corner of `active`: the
/// mean of the sensor's covered columns left of it; null when there are too few.
pub fn maskedBlack(image: SensorImage, active: Rect) ?[4]f32 {
    // Light comes in a dozen columns before the picture.
    const from = 2;
    if (active.x < from + 8 + lit) return null;
    const to = active.x - lit;
    var out: [4]f32 = undefined;
    for (&out, 0..) |*o, k| {
        var sum: u64 = 0;
        var n: u64 = 0;
        var y = active.y + k / 2;
        while (y < active.y + active.height) : (y += 2) {
            const row = image.row(@intCast(y));
            // The columns of the same colour.
            var x = from + (active.x + k + from) % 2;
            while (x < to) : (x += 2) {
                sum += row[x];
                n += 1;
            }
        }
        if (n == 0) return null;
        o.* = @floatCast(@as(f64, @floatFromInt(sum)) / @as(f64, @floatFromInt(n)));
    }
    return out;
}

const lit = 16;

/// Which of its whites a sensitivity has, for the bodies whose files do not say.
pub fn whiteOf(camera: *const CameraDb.Camera, iso: ?u32) ?f32 {
    const v = iso orelse return camera.white;
    if (v <= 125) return camera.white_base orelse camera.white;
    // 160, 320, 640, 1250, 2500, 5000...
    var k: u32 = 160;
    while (k <= 1 << 20) : (k *= 2) {
        if (v <= k and v >= k - k / 32) return camera.white_pulled orelse camera.white;
    }
    return camera.white;
}

/// Stops to take off the default exposure: an EOS's ISO 50 is its 100, exposed a stop more.
pub fn pulledStops(e: Exif) f64 {
    const model = e.model orelse return 0;
    return if (std.ascii.startsWithIgnoreCase(model, "canon eos") and (e.iso orelse 100) < 100) 1 else 0;
}

/// Whether Highlight Tone Priority was on: the camera exposed a stop less, to keep the lights.
pub fn savedHighlights(n: ?Tiff.Ifd) bool {
    const ifd = n orelse return false;
    const b = ifd.bytes(tag.lighting, max_field) orelse return false;
    if (b.len < 16) return false;
    // 32-bit words: the size, two other settings, this one (1 on, 2 stronger).
    const v = std.mem.readInt(u32, b[12..16], ifd.tiff.endian);
    return v == 1 or v == 2;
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
    _ = @import("tests/canon_test.zig");
}
