const std = @import("std");
const testing = std.testing;
const Phases = @import("../Phases.zig");

test "phases are kept in order and add up to the total" {
    var p: Phases = .start(testing.io);
    p.mark("first");
    p.mark("second");
    p.skip();
    p.mark("third");
    const l = p.list();
    try testing.expectEqual(@as(usize, 3), l.len);
    try testing.expectEqualStrings("first", l[0].name);
    try testing.expectEqualStrings("second", l[1].name);
    try testing.expectEqualStrings("third", l[2].name);
    try testing.expectEqual(l[0].ns + l[1].ns + l[2].ns, p.total());
}

test "phases past the most kept go into the rest, still in the total" {
    var p: Phases = .start(testing.io);
    for (0..Phases.max + 5) |_| p.mark("x");
    try testing.expectEqual(@as(usize, Phases.max), p.list().len);
    var sum: u64 = 0;
    for (p.list()) |e| sum += e.ns;
    try testing.expectEqual(sum + p.rest, p.total());
}
