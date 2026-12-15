const std = @import("std");
const testing = std.testing;
const text = @import("../text.zig");

test "printable: letters of any script, no controls, no invisible reordering" {
    for ("aZ09 ~!") |c| try testing.expect(text.printable(c));
    for ([_]u21{ 0xe0, 0xe8, 0xf1, 0xdf, 0x3b1, 0x416, 0x4e2d, 0x20ac, 0x1f600, 0xfffd }) |cp| try testing.expect(text.printable(cp));
    for ([_]u21{ 0, '\n', '\t', 0x1f, 0x7f, 0x85, 0x9f, 0x200b, 0x200e, 0x200f, 0x2028, 0x2029, 0x202a, 0x202e, 0x2066, 0x2069, 0xfeff, 0xfdd0, 0xfffe, 0xffff, 0x1fffe, 0x10ffff, 0xd800, 0xfff9 }) |cp| {
        try testing.expect(!text.printable(cp));
    }
}

test "printable text: valid UTF-8, nothing left out, nothing in `but`" {
    try testing.expect(text.printableText("Città è là", "\"\\"));
    try testing.expect(text.printableText("Straße — 東京", "\"\\"));
    try testing.expect(text.printableText("", ""));
    try testing.expect(!text.printableText("a\"b", "\"\\"));
    try testing.expect(!text.printableText("a\\b", "\"\\"));
    try testing.expect(text.printableText("a\"b", ""));
    // Not UTF-8: a lone continuation, a cut sequence, an overlong slash, a surrogate.
    for ([_][]const u8{ "\x80", "a\xc3", "\xc0\xaf", "\xed\xa0\x80", "\xf8\x88\x80\x80\x80" }) |s| try testing.expect(!text.printableText(s, ""));
    // A right-to-left override that would show a name backwards; a C1 control.
    try testing.expect(!text.printableText("photo\u{202e}gpj.exe", ""));
    try testing.expect(!text.printableText("a\u{85}", ""));
}

test "count, cut, before and after go by whole characters" {
    const s = "aè東😀";
    try testing.expectEqual(@as(usize, 4), text.count(s));
    try testing.expectEqualStrings("aè", text.cut(s, 3));
    try testing.expectEqualStrings("aè", text.cut(s, 4));
    try testing.expectEqualStrings("aè", text.cut(s, 5));
    try testing.expectEqualStrings("aè東", text.cut(s, 6));
    try testing.expectEqualStrings(s, text.cut(s, 99));
    try testing.expectEqualStrings("", text.cut(s, 0));
    try testing.expectEqual(@as(usize, 1), text.before(s, 3));
    try testing.expectEqual(@as(usize, 0), text.before(s, 1));
    try testing.expectEqual(@as(usize, 0), text.before(s, 0));
    try testing.expectEqual(@as(usize, 6), text.before(s, s.len));
    try testing.expectEqual(@as(usize, 3), text.after(s, 1));
    try testing.expectEqual(s.len, text.after(s, 6));
    try testing.expectEqual(s.len, text.after(s, s.len));
}
