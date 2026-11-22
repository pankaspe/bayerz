const std = @import("std");
const testing = std.testing;
const raw = @import("bz_raw");
const prepare = @import("../prepare.zig");
const white_balance = @import("../white_balance.zig");
const Multipliers = white_balance.Multipliers;
const Cfa = raw.SensorImage.Cfa;

test "the multipliers make the as-shot neutral grey" {
    const m = Multipliers.asShot(.{ .as_shot_neutral = .{ 0.5, 1, 0.8 } }).?;
    try testing.expectEqual([3]f32{ 2, 1, 1.25 }, m.rgb);
    // The neutral itself comes out equal in all three.
    const n = [3]f32{ 0.5, 1, 0.8 };
    for (m.rgb, n) |f, v| try testing.expectApproxEqAbs(@as(f32, 1), f * v, 1e-6);
    // An ORF states 256 / level: levels 512 and 400 give 2 and 1.5625 (as multiplier).
    const orf = Multipliers.asShot(.{ .as_shot_neutral = .{ 256.0 / 512.0, 1, 256.0 / 400.0 } }).?;
    try testing.expectEqual([3]f32{ 2, 1, 1.5625 }, orf.rgb);
}

test "no multipliers without a neutral, or with one that is no colour" {
    try testing.expectEqual(@as(?Multipliers, null), Multipliers.asShot(.{}));
    try testing.expectEqual(@as(?Multipliers, null), Multipliers.asShot(.{ .as_shot_white_xy = .{ 0.31, 0.33 } }));
    try testing.expectEqual(@as(?Multipliers, null), Multipliers.asShot(.{ .as_shot_neutral = .{ 0, 1, 1 } }));
    try testing.expectEqual(@as(?Multipliers, null), Multipliers.asShot(.{ .as_shot_neutral = .{ 1, 1, std.math.inf(f64) } }));
}

fn mosaic(gpa: std.mem.Allocator, cfa: Cfa, w: u32, h: u32) !prepare.Mosaic {
    const samples = try gpa.alloc(f32, w * h);
    @memset(samples, 1);
    return .{ .width = w, .height = h, .samples = samples, .cfa = cfa };
}

test "every site gets the multiplier of its colour, whatever the pattern's phase" {
    const gpa = testing.allocator;
    const m: Multipliers = .{ .rgb = .{ 2, 1, 1.5 } };
    inline for (.{ "RGGB", "GRBG", "GBRG", "BGGR" }) |name| {
        // 33 rows: more than a band, and an odd width.
        var mo = try mosaic(gpa, .bayer(name), 17, 33);
        defer mo.deinit(gpa);
        try m.apply(testing.io, &mo);
        for (0..mo.height) |y| for (0..mo.width) |x| {
            const color = mo.cfa.at(@intCast(x), @intCast(y));
            try testing.expectEqual(m.rgb[color], mo.row(@intCast(y))[x]);
        };
    }
}

test "a pattern shifted by a cut-out balances the same sites" {
    const gpa = testing.allocator;
    var mo = try mosaic(gpa, Cfa.bayer("RGGB").shifted(1, 1), 8, 8); // BGGR from its corner
    defer mo.deinit(gpa);
    try (Multipliers{ .rgb = .{ 3, 1, 5 } }).apply(testing.io, &mo);
    try testing.expectEqual(@as(f32, 5), mo.row(0)[0]); // blue
    try testing.expectEqual(@as(f32, 1), mo.row(0)[1]);
    try testing.expectEqual(@as(f32, 3), mo.row(1)[1]); // red
}

test "colours that are not red, green or blue are left alone" {
    const gpa = testing.allocator;
    var cmyw: Cfa = .{ .width = 2, .height = 2, .colors = @splat(0) };
    cmyw.colors[0] = 3; // cyan
    cmyw.colors[1] = 1; // green
    cmyw.colors[2] = 4; // magenta
    cmyw.colors[3] = 5; // yellow
    var mo = try mosaic(gpa, cmyw, 4, 4);
    defer mo.deinit(gpa);
    try (Multipliers{ .rgb = .{ 9, 2, 9 } }).apply(testing.io, &mo);
    try testing.expectEqual(@as(f32, 1), mo.row(0)[0]);
    try testing.expectEqual(@as(f32, 2), mo.row(0)[1]);
    try testing.expectEqual(@as(f32, 1), mo.row(1)[0]);
}

test "the identity changes nothing" {
    const gpa = testing.allocator;
    var mo = try mosaic(gpa, .bayer("RGGB"), 6, 6);
    defer mo.deinit(gpa);
    try Multipliers.identity.apply(testing.io, &mo);
    for (mo.samples) |v| try testing.expectEqual(@as(f32, 1), v);
}
