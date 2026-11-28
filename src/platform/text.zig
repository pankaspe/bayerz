//! Text from outside (a compositor's input method, another program's clipboard): untrusted
//! bytes. What leaves here is valid UTF-8, bad sequences replaced by U+FFFD, control
//! characters dropped (they arrive as keys).

const std = @import("std");
const Allocator = std.mem.Allocator;
const unicode = std.unicode;

/// Most bytes of text one event carries; longer input arrives as several events.
pub const max_piece = 32;

/// Largest clipboard text read, in bytes.
pub const max_clipboard: usize = 1 << 20;

/// A piece of typed text, held in the event itself so that no event allocates.
pub const Piece = struct {
    len: u8 = 0,
    bytes: [max_piece]u8 = undefined,

    pub fn slice(p: *const Piece) []const u8 {
        return p.bytes[0..p.len];
    }

    /// Valid UTF-8, not empty, no control character.
    pub fn valid(p: *const Piece) bool {
        if (p.len == 0 or p.len > max_piece) return false;
        if (!unicode.utf8ValidateSlice(p.slice())) return false;
        var it = unicode.Utf8View.initUnchecked(p.slice()).iterator();
        while (it.nextCodepoint()) |cp| if (!keep(cp, false)) return false;
        return true;
    }
};

/// Code points of untrusted bytes, sanitised.
const Sanitizer = struct {
    bytes: []const u8,
    at: usize = 0,
    /// Keep `\n` and `\t` (pasted text); drop every other control character.
    keep_lines: bool,

    fn next(s: *Sanitizer) ?u21 {
        while (s.at < s.bytes.len) {
            const cp = s.decode();
            if (keep(cp, s.keep_lines)) return cp;
        }
        return null;
    }

    /// One code point, or U+FFFD for each byte that does not start a valid sequence.
    fn decode(s: *Sanitizer) u21 {
        const first = s.bytes[s.at];
        const n = unicode.utf8ByteSequenceLength(first) catch {
            s.at += 1;
            return unicode.replacement_character;
        };
        if (s.at + n > s.bytes.len) {
            s.at += 1;
            return unicode.replacement_character;
        }
        const seq = s.bytes[s.at..][0..n];
        if (!unicode.utf8ValidateSlice(seq)) {
            s.at += 1;
            return unicode.replacement_character;
        }
        s.at += n;
        return unicode.utf8Decode(seq) catch unreachable;
    }
};

fn keep(cp: u21, keep_lines: bool) bool {
    if (keep_lines and (cp == '\n' or cp == '\t')) return true;
    return !(cp < 0x20 or (cp >= 0x7f and cp <= 0x9f));
}

/// Splits untrusted bytes into pieces for text events, each whole code points.
pub const Pieces = struct {
    sanitizer: Sanitizer,
    /// A code point read but not yet placed (it did not fit the previous piece).
    held: ?u21 = null,

    pub fn init(bytes: []const u8) Pieces {
        return .{ .sanitizer = .{ .bytes = bytes, .keep_lines = false } };
    }

    pub fn next(it: *Pieces) ?Piece {
        var p: Piece = .{};
        while (true) {
            const cp = it.held orelse it.sanitizer.next() orelse break;
            it.held = null;
            const n = unicode.utf8CodepointSequenceLength(cp) catch unreachable;
            if (p.len + n > max_piece) {
                it.held = cp;
                break;
            }
            _ = unicode.utf8Encode(cp, p.bytes[p.len..][0..n]) catch unreachable;
            p.len += n;
        }
        return if (p.len == 0) null else p;
    }
};

pub const Error = error{ TooLarge, OutOfMemory };

/// Clipboard text: sanitised, lines and tabs kept, at most `max_clipboard` bytes in and out.
/// Caller owns the result.
pub fn sanitizeAlloc(gpa: Allocator, bytes: []const u8) Error![]u8 {
    if (bytes.len > max_clipboard) return error.TooLarge;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var s = Sanitizer{ .bytes = bytes, .keep_lines = true };
    while (s.next()) |cp| {
        var buf: [4]u8 = undefined;
        const n = unicode.utf8Encode(cp, &buf) catch unreachable;
        if (out.items.len + n > max_clipboard) return error.TooLarge;
        try out.appendSlice(gpa, buf[0..n]);
    }
    return out.toOwnedSlice(gpa);
}

/// Text Bayerz itself sends out (a title, a copy): valid UTF-8 or refused.
pub fn checkOwn(bytes: []const u8) error{InvalidText}!void {
    if (bytes.len > max_clipboard or !unicode.utf8ValidateSlice(bytes)) return error.InvalidText;
}
