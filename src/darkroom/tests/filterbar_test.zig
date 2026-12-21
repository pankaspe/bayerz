const std = @import("std");
const testing = std.testing;
const io = testing.io;
const gpa = testing.allocator;
const filterbar = @import("../filterbar.zig");

test "a filter saved under a name, used again, removed; kept in the data folder" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(dir);
    {
        var st = try filterbar.State.init(gpa, io, dir);
        defer st.deinit();
        st.filter.stars = 4;
        st.filter.rejected = .no;
        st.naming = .{};
        try testing.expect(!try st.saveAs(io, "   "));
        try testing.expect(st.naming.?.problem != null);
        try testing.expect(try st.saveAs(io, " Migliori "));
        try testing.expect(try st.isUsed(gpa, 0));
        st.clear();
        try testing.expect(st.filter.empty());
        try testing.expect(!try st.isUsed(gpa, 0));
    }
    {
        var st = try filterbar.State.init(gpa, io, dir);
        defer st.deinit();
        try testing.expectEqual(@as(usize, 1), st.saved.items.items.len);
        try testing.expectEqualStrings("Migliori", st.saved.items.items[0].name);
        try st.use(0);
        try testing.expectEqual(@as(u8, 4), st.filter.stars);
        try testing.expect(try st.isUsed(gpa, 0));
        st.remove(io, 0);
    }
    var st = try filterbar.State.init(gpa, io, dir);
    defer st.deinit();
    try testing.expectEqual(@as(usize, 0), st.saved.items.items.len);
}

test "the typed words kept when a saved filter is used; the hash follows the filter" {
    var st = try filterbar.State.init(gpa, io, null);
    defer st.deinit();
    const empty = st.hash();
    _ = try st.saved.put(gpa, "Alpi", "camera=\"OM-1\" alpi");
    try st.use(0);
    try testing.expectEqualStrings("alpi", st.search.slice());
    try testing.expect(st.hash() != empty);
    // Not kept between runs without a folder: nothing written, nothing fails.
    st.remove(io, 0);
}

test "focal bars: one a length when few, shared on a log scale when many" {
    const N = @import("bz_library").filter.NumberCount;
    var buf: [filterbar.max_bars]filterbar.Bar = undefined;
    try testing.expectEqual(@as(usize, 0), filterbar.bars(&buf, &.{}).len);
    const few = [_]N{ .{ .value = 120, .count = 3 }, .{ .value = 350, .count = 0 }, .{ .value = 1000, .count = 5 } };
    const bs = filterbar.bars(&buf, &few);
    try testing.expectEqual(@as(usize, 3), bs.len);
    try testing.expectEqual(@as(u32, 350), bs[1].lo);

    // Many: 80 to 3000 mm in steps of 1 mm, each held by one photo.
    var many: [2921]N = undefined;
    for (&many, 0..) |*v, k| v.* = .{ .value = @intCast(800 + 10 * k), .count = 1 };
    const ms = filterbar.bars(&buf, &many);
    try testing.expect(ms.len <= filterbar.max_bars and ms.len > 8);
    var total: u32 = 0;
    for (ms, 0..) |b, k| {
        total += b.count;
        try testing.expect(b.lo <= b.hi);
        if (k > 0) try testing.expect(b.lo > ms[k - 1].hi);
    }
    try testing.expectEqual(@as(u32, many.len), total);
    try testing.expectEqual(@as(u32, 800), ms[0].lo);
    try testing.expectEqual(@as(u32, 30000), ms[ms.len - 1].hi);
}

test "focal bars: a range's bars and back, the ends at the edges open" {
    const bs = [_]filterbar.Bar{ .{ .lo = 120, .hi = 120, .count = 1 }, .{ .lo = 250, .hi = 300, .count = 2 }, .{ .lo = 600, .hi = 600, .count = 1 }, .{ .lo = 1000, .hi = 1000, .count = 4 } };
    try testing.expectEqual(.{ @as(usize, 0), @as(usize, 3) }, filterbar.barsOf(&bs, .{}));
    try testing.expectEqual(.{ @as(usize, 1), @as(usize, 2) }, filterbar.barsOf(&bs, .{ .min = 250, .max = 600 }));
    // A range typed between the bars: the bars it reaches.
    try testing.expectEqual(.{ @as(usize, 1), @as(usize, 2) }, filterbar.barsOf(&bs, .{ .min = 200, .max = 700 }));
    try testing.expectEqual(@as(u32, 250), filterbar.rangeOf(&bs, 1, 2).min);
    try testing.expectEqual(@as(u32, 600), filterbar.rangeOf(&bs, 1, 2).max);
    try testing.expect(filterbar.rangeOf(&bs, 0, 3).open());
    try testing.expectEqual(@as(u32, 0), filterbar.rangeOf(&bs, 0, 1).min);
    try testing.expectEqual(@as(u32, 0), filterbar.rangeOf(&bs, 2, 3).max);
    // One bar alone, both ends set.
    const one = filterbar.rangeOf(&bs, 2, 2);
    try testing.expectEqual(@as(u32, 600), one.min);
    try testing.expectEqual(@as(u32, 600), one.max);
}

test "the bar's words read on its panel in every theme: text 4.5:1, a value that would show nothing 3:1" {
    const bz_ui = @import("bz_ui");
    const contrast = bz_ui.theme.contrast;
    const over = bz_ui.theme.over;
    for ([_]bz_ui.Theme.Kind{ .light, .medium, .dark }) |kind| {
        const t: bz_ui.Theme = .of(kind);
        try testing.expect(contrast(filterbar.dim(&t), t.panel) >= 4.5);
        const behind = over(filterbar.chipFill(&t, false), t.panel);
        try testing.expect(contrast(filterbar.chipInk(&t, false), behind) >= 4.5);
        const faded = over(filterbar.chipFill(&t, true), t.panel);
        try testing.expect(contrast(filterbar.chipInk(&t, true), faded) >= 3);
        // Faded reads apart from the rest by its words, not by its background alone.
        try testing.expect(filterbar.chipInk(&t, true) != filterbar.chipInk(&t, false));
    }
}
