const std = @import("std");
const core = @import("bz_core");
const xkb = @import("../xkb.zig");
const keysym = @import("../keysym.zig");
const testing = std.testing;
const Allocator = std.mem.Allocator;

/// Keycodes of the keys the tests press (XKB's: Linux input codes plus 8).
const ae01 = 10;
const ad01 = 24;
const ac01 = 38;
const ac10 = 47;
const lfsh = 50;
const lalt = 64;
const caps = 66;
const kp7 = 79;
const lvl3 = 92;
const lwin = 133;
const esc = 9;

const shift: u32 = 1 << 0;
const lock: u32 = 1 << 1;
const ctrl: u32 = 1 << 2;
const mod1: u32 = 1 << 3;
const mod2: u32 = 1 << 4;
const mod4: u32 = 1 << 6;
const mod5: u32 = 1 << 7;

/// The shape xkbcommon has long written: keysyms by name, levels as `Level2`, types left
/// to the automatic choice.
const named =
    \\xkb_keymap {
    \\xkb_keycodes "evdev+aliases(qwerty)" {
    \\    minimum = 8;
    \\    maximum = 255;
    \\    <ESC> = 9;
    \\    <AE01> = 10;
    \\    <AD01> = 24;
    \\    <AC01> = 38;
    \\    <AC10> = 47;
    \\    <LFSH> = 50;
    \\    <LALT> = 64;
    \\    <CAPS> = 66;
    \\    <KP7> = 79;
    \\    <LVL3> = 92;
    \\    <NMLK> = 77;
    \\    <LWIN> = 133;
    \\    indicator 1 = "Caps Lock";
    \\    alias <ALGR> = <LVL3>;
    \\};
    \\xkb_types "complete" {
    \\    virtual_modifiers NumLock,Alt,LevelThree,Super;
    \\    type "ONE_LEVEL" { modifiers= none; level_name[Level1]= "Any"; };
    \\    type "TWO_LEVEL" { modifiers= Shift; map[Shift]= Level2; level_name[Level1]= "Base"; };
    \\    type "ALPHABETIC" { modifiers= Shift+Lock; map[Shift]= Level2; map[Lock]= Level2; };
    \\    type "KEYPAD" { modifiers= Shift+NumLock; map[None]= Level1; map[Shift]= Level2;
    \\        map[NumLock]= Level2; map[Shift+NumLock]= Level1; };
    \\    type "FOUR_LEVEL_SEMIALPHABETIC" {
    \\        modifiers= Shift+Lock+LevelThree;
    \\        map[Shift]= Level2; map[Lock]= Level2; map[LevelThree]= Level3;
    \\        map[Shift+LevelThree]= Level4; map[Lock+LevelThree]= Level3;
    \\        preserve[Lock+LevelThree]= Lock;
    \\    };
    \\    type "FOUR_LEVEL" { modifiers= Shift+LevelThree; map[Shift]= Level2;
    \\        map[LevelThree]= Level3; map[Shift+LevelThree]= Level4; };
    \\};
    \\xkb_compatibility "complete" {
    \\    virtual_modifiers NumLock,Alt,LevelThree,Super;
    \\    interpret.useModMapMods= AnyLevel;
    \\    interpret.repeat= False;
    \\    interpret ISO_Level3_Shift+AnyOf(all) { virtualModifier= LevelThree; useModMapMods=level1;
    \\        action= SetMods(modifiers=LevelThree,clearLocks); };
    \\    interpret Alt_L+AnyOf(all) { virtualModifier= Alt; action= SetMods(modifiers=modMapMods,clearLocks); };
    \\    interpret Super_L+AnyOf(all) { virtualModifier= Super; action= SetMods(modifiers=modMapMods); };
    \\    interpret Num_Lock+AnyOf(all) { virtualModifier= NumLock; action= LockMods(modifiers=NumLock); };
    \\    interpret Any+AnyOf(all) { action= SetMods(modifiers=modMapMods,clearLocks); };
    \\    indicator "Caps Lock" { !allowExplicit; whichModState= Locked; modifiers= Lock; };
    \\    // A comment, and another kind:
    \\    /* group 2 = AltGr; */
    \\};
    \\xkb_symbols "pc+it+inet(evdev)" {
    \\    name[group1]="Italian";
    \\    key <ESC> { [ Escape ] };
    \\    key <AE01> { [ 1, exclam, onesuperior, exclamdown ] };
    \\    key <AD01> { [ q, Q, at, Greek_OMEGA ] };
    \\    key <AC01> { [ a, A ] };
    \\    key <AC10> { type[Group1]= "FOUR_LEVEL", symbols[Group1]= [ ograve, ccedilla, at, U2020 ] };
    \\    key <LFSH> { [ Shift_L ] };
    \\    key <LALT> { [ Alt_L, Meta_L ] };
    \\    key <CAPS> { repeat= No, [ Caps_Lock ] };
    \\    key <KP7> { [ KP_Home, KP_7 ] };
    \\    key <ALGR> { type= "ONE_LEVEL", symbols[Group1]= [ ISO_Level3_Shift ] };
    \\    key <LWIN> { [ Super_L ] };
    \\    key <NMLK> { [ Num_Lock ] };
    \\    modifier_map Shift { <LFSH> };
    \\    modifier_map Lock { Caps_Lock };
    \\    modifier_map Mod1 { <LALT> };
    \\    modifier_map Mod2 { Num_Lock };
    \\    modifier_map Mod4 { <LWIN> };
    \\    modifier_map Mod5 { <LVL3> };
    \\};
    \\xkb_geometry "pc(pc105)" { width= 470; shape "NORM" { { [ 18, 18 ] }, { [ 2, 1 ], [ 16, 16 ] } }; };
    \\};
;

/// The shape newer writers use: keysyms and levels as numbers, a virtual modifier with a
/// bit of its own, two layouts.
const numeric =
    \\xkb_keymap {
    \\xkb_keycodes "evdev" { <AD01> = 24; <AC01> = 38; <LFSH> = 50; <HYPR> = 207; };
    \\xkb_types "complete" {
    \\    virtual_modifiers NumLock,Alt,LevelThree,Super,LevelFive,Meta,Hyper=0x4000;
    \\    type "ALPHABETIC" { modifiers= Shift+Lock; map[Shift]= 2; map[Lock]= 2; };
    \\    type "PC_HYPER_LEVEL2" { modifiers= Hyper; map[Hyper]= 2; };
    \\};
    \\xkb_compatibility "complete" {
    \\    virtual_modifiers NumLock,Alt,LevelThree,Super,LevelFive,Meta,Hyper=0x4000;
    \\    interpret 0xffe9+AnyOf(all) { virtualModifier= Alt; };
    \\};
    \\xkb_symbols "us,ru" {
    \\    key <AD01> { type= "ALPHABETIC", symbols[1]= [ 0x71, 0x51 ], symbols[2]= [ 0x1000439, 0x1000419 ] };
    \\    key <AC01> { [ 0x61, 0x41 ] };
    \\    key <LFSH> { [ 0xffe1 ] };
    \\    key <HYPR> { type= "PC_HYPER_LEVEL2", [ 0x78, 0x58 ] };
    \\};
    \\};
;

fn sym(km: *const xkb.Keymap, code: u32, mods: u32) u32 {
    return km.lookup(code, mods, 0).?.sym;
}

test "xkb: a keymap by names chooses levels as XKB does" {
    var km = try xkb.parse(testing.allocator, named);
    defer km.deinit(testing.allocator);

    try testing.expectEqual('q', sym(&km, ad01, 0));
    try testing.expectEqual('Q', sym(&km, ad01, shift));
    try testing.expectEqual('Q', sym(&km, ad01, lock));
    // AltGr is LevelThree, which the modifier map ties to Mod5.
    try testing.expectEqual('@', sym(&km, ad01, mod5));
    try testing.expectEqual('@', sym(&km, ad01, mod5 | lock));
    // A name the list lacks is no symbol.
    try testing.expectEqual(keysym.no_symbol, sym(&km, ad01, mod5 | shift));
    // Modifiers the type does not use change nothing.
    try testing.expectEqual('q', sym(&km, ad01, ctrl | mod1));
    try testing.expectEqual('q', km.lookup(ad01, mod5, 0).?.base);

    // Automatic types: a lower and upper case pair is alphabetic, the keypad is a keypad.
    try testing.expectEqual('A', sym(&km, ac01, lock));
    try testing.expectEqual('1', sym(&km, ae01, lock));
    try testing.expectEqual('!', sym(&km, ae01, shift));
    try testing.expectEqual(0xff95, sym(&km, kp7, 0));
    try testing.expectEqual(keysym.kp_0 + 7, sym(&km, kp7, mod2));
    try testing.expectEqual(0xff95, sym(&km, kp7, mod2 | shift));

    // An explicit type; Caps Lock, unused by it, still capitalises (Latin-1).
    try testing.expectEqual(0xf2, sym(&km, ac10, 0));
    try testing.expectEqual(0xd2, sym(&km, ac10, lock));
    try testing.expectEqual(0x1002020, sym(&km, ac10, mod5 | shift));

    // The modifiers the UI sees.
    try testing.expectEqual(mod1, km.alt);
    try testing.expectEqual(mod4, km.super);
    try testing.expectEqual(mod2, km.num_lock);
    const m = km.modifiers(shift | ctrl | mod1 | mod4 | lock);
    try testing.expect(m.shift and m.ctrl and m.alt and m.super and m.caps_lock and !m.num_lock);
    try testing.expect(!km.modifiers(mod5).alt);

    // Modifiers do not repeat; a key may say it does not.
    try testing.expect(km.lookup(ad01, 0, 0).?.repeats);
    try testing.expect(!km.lookup(lfsh, 0, 0).?.repeats);
    try testing.expect(!km.lookup(caps, 0, 0).?.repeats);
    try testing.expectEqual(keysym.escape, sym(&km, esc, 0));

    // Keys without symbols, codes out of range.
    try testing.expectEqual(null, km.lookup(11, 0, 0));
    try testing.expectEqual(null, km.lookup(5000, 0, 0));
}

test "xkb: numbers, a modifier of its own and two layouts" {
    var km = try xkb.parse(testing.allocator, numeric ++ "\x00");
    defer km.deinit(testing.allocator);
    const hypr = 207;
    try testing.expectEqual('x', sym(&km, hypr, 0));
    try testing.expectEqual('X', sym(&km, hypr, 0x4000));
    try testing.expectEqual('x', sym(&km, hypr, mod1));

    // Layout 2, and a layout the key lacks wraps round.
    try testing.expectEqual(0x1000439, km.lookup(ad01, 0, 1).?.sym);
    try testing.expectEqual(0x1000419, km.lookup(ad01, shift, 1).?.sym);
    try testing.expectEqual('q', km.lookup(ad01, 0, 2).?.sym);
    try testing.expectEqual('a', km.lookup(ac01, 0, 1).?.sym);
    try testing.expectEqual(0x1000439, km.lookup(ad01, 0, 0xffff_ffff).?.sym);
    // No modifier map for Alt: Mod1 by convention.
    try testing.expectEqual(mod1, km.alt);
}

test "xkb: what is not a keymap is refused" {
    const cases = [_]struct { []const u8, anyerror }{
        .{ "", error.BadSyntax },
        .{ "xkb_keymap {", error.BadSyntax },
        .{ "xkb_keymap { };\n trailing", error.BadSyntax },
        .{ "xkb_keymap { xkb_types { type \"A\" { map[Shift]= Level9; }; }; };", error.BadSyntax },
        .{ "xkb_keymap { xkb_types { type \"A\" { modifiers= Bogus; }; }; };", error.BadSyntax },
        .{ "xkb_keymap { xkb_keycodes { <AB = 3; }; };", error.BadToken },
        .{ "xkb_keymap { xkb_symbols { name[1]=\"open; }; };", error.BadToken },
        .{ "xkb_keymap { /* never closed", error.BadToken },
        .{ "xkb_keymap { xkb_symbols { key <A> { [ a ] }; }; }; \x00x", error.BadToken },
        .{ "xkb_keymap { @ };", error.BadToken },
        .{ "xkb_keymap { xkb_symbols { key <A> { [ a, ] }; }; };", error.BadSyntax },
        .{ "xkb_keymap { xkb_symbols { foo = ( ] ; }; };", error.BadSyntax },
        .{ "xkb_keymap { xkb_compat { interpret a+Sometimes(all) { }; }; };", error.BadSyntax },
    };
    for (cases) |c| try testing.expectError(c[1], xkb.parse(testing.allocator, c[0]));

    const deep = comptime blk: {
        var d: []const u8 = "xkb_keymap { xkb_geometry { ";
        for (0..40) |_| d = d ++ "(";
        for (0..40) |_| d = d ++ ")";
        break :blk d ++ " }; };";
    };
    try testing.expectError(error.TooDeep, xkb.parse(testing.allocator, deep));

    var many: std.ArrayList(u8) = .empty;
    defer many.deinit(testing.allocator);
    try many.appendSlice(testing.allocator, "xkb_keymap { xkb_types {");
    for (0..xkb.max_types + 1) |i| try many.print(testing.allocator, " type \"T{d}\" {{ }};", .{i});
    try many.appendSlice(testing.allocator, " }; };");
    try testing.expectError(error.TooMany, xkb.parse(testing.allocator, many.items));

    const big = try testing.allocator.alloc(u8, xkb.max_bytes + 1);
    defer testing.allocator.free(big);
    @memset(big, ' ');
    try testing.expectError(error.TooLarge, xkb.parse(testing.allocator, big));
}

test "xkb: unknown names and odd forms are taken in stride" {
    const src =
        \\xkb_keymap "x" {
        \\xkb_keycodes { <A> = 38; <B> = 2000; alias <C> = <A>; };
        \\xkb_symbols {
        \\    key <C> { [ SomeFutureKeysym, { a, b }, 0x41 ], actions[1]= [ NoAction() ], repeat= Yes };
        \\    key <B> { [ x ] };
        \\    key <Z> { [ y ] };
        \\    key <A> { type= "MISSING", [ a, A ] };
        \\};
        \\};
    ;
    var km = try xkb.parse(testing.allocator, src);
    defer km.deinit(testing.allocator);
    // The last definition wins; a missing type falls back to the automatic one, absent too.
    try testing.expectEqual('a', sym(&km, 38, shift));
    try testing.expectEqual(39, km.keys.len);
}

test "xkb: keysyms type text and name keys" {
    try testing.expectEqual(0xe8, keysym.fromName("egrave").?);
    try testing.expectEqual(0x20ac, keysym.fromName("EuroSign").?);
    try testing.expectEqual(0x10020ac, keysym.fromName("U20AC").?);
    try testing.expectEqual(0xe8, keysym.fromName("U00E8").?);
    try testing.expectEqual(null, keysym.fromName("Unope"));
    try testing.expectEqual(null, keysym.fromName("U110000"));
    try testing.expectEqual(0xffc9, keysym.fromName("F12").?);

    try testing.expectEqual(0xe8, keysym.toCodepoint(0xe8).?);
    try testing.expectEqual(0x20ac, keysym.toCodepoint(keysym.euro).?);
    try testing.expectEqual(0x20ac, keysym.toCodepoint(0x10020ac).?);
    try testing.expectEqual('7', keysym.toCodepoint(keysym.kp_0 + 7).?);
    try testing.expectEqual(null, keysym.toCodepoint(keysym.ret));
    try testing.expectEqual(null, keysym.toCodepoint(keysym.unicode_base + 0x07));
    try testing.expectEqual(null, keysym.toCodepoint(keysym.unicode_base + 0xd800));
    try testing.expectEqual(null, keysym.toCodepoint(0xfe50));

    try testing.expectEqual(.z, keysym.toKey('z'));
    try testing.expectEqual(.z, keysym.toKey('Z'));
    try testing.expectEqual(.@"5", keysym.toKey('5'));
    try testing.expectEqual(.f12, keysym.toKey(0xffc9));
    // `+` on its own key (Italian, German layouts) zooms in as `=` does on a US one.
    try testing.expectEqual(.equal, keysym.toKey('+'));
    try testing.expectEqual(.equal, keysym.toKey('='));
    try testing.expectEqual(.unknown, keysym.toKey(0xffca));
    try testing.expectEqual(.keypad_7, keysym.toKey(0xff95));
    try testing.expectEqual(.right_alt, keysym.toKey(keysym.level3_shift));
    try testing.expectEqual(.unknown, keysym.toKey(0xe8));

    try testing.expectEqual(.q, keysym.evdevKey(16));
    try testing.expectEqual(.delete, keysym.evdevKey(111));
    try testing.expectEqual(.left_super, keysym.evdevKey(125));
    try testing.expectEqual(.unknown, keysym.evdevKey(400));
}

test "xkb: a key with hundreds of bare lists keeps its first" {
    const gpa = testing.allocator;
    var src: std.ArrayList(u8) = .empty;
    defer src.deinit(gpa);
    try src.appendSlice(gpa, "xkb_keymap { xkb_keycodes { <A> = 38; }; xkb_symbols { key <A> { [ a, A ]");
    for (0..300) |_| try src.appendSlice(gpa, ", [ b ]");
    try src.appendSlice(gpa, " }; }; };");
    var km = try xkb.parse(gpa, src.items);
    defer km.deinit(gpa);
    try testing.expectEqual('a', sym(&km, 38, 0));
}

test "xkb: thousands of names and aliases resolve without a search per name" {
    // 4094 aliases of one name to unknown keys, looked up 20 000 times (each lookup once
    // scanned every alias and, for each, every name).
    const gpa = testing.allocator;
    var src: std.ArrayList(u8) = .empty;
    defer src.deinit(gpa);
    try src.appendSlice(gpa, "xkb_keymap { xkb_keycodes { ");
    for (0..xkb.max_key_names - 2) |i| try src.print(gpa, "<K{d}> = {d}; alias <Q> = <U{d}>; ", .{ i, 8 + i % 1000, i });
    try src.appendSlice(gpa, "<A> = 38; alias <Q> = <A>; alias <R> = <A>; }; xkb_symbols { ");
    for (0..20_000) |_| try src.appendSlice(gpa, "key <Q> { [ q ] }; ");
    try src.appendSlice(gpa, "key <R> { [ r ] }; }; };");
    var km = try xkb.parse(gpa, src.items);
    defer km.deinit(gpa);
    // The first alias of a name is kept, as the first definition of a key name: <Q> is
    // nothing, <R> is <A>.
    try testing.expectEqual('r', sym(&km, 38, 0));
    try testing.expectEqual(39, km.keys.len);
}

fn parseAndUse(gpa: Allocator, bytes: []const u8) !void {
    var km = try xkb.parse(gpa, bytes);
    defer km.deinit(gpa);
    var code: u32 = 0;
    while (code < km.keys.len) : (code += 1) {
        inline for (.{ 0, 1, 2, 0x80, 0x4000, 0xffff_ffff }) |mods| {
            if (km.lookup(code, mods, mods)) |l| std.mem.doNotOptimizeAway(l);
        }
    }
    std.mem.doNotOptimizeAway(km.modifiers(0xff));
}

test "xkb: allocation failures" {
    try core.testing.expectAllocationFailureSafe(parseAndUse, named);
    try core.testing.expectAllocationFailureSafe(parseAndUse, numeric);
    try core.testing.expectAllocationFailureSafe(parseAndUse, "xkb_keymap { xkb_symbols { key <A> { [ a ] }; }; ");
}

test "fuzz xkb keymap" {
    const seeds = [_][]const u8{
        named[0..@min(named.len, core.testing.max_fuzz_input)],
        numeric[0..@min(numeric.len, core.testing.max_fuzz_input)],
        "xkb_keymap { xkb_keycodes { <A> = 9; }; xkb_symbols { key <A> { [ a, A ] }; modifier_map Shift { <A> }; }; };",
        "xkb_keymap { xkb_types { virtual_modifiers X=0x100; type \"T\" { modifiers= Shift+X; map[X]= 2; }; }; };",
    };
    try core.testing.fuzzParser(parseAndUse, &seeds);
}
