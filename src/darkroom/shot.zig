//! A photo's shooting data in one line, as the Library's index has it: its name, camera, lens,
//! focal length, aperture, shutter and ISO, those known, joined by " · ".

const std = @import("std");
const Writer = std.Io.Writer;

pub const Shot = struct {
    camera: []const u8 = "",
    lens: []const u8 = "",
    /// Tenths of a millimetre; 0: not known.
    focal: u32 = 0,
    /// Tenths of an f-number; 0: not known.
    aperture: u16 = 0,
    /// Seconds; 0: not known.
    exposure: f32 = 0,
    iso: u32 = 0,
};

/// "_7230018.ORF · OM-1 · M.12-100mm F4.0 · 35 mm · f/8 · 1/800 s · ISO 200"; numbers with
/// decimals take `decimal` for their point.
pub fn line(w: *Writer, name: []const u8, s: Shot, decimal: u8) Writer.Error!void {
    try w.writeAll(name);
    var first = false;
    try gear(w, s, &first);
    try exposure(w, s, decimal, &first);
}

/// "OM-1 · M.12-100mm F4.0", those known; " · " first unless `first` (then cleared).
pub fn gear(w: *Writer, s: Shot, first: *bool) Writer.Error!void {
    if (s.camera.len > 0) try part(w, first, s.camera);
    if (s.lens.len > 0) try part(w, first, s.lens);
}

/// "35 mm · f/8 · 1/800 s · ISO 200", those known; " · " first unless `first` (then cleared).
pub fn exposure(w: *Writer, s: Shot, decimal: u8, first: *bool) Writer.Error!void {
    if (s.focal > 0) {
        try part(w, first, "");
        try tenths(w, s.focal, decimal);
        try w.writeAll(" mm");
    }
    if (s.aperture > 0) {
        try part(w, first, "f/");
        try tenths(w, s.aperture, decimal);
    }
    if (s.exposure > 0 and std.math.isFinite(s.exposure)) {
        try part(w, first, "");
        try seconds(w, s.exposure, decimal);
    }
    if (s.iso > 0) {
        try part(w, first, "ISO ");
        try w.print("{d}", .{s.iso});
    }
}

fn part(w: *Writer, first: *bool, text: []const u8) Writer.Error!void {
    if (!first.*) try w.writeAll(" · ");
    first.* = false;
    try w.writeAll(text);
}

/// A number held in tenths: whole when it is, else with one decimal.
pub fn tenths(w: *Writer, v: u32, decimal: u8) Writer.Error!void {
    try w.print("{d}", .{v / 10});
    if (v % 10 != 0) try w.print("{c}{d}", .{ decimal, v % 10 });
}

/// "1/800 s" under a second (the nearest whole fraction), "2 s" or "1.3 s" from a second up.
pub fn seconds(w: *Writer, s: f32, decimal: u8) Writer.Error!void {
    if (s < 1) {
        const d: u32 = @intFromFloat(@min(@round(1 / s), 1e9));
        if (d > 1) return w.print("1/{d} s", .{d});
        return w.writeAll("1 s");
    }
    const t: u32 = @intFromFloat(@min(@round(s * 10), 1e9));
    try tenths(w, t, decimal);
    try w.writeAll(" s");
}

test {
    _ = @import("tests/shot_test.zig");
}
