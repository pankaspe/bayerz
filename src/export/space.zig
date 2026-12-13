//! The colour space a picture is written in: a built-in space (its profile is Bayerz's own,
//! made here: the RGB spaces, and a generic coated press), or an ICC profile file, embedded as
//! it is (read by the command line).

const std = @import("std");
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");

const Builtin = core.profile.Builtin;

/// The words `--profile` takes, for messages and help.
pub const words = "srgb, display-p3, adobe-rgb, prophoto, rec2020, cmyk or an ICC file";

/// The generic press's word, and its profile's name.
pub const press_word = "cmyk";
pub const press_title = "Bayerz Generic Coated (CMYK)";

/// The space chosen, ready for the develop and the encoders.
pub const Output = struct {
    /// The space's table for AgX; null for sRGB (AgX's own encoding). Rec. 2020's when a cube
    /// follows.
    table: ?*kernels.output.Table = null,
    /// The cube to a device of lookup tables, last of all; null for spaces of matrix and curves.
    cube: ?*kernels.cube.Table = null,
    /// RGB, or CMYK.
    channels: codec.Raster.Channels = .rgb,
    /// The profile embedded (owned).
    icc: []u8,
    /// The profile's name (owned).
    description: []u8,
    /// Built in, or read from a file.
    builtin: ?Builtin,
    /// The generic press (`cmyk`).
    press: bool = false,

    /// sRGB, the default.
    pub fn srgb(gpa: std.mem.Allocator) std.mem.Allocator.Error!Output {
        return (ofBuiltin(gpa, .srgb) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidProfile => unreachable,
        });
    }

    pub fn ofBuiltin(gpa: std.mem.Allocator, b: Builtin) (std.mem.Allocator.Error || kernels.output.Error)!Output {
        const bytes = try codec.icc.write(gpa, .ofBuiltin(b));
        errdefer gpa.free(bytes);
        const description = try gpa.dupe(u8, b.title());
        errdefer gpa.free(description);
        var out: Output = .{ .icc = bytes, .description = description, .builtin = b };
        if (b != .srgb) out.table = try tableOf(gpa, b.rgb());
        return out;
    }

    /// The generic press: its profile made, then read back as any file is.
    pub fn ofPress(gpa: std.mem.Allocator, io: std.Io) (std.mem.Allocator.Error || std.Io.Cancelable)!Output {
        const p = try core.press.Press.init(io);
        var t = try core.press.tables(gpa, io, &p);
        defer t.deinit(gpa);
        const bytes = try codec.icc.writePrinter(gpa, .{ .description = press_title, .media_white = core.press.paperWhite(), .tables = &t });
        var kept = false;
        defer if (!kept) gpa.free(bytes);
        var d = codec.icc.readDevice(gpa, bytes) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => unreachable,
        };
        defer d.deinit();
        var out = try ofDevice(gpa, io, &d, bytes);
        out.press = true;
        kept = true;
        return out;
    }

    /// The space of `d` (the profile `bytes`, which the result keeps).
    pub fn ofDevice(gpa: std.mem.Allocator, io: std.Io, d: *const codec.icc.Device, bytes: []u8) (std.mem.Allocator.Error || std.Io.Cancelable)!Output {
        const description = try gpa.dupe(u8, d.description);
        errdefer gpa.free(description);
        const table = tableOf(gpa, Builtin.rec2020.rgb()) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidProfile => unreachable,
        };
        errdefer gpa.destroy(table);
        const cube = try gpa.create(kernels.cube.Table);
        errdefer gpa.destroy(cube);
        try kernels.cube.build(io, &d.output, cube);
        return .{
            .table = table,
            .cube = cube,
            .channels = if (d.output.channels == 4) .cmyk else .rgb,
            .icc = bytes,
            .description = description,
            .builtin = null,
        };
    }

    /// How the encoders tag the picture: PNG's own sRGB mark for sRGB, else the profile.
    pub fn color(o: Output, png: bool) codec.Color {
        if (png and o.builtin == .srgb) return .srgb;
        return .{ .icc = .{ .data = o.icc, .description = o.description } };
    }

    /// So wide that 8 bits may band smooth skies: ProPhoto and Rec. 2020.
    pub fn wide(o: Output) bool {
        const b = o.builtin orelse return false;
        return b == .prophoto or b == .rec2020;
    }

    /// The name printed: the built-in word, or the profile's description.
    pub fn name(o: Output) []const u8 {
        if (o.press) return press_word;
        return if (o.builtin) |b| b.word() else o.description;
    }

    pub fn deinit(o: *Output, gpa: std.mem.Allocator) void {
        if (o.table) |t| gpa.destroy(t);
        if (o.cube) |c| gpa.destroy(c);
        gpa.free(o.icc);
        gpa.free(o.description);
        o.* = undefined;
    }
};

pub fn tableOf(gpa: std.mem.Allocator, rgb: core.profile.Rgb) (std.mem.Allocator.Error || kernels.output.Error)!*kernels.output.Table {
    const t = try gpa.create(kernels.output.Table);
    errdefer gpa.destroy(t);
    try kernels.output.build(rgb, t);
    return t;
}

/// The spaces chosen by name: the built-in RGB ones and the generic press.
pub const Space = enum {
    srgb,
    display_p3,
    adobe_rgb,
    prophoto,
    rec2020,
    cmyk,

    /// The word `--profile` takes.
    pub fn word(s: Space) []const u8 {
        return if (s == .cmyk) press_word else (builtinOf(s) orelse unreachable).word();
    }

    pub fn ofWord(w: []const u8) ?Space {
        if (std.ascii.eqlIgnoreCase(w, press_word)) return .cmyk;
        const b = Builtin.ofWord(w) orelse return null;
        for (std.enums.values(Space)) |s| if (builtinOf(s)) |sb| if (sb == b) return s;
        return null;
    }

    fn builtinOf(s: Space) ?Builtin {
        return switch (s) {
            .srgb => .srgb,
            .display_p3 => .display_p3,
            .adobe_rgb => .adobe_rgb,
            .prophoto => .prophoto,
            .rec2020 => .rec2020,
            .cmyk => null,
        };
    }

    /// Only 8 bits in so wide a space may band smooth skies.
    pub fn wide(s: Space) bool {
        return s == .prophoto or s == .rec2020;
    }

    /// The space made ready (the generic press takes about a tenth of a second).
    pub fn output(s: Space, gpa: std.mem.Allocator, io: std.Io) (std.mem.Allocator.Error || std.Io.Cancelable)!Output {
        if (builtinOf(s)) |b| return Output.ofBuiltin(gpa, b) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidProfile => unreachable,
        };
        return Output.ofPress(gpa, io);
    }
};

test Space {
    for (std.enums.values(Space)) |s| try std.testing.expectEqual(s, Space.ofWord(s.word()).?);
    try std.testing.expectEqual(null, Space.ofWord("lab"));
    var o = try Space.adobe_rgb.output(std.testing.allocator, std.testing.io);
    defer o.deinit(std.testing.allocator);
    try std.testing.expectEqualStrings("adobe-rgb", o.name());
}
