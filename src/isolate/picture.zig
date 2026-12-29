//! The helper's reading of a picture that is not a RAW (a JPEG), whole or made small: its
//! pixels turned into sRGB, whatever space the file's are in. A colour profile is as untrusted
//! as the rest, so it is read here too, and only colours leave.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const icc = @import("bz_codec").icc;
const profile = core.profile;
const jpeg = raw.jpeg;

pub const Error = jpeg.Error;

pub const Picture = struct {
    /// As the file holds them, not yet upright.
    width: u32,
    height: u32,
    /// The size of the whole picture.
    full_width: u32,
    full_height: u32,
    orientation: core.Orientation,
    /// sRGB, three bytes a pixel, row after row.
    pixels: []u8,

    pub fn deinit(p: *Picture, gpa: Allocator) void {
        gpa.free(p.pixels);
        p.* = undefined;
    }
};

/// Whether `head`, a file's first bytes, are those of a kind read here.
pub fn known(head: []const u8) bool {
    return std.mem.startsWith(u8, head, "\xff\xd8\xff");
}

/// The picture in `bytes`, its longer side at least `box` when the file's is (0: whole).
pub fn read(gpa: Allocator, bytes: []const u8, box: u32) Error!Picture {
    const info = try jpeg.info(bytes);
    const scale: jpeg.Scale = if (box == 0) .full else .covering(info.width, info.height, box);
    var p = try jpeg.decode(gpa, bytes, scale);
    errdefer p.deinit(gpa);

    var orientation: core.Orientation = .normal;
    var space: profile.Rgb = profile.Builtin.srgb.rgb();
    if (info.exif) |block| if (exifOf(block)) |e| {
        orientation = core.Orientation.fromTag(e.orientation orelse 1) orelse .normal;
        // Cameras write no profile for Adobe RGB, only that the space is not sRGB.
        if (e.color_space == 0xFFFF) space = profile.Builtin.adobe_rgb.rgb();
    };
    var own: ?icc.Read = null;
    defer if (own) |*o| o.deinit(gpa);
    if (try jpeg.profile(gpa, bytes)) |b| {
        defer gpa.free(b);
        // One that is only tables, or damaged: shown as sRGB.
        own = icc.read(gpa, b) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => null,
        };
        space = if (own) |o| o.rgb else profile.Builtin.srgb.rgb();
    }
    toSrgb(p.pixels, space);
    return .{ .width = p.width, .height = p.height, .full_width = info.width, .full_height = info.height, .orientation = orientation, .pixels = p.pixels };
}

/// A JPEG's EXIF block, a TIFF of its own; null when damaged.
fn exifOf(block: []const u8) ?raw.Exif {
    const t = raw.Tiff.open(.init(block), .{}, null) catch return null;
    return .read(t, t.ifd(t.first_ifd, null) catch return null);
}

/// Steps of the table from light to an sRGB byte.
const steps = 1 << 14;

/// `pixels`, in `space`, turned into sRGB in place; those outside it cut to its edge. A space
/// as good as sRGB leaves them alone.
pub fn toSrgb(pixels: []u8, space: profile.Rgb) void {
    const srgb = profile.Builtin.srgb.rgb();
    const m = (srgb.colorants.inverse() orelse return).mul(space.colorants);
    if (!m.isFinite()) return;
    var light: [3][256]f32 = undefined;
    for (&light, space.curves) |*l, c| for (l, 0..) |*v, i| {
        const x: f32 = @floatCast(c.decode(@as(f64, @floatFromInt(i)) / 255));
        // Bounded, so that no colour below can be other than a number.
        v.* = if (std.math.isFinite(x)) std.math.clamp(x, -4, 4) else 0;
    };
    var byte: [steps + 1]u8 = undefined;
    for (&byte, 0..) |*b, i| b.* = encode(@as(f64, @floatFromInt(i)) / steps);

    var k: [3][3]f32 = undefined;
    for (&k, m.rows) |*row, from| for (row, from) |*o, v| {
        o.* = @floatCast(std.math.clamp(v, -1e6, 1e6));
    };
    // What each byte of each channel adds to the three, already in the byte table's steps.
    var parts: Parts = undefined;
    for (&parts, 0..) |*part, c| for (part, light[c]) |*v, l| {
        v.* = @as(V, .{ k[0][c], k[1][c], k[2][c], 0 }) * @as(V, @splat(l * steps));
    };
    if (same(&parts, &byte)) return;
    var i: usize = 0;
    while (i + 3 <= pixels.len) : (i += 3) pixels[i..][0..3].* = turned(pixels[i..][0..3].*, &parts, &byte);
}

const V = @Vector(4, f32);
const Parts = [3][256]V;

fn turned(p: [3]u8, parts: *const Parts, byte: *const [steps + 1]u8) [3]u8 {
    const sum = parts[0][p[0]] + parts[1][p[1]] + parts[2][p[2]];
    const at: @Vector(4, u32) = @intFromFloat(@min(@max(sum, @as(V, @splat(0))), @as(V, @splat(steps))) + @as(V, @splat(0.5)));
    return .{ byte[at[0]], byte[at[1]], byte[at[2]] };
}

/// Whether no colour of a coarse grid moves by more than a step.
fn same(parts: *const Parts, byte: *const [steps + 1]u8) bool {
    for (0..6) |r| for (0..6) |g| for (0..6) |b| {
        const p = [3]u8{ @intCast(r * 51), @intCast(g * 51), @intCast(b * 51) };
        for (turned(p, parts, byte), p) |x, y| if (@max(x, y) - @min(x, y) > 1) return false;
    };
    return true;
}

/// Light in 0 to 1 as an sRGB byte.
fn encode(y: f64) u8 {
    const v = if (y <= 0.0031308) 12.92 * y else 1.055 * std.math.pow(f64, y, 1.0 / 2.4) - 0.055;
    return @intFromFloat(@round(std.math.clamp(v, 0, 1) * 255));
}

test {
    _ = @import("tests/picture_test.zig");
}
