//! What Windows hands a window, turned into the contract's terms: virtual keys into `Key`,
//! UTF-16 into sanitised UTF-8, DPI into a scale. No Windows call: tested on every OS.

const std = @import("std");
const Allocator = std.mem.Allocator;
const unicode = std.unicode;
const event = @import("../event.zig");
const geometry = @import("../geometry.zig");
const text = @import("../text.zig");
const Platform = @import("../Platform.zig");
const Key = event.Key;

/// DPI over 96, in 120ths: 96 → 120, 120 → 150, 144 → 180, 192 → 240 (all exact).
pub fn scaleFromDpi(dpi: u32) geometry.Scale {
    const per120 = @min(@max(dpi *| 5 / 4, geometry.Scale.min), geometry.Scale.max);
    return .{ .per120 = per120 };
}

/// A wait's timeout in milliseconds, rounded up so that a wait never ends early; null (and
/// anything as long) is INFINITE.
pub fn timeoutMs(ns: ?u64) u32 {
    const infinite: u32 = 0xffff_ffff;
    const t = ns orelse return infinite;
    const ms = t / std.time.ns_per_ms + @intFromBool(t % std.time.ns_per_ms != 0);
    return @intCast(@min(ms, infinite - 1));
}

/// A wheel's delta (120 a notch) as notches; positive towards the end, as the contract has it
/// (Windows' vertical wheel is positive away from the user, upwards).
pub fn wheelSteps(delta: i16, vertical: bool) f32 {
    const steps = @as(f32, @floatFromInt(delta)) / 120.0;
    return if (vertical) -steps else steps;
}

/// Logical pixels a notch scrolls: what libinput reports for one, so both OSes feel alike.
pub const pixels_per_step: f32 = 15;

/// The key a virtual key names. `extended` is the lParam's bit 24, `scancode` its bits 16-23;
/// `char` is what the layout prints on the key (`MapVirtualKeyW(vk, MAPVK_VK_TO_CHAR)`), read
/// for the punctuation keys, whose virtual keys differ between layouts.
pub fn keyFromVk(vk: u16, scancode: u8, extended: bool, char: u32) Key {
    return switch (vk) {
        'A'...'Z' => @fromBackingInt(@intCast(@backingInt(Key.a) + (vk - 'A'))),
        '0'...'9' => @fromBackingInt(@intCast(@backingInt(Key.@"0") + (vk - '0'))),
        0x70...0x7b => @fromBackingInt(@intCast(@backingInt(Key.f1) + (vk - 0x70))),
        0x60...0x69 => @fromBackingInt(@intCast(@backingInt(Key.keypad_0) + (vk - 0x60))),
        0x6a => .keypad_multiply,
        0x6b => .keypad_add,
        0x6d => .keypad_subtract,
        0x6e => .keypad_decimal,
        0x6f => .keypad_divide,
        0x1b => .escape,
        0x09 => .tab,
        0x0d => if (extended) .keypad_enter else .enter,
        0x20 => .space,
        0x08 => .backspace,
        0x2e => .delete,
        0x2d => .insert,
        0x24 => .home,
        0x23 => .end,
        0x21 => .page_up,
        0x22 => .page_down,
        0x25 => .left,
        0x27 => .right,
        0x26 => .up,
        0x28 => .down,
        // Shift has no extended bit: the right one is told by its scan code.
        0x10 => if (scancode == 0x36) .right_shift else .left_shift,
        0x11 => if (extended) .right_ctrl else .left_ctrl,
        0x12 => if (extended) .right_alt else .left_alt,
        0xa0 => .left_shift,
        0xa1 => .right_shift,
        0xa2 => .left_ctrl,
        0xa3 => .right_ctrl,
        0xa4 => .left_alt,
        0xa5 => .right_alt,
        0x5b => .left_super,
        0x5c => .right_super,
        0x5d => .menu,
        0x14 => .caps_lock,
        0x90 => .num_lock,
        0x2c => .print_screen,
        0xba...0xc0, 0xdb...0xdf, 0xe2 => keyFromChar(char & 0xffff),
        else => .unknown,
    };
}

fn keyFromChar(c: u32) Key {
    return switch (c) {
        '-' => .minus,
        // The key that zooms in: `=` on a US keyboard, `+` on an Italian or German one.
        '=', '+' => .equal,
        '[' => .left_bracket,
        ']' => .right_bracket,
        '\\' => .backslash,
        ';' => .semicolon,
        '\'' => .apostrophe,
        '`' => .grave,
        ',' => .comma,
        '.' => .period,
        '/' => .slash,
        else => .unknown,
    };
}

/// The scan code kept for diagnostics: the set-1 code, 0xe0 above it when extended.
pub fn scancodeOf(lparam: isize) u32 {
    const l: usize = @bitCast(lparam);
    const sc: u32 = @intCast((l >> 16) & 0xff);
    return if ((l >> 24) & 1 != 0) 0xe000 | sc else sc;
}

/// `WM_CHAR` units into code points: a surrogate pair arrives as two messages. A lone
/// surrogate becomes U+FFFD.
pub const Utf16Stream = struct {
    high: ?u16 = null,

    /// The code points `unit` completes (none, one, or two when a high surrogate was left
    /// alone).
    pub fn feed(s: *Utf16Stream, unit: u16, out: *[2]u21) []const u21 {
        var n: usize = 0;
        if (s.high) |h| {
            s.high = null;
            if (unicode.utf16IsLowSurrogate(unit)) {
                out[0] = 0x10000 + ((@as(u21, h) - 0xd800) << 10) + (unit - 0xdc00);
                return out[0..1];
            }
            out[0] = unicode.replacement_character;
            n = 1;
        }
        if (unicode.utf16IsHighSurrogate(unit)) {
            s.high = unit;
        } else if (unicode.utf16IsLowSurrogate(unit)) {
            out[n] = unicode.replacement_character;
            n += 1;
        } else {
            out[n] = unit;
            n += 1;
        }
        return out[0..n];
    }
};

/// A typed code point as a text event's piece, or null for a control character (Enter's
/// `\r`, Ctrl+letter): those arrive as keys.
pub fn pieceOf(cp: u21) ?text.Piece {
    var buf: [4]u8 = undefined;
    const n = unicode.utf8Encode(cp, &buf) catch return null;
    var it = text.Pieces.init(buf[0..n]);
    return it.next();
}

/// Clipboard text from `CF_UNICODETEXT`: up to the first NUL, CRLF as LF, lone surrogates as
/// U+FFFD, then sanitised (`text.sanitizeAlloc`). Caller owns it.
pub fn clipboardIn(gpa: Allocator, units: []const u16) text.Error![]u8 {
    var utf8: std.ArrayList(u8) = .empty;
    defer utf8.deinit(gpa);
    var stream: Utf16Stream = .{};
    var cps: [2]u21 = undefined;
    var i: usize = 0;
    while (i <= units.len) : (i += 1) {
        // One past the end flushes a high surrogate left alone.
        const unit: u16 = if (i < units.len) units[i] else 0;
        if (unit == '\r' and i + 1 < units.len and units[i + 1] == '\n') continue;
        for (stream.feed(unit, &cps)) |cp| {
            if (cp == 0) break;
            var buf: [4]u8 = undefined;
            const n = unicode.utf8Encode(cp, &buf) catch unreachable;
            if (utf8.items.len + n > text.max_clipboard) return error.TooLarge;
            try utf8.appendSlice(gpa, buf[0..n]);
        }
        if (unit == 0) break;
    }
    return text.sanitizeAlloc(gpa, utf8.items);
}

/// Our text for `CF_UNICODETEXT`: valid UTF-8 (`text.checkOwn`) as UTF-16 with lines ended
/// by CRLF, NUL-terminated. Caller owns it.
pub fn clipboardOut(gpa: Allocator, utf8: []const u8) (Platform.ClipboardError)![:0]u16 {
    text.checkOwn(utf8) catch return error.InvalidText;
    var out: std.ArrayList(u16) = .empty;
    errdefer out.deinit(gpa);
    var it = unicode.Utf8View.initUnchecked(utf8).iterator();
    var prev: u21 = 0;
    while (it.nextCodepoint()) |cp| {
        if (cp == '\n' and prev != '\r') try out.append(gpa, '\r');
        if (cp >= 0x10000) {
            const v = cp - 0x10000;
            try out.appendSlice(gpa, &.{ @intCast(0xd800 + (v >> 10)), @intCast(0xdc00 + (v & 0x3ff)) });
        } else try out.append(gpa, @intCast(cp));
        prev = cp;
    }
    return out.toOwnedSliceSentinel(gpa, 0);
}

/// The system cursor for a shape (`IDC_*`); null hides it. Windows has no open or closed
/// hand: a grab shows the pointing hand, grabbing the four arrows.
pub fn cursorId(c: Platform.Cursor) ?u16 {
    return switch (c) {
        .default => 32512, // IDC_ARROW
        .pointer => 32649, // IDC_HAND
        .text => 32513, // IDC_IBEAM
        .crosshair => 32515, // IDC_CROSS
        .grab => 32649,
        .grabbing, .move => 32646, // IDC_SIZEALL
        .resize_ew => 32644, // IDC_SIZEWE
        .resize_ns => 32645, // IDC_SIZENS
        .resize_nwse => 32642, // IDC_SIZENWSE
        .resize_nesw => 32643, // IDC_SIZENESW
        .not_allowed => 32648, // IDC_NO
        .progress => 32650, // IDC_APPSTARTING
        .hidden => null,
    };
}

/// What a point of the window is to Windows (`WM_NCHITTEST`): the edges resize (not when
/// maximised), the UI's bar moves the window where it holds nothing, its maximise button is
/// the system's (Windows 11 shows its snap layouts there), the rest is the UI's.
pub const Hit = enum(u8) {
    client = 1,
    caption = 2,
    maximize = 9,
    left = 10,
    right = 11,
    top = 12,
    top_left = 13,
    top_right = 14,
    bottom = 15,
    bottom_left = 16,
    bottom_right = 17,
};

/// The edge band inside the window that resizes it, in logical pixels.
pub const resize_border = 6;

/// `p` and `size` in logical pixels of the client, which is the whole window.
pub fn hitTest(chrome: *const Platform.Chrome, p: geometry.Point, size: geometry.Size, maximized: bool) Hit {
    if (!maximized) {
        const b: f32 = resize_border;
        // Corners reach further along the sides, as the system's do.
        const c: f32 = 2 * b;
        const left = p.x < b;
        const right = p.x >= size.w - b;
        const top = p.y < b;
        const bottom = p.y >= size.h - b;
        if (left or right or top or bottom) {
            const near_left = p.x < c;
            const near_right = p.x >= size.w - c;
            const near_top = p.y < c;
            const near_bottom = p.y >= size.h - c;
            if ((top and near_left) or (left and near_top)) return .top_left;
            if ((top and near_right) or (right and near_top)) return .top_right;
            if ((bottom and near_left) or (left and near_bottom)) return .bottom_left;
            if ((bottom and near_right) or (right and near_bottom)) return .bottom_right;
            if (top) return .top;
            if (bottom) return .bottom;
            return if (left) .left else .right;
        }
    }
    if (chrome.maximize) |m| if (m.contains(p)) return .maximize;
    if (chrome.isCaption(p)) return .caption;
    return .client;
}
