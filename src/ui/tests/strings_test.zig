const std = @import("std");
const strings = @import("../strings.zig");

test "every word is there, valid, without control characters, its template well formed" {
    for (std.enums.values(strings.Str)) |s| {
        const t = strings.get(.english, s);
        try std.testing.expect(t.len > 0);
        try std.testing.expect(std.unicode.utf8ValidateSlice(t));
        for (t) |c| try std.testing.expect(c >= 0x20 and c != 0x7f);
        _ = try strings.places(t);
    }
}

test "templates fill their places, write escaped braces, refuse what is malformed" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Clicked 3 times", try strings.format(a, .english, .demo_clicked, &.{"3"}));
    try std.testing.expectEqualStrings("b a {x}", try strings.fill(a, "{1} {0} {{x}}", &.{ "a", "b" }));
    try std.testing.expectError(error.BadTemplate, strings.fill(a, "{1}", &.{"a"}));
    try std.testing.expectError(error.BadTemplate, strings.fill(a, "{0", &.{"a"}));
    try std.testing.expectError(error.BadTemplate, strings.fill(a, "x}", &.{}));
    try std.testing.expectError(error.BadTemplate, strings.fill(a, "{a}", &.{"a"}));
    try std.testing.expectEqual(2, try strings.places("{1} {0}"));
    try std.testing.expectEqual(0, try strings.places("none {{"));
}
