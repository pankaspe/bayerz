//! What the darkroom shows of a file: its summary as JSON (`summaryJson`, written by the
//! helper and checked) read back into short texts, one per field. A field missing, or of
//! another shape than the summary writes, is left out.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const describe = @import("root.zig");
const raw = @import("bz_raw");
const Fraction = raw.Tiff.Fraction;
const modes = raw.modes;
const Facts = @This();

/// Longest text kept from the document; longer ones are cut.
pub const max_text = 256;

pub const Field = enum {
    camera,
    camera_serial,
    lens,
    lens_serial,
    taken,
    /// A picture made in the camera from several exposures.
    mode,
    /// The bracket or burst the file belongs to.
    series,
    shutter,
    aperture,
    iso,
    bias,
    focal,
    program,
    metering,
    flash,
    white_balance,
    /// The space the camera makes its JPEG in.
    color_space,
    software,
};

arena: std.heap.ArenaAllocator,
texts: std.EnumArray(Field, ?[]const u8) = .initFill(null),
/// The camera's model alone, for `line`.
model: ?[]const u8 = null,
/// EXIF's ColorSpace code: 1 sRGB, 0xFFFF Adobe RGB.
color_space: ?u16 = null,
/// The summary itself (in the arena), for what an exported picture says about itself.
summary: []const u8 = "",
/// When the photo was taken as EXIF writes it ("YYYY:MM:DD HH:MM:SS"); empty when not known.
taken_exif: []const u8 = "",
/// The camera's modes, as the summary gives them.
shooting: modes.Mode = .{},
/// A few characters saying the mode ("HR", "ND64", "Bkt 6/7"); null for a plain shot.
badge: ?[]const u8 = null,
/// The shooting values as numbers, those known and in range.
iso: ?u32 = null,
focal_mm: ?f64 = null,
f_number: ?f64 = null,
exposure_s: ?f64 = null,

pub const Error = Allocator.Error || error{InvalidDocument};

/// Reads the summary `json`. `error.InvalidDocument`: not a JSON object.
pub fn read(gpa: Allocator, json: []const u8) Error!Facts {
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    const doc = std.json.parseFromSliceLeaky(std.json.Value, scratch.allocator(), json, .{ .duplicate_field_behavior = .use_last }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.InvalidDocument,
    };
    const root = switch (doc) {
        .object => |o| o,
        else => return error.InvalidDocument,
    };
    var f: Facts = .{ .arena = .init(gpa) };
    errdefer f.deinit();
    const a = f.arena.allocator();
    f.summary = try a.dupe(u8, json);
    const camera = object(root, "camera");
    const lens = object(root, "lens");
    const capture = object(root, "capture");

    const make = string(camera, "make");
    f.model = try clean(a, string(camera, "model"));
    if (make != null or f.model != null) {
        var name: Writer.Allocating = .init(scratch.allocator());
        raw.identify.writeCamera(&name.writer, if (make) |m| cut(m) else null, if (f.model) |m| cut(m) else null) catch return error.OutOfMemory;
        f.texts.set(.camera, try print(a, "{f}", .{describe.text(name.written())}));
    }
    f.texts.set(.camera_serial, try clean(a, string(camera, "serial_number")));
    f.texts.set(.software, try clean(a, string(camera, "software")));
    f.texts.set(.lens, try clean(a, string(lens, "model")));
    f.texts.set(.lens_serial, try clean(a, string(lens, "serial_number")));
    if (string(capture, "date_time_original")) |t| {
        f.taken_exif = try clean(a, t) orelse "";
        const offset = string(capture, "offset_time_original");
        f.texts.set(.taken, try print(a, "{f}{s}{f}", .{
            Date{ .t = cut(t) }, if (offset != null) " " else "", describe.text(cut(offset orelse "")),
        }));
    }
    f.shooting = modeOf(object(root, "mode"));
    if (f.shooting.stack) |v| f.texts.set(.mode, try print(a, "{f}", .{describe.StackText{ .s = v }}));
    if (f.shooting.series) |v| f.texts.set(.series, try print(a, "{f}", .{describe.SeriesText{ .s = v }}));
    if (f.shooting.any()) f.badge = try print(a, "{f}", .{describe.Badge{ .m = f.shooting }});
    if (fraction(capture, "exposure_time_s")) |v| f.texts.set(.shutter, try print(a, "{f}", .{describe.Seconds{ .f = v }}));
    if (fraction(capture, "f_number")) |v| if (v.denominator != 0) f.texts.set(.aperture, try print(a, "f/{d:.1}", .{v.value()}));
    if (integer(capture, "iso")) |v| f.texts.set(.iso, try print(a, "{d}", .{v}));
    if (fraction(capture, "exposure_bias_ev")) |v| f.texts.set(.bias, try print(a, "{f}", .{describe.Ev{ .f = v }}));
    if (fraction(capture, "focal_length_mm")) |v| if (v.numerator > 0 and v.denominator > 0) {
        const full = integer(capture, "focal_length_35mm");
        f.texts.set(.focal, if (full != null and full.? > 0)
            try print(a, "{f} ({d} mm in 35 mm)", .{ describe.Millimetres{ .f = v }, full.? })
        else
            try print(a, "{f}", .{describe.Millimetres{ .f = v }}));
    };
    if (integer(capture, "iso")) |v| if (v > 0 and v <= 1 << 24) {
        f.iso = @intCast(v);
    };
    f.focal_mm = positive(fraction(capture, "focal_length_mm"), 100_000);
    f.f_number = positive(fraction(capture, "f_number"), 1000);
    f.exposure_s = positive(fraction(capture, "exposure_time_s"), 1 << 20);
    f.texts.set(.program, try clean(a, string(object(capture, "exposure_program"), "name")));
    f.texts.set(.metering, try clean(a, string(object(capture, "metering_mode"), "name")));
    f.texts.set(.flash, try clean(a, string(object(capture, "flash"), "name")));
    f.texts.set(.white_balance, try clean(a, string(object(capture, "white_balance"), "name")));
    const space = object(capture, "color_space");
    f.texts.set(.color_space, try clean(a, string(space, "name")));
    if (integer(space, "code")) |v| if (v >= 0 and v <= std.math.maxInt(u16)) {
        f.color_space = @intCast(v);
    };
    return f;
}

pub fn deinit(f: *Facts) void {
    f.arena.deinit();
    f.* = undefined;
}

pub fn get(f: *const Facts, field: Field) ?[]const u8 {
    return f.texts.get(field);
}

/// The few that say what a photo is, for a line under it: camera model, lens, focal length,
/// aperture, shutter, ISO, those known, joined by " · ". Nothing when none is.
pub fn line(f: *const Facts, w: *Writer) Writer.Error!void {
    var sep: []const u8 = "";
    const parts = [_]?[]const u8{ f.model, f.get(.lens), f.focalShort(), f.get(.aperture), f.get(.shutter), f.get(.iso) };
    for (parts, 0..) |p, k| if (p) |v| {
        try w.print("{s}{s}{s}", .{ sep, if (k == parts.len - 1) "ISO " else "", v });
        sep = " · ";
    };
}

/// The mode and the series, those known, joined by " · " ("Tripod High Res",
/// "Exposure bracket, frame 6 of 7").
pub fn modeLine(f: *const Facts, w: *Writer) Writer.Error!void {
    var sep: []const u8 = "";
    for ([_]Field{ .mode, .series }) |field| if (f.get(field)) |v| {
        try w.print("{s}{s}", .{ sep, v });
        sep = " · ";
    };
}

/// The focal length without its 35 mm equivalent.
pub fn focalShort(f: *const Facts) ?[]const u8 {
    const v = f.get(.focal) orelse return null;
    return v[0 .. std.mem.indexOf(u8, v, " (") orelse v.len];
}

/// `describe.modeJson`'s object read back; a part of an unknown kind, or with a number out of
/// its range, is left out.
fn modeOf(o: ?std.json.ObjectMap) modes.Mode {
    var m: modes.Mode = .{};
    if (object(o, "stack")) |st| if (string(st, "kind")) |k| if (std.meta.stringToEnum(modes.Stack.Kind, k)) |kind| {
        m.stack = .{
            .kind = kind,
            .stops = ranged(u8, st, "stops", 1, 20),
            .frames = ranged(u32, st, "frames", 1, 1 << 20),
            .variant = ranged(u8, st, "variant", 1, 9),
        };
    };
    if (object(o, "series")) |se| if (string(se, "kind")) |k| if (std.meta.stringToEnum(modes.Series.Kind, k)) |kind| {
        var s: modes.Series = .{
            .kind = kind,
            .shot = ranged(u32, se, "shot", 1, 1 << 20),
            .of = ranged(u32, se, "of", 1, 1 << 20),
        };
        switch (se.get("varies") orelse .null) {
            .array => |list| for (list.items) |v| switch (v) {
                .string => |name| if (std.meta.stringToEnum(modes.Setting, name)) |x| s.varies.insert(x),
                else => {},
            },
            else => {},
        }
        m.series = s;
    };
    return m;
}

/// The fraction's value when it is above zero and at most `max`.
fn positive(v: ?Fraction, max: f64) ?f64 {
    const x = v orelse return null;
    if (x.denominator == 0) return null;
    const value = x.value();
    return if (std.math.isFinite(value) and value > 0 and value <= max) value else null;
}

fn ranged(comptime T: type, o: std.json.ObjectMap, name: []const u8, lo: T, hi: T) ?T {
    const v = integer(o, name) orelse return null;
    return if (v >= lo and v <= hi) @intCast(v) else null;
}

fn object(o: ?std.json.ObjectMap, name: []const u8) ?std.json.ObjectMap {
    return switch ((o orelse return null).get(name) orelse return null) {
        .object => |x| x,
        else => null,
    };
}

fn string(o: ?std.json.ObjectMap, name: []const u8) ?[]const u8 {
    return switch ((o orelse return null).get(name) orelse return null) {
        .string => |s| if (s.len > 0) s else null,
        else => null,
    };
}

fn integer(o: ?std.json.ObjectMap, name: []const u8) ?i64 {
    return switch ((o orelse return null).get(name) orelse return null) {
        .integer => |v| v,
        else => null,
    };
}

/// `{"numerator": N, "denominator": D}`, both integers.
fn fraction(o: ?std.json.ObjectMap, name: []const u8) ?Fraction {
    const x = object(o, name) orelse return null;
    return .{ .numerator = integer(x, "numerator") orelse return null, .denominator = integer(x, "denominator") orelse return null };
}

/// At most `max_text` bytes, not cutting a character.
fn cut(s: []const u8) []const u8 {
    if (s.len <= max_text) return s;
    var n: usize = max_text;
    while (n > 0 and s[n] & 0xC0 == 0x80) n -= 1;
    return s[0..n];
}

fn clean(a: Allocator, s: ?[]const u8) Allocator.Error!?[]const u8 {
    return try print(a, "{f}", .{describe.text(cut(s orelse return null))});
}

fn print(a: Allocator, comptime fmt: []const u8, args: anytype) Allocator.Error![]const u8 {
    return std.fmt.allocPrint(a, fmt, args);
}

/// EXIF's "YYYY:MM:DD HH:MM:SS" as "YYYY-MM-DD HH:MM:SS"; any other text as it is.
const Date = struct {
    t: []const u8,

    pub fn format(d: Date, w: *Writer) Writer.Error!void {
        const t = d.t;
        if (t.len >= 10 and t[4] == ':' and t[7] == ':' and isDigits(t[0..4]) and isDigits(t[5..7]) and isDigits(t[8..10])) {
            return w.print("{s}-{s}-{s}{f}", .{ t[0..4], t[5..7], t[8..10], describe.text(t[10..]) });
        }
        return w.print("{f}", .{describe.text(t)});
    }

    fn isDigits(s: []const u8) bool {
        for (s) |c| if (!std.ascii.isDigit(c)) return false;
        return true;
    }
};

test {
    _ = @import("tests/facts_test.zig");
}
