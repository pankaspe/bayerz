const std = @import("std");
const testing = std.testing;
const Font = @import("../Font.zig");
const Cache = @import("../Cache.zig");
const build = @import("../testing.zig");

test "cache: a glyph drawn once, kept, its area reported dirty" {
    const bytes = try build.sample(testing.allocator, .{});
    defer testing.allocator.free(bytes);
    const f = try Font.init(bytes);
    var c = try Cache.init(testing.allocator, 64, 64);
    defer c.deinit();
    _ = c.takeDirty();

    // The square, 100..500 × 0..700 units, at 10 px: 4 × 7 pixels, its own column 1.
    const a = try c.get(&f, 0, 1, 10, 0);
    try testing.expectEqual(Cache.Slot{ .x = 1, .y = 1, .width = 4, .height = 7, .left = 1, .top = -7 }, a);
    for (0..9) |y| for (0..6) |x| {
        const inside = x >= 1 and x <= 4 and y >= 1 and y <= 7;
        try testing.expectEqual(@as(u8, if (inside) 255 else 0), c.pixels[y * 64 + x]);
    };
    try testing.expectEqual(Cache.Rect{ .x = 0, .y = 0, .width = 6, .height = 9 }, c.takeDirty().?);
    try testing.expectEqual(null, c.takeDirty());
    try testing.expectEqual(a, try c.get(&f, 0, 1, 10, 0));
    try testing.expectEqual(null, c.takeDirty());

    // Half a pixel to the right: five columns, the outer ones half covered, on the same shelf.
    const b = try c.get(&f, 0, 1, 10, 2);
    try testing.expectEqual(Cache.Slot{ .x = 7, .y = 1, .width = 5, .height = 7, .left = 1, .top = -7 }, b);
    try testing.expectEqual(128, c.pixels[1 * 64 + 7]);
    try testing.expectEqual(255, c.pixels[1 * 64 + 8]);
    try testing.expectEqual(Cache.Rect{ .x = 6, .y = 0, .width = 7, .height = 9 }, c.takeDirty().?);
    // Another face, another size: other slots.
    try testing.expect(!std.meta.eql(a, try c.get(&f, 1, 1, 10, 0)));
    try testing.expectEqual(@as(u16, 8), (try c.get(&f, 0, 1, 11, 0)).height);
    try testing.expectEqual(0, c.bad_glyphs);
}

test "cache: empty glyphs and glyphs that cannot be drawn" {
    const bytes = try build.build(testing.allocator, .{ .glyphs = &.{ .empty, .{ .composite = &.{.{ .glyph = 1 }} }, .{ .simple = build.square } } });
    defer testing.allocator.free(bytes);
    const f = try Font.init(bytes);
    var c = try Cache.init(testing.allocator, 32, 32);
    defer c.deinit();
    _ = c.takeDirty();
    try testing.expectEqual(Cache.Slot{}, try c.get(&f, 0, 0, 12, 0)); // no outline
    try testing.expectEqual(Cache.Slot{}, try c.get(&f, 0, 1, 12, 0)); // nested in itself
    try testing.expectEqual(1, c.bad_glyphs);
    try testing.expectEqual(Cache.Slot{}, try c.get(&f, 0, 1, 12, 0));
    try testing.expectEqual(1, c.bad_glyphs); // kept: not read again
    try testing.expectEqual(Cache.Slot{}, try c.get(&f, 0, 2, 100, 0)); // 40 × 70: larger than the atlas
    try testing.expectEqual(2, c.bad_glyphs);
    try testing.expectEqual(Cache.Slot{}, try c.get(&f, 0, 2, 0, 0)); // no size
    try testing.expectEqual(null, c.takeDirty());
}

test "cache: a full atlas, emptied" {
    const bytes = try build.sample(testing.allocator, .{});
    defer testing.allocator.free(bytes);
    const f = try Font.init(bytes);
    var c = try Cache.init(testing.allocator, 32, 32);
    defer c.deinit();
    var px: f32 = 8;
    const full = while (px < 40) : (px += 1) {
        _ = c.get(&f, 0, 1, px, 0) catch |err| break err;
    } else unreachable;
    try testing.expectEqual(error.AtlasFull, full);
    c.reset();
    try testing.expectEqual(Cache.Rect{ .x = 0, .y = 0, .width = 32, .height = 32 }, c.takeDirty().?);
    for (c.pixels) |p| try testing.expectEqual(0, p);
    const s = try c.get(&f, 0, 1, px, 0);
    try testing.expectEqual(1, s.y);
}

test "cache: shelves keep glyphs of a height together" {
    const bytes = try build.sample(testing.allocator, .{});
    defer testing.allocator.free(bytes);
    const f = try Font.init(bytes);
    var c = try Cache.init(testing.allocator, 64, 64);
    defer c.deinit();
    const tall = try c.get(&f, 0, 1, 30, 0); // 21 rows
    const short = try c.get(&f, 0, 1, 10, 0); // 7 rows: a shelf of its own
    const tallish = try c.get(&f, 0, 1, 25, 0); // 18 rows: fits the tall shelf
    try testing.expectEqual(tall.y, tallish.y);
    try testing.expect(short.y > tall.y + tall.height);
}

test "cache: snapping a pen position to quarter pixels" {
    const cases = [_]struct { x: f32, pixel: i32, sub: u8 }{
        .{ .x = 0, .pixel = 0, .sub = 0 },
        .{ .x = 3.3, .pixel = 3, .sub = 1 },
        .{ .x = 2.999, .pixel = 2, .sub = 3 },
        .{ .x = -0.1, .pixel = -1, .sub = 3 },
        .{ .x = -2, .pixel = -2, .sub = 0 },
        .{ .x = 1e30, .pixel = 100_000_000, .sub = 0 },
    };
    for (cases) |case| try testing.expectEqual(Cache.Snapped{ .pixel = case.pixel, .subpixel = case.sub }, Cache.snap(case.x));
}
