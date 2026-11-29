const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const Ui = @import("../Ui.zig");
const shell = @import("../shell.zig");
const logo = @import("../logo.zig");

const ms = std.time.ns_per_ms;

const Scene = struct {
    regular: font.Font,
    semibold: font.Font,
    ui: Ui = undefined,
    sh: shell.Shell = .{},
    commands: std.ArrayList(shell.Command) = .empty,
    now: u64 = 0,

    fn init(s: *Scene, width: u32) !void {
        s.* = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
        s.ui = .init(testing.allocator, .{ .regular = &s.regular, .semibold = &s.semibold }, try .fromLogical(width, 400, .one), .{});
        s.sh.version = "1.2.3";
        try s.run();
    }

    fn deinit(s: *Scene) void {
        s.commands.deinit(testing.allocator);
        s.ui.deinit();
    }

    fn build(s: *Scene) !void {
        const ui = &s.ui;
        if (s.sh.id == .none) s.sh.id = ui.id(@src());
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        if (try shell.bar(ui, &s.sh)) |c| try s.commands.append(testing.allocator, c);
        try ui.leaf(.none, .{ .width = .fill, .height = .fill });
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

    fn send(s: *Scene, kinds: []const platform.event.Kind) !void {
        for (kinds) |k| {
            s.now += 10 * ms;
            try s.ui.feed(&.{.{ .time = s.now, .kind = k }});
            try s.run();
        }
    }

    fn click(s: *Scene, p: Ui.Point) !void {
        try s.send(&.{
            .{ .pointer_motion = .{ .pos = .{ .x = p.x, .y = p.y } } },
            .{ .pointer_button = .{ .pos = .{ .x = p.x, .y = p.y }, .button = .left, .pressed = true } },
            .{ .pointer_button = .{ .pos = .{ .x = p.x, .y = p.y }, .button = .left, .pressed = false } },
        });
    }

    fn shows(s: *const Scene, text: []const u8) bool {
        for (s.ui.packet()) |c| switch (c) {
            .text => |t| if (std.mem.eql(u8, t.s, text)) return true,
            else => {},
        };
        return false;
    }

    fn textColor(s: *const Scene, text: []const u8) ?u32 {
        for (s.ui.packet()) |c| switch (c) {
            .text => |t| if (std.mem.eql(u8, t.s, text)) return t.color,
            else => {},
        };
        return null;
    }
};

fn centre(r: platform.Platform.Rect) Ui.Point {
    return .{ .x = r.x + r.w / 2, .y = r.y + r.h / 2 };
}

test "the bar tells the platform where it is: its box, the UI's parts as holes, the maximise button" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    const c = shell.chrome(&s.ui, &s.sh);
    try testing.expectEqual(platform.Platform.Rect{ .w = 900, .h = shell.bar_height }, c.bar.?);
    // Logo, tabs, gear, minimise and close.
    try testing.expectEqual(5, c.hole_count);
    const max = c.maximize.?;
    try testing.expectEqual(shell.button_width, max.w);
    try testing.expectEqual(900 - 2 * shell.button_width, max.x);
    // The middle, where the context is, moves the window; the logo does not.
    try testing.expect(c.isCaption(.{ .x = 450, .y = 18 }));
    try testing.expect(!c.isCaption(.{ .x = 10, .y = 18 }));
    try testing.expect(!c.isCaption(.{ .x = 890, .y = 18 }));
    try testing.expect(!c.isCaption(.{ .x = 450, .y = 50 }));
    try testing.expect(c.valid());
}

test "with the system's own title bar the shell draws no window buttons" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    try s.send(&.{.{ .window_state = .{ .system_bar = true, .activated = true } }});
    const c = shell.chrome(&s.ui, &s.sh);
    try testing.expectEqual(null, c.maximize);
    try testing.expectEqual(3, c.hole_count);
    // The gear moves to the right edge; the context reaches it.
    try testing.expect(!c.isCaption(.{ .x = 890, .y = 18 }));
    try testing.expect(c.isCaption(.{ .x = 840, .y = 18 }));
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
    try s.click(.{ .x = gear.x + gear.w / 2, .y = gear.y + gear.h / 2 });
    try testing.expect(s.shows("Settings…"));
    try testing.expect(s.shows("Quit"));
    // Open: the whole bar is the menu's (a press there closes it, not move the window).
    const c = shell.chrome(&s.ui, &s.sh);
    try testing.expect(!c.isCaption(.{ .x = 450, .y = 18 }));
    try s.click(.{ .x = 450, .y = 18 });
    try testing.expect(!s.shows("Quit"));
    try testing.expectEqual(0, s.commands.items.len);
    try testing.expect(shell.chrome(&s.ui, &s.sh).isCaption(.{ .x = 450, .y = 18 }));

    // Down to Quit with the keys, then Enter.
    try s.click(.{ .x = gear.x + gear.w / 2, .y = gear.y + gear.h / 2 });
    const down: platform.event.Kind = .{ .key = .{ .key = .up, .action = .press } };
    try s.send(&.{ down, .{ .key = .{ .key = .enter, .action = .press } } });
    try testing.expectEqualSlices(shell.Command, &.{.quit}, s.commands.items);
}

test "keys: Ctrl+Q quits, Ctrl+, opens the settings, ? the shortcuts; Escape closes a sheet" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    try s.send(&.{.{ .key = .{ .key = .comma, .action = .press, .mods = .{ .ctrl = true } } }});
    try testing.expectEqual(shell.SheetKind.settings, s.sh.sheet.?);
    try testing.expect(s.shows("Settings"));
    try s.send(&.{.{ .key = .{ .key = .escape, .action = .press } }});
    try testing.expectEqual(null, s.sh.sheet);
    try testing.expect(!s.shows("Settings"));
    var it = platform.text.Pieces.init("?");
    try s.send(&.{.{ .text = it.next().? }});
    try testing.expectEqual(shell.SheetKind.shortcuts, s.sh.sheet.?);
    try testing.expect(s.shows("Quit Bayerz"));
    // A press outside the sheet closes it; one on the bar does not move the window then.
    try testing.expect(!shell.chrome(&s.ui, &s.sh).isCaption(.{ .x = 450, .y = 18 }));
    try s.click(.{ .x = 20, .y = 380 });
    try testing.expectEqual(null, s.sh.sheet);
    try s.send(&.{.{ .key = .{ .key = .q, .action = .press, .mods = .{ .ctrl = true } } }});
    try testing.expectEqualSlices(shell.Command, &.{.quit}, s.commands.items);
}

test "the logo opens About, with the version; the Darkroom tab is dimmed until a photo is open" {
    var s: Scene = undefined;
    try s.init(900);
    defer s.deinit();
    const t = s.ui.theme;
    try testing.expectEqual(t.text_off, s.textColor("Darkroom").?);
    s.sh.photo_open = true;
    s.ui.requestFrame();
    try s.run();
    try testing.expectEqual(t.text_dim, s.textColor("Darkroom").?);
    try s.click(.{ .x = 15, .y = 18 });
    try testing.expectEqual(shell.SheetKind.about, s.sh.sheet.?);
    try testing.expect(s.shows("Version 1.2.3"));
    var logos: u32 = 0;
    for (s.ui.packet()) |c| if (c == .shape) {
        logos += 1;
    };
    try testing.expectEqual(2, logos);
    // The tabs switch the mode; the context is shown dimmed.
    s.sh.sheet = null;
    s.sh.context = .{ .data = "folder" };
    try s.click(.{ .x = 150, .y = 18 });
    try s.click(.{ .x = 40 + 96 + 60, .y = 18 });
    try testing.expectEqual(shell.Mode.darkroom, s.sh.mode);
    try testing.expectEqual(t.text_dim, s.textColor("folder").?);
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
    try testing.expectEqual(255, at(b, 190, 34));
    try testing.expectEqual(255, at(b, 200, 82));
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
