const std = @import("std");
const profile = @import("../profile.zig");
const Mat3 = @import("../Mat3.zig");
const color = @import("../color.zig");
const Builtin = profile.Builtin;
const Curve = profile.Curve;
const pcs_white = profile.pcs_white;
const bt2020_alpha = 1.09929682680944;
const bt2020_beta = 0.018053968510807;

const testing = std.testing;

test "built-in curves meet their specifications" {
    const srgb = Builtin.srgb.curve();
    try testing.expectApproxEqAbs(@as(f64, 0.0031308), srgb.decode(0.04045), 1e-7);
    try testing.expectApproxEqAbs(@as(f64, 1), srgb.decode(1), 1e-12);
    const romm = Builtin.prophoto.curve();
    try testing.expectApproxEqAbs(@as(f64, 1.0 / 512.0), romm.decode(1.0 / 32.0), 1e-12);
    try testing.expectApproxEqAbs(@as(f64, 1), romm.decode(1), 1e-12);
    const bt = Builtin.rec2020.curve();
    try testing.expectApproxEqAbs(bt2020_beta, bt.decode(4.5 * bt2020_beta), 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 1), bt.decode(1), 1e-12);
    try testing.expectEqual(@as(u16, 0), Builtin.adobe_rgb.curve().functionType());
    try testing.expectEqual(@as(u16, 3), srgb.functionType());
}

test "each built-in space keeps white and grey neutral" {
    for (std.enums.values(Builtin)) |b| {
        const m = b.rgb().toDevice().?;
        const white = m.apply(.{ 1, 1, 1 });
        for (white) |v| try testing.expectApproxEqAbs(@as(f64, 1), v, 2e-4);
        // The colorants add up to the connection white.
        const sum = b.rgb().colorants.apply(.{ 1, 1, 1 });
        for (sum, pcs_white) |v, w| try testing.expectApproxEqAbs(w, v, 2e-4);
    }
    // sRGB's matrix is the standard one, Rec.2020 to sRGB.
    const direct = color.rgbToRgb(.rec2020, .srgb, .bradford).?;
    try testing.expect(Builtin.srgb.rgb().toDevice().?.approxEqual(direct, 2e-4));
    try testing.expect(Builtin.rec2020.rgb().toDevice().?.approxEqual(Mat3.identity, 2e-4));
}

test "curve encode inverts decode, tables too" {
    const table = [_]u16{ 0, 1000, 8000, 30000, 65535 };
    const curves = [_]Curve{ .{ .para = Builtin.srgb.curve() }, .{ .para = Builtin.prophoto.curve() }, .{ .table = &table } };
    for (curves) |c| {
        var x: f64 = 0;
        while (x <= 1) : (x += 1.0 / 97.0) {
            try testing.expectApproxEqAbs(x, c.encode(c.decode(x)), 1e-9);
        }
    }
    try testing.expectEqual(@as(f64, 0), curves[0].encode(-1));
    try testing.expectEqual(@as(f64, 1), curves[0].encode(2));
    for ([_]Builtin{ .srgb, .rec2020, .prophoto }) |b| try testing.expect(std.mem.eql(u8, b.word(), Builtin.ofWord(b.word()).?.word()));
    try testing.expectEqual(Builtin.display_p3, Builtin.ofWord("Display-P3").?);
    try testing.expectEqual(null, Builtin.ofWord("cmyk"));
}
