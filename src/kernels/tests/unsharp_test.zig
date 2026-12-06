const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const unsharp = @import("../unsharp.zig");

const gpa = testing.allocator;

/// A vertical edge from `dark` to `bright` at x = `w / 2` (encoded values), blurred over a few
/// pixels, with a colour; plus noise of `noise` (absolute) if not 0.
fn edge(w: u32, h: u32, dark: f32, bright: f32, noise: f32) !core.Image {
    var img = try core.Image.init(gpa, w, h);
    var prng = std.Random.DefaultPrng.init(5);
    for (0..h) |y| for (0..w) |x| {
        const d = (@as(f32, @floatFromInt(x)) + 0.5 - @as(f32, @floatFromInt(w / 2))) / 1.5;
        const t = 1 / (1 + @exp(-2 * d));
        var v = dark + (bright - dark) * t;
        if (noise != 0) v += noise * (prng.random().float(f32) * 2 - 1);
        img.pixels[y * w + x] = .{ v + 0.1, v, v - 0.05, 1 };
    };
    return img;
}

fn copyOf(img: core.Image) !core.Image {
    const out = try core.Image.init(gpa, img.width, img.height);
    @memcpy(out.pixels, img.pixels);
    return out;
}

fn steepest(img: core.Image, row: u32) f32 {
    var most: f32 = 0;
    for (1..img.width) |x| most = @max(most, img.row(row)[x][1] - img.row(row)[x - 1][1]);
    return most;
}

/// Every pass of `pixel` over whole planes, as the GPU runs it.
fn wholePlanes(img: core.Image, s: unsharp.Settings, mask: ?[]const f32, opacity: f32) !void {
    const n = img.pixels.len;
    const planes = try gpa.alloc(f32, 5 * n);
    defer gpa.free(planes);
    const P = struct { v: []core.Pixel };
    const F = struct { v: []f32 };
    const push = unsharp.Push.init(s, img.width, img.height, 1, opacity, mask != null).?;
    const m: F = .{ .v = @constCast(mask orelse planes[0..n]) };
    const passes = push.passes();
    for (passes.slice()) |step| {
        const p = push.with(step.mode, step.scale);
        for (0..img.height) |y| for (0..img.width) |x| {
            unsharp.pixel(&p, P{ .v = img.pixels }, F{ .v = planes[0..n] }, F{ .v = planes[n..][0..n] }, F{ .v = planes[2 * n ..][0..n] }, F{ .v = planes[3 * n ..][0..n] }, F{ .v = planes[4 * n ..][0..n] }, m, @intCast(y * img.width + x), @intCast(x), @intCast(y));
        };
    }
}

test "an edge gets steeper; the colour differences stay as they were" {
    var img = try edge(64, 16, 0.2, 0.7, 0);
    defer img.deinit(gpa);
    const before = steepest(img, 8);
    var was = try copyOf(img);
    defer was.deinit(gpa);
    try unsharp.apply(gpa, testing.io, img, .{ .amount = 1.5, .radius = 1.2, .halo_light = 1, .threshold = 0 }, null, 1, 1);
    try testing.expect(steepest(img, 8) > before * 1.2);
    for (img.pixels, was.pixels) |p, q| {
        try testing.expectApproxEqAbs(q[0] - q[1], p[0] - p[1], 1e-5);
        try testing.expectApproxEqAbs(q[2] - q[1], p[2] - p[1], 1e-5);
        try testing.expectEqual(q[3], p[3]);
    }
}

test "a flat picture, and one too small for the radius, are left as they are" {
    var flat = try core.Image.init(gpa, 20, 20);
    defer flat.deinit(gpa);
    @memset(flat.pixels, .{ 0.4, 0.3, 0.2, 1 });
    try unsharp.apply(gpa, testing.io, flat, .{ .amount = 3, .medium = 1, .coarse = 1 }, null, 1, 1);
    for (flat.pixels) |p| try testing.expectApproxEqAbs(@as(f32, 0.3), p[1], 1e-6);
    // At an eighth of the size, a radius of 1 is under the smallest blur.
    try testing.expectEqual(@as(?unsharp.Push, null), unsharp.Push.init(.{}, 20, 20, 0.125, 1, false));
    try testing.expectEqual(@as(?unsharp.Push, null), unsharp.Push.init(.{ .amount = 0 }, 20, 20, 1, 1, false));
    try testing.expectEqual(@as(?unsharp.Push, null), unsharp.Push.init(.{ .fine = 0 }, 20, 20, 1, 1, false));
}

test "the threshold leaves small differences, edges spare flat areas" {
    var noisy = try edge(96, 32, 0.2, 0.7, 0.004);
    defer noisy.deinit(gpa);
    var was = try copyOf(noisy);
    defer was.deinit(gpa);
    try unsharp.apply(gpa, testing.io, noisy, .{ .amount = 2, .threshold = 0.02, .halo_light = 1 }, null, 1, 1);
    // Far from the edge the noise is under the threshold: untouched.
    for (0..32) |y| for (0..20) |x| try testing.expectApproxEqAbs(was.row(@intCast(y))[x][1], noisy.row(@intCast(y))[x][1], 1e-6);
    try testing.expect(steepest(noisy, 16) > steepest(was, 16));

    var spared = try copyOf(was);
    defer spared.deinit(gpa);
    try unsharp.apply(gpa, testing.io, spared, .{ .amount = 2, .threshold = 0, .edges = 1, .halo_light = 1 }, null, 1, 1);
    var everywhere = try copyOf(was);
    defer everywhere.deinit(gpa);
    try unsharp.apply(gpa, testing.io, everywhere, .{ .amount = 2, .threshold = 0, .halo_light = 1 }, null, 1, 1);
    var change_spared: f32 = 0;
    var change_all: f32 = 0;
    for (0..32) |y| for (0..20) |x| {
        change_spared += @abs(spared.row(@intCast(y))[x][1] - was.row(@intCast(y))[x][1]);
        change_all += @abs(everywhere.row(@intCast(y))[x][1] - was.row(@intCast(y))[x][1]);
    };
    try testing.expect(change_spared < change_all * 0.1);
    try testing.expect(steepest(spared, 16) > steepest(was, 16) * 1.1);
}

test "halos: none kept means no pixel beyond its neighbours" {
    var img = try edge(64, 8, 0.1, 0.8, 0);
    defer img.deinit(gpa);
    var was = try copyOf(img);
    defer was.deinit(gpa);
    try unsharp.apply(gpa, testing.io, img, .{ .amount = 3, .radius = 2, .halo_light = 0, .halo_dark = 0, .threshold = 0 }, null, 1, 1);
    const w = img.width;
    for (1..w - 1) |x| {
        const row = was.row(4);
        const lo = @min(row[x - 1][1], @min(row[x][1], row[x + 1][1]));
        const hi = @max(row[x - 1][1], @max(row[x][1], row[x + 1][1]));
        const v = img.row(4)[x][1];
        try testing.expect(v >= lo - 1e-5 and v <= hi + 1e-5);
    }
    // Kept in full, the overshoot passes the brightest neighbour somewhere.
    var free = try copyOf(was);
    defer free.deinit(gpa);
    try unsharp.apply(gpa, testing.io, free, .{ .amount = 3, .radius = 2, .halo_light = 1, .halo_dark = 1, .threshold = 0 }, null, 1, 1);
    var most: f32 = 0;
    for (free.row(4)) |p| most = @max(most, p[1]);
    try testing.expect(most > 0.8 + 0.01);
}

test "medium and coarse add detail of wider scales" {
    var a = try edge(96, 8, 0.2, 0.6, 0);
    defer a.deinit(gpa);
    var b = try copyOf(a);
    defer b.deinit(gpa);
    const s: unsharp.Settings = .{ .amount = 1, .radius = 1, .threshold = 0, .halo_light = 1 };
    try unsharp.apply(gpa, testing.io, a, s, null, 1, 1);
    var wide = s;
    wide.medium = 1;
    wide.coarse = 1;
    try unsharp.apply(gpa, testing.io, b, wide, null, 1, 1);
    // A few pixels from the edge, where only the wider blurs reach.
    try testing.expect(@abs(b.row(4)[48 + 6][1] - a.row(4)[48 + 6][1]) > 1e-3);
}

test "through a mask at an opacity; the CPU driver is the passes on whole planes" {
    var a = try edge(70, 33, 0.15, 0.75, 0.01);
    defer a.deinit(gpa);
    var b = try copyOf(a);
    defer b.deinit(gpa);
    var was = try copyOf(a);
    defer was.deinit(gpa);
    const mask = try gpa.alloc(f32, a.pixels.len);
    defer gpa.free(mask);
    for (mask, 0..) |*m, i| m.* = if (i % 70 < 35) 0 else 1;
    const s: unsharp.Settings = .{ .amount = 2, .radius = 1.5, .edges = 0.3, .medium = 0.5, .coarse = 0.25 };
    try unsharp.apply(gpa, testing.io, a, s, mask, 0.7, 1);
    try wholePlanes(b, s, mask, 0.7);
    for (a.pixels, b.pixels) |p, q| try testing.expect(@reduce(.Max, @abs(p - q)) <= 2e-5);
    // Where the mask is 0, nothing changed.
    for (a.pixels, was.pixels, mask) |p, q, m| if (m == 0) try testing.expectEqual(q, p);
}

test "out of memory fails cleanly" {
    var img = try edge(16, 16, 0.2, 0.7, 0);
    defer img.deinit(gpa);
    const Run = struct {
        fn run(alloc: std.mem.Allocator, image: core.Image) !void {
            try unsharp.apply(alloc, testing.io, image, .{}, null, 1, 1);
        }
    };
    try testing.checkAllAllocationFailures(gpa, Run.run, .{img});
}

test "output sharpening: stronger with the strength, wider and stronger for print" {
    const low = unsharp.output(.screen, .low);
    const high = unsharp.output(.screen, .high);
    try testing.expect(low.amount < unsharp.output(.screen, .standard).amount and unsharp.output(.screen, .standard).amount < high.amount);
    try testing.expect(unsharp.output(.print, .standard).radius > unsharp.output(.screen, .standard).radius);
    try testing.expect(unsharp.output(.print, .standard).amount > unsharp.output(.screen, .standard).amount);
    // A screen's radius is still sharpened at the result's own size.
    try testing.expect(unsharp.Push.init(low, 8, 8, 1, 1, false) != null);
}
