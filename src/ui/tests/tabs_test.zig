const std = @import("std");
const testing = std.testing;
const tabs_mod = @import("../tabs.zig");
const Tabs = tabs_mod.Tabs;
const library = tabs_mod.library;

fn keys(t: *const Tabs, out: []u64) []u64 {
    for (t.items.items, 0..) |tab, i| out[i] = tab.key;
    return out[0..t.items.items.len];
}

test "a new tab goes right after the one shown and is shown; the Library is always first" {
    var t: Tabs = .init(testing.allocator);
    defer t.deinit();
    try testing.expectEqual(library, t.active);
    try testing.expectEqual(1, t.count());
    const a = try t.add("a.ORF");
    const b = try t.add("b.ORF");
    t.activate(a);
    const c = try t.add(null);
    var buf: [8]u64 = undefined;
    try testing.expectEqualSlices(u64, &.{ a, c, b }, keys(&t, &buf));
    try testing.expectEqual(c, t.active);
    try testing.expectEqual(null, t.nameOf(c));
    try testing.expectEqualStrings("b.ORF", t.nameOf(b).?);
    try testing.expectEqual(b, t.find("b.ORF").?);
    try testing.expectEqual(null, t.find("z.ORF"));
    // An empty tab gets its file.
    try t.rename(c, "c.ORF");
    try testing.expectEqual(c, t.find("c.ORF").?);
    try testing.expectEqual(4, t.count());
    try testing.expectEqual(library, t.keyAt(0).?);
    try testing.expectEqual(b, t.keyAt(3).?);
    try testing.expectEqual(null, t.keyAt(4));
}

test "back and forward walk the tabs seen; a new choice drops the way forward" {
    var t: Tabs = .init(testing.allocator);
    defer t.deinit();
    try testing.expect(!t.canGoBack());
    const a = try t.add("a");
    const b = try t.add("b");
    try testing.expect(t.canGoBack());
    try testing.expect(t.goBack());
    try testing.expectEqual(a, t.active);
    try testing.expect(t.goBack());
    try testing.expectEqual(library, t.active);
    try testing.expect(!t.goBack());
    try testing.expect(t.canGoForward());
    try testing.expect(t.goForward());
    try testing.expectEqual(a, t.active);
    t.activate(b);
    try testing.expect(!t.canGoForward());
    // A closed tab is skipped.
    try testing.expect(t.close(a));
    try testing.expect(t.goBack());
    try testing.expectEqual(library, t.active);
}

test "closing the tab shown shows the last one seen, else a neighbour; the Library stays" {
    var t: Tabs = .init(testing.allocator);
    defer t.deinit();
    const a = try t.add("a");
    const b = try t.add("b");
    const c = try t.add("c");
    t.activate(a);
    // Seen before a: c.
    try testing.expect(t.close(a));
    try testing.expectEqual(c, t.active);
    // c's history is b, a (closed), library: b.
    try testing.expect(t.close(c));
    try testing.expectEqual(b, t.active);
    try testing.expect(!t.close(library));
    try testing.expect(!t.close(a));
    try testing.expect(t.close(b));
    try testing.expectEqual(library, t.active);
    try testing.expectEqual(1, t.count());

    // No history: the right neighbour, else the left one.
    var u: Tabs = .init(testing.allocator);
    defer u.deinit();
    const x = try u.add("x");
    const y = try u.add("y");
    const z = try u.add("z");
    u.back.len = 0;
    u.activate(y);
    u.back.len = 0;
    try testing.expect(u.close(y));
    try testing.expectEqual(z, u.active);
    u.back.len = 0;
    try testing.expect(u.close(z));
    try testing.expectEqual(x, u.active);
}

test "Ctrl+Tab's cycle goes round the ends, the Library among the tabs" {
    var t: Tabs = .init(testing.allocator);
    defer t.deinit();
    t.cycle(1);
    try testing.expectEqual(library, t.active);
    const a = try t.add("a");
    const b = try t.add("b");
    t.cycle(1);
    try testing.expectEqual(library, t.active);
    t.cycle(1);
    try testing.expectEqual(a, t.active);
    t.cycle(-1);
    t.cycle(-1);
    try testing.expectEqual(b, t.active);
    try testing.expectEqual(2, t.position());
}

test "the history keeps the newest tabs seen when it is full" {
    var t: Tabs = .init(testing.allocator);
    defer t.deinit();
    const first = try t.add("0");
    var last = first;
    for (1..tabs_mod.History.capacity + 10) |_| last = try t.add("n");
    try testing.expectEqual(tabs_mod.History.capacity, t.back.len);
    var steps: usize = 0;
    while (t.goBack()) steps += 1;
    try testing.expectEqual(tabs_mod.History.capacity, steps);
    // The oldest were forgotten: neither the Library nor the first tab is reached.
    try testing.expect(t.active != library and t.active != first);
}

test "out of memory while adding or naming a tab leaves the tabs as they were" {
    var failing: testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = 0 });
    var t: Tabs = .init(failing.allocator());
    defer t.deinit();
    try testing.expectError(error.OutOfMemory, t.add("a"));
    try testing.expectEqual(1, t.count());
    failing.fail_index = failing.alloc_index + 1;
    try testing.expectError(error.OutOfMemory, t.add("a"));
    try testing.expectEqual(1, t.count());
    failing.fail_index = std.math.maxInt(usize);
    const a = try t.add("a");
    failing.fail_index = failing.alloc_index;
    try testing.expectError(error.OutOfMemory, t.rename(a, "b"));
    try testing.expectEqualStrings("a", t.nameOf(a).?);
}

test "a tab's mark: cut on a whole character, cleared when the tab is renamed" {
    var t: Tabs = .init(testing.allocator);
    defer t.deinit();
    const k = try t.add("_C090009.ORF");
    t.setMark(k, .init("HR", "Tripod High Res"));
    const tab = t.items.items[t.indexOf(k).?];
    try testing.expectEqualStrings("HR", tab.mark.short());
    try testing.expectEqualStrings("Tripod High Res", tab.mark.long());
    // 15 ASCII bytes and a two-byte character: the character does not fit and is left out.
    const m: tabs_mod.Mark = .init("123456789012345é", "");
    try testing.expectEqualStrings("123456789012345", m.short());
    t.setMark(99, .init("X", "")); // not open: nothing
    try t.rename(k, "other.RW2");
    try testing.expectEqual(0, t.items.items[t.indexOf(k).?].mark.short_len);
}

test "a photo stepped to in the tab shown takes its place in the row" {
    var t: Tabs = .init(testing.allocator);
    defer t.deinit();
    const a = try t.add("a.ORF");
    const b = try t.add("b.ORF");
    t.activate(a);
    // The filmstrip's way: the next photo's tab made after the one shown, which then closes.
    const c = try t.add("c.ORF");
    try testing.expect(t.close(a));
    try testing.expectEqual(c, t.active);
    try testing.expectEqual(@as(?u64, c), t.keyAt(1));
    try testing.expectEqual(@as(?u64, b), t.keyAt(2));
    // Back does not lead to the tab gone.
    try testing.expect(!t.canGoBack() or t.goBack() and t.active != a);
}

test "the settings have one tab, beside the one shown; closed, the tab before comes back" {
    var t: Tabs = .init(testing.allocator);
    defer t.deinit();
    const a = try t.add("a.ORF");
    const b = try t.add("b.ORF");
    t.activate(a);
    try t.openSettings();
    const s = t.active;
    try testing.expect(t.isSettings(s) and !t.isSettings(a) and !t.isSettings(library));
    try testing.expectEqual(1, t.indexOf(s).?);
    t.activate(b);
    try t.openSettings();
    try testing.expectEqual(s, t.active);
    try testing.expectEqual(4, t.count());
    try testing.expect(t.close(s));
    try testing.expectEqual(b, t.active);
    try testing.expect(!t.isSettings(s));
}
