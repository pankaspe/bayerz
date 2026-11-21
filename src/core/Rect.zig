//! An axis-aligned rectangle of pixels: `x`, `y` of the top-left corner, `width`, `height`.
//! Edges are computed in u64, so no operation here can overflow.

const std = @import("std");
const Rect = @This();

/// Left column.
x: u32 = 0,
/// Top row.
y: u32 = 0,
/// Width in pixels.
width: u32 = 0,
/// Height in pixels.
height: u32 = 0,

/// A rectangle at the origin.
pub fn sized(width: u32, height: u32) Rect {
    return .{ .width = width, .height = height };
}

/// One past the last column.
pub fn right(r: Rect) u64 {
    return @as(u64, r.x) + r.width;
}

/// One past the last row.
pub fn bottom(r: Rect) u64 {
    return @as(u64, r.y) + r.height;
}

/// Number of pixels.
pub fn area(r: Rect) u64 {
    return @as(u64, r.width) * r.height;
}

/// Whether the rectangle has no pixels.
pub fn isEmpty(r: Rect) bool {
    return r.width == 0 or r.height == 0;
}

/// Whether `inner` lies entirely within `r`. An empty rectangle is contained anywhere.
pub fn contains(r: Rect, inner: Rect) bool {
    if (inner.isEmpty()) return true;
    return inner.x >= r.x and inner.y >= r.y and inner.right() <= r.right() and inner.bottom() <= r.bottom();
}

/// The overlap of `a` and `b`; an empty rectangle (at `a`'s origin) when they do not overlap.
pub fn intersect(a: Rect, b: Rect) Rect {
    const x0 = @max(a.x, b.x);
    const y0 = @max(a.y, b.y);
    const x1 = @min(a.right(), b.right());
    const y1 = @min(a.bottom(), b.bottom());
    if (x1 <= x0 or y1 <= y0) return .{ .x = a.x, .y = a.y };
    // x1 - x0 <= min(a.width, b.width), so the casts cannot truncate.
    return .{ .x = x0, .y = y0, .width = @intCast(x1 - x0), .height = @intCast(y1 - y0) };
}

test "geometry" {
    const r: Rect = .{ .x = 10, .y = 20, .width = 30, .height = 40 };
    try std.testing.expectEqual(@as(u64, 40), r.right());
    try std.testing.expectEqual(@as(u64, 60), r.bottom());
    try std.testing.expectEqual(@as(u64, 1200), r.area());
    try std.testing.expect(!r.isEmpty());
    try std.testing.expect(sized(0, 5).isEmpty());
}

test "edges cannot overflow" {
    const max = std.math.maxInt(u32);
    const r: Rect = .{ .x = max, .y = max, .width = max, .height = max };
    try std.testing.expectEqual(@as(u64, 2 * @as(u64, max)), r.right());
    try std.testing.expectEqual(@as(u64, max) * max, r.area());
}

test contains {
    const outer = sized(100, 100);
    try std.testing.expect(outer.contains(.{ .x = 0, .y = 0, .width = 100, .height = 100 }));
    try std.testing.expect(outer.contains(.{ .x = 90, .y = 90, .width = 10, .height = 10 }));
    try std.testing.expect(!outer.contains(.{ .x = 90, .y = 90, .width = 11, .height = 10 }));
    try std.testing.expect(outer.contains(.{ .x = 500, .y = 500 })); // empty
}

test intersect {
    const a: Rect = .{ .x = 0, .y = 0, .width = 10, .height = 10 };
    const b: Rect = .{ .x = 5, .y = 8, .width = 10, .height = 10 };
    try std.testing.expectEqual(Rect{ .x = 5, .y = 8, .width = 5, .height = 2 }, a.intersect(b));
    try std.testing.expect(a.intersect(.{ .x = 10, .y = 0, .width = 5, .height = 5 }).isEmpty());
    try std.testing.expect(a.intersect(.{ .x = 50, .y = 50, .width = 5, .height = 5 }).isEmpty());
}
