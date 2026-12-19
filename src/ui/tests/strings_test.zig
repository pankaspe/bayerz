const std = @import("std");
const strings = @import("../strings.zig");

test "every word is there in every language, valid, without control characters, its template well formed" {
    for (std.enums.values(strings.Language)) |l| for (std.enums.values(strings.Str)) |s| {
        const t = strings.get(l, s);
        try std.testing.expect(t.len > 0);
        try std.testing.expect(std.unicode.utf8ValidateSlice(t));
        for (t) |c| try std.testing.expect(c >= 0x20 and c != 0x7f);
        _ = try strings.places(t);
    };
}

/// The places a template fills (bit n: `{n}`) and its escaped braces' text (`{{name}}`), so
/// that two languages can be compared.
const Shape = struct { places: u16 = 0, escaped: [4][]const u8 = @splat(""), n: usize = 0 };

fn shapeOf(t: []const u8) !Shape {
    var out: Shape = .{};
    var i: usize = 0;
    while (i < t.len) : (i += 1) {
        if (std.mem.startsWith(u8, t[i..], "{{")) {
            const close = std.mem.indexOfPos(u8, t, i + 2, "}}") orelse return error.Unclosed;
            if (out.n == out.escaped.len) return error.TooMany;
            out.escaped[out.n] = t[i .. close + 2];
            out.n += 1;
            i = close + 1;
        } else if (t[i] == '{') {
            const close = std.mem.indexOfScalarPos(u8, t, i + 1, '}') orelse return error.Unclosed;
            out.places |= @as(u16, 1) << try std.fmt.parseInt(u4, t[i + 1 .. close], 10);
            i = close;
        }
    }
    return out;
}

test "every translation fills the same places as the English and keeps its fields' names" {
    for (std.enums.values(strings.Str)) |s| {
        const en = try shapeOf(strings.get(.english, s));
        for (std.enums.values(strings.Language)) |l| {
            const other = try shapeOf(strings.get(l, s));
            if (en.places != other.places or en.n != other.n) {
                std.debug.print("{t} in {t}: \"{s}\"\n", .{ s, l, strings.get(l, s) });
                return error.TestUnexpectedResult;
            }
            for (en.escaped[0..en.n], other.escaped[0..other.n]) |a, b| try std.testing.expectEqualStrings(a, b);
        }
    }
}

test "the language a locale names" {
    const L = strings.Language;
    try std.testing.expectEqual(L.italian, L.ofLocale("it_IT.UTF-8").?);
    try std.testing.expectEqual(L.italian, L.ofLocale("it").?);
    try std.testing.expectEqual(L.italian, L.ofLocale("it_CH@euro").?);
    try std.testing.expectEqual(L.english, L.ofLocale("en_GB.UTF-8").?);
    try std.testing.expectEqual(null, L.ofLocale("C"));
    try std.testing.expectEqual(null, L.ofLocale("de_DE.UTF-8"));
    try std.testing.expectEqual(null, L.ofLocale(""));
    try std.testing.expectEqual(null, L.ofLocale("ita"));
    // LC_ALL before LC_MESSAGES before LANG; empty ones skipped.
    try std.testing.expectEqual(L.italian, L.ofEnvironment(null, null, "it_IT.UTF-8", null));
    try std.testing.expectEqual(L.english, L.ofEnvironment("en_US.UTF-8", "it_IT.UTF-8", "it_IT.UTF-8", null));
    try std.testing.expectEqual(L.italian, L.ofEnvironment("", "it_IT.UTF-8", "en_US.UTF-8", null));
    // LANGUAGE's list, unless the locale is C.
    try std.testing.expectEqual(L.italian, L.ofEnvironment(null, null, "en_US.UTF-8", "de:it:en"));
    try std.testing.expectEqual(L.english, L.ofEnvironment(null, null, "C", "it"));
    try std.testing.expectEqual(L.english, L.ofEnvironment(null, null, null, "it"));
    try std.testing.expectEqual(L.english, L.ofEnvironment(null, null, "de_DE.UTF-8", null));
    try std.testing.expectEqual(L.english, L.ofEnvironment(null, null, null, null));
    try std.testing.expectEqual(',', L.italian.decimal());
    try std.testing.expectEqual('.', L.english.decimal());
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
