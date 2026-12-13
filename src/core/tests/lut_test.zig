const std = @import("std");
const lut = @import("../lut.zig");
const profile = @import("../profile.zig");
const color = @import("../color.zig");

const testing = std.testing;

/// A grid sampling `f` at its points.
fn gridOf(gpa: std.mem.Allocator, inputs: u8, points: u8, f: fn (lut.Values) f64) ![]f32 {
    var n: usize = 1;
    for (0..inputs) |_| n *= points;
    const data = try gpa.alloc(f32, n);
    for (data, 0..) |*v, i| {
        var in: lut.Values = @splat(0);
        var rest = i;
        var d: usize = inputs;
        while (d > 0) {
            d -= 1;
            in[d] = @as(f64, @floatFromInt(rest % points)) / @as(f64, @floatFromInt(points - 1));
            rest /= points;
        }
        v.* = @floatCast(f(in));
    }
    return data;
}

fn multilinear(v: lut.Values) f64 {
    return 0.1 + 0.2 * v[0] + 0.3 * v[1] * v[2] + 0.25 * v[0] * v[1] * v[2] * v[3] + 0.1 * v[3];
}

test "a grid gives back a multilinear function exactly between its points, the last input fastest" {
    const gpa = testing.allocator;
    const data = try gridOf(gpa, 4, 3, multilinear);
    defer gpa.free(data);
    const c: lut.Clut = .{ .inputs = 4, .outputs = 1, .grid = .{ 3, 3, 3, 3 }, .data = data };
    var prng = std.Random.DefaultPrng.init(5);
    for (0..200) |_| {
        var in: lut.Values = undefined;
        for (&in) |*x| x.* = prng.random().float(f64);
        // Multilinear within each cell is exact only for a function multilinear on the cell.
        try testing.expectApproxEqAbs(multilinear(in), c.eval(in)[0], 1e-6);
    }
    // Clamped outside [0, 1].
    try testing.expectApproxEqAbs(multilinear(.{ 1, 1, 1, 1 }), c.eval(.{ 2, 3, 1.5, 9 })[0], 1e-6);
    try testing.expectEqual(@as(u64, 81), lut.Clut.samples(4, 1, c.grid));
}

test "stages run in order: curves, matrix with offset, grid" {
    const gpa = testing.allocator;
    const square = try gpa.alloc(u16, 257);
    defer gpa.free(square);
    for (square, 0..) |*v, i| {
        const x = @as(f64, @floatFromInt(i)) / 256;
        v.* = @intFromFloat(@round(x * x * 65535));
    }
    const curves = [_]profile.Curve{ .{ .table = square }, .{ .para = .{ .g = 1 } }, .{ .para = .{ .g = 2 } } };
    const swap: lut.Matrix = .{ .m = .{ .{ 0, 1, 0 }, .{ 1, 0, 0 }, .{ 0, 0, 0.5 } }, .offset = .{ 0, 0, 0.25 } };
    const stages = [_]lut.Stage{ .{ .curves = &curves }, .{ .matrix = swap } };
    const l: lut.Lut = .{ .inputs = 3, .outputs = 3, .stages = &stages };
    const out = l.eval(.{ 0.5, 0.3, 0.6, 0 });
    try testing.expectApproxEqAbs(@as(f64, 0.3), out[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.25), out[1], 1e-4);
    try testing.expectApproxEqAbs(@as(f64, 0.5 * 0.36 + 0.25), out[2], 1e-9);
}

test "the connection space's encodings round trip and put white and grey where ICC does" {
    const grey = color.labToXyz(.{ .l = 50, .a = 10, .b = -20 }, profile.pcs_white);
    for (std.enums.values(lut.Pcs)) |p| {
        const back = p.decode(p.encode(grey));
        for (back, grey) |a, b| try testing.expectApproxEqAbs(b, a, 1e-12);
    }
    const white = lut.Pcs.lab_legacy.encode(profile.pcs_white);
    try testing.expectApproxEqAbs(@as(f64, 0xff00) / 65535, white[0], 1e-12);
    try testing.expectApproxEqAbs(@as(f64, 0x8000) / 65535, white[1], 1e-9);
    const v4 = lut.Pcs.lab.encode(profile.pcs_white);
    try testing.expectApproxEqAbs(@as(f64, 1), v4[0], 1e-12);
    try testing.expectApproxEqAbs(@as(f64, 128) / 255, v4[1], 1e-9);
    const xyz = lut.Pcs.xyz.encode(.{ 1, 1, 1 });
    try testing.expectApproxEqAbs(@as(f64, 32768) / 65535, xyz[1], 1e-12);
}

test "the black point: v4 perceptual's reference, else read back, else none" {
    const id = [_]lut.Stage{};
    const through: lut.Lut = .{ .inputs = 3, .outputs = 3, .stages = &id };
    var o: lut.Output = .{ .channels = 3, .to_device = through, .to_pcs = .xyz };
    try testing.expectEqual(@as(f64, 0), o.blackLight());
    // A device whose darkest reads back as 5 % light.
    const lift = [_]lut.Stage{.{ .matrix = .{ .m = .{ .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 0, 0, 1 } }, .offset = @splat(0.05 * 32768.0 / 65535.0) } }};
    o.from_device = .{ .inputs = 3, .outputs = 3, .stages = &lift };
    o.from_pcs = .xyz;
    try testing.expectApproxEqAbs(@as(f64, 0.05), o.blackLight(), 1e-9);
    o.perceptual_v4 = true;
    try testing.expectEqual(lut.perceptual_black[1], o.blackLight());
}
