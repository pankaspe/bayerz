//! The commands' search (Ctrl+K): everything the place shown can do, found by a few letters of
//! its name, each with its key. A command that has a key is run by pressing it, so it does what
//! the key does, by the same code; the shortcuts' sheet (`shell.sheet`) is the one list of both.
//! What cannot be done now stays in the list, dimmed, saying why.

const std = @import("std");
const Allocator = std.mem.Allocator;
const platform = @import("bz_platform");
const Ui = @import("Ui.zig");
const widgets = @import("widgets.zig");
const shell = @import("shell.zig");
const settings = @import("settings.zig");
const strings = @import("strings.zig");
const Theme = @import("theme.zig").Theme;
const Id = Ui.Id;
const Label = Ui.Label;
const Str = strings.Str;
const Error = Ui.Error;
const Shell = shell.Shell;

/// What a command needs to do something.
pub const Need = enum {
    nothing,
    /// A tab that can be closed; another tab; one seen before, or after.
    closable,
    tabs,
    back,
    forward,
    exporting,
    /// A photo chosen in the Library; its disk connected too; and not shown in a gallery.
    chosen,
    connected,
    trashable,
    exportable,
    /// The Library's photos can be searched.
    searchable,
    /// Photos picked: any, one alone, two or more.
    picked,
    one,
    several,
    /// The photo chosen is of a series.
    series,
    /// A folder above.
    parent,
    /// A layer in focus; one with a name of its own; a mask to show; a mask's panel open, or not.
    layer,
    named_layer,
    mask,
    panel,
    no_panel,
    /// An edit copied.
    copied,
    /// No photos compared: there the key goes to the next one.
    not_comparing,
};

/// The place shown and what is there to act on, as the program knows it.
pub const Context = struct {
    place: shell.Place = .other,
    chosen: bool = false,
    connected: bool = true,
    picked: usize = 0,
    gallery: bool = false,
    series: bool = false,
    parent: bool = false,
    layer: bool = false,
    named_layer: bool = false,
    mask: bool = false,
    panel: bool = false,
    copied: bool = false,
    comparing: bool = false,
    /// What the program can do besides (its modules, its panels).
    extras: []const Extra = &.{},
};

/// A command of the program's own; `show` returns its place in `Context.extras`.
pub const Extra = struct { name: Str, group: Str, why: ?Str = null };

const Run = union(enum) {
    press: shell.Chord,
    command: shell.Command,
    sheet: shell.SheetKind,
    section: settings.Section,
    theme: Theme.Kind,
    tab: u64,
    extra: usize,
};

/// The search, kept by the shell.
pub const State = struct {
    open: bool = false,
    /// Not drawn yet since it opened.
    fresh: bool = false,
    edit: widgets.Edit = .{ .all = false, .limit = 64 },
    /// The row Enter runs, among those shown.
    highlight: usize = 0,
    pointer: ?Ui.Point = null,
    /// What had the focus before; given back when nothing is run.
    before: Id = .none,
    /// Chosen in the last frame, for `run`.
    chosen: ?Run = null,

    pub fn show(st: *State) void {
        st.* = .{ .open = true, .fresh = true };
    }
};

/// A command as the list shows it.
pub const Item = struct {
    name: []const u8,
    group: []const u8,
    /// Its name and group in English, found too when the interface speaks another language.
    english: []const u8 = "",
    key: ?Label = null,
    why: ?Str = null,
    run: Run,
};

/// Does what was chosen in the last frame. Call it first in a frame: a command with a key
/// presses it, for whoever reads that key.
pub fn run(ui: *Ui, s: *Shell) Error!?shell.Command {
    const chosen = s.palette.chosen orelse return null;
    switch (chosen) {
        .press => |c| if (!ui.pressKey(.{ .key = c.key, .action = .press, .mods = c.mods })) {
            ui.requestFrame();
            return null;
        },
        .command => |c| {
            s.palette.chosen = null;
            return c;
        },
        .sheet => |k| s.sheet = k,
        .section => |x| {
            s.section = x;
            try s.openSettings();
        },
        .theme => |k| s.setTheme(k),
        .tab => |key| s.tabs.activate(key),
        .extra => {},
    }
    s.palette.chosen = null;
    ui.requestFrame();
    return null;
}

const row_height = 30;
const rows_shown = 11;
const width = 640;

fn part(s: *const Shell, src: std.builtin.SourceLocation, index: u64) Id {
    return Id.from(s.id, src, index);
}

fn sheetId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn fieldId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn listId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn rowId(s: *const Shell, i: usize) Id {
    return part(s, @src(), i);
}

/// A row's box in the frame just ended (to script clicks).
pub fn rowRect(ui: *const Ui, s: *const Shell, i: usize) ?Ui.Rect {
    return ui.interaction(rowId(s, i)).rect;
}

/// The key that opens and closes the search. Call it before the context is made, after every
/// other sheet: while one is open, the key waits.
pub fn toggle(ui: *Ui, s: *Shell) void {
    const st = &s.palette;
    if (ui.peekKey()) |k| if (k.key == .k and k.mods.ctrl and !k.mods.shift and !k.mods.alt and !k.mods.super and (st.open or ui.popups == 0)) {
        ui.consumeKey();
        if (k.action == .press) {
            if (st.open) close(ui, st) else st.show();
            ui.requestFrame();
        }
    };
}

/// The search over the workspace, while open. Returns the program's own command chosen.
pub fn show(ui: *Ui, s: *Shell, ctx: Context) Error!?usize {
    const st = &s.palette;
    if (!st.open) return null;
    const t = &ui.theme;
    const l = ui.geometry.logical();
    const area: Ui.Rect = .{ .y = s.top(), .w = l.w, .h = @max(l.h - s.top(), 0) };
    var open = true;
    const sh = try widgets.sheet(ui, sheetId(s), &open, .{ .str = .sheet_commands }, .{ .area = area, .width = @min(width, l.w - 32) }) orelse {
        close(ui, st);
        return null;
    };
    const fid = fieldId(s);
    if (st.fresh) st.before = ui.focus;
    // The field keeps the focus: every key is the search's.
    if (st.fresh or ui.focus != fid) ui.setFocus(fid);
    st.fresh = false;

    const page = rows_shown - 1;
    var move: ?enum { up, down, page_up, page_down } = null;
    if (ui.peekKey()) |k| if (k.action != .release) {
        move = switch (k.key) {
            .up => .up,
            .down => .down,
            .page_up => .page_up,
            .page_down => .page_down,
            else => null,
        };
        // Tab would leave the field.
        if (move != null or k.key == .tab) ui.consumeKey();
    };
    const was = st.edit;
    const done = try widgets.textField(ui, fid, &st.edit, .{ .accept = widgets.labelChar, .height = 32 });
    const typed = st.edit.slice();
    const all = try items(ui, s, ctx);
    const found = try search(ui.arena(), all, typed);
    if (!std.mem.eql(u8, was.slice(), typed)) {
        st.highlight = 0;
        try widgets.scrollSet(ui, listId(s), 0);
    }
    const last = found.len -| 1;
    st.highlight = @min(st.highlight, last);
    if (move) |m| {
        st.highlight = switch (m) {
            .up => if (st.highlight == 0) last else st.highlight - 1,
            .down => if (st.highlight >= last) 0 else st.highlight + 1,
            .page_up => st.highlight -| page,
            .page_down => @min(st.highlight + page, last),
        };
        const y: f32 = @floatFromInt(st.highlight * row_height);
        try widgets.scrollReveal(ui, listId(s), y, y + row_height);
        ui.requestFrame();
    }
    // The row under the pointer, when it moves: it does not undo the arrows.
    const p = ui.pointerPos();
    const moved = if (p) |a| (if (st.pointer) |b| a.x != b.x or a.y != b.y else false) else false;
    st.pointer = p;

    var picked: ?usize = if (done orelse false) st.highlight else null;
    // The sheet stands 48 under the bars; its title, field, hint and margins take about 150.
    const height = std.math.clamp(area.h - 48 - 160, 2 * row_height, rows_shown * row_height);
    const sc = try widgets.scroll(ui, listId(s), .{ .height = .px(height) });
    if (found.len == 0) {
        try ui.textIn(.none, try ui.format(.commands_none, &.{typed}), .{ .size = t.text_size, .color = t.text_dim }, .{ .height = .px(row_height), .padding = .xy(8, 0), .align_y = .center });
    }
    const r = sc.rows(found.len, row_height);
    // Before any row is drawn: one above it would still be lit.
    if (moved) for (r.first..r.end) |n| if (ui.interaction(rowId(s, n)).hovered) {
        st.highlight = n;
    };
    if (r.before > 0) try ui.leaf(.none, .{ .height = .px(r.before) });
    for (found[r.first..r.end], r.first..) |i, n| {
        const id = rowId(s, n);
        const in = ui.interaction(id);
        if (in.clicks > 0 and in.button == .left) picked = n;
        try row(ui, id, all[i], n == st.highlight);
    }
    if (r.after > 0) try ui.leaf(.none, .{ .height = .px(r.after) });
    try sc.end();
    try ui.text(.none, .{ .str = .commands_hint }, .{ .size = t.small_size, .color = t.text_dim });
    sh.end();

    if (!open or (done != null and !done.?)) {
        close(ui, st);
        return null;
    }
    const n = picked orelse return null;
    if (n >= found.len) return null;
    const item = all[found[n]];
    st.highlight = n;
    ui.requestFrame();
    // One that cannot be done now says why, and the search stays.
    if (item.why != null) return null;
    st.open = false;
    ui.setFocus(.none);
    if (item.run == .extra) return item.run.extra;
    st.chosen = item.run;
    return null;
}

fn close(ui: *Ui, st: *State) void {
    st.open = false;
    ui.setFocus(st.before);
}

fn row(ui: *Ui, id: Id, item: Item, on: bool) Error!void {
    const t = &ui.theme;
    // The lit row's fill leaves the grey under 4.5:1.
    const grey = if (on) t.text else t.text_dim;
    try ui.open(id, .{ .width = .fill, .height = .px(row_height), .padding = .{ .left = 8, .right = 12 }, .gap = 12, .align_y = .center, .radius = t.radius_sm, .fill = if (on) t.highlight else 0, .hit = true });
    try ui.textIn(.none, .{ .data = item.name }, .{ .size = t.text_size, .color = if (item.why != null) grey else t.text }, .{ .width = .fill, .clip = true });
    if (item.why) |why| {
        try ui.text(.none, .{ .str = why }, .{ .size = t.small_size, .color = grey });
    } else {
        try ui.text(.none, .{ .data = item.group }, .{ .size = t.small_size, .color = grey });
        if (item.key) |k| try ui.textIn(.none, k, .{ .size = t.small_size, .color = t.text }, .{ .padding = .xy(8, 3), .fill = t.control, .radius = t.radius_sm });
    }
    ui.close();
}

const Answer = union(enum) { yes, no: Str, hidden };

fn can(need: Need, s: *const Shell, c: Context) Answer {
    const photo: Answer = if (c.chosen) .yes else .{ .no = .command_why_photo };
    const connected: Answer = if (!c.chosen) photo else if (c.connected) .yes else .{ .no = .command_why_disk };
    return switch (need) {
        .nothing => .yes,
        .closable => if (s.tabs.active != shell.library) .yes else .hidden,
        .tabs => if (s.tabs.count() > 1) .yes else .hidden,
        .back => if (s.tabs.canGoBack()) .yes else .hidden,
        .forward => if (s.tabs.canGoForward()) .yes else .hidden,
        .exporting => if (s.exporting != null) .yes else .hidden,
        .chosen => photo,
        .connected => connected,
        .trashable => if (c.gallery) .hidden else connected,
        .searchable => if (s.library_search) .yes else .{ .no = .command_why_search },
        .exportable => if (s.library_export) .yes else if (c.chosen and !c.connected) connected else .{ .no = .command_why_photo },
        .picked => if (c.picked > 0) .yes else .hidden,
        .one => if (c.picked > 1) .hidden else photo,
        .several => if (c.picked > 1) .yes else .hidden,
        .series => if (c.series) .yes else .hidden,
        .parent => if (c.parent) .yes else .hidden,
        .layer => if (c.layer) .yes else .{ .no = .command_why_layer },
        .named_layer => if (c.named_layer) .yes else .{ .no = .command_why_layer },
        .mask => if (c.mask) .yes else .{ .no = .command_why_mask },
        .panel => if (c.panel) .yes else .{ .no = .command_why_panel },
        .no_panel => if (c.panel) .{ .no = .command_why_no_panel } else .yes,
        .copied => if (c.copied) .yes else .{ .no = .command_why_copied },
        .not_comparing => if (c.comparing) .hidden else .yes,
    };
}

/// A row's words without what the sheet adds in brackets at the end ("Fit (or …)").
fn bare(words: []const u8) []const u8 {
    if (!std.mem.endsWith(u8, words, ")")) return words;
    const at = std.mem.lastIndexOf(u8, words, " (") orelse return words;
    return if (at == 0) words else words[0..at];
}

/// Everything the place shown can do: its own first, then the program's, then the window's.
pub fn items(ui: *Ui, s: *const Shell, ctx: Context) Error![]const Item {
    const a = ui.arena();
    var out: std.ArrayList(Item) = .empty;
    // The place's own keys, then the window's.
    for ([_]bool{ true, false }) |own| {
        for (shell.sheet) |g| for (g.rows) |r| {
            const press = r.press orelse continue;
            if (!r.in.contains(ctx.place)) continue;
            if ((r.in.count() < std.enums.values(shell.Place).len) != own) continue;
            const why: ?Str = switch (can(r.need, s, ctx)) {
                .yes => null,
                .no => |w| w,
                .hidden => continue,
            };
            try out.append(a, .{
                .name = bare(ui.say(r.name orelse r.str)),
                .group = ui.say(g.heading),
                .english = try english(ui, &.{ strings.get(.english, r.name orelse r.str), strings.get(.english, g.heading) }),
                .key = try shell.sheetLabel(ui, r.key),
                .why = why,
                .run = .{ .press = press },
            });
        };
        if (!own) break;
        if (ctx.place == .library or ctx.place == .viewer) for ([_]platform.Key{ .@"1", .@"2", .@"3", .@"4", .@"5" }, 1..) |k, n| {
            const digit = try ui.print("{d}", .{n});
            const why: ?Str = switch (can(.connected, s, ctx)) {
                .no => |w| w,
                else => null,
            };
            try out.append(a, .{
                .name = try strings.format(a, ui.options.language, .command_stars, &.{digit}),
                .group = ui.say(.group_library),
                .english = try english(ui, &.{try strings.format(a, .english, .command_stars, &.{digit})}),
                .key = .{ .data = digit },
                .why = why,
                .run = .{ .press = .{ .key = k } },
            });
        };
        for (ctx.extras, 0..) |x, i| try out.append(a, .{
            .name = ui.say(x.name),
            .group = ui.say(x.group),
            .english = try english(ui, &.{ strings.get(.english, x.name), strings.get(.english, x.group) }),
            .why = x.why,
            .run = .{ .extra = i },
        });
    }
    // What has no key.
    try plain(ui, &out, .menu_shortcuts, .{ .sheet = .shortcuts }, .{ .str = .key_question });
    try plain(ui, &out, .menu_documentation, .{ .command = .documentation }, null);
    try plain(ui, &out, .menu_check_updates, .{ .command = .check_updates }, null);
    try plain(ui, &out, .menu_report, .{ .command = .report }, null);
    try plain(ui, &out, .menu_about, .{ .sheet = .about }, null);
    for (std.enums.values(settings.Section)) |x| try pair(ui, &out, .sheet_settings, x.name(), .{ .section = x });
    for (std.enums.values(Theme.Kind)) |k| if (k != s.theme) try pair(ui, &out, .settings_theme, shell.themeName(k), .{ .theme = k });
    // The tabs, to go to by the photo's name.
    if (s.tabs.active != shell.library) try out.append(a, .{ .name = ui.say(.mode_library), .group = ui.say(.command_tab), .english = strings.get(.english, .mode_library), .run = .{ .tab = shell.library } });
    for (s.tabs.items.items) |tab| if (tab.key != s.tabs.active) if (tab.name) |n| {
        try out.append(a, .{ .name = n, .group = ui.say(.command_tab), .run = .{ .tab = tab.key } });
    };
    return out.items;
}

fn plain(ui: *Ui, out: *std.ArrayList(Item), name: Str, what: Run, key: ?Label) Error!void {
    try out.append(ui.arena(), .{ .name = ui.say(name), .group = ui.say(.group_window), .english = try english(ui, &.{strings.get(.english, name)}), .key = key, .run = what });
}

/// "Settings: Library", "Theme: Dark".
fn pair(ui: *Ui, out: *std.ArrayList(Item), of: Str, name: Str, what: Run) Error!void {
    const a = ui.arena();
    try out.append(a, .{
        .name = try strings.format(a, ui.options.language, .command_of, &.{ ui.say(of), ui.say(name) }),
        .group = ui.say(.group_window),
        .english = try english(ui, &.{ strings.get(.english, of), strings.get(.english, name) }),
        .run = what,
    });
}

fn english(ui: *Ui, words: []const []const u8) Error![]const u8 {
    if (ui.options.language == .english) return "";
    return std.mem.join(ui.arena(), " ", words);
}

// ---------------------------------------------------------------------------------------------
// Finding.

/// The items every word of `typed` is in, by their places in `all`: names beginning with it,
/// then names with a word beginning with it, then the rest; what can be done before what
/// cannot; otherwise as they stand. Capitals and accents do not count.
pub fn search(a: Allocator, all: []const Item, typed: []const u8) Allocator.Error![]const usize {
    const Hit = struct { at: usize, score: u8 };
    var hits: std.ArrayList(Hit) = .empty;
    const wanted = std.mem.trim(u8, try folded(a, typed), " ");
    for (all, 0..) |item, i| {
        var score: u8 = 0;
        if (wanted.len > 0) {
            const name = try folded(a, item.name);
            const group = try folded(a, item.group);
            const other = try folded(a, item.english);
            if (!std.mem.startsWith(u8, name, wanted)) score = 1;
            var words = std.mem.tokenizeScalar(u8, wanted, ' ');
            const fits = while (words.next()) |w| {
                const s: u8 = if (begins(name, w)) 1 else if (std.mem.indexOf(u8, name, w) != null) 2 else if (begins(other, w) or begins(group, w)) 3 else break false;
                if (score > 0) score = @max(score, s);
            } else true;
            if (!fits) continue;
        }
        if (item.why != null) score += 4;
        try hits.append(a, .{ .at = i, .score = score });
    }
    std.mem.sort(Hit, hits.items, {}, struct {
        fn less(_: void, x: Hit, y: Hit) bool {
            return x.score < y.score;
        }
    }.less);
    const out = try a.alloc(usize, hits.items.len);
    for (out, hits.items) |*o, h| o.* = h.at;
    return out;
}

/// A word of `s` begins with `w` (both folded).
fn begins(s: []const u8, w: []const u8) bool {
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, s, from, w)) |at| : (from = at + 1) {
        if (at == 0 or !std.ascii.isAlphanumeric(s[at - 1]) and s[at - 1] < 0x80) return true;
    }
    return false;
}

/// `s` in small letters, the accents of Latin letters gone ("Più nitidezza" → "piu nitidezza").
fn folded(a: Allocator, s: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = try .initCapacity(a, s.len);
    var i: usize = 0;
    while (i < s.len) {
        const n = std.unicode.utf8ByteSequenceLength(s[i]) catch 1;
        const end = @min(i + n, s.len);
        const cp = std.unicode.utf8Decode(s[i..end]) catch {
            i = end;
            continue;
        };
        i = end;
        const c: ?u8 = switch (cp) {
            0...0x7f => std.ascii.toLower(@intCast(cp)),
            0xc0...0xc5, 0xe0...0xe5 => 'a',
            0xc7, 0xe7 => 'c',
            0xc8...0xcb, 0xe8...0xeb => 'e',
            0xcc...0xcf, 0xec...0xef => 'i',
            0xd1, 0xf1 => 'n',
            0xd2...0xd6, 0xf2...0xf6 => 'o',
            0xd9...0xdc, 0xf9...0xfc => 'u',
            0x2019 => '\'',
            else => null,
        };
        if (c) |x| {
            try out.append(a, x);
        } else {
            var buf: [4]u8 = undefined;
            try out.appendSlice(a, buf[0 .. std.unicode.utf8Encode(cp, &buf) catch continue]);
        }
    }
    return out.items;
}
