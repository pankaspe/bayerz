const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const prepare = @import("../prepare.zig");
const SensorImage = raw.SensorImage;
const Rect = core.Rect;

const width = 40;
const height = 70; // more rows than a band: the work is split between threads

/// A sensor of 40 × 70 with a margin, RGGB, black levels per colour (2 × 2), row and column
/// deltas, white 1000. Samples are known functions of the position.
fn sensor(gpa: Allocator, rows: u8, columns: u8) !SensorImage {
    const pixels = try gpa.alloc(u16, width * height);
    errdefer gpa.free(pixels);
    for (pixels, 0..) |*p, i| p.* = @intCast(50 + (i % width) * 7 + (i / width) * 13 + (i * 31) % 17);
    const levels = try gpa.alloc(f32, @as(usize, rows) * columns);
    errdefer gpa.free(levels);
    for (levels, 0..) |*l, i| l.* = @floatFromInt(100 + (i * 37) % 41);
    const delta_h = try gpa.alloc(f32, width - 4);
    errdefer gpa.free(delta_h);
    for (delta_h, 0..) |*d, i| d.* = @floatFromInt(i % 5);
    const delta_v = try gpa.alloc(f32, height - 6);
    errdefer gpa.free(delta_v);
    for (delta_v, 0..) |*d, i| d.* = @as(f32, @floatFromInt(i % 3)) - 1;
    return .{
        .width = width,
        .height = height,
        .pixels = pixels,
        .cfa = .bayer("RGGB"),
        .black = .{ .rows = rows, .columns = columns, .levels = levels, .delta_h = delta_h, .delta_v = delta_v },
        .white = @splat(1000),
        .active_area = .{ .x = 3, .y = 5, .width = width - 4, .height = height - 6 },
        .crop = .{ .x = 3, .y = 5, .width = width - 4, .height = height - 6 },
    };
}

/// What a site is worth, worked out from the definition and nothing else.
fn expected(s: SensorImage, x: u32, y: u32) f32 {
    const ax = x - s.active_area.x;
    const ay = y - s.active_area.y;
    const pattern = s.black.levels[(ay % s.black.rows) * s.black.columns + ax % s.black.columns];
    const black = pattern + s.black.delta_h[ax] + s.black.delta_v[ay];
    const v: f32 = @floatFromInt(s.pixels[y * s.width + x]);
    return (v - black) / (s.white[0] - pattern);
}

test "the active area, normalised with every black level pattern, delta and the white" {
    var s = try sensor(testing.allocator, 2, 2);
    defer s.deinit(testing.allocator);
    var m = try prepare.normalize(testing.allocator, testing.io, s, s.active_area);
    defer m.deinit(testing.allocator);
    try testing.expectEqual(s.active_area.width, m.width);
    try testing.expectEqual(s.active_area.height, m.height);
    for (0..m.height) |oy| for (0..m.width) |ox| {
        const want = expected(s, s.active_area.x + @as(u32, @intCast(ox)), s.active_area.y + @as(u32, @intCast(oy)));
        try testing.expectApproxEqRel(want, m.row(@intCast(oy))[ox], 1e-6);
    };
}

test "every shape of black pattern, whole or cut, equals the definition" {
    const gpa = testing.allocator;
    // 1, 2 and 4 columns take the vector path, 3 and 5 the scalar one; areas of every width
    // and offset so each tail (less than a vector) and each phase is met.
    for ([_][2]u8{ .{ 1, 1 }, .{ 2, 2 }, .{ 1, 2 }, .{ 4, 4 }, .{ 2, 4 }, .{ 3, 3 }, .{ 2, 5 } }) |shape| {
        var s = try sensor(gpa, shape[0], shape[1]);
        defer s.deinit(gpa);
        for ([_]Rect{
            s.active_area,
            .{ .x = 4, .y = 6, .width = 16, .height = 3 },
            .{ .x = 5, .y = 7, .width = 17, .height = 40 },
            .{ .x = 6, .y = 5, .width = 1, .height = 1 },
            .{ .x = 3, .y = 5, .width = 35, .height = 64 },
        }) |area| {
            var m = try prepare.normalize(gpa, testing.io, s, area);
            defer m.deinit(gpa);
            for (0..m.height) |oy| for (0..m.width) |ox| {
                const want = expected(s, area.x + @as(u32, @intCast(ox)), area.y + @as(u32, @intCast(oy)));
                try testing.expectApproxEqRel(want, m.row(@intCast(oy))[ox], 1e-6);
            };
        }
    }
}

test "a part of the active area: the black pattern still counts from the active corner" {
    var s = try sensor(testing.allocator, 2, 2);
    defer s.deinit(testing.allocator);
    // Starts on an odd column and row, so the 2 × 2 patterns of black and of colour are both shifted.
    const area: Rect = .{ .x = 8, .y = 10, .width = 21, .height = 33 };
    var m = try prepare.normalize(testing.allocator, testing.io, s, area);
    defer m.deinit(testing.allocator);
    try testing.expectEqual(area.width, m.width);
    for (0..m.height) |oy| for (0..m.width) |ox| {
        const want = expected(s, area.x + @as(u32, @intCast(ox)), area.y + @as(u32, @intCast(oy)));
        try testing.expectApproxEqRel(want, m.row(@intCast(oy))[ox], 1e-6);
        // The mosaic's own pattern names the colour of the site it came from.
        try testing.expectEqual(s.cfa.?.at(area.x + @as(u32, @intCast(ox)), area.y + @as(u32, @intCast(oy))), m.cfa.at(@intCast(ox), @intCast(oy)));
    };
}

test "nothing is clipped: below black is negative, above white is above 1" {
    var s = try sensor(testing.allocator, 2, 2);
    defer s.deinit(testing.allocator);
    s.pixels[s.active_area.y * s.width + s.active_area.x] = 0;
    s.pixels[s.active_area.y * s.width + s.active_area.x + 1] = 1500;
    var m = try prepare.normalize(testing.allocator, testing.io, s, s.active_area);
    defer m.deinit(testing.allocator);
    try testing.expect(m.row(0)[0] < -0.1);
    try testing.expect(m.row(0)[1] > 1.4);
}

test "what it refuses" {
    const gpa = testing.allocator;
    var s = try sensor(gpa, 2, 2);
    defer s.deinit(gpa);
    try testing.expectError(error.OutOfBounds, prepare.normalize(gpa, testing.io, s, .{ .x = 0, .y = 0, .width = 5, .height = 5 })); // in the margin
    try testing.expectError(error.OutOfBounds, prepare.normalize(gpa, testing.io, s, .{ .x = 3, .y = 5, .width = 0, .height = 4 }));
    try testing.expectError(error.OutOfBounds, prepare.normalize(gpa, testing.io, s, .{ .x = 3, .y = 5, .width = width, .height = 4 }));

    // White not above a black level.
    const keep = s.white;
    s.white = @splat(110);
    try testing.expectError(error.InvalidData, prepare.normalize(gpa, testing.io, s, s.active_area));
    s.white = keep;

    // An image that is not what it says (the pixels are short).
    const full = s.pixels;
    s.pixels = s.pixels[1..];
    try testing.expectError(error.InvalidData, prepare.normalize(gpa, testing.io, s, s.active_area));
    s.pixels = full;

    // No colour filter array: linear raw.
    const cfa = s.cfa;
    s.cfa = null;
    try testing.expectError(error.NotMosaic, prepare.normalize(gpa, testing.io, s, s.active_area));
    s.cfa = cfa;
}

test "a black level of zero when the image states none" {
    const gpa = testing.allocator;
    const pixels = try gpa.dupe(u16, &.{ 0, 500, 1000, 250 });
    var s: SensorImage = .{
        .width = 2,
        .height = 2,
        .pixels = pixels,
        .cfa = .bayer("RGGB"),
        .white = @splat(1000),
        .active_area = .sized(2, 2),
        .crop = .sized(2, 2),
    };
    defer s.deinit(gpa);
    var m = try prepare.normalize(gpa, testing.io, s, s.active_area);
    defer m.deinit(gpa);
    try testing.expectEqualSlices(f32, &.{ 0, 0.5, 1, 0.25 }, m.samples);
}

fn normalizeOnce(gpa: Allocator) !void {
    var s = try sensor(gpa, 2, 2);
    defer s.deinit(gpa);
    var m = try prepare.normalize(gpa, testing.io, s, .{ .x = 4, .y = 6, .width = 20, .height = 40 });
    m.deinit(gpa);
}

test "every allocation failure is clean" {
    try testing.checkAllAllocationFailures(testing.allocator, normalizeOnce, .{});
}
