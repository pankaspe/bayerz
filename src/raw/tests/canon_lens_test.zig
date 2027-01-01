//! Tests of Canon's lens corrections, on fields built as each generation of cameras lays them out.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const canon_lens = @import("../canon_lens.zig");
const SensorImage = @import("../SensorImage.zig");
const Lens = SensorImage.Lens;

const max_words = 760;

/// How a version lays the field out: words before its block, the photosite's size, the counts.
const Layout = struct { version: u16, words: usize, base: usize = 0, place: usize, counts: usize, room: usize = 115 };

const layouts = [_]Layout{
    .{ .version = 0x2120, .words = 230, .place = 10, .counts = 58, .room = 23 },
    .{ .version = 0x3010, .words = 316, .place = 16, .counts = 64, .room = 23 },
    .{ .version = 0x3040, .words = 667, .place = 16, .counts = 64 },
    .{ .version = 0x3100, .words = 750, .place = 18, .counts = 66 },
    .{ .version = 0x5003, .words = 750, .base = 176, .place = 176 + 18, .counts = 176 + 67 },
};

const Values = struct {
    falloff: []const u16,
    distortion: []const u16,
    radii: []const u16,
    falloff_percent: u16 = 100,
    distortion_percent: u16 = 100,
    corrected: [2]u16 = .{ 1, 1 },
};

fn field(l: Layout, v: Values, out: *[max_words * 2]u8) []const u8 {
    var w: [max_words]u16 = @splat(0);
    w[0] = l.version;
    w[1] = @intCast(l.words * 2);
    if (l.base != 0) w[2] = @intCast(l.base * 2);
    w[l.base + 2 ..][0..2].* = v.corrected;
    const amounts = if (l.version >= 0x3000) l.place - 8 else l.place - 4;
    w[amounts] = v.falloff_percent;
    w[amounts + 1] = v.distortion_percent;
    w[l.place..][0..3].* = .{ 6000, 6000, 4000 };
    const n = v.radii.len;
    if (n == 6) {
        @memcpy(w[l.place + 3 ..][0..n], v.falloff);
        @memcpy(w[l.place + 9 ..][0..n], v.radii);
        @memcpy(w[l.place + 33 ..][0..n], v.distortion);
        @memcpy(w[l.place + 39 ..][0..n], v.radii);
    } else {
        for (w[l.counts..][0..3]) |*c| c.* = @intCast(n);
        const from = l.counts + 3;
        @memcpy(w[from..][0..n], v.falloff);
        @memcpy(w[from + l.room ..][0..n], v.radii);
        @memcpy(w[from + 2 * l.room + 69 ..][0..n], v.distortion);
        @memcpy(w[from + 2 * l.room + 92 ..][0..n], v.radii);
    }
    for (w[0..l.words], 0..) |x, k| std.mem.writeInt(u16, out[k * 2 ..][0..2], x, .little);
    return out[0 .. l.words * 2];
}

const full: canon_lens.Picture = .{ .crop = .sized(6000, 4000) };

fn read(bytes: []const u8, picture: canon_lens.Picture) Lens {
    return canon_lens.read(.{ .bytes = bytes, .endian = .little }, picture);
}

/// Where the point at `r` of the corrected picture is recorded.
fn recorded(l: Lens, r: f64) f64 {
    const d = l.distortion.?;
    const q = d[3] * r;
    const q2 = q * q;
    return q * (1 + q2 * (d[0] + q2 * (d[1] + q2 * d[2])));
}

const radii = [_]u16{ 0, 757, 1514, 2271, 3028, 3786, 4543 };
/// 1 − 0.04·r² at those radii (1 at the corner of 36 × 24 mm), the first always one.
const barrel = [_]u16{ 16384, 16358, 16279, 16148, 15965, 15729, 15440 };
const half = [_]u16{ 8191, 8027, 7536, 6717, 5570, 4096, 2300 };

test "every layout gives the same correction: a barrel undone, the borders kept" {
    var buffer: [max_words * 2]u8 = undefined;
    for (layouts) |l| {
        const lens = read(field(l, .{ .falloff = &half, .distortion = &barrel, .radii = &radii }, &buffer), full);
        // The middle of the long sides stays: 1 − 0.04·0.5547² there.
        const short = 4000.0 / std.math.hypot(6000.0, 4000.0);
        try testing.expectApproxEqAbs(short, recorded(lens, short), 1e-3);
        // A point recorded at r belongs at r / (1 − 0.04·r²), all enlarged alike.
        const scale = recorded(lens, 1e-3) / 1e-3;
        for ([_]f64{ 0.3, 0.6, 0.9 }) |r| {
            const at = recorded(lens, r);
            try testing.expectApproxEqAbs(scale * r, at / (1 - 0.04 * at * at), 5e-4);
        }
        // Half the light at the corner, none lost at the centre.
        try testing.expectApproxEqAbs(1, lens.vignetting.?[0], 1e-3);
        const edge = recorded(lens, 1);
        try testing.expect(edge < 1);
        try testing.expectApproxEqAbs(1 / (1 - 0.5 * edge * edge), lens.vignetting.?[Lens.knots - 1], 0.02);
    }
}

test "six values: the centre is as written" {
    var buffer: [max_words * 2]u8 = undefined;
    const six = [_]u16{ 0, 1136, 2271, 3218, 3786, 4095 };
    const l: Layout = .{ .version = 0x1000, .words = 58, .place = 10, .counts = 58 };
    const lens = read(field(l, .{ .falloff = &.{ 8191, 8191, 8191, 8191, 8191, 8191 }, .distortion = &.{ 16220, 16220, 16220, 16220, 16220, 16220 }, .radii = &six }, &buffer), full);
    // A mere enlargement, that filling the picture takes back.
    for ([_]f64{ 0.2, 1 }) |r| try testing.expectApproxEqAbs(r, recorded(lens, r), 1e-4);
    try testing.expectEqual(null, lens.vignetting);
}

test "a lens drawn to be corrected leaves its borders out, a small bend keeps them" {
    var buffer: [max_words * 2]u8 = undefined;
    const drawn: canon_lens.Picture = .{ .crop = full.crop, .drawn = true };
    const strong = read(field(layouts[2], .{ .falloff = &half, .distortion = &barrel, .radii = &radii }, &buffer), drawn);
    try testing.expectApproxEqAbs(1, recorded(strong, 1e-3) / 1e-3, 1e-3);
    const weak = [_]u16{ 16384, 16379, 16364, 16339, 16305, 16261, 16207 };
    const w: Values = .{ .falloff = &half, .distortion = &weak, .radii = &radii };
    try testing.expectEqual(read(field(layouts[2], w, &buffer), full), read(field(layouts[2], w, &buffer), drawn));
}

test "only what the camera did, and as much" {
    var buffer: [max_words * 2]u8 = undefined;
    const l = layouts[3];
    var v: Values = .{ .falloff = &half, .distortion = &barrel, .radii = &radii, .corrected = .{ 1, 0 }, .falloff_percent = 50 };
    const falloff = read(field(l, v, &buffer), full);
    try testing.expectEqual(null, falloff.distortion);
    // Half of what would double the light.
    try testing.expectApproxEqAbs(1.5, falloff.vignetting.?[Lens.knots - 1], 0.01);
    v = .{ .falloff = &half, .distortion = &barrel, .radii = &radii, .corrected = .{ 0, 1 }, .distortion_percent = 50 };
    const distortion = read(field(l, v, &buffer), full);
    try testing.expectEqual(null, distortion.vignetting);
    const at = recorded(distortion, 0.9);
    const scale = recorded(distortion, 1e-3) / 1e-3;
    try testing.expectApproxEqAbs(scale * 0.9, at / (1 - 0.02 * at * at), 5e-4);
    v.corrected = .{ 0, 0 };
    try testing.expect(!read(field(l, v, &buffer), full).any());
}

test "a part of the sensor, a small raw" {
    var buffer: [max_words * 2]u8 = undefined;
    const bytes = field(layouts[2], .{ .falloff = &half, .distortion = &barrel, .radii = &radii }, &buffer);
    // The middle of the sensor: less light lost at its corner.
    const part = read(bytes, .{ .crop = .{ .x = 1000, .y = 600, .width = 3000, .height = 2000 } });
    try testing.expect(part.vignetting.?[Lens.knots - 1] < 1.2);
    // Half the pixels for the whole sensor: the same picture.
    const small = read(bytes, .{ .crop = .sized(3000, 2000), .small = true });
    try testing.expectEqual(read(bytes, full), small);
}

/// A PowerShot's field: `moved` 64ths of a pixel at each of 16 radii, 480 tenths apart.
fn compact(version: u16, moved: *const [16]i32, out: *[400]u8) []const u8 {
    @memset(out, 0);
    std.mem.writeInt(u32, out[0..4], version, .little);
    const from: usize = if (version == 0x8005) 28 else 20;
    std.mem.writeInt(i32, out[from * 4 ..][0..4], 16, .little);
    std.mem.writeInt(i32, out[(from + 1) * 4 ..][0..4], 256, .little);
    for (moved, 1..) |m, k| {
        std.mem.writeInt(i32, out[(from + 2 + 2 * k) * 4 ..][0..4], @intCast(3606 * k), .little);
        std.mem.writeInt(i32, out[(from + 3 + 2 * k) * 4 ..][0..4], m, .little);
    }
    return out;
}

test "PowerShots: how far each radius moved" {
    var buffer: [400]u8 = undefined;
    // 0.05·r³ of the half diagonal, 3605.6 pixels.
    var moved: [16]i32 = undefined;
    for (&moved, 1..) |*m, k| {
        const r = @as(f64, @floatFromInt(k)) / 10;
        m.* = @intFromFloat(@round(0.05 * r * r * r * 3605.6 * 64));
    }
    for ([_]u16{ 0x8003, 0x8004, 0x8005 }) |version| {
        const lens = read(compact(version, &moved, &buffer), .{ .crop = full.crop, .drawn = true });
        for ([_]f64{ 0.2, 0.5, 1 }) |r| try testing.expectApproxEqAbs(r / (1 + 0.05 * r * r), recorded(lens, r), 1e-3);
        try testing.expectEqual(null, lens.vignetting);
    }
    // Older ones say it otherwise.
    try testing.expect(!read(compact(0x8002, &moved, &buffer), full).any());
}

/// A first PowerShot's field: whether it was corrected, and seven factors at equal steps of area.
fn firstCompact(corrected: u16, k: f64, out: *[66]u8) []const u8 {
    var w: [33]u16 = @splat(0);
    w[0..4].* = .{ 0x8001, 66, 0, corrected };
    w[7] = 9700;
    w[10..13].* = .{ 1860, 6000, 4000 };
    w[17..19].* = .{ 7, 8192 };
    for (0..7) |i| {
        const r2 = @as(f64, @floatFromInt(i)) / 6;
        w[19 + 2 * i] = @intFromFloat(@round(3605.55 * @sqrt(r2)));
        w[20 + 2 * i] = @intFromFloat(@round(8192 * (1 + k * r2)));
    }
    for (w, 0..) |x, i| std.mem.writeInt(u16, out[i * 2 ..][0..2], x, .little);
    return out;
}

test "the first PowerShots: a factor by the corrected radius" {
    var buffer: [66]u8 = undefined;
    const fixed: canon_lens.Picture = .{ .crop = full.crop, .drawn = true };
    const lens = read(firstCompact(2, -0.14, &buffer), fixed);
    for ([_]f64{ 0.2, 0.5, 0.8, 1 }) |r| try testing.expectApproxEqAbs(r * (1 - 0.14 * r * r), recorded(lens, r), 5e-4);
    try testing.expectEqual(null, lens.vignetting);
    try testing.expect(!read(firstCompact(0, -0.14, &buffer), fixed).any());
    const whole = firstCompact(2, -0.14, &buffer);
    for (0..whole.len) |n| try testing.expect(!read(whole[0..n], fixed).any());
}

test "damaged fields: cut anywhere, any word any value" {
    var buffer: [max_words * 2]u8 = undefined;
    var prng: std.Random.DefaultPrng = .init(5);
    for (layouts) |l| {
        const bytes = field(l, .{ .falloff = &half, .distortion = &barrel, .radii = &radii }, &buffer);
        var n: usize = 0;
        while (n < bytes.len) : (n += 7) std.mem.doNotOptimizeAway(read(bytes[0..n], full));
        for (0..400) |_| {
            var broken = buffer;
            for (0..3) |_| {
                const k = prng.random().uintLessThan(usize, l.words);
                const x = [_]u16{ 0, 1, 0xFFFF, prng.random().int(u16) };
                std.mem.writeInt(u16, broken[k * 2 ..][0..2], x[prng.random().uintLessThan(usize, 4)], .little);
            }
            const lens = read(broken[0 .. l.words * 2], full);
            try testing.expect(lens.valid());
        }
    }
}

fn parse(_: std.mem.Allocator, bytes: []const u8) !void {
    const tiny: canon_lens.Picture = .{ .crop = .sized(60, 40), .drawn = bytes.len % 2 == 1 };
    if (!read(bytes, full).valid() or !read(bytes, tiny).valid()) @panic("a correction out of range");
}

test "fuzz" {
    var buffer: [max_words * 2]u8 = undefined;
    var other: [400]u8 = undefined;
    var first: [66]u8 = undefined;
    const small = field(layouts[0], .{ .falloff = &half, .distortion = &barrel, .radii = &radii }, &buffer);
    try core.testing.fuzzParser(parse, &.{ small, compact(0x8003, &@splat(100), &other), firstCompact(2, -0.14, &first) });
}
