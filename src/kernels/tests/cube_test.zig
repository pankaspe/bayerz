const std = @import("std");
const core = @import("bz_core");
const cube = @import("../cube.zig");
const output = @import("../output.zig");
const lut = core.lut;
const testing = std.testing;

/// A device whose values are the connection space's XYZ as encoded: no stages at all.
const plain: lut.Output = .{ .channels = 4, .to_device = .{ .inputs = 3, .outputs = 3, .stages = &.{} }, .to_pcs = .xyz };

/// What the cube should hold for Rec. 2020 encoded `e`, black lifted to `black`.
fn exact(o: lut.Output, e: [3]f64, black: f64) lut.Values {
    const space = core.profile.Builtin.rec2020.rgb();
    var lin: [3]f64 = undefined;
    for (&lin, e, space.curves) |*l, v, c| l.* = c.decode(v);
    var xyz = space.colorants.apply(lin);
    for (&xyz, core.profile.pcs_white) |*v, w| v.* = v.* * (1 - black) + black * w;
    return o.device(xyz);
}

test "the cube holds the device's values at its points and close to them between" {
    const t = try testing.allocator.create(cube.Table);
    defer testing.allocator.destroy(t);
    try cube.build(testing.io, &plain, t);
    const view: struct { v: []const core.Pixel } = .{ .v = t };
    // White: D50's XYZ as encoded.
    const white: [4]f32 = cube.apply(.{ 1, 1, 1, 1 }, view);
    for (0..3) |c| try testing.expectApproxEqAbs(core.profile.pcs_white[c] * 32768 / 65535, white[c], 1e-5);
    try testing.expectEqual(@as(f32, 0), white[3]);
    var prng = std.Random.DefaultPrng.init(8);
    var worst: f64 = 0;
    for (0..500) |_| {
        const r = prng.random();
        const e = [3]f64{ r.float(f64), r.float(f64), r.float(f64) };
        const got: [4]f32 = cube.apply(.{ @floatCast(e[0]), @floatCast(e[1]), @floatCast(e[2]), 0 }, view);
        const want = exact(plain, e, 0);
        for (0..3) |c| worst = @max(worst, @abs(got[c] - want[c]));
    }
    // Light is not linear in encoded values: some error between the points, under 1 % of the scale.
    try testing.expect(worst < 0.01);
    const point = [3]f64{ 8.0 / 32.0, 20.0 / 32.0, 31.0 / 32.0 };
    const at: [4]f32 = cube.apply(.{ @floatCast(point[0]), @floatCast(point[1]), @floatCast(point[2]), 0 }, view);
    const want = exact(plain, point, 0);
    for (0..3) |c| try testing.expectApproxEqAbs(want[c], at[c], 1e-6);
}

test "black point compensation lifts black to the device's darkest, keeps white" {
    var o = plain;
    o.perceptual_v4 = true;
    const t = try testing.allocator.create(cube.Table);
    defer testing.allocator.destroy(t);
    try cube.build(testing.io, &o, t);
    const view: struct { v: []const core.Pixel } = .{ .v = t };
    const black: [4]f32 = cube.apply(@splat(0), view);
    for (0..3) |c| try testing.expectApproxEqAbs(lut.perceptual_black[1] * core.profile.pcs_white[c] * 32768 / 65535, black[c], 1e-6);
    const white: [4]f32 = cube.apply(@splat(1), view);
    for (0..3) |c| try testing.expectApproxEqAbs(core.profile.pcs_white[c] * 32768 / 65535, white[c], 1e-5);
}

test "an image goes through the cube band by band, as one pixel does" {
    const t = try testing.allocator.create(cube.Table);
    defer testing.allocator.destroy(t);
    try cube.build(testing.io, &plain, t);
    var image = try core.Image.init(testing.allocator, 37, 19);
    defer image.deinit(testing.allocator);
    for (image.pixels, 0..) |*p, i| {
        const f: f32 = @floatFromInt(i % 97);
        p.* = .{ f / 96, 1 - f / 96, @mod(f * 0.37, 1), 1 };
    }
    const before = try testing.allocator.dupe(core.Pixel, image.pixels);
    defer testing.allocator.free(before);
    try cube.applyImage(testing.io, image, t);
    const view: struct { v: []const core.Pixel } = .{ .v = t };
    for (image.pixels, before) |a, b| try testing.expectEqual(cube.apply(b, view), a);
}
