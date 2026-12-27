const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const sharpen = @import("../sharpen.zig");

const gpa = testing.allocator;

/// A vertical edge from `dark` to `bright` at x = `w / 2`, blurred by a Gaussian of `sigma`,
/// with a colour so the hue can be checked; plus noise of `noise` (relative) if not 0.
fn edge(w: u32, h: u32, sigma: f32, dark: f32, bright: f32, noise: f32) !core.Image {
    var img = try core.Image.init(gpa, w, h);
    var prng = std.Random.DefaultPrng.init(3);
    for (0..h) |y| for (0..w) |x| {
        const d = (@as(f32, @floatFromInt(x)) + 0.5 - @as(f32, @floatFromInt(w / 2))) / (sigma * std.math.sqrt2);
        const t = 0.5 * (1 + erf(d));
        var v = dark + (bright - dark) * t;
        if (noise != 0) v *= 1 + noise * (prng.random().float(f32) * 2 - 1);
        img.pixels[y * w + x] = .{ 0.8 * v, v, 0.5 * v, 1 };
    };
    return img;
}

fn copyOf(img: core.Image) !core.Image {
    const out = try core.Image.init(gpa, img.width, img.height);
    @memcpy(out.pixels, img.pixels);
    return out;
}

fn erf(x: f32) f32 {
    // Abramowitz and Stegun 7.1.26: enough for a test picture.
    const t = 1 / (1 + 0.3275911 * @abs(x));
    const y = 1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * @exp(-x * x);
    return if (x < 0) -y else y;
}

fn green(img: core.Image, x: u32, y: u32) f32 {
    return img.pixels[y * img.width + x][1];
}

test "a blurred edge gets steeper, with no halo, and keeps its colour" {
    var img = try edge(64, 16, 0.8, 0.05, 0.5, 0);
    defer img.deinit(gpa);
    var before = try copyOf(img);
    defer before.deinit(gpa);
    try sharpen.apply(gpa, testing.io, img, .{ .radius = 0.8, .threshold = 0 }, null, 1, 1, 1);
    const y = 8;
    // Steeper across the edge.
    const step_before = green(before, 32, y) - green(before, 31, y);
    const step_after = green(img, 32, y) - green(img, 31, y);
    try testing.expect(step_after > step_before * 1.2);
    for (0..img.width) |x| {
        const p: [4]f32 = img.pixels[y * img.width + x];
        // Never out of the range the picture had: no halo on either side.
        try testing.expect(p[1] >= 0.05 * (1 - 1e-4) and p[1] <= 0.5 * (1 + 1e-4));
        try testing.expectApproxEqRel(@as(f32, 0.8), p[0] / p[1], 1e-5);
        try testing.expectApproxEqRel(@as(f32, 0.5), p[2] / p[1], 1e-5);
        try testing.expectEqual(@as(f32, 1), p[3]);
    }
    // Far from the edge, as it was.
    try testing.expectApproxEqRel(green(before, 2, y), green(img, 2, y), 1e-4);
    try testing.expectApproxEqRel(green(before, 61, y), green(img, 61, y), 1e-4);
}

test "a flat picture stays as it is; amount 0, or a blur too small at this size, changes nothing" {
    var flat = try core.Image.init(gpa, 20, 12);
    defer flat.deinit(gpa);
    flat.view().fill(.{ 0.2, 0.3, 0.1, 1 });
    try sharpen.apply(gpa, testing.io, flat, .{ .threshold = 0 }, null, 1, 1, 1);
    for (flat.pixels) |p| for (@as([4]f32, p)[0..3], [_]f32{ 0.2, 0.3, 0.1 }) |v, want| try testing.expectApproxEqRel(want, v, 1e-5);

    var img = try edge(40, 8, 0.8, 0.05, 0.5, 0);
    defer img.deinit(gpa);
    const copy = try gpa.dupe(core.Pixel, img.pixels);
    defer gpa.free(copy);
    try sharpen.apply(gpa, testing.io, img, .{ .amount = 0 }, null, 1, 1, 1);
    try sharpen.apply(gpa, testing.io, img, .{}, null, 0, 1, 1);
    // 0.7 px at a fifth of the size: 0.14 px.
    try sharpen.apply(gpa, testing.io, img, .{}, null, 1, 1, 0.2);
    try testing.expectEqualSlices(core.Pixel, copy, img.pixels);
    try testing.expect(sharpen.Push.init(.{}, 4, 4, 0.2, 1, 1, false) == null);
    try testing.expect(sharpen.Push.init(.{}, 4, 4, 1, 1, 1, false) != null);
}

test "the Gaussian's weights sum to one over the taps used" {
    for ([_]f32{ 0.3, 0.7, 1.0, 1.5, 3 }) |radius| {
        const p = sharpen.Push.init(.{ .radius = radius }, 8, 8, 1, 1, 1, false).?;
        try testing.expect(p.radius >= 1 and p.radius <= sharpen.max_radius);
        const w = [_]f32{ p.w0, p.w1, p.w2, p.w3, p.w4, p.w5 };
        var sum: f32 = w[0];
        for (w[1..], 1..) |v, t| {
            if (t > p.radius) try testing.expectEqual(@as(f32, 0), v) else sum += 2 * v;
            if (t > 1 and t <= p.radius) try testing.expect(v < w[t - 1]);
        }
        try testing.expectApproxEqAbs(@as(f32, 1), sum, 1e-6);
    }
}

test "the threshold keeps noise in flat areas, the edge still sharpened" {
    var img = try edge(64, 32, 0.8, 0.05, 0.5, 0.01);
    defer img.deinit(gpa);
    var before = try copyOf(img);
    defer before.deinit(gpa);
    try sharpen.apply(gpa, testing.io, img, .{ .radius = 0.8, .threshold = 2 }, null, 1, 1, 1);
    // Away from the edge (in its flat parts) nothing moved.
    for (2..30) |y| for ([_]u32{ 4, 10, 54, 60 }) |x| {
        try testing.expectEqual(green(before, x, @intCast(y)), green(img, x, @intCast(y)));
    };
    var steeper: usize = 0;
    for (2..30) |y| steeper += @intFromBool(green(img, 32, @intCast(y)) - green(img, 31, @intCast(y)) > green(before, 32, @intCast(y)) - green(before, 31, @intCast(y)));
    try testing.expect(steeper > 24);
    // Without the threshold the noise is sharpened too.
    var all = try copyOf(before);
    defer all.deinit(gpa);
    try sharpen.apply(gpa, testing.io, all, .{ .radius = 0.8, .threshold = 0 }, null, 1, 1, 1);
    var moved: usize = 0;
    for (2..30) |y| moved += @intFromBool(green(all, 6, @intCast(y)) != green(before, 6, @intCast(y)));
    try testing.expect(moved > 20);
}

test "the same at any exposure, the threshold read before it" {
    var a = try edge(48, 12, 0.7, 0.02, 0.4, 0.005);
    defer a.deinit(gpa);
    var b = try copyOf(a);
    defer b.deinit(gpa);
    for (b.pixels) |*p| p.* = core.simd.withAlpha(p.* * core.simd.splat(4), 1);
    try sharpen.apply(gpa, testing.io, a, .{}, null, 1, 1, 1);
    try sharpen.apply(gpa, testing.io, b, .{}, null, 1, 0.25, 1);
    for (a.pixels, b.pixels) |p, q| inline for (0..3) |c| try testing.expectApproxEqRel(p[c] * 4, q[c], 2e-4);
}

test "through a mask: unmasked pixels untouched, half a mask half the change" {
    var img = try edge(64, 16, 0.8, 0.05, 0.5, 0);
    defer img.deinit(gpa);
    var full = try copyOf(img);
    defer full.deinit(gpa);
    const before = try gpa.dupe(core.Pixel, img.pixels);
    defer gpa.free(before);
    const mask = try gpa.alloc(f32, img.pixels.len);
    defer gpa.free(mask);
    for (mask, 0..) |*m, i| m.* = if (i / img.width < 8) 0 else 1;
    try sharpen.apply(gpa, testing.io, img, .{ .threshold = 0 }, mask, 0.5, 1, 1);
    try sharpen.apply(gpa, testing.io, full, .{ .threshold = 0 }, null, 1, 1, 1);
    for (img.pixels, before, full.pixels, 0..) |p, b, f, i| {
        if (i / img.width < 8) {
            try testing.expectEqual(b, p);
        } else try testing.expectApproxEqAbs(b[1] + (f[1] - b[1]) * 0.5, p[1], 1e-6);
    }
}

test "pictures of one pixel, one row, one column" {
    for ([_][2]u32{ .{ 1, 1 }, .{ 9, 1 }, .{ 1, 9 }, .{ 2, 3 } }) |size| {
        var img = try core.Image.init(gpa, size[0], size[1]);
        defer img.deinit(gpa);
        for (img.pixels, 0..) |*p, i| p.* = .{ 0.1, @floatFromInt(i % 3), 0.2, 1 };
        try sharpen.apply(gpa, testing.io, img, .{ .threshold = 0 }, null, 1, 1, 1);
        for (img.pixels) |p| for (@as([4]f32, p)) |v| try testing.expect(std.math.isFinite(v) and v >= 0);
    }
}

test "black and negative pixels stay as they are" {
    var img = try core.Image.init(gpa, 8, 8);
    defer img.deinit(gpa);
    for (img.pixels, 0..) |*p, i| p.* = if (i % 2 == 0) .{ 0, 0, 0, 1 } else .{ -0.01, 0.02, -0.03, 1 };
    const before = try gpa.dupe(core.Pixel, img.pixels);
    defer gpa.free(before);
    try sharpen.apply(gpa, testing.io, img, .{ .threshold = 0 }, null, 1, 1, 1);
    for (img.pixels, before) |p, b| inline for (0..4) |c| try testing.expect(std.math.isFinite(p[c]) and (b[c] == 0 or std.math.sign(p[c]) == std.math.sign(b[c])));
}

test "a colour with next to no luminance stays as it is; the working space's own blue is sharpened" {
    // Blue columns, strong then weak; `red` below zero takes their luminance away.
    for ([_]f32{ -0.22, 0 }, [_]bool{ false, true }) |red, changes| {
        var img = try core.Image.init(gpa, 32, 8);
        defer img.deinit(gpa);
        for (img.pixels, 0..) |*p, i| {
            const v: f32 = if (i % 32 < 15) 0.5 else if (i % 32 == 15) 0.3 else 0.1;
            p.* = .{ red * v, 0, v, 1 };
        }
        const before = try gpa.dupe(core.Pixel, img.pixels);
        defer gpa.free(before);
        try sharpen.apply(gpa, testing.io, img, .{ .threshold = 0, .radius = 0.8 }, null, 1, 1, 1);
        try testing.expectEqual(changes, !std.mem.eql(u8, std.mem.sliceAsBytes(before), std.mem.sliceAsBytes(img.pixels)));
    }
}

test "failing allocations end cleanly" {
    const Run = struct {
        fn run(a: std.mem.Allocator) !void {
            var img = try core.Image.init(a, 16, 16);
            defer img.deinit(a);
            img.view().fill(.{ 0.2, 0.3, 0.1, 1 });
            try sharpen.apply(a, testing.io, img, .{}, null, 1, 1, 1);
        }
    };
    try testing.checkAllAllocationFailures(gpa, Run.run, .{});
}

/// `sharpen.apply` without tiles: every pass of `pixel` over whole planes, as the GPU runs it.
fn wholePlanes(img: core.Image, s: sharpen.Settings, mask: ?[]const f32, opacity: f32) !void {
    const n = img.pixels.len;
    const planes = try gpa.alloc(f32, 4 * n);
    defer gpa.free(planes);
    const P = struct { v: []core.Pixel };
    const F = struct { v: []f32 };
    const push = sharpen.Push.init(s, img.width, img.height, 1, 1, opacity, mask != null).?;
    const m: F = .{ .v = @constCast(mask orelse planes[0..n]) };
    for (sharpen.passes(push).slice()) |mode| {
        const p = push.with(mode);
        for (0..img.height) |y| for (0..img.width) |x| {
            sharpen.pixel(&p, P{ .v = img.pixels }, F{ .v = planes[0..n] }, F{ .v = planes[n..][0..n] }, F{ .v = planes[2 * n ..][0..n] }, F{ .v = planes[3 * n ..][0..n] }, m, @intCast(y * img.width + x), @intCast(x), @intCast(y));
        };
    }
}

test "in tiles, the same bits as whole planes: several tiles, odd sizes, every radius and iterations" {
    for ([_][2]u32{ .{ 420, 300 }, .{ 193, 40 }, .{ 40, 193 }, .{ 385, 386 } }, 0..) |size, case| {
        for ([_]f32{ 0.3, 0.7, 1.5 }) |radius| {
            const iterations: u32 = switch (case) {
                0 => 1,
                1 => 10,
                else => sharpen.max_iterations,
            };
            var a = try edge(size[0], size[1], 0.9, 0.03, 0.6, 0.02);
            defer a.deinit(gpa);
            // Edges both ways, so seams between tiles would show in rows and columns.
            for (a.pixels, 0..) |*p, i| if ((i / size[0]) % 37 < 18) {
                p.* = core.simd.withAlpha(p.* * core.simd.splat(0.5), 1);
            };
            var b = try copyOf(a);
            defer b.deinit(gpa);
            const mask = try gpa.alloc(f32, a.pixels.len);
            defer gpa.free(mask);
            for (mask, 0..) |*m, i| m.* = @as(f32, @floatFromInt(i % 7)) / 6;
            const s: sharpen.Settings = .{ .amount = 1.5, .radius = radius, .threshold = 0.5, .iterations = iterations };
            try sharpen.apply(gpa, testing.io, a, s, mask, 0.8, 1, 1);
            try wholePlanes(b, s, mask, 0.8);
            try testing.expectEqualSlices(core.Pixel, b.pixels, a.pixels);
        }
    }
}

test "more iterations undo more of the blur; out of range is held to 1 and the most" {
    var steps: [3]f32 = undefined;
    for ([_]u32{ 2, 10, 20 }, &steps) |n, *out| {
        var img = try edge(64, 8, 1.0, 0.05, 0.5, 0);
        defer img.deinit(gpa);
        try sharpen.apply(gpa, testing.io, img, .{ .radius = 1.0, .threshold = 0, .iterations = n }, null, 1, 1, 1);
        // The steepest step across the edge.
        var most: f32 = 0;
        for (1..64) |x| most = @max(most, img.pixels[4 * 64 + x][1] - img.pixels[4 * 64 + x - 1][1]);
        out.* = most;
    }
    try testing.expect(steps[0] < steps[1] and steps[1] < steps[2]);
    try testing.expectEqual(@as(u32, 1), sharpen.Push.init(.{ .iterations = 0 }, 8, 8, 1, 1, 1, false).?.iterations);
    try testing.expectEqual(@as(u32, sharpen.max_iterations), sharpen.Push.init(.{ .iterations = 99 }, 8, 8, 1, 1, 1, false).?.iterations);
}
