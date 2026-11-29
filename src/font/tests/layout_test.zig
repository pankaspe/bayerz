const std = @import("std");
const testing = std.testing;
const Font = @import("../Font.zig");
const layout = @import("../layout.zig");
const build = @import("../testing.zig");

fn decodeAll(text: []const u8, out: []u21) []u21 {
    var pos: usize = 0;
    var n: usize = 0;
    while (pos < text.len) : (n += 1) out[n] = layout.decode(text, &pos);
    return out[0..n];
}

test "layout: UTF-8, every bad byte one replacement character" {
    var buf: [16]u21 = undefined;
    const cases = [_]struct { text: []const u8, want: []const u21 }{
        .{ .text = "Aé€😀", .want = &.{ 'A', 0xE9, 0x20AC, 0x1F600 } },
        .{ .text = "\xff", .want = &.{0xFFFD} },
        .{ .text = "a\xe2\x82", .want = &.{ 'a', 0xFFFD, 0xFFFD } }, // cut
        .{ .text = "\xe2\x82a", .want = &.{ 0xFFFD, 0xFFFD, 'a' } },
        .{ .text = "\xc0\xaf", .want = &.{ 0xFFFD, 0xFFFD } }, // overlong
        .{ .text = "\xed\xa0\x80", .want = &.{ 0xFFFD, 0xFFFD, 0xFFFD } }, // surrogate
        .{ .text = "\xf4\x90\x80\x80", .want = &.{ 0xFFFD, 0xFFFD, 0xFFFD, 0xFFFD } }, // past U+10FFFF
        .{ .text = "\x80b", .want = &.{ 0xFFFD, 'b' } },
    };
    for (cases) |case| try testing.expectEqualSlices(u21, case.want, decodeAll(case.text, &buf));
}

test "layout: advances and kerning" {
    const bytes = try build.sample(testing.allocator, .{});
    defer testing.allocator.free(bytes);
    const f = try Font.init(bytes);
    var r = layout.run(&f, 10, "AB é?");
    const want = [_]layout.Placed{
        .{ .glyph = 1, .x = 0, .index = 0 },
        .{ .glyph = 2, .x = 4.6, .index = 1 }, // 600 - 140 kerning
        .{ .glyph = 6, .x = 11.1, .index = 2 },
        .{ .glyph = 3, .x = 13.6, .index = 3 },
        .{ .glyph = 0, .x = 30.6, .index = 5 }, // none: the missing glyph
    };
    for (want) |w| {
        const p = r.next().?;
        try testing.expectEqual(w.glyph, p.glyph);
        try testing.expectEqual(w.index, p.index);
        try testing.expectApproxEqAbs(w.x, p.x, 1e-4);
    }
    try testing.expectEqual(null, r.next());
    try testing.expectApproxEqAbs(35.6, r.pen, 1e-4);
    try testing.expectApproxEqAbs(35.6, layout.width(&f, 10, "AB é?"), 1e-4);
    try testing.expectEqual(0, layout.width(&f, 10, ""));
}
