const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const demosaic = @import("../demosaic.zig");
const Mosaic = @import("../prepare.zig").Mosaic;
const Cfa = raw.SensorImage.Cfa;
const Image = core.Image;

/// An RGB image as three planes, the truth a mosaic is made from.
const Truth = struct {
    width: u32,
    height: u32,
    rgb: [3][]f32,

    fn init(gpa: Allocator, w: u32, h: u32, comptime f: fn (f32, f32) [3]f32) !Truth {
        var t: Truth = .{ .width = w, .height = h, .rgb = undefined };
        var made: usize = 0;
        errdefer for (t.rgb[0..made]) |p| gpa.free(p);
        for (&t.rgb) |*p| {
            p.* = try gpa.alloc(f32, w * h);
            made += 1;
        }
        for (0..h) |y| for (0..w) |x| {
            const v = f(@as(f32, @floatFromInt(x)) / @as(f32, @floatFromInt(w)), @as(f32, @floatFromInt(y)) / @as(f32, @floatFromInt(h)));
            for (0..3) |k| t.rgb[k][y * w + x] = v[k];
        };
        return t;
    }

    fn deinit(t: Truth, gpa: Allocator) void {
        for (t.rgb) |p| gpa.free(p);
    }

    /// The samples a sensor with `cfa` would record.
    fn mosaic(t: Truth, gpa: Allocator, cfa: Cfa) !Mosaic {
        const samples = try gpa.alloc(f32, t.width * t.height);
        for (0..t.height) |y| for (0..t.width) |x| {
            samples[y * t.width + x] = t.rgb[cfa.at(@intCast(x), @intCast(y))][y * t.width + x];
        };
        return .{ .width = t.width, .height = t.height, .samples = samples, .cfa = cfa };
    }

    /// Mean squared error of `img` against the truth, and the largest absolute one.
    fn errors(t: Truth, img: Image) struct { mse: f64, max: f64 } {
        var sum: f64 = 0;
        var worst: f64 = 0;
        for (0..t.height) |y| for (0..t.width) |x| {
            const px: [4]f32 = img.row(@intCast(y))[x];
            for (0..3) |k| {
                const d = @as(f64, px[k]) - t.rgb[k][y * t.width + x];
                sum += d * d;
                worst = @max(worst, @abs(d));
            }
        };
        return .{ .mse = sum / @as(f64, @floatFromInt(t.width * t.height * 3)), .max = worst };
    }
};

fn psnr(mse: f64) f64 {
    return -10 * std.math.log10(@max(mse, 1e-20));
}

fn flat(_: f32, _: f32) [3]f32 {
    return .{ 0.2, 0.5, 0.8 };
}

fn ramps(x: f32, y: f32) [3]f32 {
    return .{ 0.2 + 0.5 * x, 0.3 + 0.4 * y, 0.1 + 0.3 * (x + y) / 2 };
}

/// Sharp things: a vertical and a diagonal edge, a disc, thin lines, in different colours.
fn edges(x: f32, y: f32) [3]f32 {
    var c: [3]f32 = .{ 0.15, 0.2, 0.25 };
    if (x > 0.35) c = .{ 0.8, 0.3, 0.1 };
    if (y > 0.5 + 0.4 * (x - 0.5)) c = .{ 0.1, 0.6, 0.7 };
    const dx = x - 0.7;
    const dy = y - 0.3;
    if (dx * dx + dy * dy < 0.012) c = .{ 0.9, 0.85, 0.2 };
    if (@mod(x * 40, 2) < 1 and y < 0.2) c = .{ 0.05, 0.05, 0.9 };
    if (@mod(y * 32, 2) < 1 and x < 0.2 and y > 0.6) c = .{ 0.9, 0.1, 0.1 };
    return c;
}

const patterns = [_]Cfa{ .bayer("RGGB"), .bayer("GRBG"), .bayer("GBRG"), .bayer("BGGR") };

test "a flat colour comes back exactly, in every pattern" {
    const gpa = testing.allocator;
    var t = try Truth.init(gpa, 33, 21, flat);
    defer t.deinit(gpa);
    for (patterns) |cfa| {
        var m = try t.mosaic(gpa, cfa);
        defer m.deinit(gpa);
        var img = try demosaic.rcd(gpa, testing.io, m);
        defer img.deinit(gpa);
        try testing.expect(t.errors(img).max < 1e-6);
        try testing.expectEqual(@as(f32, 1), img.row(3)[5][3]);
    }
}

test "smooth gradients are nearly exact" {
    const gpa = testing.allocator;
    var t = try Truth.init(gpa, 150, 90, ramps);
    defer t.deinit(gpa);
    for (patterns) |cfa| {
        var m = try t.mosaic(gpa, cfa);
        defer m.deinit(gpa);
        var img = try demosaic.rcd(gpa, testing.io, m);
        defer img.deinit(gpa);
        const e = t.errors(img);
        try testing.expect(e.max < 0.01);
        try testing.expect(psnr(e.mse) > 55);
    }
}

test "on edges and fine detail it beats bilinear by 10 dB, in every pattern" {
    const gpa = testing.allocator;
    var t = try Truth.init(gpa, 200, 160, edges);
    defer t.deinit(gpa);
    for (patterns) |cfa| {
        var m = try t.mosaic(gpa, cfa);
        defer m.deinit(gpa);
        var ours = try demosaic.rcd(gpa, testing.io, m);
        defer ours.deinit(gpa);
        var base = try demosaic.bilinear(gpa, testing.io, m);
        defer base.deinit(gpa);
        const a = psnr(t.errors(ours).mse);
        const b = psnr(t.errors(base).mse);
        try testing.expect(a > b + 10);
        try testing.expect(a > 35);
    }
}

fn expectSameImages(a: Image, b: Image) !void {
    try testing.expectEqual(a.width, b.width);
    for (0..a.height) |y| {
        const ra: []const [4]f32 = @ptrCast(a.row(@intCast(y)));
        const rb: []const [4]f32 = @ptrCast(b.row(@intCast(y)));
        for (ra, rb) |pa, pb| try testing.expectEqual(pa, pb);
    }
}

test "the size of a tile does not change a pixel" {
    const gpa = testing.allocator;
    // Sizes that are no multiple of any tile, so every edge and corner kind is met.
    var t = try Truth.init(gpa, 71, 53, edges);
    defer t.deinit(gpa);
    var m = try t.mosaic(gpa, .bayer("GBRG"));
    defer m.deinit(gpa);
    var whole = try Image.init(gpa, 71, 53);
    defer whole.deinit(gpa);
    try demosaic.run(128, testing.io, m, whole);
    inline for (.{ 2, 6, 8, 16, 64 }) |tile| {
        var other = try Image.init(gpa, 71, 53);
        defer other.deinit(gpa);
        try demosaic.run(tile, testing.io, m, other);
        try expectSameImages(whole, other);
    }
}

test "very small images" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 2, 2 }, .{ 3, 3 }, .{ 2, 7 }, .{ 9, 2 }, .{ 5, 4 } }) |size| {
        var t = try Truth.init(gpa, size[0], size[1], flat);
        defer t.deinit(gpa);
        var m = try t.mosaic(gpa, .bayer("BGGR"));
        defer m.deinit(gpa);
        var img = try demosaic.rcd(gpa, testing.io, m);
        defer img.deinit(gpa);
        try testing.expect(t.errors(img).max < 1e-6);
    }
}

test "what it refuses" {
    const gpa = testing.allocator;
    var t = try Truth.init(gpa, 16, 16, flat);
    defer t.deinit(gpa);
    var m = try t.mosaic(gpa, .bayer("RGGB"));
    defer m.deinit(gpa);

    var rgbg = m;
    rgbg.cfa = .{ .width = 2, .height = 2, .colors = .{ 0, 1, 2, 1 } ++ @as([60]u8, @splat(0)) };
    try testing.expectError(error.NotBayer, demosaic.rcd(gpa, testing.io, rgbg));
    var big = m;
    big.cfa = .{ .width = 6, .height = 6, .colors = @splat(1) };
    try testing.expectError(error.NotBayer, demosaic.rcd(gpa, testing.io, big));

    var thin = m;
    thin.width = 1;
    thin.height = 16;
    try testing.expectError(error.TooSmall, demosaic.rcd(gpa, testing.io, thin));

    var wrong = try Image.init(gpa, 15, 16);
    defer wrong.deinit(gpa);
    try testing.expectError(error.SizeMismatch, demosaic.rcdInto(testing.io, m, wrong));
}

fn demosaicOnce(gpa: Allocator) !void {
    var t = try Truth.init(gpa, 70, 40, edges);
    defer t.deinit(gpa);
    var m = try t.mosaic(gpa, .bayer("RGGB"));
    defer m.deinit(gpa);
    var img = try demosaic.rcd(gpa, testing.io, m);
    img.deinit(gpa);
}

test "every allocation failure is clean" {
    try testing.checkAllAllocationFailures(testing.allocator, demosaicOnce, .{});
}

test "the superpixel path: each cell is its red, the mean of its greens, its blue" {
    const gpa = testing.allocator;
    // GRBG: green, red / blue, green; and a column and a row left over.
    const samples = try gpa.dupe(f32, &.{
        0.2, 0.9, 0.4, 0.8, 0.5,
        0.1, 0.4, 0.6, 0.3, 0.7,
        0.5, 0.5, 0.5, 0.5, 0.5,
    });
    var m: Mosaic = .{ .width = 5, .height = 3, .samples = samples, .cfa = .bayer("GRBG") };
    defer m.deinit(gpa);
    var out = try Image.init(gpa, 2, 1);
    defer out.deinit(gpa);
    try demosaic.superpixel(testing.io, m, out);
    const a: [4]f32 = out.row(0)[0];
    try testing.expectApproxEqAbs(@as(f32, 0.9), a[0], 1e-7);
    try testing.expectApproxEqAbs((@as(f32, 0.2) + 0.4) / 2, a[1], 1e-7);
    try testing.expectApproxEqAbs(@as(f32, 0.1), a[2], 1e-7);
    const b: [4]f32 = out.row(0)[1];
    try testing.expectApproxEqAbs(@as(f32, 0.8), b[0], 1e-7);
    try testing.expectApproxEqAbs((@as(f32, 0.4) + 0.3) / 2, b[1], 1e-7);
    try testing.expectApproxEqAbs(@as(f32, 0.6), b[2], 1e-7);

    var wrong = try Image.init(gpa, 3, 1);
    defer wrong.deinit(gpa);
    try testing.expectError(error.SizeMismatch, demosaic.superpixel(testing.io, m, wrong));
}
