//! The light a picture is balanced for: what a white balance choice means for one file. A
//! preset is the camera's own when the file records it, a standard light otherwise; auto finds
//! the neutral parts of the picture; a picked area is taken as neutral.
//!
//! Auto and the picker read the raw samples directly (cells of the pattern, black and white levels
//! applied), never a developed view: the same answer for any part or size developed.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const input_color = @import("input_color.zig");
const lens = @import("lens.zig");
const color = core.color;
const SensorImage = raw.SensorImage;

pub const Preset = SensorImage.WhitePreset;

/// A white balance choice.
pub const White = union(enum) {
    as_shot,
    auto,
    preset: Preset,
    custom: struct { kelvin: f32, tint: f32 },
};

/// The light of a preset when the file has none of its own: daylight on the CIE daylight
/// locus, incandescent as illuminant A, fluorescent as cool white F2.
pub fn standard(p: Preset) color.Xy {
    return switch (p) {
        .daylight => color.daylight(5500),
        .cloudy => color.daylight(6500),
        .shade => color.daylight(7500),
        .flash => color.daylight(6000),
        .tungsten => color.illuminant.a,
        .fluorescent => color.illuminant.f2,
    };
}

/// The light `w` stands for in `image`; null: the shot's own.
pub fn light(gpa: std.mem.Allocator, image: SensorImage, w: White) std.mem.Allocator.Error!?input_color.Light {
    return switch (w) {
        .as_shot => null,
        .auto => if (try auto(gpa, image)) |n| .{ .neutral = n } else null,
        .preset => |p| if (usable(image, image.color.whitePreset(p))) |n| .{ .neutral = n } else .{ .white = standard(p) },
        .custom => |c| .{ .white = color.whiteOf(c.kelvin, c.tint) },
    };
}

/// The temperature and tint of the light `w` stands for in `image`, as the sliders show them;
/// null when the file cannot say (no colour matrix, no light of the shot).
pub fn temperatureTintOf(gpa: std.mem.Allocator, image: SensorImage, w: White) std.mem.Allocator.Error!?color.TemperatureTint {
    const l: input_color.Light = try light(gpa, image, w) orelse
        if (image.color.as_shot_neutral) |n| .{ .neutral = n } else if (image.color.as_shot_white_xy) |xy| .{ .white = .{ .x = xy[0], .y = xy[1] } } else return null;
    const white = switch (l) {
        .white => |xy| xy,
        .neutral => input_color.whiteOf(image.color, l) catch return null,
    };
    return color.temperatureTint(white);
}

/// The file's preset `n` when a picture can be balanced for it: a hostile or broken maker note
/// gives the standard light instead of a picture that cannot be developed.
fn usable(image: SensorImage, n: ?[3]f64) ?[3]f64 {
    const neutral = n orelse return null;
    _ = input_color.deriveFor(image.color, .rec2020, .cat16, .{ .light = .{ .neutral = neutral } }) catch return null;
    return neutral;
}

/// A site at or above this share of the range is taken as clipped: it says nothing of the
/// light's colour.
const clipped: f32 = 0.98;
/// Darker cells are mostly noise.
const dark: f32 = 0.01;
/// Most cells read: the rest are skipped evenly.
const max_cells = 1 << 16;

/// The raw samples read as cells: camera RGB, 0 black, 1 white.
const Cells = struct {
    image: *const SensorImage,
    /// Null: linear raw, a cell is a pixel.
    cfa: ?SensorImage.Cfa,
    /// In sensor coordinates.
    area: core.Rect,
    step: u32,
    /// The side of a cell, in sites.
    side: u32,

    fn init(image: *const SensorImage, area: core.Rect) ?Cells {
        const side = if (image.cfa) |cfa| cfa.cell() orelse return null else 1;
        if (image.channels != if (image.cfa == null) @as(u8, 3) else 1) return null;
        if (area.width < side or area.height < side or !image.active_area.contains(area)) return null;
        const n = @as(u64, area.width / side) * (area.height / side);
        const step: u32 = @intCast(std.math.sqrt(n / max_cells) + 1);
        return .{ .image = image, .cfa = image.cfa, .area = area, .step = step, .side = side };
    }

    fn columns(c: Cells) u32 {
        return (c.area.width / c.side + c.step - 1) / c.step;
    }

    fn rows(c: Cells) u32 {
        return (c.area.height / c.side + c.step - 1) / c.step;
    }

    /// The usable cells (not clipped, not dark), read once: what auto's passes go over.
    fn collect(c: Cells, gpa: std.mem.Allocator) std.mem.Allocator.Error![]Reading {
        var out: std.ArrayList(Reading) = try .initCapacity(gpa, @as(usize, c.rows()) * c.columns());
        errdefer out.deinit(gpa);
        switch (c.side) {
            1 => c.collectSide(1, &out),
            2 => c.collectSide(2, &out),
            else => c.collectSide(3, &out),
        }
        return out.toOwnedSlice(gpa);
    }

    fn collectSide(c: Cells, comptime side: u32, out: *std.ArrayList(Reading)) void {
        for (0..c.rows()) |j| for (0..c.columns()) |i| {
            const rgb = c.at(side, @intCast(i), @intCast(j)) orelse continue;
            if (!(rgb[1] > dark and rgb[0] > 0 and rgb[2] > 0)) continue;
            out.appendAssumeCapacity(.{ .lr = @log(rgb[0] / rgb[1]), .lb = @log(rgb[2] / rgb[1]), .rgb = rgb });
        };
    }

    /// Cell (i, j) of the grid read; null when a site clipped. `side` is `c.side`, known when
    /// compiling: the loops over a cell unroll.
    fn at(c: Cells, comptime side: u32, i: u32, j: u32) ?[3]f32 {
        // How often the pattern repeats, known when compiling: no divisions (`Cfa.at` makes two).
        const period = if (side == 2) 2 else 6;
        const img = c.image;
        if (side == 1) return pixel(img, c.area.x + i * c.step, c.area.y + j * c.step);
        const cfa = &c.cfa.?;
        const x0 = c.area.x + side * i * c.step;
        const y0 = c.area.y + side * j * c.step;
        var sum: [3]f32 = @splat(0);
        var count: [3]f32 = @splat(0);
        for (0..side) |dy| for (0..side) |dx| {
            const x: u32 = x0 + @as(u32, @intCast(dx));
            const y: u32 = y0 + @as(u32, @intCast(dy));
            const black = img.black.at(x - img.active_area.x, y - img.active_area.y, 0, 1);
            // One white level for every colour, as `prepare` normalises.
            const v = (@as(f32, @floatFromInt(img.pixels[@as(usize, y) * img.width + x])) - black) / (img.white[0] - black);
            if (!(v < clipped)) return null;
            const k = cfa.colors[(y % period) * period + x % period];
            sum[k] += v;
            count[k] += 1;
        };
        return .{ sum[0] / count[0], sum[1] / count[1], sum[2] / count[2] };
    }

    /// Pixel (x, y) of linear raw; null when a colour of it clipped.
    fn pixel(img: *const SensorImage, x: u32, y: u32) ?[3]f32 {
        var rgb: [3]f32 = undefined;
        for (&rgb, 0..) |*o, k| {
            const black = img.black.at(x - img.active_area.x, y - img.active_area.y, @intCast(k), 3);
            o.* = (@as(f32, @floatFromInt(img.pixels[(@as(usize, y) * img.width + x) * 3 + k])) - black) / (img.white[k] - black);
            if (!(o.* < clipped)) return null;
        }
        return rgb;
    }
};

/// The camera values of a neutral grey that the cells of `area` (sensor coordinates) average
/// to, clipped and dark cells left out; null when none is left, or the image has no colours
/// known.
pub fn picked(image: SensorImage, area: core.Rect) ?[3]f64 {
    const cells = Cells.init(&image, area) orelse return null;
    var sum: [3]f64 = @splat(0);
    for (0..cells.rows()) |j| for (0..cells.columns()) |i| {
        const rgb = (switch (cells.side) {
            1 => cells.at(1, @intCast(i), @intCast(j)),
            2 => cells.at(2, @intCast(i), @intCast(j)),
            else => cells.at(3, @intCast(i), @intCast(j)),
        }) orelse continue;
        if (!(rgb[1] > dark and rgb[0] > 0 and rgb[2] > 0)) continue;
        for (&sum, rgb) |*s, v| s.* += v;
    };
    if (!(sum[1] > 0 and sum[0] > 0 and sum[2] > 0)) return null;
    return .{ sum[0] / sum[1], 1, sum[2] / sum[1] };
}

/// A usable cell: its camera RGB, and the natural log of red/green and blue/green.
const Reading = struct { lr: f32, lb: f32, rgb: [3]f32 };

const Near = struct { count: u64 = 0, sum: [3]f64 = @splat(0) };

/// The cells within `radius` (natural log of red/green and blue/green) of grey `n`'s: how
/// many, and their sums.
fn near(readings: []const Reading, n: [3]f64, radius: f32) Near {
    const lr: f32 = @floatCast(@log(n[0] / n[1]));
    const lb: f32 = @floatCast(@log(n[2] / n[1]));
    var out: Near = .{};
    for (readings) |r| {
        if (!(@abs(r.lr - lr) <= radius and @abs(r.lb - lb) <= radius)) continue;
        for (&out.sum, r.rgb) |*s, v| s.* += v;
        out.count += 1;
    }
    return out;
}

/// Lights lie near the black body: an estimate is kept within this tint of it, so a picture
/// full of grass does not turn magenta.
const max_auto_tint = 10;
/// The search for the light: black bodies from 10000 K to 2222 K, in steps of 10 mired.
const search_mired = [2]f64{ 100, 450 };
/// Cells within this (natural log of red/green and blue/green) of a light's grey count for it.
const search_radius: f32 = 0.12;
/// Lights are taken as likelier near daylight: a weight falling off as a Gaussian in mired,
/// centred on 5500 K, this wide. A room lit by bulbs still wins on the number of its greys.
const prior_mired = 182;
const prior_width = 60;
/// Then narrowing windows around the estimate: the cells within one are taken as neutral and
/// averaged, and the estimate moves to their mean.
const windows = [_]f32{ 0.3, 0.2, 0.12, 0.08 };

/// The camera values of a neutral grey as the picture's near-neutral parts show it: the black
/// body whose grey the most cells are near (likelier near daylight), then refined on the cells
/// near the estimate, in narrowing windows. Null when the picture has too few usable cells, or
/// no colour matrix. Against the OM-1's own auto white balance on 148 files: 2.7° mean, 1.7°
/// median (angle between the multipliers).
pub fn auto(gpa: std.mem.Allocator, image: SensorImage) std.mem.Allocator.Error!?[3]f64 {
    const cells = Cells.init(&image, image.crop) orelse return null;
    const total = @as(u64, cells.rows()) * cells.columns();
    const readings = try cells.collect(gpa);
    defer gpa.free(readings);
    const least = @max(32, total / 500);

    var n: [3]f64 = undefined;
    var best: f64 = 0;
    var mired = search_mired[0];
    while (mired <= search_mired[1]) : (mired += 10) {
        const grey = input_color.neutralOf(image.color, .{ .white = color.whiteOf(1e6 / mired, 0) }) catch continue;
        const found_near = near(readings, grey, search_radius);
        const z = (mired - prior_mired) / prior_width;
        const score = @as(f64, @floatFromInt(found_near.count)) * @exp(-0.5 * z * z);
        if (score > best) {
            best = score;
            n = grey;
        }
    }
    if (best == 0) return null;

    var found = false;
    for (windows) |radius| {
        const within = near(readings, n, radius);
        if (within.count < least) break;
        const mean: [3]f64 = .{ within.sum[0] / within.sum[1], 1, within.sum[2] / within.sum[1] };
        n = nearBlackBody(image.color, mean) orelse break;
        found = true;
    }
    return if (found) n else null;
}

/// `neutral` moved, if need be, within `max_auto_tint` of the black body.
fn nearBlackBody(c: SensorImage.Color, neutral: [3]f64) ?[3]f64 {
    const white = input_color.whiteOf(c, .{ .neutral = neutral }) catch return null;
    const tt = color.temperatureTint(white);
    if (@abs(tt.tint) <= max_auto_tint) return input_color.neutralOf(c, .{ .neutral = neutral }) catch null;
    const tint = std.math.clamp(tt.tint, -max_auto_tint, max_auto_tint);
    return input_color.neutralOf(c, .{ .white = color.whiteOf(tt.kelvin, tint) }) catch null;
}

/// The part of the camera's picture (`crop`, sensor coordinates) that a rectangle of the
/// upright picture covers, given as fractions of its width and height: x, y, width, height.
/// Null when it is outside or empty.
pub fn uprightArea(image: SensorImage, area: [4]f64) ?core.Rect {
    const crop = image.crop;
    const size = image.orientation.size(crop.width, crop.height);
    for (area) |v| if (!std.math.isFinite(v)) return null;
    const w: f64 = @floatFromInt(size[0]);
    const h: f64 = @floatFromInt(size[1]);
    const x0 = std.math.clamp(@floor(area[0] * w), 0, w);
    const y0 = std.math.clamp(@floor(area[1] * h), 0, h);
    const x1 = std.math.clamp(@ceil((area[0] + area[2]) * w), 0, w);
    const y1 = std.math.clamp(@ceil((area[1] + area[3]) * h), 0, h);
    if (!(x1 > x0 and y1 > y0)) return null;
    // Two opposite corners back in the sensor's orientation.
    const a = image.orientation.unmap(@intFromFloat(x0), @intFromFloat(y0), crop.width, crop.height);
    const b = image.orientation.unmap(@as(u32, @intFromFloat(x1)) - 1, @as(u32, @intFromFloat(y1)) - 1, crop.width, crop.height);
    const left = @min(a[0], b[0]);
    const top = @min(a[1], b[1]);
    return .{ .x = crop.x + left, .y = crop.y + top, .width = @max(a[0], b[0]) - left + 1, .height = @max(a[1], b[1]) - top + 1 };
}

/// The side of the area a picked point stands for, as a fraction of the picture's.
pub const point_size: f64 = 0.01;

/// The area a point at (`x`, `y`) of the upright picture stands for, in fractions.
pub fn pointArea(x: f64, y: f64) [4]f64 {
    return .{ x - point_size / 2, y - point_size / 2, point_size, point_size };
}

pub const PickError = error{
    /// The area is not within the picture (fractions 0 to 1).
    Outside,
    /// Nothing to read there: clipped, or too dark.
    Unreadable,
    /// No colour matrix for this camera.
    NoCalibration,
    /// That colour is no light.
    NoLight,
};

/// The light under which area `area` of the upright picture (fractions: x, y, width, height)
/// is neutral, read from the raw samples; a small area still spans a few cells. With the lens
/// corrections `use`, the area is of the corrected picture: read where the lens put it.
pub fn pickedLight(image: SensorImage, area: [4]f64, use: lens.Use) PickError!color.TemperatureTint {
    if (!(area[0] >= 0 and area[1] >= 0 and area[2] > 0 and area[3] > 0 and area[0] + area[2] <= 1 + 1e-9 and area[1] + area[3] <= 1 + 1e-9))
        return error.Outside;
    var at = uprightArea(image, area) orelse return error.Outside;
    const crop = image.crop;
    if (lens.Model.init(image.lens, .{ .distortion = use.distortion, .vignetting = false }, crop.width, crop.height)) |m| {
        const r = m.reach(.{ .x = at.x - crop.x, .y = at.y - crop.y, .width = at.width, .height = at.height });
        const right = @min(r.right(), crop.width);
        const bottom = @min(r.bottom(), crop.height);
        if (r.x >= right or r.y >= bottom) return error.Outside;
        at = .{ .x = crop.x + r.x, .y = crop.y + r.y, .width = right - r.x, .height = bottom - r.y };
    }
    const rect = grown(at, crop, 4);
    const neutral = picked(image, rect) orelse return error.Unreadable;
    const white = input_color.whiteOf(image.color, .{ .neutral = neutral }) catch |err| switch (err) {
        error.NoCalibration => return error.NoCalibration,
        else => return error.NoLight,
    };
    return color.temperatureTint(white);
}

/// `r` grown about its centre to `side` pixels at least each way, within `within`.
fn grown(r: core.Rect, within: core.Rect, side: u32) core.Rect {
    var out = r;
    inline for (.{ .{ "x", "width" }, .{ "y", "height" } }) |axis| {
        const lo = @field(within, axis[0]);
        const len = @field(within, axis[1]);
        const want = @min(side, len);
        if (@field(out, axis[1]) < want) {
            const centre = @field(out, axis[0]) + @field(out, axis[1]) / 2;
            const start = std.math.clamp(centre -| want / 2, lo, lo + len - want);
            @field(out, axis[0]) = start;
            @field(out, axis[1]) = want;
        }
    }
    return out;
}

test {
    _ = @import("tests/white_point_test.zig");
}
