const std = @import("std");
const testing = std.testing;
const tags = @import("../tags.zig");
const gpa = testing.allocator;

test "what a tag may be" {
    for ([_][]const u8{ "alba", "Monte Rosa", "è", "2025", "a-b" }) |t| try testing.expect(tags.valid(t));
    for ([_][]const u8{ "", " alba", "alba ", "a,b", "a\"b", "a\\b", "a\nb", "\xff", &@as([33]u8, @splat('a')) }) |t| try testing.expect(!tags.valid(t));
    try testing.expect(tags.valid(std.mem.asBytes(&@as([32][2]u8, @splat("è".*)))));
}

test "capitals make no difference, accents do" {
    try testing.expect(tags.eql("Alba", "alba"));
    try testing.expect(tags.eql("CITTÀ", "città"));
    try testing.expect(tags.eql("ŽIŽEK", "žižek"));
    try testing.expect(tags.eql("ΑΘΗΝΑ", "αθηνα"));
    try testing.expect(tags.eql("МОСКВА Ё", "москва ё"));
    try testing.expect(!tags.eql("citta", "città"));
    try testing.expect(tags.contains("Monte Rosa", "ROSA"));
    try testing.expect(tags.contains("città", "TÀ"));
    try testing.expect(!tags.contains("alba", "albero"));
    try testing.expect(tags.contains("alba", ""));
}

test "small letters are as long as the capitals" {
    var cp: u21 = 0;
    while (cp < 0x3000) : (cp += 1) {
        var buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &buf) catch continue;
        const low = try tags.fold(gpa, buf[0..n]);
        defer gpa.free(low);
        try testing.expectEqual(@as(usize, n), low.len);
        const again = try tags.fold(gpa, low);
        defer gpa.free(again);
        try testing.expectEqualStrings(low, again);
    }
}

test "a set changed: in order, none twice, the spelling kept" {
    const a = try tags.change(gpa, "", "roccia\nAlba\nalba\ncresta", "");
    defer gpa.free(a);
    try testing.expectEqualStrings("Alba\ncresta\nroccia", a);
    try testing.expect(tags.validSet(a));
    try testing.expectEqual(@as(usize, 3), tags.count(a));
    const b = try tags.change(gpa, a, "ALBA\nneve", "CRESTA");
    defer gpa.free(b);
    try testing.expectEqualStrings("Alba\nneve\nroccia", b);
    const c = try tags.change(gpa, b, "", b);
    defer gpa.free(c);
    try testing.expectEqualStrings("", c);
    try testing.expectEqual(@as(usize, 0), tags.count(c));
    for ([_][]const u8{ "b\na", "a\nA", "a\n", "\na", "a,b" }) |bad| try testing.expect(!tags.validSet(bad));
}

test "too many tags are refused" {
    var many: std.ArrayList(u8) = .empty;
    defer many.deinit(gpa);
    for (0..200) |i| try many.print(gpa, "tag {d}\n", .{i});
    try testing.expectError(error.TooManyTags, tags.change(gpa, "", many.items, ""));
}

test "tags typed, commas between them" {
    const a = (try tags.typed(gpa, " Monte Rosa , alba,, ")).?;
    defer gpa.free(a);
    try testing.expectEqualStrings("alba\nMonte Rosa", a);
    try testing.expect(try tags.typed(gpa, &@as([40]u8, @splat('a'))) == null);
    const none = (try tags.typed(gpa, " , ")).?;
    defer gpa.free(none);
    try testing.expectEqual(@as(usize, 0), none.len);
}

fn changed(a: std.mem.Allocator, s: []const u8) !void {
    a.free(try tags.change(a, s, "neve\nroccia", "alba"));
    if (try tags.typed(a, "x, y, z")) |t| a.free(t);
}

test "allocation failures" {
    try testing.checkAllAllocationFailures(gpa, changed, .{@as([]const u8, "alba\ncresta")});
}
