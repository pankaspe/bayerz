const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const retouch = @import("../retouch.zig");
const mask = @import("../mask.zig");

const gpa = testing.allocator;

/// A sky: light rising to the right and colder downwards, with a fine deterministic grain.
fn sky(w: u32, h: u32) !core.Image {
    const img = try core.Image.init(gpa, w, h);
    var rng: std.Random.DefaultPrng = .init(7);
    const r = rng.random();
    for (img.pixels, 0..) |*p, i| {
        const x: f32 = @floatFromInt(i % w);
        const y: f32 = @floatFromInt(i / w);
        const base = 0.2 + 0.4 * x / @as(f32, @floatFromInt(w));
        const g = 1 + 0.02 * (r.float(f32) - 0.5);
        p.* = .{ base * g, base * (1 + 0.1 * y / @as(f32, @floatFromInt(h))) * g, base * (1 + 0.3 * y / @as(f32, @floatFromInt(h))) * g, 1 };
    }
    return img;
}

fn frameOf(img: core.Image) retouch.Frame {
    return .{ .size = .{ @floatFromInt(img.width), @floatFromInt(img.height) } };
}

fn copy(img: core.Image) !core.Image {
    const out = try core.Image.init(gpa, img.width, img.height);
    @memcpy(out.pixels, img.pixels);
    return out;
}

/// The largest difference of light (in stops) between `a` and `b` within the disc at (`cx`,
/// `cy`) of radius `r`.
fn worst(a: core.Image, b: core.Image, cx: f32, cy: f32, r: f32) f32 {
    var out: f32 = 0;
    for (a.pixels, b.pixels, 0..) |p, q, i| {
        const x = @as(f32, @floatFromInt(i % a.width)) + 0.5;
        const y = @as(f32, @floatFromInt(i / a.width)) + 0.5;
        if ((x - cx) * (x - cx) + (y - cy) * (y - cy) > r * r) continue;
        const pa: [4]f32 = p;
        const qa: [4]f32 = q;
        for (0..3) |c| out = @max(out, @abs(std.math.log2(pa[c] / qa[c])));
    }
    return out;
}

test "heal takes a dark dot out of a graded sky, no edge left" {
    var clean = try sky(160, 120);
    defer clean.deinit(gpa);
    var img = try copy(clean);
    defer img.deinit(gpa);
    // Dust: a dark soft dot at (60, 50), radius 6.
    for (img.pixels, 0..) |*p, i| {
        const x = @as(f32, @floatFromInt(i % 160)) + 0.5;
        const y = @as(f32, @floatFromInt(i / 160)) + 0.5;
        const d = @sqrt((x - 60) * (x - 60) + (y - 50) * (y - 50));
        if (d < 6) p.* *= @splat(0.6);
    }
    const f = frameOf(img);
    // Source 25 px to the right: brighter there, which the heal must not bring along.
    try retouch.apply(gpa, testing.io, img, &.{.{
        .shape = .{ .circle = .{ .centre = .{ 60.0 / 160.0, 50.0 / 120.0 }, .radius = 7.0 / 160.0 } },
        .source = .{ 25.0 / 160.0, 0 },
        .feather = 3.0 / 160.0,
    }}, f);
    // Within the grain (±1 %, both pictures: ≈ 0.03 stops) of the clean sky everywhere.
    try testing.expect(worst(img, clean, 60, 50, 12) < 0.05);
    // Far away, nothing changed.
    try testing.expectEqual(clean.pixels[10 * 160 + 10], img.pixels[10 * 160 + 10]);
}

test "clone copies the source as it is, and only the spot" {
    var img = try sky(64, 48);
    defer img.deinit(gpa);
    var before = try copy(img);
    defer before.deinit(gpa);
    try retouch.apply(gpa, testing.io, img, &.{.{
        .shape = .{ .circle = .{ .centre = .{ 20.0 / 64.0, 20.0 / 48.0 }, .radius = 4.0 / 64.0 } },
        .source = .{ 16.0 / 64.0, 8.0 / 48.0 },
        .feather = 0,
        .mode = .clone,
    }}, frameOf(img));
    for (img.pixels, 0..) |p, i| {
        const x = i % 64;
        const y = i / 64;
        const fx = @as(f32, @floatFromInt(x)) + 0.5;
        const fy = @as(f32, @floatFromInt(y)) + 0.5;
        const inside = (fx - 20) * (fx - 20) + (fy - 20) * (fy - 20) <= 16;
        const want = if (inside) before.pixels[(y + 8) * 64 + x + 16] else before.pixels[i];
        try testing.expectEqual(want, p);
    }
}

test "no opacity, a spot off the picture, no spots: nothing changes" {
    var img = try sky(32, 32);
    defer img.deinit(gpa);
    var before = try copy(img);
    defer before.deinit(gpa);
    const spot: retouch.Spot = .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.1 } }, .source = .{ 0.3, 0 }, .feather = 0.05, .opacity = 0 };
    try retouch.apply(gpa, testing.io, img, &.{spot}, frameOf(img));
    try retouch.apply(gpa, testing.io, img, &.{}, frameOf(img));
    // The picture is a part far from the spot.
    var away = spot;
    away.opacity = 1;
    try retouch.apply(gpa, testing.io, img, &.{away}, .{ .origin = .{ 800, 800 }, .size = .{ 1000, 1000 } });
    try testing.expectEqualSlices(core.Pixel, before.pixels, img.pixels);
}

/// A closed line through `points` (fractions), as segments.
fn polygon(comptime points: []const [2]f32) [points.len]core.Pixel {
    var out: [points.len]core.Pixel = undefined;
    for (points, 0..) |a, k| {
        const b = points[(k + 1) % points.len];
        out[k] = .{ a[0], a[1], b[0], b[1] };
    }
    return out;
}

test "a vapour trail drawn round with a path is healed away" {
    var clean = try sky(200, 150);
    defer clean.deinit(gpa);
    var img = try copy(clean);
    defer img.deinit(gpa);
    // A bright diagonal trail, 3 px wide, from (60, 30) to (120, 110).
    for (img.pixels, 0..) |*p, i| {
        const x = @as(f32, @floatFromInt(i % 200)) + 0.5;
        const y = @as(f32, @floatFromInt(i / 200)) + 0.5;
        const t = std.math.clamp(((x - 60) * 60 + (y - 30) * 80) / (60 * 60 + 80 * 80), 0, 1);
        const ex = x - (60 + 60 * t);
        const ey = y - (30 + 80 * t);
        if (ex * ex + ey * ey < 2.25) p.* *= @splat(1.8);
    }
    // A thin lasso round it.
    const segs = polygon(&.{ .{ 54.0 / 200.0, 26.0 / 150.0 }, .{ 64.0 / 200.0, 24.0 / 150.0 }, .{ 127.0 / 200.0, 108.0 / 150.0 }, .{ 118.0 / 200.0, 116.0 / 150.0 } });
    try retouch.apply(gpa, testing.io, img, &.{.{ .shape = .{ .path = &segs }, .source = .{ 30.0 / 200.0, -20.0 / 150.0 }, .feather = 2.0 / 200.0 }}, frameOf(img));
    try testing.expect(worst(img, clean, 90, 70, 60) < 0.06);
}

test "a picture of superpixels takes the same spot at its place" {
    var clean = try sky(80, 60);
    defer clean.deinit(gpa);
    var img = try copy(clean);
    defer img.deinit(gpa);
    img.pixels[25 * 80 + 30] *= @splat(0.3);
    // The image is the half size of a 160 × 120 picture, and its part from (0, 0).
    try retouch.apply(gpa, testing.io, img, &.{.{
        .shape = .{ .circle = .{ .centre = .{ 61.0 / 160.0, 51.0 / 120.0 }, .radius = 4.0 / 160.0 } },
        .source = .{ 20.0 / 160.0, 0 },
        .feather = 2.0 / 160.0,
    }}, .{ .step = 2, .size = .{ 160, 120 } });
    try testing.expect(worst(img, clean, 30.5, 25.5, 3) < 0.05);
}

test "a source is found clear of the spot, where the surroundings match" {
    // Dark on the left half, light on the right: a spot near the middle on the right finds
    // its source on the right.
    var img = try sky(120, 80);
    defer img.deinit(gpa);
    for (img.pixels, 0..) |*p, i| if (i % 120 < 60) {
        p.* *= @splat(0.2);
    };
    const f = frameOf(img);
    const spot: retouch.Spot = .{ .shape = .{ .circle = .{ .centre = .{ 75.0 / 120.0, 40.0 / 80.0 }, .radius = 4.0 / 120.0 } }, .source = .{ 0, 0 }, .feather = 1.0 / 120.0 };
    const d = (try retouch.findSource(gpa, img, f, spot)).?;
    const dx = d[0] * 120;
    const dy = d[1] * 80;
    try testing.expect(@sqrt(dx * dx + dy * dy) >= 2 * 5);
    try testing.expect(75 + dx - 7 > 60);
    // A spot as large as the picture has nowhere to take from.
    const huge: retouch.Spot = .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.25 } }, .source = .{ 0, 0 }, .feather = 0.05 };
    try testing.expectEqual(null, try retouch.findSource(gpa, img, f, huge));
}

test "what a part of the picture needs read: the spots touching it, their sources" {
    const size: [2]f32 = .{ 1000, 800 };
    const spot: retouch.Spot = .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 } }, .source = .{ 0.1, 0 }, .feather = 0 };
    try testing.expectEqual(null, retouch.reach(&.{spot}, size, .{ .x = 0, .y = 0, .width = 100, .height = 100 }));
    const r = retouch.reach(&.{spot}, size, .{ .x = 480, .y = 380, .width = 40, .height = 40 }).?;
    // The spot (490 to 510) and its source 100 px right, with the ring's margin.
    try testing.expect(r.x <= 480 and r.right() >= 610 and r.y <= 380 and r.bottom() >= 420);
    try testing.expect(r.right() <= 1000);
}

test "a chain of spots, each reading the next one's place, is read whole" {
    const size: [2]f32 = .{ 1000, 800 };
    // Spot k at x = 100 + 100·k px, its source 100 px right: on spot k + 1. Listed last to
    // first, so each round takes in one more.
    var spots: [6]retouch.Spot = undefined;
    for (&spots, 0..) |*s, i| {
        const k: f32 = @floatFromInt(spots.len - 1 - i);
        s.* = .{ .shape = .{ .circle = .{ .centre = .{ 0.1 + 0.1 * k, 0.5 }, .radius = 0.005 } }, .source = .{ 0.1, 0 }, .feather = 0 };
    }
    const r = retouch.reach(&spots, size, .{ .x = 90, .y = 390, .width = 20, .height = 20 }).?;
    try testing.expect(r.right() >= 705);
}

test "the layout survives running out of memory" {
    const segs = polygon(&.{ .{ 0.1, 0.1 }, .{ 0.5, 0.1 }, .{ 0.3, 0.5 } });
    const spots = [_]retouch.Spot{
        .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.05 } }, .source = .{ 0.2, 0 }, .feather = 0.01 },
        .{ .shape = .{ .path = &segs }, .source = .{ 0, 0.3 }, .feather = 0.01 },
    };
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator, s: []const retouch.Spot) !void {
            var l = try retouch.layout(a, s, .{ .size = .{ 200, 200 } }, 200, 200);
            l.deinit(a);
        }
    }.run, .{@as([]const retouch.Spot, &spots)});
    _ = mask;
}

test "a workgroup's weight grows with the path, the ring and the box it reads" {
    var p = std.mem.zeroes(retouch.Push);
    p.half_box = 1;
    try testing.expectEqual(@as(u32, 1), retouch.groupWeight(p, .copy));
    try testing.expectEqual(@as(u32, 1), retouch.groupWeight(p, .fill));
    p.seg_count = 8192;
    p.ring_count = retouch.max_ring;
    const clone = retouch.groupWeight(p, .fill);
    p.heal = 1;
    const heal = retouch.groupWeight(p, .fill);
    try testing.expect(clone >= 1000 and heal > clone);
    try testing.expectEqual(@as(u32, 1), retouch.groupWeight(p, .copy));
    p.half_box = 4;
    try testing.expect(retouch.groupWeight(p, .differences) > 10);
}
