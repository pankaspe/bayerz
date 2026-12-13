const std = @import("std");
const core = @import("bz_core");
const output = @import("../output.zig");
const profile = core.profile;
const testing = std.testing;

fn worst(rgb: profile.Rgb, from: f64) !f64 {
    const table = try testing.allocator.create(output.Table);
    defer testing.allocator.destroy(table);
    try output.build(rgb, table);
    const t: struct { v: []const core.Pixel } = .{ .v = table };
    var err: f64 = 0;
    // Neutrals from deep black up, and colours in and out of the space.
    var y: f64 = from;
    while (y <= 1) : (y *= 1.07) {
        const cases = [_][3]f64{ .{ y, y, y }, .{ y, y * 0.3, y * 0.05 }, .{ y * 0.1, y, y * 0.6 }, .{ 0, 0, y } };
        for (cases) |c| {
            const got = output.encode(.{ @floatCast(c[0]), @floatCast(c[1]), @floatCast(c[2]), 1 }, t);
            const want = output.exact(rgb, c);
            const device = rgb.toDevice().?.apply(c);
            inline for (0..3) |k| {
                if (device[k] >= from or device[k] <= 0) err = @max(err, @abs(got[k] - want[k]));
            }
            try testing.expectEqual(@as(f32, 1), got[3]);
        }
    }
    return err;
}

test "the table encodes as the exact chain does, every built-in space and a table curve" {
    var most: f64 = 0;
    for (std.enums.values(profile.Builtin)) |b| most = @max(most, try worst(b.rgb(), 1.0 / 65536.0));
    try testing.expect(most <= output.max_absolute_error);
    var samples: [1024]u16 = undefined;
    for (&samples, 0..) |*s, i| s.* = @intFromFloat(@round(std.math.pow(f64, @as(f64, @floatFromInt(i)) / 1023, 2.2) * 65535));
    var rgb = profile.Builtin.adobe_rgb.rgb();
    rgb.curves = .{ .{ .table = &samples }, .{ .table = &samples }, .{ .table = &samples } };
    // A table's first steps are stairs (its own rounding to 16 bits): for a channel's light
    // below its resolution the least device value is not what a curve between samples gives.
    try testing.expect(try worst(rgb, 1.0 / 4096.0) <= output.max_table_error);
}

test "white is white, black is black, out of gamut clipped" {
    const table = try testing.allocator.create(output.Table);
    defer testing.allocator.destroy(table);
    try output.build(profile.Builtin.prophoto.rgb(), table);
    const t: struct { v: []const core.Pixel } = .{ .v = table };
    const white = output.encode(.{ 1, 1, 1, 1 }, t);
    inline for (0..3) |k| try testing.expectApproxEqAbs(@as(f32, 1), white[k], 1e-4);
    const black = output.encode(.{ 0, 0, 0, 1 }, t);
    inline for (0..3) |k| try testing.expectEqual(@as(f32, 0), black[k]);
    const far = output.encode(.{ 4, -1, 0, 1 }, t);
    inline for (0..3) |k| try testing.expect(far[k] >= 0 and far[k] <= 1);
}
