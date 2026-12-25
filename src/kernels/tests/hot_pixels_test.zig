const std = @import("std");
const testing = std.testing;
const raw = @import("bz_raw");
const prepare = @import("../prepare.zig");
const hot_pixels = @import("../hot_pixels.zig");
const Cfa = raw.SensorImage.Cfa;

/// A balanced RGGB mosaic of `w × h` sites, grey `level` with Gaussian noise of `sigma`.
fn field(gpa: std.mem.Allocator, w: u32, h: u32, level: f32, sigma: f32, seed: u64) !prepare.Mosaic {
    const samples = try gpa.alloc(f32, @as(usize, w) * h);
    var prng = std.Random.DefaultPrng.init(seed);
    for (samples) |*v| v.* = level + sigma * prng.random().floatNorm(f32);
    return .{ .width = w, .height = h, .samples = samples, .cfa = .bayer("RGGB") };
}

test "a lone hot site takes its neighbours' light; the others stay" {
    const gpa = testing.allocator;
    var m = try field(gpa, 64, 64, 0.1, 0, 1);
    defer m.deinit(gpa);
    m.samples[30 * 64 + 31] = 0.9; // a green site
    m.samples[10 * 64 + 10] = 0.5; // a red one
    m.samples[63 * 64 + 63] = 0.7; // a blue one in the corner: its neighbours mirrored
    try testing.expectEqual(3, try hot_pixels.apply(gpa, testing.io, &m, .{}));
    for (m.samples) |v| try testing.expectApproxEqAbs(@as(f32, 0.1), v, 1e-6);
}

test "X-Trans: lone hot sites of every colour go, at the edges too; an edge and a spread light stay" {
    const gpa = testing.allocator;
    for ([_]Cfa{ .xtrans, Cfa.xtrans.shifted(2, 5) }) |cfa| {
        var m = try field(gpa, 72, 66, 0.1, 0, 1);
        defer m.deinit(gpa);
        m.cfa = cfa;
        const spots = [_][2]usize{ .{ 0, 0 }, .{ 71, 65 }, .{ 30, 30 }, .{ 40, 31 }, .{ 50, 32 }, .{ 20, 43 }, .{ 11, 54 }, .{ 0, 27 } };
        for (spots) |s| m.samples[s[1] * 72 + s[0]] = 0.8;
        try testing.expectEqual(spots.len, try hot_pixels.apply(gpa, testing.io, &m, .{}));
        for (m.samples) |v| try testing.expectApproxEqAbs(@as(f32, 0.1), v, 1e-6);
        for (0..66) |y| for (40..72) |x| {
            m.samples[y * 72 + x] = 0.6;
        };
        for (0..5) |dy| for (0..5) |dx| {
            const d = @max(@abs(@as(f32, @floatFromInt(dx)) - 2), @abs(@as(f32, @floatFromInt(dy)) - 2));
            m.samples[(20 + dy) * 72 + 12 + dx] += 0.8 / (1 + 2 * d * d);
        };
        try testing.expectEqual(0, try hot_pixels.apply(gpa, testing.io, &m, .{}));
    }
}

test "noise alone is left almost untouched" {
    const gpa = testing.allocator;
    var m = try field(gpa, 256, 256, 0.2, 0.01, 2);
    defer m.deinit(gpa);
    const fixed = try hot_pixels.apply(gpa, testing.io, &m, .{});
    // Under one in ten thousand sites (the noise's rarest peaks).
    try testing.expect(fixed * 10_000 < m.samples.len);
    var six = try field(gpa, 256, 256, 0.2, 0.01, 2);
    defer six.deinit(gpa);
    six.cfa = .xtrans;
    try testing.expect(try hot_pixels.apply(gpa, testing.io, &six, .{}) * 10_000 < six.samples.len);
}

test "a point of light the lens spread over its neighbours is kept, and so is an edge" {
    const gpa = testing.allocator;
    var m = try field(gpa, 64, 64, 0.05, 0, 3);
    defer m.deinit(gpa);
    // A star: the centre bright, every site around it lit too, the same-colour ones included.
    for (0..5) |dy| for (0..5) |dx| {
        const d = @max(@abs(@as(f32, @floatFromInt(dx)) - 2), @abs(@as(f32, @floatFromInt(dy)) - 2));
        m.samples[(20 + dy) * 64 + 20 + dx] += 0.8 / (1 + 2 * d * d);
    };
    // An edge.
    for (0..64) |y| for (40..64) |x| {
        m.samples[y * 64 + x] = 0.6;
    };
    const copy = try gpa.dupe(f32, m.samples);
    defer gpa.free(copy);
    try testing.expectEqual(0, try hot_pixels.apply(gpa, testing.io, &m, .{}));
    try testing.expectEqualSlices(f32, copy, m.samples);
}

test "a lower threshold finds more; nothing to do for a threshold of 0 or a tiny picture" {
    const gpa = testing.allocator;
    var a = try field(gpa, 128, 128, 0.2, 0.01, 4);
    defer a.deinit(gpa);
    var b = try field(gpa, 128, 128, 0.2, 0.01, 4);
    defer b.deinit(gpa);
    const strict = try hot_pixels.apply(gpa, testing.io, &a, .{ .threshold = 2 });
    const loose = try hot_pixels.apply(gpa, testing.io, &b, .{ .threshold = 0.5 });
    try testing.expect(loose > strict);
    try testing.expectEqual(null, hot_pixels.Push.init(.{ .threshold = 0 }, .bayer("RGGB"), 64, 64));
    try testing.expectEqual(null, hot_pixels.Push.init(.{ .threshold = std.math.nan(f32) }, .bayer("RGGB"), 64, 64));
    try testing.expectEqual(null, hot_pixels.Push.init(.{}, .bayer("RGGB"), 4, 64));
}

test "a part fixed alone is the whole's away from its border" {
    const gpa = testing.allocator;
    var whole = try field(gpa, 96, 96, 0.2, 0.05, 5);
    defer whole.deinit(gpa);
    for (0..40) |k| whole.samples[(k * 7919) % whole.samples.len] = 0.95;
    // A part at an odd corner: the pattern shifted.
    const x0 = 13;
    const y0 = 21;
    const pw = 60;
    const ph = 55;
    var part: prepare.Mosaic = .{ .width = pw, .height = ph, .samples = try gpa.alloc(f32, pw * ph), .cfa = whole.cfa.shifted(x0, y0) };
    defer part.deinit(gpa);
    for (0..ph) |y| @memcpy(part.samples[y * pw ..][0..pw], whole.samples[(y0 + y) * 96 + x0 ..][0..pw]);
    _ = try hot_pixels.apply(gpa, testing.io, &whole, .{});
    _ = try hot_pixels.apply(gpa, testing.io, &part, .{});
    const r = hot_pixels.reach;
    for (r..ph - r) |y| for (r..pw - r) |x| {
        try testing.expectEqual(whole.samples[(y0 + y) * 96 + x0 + x], part.samples[y * pw + x]);
    };
}
