//! One line of text to positioned glyphs: UTF-8 decoded (each bad byte becomes U+FFFD), one
//! glyph per character from the character map, advances and kerning in pixels. No shaping:
//! no ligatures, no combining marks placed, no right-to-left text.

const std = @import("std");
const Font = @import("Font.zig");

pub const Placed = struct {
    glyph: Font.GlyphId,
    /// Pen position at the glyph's origin, pixels right of the line's start.
    x: f32,
    /// Where the glyph's character starts in the text.
    index: u32,
};

pub const Run = struct {
    font: *const Font,
    scale: f32,
    text: []const u8,
    pos: usize = 0,
    pen: f32 = 0,
    prev: ?Font.GlyphId = null,

    pub fn next(r: *Run) ?Placed {
        if (r.pos >= r.text.len) return null;
        const index = r.pos;
        const cp = decode(r.text, &r.pos);
        const glyph = r.font.glyphIndex(cp);
        if (r.prev) |p| r.pen += @as(f32, @floatFromInt(r.font.kern(p, glyph))) * r.scale;
        const placed: Placed = .{ .glyph = glyph, .x = r.pen, .index = @intCast(index) };
        r.pen += @as(f32, @floatFromInt(r.font.advance(glyph))) * r.scale;
        r.prev = glyph;
        return placed;
    }
};

/// The glyphs of `text` at `px` pixels per em. Texts longer than 4 GiB are cut there.
pub fn run(font: *const Font, px: f32, text: []const u8) Run {
    return .{ .font = font, .scale = font.scaleFor(px), .text = text[0..@min(text.len, std.math.maxInt(u32))] };
}

/// Width of `text` at `px`: where the pen ends.
pub fn width(font: *const Font, px: f32, text: []const u8) f32 {
    var r = run(font, px, text);
    while (r.next()) |_| {}
    return r.pen;
}

/// The character at `pos.*`, moving past it. A byte that starts no valid sequence, or a
/// sequence that is cut, overlong, a surrogate or past U+10FFFF, is one U+FFFD.
pub fn decode(text: []const u8, pos: *usize) u21 {
    const i = pos.*;
    const len = std.unicode.utf8ByteSequenceLength(text[i]) catch {
        pos.* = i + 1;
        return 0xFFFD;
    };
    if (text.len - i >= len) {
        const s = text[i..];
        const decoded = switch (len) {
            1 => s[0],
            2 => std.unicode.utf8Decode2(s[0..2].*),
            3 => std.unicode.utf8Decode3(s[0..3].*),
            else => std.unicode.utf8Decode4(s[0..4].*),
        };
        if (decoded) |cp| {
            pos.* = i + len;
            return cp;
        } else |_| {}
    }
    pos.* = i + 1;
    return 0xFFFD;
}
