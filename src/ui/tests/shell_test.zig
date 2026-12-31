const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const Ui = @import("../Ui.zig");
const shell = @import("../shell.zig");
const logo = @import("../logo.zig");
const icons = @import("../icons.zig");
const draw = @import("../draw.zig");
const settings = @import("../settings.zig");
const widgets = @import("../widgets.zig");
const Theme = @import("../theme.zig").Theme;

const ms = std.time.ns_per_ms;

const Scene = struct {
    regular: font.Font,
    semibold: font.Font,
    ui: Ui = undefined,
    sh: shell.Shell = undefined,
    commands: std.ArrayList(shell.Command) = .empty,
    now: u64 = 0,
    /// A slider in the workspace, to type in.
    value: f32 = 0,
    slider: Ui.Id = .none,

    fn init(s: *Scene, width: u32) !void {
        return s.initSized(width, 400);
    }

    fn initSized(s: *Scene, width: u32, height: u32) !void {
        s.* = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
        s.ui = .init(testing.allocator, .{ .regular = &s.regular, .semibold = &s.semibold }, try .fromLogical(width, height, .one), .{});
        s.sh = .init(testing.allocator);
        s.sh.version = "1.2.3";
        s.sh.device = "Test GPU";
        try s.run();
    }

    fn deinit(s: *Scene) void {
        s.commands.deinit(testing.allocator);
        s.sh.deinit();
        s.ui.deinit();
    }

    fn build(s: *Scene) !void {
        const ui = &s.ui;
        if (s.sh.id == .none) s.sh.id = ui.id(@src());
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        if (try shell.bar(ui, &s.sh)) |c| try s.commands.append(testing.allocator, c);
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        s.slider = ui.id(@src());
        if (s.sh.showsSettings()) try settings.page(ui, &s.sh) else _ = try widgets.slider(ui, s.slider, &s.value, .{ .max = 10 });
        ui.close();
        try shell.sheets(ui, &s.sh);
        ui.close();
    }

    fn run(s: *Scene) !void {
        var n: u32 = 0;
        while (s.ui.needsFrame(s.now)) : (n += 1) {
            if (n > 16) return error.NeverSettles;
            try s.ui.begin(s.now);
            try s.build();
            _ = try s.ui.end();
        }
    }

    /// Time passes (a slide runs its course).
    fn wait(s: *Scene, ns: u64) !void {
        const until = s.now + ns;
        while (s.now < until) {
            s.now += 5 * ms;
            try s.run();
        }
    }

    fn send(s: *Scene, kinds: []const platform.event.Kind) !void {
        for (kinds) |k| {
            s.now += 10 * ms;
            try s.ui.feed(&.{.{ .time = s.now, .kind = k }});
            try s.run();
        }
    }

    fn clickWith(s: *Scene, p: Ui.Point, button: platform.event.Button) !void {
        try s.send(&.{
            .{ .pointer_motion = .{ .pos = .{ .x = p.x, .y = p.y } } },
            .{ .pointer_button = .{ .pos = .{ .x = p.x, .y = p.y }, .button = button, .pressed = true } },
            .{ .pointer_button = .{ .pos = .{ .x = p.x, .y = p.y }, .button = button, .pressed = false } },
        });
    }

    fn click(s: *Scene, p: Ui.Point) !void {
        try s.clickWith(p, .left);
    }

    fn key(s: *Scene, k: platform.Key, mods: platform.Modifiers) !void {
        try s.send(&.{.{ .key = .{ .key = k, .action = .press, .mods = mods } }});
    }

    fn shows(s: *const Scene, text: []const u8) bool {
        return s.textColor(text) != null;
    }

    /// Whether a line drawn holds `part`.
    fn showsPart(s: *const Scene, part: []const u8) bool {
        for (s.ui.packet()) |c| if (c == .text and std.mem.indexOf(u8, c.text.s, part) != null) return true;
        return false;
    }

    /// Where the last text `text` is drawn (its line, in logical pixels).
    fn textRect(s: *const Scene, text: []const u8) ?Ui.Rect {
        var found: ?Ui.Rect = null;
        for (s.ui.packet()) |c| switch (c) {
            .text => |t| if (std.mem.eql(u8, t.s, text)) {
                found = .{ .x = t.x, .y = t.y - 10, .w = 40, .h = 12 };
            },
            else => {},
        };
        return found;
    }

    fn textColor(s: *const Scene, text: []const u8) ?u32 {
        for (s.ui.packet()) |c| switch (c) {
            .text => |t| if (std.mem.eql(u8, t.s, text)) return t.color,
            else => {},
        };
        return null;
    }

    fn drawsShape(s: *const Scene, id: u32) bool {
        for (s.ui.packet()) |c| switch (c) {
            .shape => |v| if (v.shape.id == id) return true,
            else => {},
        };
        return false;
    }

    fn shapes(s: *const Scene) u32 {
        var n: u32 = 0;
        for (s.ui.packet()) |c| if (c == .shape) {
            n += 1;
        };
        return n;
    }
};

fn centre(r: anytype) Ui.Point {
    return .{ .x = r.x + r.w / 2, .y = r.y + r.h / 2 };
}

test "the title bar tells the platform where it is: its box, the UI's parts as holes, the maximise button" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    const c = shell.chrome(&s.ui, &s.sh);
    try testing.expectEqual(platform.Platform.Rect{ .w = 900, .h = shell.title_height }, c.bar.?);
    // Logo, gear, minimise and close.
    try testing.expectEqual(4, c.hole_count);
    const max = c.maximize.?;
    try testing.expectEqual(shell.button_width, max.w);
    try testing.expectEqual(900 - 2 * shell.button_width, max.x);
    // The middle moves the window; the logo does not, nor the tab bar under it.
    try testing.expect(c.isCaption(.{ .x = 450, .y = 16 }));
    try testing.expect(!c.isCaption(.{ .x = 10, .y = 16 }));
    try testing.expect(!c.isCaption(.{ .x = 890, .y = 16 }));
    try testing.expect(!c.isCaption(.{ .x = 450, .y = shell.title_height + 10 }));
    try testing.expect(c.valid());
    // The Library's tab is under the title bar, shown, with its name.
    const lib = shell.tabRect(&s.ui, &s.sh, shell.library).?;
    try testing.expectEqual(shell.title_height, lib.y);
    try testing.expectEqual(shell.tab_height, lib.h);
    try testing.expect(s.shows("Library"));
}

test "with the system's own title bar the shell draws no window buttons" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    try s.send(&.{.{ .window_state = .{ .system_bar = true, .activated = true } }});
    const c = shell.chrome(&s.ui, &s.sh);
    try testing.expectEqual(null, c.maximize);
    try testing.expectEqual(2, c.hole_count);
    // The gear moves to the right edge; the context reaches it.
    try testing.expect(!c.isCaption(.{ .x = 890, .y = 16 }));
    try testing.expect(c.isCaption(.{ .x = 850, .y = 16 }));
}

test "the window buttons ask to minimise, maximise and quit" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    const c = shell.chrome(&s.ui, &s.sh);
    const max = centre(c.maximize.?);
    try s.click(.{ .x = max.x - shell.button_width, .y = max.y });
    try s.click(max);
    try s.click(.{ .x = max.x + shell.button_width, .y = max.y });
    try testing.expectEqualSlices(shell.Command, &.{ .minimize, .toggle_maximize, .quit }, s.commands.items);
}

test "the gear's menu: its rows open the sheets or ask the program; a press on the bar only closes it" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    const gear = shell.gearRect(&s.ui, &s.sh).?;
    // Smaller than the bar: the 14-pixel gear in a 36 by 32 box.
    try testing.expectEqual(shell.title_height + 4, gear.w);
    try s.click(centre(gear));
    try testing.expect(s.shows("Settings…"));
    try testing.expect(s.shows("Quit"));
    // Open: the whole bar is the menu's (a press there closes it, not move the window).
    const c = shell.chrome(&s.ui, &s.sh);
    try testing.expect(!c.isCaption(.{ .x = 450, .y = 16 }));
    try s.click(.{ .x = 450, .y = 16 });
    try testing.expect(!s.shows("Quit"));
    try testing.expectEqual(0, s.commands.items.len);
    try testing.expect(shell.chrome(&s.ui, &s.sh).isCaption(.{ .x = 450, .y = 16 }));

    // Down to Quit with the keys, then Enter.
    try s.click(centre(gear));
    const down: platform.event.Kind = .{ .key = .{ .key = .up, .action = .press } };
    try s.send(&.{ down, .{ .key = .{ .key = .enter, .action = .press } } });
    try testing.expectEqualSlices(shell.Command, &.{.quit}, s.commands.items);
}

test "keys: Ctrl+Q quits, ? opens the shortcuts; Escape closes a sheet" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    var it = platform.text.Pieces.init("?");
    try s.send(&.{.{ .text = it.next().? }});
    try testing.expectEqual(shell.SheetKind.shortcuts, s.sh.sheet.?);
    try testing.expect(s.shows("Quit Bayerz"));
    try testing.expect(s.shows("Open a new tab"));
    try testing.expect(s.shows("Ctrl+Shift+Tab"));
    // A press outside the sheet closes it; one on the bar does not move the window then.
    try testing.expect(!shell.chrome(&s.ui, &s.sh).isCaption(.{ .x = 450, .y = 16 }));
    try s.click(.{ .x = 20, .y = 380 });
    try testing.expectEqual(null, s.sh.sheet);
    try s.key(.q, .{ .ctrl = true });
    try testing.expectEqualSlices(shell.Command, &.{.quit}, s.commands.items);
}

test "the logo shows our name, version and engine beside it, sliding; a second click hides them" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    try testing.expect(!s.shows("Bayerz"));
    // The logo and the gear.
    try testing.expectEqual(2, s.shapes());
    const logo_box = shell.logoRect(&s.ui, &s.sh).?;
    try s.click(centre(logo_box));
    try testing.expectEqual(null, s.sh.sheet);
    try testing.expect(s.shows("Bayerz"));
    try testing.expect(s.shows("1.2.3 · GPU"));
    // Done sliding, no more frames.
    try s.wait(shell.slide_ns + 20 * ms);
    try testing.expect(!s.ui.needsFrame(s.now + 1000 * ms));
    try testing.expect(s.shows("Bayerz"));
    try s.click(centre(logo_box));
    try testing.expect(s.shows("Bayerz"));
    try s.wait(shell.slide_ns + 20 * ms);
    try testing.expect(!s.shows("Bayerz"));
    // The engine said as the program set it; About tells the card.
    s.sh.backend = .cpu;
    try s.click(centre(logo_box));
    try testing.expect(s.shows("1.2.3 · CPU"));
    s.sh.backend = .gpu;
    s.sh.sheet = .about;
    s.ui.requestFrame();
    try s.run();
    try testing.expect(s.shows("Version 1.2.3"));
    try testing.expect(s.shows("Developing with Test GPU"));
    try testing.expectEqual(3, s.shapes());
}

test "About opens the licences: ours in words, the font's as it travels with it, scrolled to its end" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    s.sh.sheet = .about;
    s.ui.requestFrame();
    try s.run();
    try s.click(centre(shell.licencesRect(&s.ui, &s.sh).?));
    try testing.expectEqual(shell.SheetKind.licences, s.sh.sheet.?);
    try testing.expect(s.shows("Licences"));
    try testing.expect(s.shows("Copyright © 2017 IBM Corp. with Reserved Font Name \"Plex\""));
    try testing.expect(s.shows("SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007"));
    const last = "OTHER DEALINGS IN THE FONT SOFTWARE.";
    try testing.expect(!s.shows(last));
    const at = s.textRect("http://scripts.sil.org/OFL").?;
    try s.send(&.{.{ .scroll = .{ .pos = .{ .x = at.x + 20, .y = at.y + 6 }, .delta = .{ .x = 0, .y = 100_000 }, .source = .wheel } }});
    try s.run();
    try testing.expect(s.shows(last));
    try testing.expect(!s.shows("SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007"));
    // Escape closes it.
    try s.key(.escape, .{});
    try testing.expectEqual(null, s.sh.sheet);
}

test "tabs: a click shows one, its × or a middle click closes it, the Library shows its name only when shown" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    const t = s.ui.theme;
    const a = try s.sh.tabs.add("a.ORF");
    const b = try s.sh.tabs.add("b.ORF");
    s.ui.requestFrame();
    try s.run();
    try testing.expectEqual(b, s.sh.tabs.active);
    // The Library is an icon alone now, narrower; the tab shown reads brighter.
    try testing.expect(!s.shows("Library"));
    try testing.expectEqual(t.text, s.textColor("b.ORF").?);
    try testing.expectEqual(t.text_dim, s.textColor("a.ORF").?);
    const lib_w = shell.tabRect(&s.ui, &s.sh, shell.library).?.w;
    try testing.expect(lib_w < 50);
    // a's × is hidden until the pointer is over a.
    try s.click(centre(shell.tabRect(&s.ui, &s.sh, a).?));
    try testing.expectEqual(a, s.sh.tabs.active);
    try s.click(centre(shell.tabRect(&s.ui, &s.sh, shell.library).?));
    try testing.expectEqual(shell.library, s.sh.tabs.active);
    try testing.expect(s.shows("Library"));
    try testing.expect(shell.tabRect(&s.ui, &s.sh, shell.library).?.w > lib_w);

    try s.click(centre(shell.tabCloseRect(&s.ui, &s.sh, a).?));
    try testing.expectEqual(1, s.sh.tabs.items.items.len);
    try testing.expectEqual(shell.library, s.sh.tabs.active);
    try s.clickWith(centre(shell.tabRect(&s.ui, &s.sh, b).?), .middle);
    try testing.expectEqual(0, s.sh.tabs.items.items.len);
    try testing.expectEqualSlices(shell.Command, &.{ .{ .closed = a }, .{ .closed = b } }, s.commands.items);
    try testing.expect(!s.shows("b.ORF"));
}

test "back and forward: the arrows and Alt+arrows walk the tabs seen, dimmed when there is nowhere to go" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    const back = shell.navRect(&s.ui, &s.sh, false).?;
    const forward = shell.navRect(&s.ui, &s.sh, true).?;
    try s.click(centre(back));
    try testing.expectEqual(shell.library, s.sh.tabs.active);
    const a = try s.sh.tabs.add("a.ORF");
    s.ui.requestFrame();
    try s.run();
    try s.click(centre(back));
    try testing.expectEqual(shell.library, s.sh.tabs.active);
    try s.click(centre(forward));
    try testing.expectEqual(a, s.sh.tabs.active);
    try s.key(.left, .{ .alt = true });
    try testing.expectEqual(shell.library, s.sh.tabs.active);
    try s.key(.right, .{ .alt = true });
    try testing.expectEqual(a, s.sh.tabs.active);
}

test "keys: Ctrl+T asks for a tab, Ctrl+W closes the one shown, Ctrl+Tab and Ctrl+1…9 move" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    try s.key(.t, .{ .ctrl = true });
    try testing.expectEqualSlices(shell.Command, &.{.new_tab}, s.commands.items);
    // A double click on the bar's empty end asks too.
    const end = centre(shell.emptyEndRect(&s.ui, &s.sh).?);
    try s.click(end);
    try s.click(end);
    try testing.expectEqualSlices(shell.Command, &.{ .new_tab, .new_tab }, s.commands.items);
    s.commands.clearRetainingCapacity();
    const a = try s.sh.tabs.add(null);
    const b = try s.sh.tabs.add("b.ORF");
    s.ui.requestFrame();
    try s.run();
    try testing.expect(s.shows("New tab"));
    try s.key(.tab, .{ .ctrl = true });
    try testing.expectEqual(shell.library, s.sh.tabs.active);
    try s.key(.tab, .{ .ctrl = true, .shift = true });
    try testing.expectEqual(b, s.sh.tabs.active);
    try s.key(.@"2", .{ .ctrl = true });
    try testing.expectEqual(a, s.sh.tabs.active);
    try s.key(.@"9", .{ .ctrl = true });
    try testing.expectEqual(b, s.sh.tabs.active);
    try s.key(.@"1", .{ .ctrl = true });
    try testing.expectEqual(shell.library, s.sh.tabs.active);
    // The Library is not closed.
    try s.key(.w, .{ .ctrl = true });
    try testing.expectEqual(0, s.commands.items.len);
    try s.key(.@"3", .{ .ctrl = true });
    try s.key(.w, .{ .ctrl = true });
    try testing.expectEqualSlices(shell.Command, &.{.{ .closed = b }}, s.commands.items);
    try testing.expectEqual(shell.library, s.sh.tabs.active);
}

test "many tabs scroll sideways under the wheel; the tab shown is kept in view" {
    var s: Scene = undefined;
    try s.init(600);
    defer s.deinit();
    var keys: [12]u64 = undefined;
    for (&keys) |*k| k.* = try s.sh.tabs.add("a_long_photo_name.ORF");
    s.ui.requestFrame();
    try s.run();
    // The last one, shown, is wholly in the window.
    const last = shell.tabRect(&s.ui, &s.sh, keys[11]).?;
    try testing.expect(last.x + last.w <= 600 + 0.01);
    // Back to the first by the keys: in view again.
    try s.key(.@"2", .{ .ctrl = true });
    const first = shell.tabRect(&s.ui, &s.sh, keys[0]).?;
    const lib = shell.tabRect(&s.ui, &s.sh, shell.library).?;
    try testing.expect(first.x >= lib.x + lib.w - 0.01);
    // The wheel over the strip moves it.
    const p = centre(first);
    try s.send(&.{
        .{ .pointer_motion = .{ .pos = .{ .x = p.x, .y = p.y } } },
        .{ .scroll = .{ .pos = .{ .x = p.x, .y = p.y }, .delta = .{ .x = 0, .y = 120 }, .source = .wheel } },
    });
    try testing.expect(shell.tabRect(&s.ui, &s.sh, keys[0]).?.x < first.x - 100);
}

test "the logo's outline: the square open at the top right, the B's counters empty, the z out" {
    var r: font.raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    // One unit, one pixel: the bitmap is the 256-unit drawing.
    const b = try r.render(testing.allocator, logo.shape.contours, 1, 0);
    const at = struct {
        fn f(bm: font.raster.Bitmap, x: i32, y_svg: i32) u8 {
            // SVG y down from the square's top; the bitmap's top is at -256 + its top offset.
            const row = y_svg - logo.units - bm.top;
            const col = x - bm.left;
            return bm.pixels[@intCast(row * @as(i32, @intCast(bm.width)) + col)];
        }
    }.f;
    try testing.expect(b.width <= 256 and b.height <= 256);
    // The square's stroke, left side and bottom, and a round end.
    try testing.expectEqual(255, at(b, 24, 150));
    try testing.expectEqual(255, at(b, 120, 232));
    try testing.expectEqual(255, at(b, 232, 150));
    try testing.expectEqual(255, at(b, 135, 24));
    // The opening at the top right, and inside the square.
    try testing.expectEqual(0, at(b, 180, 24));
    try testing.expectEqual(0, at(b, 232, 90));
    try testing.expectEqual(0, at(b, 50, 200));
    // The B's stem, and its two counters cut out.
    try testing.expectEqual(255, at(b, 72, 130));
    try testing.expectEqual(0, at(b, 66 + 28, 72 + 34));
    try testing.expectEqual(0, at(b, 66 + 30, 72 + 84));
    // The z's top bar and its bottom one.
    try testing.expectEqual(255, at(b, 190, 38));
    try testing.expectEqual(255, at(b, 200, 84));
}

test "the bar's small logo: the square two whole pixels wide at its size, the B's counters open" {
    var r: font.raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    const size = logo.small_px;
    const b = try r.render(testing.allocator, logo.small.contours, @as(f32, size) / logo.units, 0);
    const at = struct {
        fn f(bm: font.raster.Bitmap, x: i32, y: i32) u8 {
            // (x, y) pixels from the drawing's top-left, y down; outside the bitmap, nothing.
            const row = y - size - bm.top;
            const col = x - bm.left;
            if (row < 0 or col < 0 or row >= bm.height or col >= bm.width) return 0;
            return bm.pixels[@intCast(row * @as(i32, @intCast(bm.width)) + col)];
        }
    }.f;
    // The left side: pixels 1 and 2 full, 0 and 3 empty (no blur either side).
    for ([_]i32{ 10, 14 }) |y| {
        try testing.expectEqual(0, at(b, 0, y));
        try testing.expectEqual(255, at(b, 1, y));
        try testing.expectEqual(255, at(b, 2, y));
        try testing.expectEqual(0, at(b, 3, y));
    }
    // The bottom edge, rows 19 and 20.
    try testing.expectEqual(255, at(b, 11, 19));
    try testing.expectEqual(255, at(b, 11, 20));
    try testing.expectEqual(0, at(b, 11, 21));
    // The B's stem filled, its counters empty; the z's top bar.
    try testing.expectEqual(255, at(b, 6, 12));
    try testing.expectEqual(0, at(b, 9, 8));
    try testing.expectEqual(0, at(b, 9, 12));
    try testing.expect(at(b, 16, 2) > 200);
}

test "the gear: its upright teeth two whole pixels wide, the disc filled, the hole empty" {
    var r: font.raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    const size = icons.gear_px;
    const b = try r.render(testing.allocator, icons.gear.contours, 1, 0);
    const at = struct {
        fn f(bm: font.raster.Bitmap, x: i32, y: i32) u8 {
            const row = y - size - bm.top;
            const col = x - bm.left;
            if (row < 0 or col < 0 or row >= bm.height or col >= bm.width) return 0;
            return bm.pixels[@intCast(row * @as(i32, @intCast(bm.width)) + col)];
        }
    }.f;
    // Nothing outside its square.
    for (0..size) |i| {
        const k: i32 = @intCast(i);
        for ([_][2]i32{ .{ -1, k }, .{ size, k }, .{ k, -1 }, .{ k, size } }) |p| try testing.expectEqual(0, at(b, p[0], p[1]));
    }
    // The right tooth: rows 6 and 7 of the last column full, 5 and 8 empty; the top one too.
    try testing.expectEqual(255, at(b, 13, 6));
    try testing.expectEqual(255, at(b, 13, 7));
    try testing.expectEqual(0, at(b, 13, 5));
    try testing.expectEqual(0, at(b, 13, 8));
    try testing.expectEqual(255, at(b, 6, 0));
    try testing.expectEqual(0, at(b, 5, 0));
    // The disc round the hole, the hole.
    try testing.expectEqual(255, at(b, 3, 7));
    try testing.expectEqual(0, at(b, 7, 7));
    try testing.expectEqual(0, at(b, 6, 6));
}

test "Tab hides every bar, again shows them; not while a number is typed, nor with a sheet open" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    try testing.expect(shell.logoRect(&s.ui, &s.sh) != null);
    try s.key(.tab, .{});
    try testing.expect(s.sh.hidden and !s.sh.showsSidebar());
    try testing.expectEqual(null, shell.logoRect(&s.ui, &s.sh));
    try testing.expectEqual(null, shell.chrome(&s.ui, &s.sh).bar);
    // The slider moved up to the window's top.
    try testing.expectEqual(0, s.ui.interaction(s.slider).rect.?.y);
    // The shell's keys still work while hidden.
    try s.key(.t, .{ .ctrl = true });
    try testing.expectEqual(shell.Command.new_tab, s.commands.getLast());
    try s.key(.tab, .{});
    try testing.expect(!s.sh.hidden and shell.logoRect(&s.ui, &s.sh) != null);

    // Typing in the slider: Tab goes to the fields, the bars stay.
    try s.key(.down, .{});
    try s.key(.enter, .{});
    try testing.expect(s.ui.typing());
    try s.key(.tab, .{});
    try testing.expect(!s.sh.hidden);
    try s.key(.escape, .{});
    try s.key(.escape, .{});
    try testing.expect(!s.ui.typing());

    // A sheet of the program's, then one of the shell's: Tab leaves the bars alone.
    s.sh.covered = true;
    try s.key(.tab, .{});
    try testing.expect(!s.sh.hidden);
    s.sh.covered = false;
    try s.send(&.{.{ .text = piece("?") }});
    try testing.expect(s.sh.sheet == .shortcuts);
    try s.key(.tab, .{});
    try testing.expect(!s.sh.hidden);
}

fn piece(text: []const u8) platform.text.Piece {
    var it = platform.text.Pieces.init(text);
    return it.next().?;
}

test "while a number is typed the shell's keys wait: Ctrl+W, Ctrl+Q and ? do nothing" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    _ = try s.sh.tabs.add("a.ORF");
    try s.run();
    try s.key(.down, .{});
    try s.key(.enter, .{});
    try testing.expect(s.ui.typing());
    try s.key(.w, .{ .ctrl = true });
    try s.key(.q, .{ .ctrl = true });
    try s.send(&.{.{ .text = piece("?") }});
    try testing.expectEqual(0, s.commands.items.len);
    try testing.expectEqual(1, s.sh.tabs.items.items.len);
    try testing.expectEqual(null, s.sh.sheet);
    // Typed: the number is taken.
    try s.send(&.{.{ .text = piece("7") }});
    try s.key(.enter, .{});
    try testing.expectEqual(7, s.value);
}

test "Ctrl+B hides and shows the sidebar; no key changes the theme" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    try testing.expect(s.sh.showsSidebar());
    try s.key(.b, .{ .ctrl = true });
    try testing.expect(!s.sh.showsSidebar());
    try s.key(.b, .{ .ctrl = true });
    try testing.expect(s.sh.showsSidebar());

    try testing.expectEqual(Theme.dark.panel, s.ui.theme.panel);
    // The theme is changed in Settings alone: no key goes to another by mistake.
    try s.key(.l, .{ .ctrl = true, .shift = true });
    try testing.expectEqual(.dark, s.sh.theme);
}

test "a tab made active while the bars are hidden is in view when they come back" {
    var s: Scene = undefined;
    try s.init(600);
    defer s.deinit();
    try s.key(.tab, .{});
    try testing.expect(s.sh.hidden);
    var keys: [20]u64 = undefined;
    for (&keys) |*k| k.* = try s.sh.tabs.add("a_long_photo_name.ORF");
    s.ui.requestFrame();
    try s.run();
    try s.key(.tab, .{});
    const last = shell.tabRect(&s.ui, &s.sh, keys[19]).?;
    try testing.expect(last.x + last.w <= 600 + 0.01);
}

test "a tab whose photo is being read shows a busy mark and says so on rest; it goes when the photo is in" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    const a = try s.sh.tabs.add("photo_of_a_pyramid.ORF");
    s.ui.requestFrame();
    try s.run();
    const plain = shell.tabRect(&s.ui, &s.sh, a).?.w;
    s.sh.tabs.setBusy(a, true);
    try testing.expect(s.sh.tabs.isBusy(a));
    s.ui.requestFrame();
    try s.run();
    // Wider by the mark, the name still whole.
    try testing.expect(shell.tabRect(&s.ui, &s.sh, a).?.w > plain);
    try testing.expect(s.shows("photo_of_a_pyramid.ORF"));
    // Its words once the pointer rests on it.
    const r = shell.tabRect(&s.ui, &s.sh, a).?;
    try s.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = r.x + 20, .y = r.y + r.h / 2 } } }});
    try testing.expect(!s.shows("Opening photo_of_a_pyramid.ORF…"));
    try s.wait(widgets.tooltip_delay_ns + 10 * ms);
    try testing.expect(s.shows("Opening photo_of_a_pyramid.ORF…"));
    s.sh.tabs.setBusy(a, false);
    s.ui.requestFrame();
    try s.run();
    try testing.expect(!s.shows("Opening photo_of_a_pyramid.ORF…"));
    try testing.expectEqual(plain, shell.tabRect(&s.ui, &s.sh, a).?.w);
    // Not open: nothing to mark.
    s.sh.tabs.setBusy(a + 100, true);
    try testing.expect(!s.sh.tabs.isBusy(a + 100));
}

test "the settings are one tab: opened again it is shown again, Escape leaves it, Ctrl+W goes back to the tab before" {
    var s: Scene = undefined;
    try s.initSized(1280, 820);
    defer s.deinit();
    const photo = try s.sh.tabs.add("a.ORF");
    try s.run();
    try s.key(.comma, .{ .ctrl = true });
    const key = s.sh.tabs.active;
    try testing.expect(s.sh.showsSettings() and key != photo);
    try testing.expect(s.shows("Settings") and s.shows("Dark grey"));
    try s.key(.escape, .{});
    try testing.expectEqual(key, s.sh.tabs.active);
    // From the photo, and over a sheet: the same tab.
    try s.click(centre(shell.tabRect(&s.ui, &s.sh, photo).?));
    try testing.expect(!s.sh.showsSettings());
    s.sh.sheet = .about;
    try s.sh.openSettings();
    try testing.expectEqual(key, s.sh.tabs.active);
    try testing.expectEqual(null, s.sh.sheet);
    try testing.expectEqual(2, s.sh.tabs.items.items.len);
    s.ui.requestFrame();
    try s.run();
    try s.key(.w, .{ .ctrl = true });
    try testing.expectEqual(photo, s.sh.tabs.active);
    try testing.expectEqual(shell.Command{ .closed = key }, s.commands.getLast());
    // The gear's menu opens it too.
    try s.click(centre(shell.gearRect(&s.ui, &s.sh).?));
    try s.click(centre(s.textRect("Settings…").?));
    try testing.expect(s.sh.showsSettings());
}

test "the settings change what they name at once, section by section, with the pointer" {
    var s: Scene = undefined;
    try s.initSized(1280, 820);
    defer s.deinit();
    try s.key(.comma, .{ .ctrl = true });
    try testing.expect(s.shows("Animations"));
    try s.click(centre(s.textRect("Medium grey").?));
    try testing.expectEqual(.medium, s.sh.theme);
    try testing.expectEqual(Theme.medium.panel, s.ui.theme.panel);
    try s.click(centre(s.textRect("Reduced").?));
    try testing.expect(s.sh.reduce_motion);
    try testing.expectEqual(100, s.sh.interface_size);
    try s.click(centre(s.textRect("125 %").?));
    try testing.expectEqual(125, s.sh.interface_size);
    try s.click(centre(s.textRect("Compact").?));
    try testing.expectEqual(.compact, s.sh.density);
    try testing.expectEqual(24, s.ui.theme.control_height);
    try s.click(centre(s.textRect("Left").?));
    try testing.expectEqual(.left, s.sh.sidebar_side);
    try s.click(centre(s.textRect("Italiano").?));
    try testing.expectEqual(.italian, s.sh.language);
    try testing.expect(s.shows("Aspetto"));
    try s.click(centre(s.textRect("English").?));

    try s.click(centre(settings.sectionRect(&s.ui, &s.sh, .darkroom).?));
    try testing.expect(s.shows("Photo background") and !s.shows("Animations"));
    try s.click(centre(s.textRect("Black").?));
    try testing.expectEqual(.black, s.sh.backdrop);
    try s.click(centre(s.textRect("40 px").?));
    try testing.expectEqual(@as(f32, 40), s.sh.margin);
    try s.click(centre(s.textRect("3 %").?));
    try testing.expectEqual(@as(f32, 0.03), s.sh.frame);
    try s.click(centre(s.textRect("Stripes").?));
    try testing.expect(s.sh.stripes);
    try s.click(centre(s.textRect("More than one").?));
    try testing.expect(!s.sh.one_module);

    // The graphics card: the program is asked for the cards, then offers them.
    try testing.expect(s.sh.cards == null and s.sh.cards_ask);
    s.sh.device = "Card A";
    s.sh.cards = &.{ .{ .id = .{ .vendor = 1, .device = 2 }, .name = "Card A" }, .{ .id = .{ .vendor = 1, .device = 3 }, .name = "Card B" } };
    try testing.expect(s.showsPart("In use") and !s.showsPart("next time you start"));
    try s.click(centre(s.textRect("Automatic").?));
    try s.click(centre(s.textRect("Card B").?));
    try testing.expectEqual(shell.Graphics{ .card = .{ .vendor = 1, .device = 3 } }, s.sh.graphics);
    try testing.expect(s.showsPart("next time you start"));
    try s.click(centre(s.textRect("Card B").?));
    try s.click(centre(s.textRect("Off: CPU only").?));
    try testing.expectEqual(shell.Graphics.off, s.sh.graphics);
    // One taken out of the machine is still said, and stays chosen until another is.
    s.sh.graphics = .{ .card = .{ .vendor = 0x10, .device = 0x20 } };
    s.sh.graphics_started = s.sh.graphics;
    s.ui.requestFrame();
    try s.run();
    try testing.expect(s.shows("Not found (0010:0020)") and !s.showsPart("next time you start"));

    try s.click(centre(settings.sectionRect(&s.ui, &s.sh, .library).?));
    try s.click(centre(s.textRect("Camera's previews").?));
    try testing.expect(s.sh.camera_previews);
    try testing.expectEqual(null, settings.sampleRect(&s.ui, &s.sh));

    // A list: Escape closes it, the tab stays.
    try s.click(centre(settings.sectionRect(&s.ui, &s.sh, .exports).?));
    try s.click(centre(s.textRect("sRGB").?));
    try testing.expect(s.shows("Adobe RGB (1998)") or s.shows("Display P3"));
    try s.key(.escape, .{});
    try testing.expect(s.sh.showsSettings() and !s.shows("Display P3"));

    // The log: what it takes, and what is asked of the program.
    try s.click(centre(settings.sectionRect(&s.ui, &s.sh, .log).?));
    try s.click(centre(s.textRect("Detailed").?));
    try testing.expect(s.sh.detailed_log);
    try s.click(centre(s.textRect("Errors only").?));
    try testing.expect(!s.sh.detailed_log);
    try s.click(centre(s.textRect("Save the log…").?));
    try testing.expectEqual(.save, s.sh.log_ask.?);
    try s.click(centre(s.textRect("Show folder").?));
    try testing.expectEqual(.folder, s.sh.log_ask.?);
    s.sh.log_folder = "/state/bayerz";
    for (std.enums.values(@import("../shell.zig").LogSaid), [_][]const u8{ "Saved as x.txt.", "Can't save it there", "There's no log", "/state/bayerz", "/state/bayerz" }) |said, words| {
        s.sh.log_said = said;
        s.sh.log_copy[0..5].* = "x.txt".*;
        s.sh.log_copy_len = 5;
        s.ui.requestFrame();
        try s.run();
        try testing.expect(s.showsPart(words));
    }
}

test "the settings from the keyboard: down to a section, Enter; the arrows change a choice" {
    var s: Scene = undefined;
    try s.initSized(1280, 820);
    defer s.deinit();
    try s.key(.comma, .{ .ctrl = true });
    try s.key(.down, .{});
    try s.key(.down, .{});
    try s.key(.enter, .{});
    try testing.expectEqual(.darkroom, s.sh.section);
    for (0..4) |_| try s.key(.down, .{});
    // Past the last end nothing moves.
    for (0..5) |_| try s.key(.right, .{});
    try testing.expectEqual(.white, s.sh.backdrop);
    try s.key(.left, .{});
    try testing.expectEqual(.black, s.sh.backdrop);
}

test "the sample photo follows the choices: backdrop, margin, frame, marks; over the rows in a narrow window, which scroll" {
    var s: Scene = undefined;
    try s.initSized(1280, 820);
    defer s.deinit();
    s.sh.section = .darkroom;
    s.sh.sample_frame = true;
    try s.key(.comma, .{ .ctrl = true });
    const wide = settings.sampleRect(&s.ui, &s.sh).?;
    try testing.expect(wide.x > 640 and wide.x + wide.w <= 1280);
    const Seen = struct { frame: draw.Area, image: draw.Image };
    const look = struct {
        fn at(sc: *const Scene) Seen {
            var out: Seen = undefined;
            var last: draw.Area = undefined;
            var most: u32 = 0;
            for (sc.ui.packet()) |c| switch (c) {
                .rect => |r| last = r.area,
                .image => |m| if (m.width > most) {
                    most = m.width;
                    out = .{ .frame = last, .image = m };
                },
                else => {},
            };
            return out;
        }
    }.at;
    const a = look(&s);
    // Pixel for pixel in its box; both marks there.
    try testing.expectEqual(@as(i32, @intCast(a.image.width)), a.image.box.x1 - a.image.box.x0);
    try testing.expectEqual(@as(i32, @intCast(a.image.height)), a.image.box.y1 - a.image.box.y0);
    try testing.expect(std.mem.indexOfScalar(u32, a.image.pixels, 0xffff3030) != null);
    try testing.expect(std.mem.indexOfScalar(u32, a.image.pixels, 0xff3070ff) != null);
    try testing.expect(a.frame.x0 > wide.x and a.frame.x1 < wide.x + wide.w);
    // A thinner frame: a larger photo. A wider margin: a smaller frame.
    s.sh.frame = 0.03;
    s.ui.requestFrame();
    try s.run();
    const b = look(&s);
    try testing.expect(b.image.width > a.image.width);
    s.sh.margin = 100;
    s.ui.requestFrame();
    try s.run();
    try testing.expect(look(&s).image.width < b.image.width);

    // Another backdrop is shown without the frame, which has its own grey; a width shows it.
    try s.click(centre(s.textRect("White").?));
    try testing.expect(!s.sh.sample_frame);
    try s.click(centre(s.textRect("6 %").?));
    try testing.expect(s.sh.sample_frame and s.sh.backdrop == .white);

    var n: Scene = undefined;
    try n.initSized(700, 480);
    defer n.deinit();
    n.sh.section = .darkroom;
    try n.key(.comma, .{ .ctrl = true });
    const over = settings.sampleRect(&n.ui, &n.sh).?;
    try testing.expect(over.x >= 200 and over.x + over.w <= 700);
    const before = n.textRect("Modules open");
    try n.send(&.{.{ .scroll = .{ .pos = .{ .x = over.x + 20, .y = over.y + 20 }, .delta = .{ .x = 0, .y = 100_000 }, .source = .wheel } }});
    try n.run();
    const after = n.textRect("Modules open").?;
    if (before) |r0| try testing.expect(after.y < r0.y);
    try testing.expect(after.y < 480);
}

test "the shortcuts scroll in a window they do not fit" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    try s.send(&.{.{ .text = piece("?") }});
    try s.run();
    const r = shell.shortcutsRect(&s.ui, &s.sh).?;
    try testing.expect(r.y + r.h <= s.ui.geometry.logical().h);
    // The last row is under the edge, then in sight once scrolled to the end.
    const last = "Delete the selection permanently";
    const before = s.textRect(last) orelse Ui.Rect{ .y = 1e6 };
    try testing.expect(before.y > r.y + r.h);
    try s.send(&.{.{ .scroll = .{ .pos = .{ .x = r.x + 20, .y = r.y + 20 }, .delta = .{ .x = 0, .y = 100_000 }, .source = .wheel } }});
    try s.run();
    const after = s.textRect(last).?;
    try testing.expect(after.y >= r.y and after.y + after.h <= r.y + r.h + 2);
}
