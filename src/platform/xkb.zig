//! XKB text keymaps (`xkb_v1`), as a compositor sends them: untrusted bytes. Read is what
//! turns a key and the modifier state into a keysym: key codes and their names, key types,
//! the symbols on each key, the modifier map, and the interprets that tie virtual modifiers
//! to real ones. Actions, indicators and geometry are skipped; the modifier state comes from
//! the compositor, which runs the actions itself.
//!
//! Modifier masks use the compositor's indices: real modifiers in bits 0-7 (Shift, Lock,
//! Control, Mod1-Mod5), virtual ones from bit 8 in the order they are declared.

const std = @import("std");
const Allocator = std.mem.Allocator;
const keysym = @import("keysym.zig");
const event = @import("event.zig");

/// Largest keymap read.
pub const max_bytes: usize = 1 << 20;
/// Highest key code kept (XKB codes: Linux input codes plus 8).
pub const max_keycode = 1023;
pub const max_groups = 4;
pub const max_levels = 8;
pub const max_types = 64;
pub const max_entries = 64;
pub const max_virtual = 24;
pub const max_key_names = 4096;
pub const max_interprets = 1024;
/// Deepest nesting of brackets in a skipped statement.
pub const max_depth = 32;
pub const max_token = 1024;

pub const ParseError = error{
    OutOfMemory,
    TooLarge,
    /// A character that starts no token, an unterminated string, comment or key name.
    BadToken,
    /// Tokens that do not make a keymap.
    BadSyntax,
    TooDeep,
    /// More types, map entries, virtual modifiers, key names or interprets than kept.
    TooMany,
};

const shift_bit: u32 = 1 << 0;
const lock_bit: u32 = 1 << 1;
const control_bit: u32 = 1 << 2;
const mod1_bit: u32 = 1 << 3;
const mod2_bit: u32 = 1 << 4;
const mod4_bit: u32 = 1 << 6;
const real_mask: u32 = 0xff;

const real_names = [_][]const u8{ "Shift", "Lock", "Control", "Mod1", "Mod2", "Mod3", "Mod4", "Mod5" };

pub const Keymap = struct {
    /// By key code; a key without symbols has no groups.
    keys: []Key,
    types: []Type,
    /// The modifiers the UI sees, as masks of the compositor's bits.
    shift: u32,
    lock: u32,
    control: u32,
    alt: u32,
    super: u32,
    num_lock: u32,

    pub const Key = struct {
        groups: u8 = 0,
        repeats: bool = true,
        group: [max_groups]Group = undefined,
    };

    pub const Group = struct {
        /// Index in `types`; `one_level` when the keymap lacks the type.
        type: u8,
        levels: u8,
        syms: [max_levels]u32,
    };

    pub const one_level: u8 = 0xff;

    pub const Type = struct {
        /// The modifiers that choose the level.
        mask: u32,
        len: u8 = 0,
        entries: [max_entries]Entry = undefined,
    };

    pub const Entry = struct { mask: u32, level: u8 };

    pub fn deinit(km: *Keymap, gpa: Allocator) void {
        gpa.free(km.keys);
        gpa.free(km.types);
        km.* = undefined;
    }

    /// What a key types in a modifier state.
    pub const Lookup = struct {
        /// The keysym of the level the modifiers choose (Caps Lock applied).
        sym: u32,
        /// The keysym of the key's first level, in the same group: what the key is named.
        base: u32,
        repeats: bool,
    };

    /// The keysyms of `keycode` (XKB's) with modifiers `mods` in layout `group`; null for a
    /// key without symbols.
    pub fn lookup(km: *const Keymap, keycode: u32, mods: u32, group: u32) ?Lookup {
        if (keycode >= km.keys.len) return null;
        const k = &km.keys[keycode];
        if (k.groups == 0) return null;
        const g = &k.group[group % k.groups];
        var level: u8 = 0;
        var lock_used = false;
        if (g.type != one_level) {
            const t = &km.types[g.type];
            const active = mods & t.mask;
            for (t.entries[0..t.len]) |e| {
                if (e.mask == active) {
                    level = e.level;
                    break;
                }
            }
            lock_used = t.mask & km.lock != 0;
        }
        var sym = if (level < g.levels) g.syms[level] else keysym.no_symbol;
        if (!lock_used and mods & km.lock != 0) sym = keysym.toUpper(sym);
        return .{ .sym = sym, .base = if (g.levels > 0) g.syms[0] else keysym.no_symbol, .repeats = k.repeats };
    }

    pub fn modifiers(km: *const Keymap, mods: u32) event.Modifiers {
        return .{
            .shift = mods & km.shift != 0,
            .ctrl = mods & km.control != 0,
            .alt = mods & km.alt != 0,
            .super = mods & km.super != 0,
            .caps_lock = mods & km.lock != 0,
            .num_lock = mods & km.num_lock != 0,
        };
    }
};

/// Reads a keymap. The bytes may end with NULs (the compositor's own terminator).
pub fn parse(gpa: Allocator, bytes: []const u8) ParseError!Keymap {
    if (bytes.len > max_bytes) return error.TooLarge;
    const end = std.mem.indexOfScalar(u8, bytes, 0) orelse bytes.len;
    for (bytes[end..]) |b| if (b != 0) return error.BadToken;
    var p: Parser = .{ .gpa = gpa, .lex = .{ .src = bytes[0..end] } };
    defer p.deinit();
    try p.keymap();
    return p.finish();
}

const Token = struct {
    tag: Tag,
    text: []const u8,

    const Tag = enum { ident, number, string, key_name, punct, end };

    fn is(t: Token, comptime s: []const u8) bool {
        return (t.tag == .punct or t.tag == .ident) and std.mem.eql(u8, t.text, s);
    }
};

const Lexer = struct {
    src: []const u8,
    at: usize = 0,

    fn next(l: *Lexer) ParseError!Token {
        try l.skipSpace();
        if (l.at >= l.src.len) return .{ .tag = .end, .text = "" };
        const start = l.at;
        const c = l.src[l.at];
        if (std.ascii.isAlphabetic(c) or c == '_') {
            while (l.at < l.src.len and (std.ascii.isAlphanumeric(l.src[l.at]) or l.src[l.at] == '_')) l.at += 1;
            return l.token(.ident, start);
        }
        if (std.ascii.isDigit(c)) {
            while (l.at < l.src.len and (std.ascii.isAlphanumeric(l.src[l.at]) or l.src[l.at] == '.')) l.at += 1;
            return l.token(.number, start);
        }
        if (c == '<') {
            l.at += 1;
            while (l.at < l.src.len and l.src[l.at] != '>') : (l.at += 1) {
                const k = l.src[l.at];
                if (k <= ' ' or k >= 0x7f or l.at - start > 64) return error.BadToken;
            }
            if (l.at >= l.src.len) return error.BadToken;
            l.at += 1;
            return .{ .tag = .key_name, .text = l.src[start + 1 .. l.at - 1] };
        }
        if (c == '"') {
            l.at += 1;
            while (l.at < l.src.len and l.src[l.at] != '"') : (l.at += 1) {
                if (l.src[l.at] == '\\') l.at += 1;
                if (l.at - start > max_token) return error.BadToken;
            }
            if (l.at >= l.src.len) return error.BadToken;
            l.at += 1;
            return .{ .tag = .string, .text = l.src[start + 1 .. l.at - 1] };
        }
        if (std.mem.indexOfScalar(u8, "{}[]();,=+-!.~*/", c) != null) {
            l.at += 1;
            return l.token(.punct, start);
        }
        return error.BadToken;
    }

    fn token(l: *const Lexer, tag: Token.Tag, start: usize) ParseError!Token {
        if (l.at - start > max_token) return error.BadToken;
        return .{ .tag = tag, .text = l.src[start..l.at] };
    }

    fn skipSpace(l: *Lexer) ParseError!void {
        while (l.at < l.src.len) {
            const c = l.src[l.at];
            if (c == ' ' or c == '\t' or c == '\n' or c == '\r') {
                l.at += 1;
            } else if (c == '#' or (c == '/' and l.peekIs(1, '/'))) {
                while (l.at < l.src.len and l.src[l.at] != '\n') l.at += 1;
            } else if (c == '/' and l.peekIs(1, '*')) {
                const close = std.mem.indexOfPos(u8, l.src, l.at + 2, "*/") orelse return error.BadToken;
                l.at = close + 2;
            } else return;
        }
    }

    fn peekIs(l: *const Lexer, ahead: usize, c: u8) bool {
        return l.at + ahead < l.src.len and l.src[l.at + ahead] == c;
    }
};

const Predicate = enum { none_of, any_of_or_none, any_of, all_of, exactly };

const Interpret = struct {
    /// Null: `Any`.
    sym: ?u32,
    predicate: Predicate,
    mask: u32,
    vmod: ?u5,
};

/// A key as the symbols section gives it, before types and modifiers are resolved.
const RawKey = struct {
    defined: bool = false,
    groups: u8 = 0,
    levels: [max_groups]u8 = @splat(0),
    syms: [max_groups][max_levels]u32 = undefined,
    type_names: [max_groups]?[]const u8 = @splat(null),
    repeat: ?bool = null,
    vmods: ?u32 = null,
    modmap: u8 = 0,
};

const RawType = struct {
    name: []const u8,
    mods: u32,
    len: u8 = 0,
    entries: [max_entries]struct { mods: u32, level: u8 } = undefined,
};

const Parser = struct {
    gpa: Allocator,
    lex: Lexer,
    peeked: ?Token = null,

    /// Names and aliases, the first of each kept; counted against `max_key_names`.
    key_names: std.StringHashMapUnmanaged(u32) = .empty,
    aliases: std.StringHashMapUnmanaged([]const u8) = .empty,
    name_count: u32 = 0,
    alias_count: u32 = 0,
    vmod_names: [max_virtual][]const u8 = undefined,
    vmod_explicit: [max_virtual]?u32 = @splat(null),
    vmod_count: u8 = 0,
    types: std.ArrayList(RawType) = .empty,
    interprets: std.ArrayList(Interpret) = .empty,
    keys: ?[]RawKey = null,
    /// `modifier_map` entries naming a keysym, resolved once every key is read.
    modmap_syms: std.ArrayList(struct { sym: u32, mod: u3 }) = .empty,

    fn deinit(p: *Parser) void {
        p.key_names.deinit(p.gpa);
        p.aliases.deinit(p.gpa);
        p.types.deinit(p.gpa);
        p.interprets.deinit(p.gpa);
        p.modmap_syms.deinit(p.gpa);
        if (p.keys) |k| p.gpa.free(k);
    }

    fn next(p: *Parser) ParseError!Token {
        if (p.peeked) |t| {
            p.peeked = null;
            return t;
        }
        return p.lex.next();
    }

    fn peek(p: *Parser) ParseError!Token {
        if (p.peeked == null) p.peeked = try p.lex.next();
        return p.peeked.?;
    }

    fn expect(p: *Parser, comptime s: []const u8) ParseError!void {
        if (!(try p.next()).is(s)) return error.BadSyntax;
    }

    fn accept(p: *Parser, comptime s: []const u8) ParseError!bool {
        if ((try p.peek()).is(s)) {
            _ = try p.next();
            return true;
        }
        return false;
    }

    fn expectTag(p: *Parser, tag: Token.Tag) ParseError!Token {
        const t = try p.next();
        if (t.tag != tag) return error.BadSyntax;
        return t;
    }

    fn keymap(p: *Parser) ParseError!void {
        if (!(try p.next()).is("xkb_keymap")) return error.BadSyntax;
        if ((try p.peek()).tag == .string) _ = try p.next();
        try p.expect("{");
        while (!try p.accept("}")) {
            const t = try p.next();
            if (t.tag != .ident) return error.BadSyntax;
            if ((try p.peek()).tag == .string) _ = try p.next();
            try p.expect("{");
            const Section = enum { keycodes, types, compat, symbols, other };
            const eql = std.mem.eql;
            const section: Section = if (eql(u8, t.text, "xkb_keycodes"))
                .keycodes
            else if (eql(u8, t.text, "xkb_types"))
                .types
            else if (eql(u8, t.text, "xkb_compatibility") or eql(u8, t.text, "xkb_compat") or eql(u8, t.text, "xkb_compatibility_map"))
                .compat
            else if (eql(u8, t.text, "xkb_symbols"))
                .symbols
            else
                .other;
            if (section == .other) {
                try p.skipUntilClose('{');
            } else while (!try p.accept("}")) switch (section) {
                .keycodes => try p.keycodeStatement(),
                .types => try p.typesStatement(),
                .compat => try p.compatStatement(),
                .symbols => try p.symbolsStatement(),
                .other => unreachable,
            };
            try p.expect(";");
        }
        _ = try p.accept(";");
        if ((try p.next()).tag != .end) return error.BadSyntax;
    }

    /// Skips tokens through the bracket that closes `open` (already consumed); brackets
    /// inside must pair up.
    fn skipUntilClose(p: *Parser, open: u8) ParseError!void {
        var stack: [max_depth]u8 = undefined;
        stack[0] = closerOf(open);
        var d: usize = 1;
        while (d > 0) {
            const t = try p.next();
            if (t.tag == .end) return error.BadSyntax;
            if (t.tag != .punct) continue;
            const c = t.text[0];
            switch (c) {
                '{', '[', '(' => {
                    if (d >= max_depth) return error.TooDeep;
                    stack[d] = closerOf(c);
                    d += 1;
                },
                '}', ']', ')' => {
                    if (c != stack[d - 1]) return error.BadSyntax;
                    d -= 1;
                },
                else => {},
            }
        }
    }

    fn closerOf(open: u8) u8 {
        return switch (open) {
            '{' => '}',
            '[' => ']',
            else => ')',
        };
    }

    /// Skips the rest of a statement, through its `;`.
    fn skipStatement(p: *Parser) ParseError!void {
        while (true) {
            const t = try p.next();
            if (t.tag == .end) return error.BadSyntax;
            if (t.tag != .punct) continue;
            switch (t.text[0]) {
                ';' => return,
                '{', '[', '(' => try p.skipUntilClose(t.text[0]),
                '}', ']', ')' => return error.BadSyntax,
                else => {},
            }
        }
    }

    fn keycodeStatement(p: *Parser) ParseError!void {
        const t = try p.next();
        if (t.tag == .key_name) {
            try p.expect("=");
            const code = try number(try p.expectTag(.number));
            try p.expect(";");
            if (p.name_count >= max_key_names) return error.TooMany;
            p.name_count += 1;
            if (!p.key_names.contains(t.text)) try p.key_names.put(p.gpa, t.text, code);
        } else if (t.is("alias")) {
            const alias = try p.expectTag(.key_name);
            try p.expect("=");
            const real = try p.expectTag(.key_name);
            try p.expect(";");
            if (p.alias_count >= max_key_names) return error.TooMany;
            p.alias_count += 1;
            if (!p.aliases.contains(alias.text)) try p.aliases.put(p.gpa, alias.text, real.text);
        } else if (t.tag == .punct) {
            return error.BadSyntax;
        } else try p.skipStatement();
    }

    fn typesStatement(p: *Parser) ParseError!void {
        const t = try p.next();
        if (t.is("virtual_modifiers")) return p.virtualModifiers();
        if (!t.is("type") or (try p.peek()).is(".")) {
            if (t.tag == .punct) return error.BadSyntax;
            return p.skipStatement();
        }
        const name = try p.expectTag(.string);
        try p.expect("{");
        if (p.types.items.len >= max_types) return error.TooMany;
        var ty: RawType = .{ .name = name.text, .mods = 0 };
        while (!try p.accept("}")) {
            const field = try p.expectTag(.ident);
            if (std.ascii.eqlIgnoreCase(field.text, "modifiers")) {
                try p.expect("=");
                ty.mods = try p.mask(";");
                try p.expect(";");
            } else if (std.ascii.eqlIgnoreCase(field.text, "map")) {
                try p.expect("[");
                const mods = try p.mask("]");
                try p.expect("]");
                try p.expect("=");
                const level = try p.levelValue();
                try p.expect(";");
                if (ty.len >= max_entries) return error.TooMany;
                ty.entries[ty.len] = .{ .mods = mods, .level = level };
                ty.len += 1;
            } else try p.skipStatement();
        }
        try p.expect(";");
        try p.types.append(p.gpa, ty);
    }

    /// `Level3` or `3`, as an index from 0.
    fn levelValue(p: *Parser) ParseError!u8 {
        const t = try p.next();
        const digits = switch (t.tag) {
            .number => t.text,
            .ident => if (t.text.len > 5 and std.ascii.eqlIgnoreCase(t.text[0..5], "level")) t.text[5..] else return error.BadSyntax,
            else => return error.BadSyntax,
        };
        const n = std.fmt.parseInt(u8, digits, 10) catch return error.BadSyntax;
        if (n < 1 or n > max_levels) return error.BadSyntax;
        return n - 1;
    }

    /// `virtual_modifiers A, B = mask, ...;`
    fn virtualModifiers(p: *Parser) ParseError!void {
        while (true) {
            const name = try p.expectTag(.ident);
            var explicit: ?u32 = null;
            if (try p.accept("=")) explicit = try p.mask(",;");
            if (p.vmodIndex(name.text) == null and realIndex(name.text) == null) {
                if (p.vmod_count >= max_virtual) return error.TooMany;
                p.vmod_names[p.vmod_count] = name.text;
                p.vmod_explicit[p.vmod_count] = explicit;
                p.vmod_count += 1;
            } else if (explicit) |e| {
                if (p.vmodIndex(name.text)) |i| p.vmod_explicit[i] = e;
            }
            if (try p.accept(";")) return;
            try p.expect(",");
        }
    }

    fn vmodIndex(p: *const Parser, name: []const u8) ?u5 {
        for (p.vmod_names[0..p.vmod_count], 0..) |n, i| {
            if (std.ascii.eqlIgnoreCase(n, name)) return @intCast(i);
        }
        return null;
    }

    /// Modifier names joined by `+` (`none`, `all`, numbers too), up to one of `stops`.
    /// Bits: real modifiers 0-7, virtual ones from 8.
    fn mask(p: *Parser, comptime stops: []const u8) ParseError!u32 {
        var m: u32 = 0;
        while (true) {
            const t = try p.next();
            switch (t.tag) {
                .ident => {
                    if (std.ascii.eqlIgnoreCase(t.text, "none")) {} else if (std.ascii.eqlIgnoreCase(t.text, "all")) {
                        m = 0xffff_ffff;
                    } else if (realIndex(t.text)) |i| {
                        m |= @as(u32, 1) << i;
                    } else if (p.vmodIndex(t.text)) |i| {
                        m |= @as(u32, 1) << (@as(u5, 8) + i);
                    } else return error.BadSyntax;
                },
                .number => m |= try number(t),
                else => return error.BadSyntax,
            }
            const n = try p.peek();
            if (n.tag == .punct and std.mem.indexOfScalar(u8, stops, n.text[0]) != null) return m;
            try p.expect("+");
        }
    }

    fn compatStatement(p: *Parser) ParseError!void {
        const t = try p.next();
        if (t.is("virtual_modifiers")) return p.virtualModifiers();
        if (!t.is("interpret") or (try p.peek()).is(".")) {
            if (t.tag == .punct) return error.BadSyntax;
            return p.skipStatement();
        }
        var it: Interpret = .{ .sym = null, .predicate = .any_of_or_none, .mask = 0xffff_ffff, .vmod = null };
        const s = try p.next();
        switch (s.tag) {
            .ident => if (!std.mem.eql(u8, s.text, "Any")) {
                it.sym = keysym.fromName(s.text) orelse keysym.no_symbol;
            },
            .number => it.sym = try symNumber(s),
            else => return error.BadSyntax,
        }
        if (try p.accept("+")) {
            const pred = try p.expectTag(.ident);
            const eq = std.ascii.eqlIgnoreCase;
            it.predicate = if (eq(pred.text, "NoneOf")) .none_of else if (eq(pred.text, "AnyOfOrNone")) .any_of_or_none else if (eq(pred.text, "AnyOf")) .any_of else if (eq(pred.text, "AllOf")) .all_of else if (eq(pred.text, "Exactly")) .exactly else return error.BadSyntax;
            try p.expect("(");
            it.mask = try p.mask(")");
            try p.expect(")");
        }
        try p.expect("{");
        while (!try p.accept("}")) {
            const field = try p.next();
            if (field.tag == .ident and (std.ascii.eqlIgnoreCase(field.text, "virtualModifier") or std.ascii.eqlIgnoreCase(field.text, "virtualMod"))) {
                try p.expect("=");
                const v = try p.expectTag(.ident);
                it.vmod = p.vmodIndex(v.text) orelse return error.BadSyntax;
                try p.expect(";");
            } else if (field.tag == .ident) {
                try p.skipStatement();
            } else return error.BadSyntax;
        }
        try p.expect(";");
        if (p.interprets.items.len >= max_interprets) return error.TooMany;
        try p.interprets.append(p.gpa, it);
    }

    fn symbolsStatement(p: *Parser) ParseError!void {
        const t = try p.next();
        if (t.is("virtual_modifiers")) return p.virtualModifiers();
        if (t.is("key") and !(try p.peek()).is(".")) return p.keyStatement();
        if (t.is("modifier_map") or t.is("modMap") or t.is("mod_map")) return p.modmapStatement();
        if (t.tag == .punct) return error.BadSyntax;
        return p.skipStatement();
    }

    fn rawKeys(p: *Parser) ParseError![]RawKey {
        if (p.keys == null) {
            const k = try p.gpa.alloc(RawKey, max_keycode + 1);
            @memset(k, .{});
            p.keys = k;
        }
        return p.keys.?;
    }

    /// The key code of a name (or of an alias of one); null for a name never given a code.
    fn keycodeOf(p: *const Parser, name: []const u8) ?u32 {
        if (p.key_names.get(name)) |code| return code;
        return p.key_names.get(p.aliases.get(name) orelse return null);
    }

    fn keyStatement(p: *Parser) ParseError!void {
        const name = try p.expectTag(.key_name);
        try p.expect("{");
        var k: RawKey = .{ .defined = true };
        var bare: u8 = 0;
        while (!try p.accept("}")) {
            const t = try p.peek();
            if (t.is("[")) {
                if (bare < max_groups) try p.symbolList(&k, bare) else try p.skipValue();
                bare +|= 1;
            } else if (t.tag == .ident) {
                _ = try p.next();
                const eq = std.ascii.eqlIgnoreCase;
                var group: ?u8 = null;
                var has_index = false;
                if (try p.accept("[")) {
                    has_index = true;
                    group = try groupIndex(try p.next());
                    try p.expect("]");
                }
                try p.expect("=");
                if (eq(t.text, "type")) {
                    const s = try p.expectTag(.string);
                    if (has_index) {
                        if (group) |g| k.type_names[g] = s.text;
                    } else k.type_names = @splat(s.text);
                } else if (eq(t.text, "symbols")) {
                    if (!has_index) return error.BadSyntax;
                    if (group) |g| try p.symbolList(&k, g) else try p.skipValue();
                } else if (eq(t.text, "repeat") or eq(t.text, "repeats")) {
                    const v = try p.expectTag(.ident);
                    if (eq(v.text, "yes") or eq(v.text, "true") or eq(v.text, "on")) {
                        k.repeat = true;
                    } else if (eq(v.text, "no") or eq(v.text, "false") or eq(v.text, "off")) {
                        k.repeat = false;
                    } else k.repeat = null;
                } else if (eq(t.text, "vmods") or eq(t.text, "virtualMods") or eq(t.text, "virtualModifiers")) {
                    k.vmods = try p.mask(",}") & ~real_mask;
                } else try p.skipValue();
            } else return error.BadSyntax;
            if (!try p.accept(",")) {
                if (!(try p.peek()).is("}")) return error.BadSyntax;
            }
        }
        try p.expect(";");
        const code = p.keycodeOf(name.text) orelse return;
        if (code > max_keycode) return;
        const keys = try p.rawKeys();
        k.modmap = keys[code].modmap;
        keys[code] = k;
    }

    /// One value of a key's field: a list, or tokens up to the next `,` or `}`.
    fn skipValue(p: *Parser) ParseError!void {
        while (true) {
            const t = try p.peek();
            if (t.tag == .end) return error.BadSyntax;
            if (t.tag == .punct) switch (t.text[0]) {
                ',', '}' => return,
                ';', ']', ')' => return error.BadSyntax,
                '[', '{', '(' => {
                    _ = try p.next();
                    try p.skipUntilClose(t.text[0]);
                    continue;
                },
                else => {},
            };
            _ = try p.next();
        }
    }

    /// `[ sym, sym, ... ]` into group `g`.
    fn symbolList(p: *Parser, k: *RawKey, g: u8) ParseError!void {
        try p.expect("[");
        var n: u8 = 0;
        var syms: [max_levels]u32 = @splat(keysym.no_symbol);
        if (!try p.accept("]")) while (true) {
            var sym: u32 = keysym.no_symbol;
            const t = try p.next();
            switch (t.tag) {
                .ident => sym = keysym.fromName(t.text) orelse keysym.no_symbol,
                .number => sym = try symNumber(t),
                .punct => if (t.is("{")) {
                    // Several keysyms on one level: not one character, so none here.
                    try p.skipUntilClose('{');
                } else return error.BadSyntax,
                else => return error.BadSyntax,
            }
            if (n < max_levels) syms[n] = sym;
            n +|= 1;
            if (try p.accept("]")) break;
            try p.expect(",");
        };
        k.syms[g] = syms;
        k.levels[g] = @min(n, max_levels);
        k.groups = @max(k.groups, g + 1);
    }

    /// `modifier_map Mod1 { <LALT>, Alt_L };`
    fn modmapStatement(p: *Parser) ParseError!void {
        const m = try p.expectTag(.ident);
        const mod = realIndex(m.text) orelse return error.BadSyntax;
        try p.expect("{");
        if (!try p.accept("}")) while (true) {
            const t = try p.next();
            switch (t.tag) {
                .key_name => if (p.keycodeOf(t.text)) |code| if (code <= max_keycode) {
                    const keys = try p.rawKeys();
                    keys[code].modmap |= @as(u8, 1) << mod;
                },
                .ident => if (keysym.fromName(t.text)) |s| try p.modmapSym(s, mod),
                .number => try p.modmapSym(try symNumber(t), mod),
                else => return error.BadSyntax,
            }
            if (try p.accept("}")) break;
            try p.expect(",");
        };
        try p.expect(";");
    }

    fn modmapSym(p: *Parser, sym: u32, mod: u3) ParseError!void {
        if (p.modmap_syms.items.len >= max_key_names) return error.TooMany;
        try p.modmap_syms.append(p.gpa, .{ .sym = sym, .mod = mod });
    }

    /// Resolves names, virtual modifiers and types into the keymap.
    fn finish(p: *Parser) ParseError!Keymap {
        const raw = try p.rawKeys();
        // A keysym in the modifier map names the first key that has it.
        for (p.modmap_syms.items) |e| {
            find: for (raw) |*k| for (0..k.groups) |g| for (k.syms[g][0..k.levels[g]]) |s| {
                if (s == e.sym) {
                    k.modmap |= @as(u8, 1) << e.mod;
                    break :find;
                }
            };
        }

        // Virtual modifiers take the real ones of the keys their interprets match.
        var mapping: [max_virtual]u32 = @splat(0);
        for (raw) |*k| {
            if (!k.defined) continue;
            var vmods: u32 = 0;
            if (k.vmods) |v| {
                vmods = v >> 8;
            } else if (k.groups > 0 and k.levels[0] > 0) {
                if (p.interpretFor(k.syms[0][0], k.modmap)) |it| if (it.vmod) |v| {
                    vmods = @as(u32, 1) << v;
                };
            }
            for (0..p.vmod_count) |i| if (vmods & (@as(u32, 1) << @intCast(i)) != 0) {
                mapping[i] |= k.modmap;
            };
        }
        // Stated as a mask of the compositor's bits (`Hyper=0x4000`: a bit of its own).
        for (p.vmod_explicit[0..p.vmod_count], 0..) |e, i| if (e) |m| {
            mapping[i] = m;
        };

        const types = try p.gpa.alloc(Keymap.Type, p.types.items.len);
        errdefer p.gpa.free(types);
        for (p.types.items, types) |rt, *t| {
            t.* = .{ .mask = p.resolve(rt.mods, &mapping) };
            for (rt.entries[0..rt.len]) |e| {
                const m = p.resolve(e.mods, &mapping);
                // An entry of virtual modifiers bound to nothing never applies.
                if (m == 0 and e.mods != 0) continue;
                t.entries[t.len] = .{ .mask = m & t.mask, .level = e.level };
                t.len += 1;
            }
        }

        var highest: usize = 0;
        for (raw, 0..) |k, i| if (k.groups > 0) {
            highest = i;
        };
        const keys = try p.gpa.alloc(Keymap.Key, highest + 1);
        errdefer p.gpa.free(keys);
        for (keys, raw[0..keys.len]) |*k, *r| {
            k.* = .{ .groups = r.groups };
            var modifier = false;
            for (0..r.groups) |g| {
                const levels = r.levels[g];
                const syms = r.syms[g];
                const name = r.type_names[g] orelse automaticType(syms[0..levels]);
                k.group[g] = .{ .type = p.typeIndex(name, syms[0..levels]), .levels = levels, .syms = syms };
                if (levels > 0 and keysym.isModifier(syms[0])) modifier = true;
            }
            k.repeats = r.repeat orelse !modifier;
        }

        const vmask = struct {
            fn of(pp: *const Parser, map: *const [max_virtual]u32, name: []const u8, fallback: u32) u32 {
                const i = pp.vmodIndex(name) orelse return fallback;
                return if (map[i] != 0) map[i] else fallback;
            }
        }.of;
        return .{
            .keys = keys,
            .types = types,
            .shift = shift_bit,
            .lock = lock_bit,
            .control = control_bit,
            .alt = vmask(p, &mapping, "Alt", mod1_bit),
            .super = vmask(p, &mapping, "Super", mod4_bit),
            .num_lock = vmask(p, &mapping, "NumLock", mod2_bit),
        };
    }

    /// Real modifiers, and those virtual ones are bound to.
    fn resolve(p: *const Parser, mods: u32, mapping: *const [max_virtual]u32) u32 {
        var m = mods & real_mask;
        for (0..p.vmod_count) |i| {
            if (mods & (@as(u32, 1) << @intCast(8 + i)) != 0) m |= mapping[i];
        }
        return m;
    }

    /// The first interpret for `sym` whose condition the key's modifier map meets: those
    /// naming the keysym first, then `Any`.
    fn interpretFor(p: *const Parser, sym: u32, modmap: u8) ?Interpret {
        for ([2]bool{ true, false }) |specific| {
            for (p.interprets.items) |it| {
                if (specific) {
                    if (it.sym == null or it.sym.? != sym) continue;
                } else if (it.sym != null) continue;
                const m = it.mask & real_mask;
                const ok = switch (it.predicate) {
                    .none_of => modmap & m == 0,
                    .any_of_or_none => modmap == 0 or modmap & m != 0,
                    .any_of => modmap & m != 0,
                    .all_of => modmap & m == m,
                    .exactly => modmap == m,
                };
                if (ok) return it;
            }
        }
        return null;
    }

    fn typeIndex(p: *const Parser, name: []const u8, syms: []const u32) u8 {
        for (p.types.items, 0..) |t, i| if (std.mem.eql(u8, t.name, name)) return @intCast(i);
        // A type the keymap lacks: the automatic one, if it has that.
        const auto = automaticType(syms);
        for (p.types.items, 0..) |t, i| if (std.mem.eql(u8, t.name, auto)) return @intCast(i);
        return Keymap.one_level;
    }
};

/// The type XKB gives a key whose symbols name none.
fn automaticType(syms: []const u32) []const u8 {
    const at = struct {
        fn get(s: []const u32, i: usize) u32 {
            return if (i < s.len) s[i] else keysym.no_symbol;
        }
    }.get;
    const pair01 = keysym.isLower(at(syms, 0)) and keysym.isUpper(at(syms, 1));
    const keypad = keysym.isKeypad(at(syms, 0)) or keysym.isKeypad(at(syms, 1));
    if (syms.len <= 1) return "ONE_LEVEL";
    if (syms.len == 2) {
        if (pair01) return "ALPHABETIC";
        if (keypad) return "KEYPAD";
        return "TWO_LEVEL";
    }
    if (pair01) {
        if (keysym.isLower(at(syms, 2)) and keysym.isUpper(at(syms, 3))) return "FOUR_LEVEL_ALPHABETIC";
        return "FOUR_LEVEL_SEMIALPHABETIC";
    }
    if (keypad) return "FOUR_LEVEL_KEYPAD";
    return "FOUR_LEVEL";
}

fn realIndex(name: []const u8) ?u3 {
    for (real_names, 0..) |n, i| if (std.ascii.eqlIgnoreCase(n, name)) return @intCast(i);
    if (std.ascii.eqlIgnoreCase(name, "Ctrl")) return 2;
    return null;
}

/// `Group2` or `2`, as an index from 0; null for a group beyond those kept.
fn groupIndex(t: Token) ParseError!?u8 {
    const digits = switch (t.tag) {
        .number => t.text,
        .ident => if (t.text.len > 5 and std.ascii.eqlIgnoreCase(t.text[0..5], "group")) t.text[5..] else return error.BadSyntax,
        else => return error.BadSyntax,
    };
    const n = std.fmt.parseInt(u8, digits, 10) catch return error.BadSyntax;
    if (n < 1) return error.BadSyntax;
    return if (n <= max_groups) n - 1 else null;
}

fn number(t: Token) ParseError!u32 {
    if (t.tag != .number) return error.BadSyntax;
    if (t.text.len > 2 and t.text[0] == '0' and (t.text[1] == 'x' or t.text[1] == 'X')) {
        return std.fmt.parseInt(u32, t.text[2..], 16) catch error.BadSyntax;
    }
    return std.fmt.parseInt(u32, t.text, 10) catch error.BadSyntax;
}

/// A keysym written as a number: one digit is that digit's keysym, the rest are codes.
fn symNumber(t: Token) ParseError!u32 {
    if (t.text.len == 1) return t.text[0];
    return number(t);
}
