//! How a photo is exported: its size, its file (format, quality or bits, colour space,
//! sharpening for its medium, metadata), its name and its folder. The darkroom's export window
//! and `bayerz render --export-preset` use the same recipes.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const Format = @import("write.zig").Format;
const Space = @import("space.zig").Space;
const metadata = @import("metadata.zig");

const Recipe = @This();

pub const Size = enum {
    /// The longest side.
    long_edge,
    /// Within a width and a height; linked, one side typed and the other following the photo.
    box,
    /// The picture as developed.
    full,
    /// A share of the picture's sides.
    percent,
};

pub const Side = enum { width, height };

pub const Sharpen = enum {
    off,
    /// The finest detail, for a screen.
    screen,
    /// A wider radius, for about 300 pixels per inch.
    print,
};

/// A short text kept in the recipe itself (printable UTF-8 but `"` and `\`, `core.text`).
pub const Text = struct {
    buf: [max]u8 = undefined,
    len: u8 = 0,

    pub const max = 160;

    pub fn of(s: []const u8) Text {
        var t: Text = .{};
        t.set(s);
        return t;
    }

    /// `s` without what `valid` refuses (a byte that is not UTF-8, a character left out), cut
    /// between characters at `max` bytes.
    pub fn set(t: *Text, s: []const u8) void {
        // The built-in presets' texts are made at compile time.
        @setEvalBranchQuota(20_000);
        var n: usize = 0;
        var i: usize = 0;
        while (i < s.len) {
            const len = std.unicode.utf8ByteSequenceLength(s[i]) catch {
                i += 1;
                continue;
            };
            if (i + len > s.len or !std.unicode.utf8ValidateSlice(s[i..][0..len])) {
                // Not a character: one byte left out, the next read afresh.
                i += 1;
                continue;
            }
            const seq = s[i..][0..len];
            i += len;
            if (!core.text.printableText(seq, "\"\\")) continue;
            if (n + len > max) break;
            @memcpy(t.buf[n..][0..len], seq);
            n += len;
        }
        t.len = @intCast(n);
    }

    pub fn slice(t: *const Text) []const u8 {
        return t.buf[0..t.len];
    }

    pub fn eql(a: Text, b: Text) bool {
        return std.mem.eql(u8, a.slice(), b.slice());
    }

    /// Whether `s` can be kept whole.
    pub fn valid(s: []const u8) bool {
        return s.len <= max and core.text.printableText(s, "\"\\");
    }
};

size: Size = .long_edge,
/// Pixels, 1 to `core.limits.max_dimension`.
long_edge: u32 = 2048,
width: u32 = 2048,
height: u32 = 2048,
/// The box's sides linked: the side `typed` sets the size, the other follows the photo.
linked: bool = true,
typed: Side = .width,
/// 1 to 100.
percent: u8 = 50,
format: Format = .jpeg,
/// JPEG's, 1 to 100.
quality: u8 = 90,
/// TIFF's and PNG's; null: the format's own (`bits`).
depth: ?codec.Raster.Depth = null,
/// Null: the one Settings names.
space: ?Space = .srgb,
sharpen: Sharpen = .screen,
shooting: bool = true,
gps: bool = false,
software: bool = true,
/// The file's name without its extension: `{name}` (the RAW's), `{variant}`, `{date}`.
name: Text = .of("{name}"),
/// Empty: beside the RAW; a relative path: from the RAW's folder; else that folder.
folder: Text = .{},

pub fn eql(a: Recipe, b: Recipe) bool {
    inline for (comptime std.meta.fieldNames(Recipe)) |f| {
        const x = @field(a, f);
        const y = @field(b, f);
        if (@TypeOf(x) == Text) {
            if (!x.eql(y)) return false;
        } else if (!std.meta.eql(x, y)) return false;
    }
    return true;
}

/// The size written for a picture of `full` pixels (upright, cropped): never larger, never 0.
pub fn pixels(r: *const Recipe, full: [2]u32) [2]u32 {
    const w: f64 = @floatFromInt(@max(full[0], 1));
    const h: f64 = @floatFromInt(@max(full[1], 1));
    const f: f64 = switch (r.size) {
        .full => 1,
        .long_edge => @as(f64, @floatFromInt(r.long_edge)) / @max(w, h),
        .percent => @as(f64, @floatFromInt(r.percent)) / 100,
        .box => if (r.linked) switch (r.typed) {
            .width => @as(f64, @floatFromInt(r.width)) / w,
            .height => @as(f64, @floatFromInt(r.height)) / h,
        } else @min(@as(f64, @floatFromInt(r.width)) / w, @as(f64, @floatFromInt(r.height)) / h),
    };
    if (f >= 1) return .{ @max(full[0], 1), @max(full[1], 1) };
    return .{ @max(1, @as(u32, @intFromFloat(@round(w * f)))), @max(1, @as(u32, @intFromFloat(@round(h * f)))) };
}

/// The other side of the linked box for a photo of `full` pixels, from the side typed.
pub fn follow(r: *Recipe, full: [2]u32) void {
    if (!r.linked) return;
    const w: f64 = @floatFromInt(@max(full[0], 1));
    const h: f64 = @floatFromInt(@max(full[1], 1));
    switch (r.typed) {
        .width => r.height = @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(r.width)) * h / w)))),
        .height => r.width = @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(r.height)) * w / h)))),
    }
}

/// The longest side `pixels` gives, for `render --size`: 0 for the full picture.
pub fn longSide(r: *const Recipe, full: [2]u32) u32 {
    if (r.size == .full) return 0;
    const p = r.pixels(full);
    return @max(p[0], p[1]);
}

/// The bits a sample is written with in `space`: JPEG 8; TIFF 16; PNG 16 in a wide space,
/// else 8; unless the recipe says.
pub fn bits(r: *const Recipe, space: Space) codec.Raster.Depth {
    if (r.format == .jpeg) return .@"8";
    if (r.depth) |d| return d;
    return switch (r.format) {
        .tiff => .@"16",
        .png => if (space.wide()) .@"16" else .@"8",
        .jpeg => unreachable,
    };
}

/// The sharpening after the resize, standard strength.
pub fn sharpening(r: *const Recipe) ?kernels.unsharp.Settings {
    return switch (r.sharpen) {
        .off => null,
        .screen => kernels.unsharp.output(.screen, .standard),
        .print => kernels.unsharp.output(.print, .standard),
    };
}

pub fn metadataChoice(r: *const Recipe) metadata.Choice {
    return .{ .shooting = r.shooting, .gps = r.gps, .software = r.software };
}

/// What a name's fields are filled with.
pub const Fields = struct {
    /// The RAW's name without its extension.
    name: []const u8,
    variant: []const u8 = "",
    /// "YYYY:MM:DD HH:MM:SS", as EXIF writes it; empty when not known.
    taken: []const u8 = "",
};

pub const NameError = Allocator.Error || error{
    /// A `{` without its `}`, or a field not known: `at` its offset.
    UnknownField,
};

/// The file's name, extension included, in `a`: the fields filled, then any `/` or `:` made
/// `_` (a name, not a path); never empty, never a hidden file.
pub fn fileName(r: *const Recipe, a: Allocator, f: Fields, at: ?*usize) NameError![]u8 {
    var out: std.ArrayList(u8) = .empty;
    const t = r.name.slice();
    var i: usize = 0;
    while (i < t.len) {
        if (t[i] != '{') {
            try out.append(a, t[i]);
            i += 1;
            continue;
        }
        const close = std.mem.indexOfScalarPos(u8, t, i, '}') orelse {
            if (at) |p| p.* = i;
            return error.UnknownField;
        };
        const field = t[i + 1 .. close];
        if (std.mem.eql(u8, field, "name")) {
            try out.appendSlice(a, f.name);
        } else if (std.mem.eql(u8, field, "variant")) {
            try out.appendSlice(a, f.variant);
        } else if (std.mem.eql(u8, field, "date")) {
            // "YYYY:MM:DD …" → "YYYY-MM-DD".
            if (f.taken.len >= 10) for (f.taken[0..10]) |c| try out.append(a, if (c == ':') '-' else c);
        } else {
            if (at) |p| p.* = i;
            return error.UnknownField;
        }
        i = close + 1;
    }
    for (out.items) |*c| if (c.* == '/' or c.* == '\\' or c.* == ':' or c.* < 0x20 or c.* == 0x7f) {
        c.* = '_';
    };
    var name = std.mem.trim(u8, out.items, " ");
    while (name.len > 0 and name[0] == '.') name = name[1..];
    if (name.len == 0) name = f.name;
    if (name.len == 0) name = "photo";
    // A file system's name holds 255 bytes.
    const ext = r.format.extension();
    return std.mem.concat(a, u8, &.{ core.text.cut(name, 255 - ext.len - 4), ext });
}

/// The folder written in, in `a`: the RAW's (`raw_dir`, absolute), a folder under it, or the
/// one the recipe names (`~/` is `home`'s).
pub fn folderFor(r: *const Recipe, a: Allocator, raw_dir: []const u8, home: ?[]const u8) Allocator.Error![]u8 {
    const f = std.mem.trim(u8, r.folder.slice(), " ");
    if (f.len == 0) return a.dupe(u8, raw_dir);
    if (f[0] == '/') return a.dupe(u8, f);
    if (home) |h| if (std.mem.eql(u8, f, "~") or std.mem.startsWith(u8, f, "~/")) return std.fs.path.join(a, &.{ h, f[1..] });
    return std.fs.path.join(a, &.{ raw_dir, f });
}

/// `name` in `folder`, or, when a file has it, the first of `stem_2.ext`, `stem_3.ext`, …
/// that is free (in `a`): an export never writes over a file.
pub fn freeName(a: Allocator, io: std.Io, folder: []const u8, name: []const u8) Allocator.Error![]u8 {
    const ext = std.fs.path.extension(name);
    const stem = name[0 .. name.len - ext.len];
    var n: u32 = 1;
    while (true) : (n += 1) {
        const candidate = if (n == 1) try a.dupe(u8, name) else try std.fmt.allocPrint(a, "{s}_{d}{s}", .{ stem, n, ext });
        const path = try std.fs.path.join(a, &.{ folder, candidate });
        defer a.free(path);
        std.Io.Dir.cwd().access(io, path, .{}) catch return candidate;
        a.free(candidate);
        if (n == 9999) return std.fmt.allocPrint(a, "{s}_{d}{s}", .{ stem, n + 1, ext });
    }
}

/// A recipe with a name, built in or the user's.
pub const Preset = struct {
    title: Text,
    recipe: Recipe,
};

/// The presets every Bayerz has. Full size and Print take the space Settings names.
pub const builtins = [_]Preset{
    .{ .title = .of("Web 2048"), .recipe = .{ .size = .long_edge, .long_edge = 2048, .format = .jpeg, .quality = 90, .space = .srgb, .sharpen = .screen, .name = .of("{name}_web") } },
    .{ .title = .of("Instagram 4:5"), .recipe = .{ .size = .box, .width = 1080, .height = 1350, .linked = false, .format = .jpeg, .quality = 90, .space = .srgb, .sharpen = .screen, .name = .of("{name}_ig") } },
    .{ .title = .of("Full size"), .recipe = .{ .size = .full, .format = .jpeg, .quality = 95, .space = null, .sharpen = .off, .name = .of("{name}") } },
    .{ .title = .of("Print TIFF"), .recipe = .{ .size = .full, .format = .tiff, .space = null, .sharpen = .print, .name = .of("{name}_print") } },
};

/// The preset titled `title` (case ignored), built in or in `saved`.
pub fn find(saved: []const Preset, title: []const u8) ?Preset {
    for (saved) |p| if (std.ascii.eqlIgnoreCase(p.title.slice(), title)) return p;
    for (builtins) |p| if (std.ascii.eqlIgnoreCase(p.title.slice(), title)) return p;
    // A built-in by its first word, as the command line names it ("web", "print").
    for (builtins) |p| {
        const first = std.mem.sliceTo(p.title.slice(), ' ');
        if (std.ascii.eqlIgnoreCase(first, title)) return p;
    }
    return null;
}

test {
    _ = @import("presets.zig");
    _ = @import("tests/recipe_test.zig");
}
