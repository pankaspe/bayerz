const std = @import("std");
const font = @import("bz_font");
const platform = @import("bz_platform");
const core = @import("bz_core");
const Ui = @import("../Ui.zig");
const w = @import("../widgets.zig");
const shell = @import("../shell.zig");
const theme = @import("../theme.zig");
const scopes = @import("../scopes.zig");
const Id = Ui.Id;
const Label = Ui.Label;

const ms = std.time.ns_per_ms;

const Fonts = struct {
    regular: font.Font,
    semibold: font.Font,

    fn init() !Fonts {
        return .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    }

    fn ui(f: *const Fonts, gpa: std.mem.Allocator, width: u32, height: u32) !Ui {
        return .init(gpa, .{ .regular = &f.regular, .semibold = &f.semibold }, try .fromLogical(width, height, .one), .{});
    }
};

fn motion(x: f32, y: f32) platform.event.Kind {
    return .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } };
}

fn press(x: f32, y: f32, b: platform.event.Button, mods: platform.Modifiers) platform.event.Kind {
    return .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = b, .pressed = true, .mods = mods } };
}

fn release(x: f32, y: f32, b: platform.event.Button) platform.event.Kind {
    return .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = b, .pressed = false } };
}

fn key(k: platform.Key, mods: platform.Modifiers) platform.event.Kind {
    return .{ .key = .{ .key = k, .action = .press, .mods = mods } };
}

fn typed(s: []const u8) platform.event.Kind {
    var it = platform.text.Pieces.init(s);
    return .{ .text = it.next().? };
}

/// Drives a scene `S` (`fn build(*S, *Ui) !void`) frame by frame, on a clock of its own.
fn Driver(comptime S: type) type {
    return struct {
        ui: Ui,
        scene: S,
        now: u64 = 0,

        const D = @This();

        fn run(d: *D) !void {
            var n: u32 = 0;
            while (d.ui.needsFrame(d.now)) : (n += 1) {
                if (n > 16) return error.NeverSettles;
                try d.ui.begin(d.now);
                try d.scene.build(&d.ui);
                _ = try d.ui.end();
            }
        }

        /// Each event in a frame of its own (or more, as the core wants), 10 ms apart.
        fn send(d: *D, kinds: []const platform.event.Kind) !void {
            for (kinds) |k| {
                d.now += 10 * ms;
                try d.ui.feed(&.{.{ .time = d.now, .kind = k }});
                try d.run();
            }
        }

        fn click(d: *D, x: f32, y: f32) !void {
            try d.send(&.{ motion(x, y), press(x, y, .left, .{}), release(x, y, .left) });
        }

        /// The packet holds text `s`.
        fn shows(d: *const D, s: []const u8) bool {
            for (d.ui.packet()) |c| switch (c) {
                .text => |t| if (std.mem.eql(u8, t.s, s)) return true,
                else => {},
            };
            return false;
        }

        fn deinit(d: *D) void {
            d.ui.deinit();
        }
    };
}

fn driver(comptime S: type, fonts: *const Fonts, scene: S) !Driver(S) {
    var d: Driver(S) = .{ .ui = try fonts.ui(std.testing.allocator, 400, 300), .scene = scene };
    try d.run();
    return d;
}

/// A column 200 wide at the window's top left.
fn column(ui: *Ui) !void {
    try ui.open(.none, .{ .width = .px(200), .direction = .column });
}

test "a button answers a click and Enter once each; a disabled one neither" {
    const S = struct {
        clicks: u32 = 0,
        enabled: bool = true,
        id: Id = .none,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            s.id = ui.id(@src());
            if (try w.button(ui, s.id, .{ .data = "Go" }, .{ .width = .fill, .enabled = s.enabled })) s.clicks += 1;
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try d.click(50, 10);
    try std.testing.expectEqual(1, d.scene.clicks);
    // The click gave it the focus: Enter is a click, a repeat is not.
    try d.send(&.{key(.enter, .{})});
    try std.testing.expectEqual(2, d.scene.clicks);
    try d.send(&.{.{ .key = .{ .key = .enter, .action = .repeat } }});
    try std.testing.expectEqual(2, d.scene.clicks);
    d.scene.enabled = false;
    d.ui.requestFrame();
    try d.run();
    try d.click(50, 10);
    try d.send(&.{key(.enter, .{})});
    try std.testing.expectEqual(2, d.scene.clicks);
}

test "a toggle flips on a click and on Space" {
    const S = struct {
        on: bool = false,
        changes: u32 = 0,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            if (try w.toggle(ui, ui.id(@src()), &s.on, .{ .data = "Snap" })) s.changes += 1;
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try d.click(180, 10);
    try std.testing.expect(d.scene.on);
    try d.send(&.{key(.space, .{})});
    try std.testing.expect(!d.scene.on);
    try std.testing.expectEqual(2, d.scene.changes);
}

const SliderScene = struct {
    value: f32 = 0,
    changes: u32 = 0,
    id: Id = .none,
    fn build(s: *SliderScene, ui: *Ui) !void {
        try column(ui);
        s.id = ui.id(@src());
        if (try w.slider(ui, s.id, &s.value, .{ .min = -2, .max = 2, .default = 0.5, .origin = 0, .unit = "EV", .label = .{ .data = "Exposure" } })) s.changes += 1;
        ui.close();
    }
};

test "a slider moves with the drag, a tenth as fast with Shift, back to its default on a double click" {
    const fonts = try Fonts.init();
    var d = try driver(SliderScene, &fonts, .{});
    defer d.deinit();
    try std.testing.expect(d.shows("0.00 EV"));
    // 50 of 200 pixels: a quarter of the range of 4.
    try d.send(&.{ motion(100, 10), press(100, 10, .left, .{}), motion(150, 10), release(150, 10, .left) });
    try std.testing.expectApproxEqAbs(1.0, d.scene.value, 1e-5);
    try std.testing.expect(d.shows("+1.00 EV"));
    try d.send(&.{ press(150, 10, .left, .{ .shift = true }), .{ .pointer_motion = .{ .pos = .{ .x = 50, .y = 10 }, .mods = .{ .shift = true } } }, release(50, 10, .left) });
    try std.testing.expectApproxEqAbs(0.8, d.scene.value, 1e-5);
    // Far past the end: held at the end.
    try d.send(&.{ press(50, 10, .left, .{}), motion(-900, 10), release(-900, 10, .left) });
    try std.testing.expectEqual(-2, d.scene.value);
    // Back from past the end: held there until the pointer is over the track again.
    try d.send(&.{ press(100, 10, .left, .{}), motion(900, 10), motion(895, 10) });
    try std.testing.expectEqual(2, d.scene.value);
    try d.send(&.{ motion(110, 10), release(110, 10, .left) });
    try std.testing.expectApproxEqAbs(-2 + 0.2, d.scene.value, 1e-5);
    // Motion and its release in one frame: the value is the release's.
    d.now += 10 * ms;
    try d.ui.feed(&.{ .{ .time = d.now, .kind = press(100, 10, .left, .{}) }, .{ .time = d.now, .kind = motion(150, 10) }, .{ .time = d.now, .kind = motion(160, 10) }, .{ .time = d.now, .kind = release(170, 10, .left) } });
    try d.run();
    try std.testing.expectApproxEqAbs(-1.8 + 1.4, d.scene.value, 1e-5);
    try d.send(&.{ press(50, 10, .left, .{}), release(50, 10, .left), press(50, 10, .left, .{}), release(50, 10, .left) });
    try std.testing.expectEqual(0.5, d.scene.value);
    // The arrows step a hundredth of the range, Shift a tenth of that.
    try d.send(&.{ key(.right, .{}), key(.right, .{}), key(.left, .{ .shift = true }) });
    try std.testing.expectApproxEqAbs(0.5 + 0.08 - 0.004, d.scene.value, 1e-5);
}

test "a slider's number is typed after a right click or Enter; Escape keeps the old one" {
    const fonts = try Fonts.init();
    var d = try driver(SliderScene, &fonts, .{});
    defer d.deinit();
    try d.send(&.{ motion(100, 10), press(100, 10, .right, .{}), release(100, 10, .right) });
    // Everything selected: typing replaces it; a comma is a point.
    try std.testing.expect(d.shows("0.00"));
    try d.send(&.{ typed("1"), typed(","), typed("2"), typed("5"), key(.backspace, .{}) });
    try std.testing.expect(d.shows("1,2"));
    // Keys while typing reach no shortcut.
    try d.send(&.{key(.a, .{})});
    try std.testing.expectEqual(null, d.ui.peekKey());
    try d.send(&.{key(.enter, .{})});
    try std.testing.expectApproxEqAbs(1.2, d.scene.value, 1e-5);
    try std.testing.expect(d.shows("+1.20 EV"));
    // Enter starts typing too; too large a number is held at the end; Escape cancels.
    try d.send(&.{ key(.enter, .{}), typed("9"), key(.enter, .{}) });
    try std.testing.expectEqual(2, d.scene.value);
    try d.send(&.{ key(.enter, .{}), typed("1"), key(.escape, .{}) });
    try std.testing.expectEqual(2, d.scene.value);
    // Something not a number leaves it as it was.
    try d.send(&.{ key(.enter, .{}), typed("-"), key(.enter, .{}) });
    try std.testing.expectEqual(2, d.scene.value);
}

test "a slider takes a value out of its range or not a number back inside" {
    const fonts = try Fonts.init();
    var d = try driver(SliderScene, &fonts, .{ .value = std.math.nan(f32) });
    defer d.deinit();
    try std.testing.expectEqual(0.5, d.scene.value);
    d.scene.value = 40;
    d.ui.requestFrame();
    try d.run();
    try std.testing.expectEqual(2, d.scene.value);
}

const DropScene = struct {
    choice: usize = 0,
    below: u32 = 0,
    id: Id = .none,
    top: f32 = 0,
    const options = [_]Label{ .{ .data = "As shot" }, .{ .data = "Daylight" }, .{ .data = "Cloudy" }, .{ .data = "Shade" } };
    fn build(s: *DropScene, ui: *Ui) !void {
        try column(ui);
        if (s.top > 0) try ui.leaf(.none, .{ .height = .px(s.top) });
        s.id = ui.id(@src());
        _ = try w.dropdown(ui, s.id, &options, &s.choice, .{});
        // A button the open list covers.
        if (try w.button(ui, ui.id(@src()), .{ .data = "Below" }, .{ .width = .fill })) s.below += 1;
        ui.close();
    }
};

test "a dropdown opens on a click, its list over what is below; a row chosen closes it" {
    const fonts = try Fonts.init();
    var d = try driver(DropScene, &fonts, .{});
    defer d.deinit();
    try std.testing.expect(!d.shows("Cloudy"));
    try d.click(50, 10);
    try std.testing.expect(d.shows("Cloudy"));
    // Rows of 26 after 4 of padding, from 30 (26 + 4) on: the third row is at 30+4+52.
    try d.click(60, 30 + 4 + 52 + 10);
    try std.testing.expectEqual(2, d.scene.choice);
    try std.testing.expectEqual(0, d.scene.below);
    try std.testing.expect(!d.shows("Shade"));
    try std.testing.expect(d.shows("Cloudy"));
}

test "a press outside an open dropdown only closes it" {
    const fonts = try Fonts.init();
    var d = try driver(DropScene, &fonts, .{});
    defer d.deinit();
    try d.click(50, 10);
    try d.click(350, 250);
    try std.testing.expect(!d.shows("Daylight"));
    // The press that closed it reached nothing under it.
    try d.click(50, 10);
    try d.click(300, 40);
    try std.testing.expectEqual(0, d.scene.below);
    try std.testing.expectEqual(0, d.scene.choice);
    // Closed: the button below works again.
    try d.click(50, 40);
    try std.testing.expectEqual(1, d.scene.below);
}

test "a dropdown from the keyboard: ← → change it closed, Enter opens, ↑ ↓ and Enter choose, Escape leaves" {
    const fonts = try Fonts.init();
    var d = try driver(DropScene, &fonts, .{});
    defer d.deinit();
    try d.send(&.{key(.down, .{})});
    try d.send(&.{key(.right, .{})});
    try std.testing.expectEqual(1, d.scene.choice);
    try d.send(&.{ key(.enter, .{}), key(.down, .{}), key(.down, .{}), key(.enter, .{}) });
    try std.testing.expectEqual(3, d.scene.choice);
    try std.testing.expect(!d.shows("Daylight"));
    try d.send(&.{ key(.space, .{}), key(.up, .{}), key(.escape, .{}) });
    try std.testing.expectEqual(3, d.scene.choice);
    try std.testing.expect(!d.shows("Daylight"));
}

test "an open list highlights one row: the pointer's when it moves, the arrows' while it rests" {
    const fonts = try Fonts.init();
    var d = try driver(DropScene, &fonts, .{});
    defer d.deinit();
    try d.click(50, 10);
    // Over the second row (Daylight).
    try d.send(&.{motion(60, 30 + 4 + 26 + 10)});
    try d.send(&.{ key(.down, .{}), key(.down, .{}) });
    try d.send(&.{key(.enter, .{})});
    try std.testing.expectEqual(3, d.scene.choice);
    // One highlighted row at a time.
    try d.click(50, 10);
    try d.send(&.{motion(60, 30 + 4 + 52 + 10)});
    var lit: u32 = 0;
    for (d.ui.packet()) |c| switch (c) {
        .rect => |r| if (r.color == d.ui.theme.highlight) {
            lit += 1;
        },
        else => {},
    };
    try std.testing.expectEqual(1, lit);
}

test "a dropdown near the window's bottom opens its list above itself" {
    const fonts = try Fonts.init();
    var d = try driver(DropScene, &fonts, .{ .top = 250 });
    defer d.deinit();
    try d.click(50, 260);
    var list_bottom: f32 = 0;
    for (d.ui.packet()) |c| switch (c) {
        .text => |t| if (std.mem.eql(u8, t.s, "Shade")) {
            list_bottom = t.y;
        },
        else => {},
    };
    try std.testing.expect(list_bottom > 0 and list_bottom < 250);
}

test "tabs: a press chooses one, the arrows move while they have the focus" {
    const S = struct {
        tab: usize = 0,
        fn build(s: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{});
            _ = try w.tabs(ui, ui.id(@src()), &.{ .{ .data = "Library" }, .{ .data = "Darkroom" } }, &s.tab, .{});
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try d.send(&.{ motion(150, 10), press(150, 10, .left, .{}), release(150, 10, .left) });
    try std.testing.expectEqual(1, d.scene.tab);
    try d.send(&.{ key(.down, .{}), key(.left, .{}) });
    try std.testing.expectEqual(0, d.scene.tab);
    try d.send(&.{key(.left, .{})});
    try std.testing.expectEqual(0, d.scene.tab);
}

test "a section opens and closes; its switch flips without folding it" {
    const S = struct {
        open: bool = false,
        on: bool = true,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            s.open = try w.section(ui, ui.id(@src()), .{ .data = "Exposure" }, .{ .enabled = &s.on });
            if (s.open) try ui.text(.none, .{ .data = "inside" }, .{});
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try std.testing.expect(d.scene.open and d.shows("inside"));
    try d.click(50, 15);
    try std.testing.expect(!d.scene.open and !d.shows("inside"));
    // The switch at the right end.
    try d.click(185, 15);
    try std.testing.expect(!d.scene.on and !d.scene.open);
    // The switch has the focus now: ↓ goes round to the header.
    try d.send(&.{ key(.down, .{}), key(.right, .{}) });
    try std.testing.expect(d.scene.open);
}

test "a heading folds what follows, in capitals with its count and sign" {
    const S = struct {
        open: bool = false,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            s.open = try w.heading(ui, ui.id(@src()), .{ .data = "Tone" }, .{ .count = .{ .data = "1/2" }, .first = true });
            if (s.open) try ui.text(.none, .{ .data = "inside" }, .{});
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try std.testing.expect(d.scene.open and d.shows("inside") and d.shows("TONE") and d.shows("1/2") and d.shows("[\u{2212}]"));
    try d.click(50, 20);
    try std.testing.expect(!d.scene.open and !d.shows("inside") and d.shows("[+]"));
    try d.send(&.{key(.right, .{})});
    try std.testing.expect(d.scene.open);
    try d.send(&.{key(.left, .{})});
    try std.testing.expect(!d.scene.open);
    try d.send(&.{key(.enter, .{})});
    try std.testing.expect(d.scene.open);
}

test "a paragraph wraps at whole words to its width, and again when its width changes" {
    const S = struct {
        width: f32 = 200,
        fn build(s: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .width = .px(s.width), .direction = .column });
            try w.paragraph(ui, ui.id(@src()), .{ .data = "Forms the picture from the light: its range, curve and look." }, .{ .size = 12 }, .{ .left = 10, .right = 10 });
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    // Settled: lines that each fit, every word kept in order.
    var lines: [8][]const u8 = undefined;
    var n: usize = 0;
    for (d.ui.packet()) |c| switch (c) {
        .text => |t| {
            try std.testing.expect(d.ui.measure(t.s, .{ .size = 12 }).x <= 180);
            lines[n] = t.s;
            n += 1;
        },
        else => {},
    };
    try std.testing.expect(n >= 2);
    const joined = try std.mem.join(std.testing.allocator, " ", lines[0..n]);
    defer std.testing.allocator.free(joined);
    try std.testing.expectEqualStrings("Forms the picture from the light: its range, curve and look.", joined);
    // Wider: one line.
    d.scene.width = 600;
    d.ui.requestFrame();
    try d.run();
    try std.testing.expect(d.shows("Forms the picture from the light: its range, curve and look."));
    // A word longer than the room stays whole on its own line.
    d.scene.width = 30;
    d.ui.requestFrame();
    try d.run();
    try std.testing.expect(d.shows("Forms") and d.shows("picture"));
}

test "a path wraps after its slashes, every byte kept in order" {
    const path = "/run/media/someone/DATA/fotografia/piramide_vincent/2026";
    const S = struct {
        fn build(_: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .width = .px(120), .direction = .column });
            try w.pathParagraph(ui, ui.id(@src()), .{ .data = path }, .{ .size = 12 }, .{});
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    var joined: std.ArrayList(u8) = .empty;
    defer joined.deinit(std.testing.allocator);
    var n: usize = 0;
    for (d.ui.packet()) |c| switch (c) {
        .text => |t| {
            try std.testing.expect(d.ui.measure(t.s, .{ .size = 12 }).x <= 120);
            try std.testing.expect(std.mem.endsWith(u8, t.s, "/") or std.mem.endsWith(u8, path, t.s));
            try joined.appendSlice(std.testing.allocator, t.s);
            n += 1;
        },
        else => {},
    };
    try std.testing.expect(n >= 3);
    try std.testing.expectEqualStrings(path, joined.items);
}

test "a nested part sits in a drawer a step darker than the module's body, sunk under its header" {
    const S = struct {
        fn build(_: *@This(), ui: *Ui) !void {
            try column(ui);
            const m = try w.nested(ui, ui.id(@src()));
            try ui.text(.none, .{ .data = "Threshold" }, .{});
            m.end();
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    var box: ?Ui.Rect = null;
    var shaded = false;
    for (d.ui.packet()) |c| switch (c) {
        .rect => |r| {
            if (r.color == d.ui.theme.module_nested) box = .{ .x = r.area.x0, .y = r.area.y0, .w = r.area.x1 - r.area.x0, .h = r.area.y1 - r.area.y0 };
            // The shade's first line, on the drawer's top edge.
            if (box != null and r.color >> 24 != 0xff and r.area.y0 == box.?.y) shaded = true;
        },
        else => {},
    };
    try std.testing.expect(box != null and shaded and d.shows("Threshold"));
    try std.testing.expect(d.ui.theme.module_nested != d.ui.theme.module_body);
}

test "a histogram follows the pointer with frames of its own and says where it is" {
    const S = struct {
        at: ?f32 = null,
        bins: [64]u32 = blk: {
            var b: [64]u32 = undefined;
            for (&b, 0..) |*v, i| v.* = @intCast(i * i);
            break :blk b;
        },
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            s.at = try w.histogram(ui, ui.id(@src()), &.{.{ .bins = &s.bins, .color = 0x80c0c0c0 }}, .{});
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try std.testing.expectEqual(null, d.scene.at);
    var rects: usize = 0;
    for (d.ui.packet()) |c| if (c == .rect) {
        rects += 1;
    };
    // The background and a column per pixel but the first (empty bin).
    try std.testing.expect(rects > 150 and rects <= 201);
    try d.send(&.{motion(50, 40)});
    try std.testing.expectApproxEqAbs(0.25, d.scene.at.?, 1e-5);
    // Motion over it is a frame, though nothing else changes under the pointer.
    d.now += ms;
    try d.ui.feed(&.{.{ .time = d.now, .kind = motion(150, 40) }});
    try std.testing.expect(d.ui.needsFrame(d.now));
    try d.run();
    try std.testing.expectApproxEqAbs(0.75, d.scene.at.?, 1e-5);
    try d.send(&.{motion(350, 40)});
    try std.testing.expectEqual(null, d.scene.at);
}

test "a scrolled view moves with the wheel and its bar, within its content, and writes only rows in view" {
    const S = struct {
        first: usize = 0,
        end: usize = 0,
        offset: f32 = 0,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            const sc = try w.scroll(ui, ui.id(@src()), .{ .height = .px(100) });
            const r = sc.rows(50, 20);
            s.first = r.first;
            s.end = r.end;
            s.offset = sc.offset;
            try ui.leaf(.none, .{ .height = .px(r.before) });
            for (r.first..r.end) |i| try ui.textIn(.none, .{ .data = try ui.print("Row {d}", .{i}) }, .{}, .{ .height = .px(20) });
            try ui.leaf(.none, .{ .height = .px(r.after) });
            try sc.end();
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try std.testing.expectEqual(0, d.scene.first);
    try std.testing.expectEqual(6, d.scene.end);
    try d.send(&.{.{ .scroll = .{ .pos = .{ .x = 50, .y = 50 }, .delta = .{ .x = 0, .y = 210 }, .source = .wheel } }});
    try std.testing.expectEqual(210, d.scene.offset);
    try std.testing.expectEqual(10, d.scene.first);
    try std.testing.expect(d.shows("Row 12") and !d.shows("Row 9"));
    try d.send(&.{.{ .scroll = .{ .pos = .{ .x = 50, .y = 50 }, .delta = .{ .x = 0, .y = 5000 }, .source = .wheel } }});
    try std.testing.expectEqual(900, d.scene.offset);
    // The bar: 100 tall in 1000 of content, its thumb 24 tall at the bottom; dragged up by
    // its whole span, back to the top.
    try d.send(&.{ motion(195, 90), press(195, 90, .left, .{}), motion(195, 14), release(195, 14, .left) });
    try std.testing.expectEqual(0, d.scene.offset);
}

test "a scrolled view in a sheet shows its bar: the thumb is there to drag" {
    const S = struct {
        open: bool = true,
        offset: f32 = 0,
        view: ?Ui.Rect = null,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            const sheet = try w.sheet(ui, ui.id(@src()), &s.open, .{ .data = "Sheet" }, .{ .width = 300 }) orelse {
                ui.close();
                return;
            };
            const id = ui.id(@src());
            const sc = try w.scroll(ui, id, .{ .height = .px(100) });
            for (0..50) |i| try ui.textIn(.none, .{ .data = try ui.print("Row {d}", .{i}) }, .{}, .{ .height = .px(20) });
            s.offset = sc.offset;
            try sc.end();
            sheet.end();
            s.view = ui.interaction(id).rect;
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    const v = d.scene.view.?;
    // The thumb at the right edge, at the top; dragged down by half the view.
    const x = v.x + v.w - 5;
    try d.send(&.{ motion(x, v.y + 5), press(x, v.y + 5, .left, .{}), motion(x, v.y + 55), release(x, v.y + 55, .left) });
    try std.testing.expect(d.scene.open);
    try std.testing.expect(d.scene.offset > 100);
}

const MenuScene = struct {
    picked: ?usize = null,
    button_clicks: u32 = 0,
    target: Id = .none,
    fn build(s: *MenuScene, ui: *Ui) !void {
        try column(ui);
        s.target = ui.id(@src());
        try ui.leaf(s.target, .{ .width = .fill, .height = .px(100), .hit = true });
        if (try w.button(ui, ui.id(@src()), .{ .data = "Under" }, .{ .width = .fill })) s.button_clicks += 1;
        ui.close();
        if (try w.contextMenu(ui, s.target)) |opened| {
            var m = opened;
            defer m.end();
            if (try m.item(.{ .data = "Copy" }, .{ .shortcut = .{ .data = "Ctrl+C" } })) s.picked = 0;
            if (try m.item(.{ .data = "Paste" }, .{ .enabled = false })) s.picked = 1;
            try m.separator();
            if (try m.item(.{ .data = "Reset" }, .{})) s.picked = 2;
        }
    }
};

test "a right click opens a menu at the pointer; a row clicked is chosen once and closes it" {
    const fonts = try Fonts.init();
    var d = try driver(MenuScene, &fonts, .{});
    defer d.deinit();
    try d.send(&.{ motion(20, 20), press(20, 20, .right, .{}), release(20, 20, .right) });
    try std.testing.expect(d.shows("Copy") and d.shows("Ctrl+C"));
    // The menu's first row: 2 past the point, 4 of padding, 26 a row.
    try d.click(60, 20 + 2 + 4 + 13);
    try std.testing.expectEqual(0, d.scene.picked);
    try std.testing.expect(!d.shows("Copy"));
    // A disabled row is not chosen and leaves it open.
    try d.send(&.{ motion(20, 20), press(20, 20, .right, .{}), release(20, 20, .right) });
    d.scene.picked = null;
    try d.click(60, 20 + 2 + 4 + 26 + 13);
    try std.testing.expectEqual(null, d.scene.picked);
    try std.testing.expect(d.shows("Copy"));
}

test "a row under a menu or a sheet is not lit by the pointer over them; a control of its own keeps it lit" {
    const S = struct {
        row: Id = .none,
        sheet: bool = false,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            s.row = ui.id(@src());
            const r = try w.listRow(ui, s.row, .{ .height = 100 });
            _ = try w.button(ui, ui.id(@src()), .{ .data = "Pin" }, .{});
            r.end();
            ui.close();
            if (try w.contextMenu(ui, s.row)) |opened| {
                var m = opened;
                defer m.end();
                _ = try m.item(.{ .data = "Copy" }, .{});
            }
            if (try w.sheet(ui, ui.id(@src()), &s.sheet, .{ .data = "Sheet" }, .{ .width = 300 })) |sh| sh.end();
        }
        fn lit(d: anytype) bool {
            for (d.ui.packet()) |c| if (c == .rect and c.rect.color == d.ui.theme.control_hover) return true;
            return false;
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try d.send(&.{motion(150, 80)});
    try std.testing.expect(d.ui.pointerOver(d.scene.row) and S.lit(&d));
    // On its button it stays the row's.
    const pin = d.ui.rects.get(d.scene.row).?;
    try d.send(&.{motion(pin.x + 20, pin.y + pin.h / 2)});
    try std.testing.expect(d.ui.pointerOver(d.scene.row));
    try d.send(&.{ motion(150, 50), press(150, 50, .right, .{}), release(150, 50, .right), motion(180, 70) });
    try std.testing.expect(d.shows("Copy"));
    try std.testing.expect(!d.ui.pointerOver(d.scene.row) and !S.lit(&d));
    // Beside the menu too: a press there only closes it.
    try d.send(&.{motion(20, 80)});
    try std.testing.expect(!S.lit(&d));
    try d.send(&.{key(.escape, .{})});
    try std.testing.expect(S.lit(&d));
    d.scene.sheet = true;
    d.ui.requestFrame();
    try d.run();
    try d.send(&.{motion(21, 80)});
    try std.testing.expect(!S.lit(&d));
}

test "a menu from the keyboard skips disabled rows; Escape and a press outside close it" {
    const fonts = try Fonts.init();
    var d = try driver(MenuScene, &fonts, .{});
    defer d.deinit();
    try d.send(&.{ motion(20, 20), press(20, 20, .right, .{}), release(20, 20, .right) });
    try d.send(&.{ motion(390, 290), key(.down, .{}), key(.down, .{}), key(.enter, .{}) });
    try std.testing.expectEqual(2, d.scene.picked);
    try d.send(&.{ motion(20, 20), press(20, 20, .right, .{}), release(20, 20, .right), key(.escape, .{}) });
    try std.testing.expect(!d.shows("Copy"));
    // The button under the menu's spot is not pressed by the press that closes it.
    try d.send(&.{ motion(150, 80), press(150, 80, .right, .{}), release(150, 80, .right) });
    try d.click(20, 110);
    try std.testing.expect(!d.shows("Copy"));
    try std.testing.expectEqual(0, d.scene.button_clicks);
    try d.click(20, 110);
    try std.testing.expectEqual(1, d.scene.button_clicks);
}

test "a menu opened from a button hangs at its right edge" {
    const S = struct {
        quit: bool = false,
        menu: Id = .none,
        fn build(s: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .width = .fill, .align_x = .end });
            const gear = ui.id(@src());
            s.menu = ui.id(@src());
            if (try w.button(ui, gear, .{ .data = "Gear" }, .{ .kind = .ghost })) try w.openMenu(ui, s.menu);
            ui.close();
            const r = ui.interaction(gear).rect orelse Ui.Rect{};
            if (try w.menu(ui, s.menu, .{ .anchor = .{ .rect = r }, .at = .{ .end, .end }, .pivot = .{ .end, .start } })) |opened| {
                var m = opened;
                defer m.end();
                if (try m.item(.{ .data = "Quit" }, .{})) s.quit = true;
            }
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try d.click(390, 10);
    var x: f32 = 0;
    for (d.ui.packet()) |c| switch (c) {
        .text => |t| if (std.mem.eql(u8, t.s, "Quit")) {
            x = t.x;
        },
        else => {},
    };
    // At least 200 wide, its right edge on the window's: the words start near 200.
    try std.testing.expect(x > 190 and x < 220);
    try d.click(x + 5, 26 + 4 + 4 + 13);
    try std.testing.expect(d.scene.quit);
}

test "a floating element is drawn after the tree and out of its clips" {
    const S = struct {
        fn build(_: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .width = .px(100), .height = .px(50), .clip = true, .fill = 0xff111111 });
            try ui.leaf(.none, .{ .width = .px(80), .height = .px(80), .fill = 0xff222222, .float = .{ .anchor = .{ .point = .{ .x = 10, .y = 10 } } } });
            ui.close();
            try ui.leaf(.none, .{ .width = .px(30), .height = .px(30), .fill = 0xff333333 });
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    const p = d.ui.packet();
    // The tree, its clip closed, then the float with no clip around it.
    var depth: i32 = 0;
    var float_depth: i32 = -1;
    var order: [3]u32 = undefined;
    var n: usize = 0;
    for (p) |c| switch (c) {
        .push_clip => depth += 1,
        .pop_clip => depth -= 1,
        .rect => |r| {
            if (n < 3) order[n] = r.color;
            n += 1;
            if (r.color == 0xff222222) float_depth = depth;
        },
        else => {},
    };
    try std.testing.expectEqualSlices(u32, &.{ 0xff111111, 0xff333333, 0xff222222 }, &order);
    try std.testing.expectEqual(0, float_depth);
}

/// Every widget and the shell, and events from bytes.
const All = struct {
    shell: shell.Shell,
    value: f32 = 0.3,
    second: f32 = 2,
    width: f32 = 150,
    on: bool = false,
    choice: usize = 0,
    tab: usize = 0,
    bins: [32]u32 = @splat(7),
    fn build(s: *All, ui: *Ui) !void {
        if (s.shell.id == .none) s.shell.id = ui.id(@src());
        try ui.open(.none, .{ .width = .fill, .direction = .column });
        if (try shell.bar(ui, &s.shell)) |c| switch (c) {
            .toggle_maximize => ui.window_state.maximized = !ui.window_state.maximized,
            // Every other tab empty, the others named.
            .new_tab => _ = try s.shell.tabs.add(if (s.shell.tabs.count() % 2 == 0) null else "photo.ORF"),
            else => {},
        };
        try shell.sheets(ui, &s.shell);
        ui.close();
        try ui.open(.none, .{ .width = .fill });
        try ui.leaf(.none, .{ .width = .fill, .height = .px(20) });
        if (s.shell.showsSidebar()) {
            _ = try w.splitter(ui, ui.id(@src()), &s.width, .{ .min = 100, .max = 300, .default = 150 });
            try ui.open(.none, .{ .width = .px(s.width), .direction = .column });
            if (try w.module(ui, ui.id(@src()), .{ .data = "M" }, .{ .first = true, .enabled = &s.on })) |m| {
                defer m.end();
                _ = try w.slider(ui, ui.id(@src()), &s.second, .{ .min = 0, .max = 4 });
            }
            ui.close();
        }
        ui.close();
        try ui.open(.none, .{ .width = .px(220), .direction = .column, .gap = 2 });
        _ = try w.tabs(ui, ui.id(@src()), &.{ .{ .data = "A" }, .{ .data = "B" } }, &s.tab, .{});
        _ = try w.iconSwitch(ui, ui.id(@src()), &s.on, paintNothing, .{ .tip = .{ .data = "I" } });
        const sc = try w.scroll(ui, ui.id(@src()), .{ .height = .px(150) });
        if (try w.section(ui, ui.id(@src()), .{ .data = "S" }, .{ .enabled = &s.on })) {
            _ = try w.slider(ui, ui.id(@src()), &s.value, .{ .min = -1, .max = 1, .origin = 0 });
            _ = try w.dropdown(ui, ui.id(@src()), &DropScene.options, &s.choice, .{});
            _ = try w.toggle(ui, ui.id(@src()), &s.on, .{ .data = "T" });
            _ = try w.button(ui, ui.id(@src()), .{ .data = "B" }, .{});
        }
        _ = try w.histogram(ui, ui.id(@src()), &.{.{ .bins = &s.bins, .color = 0x80ffffff }}, .{ .height = 40 });
        _ = try scopes.scope(ui, ui.id(@src()), &s.shell.scope, null, .{ .height = 40 });
        for (0..8) |i| try ui.leaf(.none, .{ .height = .px(20 + @as(f32, @floatFromInt(i))) });
        try sc.end();
        const target = ui.id(@src());
        try ui.leaf(target, .{ .width = .fill, .height = .px(30), .hit = true });
        ui.close();
        if (try w.contextMenu(ui, target)) |opened| {
            var m = opened;
            defer m.end();
            _ = try m.item(.{ .data = "X" }, .{ .checked = true });
            try m.separator();
            _ = try m.item(.{ .data = "Y" }, .{ .enabled = false });
        }
    }
};

fn paintNothing(p: *Ui.Painter, a: Ui.Rect, color: u32) std.mem.Allocator.Error!void {
    try p.rect(a, color, 0, 1);
}

fn session(gpa: std.mem.Allocator, bytes: []const u8) !void {
    const fonts = try Fonts.init();
    var ui = try fonts.ui(gpa, 120 + @as(u32, if (bytes.len > 0) bytes[0] else 0), 300);
    defer ui.deinit();
    var s: All = .{ .shell = .init(gpa) };
    defer s.shell.deinit();
    var t: u64 = 0;
    var i: usize = 1;
    while (i + 3 < bytes.len and i < 400) : (i += 4) {
        t += @as(u64, bytes[i]) * ms;
        const x: f32 = @floatFromInt(bytes[i + 1]);
        const y: f32 = @as(f32, @floatFromInt(bytes[i + 2])) * 1.2;
        const op = bytes[i + 3];
        const k: platform.event.Kind = switch (op % 10) {
            0, 1 => motion(x, y),
            2 => press(x, y, if (op & 0x80 != 0) .right else if (op & 0x20 != 0) .middle else .left, .{ .shift = op & 0x40 != 0 }),
            3 => release(x, y, if (op & 0x80 != 0) .right else if (op & 0x20 != 0) .middle else .left),
            4 => key(([_]platform.Key{ .tab, .enter, .escape, .up, .down, .left, .right, .space, .backspace, .home, .end, .b, .comma, .l, .t, .w })[(op >> 4) % 16], .{ .shift = op & 0x80 != 0, .ctrl = op & 0x08 != 0, .alt = op & 0x04 != 0 }),
            5 => typed(([_][]const u8{ "1", ".", "-", ",", "x", "9", "?", "?" })[(op >> 4) % 8]),
            6 => .{ .scroll = .{ .pos = .{ .x = x, .y = y }, .delta = .{ .x = 0, .y = @as(f32, @floatFromInt(op >> 3)) - 16 }, .source = .wheel } },
            7 => .{ .resize = try .fromLogical(1 + @as(u32, bytes[i + 1]) * 2, 1 + @as(u32, bytes[i + 2]) * 2, .one) },
            8 => .pointer_leave,
            else => .{ .focus = op & 0x80 != 0 },
        };
        try ui.feed(&.{.{ .time = t, .kind = k }});
        var frames: u32 = 0;
        while (ui.needsFrame(t)) : (frames += 1) {
            if (frames > 12) @panic("frames never settle");
            try ui.begin(t);
            try s.build(&ui);
            _ = try ui.end();
            var depth: i32 = 0;
            for (ui.packet()) |c| switch (c) {
                .push_clip => depth += 1,
                .pop_clip => depth -= 1,
                .rect => |r| inline for (.{ r.area.x0, r.area.y0, r.area.x1, r.area.y1 }) |f| if (!std.math.isFinite(f)) @panic("rect not finite"),
                .line => |l| inline for (.{ l.ax, l.ay, l.bx, l.by }) |f| if (!std.math.isFinite(f)) @panic("line not finite"),
                .text => |tx| if (!std.math.isFinite(tx.x) or !std.math.isFinite(tx.y)) @panic("text not finite"),
                .shape => |sh| inline for (.{ sh.x, sh.y, sh.px }) |f| if (!std.math.isFinite(f)) @panic("shape not finite"),
                .photo => {},
                .image => |im| if (im.pixels.len != @as(usize, im.width) * im.height) @panic("image not its size"),
            };
            if (depth != 0) @panic("clips unbalanced");
            if (ui.stats.duplicate_ids != 0) @panic("duplicate ids");
            if (!std.math.isFinite(s.value) or s.value < -1 or s.value > 1) @panic("slider out of range");
            if (s.choice >= DropScene.options.len) @panic("dropdown out of range");
            if (!std.math.isFinite(s.second) or s.second < 0 or s.second > 4) @panic("second slider out of range");
            if (s.width < 100 or s.width > 300 or s.width != @round(s.width)) @panic("splitter out of range");
        }
    }
}

const seeds = [_][]const u8{
    "\x40" ++ "\x01\x20\x30\x00" ++ "\x01\x20\x30\x02" ++ "\x01\x20\x30\x03" ++ "\x01\x60\x40\x42" ++ "\x01\x90\x40\x00" ++ "\x01\x90\x40\x03" ++ "\x01\x00\x00\x84" ++ "\x01\x00\x00\x15" ++ "\x01\x00\x00\x14",
    "\x00" ++ "\x01\x30\xe0\x82" ++ "\x01\x30\xe0\x83" ++ "\x01\x40\xe8\x02" ++ "\x01\x40\xe8\x03" ++ "\x01\x10\x50\x06" ++ "\x01\x10\x50\xf6" ++ "\x02\x00\x00\x44" ++ "\x02\x00\x00\x24" ++ "\x02\x00\x00\x07",
};

test "fuzz: every widget under events from bytes keeps every frame sound" {
    try core.testing.fuzzParser(session, &seeds);
}

test "widget frames survive every failed allocation" {
    for (seeds) |s| try core.testing.expectAllocationFailureSafe(session, s);
}

test "typing in a slider, Tab goes on typing in the next one (Shift+Tab back); the first keeps its number" {
    const S = struct {
        a: f32 = 0,
        b: f32 = 0,
        on: bool = false,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            _ = try w.slider(ui, ui.id(@src()), &s.a, .{ .max = 10 });
            // A switch between them: Tab while typing skips it.
            _ = try w.toggle(ui, ui.id(@src()), &s.on, null);
            _ = try w.slider(ui, ui.id(@src()), &s.b, .{ .max = 10 });
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try d.send(&.{ key(.down, .{}), key(.enter, .{}), typed("3"), key(.tab, .{}) });
    try std.testing.expectEqual(3, d.scene.a);
    try std.testing.expect(d.ui.typing());
    try d.send(&.{ typed("4"), key(.tab, .{ .shift = true }) });
    try std.testing.expectEqual(4, d.scene.b);
    try std.testing.expect(d.ui.typing());
    try d.send(&.{ typed("5"), key(.enter, .{}) });
    try std.testing.expectEqual(5, d.scene.a);
    try std.testing.expect(!d.ui.typing() and !d.scene.on);
    // Not typing: ↓ goes through every control, ← → change the slider.
    try d.send(&.{ key(.right, .{}), key(.down, .{}), key(.space, .{}) });
    try std.testing.expect(d.scene.a > 5 and d.scene.on);
}

test "a splitter sizes the panel after it from where it was pressed, within its limits; a double click puts it back" {
    const S = struct {
        width: f32 = 320,
        fn build(s: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .width = .fill, .height = .fill });
            try ui.leaf(.none, .{ .width = .fill, .height = .fill });
            _ = try w.splitter(ui, ui.id(@src()), &s.width, .{ .min = 100, .max = 300, .default = 150 });
            try ui.leaf(.none, .{ .width = .px(s.width), .height = .fill });
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    // Out of its limits at first: brought in.
    try std.testing.expectEqual(300, d.scene.width);
    // The handle: 6 px before the panel's 300, from x 94.
    try d.send(&.{ motion(97, 100), press(97, 100, .left, .{}), motion(197, 100) });
    try std.testing.expectEqual(200, d.scene.width);
    // Past the minimum it stops; back, it follows at once.
    try d.send(&.{motion(390, 100)});
    try std.testing.expectEqual(100, d.scene.width);
    try d.send(&.{motion(187, 100)});
    try std.testing.expectEqual(210, d.scene.width);
    try d.send(&.{ motion(177, 100), release(177, 100, .left) });
    try std.testing.expectEqual(220, d.scene.width);
    const x = 400 - 220 - 3;
    try d.send(&.{ motion(x, 50), press(x, 50, .left, .{}), release(x, 50, .left), press(x, 50, .left, .{}), release(x, 50, .left) });
    try std.testing.expectEqual(150, d.scene.width);
}

test "modules: an open one's body is a drawer across, sunk under its header and closed by a line; none above the first, no divider after a drawer" {
    const S = struct {
        on: bool = true,
        open: [2]bool = @splat(false),
        fn build(s: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .width = .px(240), .direction = .column, .fill = ui.theme.panel });
            for (0..2) |i| if (try w.module(ui, ui.idIndex(@src(), i), .{ .data = if (i == 0) "Exposure" else "Tint" }, .{ .first = i == 0, .after_open = i == 1 and s.open[0], .open = i == 0, .enabled = &s.on })) |m| {
                defer m.end();
                s.open[i] = true;
                try ui.text(.none, .{ .data = "inside" }, .{});
            } else {
                s.open[i] = false;
            };
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try std.testing.expectEqual([2]bool{ true, false }, d.scene.open);
    const t = d.ui.theme;
    var lines: [2]?f32 = .{ null, null };
    var shade: ?f32 = null;
    var body: ?Ui.Rect = null;
    for (d.ui.packet()) |c| switch (c) {
        .rect => |r| if (r.area.y1 - r.area.y0 == 1 and r.area.x1 - r.area.x0 == 240) {
            if (r.color == t.divider) {
                if (lines[0] == null) lines[0] = r.area.y0 else lines[1] = r.area.y0;
            }
            if (r.color == @as(u32, t.drawer_shade) << 24) shade = r.area.y0;
        } else if (r.color == t.module_body) {
            body = .{ .x = r.area.x0, .y = r.area.y0, .w = r.area.x1 - r.area.x0, .h = r.area.y1 - r.area.y0 };
        },
        else => {},
    };
    try std.testing.expectEqual(0, body.?.x);
    try std.testing.expectEqual(240, body.?.w);
    // The header keeps the sidebar's colour: the body starts under it, its shade on top, its
    // line at the bottom; the second module has no divider of its own.
    try std.testing.expectEqual(t.control_height + 4, body.?.y);
    try std.testing.expectEqual(body.?.y, shade.?);
    try std.testing.expectEqual(body.?.y + body.?.h - 1, lines[0].?);
    try std.testing.expectEqual(null, lines[1]);
    // The second opens on a click on its header, after a little air.
    try d.click(40, body.?.y + body.?.h + 8 + 15);
    try std.testing.expectEqual([2]bool{ true, true }, d.scene.open);
}

const luminance = theme.luminance;
const contrast = theme.contrast;

test "the three themes: neutral greys but the accent, the stars and the computed tag, words readable, an open module a step darker" {
    for ([_]Ui.Theme.Kind{ .light, .medium, .dark }) |kind| {
        const t: Ui.Theme = .of(kind);
        const info = @typeInfo(Ui.Theme).@"struct";
        inline for (info.field_names, info.field_types) |name, T| if (T == u32) {
            const c = @field(t, name);
            const coloured = comptime std.mem.startsWith(u8, name, "accent") or std.mem.eql(u8, name, "star") or std.mem.eql(u8, name, "computed");
            if (!coloured) {
                const r = (c >> 16) & 0xff;
                try std.testing.expect(r == (c >> 8) & 0xff and r == c & 0xff);
            }
            if (!std.mem.eql(u8, name, "shadow")) try std.testing.expectEqual(0xff, c >> 24);
        };
        for ([_]u32{ t.panel, t.workspace, t.bar, t.module_body, t.control, t.popup }) |bg| {
            try std.testing.expect(contrast(t.text, bg) >= 4.5);
            try std.testing.expect(contrast(t.text_dim, bg) >= 3);
        }
        // Small words are read on all of these; a field is seen by its outline.
        for ([_]u32{ t.panel, t.workspace, t.bar, t.module_body, t.popup, t.field }) |bg| {
            try std.testing.expect(contrast(t.text_dim, bg) >= 4.5);
            try std.testing.expect(contrast(t.edge, bg) >= 3);
        }
        try std.testing.expect(contrast(t.on_accent, t.accent) >= 4.5);
        try std.testing.expect(contrast(t.on_computed, t.computed) >= 4.5);
        try std.testing.expect(contrast(t.focus, t.control) >= 3);
        try std.testing.expect(luminance(t.module_body) < luminance(t.panel));
        try std.testing.expect(contrast(t.module_body, t.panel) < 1.25);
    }
}

test "icon switches: on sits on the accent; the icon stands 3:1 off what is behind it in every state and theme" {
    for ([_]Ui.Theme.Kind{ .light, .medium, .dark }) |kind| {
        const t: Ui.Theme = .of(kind);
        for ([_]bool{ false, true }) |on| for ([_]bool{ false, true }) |hovered| for ([_]bool{ false, true }) |held| {
            const c = t.iconSwitch(on, hovered, held);
            // The bar's switches lie on the bar.
            const behind = theme.over(c.fill, t.bar);
            try std.testing.expect(contrast(c.icon, behind) >= 3);
        };
        // On reads as on by its brightness, not by its hue alone.
        try std.testing.expect(contrast(t.iconSwitch(true, false, false).fill, t.bar) >= 3);
        // A tooltip's words.
        try std.testing.expect(contrast(t.text, t.popup) >= 4.5);
    }
    try std.testing.expectEqual(@as(u32, 0xff1b1b1b), theme.over(0, 0xff1b1b1b));
    try std.testing.expectEqual(@as(u32, 0xff808080), theme.over(0x80ffffff, 0xff000000));
    try std.testing.expectApproxEqAbs(@as(f64, 21), contrast(0xffffffff, 0xff000000), 1e-9);
}

test "an icon switch flips on a click and Enter; its tooltip shows once the pointer rests, goes on a press, comes at once with the keys' focus" {
    const S = struct {
        on: bool = false,
        changes: u32 = 0,
        fn build(s: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .direction = .column, .padding = .all(40) });
            const draw = struct {
                fn f(p: *Ui.Painter, a: Ui.Rect, color: u32) std.mem.Allocator.Error!void {
                    try p.rect(a, color, 0, 0);
                }
            }.f;
            if (try w.iconSwitch(ui, ui.id(@src()), &s.on, draw, .{ .tip = .{ .data = "Tip · K" } })) s.changes += 1;
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    try d.send(&.{motion(50, 50)});
    try std.testing.expect(!d.shows("Tip · K"));
    // Resting: the frame it asked for shows it.
    d.now += w.tooltip_delay_ns;
    try std.testing.expect(d.ui.needsFrame(d.now));
    try d.run();
    try std.testing.expect(d.shows("Tip · K"));
    try d.send(&.{ press(50, 50, .left, .{}), release(50, 50, .left) });
    try std.testing.expect(d.scene.on);
    try std.testing.expect(!d.shows("Tip · K"));
    d.now += 2 * w.tooltip_delay_ns;
    d.ui.requestFrame();
    try d.run();
    try std.testing.expect(!d.shows("Tip · K"));
    // Left, and back: it waits again.
    try d.send(&.{ motion(300, 250), motion(50, 50) });
    try std.testing.expect(!d.shows("Tip · K"));
    // Enter on the focused switch flips it back.
    try d.send(&.{key(.enter, .{})});
    try std.testing.expect(!d.scene.on);
    try std.testing.expectEqual(2, d.scene.changes);
    // Focused from the keyboard, away from the pointer: shown at once.
    try d.send(&.{ motion(300, 250), key(.escape, .{}), key(.down, .{}) });
    try std.testing.expect(d.shows("Tip · K"));
}

test "segmented: a press chooses, ← → move while focused, the chosen one in semibold" {
    const S = struct {
        choice: usize = 0,
        id: Id = .none,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            s.id = ui.id(@src());
            _ = try w.segmented(ui, s.id, &.{ .{ .data = "One" }, .{ .data = "Two" }, .{ .data = "Three" } }, &s.choice, .{});
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    // Three of the same width across 200 (2 of padding, 2 between): the last from about 134.
    try d.click(170, 13);
    try std.testing.expectEqual(2, d.scene.choice);
    for (d.ui.packet()) |c| if (c == .text) {
        const t = c.text;
        try std.testing.expectEqual(std.mem.eql(u8, t.s, "Three"), t.weight == .semibold);
    };
    d.ui.setFocus(d.scene.id);
    try d.send(&.{key(.left, .{})});
    try std.testing.expectEqual(1, d.scene.choice);
    try d.send(&.{ key(.left, .{}), key(.left, .{}) });
    try std.testing.expectEqual(0, d.scene.choice);
    try d.send(&.{key(.right, .{})});
    try std.testing.expectEqual(1, d.scene.choice);
}

test "segmented: none chosen past the last, no word in semibold, until a press or an arrow chooses" {
    const S = struct {
        choice: usize = 3,
        id: Id = .none,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            s.id = ui.id(@src());
            _ = try w.segmented(ui, s.id, &.{ .{ .data = "One" }, .{ .data = "Two" }, .{ .data = "Three" } }, &s.choice, .{});
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    for (d.ui.packet()) |c| if (c == .text) try std.testing.expect(c.text.weight != .semibold);
    try std.testing.expectEqual(3, d.scene.choice);
    d.ui.setFocus(d.scene.id);
    try d.send(&.{key(.right, .{})});
    try std.testing.expectEqual(0, d.scene.choice);
    d.scene.choice = 3;
    try d.send(&.{key(.left, .{})});
    try std.testing.expectEqual(2, d.scene.choice);
    d.scene.choice = 3;
    try d.click(100, 13);
    try std.testing.expectEqual(1, d.scene.choice);
}

test "a splitter over a panel's edge and a scroll's thin thumb take none of the content's width" {
    const S = struct {
        width: f32 = 240,
        panel: Id = .none,
        row: Id = .none,
        fn build(s: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .width = .fill, .height = .fill });
            try ui.leaf(.none, .{ .width = .fill });
            s.panel = ui.id(@src());
            const h = if (ui.interaction(s.panel).rect) |r| r.h else 0;
            try ui.open(s.panel, .{ .width = .px(s.width), .height = .fill, .direction = .column });
            _ = try w.splitter(ui, ui.id(@src()), &s.width, .{ .over = h });
            const sc = try w.scroll(ui, ui.id(@src()), .{});
            s.row = ui.id(@src());
            try ui.leaf(s.row, .{ .width = .fill, .height = .px(1000) });
            try sc.end();
            ui.close();
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    const panel = d.ui.interaction(d.scene.panel).rect.?;
    const row = d.ui.interaction(d.scene.row).rect.?;
    // The content starts at the panel's edge and reaches its other one, though it scrolls.
    try std.testing.expectEqual(panel.x, row.x);
    try std.testing.expectEqual(panel.w, row.w);
    // The edge is still taken: dragged left, the panel widens.
    try d.send(&.{ motion(panel.x + 2, 50), press(panel.x + 2, 50, .left, .{}), motion(panel.x - 18, 50), release(panel.x - 18, 50, .left) });
    try std.testing.expectEqual(260, d.scene.width);
}

test "the splitter of a panel at the left lies past its right edge, clear of the scroll's thumb" {
    const S = struct {
        width: f32 = 240,
        panel: Id = .none,
        fn build(s: *@This(), ui: *Ui) !void {
            try ui.open(.none, .{ .width = .fill, .height = .fill, .reversed = true });
            try ui.leaf(.none, .{ .width = .fill });
            s.panel = ui.id(@src());
            const h = if (ui.interaction(s.panel).rect) |r| r.h else 0;
            try ui.open(s.panel, .{ .width = .px(s.width), .height = .fill, .direction = .column });
            _ = try w.splitter(ui, ui.id(@src()), &s.width, .{ .over = h, .panel_after = false });
            ui.close();
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    const panel = d.ui.interaction(d.scene.panel).rect.?;
    try std.testing.expectEqual(0, panel.x);
    // Inside the panel nothing is taken; past its edge, dragged right, it widens.
    try d.send(&.{ motion(panel.w - 4, 50), press(panel.w - 4, 50, .left, .{}), motion(panel.w + 16, 50), release(panel.w + 16, 50, .left) });
    try std.testing.expectEqual(240, d.scene.width);
    try d.send(&.{ motion(panel.w + 2, 50), press(panel.w + 2, 50, .left, .{}), motion(panel.w + 22, 50), release(panel.w + 22, 50, .left) });
    try std.testing.expectEqual(260, d.scene.width);
}

test "compact: rows and sliders closer, text as large, nothing to press under 24 pixels" {
    for (std.enums.values(Ui.Theme.Kind)) |kind| {
        const n = Ui.Theme.of(kind);
        const c = n.spaced(.compact);
        try std.testing.expectEqual(n, n.spaced(.normal));
        try std.testing.expectEqual(n.text_size, c.text_size);
        try std.testing.expectEqual(n.small_size, c.small_size);
        for ([_][2]f32{ .{ n.control_height, c.control_height }, .{ n.row_height, c.row_height }, .{ n.slider_height, c.slider_height }, .{ n.layer_height, c.layer_height } }) |p| {
            try std.testing.expect(p[1] < p[0] and p[1] >= 24);
        }
    }
}

test "a slider's track: the accent from where it starts to the value, none at it; a gradient instead when given" {
    const S = struct {
        value: f32 = 100,
        tint: f32 = 0,
        fn build(s: *@This(), ui: *Ui) !void {
            try column(ui);
            _ = try w.slider(ui, ui.id(@src()), &s.value, .{ .min = 0, .max = 200, .default = 100, .from = 100, .label = .{ .data = "Amount" } });
            _ = try w.slider(ui, ui.id(@src()), &s.tint, .{ .min = -1, .max = 1, .origin = 0, .label = .{ .data = "Tint" }, .gradient = &.{ 0xff00ff00, 0xffff00ff } });
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    const t = d.ui.theme;
    const Count = struct {
        fn accent(ui: *const Ui, color: u32) ?f32 {
            for (ui.packet()) |c| if (c == .rect and c.rect.color == color and c.rect.area.y1 - c.rect.area.y0 == 4) return c.rect.area.x1 - c.rect.area.x0;
            return null;
        }
    };
    // At its default: a grey track only.
    try std.testing.expectEqual(null, Count.accent(&d.ui, t.accent));
    d.scene.value = 150;
    d.ui.requestFrame();
    try d.run();
    // A quarter of the track (200 less the knob's room at each end), from the middle.
    try std.testing.expectApproxEqAbs(@as(f32, (200 - 12) / 4.0), Count.accent(&d.ui, t.accent).?, 0.5);
    // The gradient: one column per pixel, green at the left end, magenta at the right.
    var first: ?u32 = null;
    var last: u32 = 0;
    var columns: u32 = 0;
    for (d.ui.packet()) |c| if (c == .rect and c.rect.area.x1 - c.rect.area.x0 == 1 and c.rect.area.y1 - c.rect.area.y0 == 4) {
        if (first == null) first = c.rect.color;
        last = c.rect.color;
        columns += 1;
    };
    try std.testing.expectEqual(200 - 12, columns);
    try std.testing.expect(first.? >> 8 & 0xff > 0xf0 and first.? >> 16 & 0xff < 0x08);
    try std.testing.expect(last >> 16 & 0xff > 0xf0 and last >> 8 & 0xff < 0x08);
}

test "the busy mark moves one dot on every half second, waking the window for it, and never faster" {
    const S = struct {
        fn build(_: *@This(), ui: *Ui) !void {
            try column(ui);
            try w.busy(ui, 12);
            ui.close();
        }
    };
    const fonts = try Fonts.init();
    var d = try driver(S, &fonts, .{});
    defer d.deinit();
    const Lit = struct {
        /// The lit dot's top left, in the frame's packet.
        fn of(ui: *Ui) [2]f32 {
            var at: ?[2]f32 = null;
            var dots: u32 = 0;
            for (ui.packet()) |c| switch (c) {
                .rect => |r| {
                    dots += 1;
                    if (r.color == ui.theme.text) at = .{ r.area.x0, r.area.y0 };
                },
                else => {},
            };
            std.debug.assert(dots == w.busy_dots);
            return at.?;
        }
    };
    const first = Lit.of(&d.ui);
    // The next step is asked for, no sooner.
    try std.testing.expectEqual(w.busy_step_ns, d.ui.timeout(d.now).?);
    d.now = w.busy_step_ns - 1;
    try std.testing.expect(!d.ui.needsFrame(d.now));
    d.now = w.busy_step_ns;
    try d.run();
    const second = Lit.of(&d.ui);
    try std.testing.expect(!std.mem.eql(f32, &first, &second));
    // Eight steps go round the ring.
    d.now = (w.busy_dots + 1) * w.busy_step_ns;
    try d.run();
    try std.testing.expectEqualSlices(f32, &second, &Lit.of(&d.ui));
    try std.testing.expect(w.busy_step_ns * 3 > std.time.ns_per_s);
}

const FieldScene = struct {
    edit: w.Edit = .{ .limit = 8 },
    done: ?bool = null,
    id: Id = .none,
    fn build(s: *FieldScene, ui: *Ui) !void {
        try column(ui);
        s.id = ui.id(@src());
        if (s.done == null and ui.focus == .none) ui.setFocus(s.id);
        if (try w.textField(ui, s.id, &s.edit, .{ .accept = w.labelChar })) |d| s.done = d;
        ui.close();
    }
};

const SearchScene = struct {
    edit: w.Edit = .{ .limit = 32 },
    id: Id = .none,
    switch_id: Id = .none,
    on: bool = false,
    words: bool = true,
    fn build(s: *SearchScene, ui: *Ui) !void {
        try column(ui);
        s.id = ui.id(@src());
        _ = try w.textField(ui, s.id, &s.edit, .{ .quiet = true, .width = .px(200), .hint = .{ .data = "Search here" }, .clear_tip = .{ .data = "Empty it" } });
        s.switch_id = ui.id(@src());
        _ = try w.switchButton(ui, s.switch_id, &s.on, w.paintPlus, .{ .data = "Filters" }, .{ .words = s.words });
        ui.close();
    }
};

test "a field's hint goes with the first letter; its × empties it and leaves the keys there" {
    const fonts = try Fonts.init();
    var d = try driver(SearchScene, &fonts, .{});
    defer d.deinit();
    try d.run();
    try std.testing.expect(d.shows("Search here"));
    const r = d.ui.interaction(d.scene.id).rect.?;
    const y = r.y + r.h / 2;
    try d.send(&.{ press(r.x + 40, y, .left, .{}), release(r.x + 40, y, .left), typed("om") });
    try std.testing.expectEqualStrings("om", d.scene.edit.slice());
    try std.testing.expect(!d.shows("Search here"));
    const x = r.x + r.w - 18;
    try d.send(&.{ motion(x, y), press(x, y, .left, .{}), release(x, y, .left) });
    try std.testing.expectEqual(0, d.scene.edit.len);
    try std.testing.expect(d.shows("Search here"));
    try d.send(&.{typed("a")});
    try std.testing.expectEqualStrings("a", d.scene.edit.slice());
}

test "a switch with words flips from the keyboard; without room its words go" {
    const fonts = try Fonts.init();
    var d = try driver(SearchScene, &fonts, .{});
    defer d.deinit();
    try d.run();
    try std.testing.expect(d.shows("Filters"));
    d.ui.setFocus(d.scene.switch_id);
    try d.send(&.{key(.enter, .{})});
    try std.testing.expect(d.scene.on);
    d.scene.words = false;
    d.ui.requestFrame();
    try d.run();
    try std.testing.expect(!d.shows("Filters"));
}

test "a label field takes accented letters: whole characters typed, erased and stepped over" {
    const fonts = try Fonts.init();
    var d = try driver(FieldScene, &fonts, .{});
    defer d.deinit();
    try d.send(&.{ typed("caff"), typed("è"), typed(" à"), typed("\u{202e}"), typed("\"") });
    try std.testing.expectEqualStrings("caffè à", d.scene.edit.slice());
    try std.testing.expect(d.shows("caffè à"));
    // Backspace takes the whole `à`; Left steps over `è` in one go; Delete takes it.
    try d.send(&.{key(.backspace, .{})});
    try std.testing.expectEqualStrings("caffè ", d.scene.edit.slice());
    try d.send(&.{ key(.left, .{}), key(.left, .{}), key(.delete, .{}) });
    try std.testing.expectEqualStrings("caff ", d.scene.edit.slice());
    try d.send(&.{typed("ì")});
    try std.testing.expectEqualStrings("caffì ", d.scene.edit.slice());
    // The limit counts characters, not bytes: eight, accented or not.
    try d.send(&.{ key(.end, .{}), typed("òù"), typed("é") });
    try std.testing.expectEqualStrings("caffì òù", d.scene.edit.slice());
    try d.send(&.{key(.enter, .{})});
    try std.testing.expectEqual(@as(?bool, true), d.scene.done);
}

test "a field full to its last bytes refuses more, by characters or by bytes" {
    const fonts = try Fonts.init();
    var d = try driver(FieldScene, &fonts, .{});
    defer d.deinit();
    d.scene.edit.limit = 160;
    var long: [254]u8 = undefined;
    for (0..127) |i| @memcpy(long[i * 2 ..][0..2], "è");
    d.scene.edit.set(&long);
    d.scene.edit.all = false;
    try d.send(&.{ typed("a"), typed("b"), typed("\u{1F600}") });
    try std.testing.expectEqual(@as(usize, 255), d.scene.edit.slice().len);
    try std.testing.expectEqualStrings("èa", d.scene.edit.slice()[252..]);
}

test "an edit set from longer text is cut between characters" {
    var e: w.Edit = .{ .limit = 3 };
    e.set("àèìòù");
    try std.testing.expectEqualStrings("àèì", e.slice());
    e.limit = 255;
    var long: [300]u8 = undefined;
    @memset(&long, 'a');
    @memcpy(long[254..256], "è");
    e.set(&long);
    try std.testing.expectEqual(@as(usize, 254), e.slice().len);
}
