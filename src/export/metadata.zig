//! What a written picture says about itself: the RAW's own facts (its summary, as the helper
//! wrote it and Bayerz checked it) as EXIF, with Bayerz as the software, the place only when
//! asked.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const codec = @import("bz_codec");
const exif = codec.exif;

/// What goes into the file.
pub const Choice = struct {
    /// Nothing at all when false, not even Bayerz's name.
    write: bool = true,
    /// The camera, the lens, the owner, the date and the exposure.
    shooting: bool = true,
    /// Where the photo was taken: left out unless asked (a photo shared tells where its
    /// author was).
    gps: bool = false,
    /// Bayerz named as the software.
    software: bool = true,

    /// Nothing of the RAW's, nor Bayerz's name: no metadata at all.
    pub fn none(c: Choice) bool {
        return !c.write or (!c.shooting and !c.gps and !c.software);
    }
};

/// The software every written picture names.
pub const software = "Bayerz " ++ core.version;

/// The fields of a picture from `summary` (null when the file's could not be read: then only
/// Bayerz's own), in `a`; null when `choice` writes nothing. `srgb`: the picture's space.
pub fn fields(a: Allocator, summary: ?[]const u8, choice: Choice, srgb: bool) Allocator.Error!?exif.Fields {
    if (choice.none()) return null;
    var f: exif.Fields = .{ .software = if (choice.software) software else null, .color_space = if (srgb) 1 else 0xFFFF };
    const json = summary orelse return f;
    const doc = std.json.parseFromSliceLeaky(std.json.Value, a, json, .{ .duplicate_field_behavior = .use_last }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return f,
    };
    const root = switch (doc) {
        .object => |o| o,
        else => return f,
    };
    if (choice.gps) f.gps = gps(object(root, "location"));
    if (!choice.shooting) return f;
    const camera = object(root, "camera");
    const lens = object(root, "lens");
    const capture = object(root, "capture");
    f.make = text(camera, "make");
    f.model = text(camera, "model");
    f.body_serial_number = text(camera, "serial_number");
    f.artist = text(camera, "artist");
    f.copyright = text(camera, "copyright");
    f.lens_make = text(lens, "make");
    f.lens_model = text(lens, "model");
    f.lens_serial_number = text(lens, "serial_number");
    f.date_time_original = text(capture, "date_time_original");
    f.offset_time_original = text(capture, "offset_time_original");
    f.exposure_time = rational(capture, "exposure_time_s");
    f.f_number = rational(capture, "f_number");
    f.iso = int(u32, capture, "iso");
    if (fraction(capture, "exposure_bias_ev")) |v| {
        if (std.math.cast(i32, v[0])) |n| if (std.math.cast(i32, v[1])) |d| {
            f.exposure_bias = .{ .numerator = n, .denominator = d };
        };
    }
    f.focal_length = rational(capture, "focal_length_mm");
    f.focal_length_35mm = int(u16, capture, "focal_length_35mm");
    f.exposure_program = int(u16, object(capture, "exposure_program"), "code");
    f.metering_mode = int(u16, object(capture, "metering_mode"), "code");
    f.flash = int(u16, object(capture, "flash"), "code");
    f.white_balance = int(u16, object(capture, "white_balance"), "code");
    return f;
}

fn gps(o: ?std.json.ObjectMap) ?exif.Gps {
    const lat_ref = letter(o, "latitude_ref", "NS") orelse return null;
    const lon_ref = letter(o, "longitude_ref", "EW") orelse return null;
    return .{
        .latitude = three(o, "latitude_dms") orelse return null,
        .latitude_ref = lat_ref,
        .longitude = three(o, "longitude_dms") orelse return null,
        .longitude_ref = lon_ref,
        .altitude = rational(o, "altitude_m"),
        .below_sea_level = switch ((o.?).get("below_sea_level") orelse .null) {
            .bool => |b| b,
            else => false,
        },
        .time = three(o, "time_utc"),
        .date = text(o, "date_utc"),
    };
}

fn letter(o: ?std.json.ObjectMap, name: []const u8, comptime letters: *const [2]u8) ?u8 {
    const s = text(o, name) orelse return null;
    return if (s.len == 1 and (s[0] == letters[0] or s[0] == letters[1])) s[0] else null;
}

fn three(o: ?std.json.ObjectMap, name: []const u8) ?[3]exif.Rational {
    const list = switch ((o orelse return null).get(name) orelse return null) {
        .array => |l| l.items,
        else => return null,
    };
    if (list.len != 3) return null;
    var out: [3]exif.Rational = undefined;
    for (list, &out) |item, *r| r.* = asRational(switch (item) {
        .object => |x| x,
        else => return null,
    }) orelse return null;
    return out;
}

fn object(o: ?std.json.ObjectMap, name: []const u8) ?std.json.ObjectMap {
    return switch ((o orelse return null).get(name) orelse return null) {
        .object => |x| x,
        else => null,
    };
}

/// A text as the summary has it (checked: no control character), cut to what EXIF takes
/// without splitting a character.
fn text(o: ?std.json.ObjectMap, name: []const u8) ?[]const u8 {
    const s = switch ((o orelse return null).get(name) orelse return null) {
        .string => |s| s,
        else => return null,
    };
    if (s.len == 0 or std.mem.indexOfScalar(u8, s, 0) != null) return null;
    if (s.len <= exif.max_text) return s;
    var n: usize = exif.max_text;
    while (n > 0 and s[n] & 0xC0 == 0x80) n -= 1;
    return s[0..n];
}

fn int(comptime T: type, o: ?std.json.ObjectMap, name: []const u8) ?T {
    return switch ((o orelse return null).get(name) orelse return null) {
        .integer => |v| std.math.cast(T, v),
        else => null,
    };
}

/// `{"numerator": N, "denominator": D}`.
fn fraction(o: ?std.json.ObjectMap, name: []const u8) ?[2]i64 {
    const x = object(o, name) orelse return null;
    return .{ int(i64, x, "numerator") orelse return null, int(i64, x, "denominator") orelse return null };
}

fn rational(o: ?std.json.ObjectMap, name: []const u8) ?exif.Rational {
    return asRational(object(o, name) orelse return null);
}

fn asRational(x: std.json.ObjectMap) ?exif.Rational {
    return .{ .numerator = int(u32, x, "numerator") orelse return null, .denominator = int(u32, x, "denominator") orelse return null };
}

test {
    _ = @import("tests/metadata_test.zig");
}
