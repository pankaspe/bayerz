const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const Mosaic = @import("../prepare.zig").Mosaic;
const xtrans = @import("../xtrans.zig");
const Cfa = raw.SensorImage.Cfa;

/// A mosaic of `w × h` sites of the picture `at`, its corner at site (px, py) of the pattern.
fn mosaicOf(gpa: std.mem.Allocator, w: u32, h: u32, px: u32, py: u32, at: *const fn (x: f32, y: f32) [3]f32) !Mosaic {
    const cfa = Cfa.xtrans.shifted(px, py);
    const samples = try gpa.alloc(f32, @as(usize, w) * h);
    for (samples, 0..) |*v, k| {
        const x: u32 = @intCast(k % w);
        const y: u32 = @intCast(k / w);
        v.* = at(@floatFromInt(x), @floatFromInt(y))[cfa.at(x, y)];
    }
    return .{ .width = w, .height = h, .samples = samples, .cfa = cfa };
}

fn flat(_: f32, _: f32) [3]f32 {
    return .{ 0.7, 0.3, 0.1 };
}

/// Grey stripes slanted across the pattern, about seven sites wide.
fn stripes(x: f32, y: f32) [3]f32 {
    const v = 0.4 + 0.3 * @sin((x * 0.8 + y * 0.45));
    return .{ v, v, v };
}

test "a flat colour comes back exactly, wherever the pattern starts, edges included" {
    const gpa = testing.allocator;
    for (0..6) |py| for (0..6) |px| {
        var m = try mosaicOf(gpa, 23, 17, @intCast(px), @intCast(py), flat);
        defer m.deinit(gpa);
        var out = try xtrans.demosaic(gpa, testing.io, m);
        defer out.deinit(gpa);
        var half = try core.Image.init(gpa, 11, 8);
        defer half.deinit(gpa);
        try xtrans.halved(gpa, testing.io, m, half);
        for ([_][]const core.Pixel{ out.pixels, half.pixels }) |pixels| for (pixels) |p| {
            const want = flat(0, 0);
            inline for (0..3) |c| try testing.expectApproxEqAbs(want[c], p[c], 1e-5);
            try testing.expectEqual(1, p[3]);
        };
    };
}

test "the recorded colour stays; grey detail comes out grey and close to what it was" {
    const gpa = testing.allocator;
    var m = try mosaicOf(gpa, 96, 90, 2, 5, stripes);
    defer m.deinit(gpa);
    var out = try xtrans.demosaic(gpa, testing.io, m);
    defer out.deinit(gpa);
    var sum: f64 = 0;
    for (out.pixels, m.samples, 0..) |p, v, k| {
        const x: u32 = @intCast(k % 96);
        const y: u32 = @intCast(k / 96);
        const own: [4]f32 = p;
        try testing.expectEqual(v, own[m.cfa.at(x, y)]);
        const want = stripes(@floatFromInt(x), @floatFromInt(y));
        inline for (0..3) |c| sum += (p[c] - want[c]) * (p[c] - want[c]);
    }
    const rms = @sqrt(sum / @as(f64, @floatFromInt(3 * out.pixels.len)));
    // Measured: see the bound; the mean of the nearest sites of a colour gives over 0.05.
    try testing.expect(rms < 0.02);
}

test "the tiles' size does not change a bit" {
    const gpa = testing.allocator;
    var m = try mosaicOf(gpa, 131, 77, 1, 4, stripes);
    defer m.deinit(gpa);
    var prng: std.Random.DefaultPrng = .init(6);
    for (m.samples) |*v| v.* += 0.05 * prng.random().floatNorm(f32);
    const table = try gpa.create(xtrans.Table);
    defer gpa.destroy(table);
    xtrans.fill(table);
    var a = try core.Image.init(gpa, m.width, m.height);
    defer a.deinit(gpa);
    var b = try core.Image.init(gpa, m.width, m.height);
    defer b.deinit(gpa);
    try xtrans.demosaicWith(64, testing.io, table, m, a);
    try xtrans.demosaicWith(23, testing.io, table, m, b);
    for (a.pixels, b.pixels) |p, q| try testing.expectEqual(p, q);
}

test "past the edge a mirrored site keeps its colour" {
    for (0..6) |phase| for (6..20) |n| {
        const cfa = Cfa.xtrans.shifted(@intCast(phase), 0);
        const m: Mosaic = .{ .width = @intCast(n), .height = 6, .samples = &.{}, .cfa = cfa };
        const p = try xtrans.Push.init(m, 0);
        var v: i32 = -9;
        while (v < @as(i32, @intCast(n)) + 9) : (v += 1) {
            const to = xtrans.fold(v, @intCast(n), p.first_x, p.span_x);
            try testing.expect(to >= 0 and to < n);
            for (0..6) |y| try testing.expectEqual(cfa.at(@intCast(@mod(v, 6)), @intCast(y)), cfa.at(@intCast(to), @intCast(y)));
        }
    };
}

test "the smallest picture; what is refused; failing allocations" {
    const gpa = testing.allocator;
    var least = try mosaicOf(gpa, 6, 6, 0, 0, flat);
    defer least.deinit(gpa);
    var out = try xtrans.demosaic(gpa, testing.io, least);
    defer out.deinit(gpa);
    try testing.expectApproxEqAbs(0.7, out.pixels[14][0], 1e-5);
    var small = least;
    small.width = 5;
    try testing.expectError(error.TooSmall, xtrans.demosaic(gpa, testing.io, small));
    var other = least;
    other.cfa = .bayer("RGGB");
    try testing.expectError(error.NotXTrans, xtrans.demosaic(gpa, testing.io, other));
    try testing.expectError(error.SizeMismatch, xtrans.halved(gpa, testing.io, least, out));
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator, m: Mosaic) !void {
            var image = try xtrans.demosaic(a, testing.io, m);
            image.deinit(a);
        }
    }.run, .{least});
}
