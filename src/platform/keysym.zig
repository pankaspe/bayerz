//! X keysyms, the symbols an XKB keymap puts on keys: their names, the text they type and
//! the `Key` they name. Covered: Latin-1, Unicode keysyms (`U20AC`, 0x010020ac), the keypad,
//! function, editing and modifier keys, dead keys (named, typing nothing). Other legacy
//! keysyms (Latin-2, Cyrillic, Greek by their old codes) are kept as numbers but type
//! nothing yet.

const std = @import("std");
const event = @import("event.zig");
const Key = event.Key;

pub const no_symbol: u32 = 0;
pub const void_symbol: u32 = 0xffffff;
/// Unicode keysyms are this plus the code point.
pub const unicode_base: u32 = 0x0100_0000;

pub const backspace: u32 = 0xff08;
pub const tab: u32 = 0xff09;
pub const ret: u32 = 0xff0d;
pub const escape: u32 = 0xff1b;
pub const delete: u32 = 0xffff;
pub const left_tab: u32 = 0xfe20;
pub const level3_shift: u32 = 0xfe03;
pub const mode_switch: u32 = 0xff7e;
pub const num_lock: u32 = 0xff7f;
pub const caps_lock: u32 = 0xffe5;
pub const shift_l: u32 = 0xffe1;
pub const f1: u32 = 0xffbe;
pub const kp_space: u32 = 0xff80;
pub const kp_equal: u32 = 0xffbd;
pub const kp_0: u32 = 0xffb0;
pub const euro: u32 = 0x20ac;

/// The keysym a name stands for: a name from the list or `Uxxxx` (hex code point). Null for
/// a name the list lacks.
pub fn fromName(name: []const u8) ?u32 {
    if (names.get(name)) |ks| return ks;
    if (name.len >= 2 and name[0] == 'U' and name.len <= 9) {
        const cp = std.fmt.parseInt(u32, name[1..], 16) catch return null;
        return fromCodepoint(cp);
    }
    return null;
}

/// The keysym of a code point: Latin-1 keeps its own, the rest are Unicode keysyms.
pub fn fromCodepoint(cp: u32) ?u32 {
    if (cp > 0x10ffff) return null;
    if ((cp >= 0x20 and cp <= 0x7e) or (cp >= 0xa0 and cp <= 0xff)) return cp;
    return unicode_base + cp;
}

/// The character a keysym types, or null (controls, function keys, dead keys, unknown).
pub fn toCodepoint(ks: u32) ?u21 {
    if ((ks >= 0x20 and ks <= 0x7e) or (ks >= 0xa0 and ks <= 0xff)) return @intCast(ks);
    if (ks >= unicode_base and ks <= unicode_base + 0x10ffff) {
        const cp = ks - unicode_base;
        if (cp < 0x20 or (cp >= 0x7f and cp <= 0x9f)) return null;
        if (cp >= 0xd800 and cp <= 0xdfff) return null;
        return @intCast(cp);
    }
    if (ks == kp_space) return ' ';
    if (ks >= kp_0 and ks <= kp_0 + 9) return @intCast('0' + (ks - kp_0));
    return switch (ks) {
        0xffaa => '*',
        0xffab => '+',
        0xffac => ',',
        0xffad => '-',
        0xffae => '.',
        0xffaf => '/',
        kp_equal => '=',
        euro => 0x20ac,
        else => null,
    };
}

pub fn isKeypad(ks: u32) bool {
    return ks >= kp_space and ks <= kp_equal;
}

/// Whether the key is a modifier (it never repeats).
pub fn isModifier(ks: u32) bool {
    return (ks >= shift_l and ks <= 0xffee) or // Shift_L .. Hyper_R
        (ks >= 0xfe01 and ks <= 0xfe13) or // ISO_Lock .. ISO_Level5_Lock
        ks == mode_switch or ks == num_lock or ks == 0xff14; // Scroll_Lock
}

/// Lower and upper case, as far as the automatic key types need it (Latin-1, and Greek and
/// Cyrillic among Unicode keysyms).
pub fn isLower(ks: u32) bool {
    if (ks >= 'a' and ks <= 'z') return true;
    if (ks >= 0xdf and ks <= 0xff) return ks != 0xf7;
    const cp = unicodeOf(ks) orelse return false;
    return (cp >= 0x3b1 and cp <= 0x3c9) or (cp >= 0x430 and cp <= 0x45f);
}

pub fn isUpper(ks: u32) bool {
    if (ks >= 'A' and ks <= 'Z') return true;
    if (ks >= 0xc0 and ks <= 0xde) return ks != 0xd7;
    const cp = unicodeOf(ks) orelse return false;
    return (cp >= 0x391 and cp <= 0x3a9) or (cp >= 0x400 and cp <= 0x42f);
}

/// Caps Lock's change of a letter where the key's type leaves it to the lock (Latin-1).
pub fn toUpper(ks: u32) u32 {
    if (ks >= 'a' and ks <= 'z') return ks - 0x20;
    if (ks >= 0xe0 and ks <= 0xfe and ks != 0xf7) return ks - 0x20;
    return ks;
}

fn unicodeOf(ks: u32) ?u32 {
    if (ks >= unicode_base and ks <= unicode_base + 0x10ffff) return ks - unicode_base;
    return null;
}

/// The key a keysym names; `.unknown` when the list of keys has none.
pub fn toKey(ks: u32) Key {
    if (ks >= 'a' and ks <= 'z') return @fromBackingInt(@intCast(@backingInt(Key.a) + (ks - 'a')));
    if (ks >= 'A' and ks <= 'Z') return @fromBackingInt(@intCast(@backingInt(Key.a) + (ks - 'A')));
    if (ks >= '0' and ks <= '9') return @fromBackingInt(@intCast(@backingInt(Key.@"0") + (ks - '0')));
    if (ks >= f1 and ks < f1 + 12) return @fromBackingInt(@intCast(@backingInt(Key.f1) + (ks - f1)));
    if (ks >= kp_0 and ks <= kp_0 + 9) return @fromBackingInt(@intCast(@backingInt(Key.keypad_0) + (ks - kp_0)));
    return switch (ks) {
        escape => .escape,
        tab, left_tab => .tab,
        ret => .enter,
        ' ' => .space,
        backspace => .backspace,
        delete => .delete,
        0xff63 => .insert,
        0xff50 => .home,
        0xff57 => .end,
        0xff55 => .page_up,
        0xff56 => .page_down,
        0xff51 => .left,
        0xff53 => .right,
        0xff52 => .up,
        0xff54 => .down,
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
        // The keypad without Num Lock: the digit printed on the key.
        0xff9e => .keypad_0,
        0xff9c => .keypad_1,
        0xff99 => .keypad_2,
        0xff9b => .keypad_3,
        0xff96 => .keypad_4,
        0xff9d => .keypad_5,
        0xff98 => .keypad_6,
        0xff95 => .keypad_7,
        0xff97 => .keypad_8,
        0xff9a => .keypad_9,
        0xffab => .keypad_add,
        0xffad => .keypad_subtract,
        0xffaa => .keypad_multiply,
        0xffaf => .keypad_divide,
        0xffae, 0xffac, 0xff9f => .keypad_decimal,
        0xff8d => .keypad_enter,
        shift_l => .left_shift,
        0xffe2 => .right_shift,
        0xffe3 => .left_ctrl,
        0xffe4 => .right_ctrl,
        0xffe9 => .left_alt,
        0xffea, level3_shift, mode_switch => .right_alt,
        0xffeb => .left_super,
        0xffec => .right_super,
        caps_lock => .caps_lock,
        num_lock => .num_lock,
        0xff67 => .menu,
        0xff61 => .print_screen,
        else => .unknown,
    };
}

/// The key at a Linux input code on a US keyboard: for a keymap that cannot be read.
pub fn evdevKey(code: u32) Key {
    const keys = [_]Key{
        .unknown, .escape, .@"1", .@"2", .@"3", .@"4", .@"5", .@"6", // 0-7
        .@"7", .@"8", .@"9", .@"0", .minus, .equal, .backspace, .tab, // 8-15
        .q, .w, .e, .r, .t, .y, .u, .i, // 16-23
        .o, .p, .left_bracket, .right_bracket, .enter, .left_ctrl, .a, .s, // 24-31
        .d, .f, .g, .h, .j, .k, .l, .semicolon, // 32-39
        .apostrophe, .grave, .left_shift, .backslash, .z, .x, .c, .v, // 40-47
        .b, .n, .m, .comma, .period, .slash, .right_shift, .keypad_multiply, // 48-55
        .left_alt, .space, .caps_lock, .f1, .f2, .f3, .f4, .f5, // 56-63
        .f6, .f7, .f8, .f9, .f10, .num_lock, .unknown, .keypad_7, // 64-71
        .keypad_8, .keypad_9, .keypad_subtract, .keypad_4, .keypad_5, .keypad_6, .keypad_add, .keypad_1, // 72-79
        .keypad_2, .keypad_3, .keypad_0, .keypad_decimal, .unknown, .unknown, .unknown, .f11, // 80-87
        .f12, .unknown, .unknown, .unknown, .unknown, .unknown, .unknown, .unknown, // 88-95
        .keypad_enter, .right_ctrl, .keypad_divide, .print_screen, .right_alt, .unknown, .home, .up, // 96-103
        .page_up, .left, .right, .end, .down, .page_down, .insert, .delete, // 104-111
    };
    if (code < keys.len) return keys[code];
    return switch (code) {
        125 => .left_super,
        126 => .right_super,
        127 => .menu,
        else => .unknown,
    };
}

const Pair = struct { []const u8, u32 };

const names = std.StaticStringMap(u32).initComptime(name_list);

const name_list = blk: {
    @setEvalBranchQuota(100_000);
    var list: []const Pair = &.{};
    for ('a'..'z' + 1) |c| list = list ++ &[_]Pair{.{ &[_]u8{c}, c }};
    for ('A'..'Z' + 1) |c| list = list ++ &[_]Pair{.{ &[_]u8{c}, c }};
    for ('0'..'9' + 1) |c| list = list ++ &[_]Pair{.{ &[_]u8{c}, c }};
    for (1..36) |n| list = list ++ &[_]Pair{.{ std.fmt.comptimePrint("F{d}", .{n}), f1 + n - 1 }};
    for (0..10) |n| list = list ++ &[_]Pair{.{ std.fmt.comptimePrint("KP_{d}", .{n}), kp_0 + n }};
    break :blk list ++ named;
};

const named = [_]Pair{
    .{ "NoSymbol", no_symbol },          .{ "VoidSymbol", void_symbol },
    // ASCII punctuation.
    .{ "space", 0x20 },                  .{ "exclam", 0x21 },
    .{ "quotedbl", 0x22 },               .{ "numbersign", 0x23 },
    .{ "dollar", 0x24 },                 .{ "percent", 0x25 },
    .{ "ampersand", 0x26 },              .{ "apostrophe", 0x27 },
    .{ "quoteright", 0x27 },             .{ "parenleft", 0x28 },
    .{ "parenright", 0x29 },             .{ "asterisk", 0x2a },
    .{ "plus", 0x2b },                   .{ "comma", 0x2c },
    .{ "minus", 0x2d },                  .{ "period", 0x2e },
    .{ "slash", 0x2f },                  .{ "colon", 0x3a },
    .{ "semicolon", 0x3b },              .{ "less", 0x3c },
    .{ "equal", 0x3d },                  .{ "greater", 0x3e },
    .{ "question", 0x3f },               .{ "at", 0x40 },
    .{ "bracketleft", 0x5b },            .{ "backslash", 0x5c },
    .{ "bracketright", 0x5d },           .{ "asciicircum", 0x5e },
    .{ "underscore", 0x5f },             .{ "grave", 0x60 },
    .{ "quoteleft", 0x60 },              .{ "braceleft", 0x7b },
    .{ "bar", 0x7c },                    .{ "braceright", 0x7d },
    .{ "asciitilde", 0x7e },
    // Latin-1.
                .{ "nobreakspace", 0xa0 },
    .{ "exclamdown", 0xa1 },             .{ "cent", 0xa2 },
    .{ "sterling", 0xa3 },               .{ "currency", 0xa4 },
    .{ "yen", 0xa5 },                    .{ "brokenbar", 0xa6 },
    .{ "section", 0xa7 },                .{ "diaeresis", 0xa8 },
    .{ "copyright", 0xa9 },              .{ "ordfeminine", 0xaa },
    .{ "guillemetleft", 0xab },          .{ "guillemotleft", 0xab },
    .{ "notsign", 0xac },                .{ "hyphen", 0xad },
    .{ "registered", 0xae },             .{ "macron", 0xaf },
    .{ "degree", 0xb0 },                 .{ "plusminus", 0xb1 },
    .{ "twosuperior", 0xb2 },            .{ "threesuperior", 0xb3 },
    .{ "acute", 0xb4 },                  .{ "mu", 0xb5 },
    .{ "paragraph", 0xb6 },              .{ "periodcentered", 0xb7 },
    .{ "cedilla", 0xb8 },                .{ "onesuperior", 0xb9 },
    .{ "ordmasculine", 0xba },           .{ "masculine", 0xba },
    .{ "guillemetright", 0xbb },         .{ "guillemotright", 0xbb },
    .{ "onequarter", 0xbc },             .{ "onehalf", 0xbd },
    .{ "threequarters", 0xbe },          .{ "questiondown", 0xbf },
    .{ "Agrave", 0xc0 },                 .{ "Aacute", 0xc1 },
    .{ "Acircumflex", 0xc2 },            .{ "Atilde", 0xc3 },
    .{ "Adiaeresis", 0xc4 },             .{ "Aring", 0xc5 },
    .{ "AE", 0xc6 },                     .{ "Ccedilla", 0xc7 },
    .{ "Egrave", 0xc8 },                 .{ "Eacute", 0xc9 },
    .{ "Ecircumflex", 0xca },            .{ "Ediaeresis", 0xcb },
    .{ "Igrave", 0xcc },                 .{ "Iacute", 0xcd },
    .{ "Icircumflex", 0xce },            .{ "Idiaeresis", 0xcf },
    .{ "ETH", 0xd0 },                    .{ "Eth", 0xd0 },
    .{ "Ntilde", 0xd1 },                 .{ "Ograve", 0xd2 },
    .{ "Oacute", 0xd3 },                 .{ "Ocircumflex", 0xd4 },
    .{ "Otilde", 0xd5 },                 .{ "Odiaeresis", 0xd6 },
    .{ "multiply", 0xd7 },               .{ "Oslash", 0xd8 },
    .{ "Ooblique", 0xd8 },               .{ "Ugrave", 0xd9 },
    .{ "Uacute", 0xda },                 .{ "Ucircumflex", 0xdb },
    .{ "Udiaeresis", 0xdc },             .{ "Yacute", 0xdd },
    .{ "THORN", 0xde },                  .{ "Thorn", 0xde },
    .{ "ssharp", 0xdf },                 .{ "agrave", 0xe0 },
    .{ "aacute", 0xe1 },                 .{ "acircumflex", 0xe2 },
    .{ "atilde", 0xe3 },                 .{ "adiaeresis", 0xe4 },
    .{ "aring", 0xe5 },                  .{ "ae", 0xe6 },
    .{ "ccedilla", 0xe7 },               .{ "egrave", 0xe8 },
    .{ "eacute", 0xe9 },                 .{ "ecircumflex", 0xea },
    .{ "ediaeresis", 0xeb },             .{ "igrave", 0xec },
    .{ "iacute", 0xed },                 .{ "icircumflex", 0xee },
    .{ "idiaeresis", 0xef },             .{ "eth", 0xf0 },
    .{ "ntilde", 0xf1 },                 .{ "ograve", 0xf2 },
    .{ "oacute", 0xf3 },                 .{ "ocircumflex", 0xf4 },
    .{ "otilde", 0xf5 },                 .{ "odiaeresis", 0xf6 },
    .{ "division", 0xf7 },               .{ "oslash", 0xf8 },
    .{ "ooblique", 0xf8 },               .{ "ugrave", 0xf9 },
    .{ "uacute", 0xfa },                 .{ "ucircumflex", 0xfb },
    .{ "udiaeresis", 0xfc },             .{ "yacute", 0xfd },
    .{ "thorn", 0xfe },                  .{ "ydiaeresis", 0xff },
    .{ "EuroSign", euro },
    // Editing and function keys.
                  .{ "BackSpace", backspace },
    .{ "Tab", tab },                     .{ "Linefeed", 0xff0a },
    .{ "Clear", 0xff0b },                .{ "Return", ret },
    .{ "Pause", 0xff13 },                .{ "Scroll_Lock", 0xff14 },
    .{ "Sys_Req", 0xff15 },              .{ "Escape", escape },
    .{ "Delete", delete },               .{ "Multi_key", 0xff20 },
    .{ "Home", 0xff50 },                 .{ "Left", 0xff51 },
    .{ "Up", 0xff52 },                   .{ "Right", 0xff53 },
    .{ "Down", 0xff54 },                 .{ "Prior", 0xff55 },
    .{ "Page_Up", 0xff55 },              .{ "Next", 0xff56 },
    .{ "Page_Down", 0xff56 },            .{ "End", 0xff57 },
    .{ "Begin", 0xff58 },                .{ "Select", 0xff60 },
    .{ "Print", 0xff61 },                .{ "Execute", 0xff62 },
    .{ "Insert", 0xff63 },               .{ "Undo", 0xff65 },
    .{ "Redo", 0xff66 },                 .{ "Menu", 0xff67 },
    .{ "Find", 0xff68 },                 .{ "Cancel", 0xff69 },
    .{ "Help", 0xff6a },                 .{ "Break", 0xff6b },
    .{ "Mode_switch", mode_switch },     .{ "script_switch", mode_switch },
    .{ "ISO_Group_Shift", mode_switch }, .{ "Num_Lock", num_lock },
    // The keypad.
    .{ "KP_Space", kp_space },           .{ "KP_Tab", 0xff89 },
    .{ "KP_Enter", 0xff8d },             .{ "KP_F1", 0xff91 },
    .{ "KP_F2", 0xff92 },                .{ "KP_F3", 0xff93 },
    .{ "KP_F4", 0xff94 },                .{ "KP_Home", 0xff95 },
    .{ "KP_Left", 0xff96 },              .{ "KP_Up", 0xff97 },
    .{ "KP_Right", 0xff98 },             .{ "KP_Down", 0xff99 },
    .{ "KP_Prior", 0xff9a },             .{ "KP_Page_Up", 0xff9a },
    .{ "KP_Next", 0xff9b },              .{ "KP_Page_Down", 0xff9b },
    .{ "KP_End", 0xff9c },               .{ "KP_Begin", 0xff9d },
    .{ "KP_Insert", 0xff9e },            .{ "KP_Delete", 0xff9f },
    .{ "KP_Multiply", 0xffaa },          .{ "KP_Add", 0xffab },
    .{ "KP_Separator", 0xffac },         .{ "KP_Subtract", 0xffad },
    .{ "KP_Decimal", 0xffae },           .{ "KP_Divide", 0xffaf },
    .{ "KP_Equal", kp_equal },
    // Modifiers.
              .{ "Shift_L", shift_l },
    .{ "Shift_R", 0xffe2 },              .{ "Control_L", 0xffe3 },
    .{ "Control_R", 0xffe4 },            .{ "Caps_Lock", caps_lock },
    .{ "Shift_Lock", 0xffe6 },           .{ "Meta_L", 0xffe7 },
    .{ "Meta_R", 0xffe8 },               .{ "Alt_L", 0xffe9 },
    .{ "Alt_R", 0xffea },                .{ "Super_L", 0xffeb },
    .{ "Super_R", 0xffec },              .{ "Hyper_L", 0xffed },
    .{ "Hyper_R", 0xffee },              .{ "ISO_Lock", 0xfe01 },
    .{ "ISO_Level2_Latch", 0xfe02 },     .{ "ISO_Level3_Shift", level3_shift },
    .{ "ISO_Level3_Latch", 0xfe04 },     .{ "ISO_Level3_Lock", 0xfe05 },
    .{ "ISO_Group_Latch", 0xfe06 },      .{ "ISO_Group_Lock", 0xfe07 },
    .{ "ISO_Next_Group", 0xfe08 },       .{ "ISO_Next_Group_Lock", 0xfe09 },
    .{ "ISO_Prev_Group", 0xfe0a },       .{ "ISO_Prev_Group_Lock", 0xfe0b },
    .{ "ISO_First_Group", 0xfe0c },      .{ "ISO_First_Group_Lock", 0xfe0d },
    .{ "ISO_Last_Group", 0xfe0e },       .{ "ISO_Last_Group_Lock", 0xfe0f },
    .{ "ISO_Level5_Shift", 0xfe11 },     .{ "ISO_Level5_Latch", 0xfe12 },
    .{ "ISO_Level5_Lock", 0xfe13 },      .{ "ISO_Left_Tab", left_tab },
    // Dead keys: named, but composing is not done yet.
    .{ "dead_grave", 0xfe50 },           .{ "dead_acute", 0xfe51 },
    .{ "dead_circumflex", 0xfe52 },      .{ "dead_tilde", 0xfe53 },
    .{ "dead_macron", 0xfe54 },          .{ "dead_breve", 0xfe55 },
    .{ "dead_abovedot", 0xfe56 },        .{ "dead_diaeresis", 0xfe57 },
    .{ "dead_abovering", 0xfe58 },       .{ "dead_doubleacute", 0xfe59 },
    .{ "dead_caron", 0xfe5a },           .{ "dead_cedilla", 0xfe5b },
    .{ "dead_ogonek", 0xfe5c },
};
