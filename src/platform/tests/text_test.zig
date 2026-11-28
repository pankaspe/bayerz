const std = @import("std");
const core = @import("bz_core");
const platform = @import("../root.zig");
const text = platform.text;
const testing = std.testing;
const gpa = testing.allocator;
const Allocator = std.mem.Allocator;

fn joined(bytes: []const u8, out: *std.ArrayList(u8)) !usize {
    var it = text.Pieces.init(bytes);
    var count: usize = 0;
    while (it.next()) |piece| {
        try testing.expect(piece.valid());
        try out.appendSlice(gpa, piece.slice());
        count += 1;
    }
    return count;
}

test "short text is one piece" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try testing.expectEqual(@as(usize, 1), try joined("è?", &out));
    try testing.expectEqualStrings("è?", out.items);
}

test "long text splits at whole code points" {
    // 31 ASCII bytes then a 2-byte "è": the second piece starts with it.
    const input = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++ "è" ++ "z";
    var it = text.Pieces.init(input);
    const first = it.next().?;
    try testing.expectEqual(@as(u8, 31), first.len);
    try testing.expectEqualStrings("èz", it.next().?.slice());
    try testing.expect(it.next() == null);
}

test "bad sequences become U+FFFD, a byte at a time" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    const r = "\u{FFFD}";
    // A lone continuation, an overlong '/', a surrogate half, a cut sequence at the end.
    _ = try joined("a\x80b\xc0\xafc\xed\xa0\x80d\xe2\x82", &out);
    try testing.expectEqualStrings("a" ++ r ++ "b" ++ r ++ r ++ "c" ++ r ++ r ++ r ++ "d" ++ r ++ r, out.items);
}

test "control characters never become text" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try testing.expectEqual(@as(usize, 0), try joined("\x00\x08\t\n\r\x1b\x7f\u{85}", &out));
    var it = text.Pieces.init("");
    try testing.expect(it.next() == null);
}

test "a piece with a control character or bad bytes is not valid" {
    var p: text.Piece = .{};
    try testing.expect(!p.valid());
    p.len = 2;
    p.bytes[0..2].* = "a\n".*;
    try testing.expect(!p.valid());
    p.bytes[0..2].* = "\xc3\x28".*;
    try testing.expect(!p.valid());
    p.bytes[0..2].* = "é".*;
    try testing.expect(p.valid());
}

test "clipboard text keeps lines and tabs, drops the rest" {
    const out = try text.sanitizeAlloc(gpa, "a\tb\r\nc\x00\xffd");
    defer gpa.free(out);
    try testing.expectEqualStrings("a\tb\nc\u{FFFD}d", out);
}

test "clipboard text over the limit is refused, in and out" {
    const big = try gpa.alloc(u8, text.max_clipboard + 1);
    defer gpa.free(big);
    @memset(big, 'a');
    try testing.expectError(error.TooLarge, text.sanitizeAlloc(gpa, big));
    // Within the limit in, over it out: every bad byte grows to three.
    const bad = big[0 .. text.max_clipboard / 2];
    @memset(bad, 0xff);
    try testing.expectError(error.TooLarge, text.sanitizeAlloc(gpa, bad));
}

test "own text must be valid UTF-8" {
    try text.checkOwn("Bayerz — ✓");
    try testing.expectError(error.InvalidText, text.checkOwn("\xff"));
}

fn sanitizeOne(a: Allocator, bytes: []const u8) !void {
    const out = try text.sanitizeAlloc(a, bytes);
    a.free(out);
}

test "clipboard sanitising survives every allocation failure" {
    try core.testing.expectAllocationFailureSafe(sanitizeOne, "a\tb\r\nc\x00\xffd é ✓ \xed\xa0\x80");
}

/// Pieces and the clipboard's sanitiser agree on any input (the clipboard keeps lines).
fn fuzzOne(a: Allocator, bytes: []const u8) !void {
    const whole = try text.sanitizeAlloc(a, bytes);
    defer a.free(whole);
    var expected: std.ArrayList(u8) = .empty;
    defer expected.deinit(a);
    for (whole) |c| if (c != '\n' and c != '\t') try expected.append(a, c);
    var at: usize = 0;
    var it = text.Pieces.init(bytes);
    while (it.next()) |piece| {
        if (!piece.valid()) @panic("a piece is not valid text");
        const s = piece.slice();
        if (at + s.len > expected.items.len or !std.mem.eql(u8, s, expected.items[at..][0..s.len]))
            @panic("pieces differ from the sanitised text");
        at += s.len;
    }
    if (at != expected.items.len) @panic("pieces lost text");
}

test "fuzz: text pieces are valid and lose nothing" {
    try core.testing.fuzzParser(fuzzOne, &.{
        "hello",
        "a\x80b\xc0\xafc\xed\xa0\x80d\xe2\x82",
        "èèèèèèèèèèèèèèèèèèèè",
        "\x00\t\n\r\x7f\u{85}✓",
    });
}
