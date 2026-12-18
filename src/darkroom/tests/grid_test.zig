const std = @import("std");
const grid = @import("../grid.zig");
const moved = grid.moved;

test "columns: as many cells as fit, at least one" {
    try std.testing.expectEqual(@as(usize, 1), grid.columns(10, 184));
    try std.testing.expectEqual(@as(usize, 1), grid.columns(184, 184));
    try std.testing.expectEqual(@as(usize, 2), grid.columns(2 * 184 + grid.gap, 184));
    try std.testing.expectEqual(@as(usize, 5), grid.columns(1000, 184));
}

test "cell: the box at 5:4, the cell around it" {
    const c: grid.Cell = .{ .box = grid.default_box };
    try std.testing.expectEqual(@as(f32, 184), c.width());
    try std.testing.expectEqual(@as(f32, 138), c.boxHeight());
}

test "moved: nothing chosen starts at the first, End at the last" {
    try std.testing.expectEqual(@as(?usize, 0), moved(null, .right, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 0), moved(null, .down, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 9), moved(null, .end, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, null), moved(null, .a, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, null), moved(3, .right, 0, 4, 2));
}

test "moved: arrows stop at the ends" {
    // 10 cells, 4 a row: 0-3, 4-7, 8-9.
    try std.testing.expectEqual(@as(?usize, 0), moved(0, .left, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 9), moved(9, .right, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 4), moved(5, .left, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 6), moved(5, .right, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 2), moved(2, .up, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 1), moved(5, .up, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 9), moved(5, .down, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 8), moved(4, .down, 10, 4, 2));
}

test "moved: down from above a short last row goes to its last cell" {
    try std.testing.expectEqual(@as(?usize, 9), moved(6, .down, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 9), moved(7, .down, 10, 4, 2));
    // In the last row: stays.
    try std.testing.expectEqual(@as(?usize, 8), moved(8, .down, 10, 4, 2));
}

test "moved: pages keep the column" {
    // 30 cells, 3 a row, 2 rows a screen: a page is 6 cells.
    try std.testing.expectEqual(@as(?usize, 7), moved(1, .page_down, 30, 3, 2));
    try std.testing.expectEqual(@as(?usize, 1), moved(7, .page_up, 30, 3, 2));
    try std.testing.expectEqual(@as(?usize, 2), moved(5, .page_up, 30, 3, 2));
    // Past the end: the last row, same column.
    try std.testing.expectEqual(@as(?usize, 28), moved(25, .page_down, 30, 3, 2));
    // 29 cells: the last row is 27-28; column 2 is not in it, the row above's.
    try std.testing.expectEqual(@as(?usize, 26), moved(23, .page_down, 29, 3, 2));
    try std.testing.expectEqual(@as(?usize, 0), moved(9, .home, 30, 3, 2));
    try std.testing.expectEqual(@as(?usize, 29), moved(9, .end, 30, 3, 2));
}

test "moved: a choice past a shorter list starts from its last" {
    try std.testing.expectEqual(@as(?usize, 3), moved(40, .left, 5, 4, 2));
    try std.testing.expectEqual(@as(?usize, 4), moved(40, .right, 5, 4, 2));
}
