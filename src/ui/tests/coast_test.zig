const std = @import("std");
const coast = @import("../coast.zig");
const testing = std.testing;
const ms = std.time.ns_per_ms;

test "track: the speed of the last stretch, by the device's clock, across its wrap" {
    var t: coast.Track = .{};
    var at: u32 = std.math.maxInt(u32) - 25;
    // Slow first, then 2 pixels a millisecond: the start is forgotten.
    for (0..20) |_| {
        t.add(at, .{ .x = 0, .y = 1 });
        at +%= 10;
    }
    for (0..12) |_| {
        t.add(at, .{ .x = 0, .y = -20 });
        at +%= 10;
    }
    const v = t.speed(at).?;
    try testing.expectApproxEqAbs(@as(f32, -2000), v.y, 0.5);
    try testing.expectEqual(@as(f32, 0), v.x);
}

test "track: one movement, slow ones, ones at one moment, or a rest before lifting leave nothing" {
    var t: coast.Track = .{};
    try testing.expectEqual(null, t.speed(0));
    t.add(100, .{ .y = 50 });
    try testing.expectEqual(null, t.speed(101));
    t.add(100, .{ .y = 50 });
    try testing.expectEqual(null, t.speed(101));
    t.add(110, .{ .y = 50 });
    try testing.expect(t.speed(115) != null);
    try testing.expectEqual(null, t.speed(300));
    t = .{};
    for (0..8) |i| t.add(@intCast(i * 10), .{ .y = 0.1 });
    try testing.expectEqual(null, t.speed(75));
}

test "track: no faster than the most, whatever came" {
    var t: coast.Track = .{};
    t.add(0, .{ .x = 1, .y = 1 });
    t.add(1, .{ .x = 3e5, .y = 4e5 });
    const v = t.speed(2).?;
    try testing.expectApproxEqRel(coast.most_speed, std.math.hypot(v.x, v.y), 1e-4);
    t = .{};
    t.add(0, .{});
    t.add(1, .{ .x = std.math.floatMax(f32) });
    t.add(2, .{ .x = std.math.floatMax(f32) });
    try testing.expectEqual(null, t.speed(3));
}

test "coast: the steps add up to the same way however they fall, and it stops" {
    var fine: coast.Coast = .{ .speed = .{ .x = 0, .y = 1000 }, .since = 5 * ms };
    var rough = fine;
    var a: f32 = 0;
    var b: f32 = 0;
    var now: u64 = 5 * ms;
    while (!fine.still(now)) {
        now += 8 * ms;
        a += fine.step(now).y;
        if (now > 5000 * ms) return error.NeverStops;
    }
    b += rough.step(100 * ms).y;
    b += rough.step(now).y;
    try testing.expectApproxEqAbs(a, b, 0.01);
    try testing.expectApproxEqAbs(@as(f32, 325), a, 5);
    // A clock before its start: nothing yet.
    var early: coast.Coast = .{ .speed = .{ .x = 0, .y = 1000 }, .since = 50 * ms };
    try testing.expectEqual(@as(f32, 0), early.step(0).y);
}
