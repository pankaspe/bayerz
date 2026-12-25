const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const color = core.color;
const wp = @import("../white_point.zig");
const input_color = @import("../input_color.zig");

/// The camera values (green 1) of a grey under `white`, for a camera that records XYZ.
fn neutralOf(white: color.Xy) [3]f64 {
    const xyz = color.xyzOf(white, 1);
    return .{ xyz[0], 1, xyz[2] };
}

/// A camera that records XYZ, shooting patches lit by `light`: greys of several levels, a few
/// coloured ones, and a clipped light in a corner. The camera set its balance for daylight.
fn scene(gpa: std.mem.Allocator, light: color.Xy) !raw.SensorImage {
    return sceneOf(gpa, light, .bayer("RGGB"));
}

fn sceneOf(gpa: std.mem.Allocator, light: color.Xy, cfa: raw.SensorImage.Cfa) !raw.SensorImage {
    const w = 96;
    const h = 64;
    const pixels = try gpa.alloc(u16, w * h);
    const lit = neutralOf(light);
    for (0..h) |y| for (0..w) |x| {
        const patch = (y / 16) * 6 + x / 16;
        // Reflectance per channel: most patches grey, some red, green or blue.
        const r: [3]f64 = switch (patch % 7) {
            1 => .{ 0.6, 0.2, 0.1 },
            4 => .{ 0.1, 0.5, 0.1 },
            else => @splat(0.1 + 0.12 * @as(f64, @floatFromInt(patch % 5))),
        };
        const c = cfa.at(@intCast(x), @intCast(y));
        var v = lit[c] * r[c] * 2000;
        if (x < 8 and y < 8) v = 4095;
        pixels[y * w + x] = @intFromFloat(@min(4095, @round(v)));
    };
    return .{
        .width = w,
        .height = h,
        .pixels = pixels,
        .cfa = cfa,
        .white = @splat(4095),
        .active_area = .sized(w, h),
        .crop = .{ .x = 2, .y = 2, .width = w - 4, .height = h - 4 },
        .color = .{
            .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 } }, null },
            .source = .file,
            .as_shot_neutral = neutralOf(color.illuminant.d65),
        },
    };
}

fn expectNeutral(want: [3]f64, got: [3]f64, tolerance: f64) !void {
    try testing.expectEqual(@as(f64, 1), got[1]);
    try testing.expectApproxEqRel(want[0], got[0], tolerance);
    try testing.expectApproxEqRel(want[2], got[2], tolerance);
}

test "auto finds the light of the scene from its greys, whatever the camera chose" {
    const gpa = testing.allocator;
    for ([_]color.Xy{ color.illuminant.a, color.whiteOf(4200, 0), color.daylight(7500) }) |light| {
        var img = try scene(gpa, light);
        defer img.deinit(gpa);
        const n = (try wp.auto(gpa, img)).?;
        try expectNeutral(neutralOf(light), n, 0.02);
        const tt = color.temperatureTint(try input_color.whiteOf(img.color, .{ .neutral = n }));
        try testing.expectApproxEqRel(color.temperatureTint(light).kelvin, tt.kelvin, 0.03);
    }
}

test "an X-Trans sensor: auto and the picker read the same light" {
    const gpa = testing.allocator;
    for ([_]raw.SensorImage.Cfa{ .xtrans, raw.SensorImage.Cfa.xtrans.shifted(4, 5) }) |cfa| {
        var img = try sceneOf(gpa, color.illuminant.a, cfa);
        defer img.deinit(gpa);
        const want = neutralOf(color.illuminant.a);
        try expectNeutral(want, (try wp.auto(gpa, img)).?, 0.02);
        try expectNeutral(want, wp.picked(img, .{ .x = 34, .y = 2, .width = 12, .height = 12 }).?, 5e-3);
        try expectNeutral(want, wp.picked(img, .{ .x = 2, .y = 2, .width = 14, .height = 14 }).?, 5e-3);
        try testing.expectEqual(null, wp.picked(img, .{ .x = 2, .y = 2, .width = 6, .height = 6 }));
    }
}

test "auto keeps to lights near the black body: a green scene does not turn it green" {
    const gpa = testing.allocator;
    var img = try scene(gpa, color.illuminant.d65);
    defer img.deinit(gpa);
    const lit = neutralOf(color.illuminant.d65);
    // Every surface a little green: near enough to grey to be read, never balanced to green.
    for ([_][3]f64{ .{ 0.375, 0.4, 0.375 }, .{ 0.25, 0.4, 0.2 } }, [_]bool{ true, false }) |r, readable| {
        for (0..img.height) |y| for (0..img.width) |x| {
            const c = img.cfa.?.at(@intCast(x), @intCast(y));
            img.pixels[y * img.width + x] = @intFromFloat(@round(lit[c] * r[c] * 2000));
        };
        if (!readable) {
            // Nothing near any light's grey: the shot is left as it was.
            try testing.expectEqual(null, (try wp.auto(gpa, img)));
            continue;
        }
        const n = (try wp.auto(gpa, img)).?;
        const tt = color.temperatureTint(try input_color.whiteOf(img.color, .{ .neutral = n }));
        try testing.expect(@abs(tt.tint) <= 10.001);
    }
}

test "auto: a picture with nothing to read leaves the shot as it was" {
    const gpa = testing.allocator;
    var img = try scene(gpa, color.illuminant.d65);
    defer img.deinit(gpa);
    @memset(img.pixels, 4095);
    try testing.expectEqual(null, (try wp.auto(gpa, img)));
    try testing.expectEqual(null, (try wp.light(gpa, img, .auto)));
    @memset(img.pixels, 0);
    try testing.expectEqual(null, (try wp.auto(gpa, img)));
    img.cfa = null;
    try testing.expectEqual(null, (try wp.auto(gpa, img)));
}

test "the picker averages its area, clipped cells left out" {
    const gpa = testing.allocator;
    var img = try scene(gpa, color.illuminant.a);
    defer img.deinit(gpa);
    // A grey patch (patch 0 holds the clipped corner, which is skipped).
    try expectNeutral(neutralOf(color.illuminant.a), wp.picked(img, .{ .x = 2, .y = 2, .width = 14, .height = 14 }).?, 5e-3);
    try expectNeutral(neutralOf(color.illuminant.a), wp.picked(img, .{ .x = 34, .y = 2, .width = 12, .height = 12 }).?, 5e-3);
    // A red patch is not grey: the picker takes it as such all the same.
    const red = wp.picked(img, .{ .x = 18, .y = 2, .width = 12, .height = 12 }).?;
    try testing.expect(red[0] > 2 * neutralOf(color.illuminant.a)[0]);
    // Only the clipped light; too small; outside.
    try testing.expectEqual(null, wp.picked(img, .{ .x = 2, .y = 2, .width = 6, .height = 6 }));
    try testing.expectEqual(null, wp.picked(img, .{ .x = 20, .y = 20, .width = 1, .height = 1 }));
    try testing.expectEqual(null, wp.picked(img, .{ .x = 90, .y = 20, .width = 10, .height = 10 }));
}

test "presets: the file's own first, a standard light otherwise; custom from temperature and tint" {
    const gpa = testing.allocator;
    var img = try scene(gpa, color.illuminant.d65);
    defer img.deinit(gpa);
    try testing.expectEqual(null, (try wp.light(gpa, img, .as_shot)));
    try testing.expectEqual(color.illuminant.a, (try wp.light(gpa, img, .{ .preset = .tungsten })).?.white);
    img.color.white_presets[@backingInt(wp.Preset.tungsten)] = .{ 1.5, 0.375 };
    try testing.expectEqual([3]f64{ 1.5, 1, 0.375 }, (try wp.light(gpa, img, .{ .preset = .tungsten })).?.neutral);
    const c = (try wp.light(gpa, img, .{ .custom = .{ .kelvin = 3200, .tint = 10 } })).?.white;
    const tt = color.temperatureTint(c);
    try testing.expectApproxEqRel(@as(f64, 3200), tt.kelvin, 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 10), tt.tint, 1e-6);
    // The standard lights read back near their nominal temperatures.
    for ([_]struct { wp.Preset, f64 }{ .{ .daylight, 5500 }, .{ .cloudy, 6500 }, .{ .shade, 7500 }, .{ .flash, 6000 }, .{ .tungsten, 2856 }, .{ .fluorescent, 4230 } }) |p| {
        try testing.expectApproxEqRel(p[1], color.temperatureTint(wp.standard(p[0])).kelvin, 0.02);
    }
}

test "the temperature and tint of a choice: the light it develops with" {
    const gpa = testing.allocator;
    var image = try scene(gpa, color.illuminant.a);
    defer gpa.free(image.pixels);
    const choices = [_]wp.White{ .as_shot, .auto, .{ .preset = .tungsten }, .{ .preset = .shade }, .{ .custom = .{ .kelvin = 4200, .tint = 12 } } };
    for (choices) |w| {
        const tt = (try wp.temperatureTintOf(gpa, image, w)).?;
        // That temperature and tint, as a custom choice, is the same light.
        const want = if (try wp.light(gpa, image, w)) |l| switch (l) {
            .white => |xy| xy,
            .neutral => try input_color.whiteOf(image.color, l),
        } else try input_color.whiteOf(image.color, .{ .neutral = image.color.as_shot_neutral.? });
        const back = color.whiteOf(tt.kelvin, tt.tint);
        try testing.expectApproxEqAbs(want.x, back.x, 1e-4);
        try testing.expectApproxEqAbs(want.y, back.y, 1e-4);
    }
    // The shot's light is daylight 6504 K; auto finds the tungsten of the scene.
    try testing.expectApproxEqAbs(@as(f64, 6504), (try wp.temperatureTintOf(gpa, image, .as_shot)).?.kelvin, 30);
    try testing.expectApproxEqAbs(@as(f64, 2856), (try wp.temperatureTintOf(gpa, image, .auto)).?.kelvin, 60);
    try testing.expectApproxEqAbs(@as(f64, 4200), (try wp.temperatureTintOf(gpa, image, .{ .custom = .{ .kelvin = 4200, .tint = 12 } })).?.kelvin, 1);
    // No matrix: nothing to say.
    image.color.calibrations = .{ null, null };
    try testing.expectEqual(null, try wp.temperatureTintOf(gpa, image, .as_shot));
}

test "a file preset no picture can be balanced for gives the standard light" {
    const gpa = testing.allocator;
    var img = try scene(gpa, color.illuminant.d65);
    defer img.deinit(gpa);
    // A broken maker note: red 4096 times green, blue almost nothing, both huge.
    for ([_][2]f32{ .{ 1.0 / 4096.0, 1 }, .{ 1, 1e-17 }, .{ 5000, 5000 } }) |rb| {
        img.color.white_presets[@backingInt(wp.Preset.shade)] = rb;
        const l = (try wp.light(gpa, img, .{ .preset = .shade })).?;
        try testing.expectEqual(wp.standard(.shade), l.white);
        _ = try input_color.deriveFor(img.color, .rec2020, .cat16, .{ .light = l });
    }
}

test "an area of the upright picture, back on the sensor" {
    const gpa = testing.allocator;
    var img = try scene(gpa, color.illuminant.d65);
    defer img.deinit(gpa);
    const crop = img.crop;
    for (std.enums.values(core.Orientation)) |o| {
        img.orientation = o;
        try testing.expectEqual(crop, wp.uprightArea(img, .{ 0, 0, 1, 1 }).?);
        // A quarter: as many pixels whatever the turn, within the crop.
        const q = wp.uprightArea(img, .{ 0.5, 0.5, 0.5, 0.5 }).?;
        try testing.expect(crop.contains(q));
        try testing.expectEqual(@as(u64, crop.area() / 4), q.area());
    }
    img.orientation = .rotate_90_cw;
    // The upright top left is the sensor's bottom left.
    const tl = wp.uprightArea(img, .{ 0, 0, 0.25, 0.25 }).?;
    try testing.expectEqual(crop.x, tl.x);
    try testing.expectEqual(crop.bottom(), tl.bottom());
    try testing.expectEqual(null, wp.uprightArea(img, .{ 1.2, 0, 0.1, 0.1 }));
    try testing.expectEqual(null, wp.uprightArea(img, .{ 0, 0, 0, 0.1 }));
    try testing.expectEqual(null, wp.uprightArea(img, .{ std.math.nan(f64), 0, 0.1, 0.1 }));
}

test "auto: failing allocations end cleanly" {
    var img = try scene(testing.allocator, color.illuminant.a);
    defer img.deinit(testing.allocator);
    const Run = struct {
        fn run(gpa: std.mem.Allocator, image: raw.SensorImage) !void {
            _ = try wp.auto(gpa, image);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{img});
}

test "the picker reads the corrected picture where the lens put it" {
    const gpa = testing.allocator;
    var img = try scene(gpa, color.illuminant.a);
    defer img.deinit(gpa);
    // Over the green patch at the bottom left as recorded; a strong barrel brings that part of
    // the corrected picture in from the grey patches nearer the centre.
    const area = [4]f64{ 0.03, 0.84, 0.06, 0.1 };
    const plain = try wp.pickedLight(img, area, .none);
    img.lens = .{ .distortion = .{ -0.9, 0, 0, 1 } };
    const bent = try wp.pickedLight(img, area, .{});
    const grey = color.temperatureTint(color.illuminant.a);
    try testing.expectApproxEqAbs(grey.kelvin, bent.kelvin, 60);
    try testing.expect(@abs(plain.kelvin - grey.kelvin) > 300 or @abs(plain.tint - grey.tint) > 20);
    // The same with the distortion left alone.
    const off = try wp.pickedLight(img, area, .{ .distortion = false });
    try testing.expectEqual(plain, off);
}
