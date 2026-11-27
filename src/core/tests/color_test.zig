const std = @import("std");
const testing = std.testing;
const color = @import("../color.zig");
const Mat3 = @import("../Mat3.zig");
const Primaries = color.Primaries;
const Cat = color.Cat;

fn expectMatrix(want: [3][3]f64, got: Mat3, tolerance: f64) !void {
    for (want, got.rows) |wr, gr| for (wr, gr) |w, g| try testing.expectApproxEqAbs(w, g, tolerance);
}

test "the matrices of the standard spaces" {
    // IEC 61966-2-1 (four digits).
    try expectMatrix(.{ .{ 0.4124, 0.3576, 0.1805 }, .{ 0.2126, 0.7152, 0.0722 }, .{ 0.0193, 0.1192, 0.9505 } }, Primaries.srgb.rgbToXyz().?, 1e-4);
    // ITU-R BT.2020.
    try expectMatrix(.{ .{ 0.636958, 0.144617, 0.168881 }, .{ 0.262700, 0.677998, 0.059302 }, .{ 0, 0.028073, 1.060985 } }, Primaries.rec2020.rgbToXyz().?, 1e-5);
    // Display P3, the first row (Apple's, D65).
    try expectMatrix(.{ .{ 0.486571, 0.265668, 0.198217 }, .{ 0.228975, 0.691739, 0.079287 }, .{ 0, 0.045113, 1.043944 } }, Primaries.display_p3.rgbToXyz().?, 1e-5);
}

test "every space maps its RGB white to its white, and inverts" {
    inline for (.{ Primaries.srgb, Primaries.rec2020, Primaries.display_p3, Primaries.adobe_rgb, Primaries.prophoto }) |p| {
        const m = p.rgbToXyz().?;
        const w = m.apply(.{ 1, 1, 1 });
        const want = color.xyzOf(p.white, 1);
        for (w, want) |g, x| try testing.expectApproxEqAbs(x, g, 1e-12);
        try testing.expect(m.mul(p.xyzToRgb().?).approxEqual(.identity, 1e-12));
    }
}

test "degenerate primaries have no matrix" {
    // Three collinear primaries.
    const flat: Primaries = .{
        .r = .{ .x = 0.1, .y = 0.1 },
        .g = .{ .x = 0.2, .y = 0.2 },
        .b = .{ .x = 0.3, .y = 0.3 },
        .white = color.illuminant.d65,
    };
    try testing.expectEqual(@as(?Mat3, null), flat.rgbToXyz());
    // A white outside the triangle.
    var out = Primaries.srgb;
    out.white = .{ .x = 0.7, .y = 0.1 };
    try testing.expectEqual(@as(?Mat3, null), out.rgbToXyz());
    try testing.expectEqual(@as(?Mat3, null), out.xyzToRgb());
}

test "primaries are comptime constants" {
    const m = comptime Primaries.rec2020.rgbToXyz().?;
    try testing.expectApproxEqAbs(@as(f64, 0.2627), m.rows[1][0], 1e-6);
}

test "BT.709 to BT.2020 (BT.2407)" {
    const m = color.rgbToRgb(.srgb, .rec2020, .cat16).?;
    try expectMatrix(.{ .{ 0.627404, 0.329283, 0.043313 }, .{ 0.069097, 0.919540, 0.011362 }, .{ 0.016391, 0.088013, 0.895595 } }, m, 1e-5);
    // Round trip, and white stays white.
    try testing.expect(m.mul(color.rgbToRgb(.rec2020, .srgb, .cat16).?).approxEqual(.identity, 1e-12));
    for (m.apply(.{ 1, 1, 1 })) |v| try testing.expectApproxEqAbs(@as(f64, 1), v, 1e-12);
}

test "adaptation sends the source white to the destination white" {
    const d50 = color.xyzOf(color.illuminant.d50, 1);
    const d65 = color.xyzOf(color.illuminant.d65, 1);
    inline for (.{ Cat.cat16, Cat.bradford }) |cat| {
        const a = cat.adaptation(d50, d65, 1).?;
        for (a.apply(d50), d65) |g, w| try testing.expectApproxEqAbs(w, g, 1e-12);
        // Back and forth.
        try testing.expect(cat.adaptation(d65, d50, 1).?.mul(a).approxEqual(.identity, 1e-12));
        // No adaptation: nothing changes. Same white: nothing changes.
        try testing.expect(cat.adaptation(d50, d65, 0).?.approxEqual(.identity, 1e-12));
        try testing.expect(cat.adaptation(d65, d65, 1).?.approxEqual(.identity, 1e-12));
    }
    // Half the way: the white lands between, in cone space.
    const half = Cat.cat16.adaptation(d50, d65, 0.5).?;
    const full = Cat.cat16.adaptation(d50, d65, 1).?;
    const m = Cat.cat16.matrix();
    const h = m.apply(half.apply(d50));
    const f = m.apply(full.apply(d50));
    const s = m.apply(d50);
    for (h, f, s) |hi, fi, si| try testing.expectApproxEqAbs((fi + si) / 2, hi, 1e-12);
}

test "Bradford D50 to D65 (Lindbloom)" {
    const a = Cat.bradford.adaptation(color.xyzOf(color.illuminant.d50, 1), color.xyzOf(color.illuminant.d65, 1), 1).?;
    try expectMatrix(.{ .{ 0.9555766, -0.0230393, 0.0631636 }, .{ -0.0282895, 1.0099416, 0.0210077 }, .{ 0.0122982, -0.0204830, 1.3299098 } }, a, 5e-4);
}

test "a white with no cone response cannot be adapted" {
    const ok = color.xyzOf(color.illuminant.d65, 1);
    try testing.expectEqual(@as(?Mat3, null), Cat.cat16.adaptation(.{ 0, 0, 0 }, ok, 1));
    try testing.expectEqual(@as(?Mat3, null), Cat.cat16.adaptation(ok, .{ -5, 0, 0 }, 1));
}

test "Lab" {
    const white = color.xyzOf(color.illuminant.d50, 1);
    const w = color.xyzToLab(white, white);
    try testing.expectApproxEqAbs(@as(f64, 100), w.l, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0), w.a, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0), w.b, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0), color.xyzToLab(.{ 0, 0, 0 }, white).l, 1e-9);
    // 18 % grey is mid lightness.
    try testing.expectApproxEqAbs(@as(f64, 50), color.xyzToLab(.{ 0.184187 * white[0], 0.184187, 0.184187 * white[2] }, white).l, 1e-3);
    // Round trip, through the linear toe too.
    for ([_]color.Xyz{ .{ 0.5, 0.4, 0.3 }, .{ 0.001, 0.002, 0.0005 }, .{ 0.9, 1.0, 0.8 }, .{ 0.2, 0.01, 0.6 } }) |xyz| {
        const back = color.labToXyz(color.xyzToLab(xyz, white), white);
        for (xyz, back) |a, b| try testing.expectApproxEqAbs(a, b, 1e-12);
    }
}

/// Sharma, Wu and Dalal (2005), the first pairs of their test data.
const sharma = [_]struct { a: color.Lab, b: color.Lab, want: f64 }{
    .{ .a = .{ .l = 50, .a = 2.6772, .b = -79.7751 }, .b = .{ .l = 50, .a = 0, .b = -82.7485 }, .want = 2.0425 },
    .{ .a = .{ .l = 50, .a = 3.1571, .b = -77.2803 }, .b = .{ .l = 50, .a = 0, .b = -82.7485 }, .want = 2.8615 },
    .{ .a = .{ .l = 50, .a = 2.8361, .b = -74.0200 }, .b = .{ .l = 50, .a = 0, .b = -82.7485 }, .want = 3.4412 },
    .{ .a = .{ .l = 50, .a = -1.3802, .b = -84.2814 }, .b = .{ .l = 50, .a = 0, .b = -82.7485 }, .want = 1.0 },
    .{ .a = .{ .l = 50, .a = -1.1848, .b = -84.8006 }, .b = .{ .l = 50, .a = 0, .b = -82.7485 }, .want = 1.0 },
    .{ .a = .{ .l = 50, .a = -0.9009, .b = -85.5211 }, .b = .{ .l = 50, .a = 0, .b = -82.7485 }, .want = 1.0 },
    .{ .a = .{ .l = 50, .a = 0, .b = 0 }, .b = .{ .l = 50, .a = -1, .b = 2 }, .want = 2.3669 },
    .{ .a = .{ .l = 50, .a = -1, .b = 2 }, .b = .{ .l = 50, .a = 0, .b = 0 }, .want = 2.3669 },
    .{ .a = .{ .l = 50, .a = 2.49, .b = -0.001 }, .b = .{ .l = 50, .a = -2.49, .b = 0.0009 }, .want = 7.1792 },
    .{ .a = .{ .l = 50, .a = 2.49, .b = -0.001 }, .b = .{ .l = 50, .a = -2.49, .b = 0.0011 }, .want = 7.2195 },
    .{ .a = .{ .l = 50, .a = -0.001, .b = 2.49 }, .b = .{ .l = 50, .a = 0.0009, .b = -2.49 }, .want = 4.8045 },
    .{ .a = .{ .l = 50, .a = -0.001, .b = 2.49 }, .b = .{ .l = 50, .a = 0.0011, .b = -2.49 }, .want = 4.7461 },
    .{ .a = .{ .l = 50, .a = 2.5, .b = 0 }, .b = .{ .l = 50, .a = 0, .b = -2.5 }, .want = 4.3065 },
    .{ .a = .{ .l = 50, .a = 2.5, .b = 0 }, .b = .{ .l = 73, .a = 25, .b = -18 }, .want = 27.1492 },
    .{ .a = .{ .l = 50, .a = 2.5, .b = 0 }, .b = .{ .l = 61, .a = -5, .b = 29 }, .want = 22.8977 },
    .{ .a = .{ .l = 50, .a = 2.5, .b = 0 }, .b = .{ .l = 56, .a = -27, .b = -3 }, .want = 31.9030 },
    .{ .a = .{ .l = 50, .a = 2.5, .b = 0 }, .b = .{ .l = 58, .a = 24, .b = 15 }, .want = 19.4535 },
};

test "ΔE 2000 against the published test data" {
    for (sharma) |c| {
        try testing.expectApproxEqAbs(c.want, color.deltaE2000(c.a, c.b), 5e-5);
        try testing.expectApproxEqAbs(c.want, color.deltaE2000(c.b, c.a), 5e-5);
    }
}

test "ΔE 2000 of a colour with itself is zero, and grows as they part" {
    const l: color.Lab = .{ .l = 60, .a = 20, .b = -30 };
    try testing.expectEqual(@as(f64, 0), color.deltaE2000(l, l));
    try testing.expectEqual(@as(f64, 0), color.deltaE2000(.{ .l = 0, .a = 0, .b = 0 }, .{ .l = 0, .a = 0, .b = 0 }));
    var last: f64 = 0;
    for (1..10) |k| {
        const d = color.deltaE2000(l, .{ .l = 60 + @as(f64, @floatFromInt(k)), .a = 20, .b = -30 });
        try testing.expect(d > last);
        last = d;
    }
}

test "the correlated temperature of the standard illuminants" {
    try testing.expectApproxEqAbs(@as(f64, 6504), color.correlatedTemperature(color.illuminant.d65), 30);
    try testing.expectApproxEqAbs(@as(f64, 5003), color.correlatedTemperature(color.illuminant.d50), 30);
    try testing.expectApproxEqAbs(@as(f64, 2856), color.correlatedTemperature(.{ .x = 0.44757, .y = 0.40745 }), 30); // A
    try testing.expectApproxEqAbs(@as(f64, 5454), color.correlatedTemperature(color.illuminant.e), 60);
}

test "the temperature is always a number in range" {
    for ([_]color.Xy{ .{ .x = 0, .y = 0 }, .{ .x = 0.3, .y = 0.1858 }, .{ .x = 0.9, .y = 0.9 }, .{ .x = 0.1, .y = 0.8 }, .{ .x = std.math.nan(f64), .y = 0.3 } }) |c| {
        const t = color.correlatedTemperature(c);
        try testing.expect(t >= 2000 and t <= 12500);
    }
}

test "chromaticity of a tristimulus" {
    const xy = color.xyOf(color.xyzOf(color.illuminant.d65, 0.7)).?;
    try testing.expectApproxEqAbs(color.illuminant.d65.x, xy.x, 1e-12);
    try testing.expectApproxEqAbs(color.illuminant.d65.y, xy.y, 1e-12);
    try testing.expectEqual(@as(?color.Xy, null), color.xyOf(.{ 0, 0, 0 }));
}

test "uv and xy are each other's inverse" {
    for ([_]color.Xy{ color.illuminant.d65, color.illuminant.a, .{ .x = 0.2, .y = 0.5 } }) |c| {
        const back = color.xyOfUv(color.uvOf(c));
        try testing.expectApproxEqAbs(c.x, back.x, 1e-12);
        try testing.expectApproxEqAbs(c.y, back.y, 1e-12);
    }
}

test "the black body and daylight: the standard illuminants at their temperatures" {
    // Illuminant A is a black body at 2856 K.
    const a = color.uvOf(color.illuminant.a);
    const p = color.planckian(2856);
    try testing.expectApproxEqAbs(a.u, p.u, 1e-4);
    try testing.expectApproxEqAbs(a.v, p.v, 1e-4);
    for ([_]struct { f64, color.Xy }{ .{ 6504, color.illuminant.d65 }, .{ 5003, color.illuminant.d50 } }) |d| {
        const got = color.daylight(d[0]);
        try testing.expectApproxEqAbs(d[1].x, got.x, 2e-4);
        try testing.expectApproxEqAbs(d[1].y, got.y, 2e-4);
    }
}

test "temperature and tint: whites read back as they were made, D65 a little green" {
    var k: f64 = 2000;
    while (k <= 12000) : (k += 250) {
        for ([_]f64{ -150, -40, 0, 25, 150 }) |tint| {
            const tt = color.temperatureTint(color.whiteOf(k, tint));
            try testing.expectApproxEqRel(k, tt.kelvin, 1e-6);
            try testing.expectApproxEqAbs(tint, tt.tint, 1e-6);
        }
    }
    // Daylight lies above the black body (towards green), A on it; CCTs as published.
    const d65 = color.temperatureTint(color.illuminant.d65);
    try testing.expectApproxEqAbs(@as(f64, 6504), d65.kelvin, 15);
    try testing.expect(d65.tint > 5 and d65.tint < 15);
    const a = color.temperatureTint(color.illuminant.a);
    try testing.expectApproxEqAbs(@as(f64, 2856), a.kelvin, 10);
    try testing.expectApproxEqAbs(@as(f64, 0), a.tint, 1);
    // Far off the locus, or not a colour: still numbers.
    for ([_]color.Xy{ .{ .x = 0.1, .y = 0.7 }, .{ .x = 0.7, .y = 0.2 }, .{ .x = std.math.nan(f64), .y = 0.3 } }) |c| {
        const tt = color.temperatureTint(c);
        try testing.expect(tt.kelvin >= 1000 and tt.kelvin <= 15000 and std.math.isFinite(tt.tint));
    }
}
