const std = @import("std");
const core = @import("bz_core");
const platform = @import("../root.zig");
const input = platform.win32.input;
const Key = platform.Key;
const testing = std.testing;
const gpa = testing.allocator;
const Allocator = std.mem.Allocator;

test "DPI becomes the scale in 120ths, exactly at the usual settings" {
    try testing.expectEqual(@as(u32, 120), input.scaleFromDpi(96).per120);
    try testing.expectEqual(@as(u32, 150), input.scaleFromDpi(120).per120);
    try testing.expectEqual(@as(u32, 180), input.scaleFromDpi(144).per120);
    try testing.expectEqual(@as(u32, 210), input.scaleFromDpi(168).per120);
    try testing.expectEqual(@as(u32, 240), input.scaleFromDpi(192).per120);
    // Nonsense stays a valid scale.
    try testing.expect(input.scaleFromDpi(0).valid());
    try testing.expect(input.scaleFromDpi(std.math.maxInt(u32)).valid());
}

test "a timeout rounds up to whole milliseconds, null waits forever" {
    try testing.expectEqual(@as(u32, 0), input.timeoutMs(0));
    try testing.expectEqual(@as(u32, 1), input.timeoutMs(1));
    try testing.expectEqual(@as(u32, 1), input.timeoutMs(std.time.ns_per_ms));
    try testing.expectEqual(@as(u32, 2), input.timeoutMs(std.time.ns_per_ms + 1));
    try testing.expectEqual(@as(u32, 0xffff_ffff), input.timeoutMs(null));
    // A finite timeout never becomes INFINITE.
    try testing.expectEqual(@as(u32, 0xffff_fffe), input.timeoutMs(std.math.maxInt(u64)));
}

test "a wheel notch is one step, down and right positive" {
    try testing.expectEqual(@as(f32, -1), input.wheelSteps(120, true));
    try testing.expectEqual(@as(f32, 1), input.wheelSteps(-120, true));
    try testing.expectEqual(@as(f32, 1), input.wheelSteps(120, false));
    try testing.expectEqual(@as(f32, 0.25), input.wheelSteps(-30, true));
}

test "virtual keys name keys, left and right told apart" {
    try testing.expectEqual(Key.a, input.keyFromVk('A', 0x1e, false, 'A'));
    try testing.expectEqual(Key.z, input.keyFromVk('Z', 0x2c, false, 'Z'));
    try testing.expectEqual(Key.@"7", input.keyFromVk('7', 0x08, false, '7'));
    try testing.expectEqual(Key.f12, input.keyFromVk(0x7b, 0x58, false, 0));
    try testing.expectEqual(Key.keypad_3, input.keyFromVk(0x63, 0x51, false, '3'));
    try testing.expectEqual(Key.enter, input.keyFromVk(0x0d, 0x1c, false, '\r'));
    try testing.expectEqual(Key.keypad_enter, input.keyFromVk(0x0d, 0x1c, true, '\r'));
    try testing.expectEqual(Key.left_shift, input.keyFromVk(0x10, 0x2a, false, 0));
    try testing.expectEqual(Key.right_shift, input.keyFromVk(0x10, 0x36, false, 0));
    try testing.expectEqual(Key.left_ctrl, input.keyFromVk(0x11, 0x1d, false, 0));
    try testing.expectEqual(Key.right_ctrl, input.keyFromVk(0x11, 0x1d, true, 0));
    try testing.expectEqual(Key.right_alt, input.keyFromVk(0x12, 0x38, true, 0));
    try testing.expectEqual(Key.left_super, input.keyFromVk(0x5b, 0x5b, true, 0));
    try testing.expectEqual(Key.unknown, input.keyFromVk(0xff, 0, false, 0));
    // Every key the table reaches is a real one.
    for (0..256) |vk| for ([_]bool{ false, true }) |ext| {
        _ = std.enums.tagName(Key, input.keyFromVk(@intCast(vk), 0x36, ext, 0)) orelse return error.TestUnexpectedResult;
    };
}

test "punctuation keys are named by what the layout prints on them" {
    // VK_OEM_MINUS on a US layout; VK_OEM_4 prints '[' there and something else elsewhere.
    try testing.expectEqual(Key.minus, input.keyFromVk(0xbd, 0x0c, false, '-'));
    try testing.expectEqual(Key.left_bracket, input.keyFromVk(0xdb, 0x1a, false, '['));
    try testing.expectEqual(Key.slash, input.keyFromVk(0xbf, 0x35, false, '/'));
    // A dead key has bit 31 set: still named.
    try testing.expectEqual(Key.grave, input.keyFromVk(0xc0, 0x29, false, 0x8000_0060));
    // Italian layout: VK_OEM_1 prints 'è'.
    try testing.expectEqual(Key.unknown, input.keyFromVk(0xba, 0x1a, false, 0xe8));
}

test "the scan code keeps the extended bit as 0xe0" {
    try testing.expectEqual(@as(u32, 0x1e), input.scancodeOf(0x001e_0001));
    try testing.expectEqual(@as(u32, 0xe01d), input.scancodeOf(0x011d_0001));
    // Key up has bits 30 and 31 set: the sign of a 32-bit lParam.
    try testing.expectEqual(@as(u32, 0x2a), input.scancodeOf(@bitCast(@as(usize, 0xc02a_0001))));
}

fn feedAll(units: []const u16, out: *std.ArrayList(u21)) !void {
    var s: input.Utf16Stream = .{};
    var buf: [2]u21 = undefined;
    for (units) |u| try out.appendSlice(gpa, s.feed(u, &buf));
}

test "typed UTF-16 units make code points, lone surrogates U+FFFD" {
    var got: std.ArrayList(u21) = .empty;
    defer got.deinit(gpa);
    // 😀 is a pair; a high then a letter; a lone low; a high then another high then a pair.
    try feedAll(&.{ 'a', 0xd83d, 0xde00, 0xd83d, 'b', 0xde00, 0xd800, 0xd83d, 0xde00 }, &got);
    try testing.expectEqualSlices(u21, &.{ 'a', 0x1f600, 0xfffd, 'b', 0xfffd, 0xfffd, 0x1f600 }, got.items);
}

test "typed control characters make no text" {
    try testing.expect(input.pieceOf('\r') == null);
    try testing.expect(input.pieceOf(0x03) == null);
    try testing.expect(input.pieceOf(0x7f) == null);
    const p = input.pieceOf(0xe8).?;
    try testing.expectEqualStrings("è", p.slice());
}

test "clipboard text in: CRLF as LF, stops at NUL, lone surrogates replaced" {
    const units = [_]u16{ 'a', '\r', '\n', 'b', 0xd800, 'c', '\t', 0x01, 0, 'x' };
    const got = try input.clipboardIn(gpa, &units);
    defer gpa.free(got);
    try testing.expectEqualStrings("a\nb\u{fffd}c\t", got);
    // A high surrogate at the very end.
    const end = try input.clipboardIn(gpa, &.{ 'z', 0xdbff });
    defer gpa.free(end);
    try testing.expectEqualStrings("z\u{fffd}", end);
    const empty = try input.clipboardIn(gpa, &.{});
    defer gpa.free(empty);
    try testing.expectEqualStrings("", empty);
}

test "clipboard text in: more than the limit is refused" {
    const units = try gpa.alloc(u16, platform.text.max_clipboard + 1);
    defer gpa.free(units);
    @memset(units, 'a');
    try testing.expectError(error.TooLarge, input.clipboardIn(gpa, units));
}

test "clipboard text out: CRLF lines, pairs above the BMP, refused when invalid" {
    const out = try input.clipboardOut(gpa, "a\nb\r\n😀");
    defer gpa.free(out);
    try testing.expectEqualSlices(u16, &.{ 'a', '\r', '\n', 'b', '\r', '\n', 0xd83d, 0xde00 }, out);
    try testing.expectEqual(@as(u16, 0), out.ptr[out.len]);
    try testing.expectError(error.InvalidText, input.clipboardOut(gpa, "\xff"));
}

test "clipboard text round trip, matching the standard library's UTF-16" {
    const samples = [_][]const u8{ "", "Bayerz ✓", "line one\nline two\n", "𝄞 ü ß € 😀", "tab\there" };
    for (samples) |s| {
        const out = try input.clipboardOut(gpa, s);
        defer gpa.free(out);
        const back = try input.clipboardIn(gpa, out);
        defer gpa.free(back);
        try testing.expectEqualStrings(s, back);
        if (std.mem.indexOfScalar(u8, s, '\n') == null) {
            const reference = try std.unicode.utf8ToUtf16LeAlloc(gpa, s);
            defer gpa.free(reference);
            try testing.expectEqualSlices(u16, reference, out);
        }
    }
}

test "cursors: every shape has a system cursor but hidden" {
    for (std.enums.values(platform.Cursor)) |c|
        try testing.expectEqual(c == .hidden, input.cursorId(c) == null);
}

fn clipboardBytes(a: Allocator, bytes: []const u8) !void {
    const units = try a.alloc(u16, bytes.len / 2);
    defer a.free(units);
    for (units, 0..) |*u, i| u.* = std.mem.readInt(u16, bytes[2 * i ..][0..2], .little);
    const got = try input.clipboardIn(a, units);
    defer a.free(got);
    if (!std.unicode.utf8ValidateSlice(got)) @panic("clipboard text is not UTF-8");
    for (got) |b| if (b == '\r' or b == 0) @panic("a control character came through");
}

test "clipboard text in survives allocation failure" {
    try core.testing.expectAllocationFailureSafe(clipboardBytes, "a\x00\r\x00\n\x00\x3d\xd8\x00\xde\x00\xd8b\x00");
}

test "fuzz: clipboard text in is valid UTF-8" {
    try core.testing.fuzzParser(clipboardBytes, &.{
        "a\x00b\x00",
        "\x3d\xd8\x00\xde",
        "\x00\xd8\x00\xd8\x00\xdc",
        "\r\x00\n\x00\r\x00",
    });
}

test "hit test: edges resize unless maximised, the UI's bar moves where it holds nothing" {
    var chrome: platform.Chrome = .{ .bar = .{ .w = 800, .h = 36 }, .maximize = .{ .x = 700, .w = 46, .h = 36 } };
    chrome.addHole(.{ .x = 40, .w = 200, .h = 36 });
    const size: platform.Size = .{ .w = 800, .h = 600 };
    const H = input.Hit;
    try testing.expectEqual(H.top_left, input.hitTest(&chrome, .{ .x = 1, .y = 1 }, size, false));
    try testing.expectEqual(H.top_left, input.hitTest(&chrome, .{ .x = 10, .y = 2 }, size, false));
    try testing.expectEqual(H.top, input.hitTest(&chrome, .{ .x = 300, .y = 2 }, size, false));
    try testing.expectEqual(H.left, input.hitTest(&chrome, .{ .x = 2, .y = 300 }, size, false));
    try testing.expectEqual(H.bottom_right, input.hitTest(&chrome, .{ .x = 799, .y = 599 }, size, false));
    try testing.expectEqual(H.right, input.hitTest(&chrome, .{ .x = 797, .y = 300 }, size, false));
    try testing.expectEqual(H.caption, input.hitTest(&chrome, .{ .x = 300, .y = 20 }, size, false));
    try testing.expectEqual(H.client, input.hitTest(&chrome, .{ .x = 100, .y = 20 }, size, false));
    try testing.expectEqual(H.maximize, input.hitTest(&chrome, .{ .x = 720, .y = 20 }, size, false));
    try testing.expectEqual(H.client, input.hitTest(&chrome, .{ .x = 300, .y = 300 }, size, false));
    // Maximised: no edges, the bar to the top.
    try testing.expectEqual(H.caption, input.hitTest(&chrome, .{ .x = 300, .y = 1 }, size, true));
    try testing.expectEqual(H.client, input.hitTest(&chrome, .{ .x = 1, .y = 300 }, size, true));
    // No bar: all is the UI's.
    try testing.expectEqual(H.client, input.hitTest(&.{}, .{ .x = 300, .y = 20 }, size, true));
}
