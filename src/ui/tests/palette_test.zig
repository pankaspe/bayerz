const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const Ui = @import("../Ui.zig");
const shell = @import("../shell.zig");
const palette = @import("../palette.zig");
const strings = @import("../strings.zig");

const Scene = struct {
    regular: font.Font,
    semibold: font.Font,
    ui: Ui = undefined,
    sh: shell.Shell = undefined,
    ctx: palette.Context = .{},
    command: ?shell.Command = null,
    extra: ?usize = null,
    /// The last key left by everything in the window.
    left: ?platform.event.KeyEvent = null,
    now: u64 = 0,

    fn init(s: *Scene) !void {
        s.* = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
        s.ui = .init(testing.allocator, .{ .regular = &s.regular, .semibold = &s.semibold }, try .fromLogical(1000, 700, .one), .{});
        s.sh = .init(testing.allocator);
        try s.run();
    }

    fn deinit(s: *Scene) void {
        s.sh.deinit();
        s.ui.deinit();
    }

    fn run(s: *Scene) !void {
        const ui = &s.ui;
        var n: u32 = 0;
        while (ui.needsFrame(s.now)) : (n += 1) {
            if (n > 30) return error.NeverSettles;
            try ui.begin(s.now);
            if (s.sh.id == .none) s.sh.id = ui.id(@src());
            try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
            if (try shell.bar(ui, &s.sh)) |c| s.command = c;
            if (!ui.typing()) if (ui.peekKey()) |k| {
                s.left = k;
            };
            try shell.sheets(ui, &s.sh);
            palette.toggle(ui, &s.sh);
            if (try palette.show(ui, &s.sh, s.ctx)) |i| s.extra = i;
            ui.close();
            _ = try ui.end();
        }
    }

    fn send(s: *Scene, kind: platform.event.Kind) !void {
        s.now += 200 * std.time.ns_per_ms;
        try s.ui.feed(&.{.{ .time = s.now, .kind = kind }});
        try s.run();
    }

    fn key(s: *Scene, k: platform.Key, mods: platform.Modifiers) !void {
        try s.send(.{ .key = .{ .key = k, .action = .press, .mods = mods } });
        try s.send(.{ .key = .{ .key = k, .action = .release, .mods = mods } });
    }

    fn type_(s: *Scene, t: []const u8) !void {
        var it = platform.text.Pieces.init(t);
        while (it.next()) |p| try s.send(.{ .text = p });
    }

    fn find(s: *Scene, t: []const u8) !void {
        try s.key(.k, .{ .ctrl = true });
        try testing.expect(s.sh.palette.open);
        try s.type_(t);
    }

    fn shows(s: *const Scene, t: []const u8) bool {
        for (s.ui.packet()) |c| if (c == .text and std.mem.eql(u8, c.text.s, t)) return true;
        return false;
    }
};

test "a command is run by pressing its key, once the search is gone" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    s.ctx.place = .photo;
    try s.find("clipped sha");
    try testing.expect(s.shows("Clipped shadows"));
    s.left = null;
    try s.key(.enter, .{});
    try testing.expect(!s.sh.palette.open);
    // Whoever reads the photo's keys got Shift+J; the Enter's release came after it.
    try testing.expectEqual(null, s.sh.palette.chosen);
    try s.find("undo");
    s.left = null;
    try s.send(.{ .key = .{ .key = .enter, .action = .press } });
    try testing.expectEqual(platform.Key.z, s.left.?.key);
    try testing.expect(s.left.?.mods.ctrl and !s.left.?.mods.shift);
    try testing.expectEqual(platform.event.KeyAction.press, s.left.?.action);
}

test "the window's commands: a sheet, a section of the settings, the theme, quitting" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    try s.find("about");
    try s.key(.enter, .{});
    try testing.expectEqual(shell.SheetKind.about, s.sh.sheet.?);
    // A sheet open: the key waits.
    try s.key(.k, .{ .ctrl = true });
    try testing.expect(!s.sh.palette.open);
    try s.key(.escape, .{});
    try s.find("settings log");
    try s.key(.enter, .{});
    try testing.expect(s.sh.showsSettings());
    try testing.expectEqual(.log, s.sh.section);
    try s.find("theme light");
    try s.key(.enter, .{});
    try testing.expectEqual(.light, s.sh.theme);
    try s.find("quit");
    try s.key(.enter, .{});
    try testing.expectEqual(shell.Command.quit, s.command.?);
}

test "Escape and Ctrl+K close it with nothing done; no key reaches what is under it" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    s.ctx.place = .library;
    s.ctx.chosen = true;
    try s.find("x");
    s.left = null;
    try s.key(.down, .{});
    try s.key(.delete, .{});
    try s.key(.tab, .{});
    try testing.expectEqual(null, s.left);
    try testing.expect(!s.sh.hidden);
    try s.send(.{ .key = .{ .key = .escape, .action = .press } });
    try testing.expect(!s.sh.palette.open);
    try testing.expectEqual(null, s.left);
    try s.find("quit");
    try s.key(.k, .{ .ctrl = true });
    try testing.expect(!s.sh.palette.open);
    try testing.expectEqual(null, s.command);
}

test "what cannot be done says why and leaves the search open; a click runs a row" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    s.ctx.place = .library;
    try s.find("rename");
    try testing.expect(s.shows("Choose a photo first"));
    try s.key(.enter, .{});
    try testing.expect(s.sh.palette.open);
    try testing.expectEqual(null, s.sh.palette.chosen);
    try s.key(.escape, .{});

    s.ctx = .{ .place = .photo, .extras = &.{ .{ .name = .module_exposure, .group = .command_develop }, .{ .name = .module_white_balance, .group = .command_develop } } };
    try s.find("white");
    const r = palette.rowRect(&s.ui, &s.sh, 0).?;
    const at: platform.Point = .{ .x = r.x + 20, .y = r.y + r.h / 2 };
    try s.send(.{ .pointer_motion = .{ .pos = at } });
    try s.send(.{ .pointer_button = .{ .pos = at, .button = .left, .pressed = true } });
    try s.send(.{ .pointer_button = .{ .pos = at, .button = .left, .pressed = false } });
    try testing.expectEqual(1, s.extra.?);
    try testing.expect(!s.sh.palette.open);
}

test "nothing found is said" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    try s.find("qqq");
    try testing.expect(s.shows("No commands match “qqq”"));
    try s.key(.enter, .{});
    try testing.expect(s.sh.palette.open);
}

test "names beginning with the words come first; accents, capitals and English count for nothing or something" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const run: @FieldType(palette.Item, "run") = .{ .sheet = .about };
    const all = [_]palette.Item{
        .{ .name = "Riquadro ritaglio", .group = "Foto", .run = run },
        .{ .name = "Ritaglio", .group = "Foto", .english = "Crop Photo", .run = run },
        .{ .name = "Più nitidezza", .group = "Livello", .run = run },
        .{ .name = "Ritaglio spento", .group = "Foto", .why = .command_why_photo, .run = run },
    };
    try testing.expectEqualSlices(usize, &.{ 0, 1, 2, 3 }, try palette.search(a, &all, " "));
    try testing.expectEqualSlices(usize, &.{ 1, 0, 3 }, try palette.search(a, &all, "RITA"));
    try testing.expectEqualSlices(usize, &.{1}, try palette.search(a, &all, "crop"));
    try testing.expectEqualSlices(usize, &.{2}, try palette.search(a, &all, "nit piu"));
    try testing.expectEqualSlices(usize, &.{}, try palette.search(a, &all, "crop piu"));
    try testing.expectEqualSlices(usize, &.{}, try palette.search(a, &all, "\xff\xfe zz"));
}

test "every row that can be run is labelled with the key it presses" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (shell.sheet) |g| for (g.rows) |r| {
        const press = r.press orelse continue;
        const name = switch (press.key) {
            .left => "←",
            .right => "→",
            .comma => ",",
            .equal => "=",
            .minus => "-",
            .backslash => "\\",
            .escape => "Esc",
            else => |k| @tagName(k),
        };
        const one = switch (r.key.key) {
            .str => |x| strings.get(.english, x),
            .data => |d| d,
        };
        const label = if (r.key.with) |w| try strings.format(a, .english, w, &.{one}) else one;
        const m = press.mods;
        const want = try std.fmt.allocPrint(a, "{s}{s}{s}{s}", .{ if (m.ctrl) "Ctrl+" else "", if (m.alt) "Alt+" else "", if (m.shift) "Shift+" else "", name });
        try testing.expect(std.ascii.eqlIgnoreCase(want, label));
    };
}

test "the pointer moved down or up the list leaves one row lit" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    s.ctx.place = .photo;
    try s.find("");
    for ([_]usize{ 0, 3, 5, 2, 4, 0 }) |n| {
        const r = palette.rowRect(&s.ui, &s.sh, n).?;
        try s.send(.{ .pointer_motion = .{ .pos = .{ .x = r.x + 20, .y = r.y + r.h / 2 } } });
        var lit: usize = 0;
        for (s.ui.packet()) |c| if (c == .rect and c.rect.color == s.ui.theme.highlight and c.rect.area.x1 - c.rect.area.x0 == r.w) {
            lit += 1;
        };
        try testing.expectEqual(1, lit);
        try testing.expectEqual(n, s.sh.palette.highlight);
    }
}

test "hiding the panels is not offered while photos are compared, where its key goes to the next one" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    s.ctx = .{ .place = .viewer, .chosen = true };
    try s.find("all panels");
    const name = strings.get(.english, .command_hide_panels);
    try testing.expect(s.shows(name));
    s.ctx.comparing = true;
    s.ui.requestFrame();
    try s.run();
    try testing.expect(!s.shows(name));
}

test "the lit row's small words are read at 4.5:1 in every theme" {
    const Theme = @import("../theme.zig").Theme;
    for (std.enums.values(Theme.Kind)) |k| {
        var s: Scene = undefined;
        try s.init();
        defer s.deinit();
        s.ui.theme = .of(k);
        s.ctx.place = .library;
        // One that cannot be done: its reason too.
        try s.find("rename");
        var seen = false;
        for (s.ui.packet()) |c| if (c == .text and std.mem.eql(u8, c.text.s, "Choose a photo first")) {
            seen = true;
            try testing.expectEqual(s.ui.theme.text, c.text.color);
            break;
        };
        try testing.expect(seen);
    }
}
