const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const codec = @import("bz_codec");
const analysis = @import("../root.zig");
const testing = std.testing;
const gpa = testing.allocator;
const Raster = codec.Raster;

fn rggb() raw.SensorImage.Cfa {
    var c: raw.SensorImage.Cfa = .{ .width = 2, .height = 2, .colors = @splat(0) };
    c.colors[0..4].* = .{ 0, 1, 1, 2 };
    return c;
}

test "sensor clipping counts the crop's sites at the white level, by colour" {
    // 4 × 4, the crop the inner 2 × 2 plus one row: rows 1-2, columns 1-2 (G B / R G from
    // the pattern's view at odd x, y: site (1,1) is blue).
    var pixels: [16]u16 = @splat(100);
    pixels[1 * 4 + 1] = 4095; // (1,1) blue
    pixels[1 * 4 + 2] = 5000; // (2,1) green, over the level counts
    pixels[2 * 4 + 1] = 4094; // (1,2) green, under
    pixels[0] = 4095; // outside the crop
    const image: raw.SensorImage = .{
        .width = 4,
        .height = 4,
        .pixels = &pixels,
        .cfa = rggb(),
        .white = @splat(4095),
        .active_area = .sized(4, 4),
        .crop = .{ .x = 1, .y = 1, .width = 2, .height = 2 },
    };
    const c = try analysis.sensor.clipping(image);
    try testing.expectEqual([3]u64{ 1, 2, 1 }, c.sites);
    try testing.expectEqual([3]u64{ 0, 1, 1 }, c.clipped);
    try testing.expectEqual(@as(f64, 0.5), c.share(1));
    try testing.expectEqual(@as(f64, 0.5), c.total());

    // 6 × 6 sites: as many of each colour as the pattern has.
    var six = image;
    var wide: [36]u16 = @splat(4095);
    six.pixels = &wide;
    six.width = 6;
    six.height = 6;
    six.cfa = .xtrans;
    six.active_area = .sized(6, 6);
    six.crop = .sized(6, 6);
    try testing.expectEqual([3]u64{ 8, 20, 8 }, (try analysis.sensor.clipping(six)).clipped);

    // A monochrome sensor's all count as green; linear raw's values by their place, each colour
    // against its own white.
    var linear = image;
    linear.cfa = null;
    const grey_sites = try analysis.sensor.clipping(linear);
    try testing.expectEqual([3]u64{ 0, 4, 0 }, grey_sites.sites);
    try testing.expectEqual([3]u64{ 0, 2, 0 }, grey_sites.clipped);
    linear.channels = 3;
    linear.width = 2;
    linear.height = 2;
    var rgb = [12]u16{ 10, 20, 30, 9, 20, 31, 10, 19, 30, 0, 0, 0 };
    linear.pixels = &rgb;
    linear.white = .{ 10, 20, 31, 1 };
    linear.active_area = .sized(2, 2);
    linear.crop = .sized(2, 2);
    const by_colour = try analysis.sensor.clipping(linear);
    try testing.expectEqual([3]u64{ 4, 4, 4 }, by_colour.sites);
    try testing.expectEqual([3]u64{ 2, 2, 1 }, by_colour.clipped);
    linear.channels = 2;
    try testing.expectError(error.NotMosaic, analysis.sensor.clipping(linear));
    var outside = image;
    outside.crop = .{ .x = 3, .y = 3, .width = 2, .height = 1 };
    try testing.expectError(error.OutOfBounds, analysis.sensor.clipping(outside));
}

fn grey(v: u16) [3]u16 {
    return .{ v, v, v };
}

/// A 16-bit RGB raster of `w` × `h` from pixels.
fn raster16(samples: []u16, w: u32, h: u32) Raster {
    return .{ .width = w, .height = h, .channels = .rgb, .samples = .{ .@"16" = samples } };
}

test "tones: histograms, clipping and lightness" {
    var s: [4 * 3]u16 = undefined;
    s[0..3].* = grey(65535); // white
    s[3..6].* = grey(0); // black
    s[6..9].* = .{ 64224, 1311, 30000 }; // a channel at each limit
    // 18 % grey: sRGB 0.4614 → L* ≈ 49.5.
    s[9..12].* = grey(30237);
    const t = try analysis.tones.measure(gpa, testing.io, raster16(&s, 2, 2));
    try testing.expectEqual(4, t.pixels);
    try testing.expectEqual(2, t.highlights_any);
    try testing.expectEqual(1, t.white);
    try testing.expectEqual([3]u64{ 2, 1, 1 }, t.highlights);
    try testing.expectEqual(2, t.shadows_any);
    try testing.expectEqual(1, t.black);
    try testing.expectEqual(1, t.red[255]);
    try testing.expectEqual(1, t.red[250]);
    try testing.expectEqual(1, t.lightness[255]);
    try testing.expectEqual(1, t.lightness[0]);
    try testing.expectApproxEqAbs(@as(f64, 0.5), t.share(t.highlights_any), 1e-12);
    try testing.expectEqual(@as(f64, 0), t.p1);
    try testing.expectEqual(@as(f64, 100), t.p99);
    try testing.expect(t.median > 49 and t.median < 51);

    // 8-bit samples mean the same.
    var e: [3]u8 = .{ 255, 255, 255 };
    const t8 = try analysis.tones.measure(gpa, testing.io, .{ .width = 1, .height = 1, .channels = .rgb, .samples = .{ .@"8" = &e } });
    try testing.expectEqual(1, t8.white);
    try testing.expectApproxEqAbs(@as(f64, 100), t8.mean, 1e-6);

    var g: [1]u16 = .{0};
    try testing.expectError(error.InvalidRaster, analysis.tones.measure(gpa, testing.io, .{ .width = 1, .height = 1, .channels = .grey, .samples = .{ .@"16" = &g } }));
}

test "tones of a large picture: the parts add up" {
    const w = 300;
    const h = 700;
    const s = try gpa.alloc(u16, w * h * 3);
    defer gpa.free(s);
    for (s, 0..) |*v, i| v.* = @intCast((i * 7919) % 65536);
    const t = try analysis.tones.measure(gpa, testing.io, raster16(s, w, h));
    var sum: u64 = 0;
    for (t.green) |c| sum += c;
    try testing.expectEqual(w * h, sum);
    sum = 0;
    for (t.lightness) |c| sum += c;
    try testing.expectEqual(w * h, sum);
    try testing.expect(t.p1 <= t.median and t.median <= t.p99);
}

test "difference: identical, one pixel, ignored, and the picture of it" {
    const w = 64;
    const h = 40;
    const a = try gpa.alloc(u16, w * h * 3);
    defer gpa.free(a);
    for (a, 0..) |*v, i| v.* = @intCast((i * 331) % 60000);
    const b = try gpa.dupe(u16, a);
    defer gpa.free(b);

    const same = try analysis.difference.compare(gpa, testing.io, raster16(a, w, h), raster16(b, w, h), .{}, null);
    try testing.expectEqual(w * h, same.pixels);
    try testing.expectEqual(0, same.over);
    try testing.expectEqual(@as(f64, 0), same.max);
    try testing.expect(same.bounds.isEmpty());

    // Two pixels changed: (5, 3) much, (40, 30) a little.
    const at = (3 * w + 5) * 3;
    b[at..][0..3].* = .{ 65535, 0, 0 };
    const small = (30 * w + 40) * 3;
    b[small] +|= 300;
    const heat = try gpa.alloc(u8, w * h * 3);
    defer gpa.free(heat);
    const r = try analysis.difference.compare(gpa, testing.io, raster16(a, w, h), raster16(b, w, h), .{ .threshold = 2 }, heat);
    try testing.expectEqual(1, r.over);
    try testing.expectEqual(core.Rect{ .x = 5, .y = 3, .width = 1, .height = 1 }, r.bounds);
    try testing.expect(r.max > 20);
    try testing.expect(r.median < 0.01);
    try testing.expect(heat[at] > 150 and heat[at + 1] == 0 and heat[at + 2] == 0); // far over: red
    try testing.expectEqual(heat[0], heat[1]); // agreeing: grey

    // A threshold under the small change counts both; an ignored rectangle drops one.
    const both = try analysis.difference.compare(gpa, testing.io, raster16(a, w, h), raster16(b, w, h), .{ .threshold = 0.01 }, null);
    try testing.expectEqual(2, both.over);
    try testing.expectEqual(core.Rect{ .x = 5, .y = 3, .width = 36, .height = 28 }, both.bounds);
    const ignore = [_]core.Rect{.{ .x = 0, .y = 0, .width = 10, .height = 10 }};
    const rest = try analysis.difference.compare(gpa, testing.io, raster16(a, w, h), raster16(b, w, h), .{ .threshold = 0.01, .ignore = &ignore }, null);
    try testing.expectEqual(1, rest.over);
    try testing.expectEqual(w * h - 100, rest.pixels);

    // Brighter after: positive lightness.
    for (b) |*v| v.* +|= 2000;
    const brighter = try analysis.difference.compare(gpa, testing.io, raster16(a, w, h), raster16(b, w, h), .{}, null);
    try testing.expect(brighter.lightness > 0);

    try testing.expectError(error.InvalidRaster, analysis.difference.compare(gpa, testing.io, raster16(a, w, h), raster16(b[0 .. w * (h - 1) * 3], w, h - 1), .{}, null));
    try testing.expectError(error.InvalidRaster, analysis.difference.compare(gpa, testing.io, raster16(a, w, h), raster16(b, w, h), .{}, heat[1..]));
}

fn measureAll(a: std.mem.Allocator) !void {
    var s: [6 * 3]u16 = undefined;
    for (&s, 0..) |*v, i| v.* = @intCast(i * 3000);
    var t: [6 * 3]u16 = s;
    t[0] = 65535;
    _ = try analysis.tones.measure(a, testing.io, raster16(&s, 3, 2));
    _ = try analysis.difference.compare(a, testing.io, raster16(&s, 3, 2), raster16(&t, 3, 2), .{}, null);
}

test "allocation failures" {
    try testing.checkAllAllocationFailures(gpa, measureAll, .{});
}

test "every 16-bit sample decodes to its own linear value" {
    var conv = try analysis.lab.Converter.init(gpa);
    defer conv.deinit(gpa);
    for (conv.linear, 0..) |v, i| {
        const want = core.transfer.Curve.srgb.decodeExact(@as(f64, @floatFromInt(i)) / 65535);
        try testing.expectApproxEqAbs(want, v, 1e-6);
    }
}

test "a picture a hair brighter differs by a hair" {
    // Every sample one 16-bit step up, from every residue: once one sample in four read as
    // still encoded, which gave ΔE of 20 and more for any change at all.
    const n = 4096;
    const a = try gpa.alloc(u16, n * 3);
    defer gpa.free(a);
    const b = try gpa.alloc(u16, n * 3);
    defer gpa.free(b);
    for (a, b, 0..) |*x, *y, i| {
        x.* = @intCast(1000 + (i * 13) % 60000);
        y.* = x.* + 1;
    }
    const r = try analysis.difference.compare(gpa, testing.io, raster16(a, 64, 64), raster16(b, 64, 64), .{}, null);
    try testing.expect(r.max < 0.1);
    try testing.expectEqual(@as(u64, 0), r.over);
}
