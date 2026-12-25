//! EXIF metadata: the camera fields of IFD0 and the shooting data of the EXIF IFD. Values are
//! kept as stored (fractions, codes); presentation is the caller's business. Texts are views
//! of the file.

const std = @import("std");
const Tiff = @import("Tiff.zig");
const ByteSource = @import("ByteSource.zig");
const Fraction = Tiff.Fraction;
const Cfa = @import("SensorImage.zig").Cfa;
const Exif = @This();

/// Longest text kept from a field; longer ones are not read.
pub const max_text = 256;

make: ?[]const u8 = null,
model: ?[]const u8 = null,
software: ?[]const u8 = null,
artist: ?[]const u8 = null,
copyright: ?[]const u8 = null,
/// 1 to 8, as TIFF defines it.
orientation: ?u16 = null,
/// "YYYY:MM:DD HH:MM:SS".
date_time_original: ?[]const u8 = null,
/// "+HH:MM".
offset_time_original: ?[]const u8 = null,
/// Seconds.
exposure_time: ?Fraction = null,
f_number: ?Fraction = null,
iso: ?u32 = null,
/// EV.
exposure_bias: ?Fraction = null,
/// Millimetres.
focal_length: ?Fraction = null,
focal_length_35mm: ?u16 = null,
exposure_program: ?u16 = null,
metering_mode: ?u16 = null,
flash: ?u16 = null,
white_balance: ?u16 = null,
/// 1 sRGB, 0xFFFF uncalibrated (cameras: Adobe RGB). What the camera's JPEG is made in; the
/// raw data has no colour space.
color_space: ?u16 = null,
body_serial_number: ?[]const u8 = null,
lens_make: ?[]const u8 = null,
lens_model: ?[]const u8 = null,
lens_serial_number: ?[]const u8 = null,
/// The sensor's colour filter pattern.
cfa_pattern: ?Cfa = null,
/// The EXIF IFD, when there is a readable one.
exif_ifd: ?Tiff.Ifd = null,
/// The maker note, when the EXIF IFD has one whose bytes are in the file.
maker_note: ?MakerNote = null,
/// Where the photo was taken, when the file says (both coordinates readable).
gps: ?Gps = null,

/// The GPS IFD's position and time, as stored.
pub const Gps = struct {
    /// Degrees, minutes, seconds; every denominator non-zero.
    latitude: [3]Fraction,
    /// 'N' or 'S'.
    latitude_ref: u8,
    longitude: [3]Fraction,
    /// 'E' or 'W'.
    longitude_ref: u8,
    /// Metres, above sea level unless `below_sea_level`.
    altitude: ?Fraction = null,
    below_sea_level: bool = false,
    /// UTC hours, minutes, seconds.
    time: ?[3]Fraction = null,
    /// UTC, "YYYY:MM:DD".
    date: ?[]const u8 = null,

    /// Decimal degrees, south and west negative.
    pub fn degrees(dms: [3]Fraction, ref: u8) f64 {
        const v = dms[0].value() + dms[1].value() / 60 + dms[2].value() / 3600;
        return if (ref == 'S' or ref == 'W') -v else v;
    }
};

/// Where a maker note is.
pub const MakerNote = struct {
    /// Its offset in the container's source.
    offset: u64,
    /// Its bytes, read only when sliced.
    src: ByteSource,
};

/// Reads the fields of `ifd0` and of the EXIF IFD it points to. Missing or malformed fields
/// are left null; a broken EXIF pointer only loses the EXIF IFD's fields.
pub fn read(t: Tiff, ifd0: Tiff.Ifd) Exif {
    const T = Tiff.tag;
    return fromIfds(ifd0, pointed(t, ifd0, T.exif_ifd), pointed(t, ifd0, T.gps_ifd));
}

fn pointed(t: Tiff, ifd0: Tiff.Ifd, at: u16) ?Tiff.Ifd {
    return t.ifd(ifd0.int(at) orelse return null, null) catch null;
}

/// `read`, with the EXIF and the GPS IFDs already found.
pub fn fromIfds(ifd0: Tiff.Ifd, exif: ?Tiff.Ifd, gps_ifd: ?Tiff.Ifd) Exif {
    const T = Tiff.tag;
    var e: Exif = .{
        .make = ifd0.text(T.make, max_text),
        .model = ifd0.text(T.model, max_text),
        .software = ifd0.text(T.software, max_text),
        .artist = ifd0.text(T.artist, max_text),
        .copyright = ifd0.text(T.copyright, max_text),
        .orientation = int(u16, ifd0, T.orientation),
        // Panasonic writes the ISO in an RW2's IFD0 only.
        .iso = if (ifd0.tiff.kind == .rw2) int(u32, ifd0, tag.panasonic_iso) else null,
    };
    if (gps_ifd) |g| e.gps = readGps(g.tiff, g);
    const x = exif orelse return e;
    const t = x.tiff;
    e.exif_ifd = x;
    e.date_time_original = x.text(tag.date_time_original, max_text);
    e.offset_time_original = x.text(tag.offset_time_original, max_text);
    e.exposure_time = x.fraction(tag.exposure_time);
    e.f_number = x.fraction(tag.f_number);
    e.iso = int(u32, x, tag.iso) orelse e.iso;
    // The tag has 16 bits: a higher sensitivity is in a later one.
    if (e.iso == 65535) e.iso = int(u32, x, tag.recommended_exposure_index) orelse e.iso;
    e.exposure_bias = x.fraction(tag.exposure_bias);
    e.focal_length = x.fraction(tag.focal_length);
    e.focal_length_35mm = int(u16, x, tag.focal_length_35mm);
    e.exposure_program = int(u16, x, tag.exposure_program);
    e.metering_mode = int(u16, x, tag.metering_mode);
    e.flash = int(u16, x, tag.flash);
    e.white_balance = int(u16, x, tag.white_balance);
    e.color_space = int(u16, x, tag.color_space);
    e.body_serial_number = x.text(tag.body_serial_number, max_text);
    e.lens_make = x.text(tag.lens_make, max_text);
    e.lens_model = x.text(tag.lens_model, max_text);
    // "----": Sony's word for a lens that says nothing.
    if (e.lens_model) |l| if (std.mem.allEqual(u8, l, '-')) {
        e.lens_model = null;
    };
    e.lens_serial_number = x.text(tag.lens_serial_number, max_text);
    if (x.bytes(tag.cfa_pattern, 4 + Cfa.max_sites)) |b| e.cfa_pattern = parseCfa(b, t.endian);
    if (x.find(tag.maker_note)) |note| {
        if (!note.isInline()) {
            if (note.byteLen()) |n| if (t.src.sub(note.offset, n)) |src| {
                e.maker_note = .{ .offset = note.offset, .src = src };
            } else |_| {};
        }
    }
    return e;
}

/// EXIF's CFAPattern: two 16-bit repeat counts (columns, rows), then one colour code per
/// site. Some cameras write the counts in the other byte order: whichever order makes the
/// sizes add up is taken.
pub fn parseCfa(b: []const u8, endian: std.builtin.Endian) ?Cfa {
    if (b.len < 5) return null;
    const other: std.builtin.Endian = if (endian == .little) .big else .little;
    for ([_]std.builtin.Endian{ endian, other }) |e| {
        const w = std.mem.readInt(u16, b[0..2], e);
        const h = std.mem.readInt(u16, b[2..4], e);
        if (w == 0 or h == 0 or @as(u32, w) * h > Cfa.max_sites or b.len != 4 + @as(u32, w) * h) continue;
        var c: Cfa = .{ .width = @intCast(w), .height = @intCast(h), .colors = @splat(0) };
        for (b[4..], 0..) |colour, k| {
            if (colour > Cfa.max_color) return null;
            c.colors[k] = colour;
        }
        return c;
    }
    return null;
}

fn readGps(t: Tiff, g: Tiff.Ifd) ?Gps {
    const lat_ref = letter(g, gps_tag.latitude_ref, "NS") orelse return null;
    const lon_ref = letter(g, gps_tag.longitude_ref, "EW") orelse return null;
    var p: Gps = .{
        .latitude = rationals3(t, g, gps_tag.latitude) orelse return null,
        .latitude_ref = lat_ref,
        .longitude = rationals3(t, g, gps_tag.longitude) orelse return null,
        .longitude_ref = lon_ref,
        .time = rationals3(t, g, gps_tag.time_stamp),
        .date = g.text(gps_tag.date_stamp, max_text),
    };
    if (g.find(gps_tag.altitude)) |a| if (a.type == .rational and a.count == 1) if (g.fraction(gps_tag.altitude)) |v| if (v.denominator != 0) {
        p.altitude = v;
        p.below_sea_level = (g.int(gps_tag.altitude_ref) orelse 0) == 1;
    };
    return p;
}

/// A one-letter reference, one of `letters`.
fn letter(g: Tiff.Ifd, t: u16, comptime letters: *const [2]u8) ?u8 {
    const s = g.text(t, 2) orelse return null;
    if (s.len != 1) return null;
    const c = std.ascii.toUpper(s[0]);
    return if (c == letters[0] or c == letters[1]) c else null;
}

/// Three RATIONALs, none over 0.
fn rationals3(t: Tiff, g: Tiff.Ifd, at: u16) ?[3]Fraction {
    const e = g.find(at) orelse return null;
    if (e.type != .rational or e.count != 3) return null;
    const d = g.data(e, 24) orelse return null;
    var out: [3]Fraction = undefined;
    for (&out, 0..) |*f, k| {
        const n = std.mem.readInt(u32, d[k * 8 ..][0..4], t.endian);
        const den = std.mem.readInt(u32, d[k * 8 + 4 ..][0..4], t.endian);
        if (den == 0) return null;
        f.* = .{ .numerator = n, .denominator = den };
    }
    return out;
}

fn int(comptime T: type, ifd: Tiff.Ifd, t: u16) ?T {
    return std.math.cast(T, ifd.int(t) orelse return null);
}

/// Tag numbers of the EXIF IFD.
pub const tag = struct {
    pub const exposure_time: u16 = 0x829A;
    pub const f_number: u16 = 0x829D;
    pub const exposure_program: u16 = 0x8822;
    pub const iso: u16 = 0x8827;
    pub const recommended_exposure_index: u16 = 0x8832;
    /// In an RW2's IFD0.
    pub const panasonic_iso: u16 = 0x17;
    pub const exif_version: u16 = 0x9000;
    pub const date_time_original: u16 = 0x9003;
    pub const date_time_digitized: u16 = 0x9004;
    pub const offset_time: u16 = 0x9010;
    pub const offset_time_original: u16 = 0x9011;
    pub const offset_time_digitized: u16 = 0x9012;
    pub const shutter_speed_value: u16 = 0x9201;
    pub const aperture_value: u16 = 0x9202;
    pub const brightness_value: u16 = 0x9203;
    pub const exposure_bias: u16 = 0x9204;
    pub const max_aperture_value: u16 = 0x9205;
    pub const metering_mode: u16 = 0x9207;
    pub const light_source: u16 = 0x9208;
    pub const flash: u16 = 0x9209;
    pub const focal_length: u16 = 0x920A;
    pub const maker_note: u16 = 0x927C;
    pub const user_comment: u16 = 0x9286;
    pub const sub_sec_time: u16 = 0x9290;
    pub const sub_sec_time_original: u16 = 0x9291;
    pub const sub_sec_time_digitized: u16 = 0x9292;
    pub const flashpix_version: u16 = 0xA000;
    pub const color_space: u16 = 0xA001;
    pub const pixel_x_dimension: u16 = 0xA002;
    pub const pixel_y_dimension: u16 = 0xA003;
    pub const file_source: u16 = 0xA300;
    pub const scene_type: u16 = 0xA301;
    pub const cfa_pattern: u16 = 0xA302;
    pub const custom_rendered: u16 = 0xA401;
    pub const exposure_mode: u16 = 0xA402;
    pub const white_balance: u16 = 0xA403;
    pub const digital_zoom_ratio: u16 = 0xA404;
    pub const focal_length_35mm: u16 = 0xA405;
    pub const scene_capture_type: u16 = 0xA406;
    pub const gain_control: u16 = 0xA407;
    pub const contrast: u16 = 0xA408;
    pub const saturation: u16 = 0xA409;
    pub const sharpness: u16 = 0xA40A;
    pub const subject_distance_range: u16 = 0xA40C;
    pub const body_serial_number: u16 = 0xA431;
    pub const lens_specification: u16 = 0xA432;
    pub const lens_make: u16 = 0xA433;
    pub const lens_model: u16 = 0xA434;
    pub const lens_serial_number: u16 = 0xA435;
};

/// Tag numbers of the GPS IFD.
pub const gps_tag = struct {
    pub const version_id: u16 = 0x0000;
    pub const latitude_ref: u16 = 0x0001;
    pub const latitude: u16 = 0x0002;
    pub const longitude_ref: u16 = 0x0003;
    pub const longitude: u16 = 0x0004;
    pub const altitude_ref: u16 = 0x0005;
    pub const altitude: u16 = 0x0006;
    pub const time_stamp: u16 = 0x0007;
    pub const date_stamp: u16 = 0x001D;
};

comptime {
    Tiff.expectUniqueTags(tag);
    Tiff.expectUniqueTags(gps_tag);
}

test {
    _ = @import("tests/exif_test.zig");
}
