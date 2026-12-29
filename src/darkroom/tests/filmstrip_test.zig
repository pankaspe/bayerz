const std = @import("std");
const filmstrip = @import("../filmstrip.zig");
const Thumbnails = @import("../Thumbnails.zig");
const grid = @import("../grid.zig");
const testing = std.testing;

test "the photo before or after stops at the ends" {
    try testing.expectEqual(@as(?usize, null), filmstrip.neighbour(3, 0, -1));
    try testing.expectEqual(@as(?usize, 1), filmstrip.neighbour(3, 0, 1));
    try testing.expectEqual(@as(?usize, 1), filmstrip.neighbour(3, 2, -1));
    try testing.expectEqual(@as(?usize, null), filmstrip.neighbour(3, 2, 1));
    // Not among them (or none at all): nowhere to go.
    try testing.expectEqual(@as(?usize, null), filmstrip.neighbour(3, 3, -1));
    try testing.expectEqual(@as(?usize, null), filmstrip.neighbour(0, 0, 1));
}

test "the photo shown is brought into view centred, left alone when in view" {
    try testing.expectEqual(@as(f32, 100), filmstrip.keepInView(100, 400, .{ 150, 250 }));
    // Past the right end, then before the left one: centred.
    try testing.expectEqual(@as(f32, 450), filmstrip.keepInView(100, 400, .{ 600, 700 }));
    try testing.expectEqual(@as(f32, -150), filmstrip.keepInView(100, 400, .{ 0, 100 }));
}

test "a cell keeps its photo's shape within bounds, the grid's until known" {
    const plain = filmstrip.cellWidth(null, 54);
    const four_three = filmstrip.cellWidth(.{ .kind = .camera, .edit = 0, .width = 400, .height = 300 }, 54);
    try testing.expectEqual(plain, four_three);
    try testing.expect(grid.default_aspect == 4.0 / 3.0);
    const wide = filmstrip.cellWidth(.{ .kind = .camera, .edit = 0, .width = 6000, .height = 300 }, 54);
    const tall = filmstrip.cellWidth(.{ .kind = .camera, .edit = 0, .width = 100, .height = 6000 }, 54);
    try testing.expect(tall < plain and plain < wide);
    // Clamped: a panorama no wider than 2.4 frames of height, a sliver no narrower than half.
    try testing.expectEqual(filmstrip.cellWidth(.{ .kind = .camera, .edit = 0, .width = 9000, .height = 300 }, 54), wide);
    try testing.expectEqual(filmstrip.cellWidth(.{ .kind = .camera, .edit = 0, .width = 1, .height = 9000 }, 54), tall);
    // A broken size does not divide by zero.
    try testing.expectEqual(plain, filmstrip.cellWidth(.{ .kind = .camera, .edit = 0, .width = 10, .height = 0 }, 54));
}

test "a photo found among the Library's by its absolute path" {
    var th: Thumbnails = try .init(testing.allocator, testing.io, null);
    defer th.deinit();
    try th.show(&.{ .{ .path = "/p/a.ORF" }, .{ .path = "/p/b.ORF" }, .{ .path = "/p/c.RW2" } });
    try testing.expectEqual(@as(?usize, 1), filmstrip.indexOf(&th, "/p/b.ORF"));
    try testing.expectEqual(@as(?usize, null), filmstrip.indexOf(&th, "/q/b.ORF"));
    try testing.expectEqual(@as(?usize, null), filmstrip.indexOf(&th, "b.ORF"));
}

test "a file not read yet keeps its place in the grid, none in the strip, and asks for no work" {
    var th: Thumbnails = try .init(testing.allocator, testing.io, null);
    defer th.deinit();
    try th.show(&.{ .{ .path = "/p/a.ORF" }, .{ .path = "/p/b.3FR" }, .{ .path = "/p/c.RW2" } });
    try testing.expect(th.peek(1).?.unread);
    try testing.expectEqual(@as(usize, 2), th.strip.items.len);
    try testing.expectEqual(@as(?usize, 1), filmstrip.indexOf(&th, "/p/c.RW2"));
    try th.show(&.{.{ .path = "/p/b.3FR" }});
    try testing.expectEqual(@as(usize, 0), th.strip.items.len);
    try testing.expect(!th.busy());
    // A picture that is not a RAW cannot be developed: in the grid only.
    try th.show(&.{ .{ .path = "/p/a.JPG" }, .{ .path = "/p/a.ORF" } });
    try testing.expect(!th.peek(0).?.unread);
    try testing.expectEqual(@as(usize, 1), th.strip.items.len);
    try th.show(&.{.{ .path = "/p/b.3FR" }});
    const pr = th.progress();
    try testing.expectEqual(pr.of, pr.done);
}

test "the pictures' height follows the wheel within bounds" {
    const shell = @import("bz_ui").shell;
    // A notch up makes them taller, down shorter; smooth scrolling by a share of its pixels.
    try testing.expectEqual(@as(f32, 62), filmstrip.sized(54, -1, 0));
    try testing.expectEqual(@as(f32, 46), filmstrip.sized(54, 1, 0));
    try testing.expectEqual(@as(f32, 59), filmstrip.sized(54, 0, -20));
    try testing.expectEqual(@as(f32, shell.strip_max), filmstrip.sized(195, -3, 0));
    try testing.expectEqual(@as(f32, shell.strip_min), filmstrip.sized(42, 2, 0));
    // The strip grows with its pictures; taller pictures make wider cells.
    try testing.expect(filmstrip.height(120) > filmstrip.height(54));
    try testing.expect(filmstrip.cellWidth(null, 120) > filmstrip.cellWidth(null, 54));
}
