const std = @import("std");
const testing = std.testing;
const ui = @import("../ui.zig");

test "div255 rounds every product of two bytes exactly" {
    var x: u32 = 0;
    while (x <= 255 * 255) : (x += 1) {
        const want: u32 = @intFromFloat(@floor(@as(f64, @floatFromInt(x)) / 255 + 0.5));
        try testing.expectEqual(want, ui.div255(x));
    }
}

test "over: full coverage of an opaque colour replaces, none keeps, half mixes" {
    const under: u32 = 0xff204060;
    try testing.expectEqual(@as(u32, 0xffc08040), ui.over(under, 0xffc08040, 255));
    try testing.expectEqual(under, ui.over(under, 0xffc08040, 0));
    try testing.expectEqual(under, ui.over(under, 0x00c08040, 255));
    // Half of 0x20 → 0xc0 is 0x70; the result is always opaque.
    try testing.expectEqual(@as(u32, 0xff706050), ui.over(under, 0xffc08040, 128));
    try testing.expectEqual(@as(u32, 0xff706050), ui.over(under, 0x80c08040, 255));
}

fn area(x0: f32, y0: f32, x1: f32, y1: f32, radius: f32, border: f32) f64 {
    var sum: f64 = 0;
    var y: f32 = -2;
    while (y < 70) : (y += 1) {
        var x: f32 = -2;
        while (x < 70) : (x += 1) sum += ui.rectShape(x, y, x0, y0, x1, y1, radius, border);
    }
    return sum;
}

test "rectangle coverage adds up to its area" {
    // Square corners: exact.
    try testing.expectApproxEqAbs(@as(f64, 10.25 * 7.5), area(3.5, 4.25, 13.75, 11.75, 0, 0), 1e-4);
    // Thinner than a pixel.
    try testing.expectApproxEqAbs(@as(f64, 0.25 * 20), area(10.5, 2, 10.75, 22, 0, 0), 1e-4);
    // Round corners: the square less (4 - π) r², within a fraction of a pixel per corner.
    const r: f32 = 6;
    const want = 40.0 * 30.0 - (4 - std.math.pi) * r * r;
    try testing.expectApproxEqAbs(want, area(10, 12, 50, 42, r, 0), 0.5);
    // An outline: the rectangle less its inside.
    try testing.expectApproxEqAbs(@as(f64, 40 * 30 - 36 * 26), area(10, 12, 50, 42, 0, 2), 1e-3);
}

test "line coverage: a horizontal line on a pixel's middle fills that row" {
    for (0..20) |x| {
        const fx: f32 = @floatFromInt(x + 2);
        try testing.expectEqual(@as(u32, 255), ui.quantize(ui.lineCoverage(fx, 10, 0, 10.5, 30, 10.5, 1)));
        try testing.expectEqual(@as(u32, 0), ui.quantize(ui.lineCoverage(fx, 11, 0, 10.5, 30, 10.5, 1)));
        // Half a pixel wide: a pixel wide, half as strong.
        try testing.expectApproxEqAbs(@as(f32, 0.5), ui.lineCoverage(fx, 10, 0, 10.5, 30, 10.5, 0.5), 1e-5);
    }
    // Round ends: half a width beyond the end point, nothing past it.
    try testing.expect(ui.lineCoverage(30, 10, 0, 10.5, 30, 10.5, 2) > 0.4);
    try testing.expectEqual(@as(f32, 0), ui.lineCoverage(32, 10, 0, 10.5, 30, 10.5, 2));
    // A point: a dot.
    try testing.expect(ui.lineCoverage(5, 5, 5.5, 5.5, 5.5, 5.5, 2) == 1);
}
