//! What a user's short text may hold (a label, a preset's title, a file name typed): valid
//! UTF-8 of printable characters. Left out: controls (C0, DEL, C1), the line and paragraph
//! separators, the invisible format characters that reorder or hide text (bidirectional
//! overrides and isolates, zero-width marks, the byte order mark) and noncharacters, so that
//! what is shown is what is stored.

const std = @import("std");
const unicode = std.unicode;

/// Whether `cp` may stand in a user's text.
pub fn printable(cp: u21) bool {
    return switch (cp) {
        0...0x1f, 0x7f...0x9f => false,
        // Zero-width space and joiners, left-to-right and right-to-left marks.
        0x200b...0x200f => false,
        // Line and paragraph separators, bidirectional embeddings and overrides.
        0x2028...0x202e => false,
        // Word joiner, invisible operators, bidirectional isolates, deprecated format characters.
        0x2060...0x206f => false,
        0xd800...0xdfff => false,
        0xfdd0...0xfdef => false,
        0xfeff => false,
        // Interlinear annotation marks.
        0xfff9...0xfffb => false,
        else => cp & 0xfffe != 0xfffe,
    };
}

/// Whether `s` is valid UTF-8 of `printable` characters, none of them in `but`.
pub fn printableText(s: []const u8, comptime but: []const u8) bool {
    if (!unicode.utf8ValidateSlice(s)) return false;
    var it = unicode.Utf8View.initUnchecked(s).iterator();
    while (it.nextCodepoint()) |cp| {
        if (!printable(cp)) return false;
        if (cp < 0x80 and std.mem.indexOfScalar(u8, but, @intCast(cp)) != null) return false;
    }
    return true;
}

/// The characters of `s`, valid UTF-8.
pub fn count(s: []const u8) usize {
    var n: usize = 0;
    for (s) |c| n += @intFromBool(c & 0xc0 != 0x80);
    return n;
}

/// The longest start of `s` (valid UTF-8) of at most `max` bytes that ends between characters.
pub fn cut(s: []const u8, max: usize) []const u8 {
    if (s.len <= max) return s;
    var n = max;
    while (n > 0 and s[n] & 0xc0 == 0x80) n -= 1;
    return s[0..n];
}

/// Where the character before byte `at` of `s` (valid UTF-8) starts.
pub fn before(s: []const u8, at: usize) usize {
    if (at == 0) return 0;
    var i = at - 1;
    while (i > 0 and s[i] & 0xc0 == 0x80) i -= 1;
    return i;
}

/// Where the character after the one at byte `at` of `s` (valid UTF-8) starts.
pub fn after(s: []const u8, at: usize) usize {
    if (at >= s.len) return s.len;
    var i = at + 1;
    while (i < s.len and s[i] & 0xc0 == 0x80) i += 1;
    return i;
}

test {
    _ = @import("tests/text_test.zig");
}
