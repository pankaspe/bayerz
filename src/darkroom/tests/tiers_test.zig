const std = @import("std");
const testing = std.testing;
const tiers = @import("../tiers.zig");
const Entry = tiers.Entry;

fn run(entries: []const Entry, limits: tiers.Limits) ![]bool {
    const cold = try testing.allocator.alloc(bool, entries.len);
    tiers.demote(entries, limits, cold);
    return cold;
}

test "the most recently seen stay warm, the rest go cold" {
    const mb = 1 << 20;
    const entries = [_]Entry{
        .{ .seen = 1, .bytes = 40 * mb },
        .{ .seen = 6, .bytes = 40 * mb, .active = true },
        .{ .seen = 5, .bytes = 40 * mb },
        .{ .seen = 2, .bytes = 40 * mb },
        .{ .seen = 4, .bytes = 40 * mb },
        .{ .seen = 3, .bytes = 40 * mb },
        // Cold already: nothing to free.
        .{ .seen = 7, .bytes = 0 },
    };
    const cold = try run(&entries, .{ .warm = 3 });
    defer testing.allocator.free(cold);
    try testing.expectEqualSlices(bool, &.{ true, false, false, true, false, false, false }, cold);
}

test "the budget counts the active photo, and the warm ones within it" {
    const mb = 1 << 20;
    const entries = [_]Entry{
        .{ .seen = 3, .bytes = 100 * mb, .active = true },
        .{ .seen = 2, .bytes = 100 * mb },
        .{ .seen = 1, .bytes = 30 * mb },
    };
    // 100 + 100 is over 150: the second goes, the third (smaller) fits.
    const cold = try run(&entries, .{ .warm = 3, .budget = 150 * mb });
    defer testing.allocator.free(cold);
    try testing.expectEqualSlices(bool, &.{ false, true, false }, cold);
    // The active photo stays even past the budget.
    const alone = try run(entries[0..1], .{ .budget = 10 * mb });
    defer testing.allocator.free(alone);
    try testing.expectEqualSlices(bool, &.{false}, alone);
}

test "a pinned photo stays and takes a warm place" {
    const entries = [_]Entry{
        .{ .seen = 1, .bytes = 10, .pinned = true },
        .{ .seen = 5, .bytes = 10, .active = true },
        .{ .seen = 4, .bytes = 10 },
        .{ .seen = 3, .bytes = 10 },
    };
    const cold = try run(&entries, .{ .warm = 2 });
    defer testing.allocator.free(cold);
    try testing.expectEqualSlices(bool, &.{ false, false, false, true }, cold);
    // No warm place at all: only the active and the pinned keep theirs.
    const none = try run(&entries, .{ .warm = 0 });
    defer testing.allocator.free(none);
    try testing.expectEqualSlices(bool, &.{ false, false, true, true }, none);
}

test "no photo shown (the Library): the warm ones only" {
    const entries = [_]Entry{
        .{ .seen = 2, .bytes = 10 },
        .{ .seen = 1, .bytes = 10 },
        .{ .seen = 3, .bytes = 10 },
    };
    const cold = try run(&entries, .{ .warm = 2 });
    defer testing.allocator.free(cold);
    try testing.expectEqualSlices(bool, &.{ false, true, false }, cold);
    const empty = try run(&.{}, .{});
    defer testing.allocator.free(empty);
}

test "past the entries ranked, all but the kept go cold" {
    var entries: [tiers.max_entries + 3]Entry = @splat(.{ .seen = 1, .bytes = 1 });
    entries[tiers.max_entries + 1].active = true;
    entries[tiers.max_entries + 2].pinned = true;
    entries[0].seen = 9;
    // The pinned one takes one of the two warm places.
    const cold = try run(&entries, .{ .warm = 2 });
    defer testing.allocator.free(cold);
    try testing.expect(!cold[0]);
    for (cold[1..tiers.max_entries]) |c| try testing.expect(c);
    try testing.expect(cold[tiers.max_entries]);
    try testing.expect(!cold[tiers.max_entries + 1]);
    try testing.expect(!cold[tiers.max_entries + 2]);
}
