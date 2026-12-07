const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const bz_ui = @import("bz_ui");
const edit = @import("bz_edit");
const modules = @import("bz_modules");
const Document = @import("../Document.zig");
const sb = @import("../sidebar.zig");
const Ui = bz_ui.Ui;
const ranges = bz_ui.ranges;
const Facts = @import("bz_describe").Facts;

const ms = std.time.ns_per_ms;

const Scene = struct {
    doc: *Document,
    side: sb.Sidebar = .{},
    clip: sb.Clipboard = null,
    canvas: bz_ui.canvas.Canvas = .{},
    scope: bz_ui.scopes.Kind = .histogram,
    info: sb.Info = .{ .facts = null, .name = "shot.orf", .folder = "/photos/2026", .width = 5184, .height = 3888 },

    fn build(s: *Scene, ui: *Ui) !void {
        s.side.held = false;
        try ui.open(.none, .{ .width = .px(320), .height = .fill, .direction = .column });
        try sb.sidebar(ui, ui.id(@src()), &s.side, s.doc, &s.clip, &s.canvas, .{ .kind = &s.scope, .data = null }, s.info);
        s.side.keys(ui);
        try s.side.apply(s.doc, &s.clip);
        ui.close();
        if (!s.side.held) try s.doc.commit();
    }
};

const Driver = struct {
    ui: Ui,
    scene: Scene,
    now: u64 = 0,

    fn run(d: *Driver) !void {
        var n: u32 = 0;
        while (d.ui.needsFrame(d.now)) : (n += 1) {
            if (n > 16) return error.NeverSettles;
            try d.ui.begin(d.now);
            try d.scene.build(&d.ui);
            _ = try d.ui.end();
        }
    }

    fn send(d: *Driver, kinds: []const platform.event.Kind) !void {
        for (kinds) |k| {
            d.now += 10 * ms;
            try d.ui.feed(&.{.{ .time = d.now, .kind = k }});
            try d.run();
        }
    }

    /// Where the `nth` text `s` is drawn: its pen and baseline.
    fn at(d: *const Driver, s: []const u8, nth: usize) ?[2]f32 {
        var n: usize = 0;
        for (d.ui.packet()) |c| switch (c) {
            .text => |t| if (std.mem.eql(u8, t.s, s)) {
                if (n == nth) return .{ t.x, t.y };
                n += 1;
            },
            else => {},
        };
        return null;
    }

    fn shows(d: *const Driver, s: []const u8) bool {
        return d.at(s, 0) != null;
    }

    /// The texts drawn, joined by spaces in the order drawn, hold `s` (words wrapped over lines).
    fn showsPart(d: *const Driver, s: []const u8) bool {
        var all: std.ArrayList(u8) = .empty;
        defer all.deinit(testing.allocator);
        for (d.ui.packet()) |c| switch (c) {
            .text => |t| {
                all.appendSlice(testing.allocator, t.s) catch return false;
                all.append(testing.allocator, ' ') catch return false;
            },
            else => {},
        };
        return std.mem.indexOf(u8, all.items, s) != null;
    }

    /// A click on the `nth` text `s`.
    fn click(d: *Driver, s: []const u8, nth: usize) !void {
        const p = d.at(s, nth) orelse return error.NotShown;
        try d.clickAt(p[0] + 4, p[1] - 4);
    }

    /// The ↺ in the header of the module titled `title`: its middle, and its colour.
    fn resetOf(d: *const Driver, title: []const u8) ?struct { x: f32, y: f32, color: u32 } {
        const t = d.at(title, 0) orelse return null;
        for (d.ui.packet()) |c| switch (c) {
            // A shape stands on its y, as a glyph on its baseline.
            .shape => |v| if (v.shape.id == bz_ui.icons.reset.id and @abs(v.y - v.px / 2 - (t[1] - 4)) < 10) {
                return .{ .x = v.x + v.px / 2, .y = v.y - v.px / 2, .color = v.color };
            },
            else => {},
        };
        return null;
    }

    /// The middle of the × in the header titled `title` (the `nth` such title).
    fn crossOf(d: *const Driver, title: []const u8, nth: usize) ?[2]f32 {
        const t = d.at(title, nth) orelse return null;
        for (d.ui.packet()) |c| switch (c) {
            .line => |v| if (v.width == 1.25 and @abs((v.ay + v.by) / 2 - (t[1] - 4)) < 10 and v.ax > t[0]) {
                return .{ (v.ax + v.bx) / 2, (v.ay + v.by) / 2 };
            },
            else => {},
        };
        return null;
    }

    fn wheel(d: *Driver, x: f32, y: f32, notches: f32, mods: platform.Modifiers) !void {
        try d.send(&.{.{ .scroll = .{ .pos = .{ .x = x, .y = y }, .delta = .{ .x = 0, .y = notches * 15 }, .steps = .{ .x = 0, .y = notches }, .source = .wheel, .mods = mods } }});
    }

    /// Past the time a wheel or the arrows hold a slider: its change is recorded.
    fn settle(d: *Driver) !void {
        d.now += bz_ui.widgets.step_settle_ns + 10 * ms;
        try d.run();
    }

    fn clickAt(d: *Driver, x: f32, y: f32) !void {
        try d.send(&.{ motion(x, y), button(x, y, true), button(x, y, false) });
        // Past a double click.
        d.now += 500 * ms;
    }

    /// The colour the `nth` text `s` is drawn in.
    fn colorOf(d: *const Driver, s: []const u8) ?u32 {
        for (d.ui.packet()) |c| switch (c) {
            .text => |t| if (std.mem.eql(u8, t.s, s)) return t.color,
            else => {},
        };
        return null;
    }

    /// A click on the last text `s` drawn (one in a menu, over the list).
    fn clickLast(d: *Driver, s: []const u8) !void {
        var n: usize = 0;
        while (d.at(s, n + 1) != null) n += 1;
        try d.click(s, n);
    }

    /// A click with Shift held on the first text `s`.
    fn shiftClick(d: *Driver, s: []const u8) !void {
        const p = d.at(s, 0) orelse return error.NotShown;
        const x = p[0] + 4;
        const y = p[1] - 4;
        try d.send(&.{ motion(x, y), .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = true, .mods = .{ .shift = true } } }, .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = false, .mods = .{ .shift = true } } } });
        d.now += 500 * ms;
    }
};

fn key(k: platform.Key, mods: platform.Modifiers) platform.event.Kind {
    return .{ .key = .{ .key = k, .action = .press, .mods = mods } };
}

fn typed(s: []const u8) platform.event.Kind {
    var it = platform.text.Pieces.init(s);
    return .{ .text = it.next().? };
}

fn motion(x: f32, y: f32) platform.event.Kind {
    return .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } };
}

fn button(x: f32, y: f32, pressed: bool) platform.event.Kind {
    return .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = pressed } };
}

fn history(dir: std.Io.Dir) !edit.Sidecar {
    const bytes = try dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(bytes);
    return edit.Sidecar.parse(testing.allocator, bytes, null);
}

fn lastEntry(dir: std.Io.Dir, buf: []u8) ![]const u8 {
    var s = try history(dir);
    defer s.deinit(testing.allocator);
    const h = s.active().history.items;
    return std.fmt.bufPrint(buf, "{s}", .{h[h.len - 1].op.set});
}

test "the modules by task, made from their declarations; each change in the sidecar" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    var buf: [128]u8 = undefined;

    // The tabs by task, Base first shown: its modules closed (the edit has none), in the order
    // the picture goes through them; tabs without modules are not shown.
    for ([_][]const u8{ "Modules", "History", "Masks", "Base", "Detail", "Highlights", "White balance", "Exposure", "AgX", "+ Add a masked adjustment" }) |s| {
        try testing.expect(d.shows(s));
    }
    try testing.expect(!d.shows("Colour") and !d.shows("Effects"));
    try testing.expect(!d.shows("Demosaic") and !d.shows("Capture sharpening"));
    try testing.expect(d.at("Highlights", 0).?[1] < d.at("White balance", 0).?[1]);
    try testing.expect(d.at("Exposure", 0).?[1] < d.at("AgX", 0).?[1]);
    // The order said once, under them (wrapped, centred).
    try testing.expect(d.showsPart("The modules apply in this order, top to bottom."));
    try testing.expect(!d.shows("Contrast"));

    // Opened, the exposure shows its slider; a drag is shown as it goes and saved when let go.
    try d.click("Exposure", 0);
    const label = d.at("Exposure", 1) orelse return error.NoSlider;
    const x = label[0] + 4;
    const y = label[1] - 4;
    try d.send(&.{ motion(x, y), button(x, y, true), motion(x + 30, y), motion(x + 60, y) });
    try testing.expect(d.scene.side.held);
    try testing.expect(doc.pending != null);
    try testing.expect(doc.edit.find(.exposure, "").?.params.exposure.ev > 0);
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "shot.orf.bz", .{}));
    try d.send(&.{button(x + 60, y, false)});
    try testing.expectEqual(null, doc.pending);
    {
        var s = try history(tmp.dir);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(1, s.active().history.items.len);
        const entry = s.active().history.items[0].op.set;
        try testing.expect(std.mem.startsWith(u8, entry, "exposure.ev="));
        // Rounded to the two digits shown.
        const v = std.fmt.parseFloat(f32, entry["exposure.ev=".len..]) catch unreachable;
        try testing.expectApproxEqAbs(@round(v * 100) / 100, v, 1e-6);
    }

    // The picture's own exposure has no switch: where it would be, nothing happens.
    const header = d.at("Exposure", 0).?;
    try d.clickAt(320 - 25, header[1] - 4);
    try testing.expect(std.mem.startsWith(u8, try lastEntry(tmp.dir, &buf), "exposure.ev="));
    try testing.expect(doc.edit.find(.exposure, "").?.enabled);
    // The highlights' switch, at the right of its header: on while the edit lacks it, then
    // off, recorded at once; and back on.
    const lights = d.at("Highlights", 0).?;
    try d.clickAt(320 - 25, lights[1] - 4);
    try testing.expectEqualStrings("highlights.enabled=false", try lastEntry(tmp.dir, &buf));
    try testing.expect(!doc.edit.find(.highlights, "").?.enabled);
    try d.clickAt(320 - 25, lights[1] - 4);
    try testing.expectEqualStrings("highlights.enabled=true", try lastEntry(tmp.dir, &buf));

    // The Detail tab: capture sharpening's switch the same, on while the edit lacks it.
    try d.click("Detail", 0);
    try testing.expect(d.shows("Hot pixels") and d.shows("Denoise") and d.shows("Capture sharpening") and d.shows("Sharpen"));
    try testing.expect(!d.shows("White balance"));
    const sharpening = d.at("Capture sharpening", 0).?;
    try d.clickAt(320 - 25, sharpening[1] - 4);
    try testing.expectEqualStrings("capture_sharpening.enabled=false", try lastEntry(tmp.dir, &buf));
    try testing.expect(!doc.edit.find(.capture_sharpening, "").?.enabled);

    // Masks: only the masked adjustments, none yet; the module's own instances stay in their tabs.
    try d.click("Masks", 0);
    try testing.expect(!d.shows("Capture sharpening") and !d.shows("Exposure") and !d.shows("Highlights"));
    try testing.expect(d.showsPart("No masked adjustments yet"));
    // Base and Detail hold a change (the exposure, capture sharpening off); Masks none.
    try testing.expect(sb.changedIn(&d.scene.side, &doc, .base) and sb.changedIn(&d.scene.side, &doc, .detail));
    try testing.expect(!sb.changedIn(&d.scene.side, &doc, .masks));
    // Alt+2: Base again.
    try d.send(&.{key(.@"2", .{ .alt = true })});
    try testing.expectEqual(sb.Task.base, d.scene.side.task);

    // An enum of two: side by side.
    try d.click("Highlights", 0);
    try testing.expect(d.shows("Reconstruct"));
    try d.click("Clip", 0);
    try testing.expectEqualStrings("highlights.method=clip", try lastEntry(tmp.dir, &buf));

    // Nine presets: a dropdown. The advanced adaptation is folded.
    try d.click("White balance", 0);
    try testing.expect(d.shows("As shot") and d.shows("Temperature") and d.shows("Advanced"));
    try testing.expect(!d.shows("Adaptation"));
    try d.click("Advanced", 0);
    try testing.expect(d.shows("Adaptation"));
    try d.click("As shot", 0);
    try d.click("Daylight", 0);
    try testing.expectEqualStrings("white_balance.preset=daylight", try lastEntry(tmp.dir, &buf));

    // The picker lets the photo be marked, for this instance.
    try d.click("Pick a neutral area", 0);
    try testing.expect(d.scene.canvas.picking);
    try testing.expectEqualStrings("white_balance", d.scene.side.picker.?.slice());
    try d.click("Pick a neutral area", 0);
    try testing.expect(!d.scene.canvas.picking);

    // The history's tab: the variants, then the changes, the latest on top.
    try d.click("History", 0);
    try testing.expect(d.shows("Variants"));
    try testing.expect(d.shows("default"));
    try testing.expect(d.shows("Unedited"));
    try testing.expect(!d.shows("Pick a neutral area"));
}

test "white balance: a preset's temperature and tint shown, and a slider moved starts from them" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    d.scene.side.lights.set(.as_shot, .{ .temperature = 4800, .tint = -3, .clamped = false });
    d.scene.side.lights.set(.daylight, .{ .temperature = 5200, .tint = 2.5, .clamped = false });
    try d.run();
    var buf: [128]u8 = undefined;

    try d.click("White balance", 0);
    try testing.expect(d.shows("4800 K") and d.shows("-3.0"));
    try d.click("As shot", 0);
    try d.click("Daylight", 0);
    try testing.expectEqualStrings("white_balance.preset=daylight", try lastEntry(tmp.dir, &buf));
    try testing.expect(d.shows("5200 K") and d.shows("+2.5"));
    try testing.expect(!d.shows("4800 K"));

    // A drag of the temperature: the tint first becomes the preset's, then the temperature
    // moves; the preset is custom.
    const label = d.at("Temperature", 0) orelse return error.NoSlider;
    const x = label[0] + 4;
    const y = label[1] - 4;
    try d.send(&.{ motion(x, y), button(x, y, true), motion(x + 20, y), button(x + 20, y, false) });
    var s = try history(tmp.dir);
    defer s.deinit(testing.allocator);
    const h = s.active().history.items;
    try testing.expectEqualStrings("white_balance.tint=2.5", h[h.len - 2].op.set);
    try testing.expect(std.mem.startsWith(u8, h[h.len - 1].op.set, "white_balance.temperature="));
    const wb = doc.edit.find(.white_balance, "").?.params.white_balance;
    try testing.expectEqual(.custom, wb.preset);
    try testing.expectEqual(@as(f32, 2.5), wb.tint);
    // Custom shows its own values: the tint stays where the preset had it.
    try testing.expect(d.shows("+2.5"));
}

fn entries(dir: std.Io.Dir) !usize {
    var s = try history(dir);
    defer s.deinit(testing.allocator);
    return s.active().history.items.len;
}

fn exposureEv(doc: *const Document) f32 {
    // Without it, the camera's: none in these tests' scenes but one.
    const i = doc.edit.find(.exposure, "") orelse return 0;
    return i.params.exposure.ev;
}

test "reset: the ↺ puts a module back to its defaults, a double click one slider; one entry each" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    // A camera that brightens its pictures by 0.37 stops: where the exposure starts.
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1400, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .camera_ev = 0.37 } } };
    defer d.ui.deinit();
    try d.run();

    // Nothing to reset yet: the ↺ is faint, and does nothing.
    try d.click("Exposure", 0);
    const faint = d.resetOf("Exposure") orelse return error.NoReset;
    try d.clickAt(faint.x, faint.y);
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "shot.orf.bz", .{}));

    const label = d.at("Exposure", 1) orelse return error.NoSlider;
    const x = label[0] + 4;
    const y = label[1] - 4;
    try testing.expect(d.showsPart("0.37"));
    try d.send(&.{ motion(x, y), button(x, y, true), motion(x + 40, y), button(x + 40, y, false) });
    d.now += 500 * ms;
    try testing.expect(exposureEv(&doc) > 0.37);
    try testing.expectEqual(1, try entries(tmp.dir));

    // The ↺, now drawn brighter: one entry, back to the camera's (the edit no longer has it).
    const live = d.resetOf("Exposure").?;
    try testing.expect(live.color != faint.color);
    try d.clickAt(live.x, live.y);
    try testing.expectEqual(null, doc.edit.find(.exposure, ""));
    try d.run();
    try testing.expect(d.showsPart("0.37"));
    {
        var s = try history(tmp.dir);
        defer s.deinit(testing.allocator);
        const h = s.active().history.items;
        try testing.expectEqual(2, h.len);
        try testing.expectEqualStrings("exposure", h[1].op.reset);
    }

    // A double click on the slider: back to its default, one entry.
    try d.send(&.{ motion(x, y), button(x, y, true), motion(x + 40, y), button(x + 40, y, false) });
    d.now += 500 * ms;
    try testing.expectEqual(3, try entries(tmp.dir));
    try d.send(&.{ motion(x, y), button(x, y, true), button(x, y, false), button(x, y, true), button(x, y, false) });
    try testing.expectEqual(@as(f32, 0.37), exposureEv(&doc));
    var buf: [128]u8 = undefined;
    try testing.expectEqualStrings("exposure.ev=0.37", try lastEntry(tmp.dir, &buf));
    try testing.expectEqual(4, try entries(tmp.dir));
}

test "the wheel scrolls the sidebar; it moves a slider with the focus or Ctrl, Shift finely, a touchpad smoothly; one entry each turn" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    // Short: the list scrolls. Modules open freely: one in focus would be brought to the top.
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 440, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .accordion = false } } };
    defer d.ui.deinit();
    try d.run();
    try d.click("Exposure", 0);
    var label = d.at("Exposure", 1) orelse return error.NoSlider;

    // Over the slider, without the focus: the list scrolls, nothing changes.
    try d.wheel(label[0] + 4, label[1] - 4, 1, .{});
    try testing.expectEqual(@as(f32, 0), exposureEv(&doc));
    const scrolled = d.at("Exposure", 1).?;
    try testing.expect(scrolled[1] < label[1]);
    label = scrolled;
    const x = label[0] + 4;
    const y = label[1] - 4;

    // With Ctrl: a step of a hundredth of the range per notch, up is more; shown at once,
    // recorded once the wheel is still.
    try d.wheel(x, y, -1, .{ .ctrl = true });
    try d.wheel(x, y, -1, .{ .ctrl = true });
    try testing.expectApproxEqAbs(@as(f32, 0.4), exposureEv(&doc), 1e-5);
    try testing.expect(d.scene.side.held);
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "shot.orf.bz", .{}));
    try d.settle();
    try testing.expect(!d.scene.side.held);
    try testing.expectEqual(1, try entries(tmp.dir));
    try testing.expectEqual(d.at("Exposure", 1).?[1], label[1]);

    // Focused (a click on it), no Ctrl needed; Shift: a tenth.
    try d.clickAt(x, y);
    const before = exposureEv(&doc);
    try d.wheel(x, y, 1, .{ .shift = true });
    try testing.expectApproxEqAbs(before - 0.02, exposureEv(&doc), 1e-5);
    try d.settle();

    // A touchpad's small moves add up, though the value is kept to two digits: thirty moves of
    // a pixel are two steps.
    const from = exposureEv(&doc);
    var n: usize = 0;
    while (n < 30) : (n += 1) try d.send(&.{.{ .scroll = .{ .pos = .{ .x = x, .y = y }, .delta = .{ .x = 0, .y = -1 }, .source = .finger } }});
    try testing.expectApproxEqAbs(from + 0.4, exposureEv(&doc), 1e-4);
    const had = try entries(tmp.dir);
    try d.settle();
    try testing.expectEqual(had + 1, try entries(tmp.dir));
}

test "the modules in the order the picture goes through them" {
    const order = [_]modules.Id{ .hot_pixels, .highlights, .denoise, .demosaic, .white_balance, .capture_sharpening, .exposure, .agx };
    for (order, 0..) |id, i| try testing.expectEqual(i, @as(usize, @backingInt(id)));
}

test "a locked edit says so and changes nothing" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = "not zon" });
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try testing.expect(d.shows("Shown as it is: nothing is changed"));
    try d.click("Highlights", 0);
    try d.click("Clip", 0);
    try testing.expectEqual(null, doc.edit.find(.highlights, ""));
    const kept = try tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(kept);
    try testing.expectEqualStrings("not zon", kept);
}

test "the sidebar only reads the document: a change, which replaces the edit listed, waits for apply" {
    const params = @typeInfo(@TypeOf(sb.sidebar)).@"fn".param_types;
    try testing.expectEqual(*const Document, params[3].?);
}

test "history: the changes listed, a click goes back, Ctrl+Z and Ctrl+Y; a pin, a variant from it named as typed; before chosen" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    try doc.change("exposure.ev", "0.5");
    try doc.change("white_balance.preset", "daylight");
    try doc.change("exposure.ev", "1");
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1000, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try d.click("History", 0);

    // In words, the latest on top: the exposure's value alone (its parameter is its name).
    try testing.expect(d.shows("+1.00 EV"));
    try testing.expect(d.shows("Light Daylight"));
    try testing.expect(d.at("+1.00 EV", 0).?[1] < d.at("+0.50 EV", 0).?[1]);
    try testing.expect(d.at("+0.50 EV", 0).?[1] < d.at("Unedited", 0).?[1]);

    // A click goes back there; the later changes stay, to go forward again.
    try d.click("+0.50 EV", 0);
    try testing.expectEqual(@as(f32, 0.5), exposureEv(&doc));
    try testing.expectEqual(1, doc.sidecar.active().inEffect());
    try testing.expect(d.shows("+1.00 EV"));
    try d.send(&.{key(.y, .{ .ctrl = true })});
    try testing.expectEqual(2, doc.sidecar.active().inEffect());
    try d.send(&.{key(.z, .{ .ctrl = true, .shift = true })});
    try testing.expectEqual(@as(f32, 1), exposureEv(&doc));
    try d.send(&.{key(.z, .{ .ctrl = true })});
    try testing.expectEqual(@as(f32, 0.5), exposureEv(&doc));
    try d.send(&.{key(.z, .{ .ctrl = true })});
    try d.send(&.{key(.z, .{ .ctrl = true })});
    try testing.expectEqual(0, doc.edit.instances.items.len);
    // Nothing more to undo: nothing happens.
    try d.send(&.{key(.z, .{ .ctrl = true })});
    try d.send(&.{ key(.y, .{ .ctrl = true }), key(.y, .{ .ctrl = true }), key(.y, .{ .ctrl = true }) });
    try testing.expectEqual(@as(f32, 1), exposureEv(&doc));

    // The pin of the heading pins the edit as it is: a snapshot, what "before" shows now.
    const head = d.at("Changes, the latest on top", 0).?;
    try d.clickAt(320 - 18, head[1] - 4);
    try testing.expectEqual(1, doc.sidecar.active().snapshots.items.len);
    try testing.expectEqual(Document.Compare{ .snapshot = 0 }, doc.compare);
    try testing.expect(d.shows("Snapshot 1"));
    try testing.expect(d.at("Exposure", 0) != null);
    // The first is the Before list's.
    const s0 = d.at("Snapshot 1", 1).?;
    const sx = s0[0] + 4;
    const sy = s0[1] - 4;
    try testing.expect(doc.before_key != 0);
    // A click on it lets "before" be the photo unedited again, another makes it the snapshot.
    try d.click("Snapshot 1", 1);
    try testing.expectEqual(Document.Compare.original, doc.compare);
    // The list now says the photo unedited: the row's is the only one.
    try d.click("Snapshot 1", 0);
    try testing.expectEqual(Document.Compare{ .snapshot = 0 }, doc.compare);

    // A double click names it.
    try d.send(&.{ motion(sx, sy), button(sx, sy, true), button(sx, sy, false), button(sx, sy, true), button(sx, sy, false) });
    d.now += 500 * ms;
    try testing.expect(d.ui.typing());
    try d.send(&.{ typed("Warm sky "), key(.enter, .{}) });
    try testing.expectEqualStrings("Warm sky", doc.sidecar.active().snapshots.items[0].name);
    try testing.expect(d.shows("Warm sky"));
    // "Before" is still the snapshot: the double click's first click is undone.
    try testing.expectEqual(Document.Compare{ .snapshot = 0 }, doc.compare);

    // Its + makes a variant of it, whose name is typed at once.
    const snap = d.at("Warm sky", 1).?;
    try d.send(&.{motion(snap[0] + 4, snap[1] - 4)});
    try d.clickAt(320 - 6 - 24 - 4 - 12, snap[1] - 4);
    try testing.expectEqual(2, doc.sidecar.variants.items.len);
    try testing.expectEqualStrings("variant", doc.sidecar.currentName());
    try testing.expect(d.ui.typing());
    try d.send(&.{ typed("Punchy"), key(.enter, .{}) });
    try testing.expectEqualStrings("punchy", doc.sidecar.currentName());
    try testing.expect(d.shows("punchy"));
    try testing.expect(!d.ui.typing());

    // "Before": the other variant, from the list.
    try d.click("The photo unedited", 0);
    try d.click("Variant default", 0);
    try testing.expectEqualStrings("default", doc.compare.variant.slice());

    // A click on a variant makes it current.
    try d.click("default", 0);
    try testing.expectEqualStrings("default", doc.sidecar.currentName());
    var s = try history(tmp.dir);
    defer s.deinit(testing.allocator);
    try testing.expectEqualStrings("default", s.currentName());
    try testing.expectEqual(2, s.variants.items.len);
}

test "history: a long one writes only the rows in view, and scrolls to the start" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    {
        var s = try edit.Sidecar.init(testing.allocator);
        defer s.deinit(testing.allocator);
        for (0..300) |i| {
            var b: [32]u8 = undefined;
            try s.active().apply(testing.allocator, .{ .set = try std.fmt.bufPrint(&b, "agx.contrast={d}", .{i % 50}) }, 1795515120, null);
        }
        const bytes = try s.serialize(testing.allocator);
        defer testing.allocator.free(bytes);
        try tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = bytes });
    }
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 600, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try d.click("History", 0);
    var rows: usize = 0;
    for (d.ui.packet()) |c| switch (c) {
        .text => |t| rows += @intFromBool(std.mem.eql(u8, t.s, "AgX")),
        else => {},
    };
    try testing.expect(rows > 10 and rows < 60);
    try testing.expect(!d.shows("Unedited"));
    for (0..80) |_| try d.wheel(160, 400, 10, .{});
    try testing.expect(d.shows("Unedited"));
    try testing.expect(d.shows("Contrast 0.0"));
}

test "copy and paste: the tab's buttons and Ctrl+Shift+C, Ctrl+Shift+V; one entry, one undo" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var first = try Document.open(testing.allocator, testing.io, tmp.dir, "first.orf");
    defer first.deinit();
    try first.change("exposure.ev", "1.5");
    try first.change("exposure:sky.ev", "-1");
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    try doc.change("exposure.ev", "0.5");
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1000, .one), .{}), .scene = .{ .doc = &first } };
    defer d.ui.deinit();
    defer if (d.scene.clip) |*c| c.deinit(testing.allocator);
    try d.run();
    try d.click("History", 0);
    try testing.expect(d.shows("Nothing copied yet"));
    // Nothing to paste: the key does nothing.
    try d.send(&.{key(.v, .{ .ctrl = true, .shift = true })});
    try testing.expectEqual(2, first.sidecar.active().history.items.len);

    try d.click("Copy edit", 0);
    try testing.expect(d.shows("Copied: the edit of first.orf"));
    try testing.expectEqualStrings("first.orf", d.scene.clip.?.from());

    // Another photo shown: its button pastes, the history says from where.
    d.scene.doc = &doc;
    try d.run();
    try d.click("Paste edit", 0);
    try testing.expectEqual(@as(f32, 1.5), exposureEv(&doc));
    try testing.expect(doc.edit.find(.exposure, "sky") != null);
    try testing.expect(d.shows("Pasted from first.orf"));
    var s = try history(tmp.dir);
    try testing.expectEqual(2, s.active().history.items.len);
    s.deinit(testing.allocator);
    // Again: the same edit, nothing recorded, and it says so.
    try d.click("Paste edit", 0);
    try testing.expect(d.shows("This photo has that edit already"));
    s = try history(tmp.dir);
    try testing.expectEqual(2, s.active().history.items.len);
    s.deinit(testing.allocator);

    // Ctrl+Z takes it back; Ctrl+Shift+V pastes again.
    try d.send(&.{key(.z, .{ .ctrl = true })});
    try testing.expectEqual(@as(f32, 0.5), exposureEv(&doc));
    try testing.expect(doc.edit.find(.exposure, "sky") == null);
    try d.send(&.{key(.v, .{ .ctrl = true, .shift = true })});
    try testing.expectEqual(@as(f32, 1.5), exposureEv(&doc));

    // Ctrl+Shift+C copies this photo's edit, a change made on it after the paste included.
    try doc.change("exposure.ev", "2");
    try d.send(&.{key(.c, .{ .ctrl = true, .shift = true })});
    try testing.expect(d.shows("Copied: the edit of shot.orf"));
    try testing.expectEqual(2, d.scene.clip.?.edit.find(.exposure, "").?.params.exposure.ev);
}

test "info: the camera, the shot and the file in rows; a group the file says nothing of left out" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    var facts = try Facts.read(testing.allocator,
        \\{"camera":{"make":"OM Digital Solutions","model":"OM-1"},"lens":{"model":"OLYMPUS M.12-100mm F4.0"},
        \\"capture":{"exposure_time_s":{"numerator":1,"denominator":640},"iso":200}}
    );
    defer facts.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 900, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    d.scene.info.facts = &facts;
    try d.run();
    try d.click("Info", 0);
    try testing.expectEqual(2, d.scene.side.tab);
    for ([_][]const u8{ "Camera", "OM Digital Solutions OM-1", "Lens", "OLYMPUS M.12-100mm F4.0", "Shot", "Shutter", "1/640 s", "ISO", "200", "File", "shot.orf", "/photos/2026", "5184 × 3888 px, 20.2 MP" }) |s| {
        if (!d.shows(s)) {
            std.debug.print("not shown: {s}\n", .{s});
            return error.NotShown;
        }
    }
    try testing.expect(!d.shows("Aperture") and !d.shows("Firmware"));

    // Facts that could not be read: said so; the file's rows stay.
    d.scene.info.facts = null;
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("What the file says about the shot could not be read.") and d.shows("shot.orf") and !d.shows("Lens"));
}

test "the panel's mask: three ranges met together, a whole scale left out" {
    const pipe = @import("bz_pipe");
    const P = sb.Parametric;
    var m: P = .{};
    var buf: [P.max_parts]pipe.mask.Component = undefined;
    try testing.expectEqual(0, m.components(&buf).len);
    m.points[1] = .{ 190, 210, 250, 270 };
    m.points[0] = .{ 55, 70, 100, 100 };
    m.invert[2] = true;
    const c = m.components(&buf);
    try testing.expectEqual(3, c.len);
    try testing.expectEqual(pipe.mask.Op.add, c[0].op);
    try testing.expectEqual(pipe.mask.Channel.luminance, c[0].source.range.channel);
    try testing.expectEqual(pipe.mask.Op.intersect, c[1].op);
    try testing.expectEqual(pipe.mask.Channel.hue, c[1].source.range.channel);
    try testing.expect(c[2].source.range.invert);

    // Read back from an instance as written.
    const inst: modules.Edit.Instance = .{ .name = "sky", .params = modules.defaults(.exposure), .mask = c, .opacity = 0.85, .refine = .{ .blur = 3 } };
    const back = P.of(inst).?;
    try testing.expectEqual(m.points, back.points);
    try testing.expectEqual(m.invert, back.invert);
    try testing.expectEqual(@as(f32, 0.85), back.opacity);
    try testing.expectEqual(@as(f32, 3), back.refine.blur);

    // A first part that intersects is the part itself.
    const first = [_]pipe.mask.Component{.{ .op = .intersect, .source = c[1].source }};
    try testing.expectEqual(m.points[1], P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &first }).?.points[1]);

    // What the panel cannot show: a shape, a second range on one scale, a subtraction.
    const shape = [_]pipe.mask.Component{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 0 }, .to = .{ 0, 1 } } } }};
    try testing.expectEqual(null, P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &shape }));
    const twice = [_]pipe.mask.Component{ c[0], .{ .op = .intersect, .source = c[0].source } };
    try testing.expectEqual(null, P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &twice }));
    const sub = [_]pipe.mask.Component{ c[0], .{ .op = .subtract, .source = c[1].source } };
    try testing.expectEqual(null, P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &sub }));
}

test "ranges from a sample: full over its span, feathered beyond, kept within the scales" {
    const P = sb.Parametric;
    const before: P = .{ .opacity = 0.6, .refine = .{ .blur = 2 }, .invert = .{ true, false, false } };
    const m = before.fromSample(.{ .lightness = .{ 40, 95 }, .hue = .{ 350, 380 }, .chroma = .{ 3, 20 } });
    try testing.expectEqual([4]f32{ 30, 40, 95, 100 }, m.points[0]);
    try testing.expectEqual([4]f32{ 335, 350, 380, 395 }, m.points[1]);
    try testing.expectEqual([4]f32{ 0, 3, 20, 28 }, m.points[2]);
    try testing.expectEqual([3]bool{ false, false, false }, m.invert);
    try testing.expectEqual(@as(f32, 0.6), m.opacity);
    try testing.expectEqual(@as(f32, 2), m.refine.blur);
    // Starting before 0 degrees: read a turn on.
    const n = before.fromSample(.{ .lightness = .{ 0, 10 }, .hue = .{ 5, 30 }, .chroma = .{ 50, 60 } });
    try testing.expectEqual([4]f32{ 350, 365, 390, 405 }, n.points[1]);
    try testing.expectEqual([4]f32{ 0, 0, 10, 20 }, n.points[0]);
    // No hue, or nearly all of them: every hue.
    try testing.expectEqual(ranges.Scale.hue.whole(), before.fromSample(.{ .lightness = .{ 0, 10 }, .hue = null, .chroma = .{ 0, 1 } }).points[1]);
    try testing.expectEqual(ranges.Scale.hue.whole(), before.fromSample(.{ .lightness = .{ 0, 10 }, .hue = .{ 10, 340 }, .chroma = .{ 0, 1 } }).points[1]);
    // What comes out is a mask the edit takes.
    var buf: [P.max_parts]@import("bz_pipe").mask.Component = undefined;
    try @import("bz_pipe").mask.check(m.components(&buf), false);
    try @import("bz_pipe").mask.check(n.components(&buf), false);
}

test "masks: an exposure added with a start, a range dragged as one entry shown meanwhile, M, a named mask saved" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();

    // The module, then the start chosen from the menus: one entry, the instance and its mask.
    try d.click("+ Add a masked adjustment", 0);
    try d.clickLast("Exposure");
    try d.click("Exposure · Shadows", 0);
    const added = doc.edit.find(.exposure, "shadows") orelse return error.NotAdded;
    try testing.expectEqual(1, try entries(tmp.dir));
    try testing.expectEqual([4]f32{ 0, 0, 25, 45 }, sb.Parametric.of(added.*).?.points[0]);
    try d.run();
    try testing.expect(d.shows("Exposure · shadows"));
    try testing.expect(d.showsPart("0 – 25"));

    // The middle of the lightness range dragged right: shown over the photo while held, one
    // entry once let go.
    const label = d.at("Lightness", 0) orelse return error.NoRange;
    const x = label[0] + 37;
    const y = label[1];
    try d.send(&.{ motion(x, y), button(x, y, true), motion(x + 20, y), motion(x + 40, y) });
    try testing.expectEqualStrings("exposure:shadows", doc.maskShown() orelse return error.NotShown);
    try testing.expectEqual(1, try entries(tmp.dir));
    try d.send(&.{button(x + 40, y, false)});
    d.now += 500 * ms;
    try testing.expectEqual(null, doc.maskShown());
    try testing.expectEqual(2, try entries(tmp.dir));
    const moved = sb.Parametric.of(doc.edit.find(.exposure, "shadows").?.*).?.points[0];
    try testing.expect(moved[0] > 5 and moved[3] - moved[0] == 45);

    // M shows the mask last touched, M again hides it.
    try d.send(&.{key(.m, .{})});
    try testing.expectEqualStrings("exposure:shadows", doc.maskShown() orelse return error.NotShown);
    try d.send(&.{key(.m, .{})});
    try testing.expectEqual(null, doc.maskShown());
    // So does the switch in its Mask part.
    try d.click("Show over the photo", 0);
    try testing.expectEqualStrings("exposure:shadows", doc.maskShown() orelse return error.NotShown);
    try d.click("Show over the photo", 0);
    try testing.expectEqual(null, doc.maskShown());

    // Saved under a name: the edit holds it, the instance starts from it.
    try d.click("Save as a named mask", 0);
    try d.send(&.{ typed("d"), typed("a"), typed("r"), typed("k"), key(.enter, .{}) });
    try testing.expectEqual(1, doc.edit.masks.items.len);
    try testing.expectEqualStrings("dark", doc.edit.masks.items[0].name);
    try testing.expectEqual(moved, doc.edit.masks.items[0].components[0].source.range.points);
    const uses = sb.Parametric.of(doc.edit.find(.exposure, "shadows").?.*).?;
    try testing.expectEqualStrings("dark", uses.named.?.slice());
    try testing.expectEqual(4, try entries(tmp.dir));
    try d.run();
    try testing.expect(d.shows("Start from"));
    try testing.expect(d.shows("dark"));
    try testing.expect(!d.shows("Save as a named mask"));
}

test "one module open at a time: opening one closes the other, Shift opens a second beside it, the rest step back" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    const exposure = "Brightens or darkens the light, in stops.";
    const agx = "Forms the picture from the light: its range, curve and look.";
    const t = &d.ui.theme;
    // Nothing open, nothing stepping back.
    try testing.expect(!d.showsPart(exposure) and !d.showsPart(agx));
    try testing.expectEqual(t.text, d.colorOf("Highlights").?);

    // Opened: in focus, the others quieter.
    try d.click("Exposure", 0);
    try testing.expect(d.showsPart(exposure) and !d.showsPart(agx));
    try testing.expectEqual(t.text, d.colorOf("Exposure").?);
    try testing.expectEqual(t.text_dim, d.colorOf("Highlights").?);
    try testing.expectEqual(t.text_dim, d.colorOf("AgX").?);

    // Another opened: the first closes.
    try d.click("AgX", 0);
    try testing.expect(!d.showsPart(exposure) and d.showsPart(agx));
    try testing.expectEqual(t.text_dim, d.colorOf("Exposure").?);

    // With Shift: beside it, both in focus.
    try d.shiftClick("Exposure");
    try testing.expect(d.showsPart(exposure) and d.showsPart(agx));
    try testing.expectEqual(t.text, d.colorOf("Exposure").?);
    try testing.expectEqual(t.text, d.colorOf("AgX").?);

    // The first closed: the one beside it takes the focus.
    try d.click("AgX", 0);
    try testing.expect(d.showsPart(exposure) and !d.showsPart(agx));
    try testing.expect(d.scene.side.focus.?.eql(sb.Key.of(.{ .name = "", .params = modules.defaults(.exposure), .enabled = true })));
    try testing.expect(d.scene.side.beside == null);

    // Closed too: nothing open, nothing stepping back.
    try d.click("Exposure", 0);
    try testing.expect(!d.showsPart(exposure) and d.scene.side.focus == null);
    try testing.expectEqual(t.text, d.colorOf("Highlights").?);

    // Any number open (Settings): each header opens and closes its own.
    d.scene.side.accordion = false;
    d.ui.requestFrame();
    try d.run();
    try d.click("Exposure", 0);
    try d.click("AgX", 0);
    try testing.expect(d.showsPart(exposure) and d.showsPart(agx));
    try testing.expectEqual(t.text, d.colorOf("Highlights").?);
}

test "the module put in focus is brought to the top of a list that scrolls" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 600, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    const before = d.at("White balance", 0).?;
    try d.click("White balance", 0);
    const after = d.at("White balance", 0).?;
    try testing.expect(after[1] < before[1]);
    // Its header at the top of the list, under the tabs.
    try testing.expect(after[1] < d.at("Modules", 0).?[1] + 80);
}

test "tabs by task: each module in one, the empty ones not shown; raw modules marked; what differs" {
    try testing.expectEqualSlices(sb.Task, &.{ .masks, .base, .detail }, sb.Task.shown);
    for (std.enums.values(modules.Id)) |id| {
        if (id == .demosaic) try testing.expectEqual(null, sb.taskOf(id)) else try testing.expect(sb.taskOf(id) != null);
    }
    try testing.expect(sb.onRaw(.hot_pixels) and sb.onRaw(.highlights) and sb.onRaw(.denoise));
    try testing.expect(!sb.onRaw(.white_balance) and !sb.onRaw(.agx) and !sb.onRaw(.sharpen));

    const wb: modules.Edit.Instance = .{ .name = "", .params = modules.defaults(.white_balance) };
    try testing.expect(!sb.differs(wb, modules.defaults(.white_balance)));
    var hot: modules.Edit.Instance = .{ .name = "", .params = modules.defaults(.hot_pixels) };
    try testing.expect(!sb.differs(hot, modules.defaults(.hot_pixels)));
    // Off where it runs by default; on where it does not.
    hot.enabled = false;
    try testing.expect(sb.differs(hot, modules.defaults(.hot_pixels)));
    const sharpen: modules.Edit.Instance = .{ .name = "", .params = modules.defaults(.sharpen) };
    try testing.expect(sb.differs(sharpen, modules.defaults(.sharpen)));
    // A named one, even with its defaults.
    const sky: modules.Edit.Instance = .{ .name = "sky", .params = modules.defaults(.exposure) };
    try testing.expect(sb.differs(sky, modules.defaults(.exposure)));
    var ev = modules.defaults(.exposure);
    ev.exposure.ev = 1;
    try testing.expect(sb.differs(.{ .name = "", .params = ev }, modules.defaults(.exposure)));
}

test "the Masks tab says when there is none; a mask asked for by its header opens with its module" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1400, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .task = .masks } } };
    defer d.ui.deinit();
    try d.run();
    try testing.expect(d.showsPart("No masked adjustments yet"));
    try testing.expect(!d.shows("Exposure"));

    // A module's own instance takes no mask: capture sharpening open, no Mask part.
    try d.click("Detail", 0);
    d.scene.side.fold(keyOf("capture_sharpening"), .toggle, false);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Iterations") or d.shows("Auto radius"));
    try testing.expect(!d.shows("Mask") and !d.shows("Lightness"));

    // A sub-module's: folded, then opened by its header's icon with its module.
    try d.click("+ Add a masked adjustment", 0);
    try d.clickLast("Sharpen");
    try d.click("Sharpen · Shadows", 0);
    try d.run();
    try testing.expect(d.shows("Lightness"));
    try d.click("Mask", 0);
    try testing.expect(!d.shows("Lightness"));
    d.scene.side.open_mask = keyOf("sharpen:shadows");
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Lightness") and d.shows("Pick from the photo"));
    try testing.expectEqual(null, d.scene.side.open_mask);
}

fn keyOf(text: []const u8) sb.Key {
    var k: sb.Key = .{};
    @memcpy(k.buf[0..text.len], text);
    k.len = @intCast(text.len);
    return k;
}

test "a module's own row stays above its sub-modules, also when a masked one is added while it is off" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1800, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .task = .detail } } };
    defer d.ui.deinit();
    try d.run();
    try testing.expectEqual(null, doc.edit.find(.sharpen, ""));

    // Denoise and Sharpen there: the module first, then its starts.
    try d.click("+ Add a masked adjustment", 0);
    try d.clickLast("Sharpen");
    try d.click("Sharpen · Shadows", 0);
    _ = doc.edit.find(.sharpen, "shadows") orelse return error.NotAdded;
    try testing.expectEqual(null, doc.edit.find(.sharpen, ""));
    try d.run();
    const own = d.at("Sharpen", 0) orelse return error.OwnGone;
    const sub = d.at("Sharpen · shadows", 0) orelse return error.NotShown;
    try testing.expect(own[1] < sub[1]);
}

test "a sub-module's mask: the ↺ puts back the start it was born with" {
    try testing.expectEqual(sb.Start.shadows, sb.Start.of("shadows").?);
    try testing.expectEqual(sb.Start.sky, sb.Start.of("sky-12").?);
    try testing.expectEqual(sb.Start.empty, sb.Start.of("mask-2").?);
    for ([_][]const u8{ "face", "sky-", "sky-2a", "skyline", "" }) |n| try testing.expectEqual(null, sb.Start.of(n));

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1800, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .task = .detail } } };
    defer d.ui.deinit();
    try d.run();
    try d.click("+ Add a masked adjustment", 0);
    try d.clickLast("Sharpen");
    try d.click("Sharpen · Shadows", 0);
    try d.run();
    // At its start: the ↺ faint.
    const faint = d.resetOf("Mask") orelse return error.NoReset;

    const label = d.at("Lightness", 0) orelse return error.NoRange;
    try d.send(&.{ motion(label[0] + 37, label[1]), button(label[0] + 37, label[1], true), motion(label[0] + 77, label[1]), button(label[0] + 77, label[1], false) });
    d.now += 500 * ms;
    const start = sb.Start.shadows.mask().points[0];
    try testing.expect(sb.Parametric.of(doc.edit.find(.sharpen, "shadows").?.*).?.points[0][0] != start[0]);
    const r = d.resetOf("Mask") orelse return error.NoReset;
    try testing.expect(r.color != faint.color);
    const before = try entries(tmp.dir);
    try d.clickAt(r.x, r.y);
    try testing.expectEqual(start, sb.Parametric.of(doc.edit.find(.sharpen, "shadows").?.*).?.points[0]);
    try testing.expectEqual(before + 1, try entries(tmp.dir));
}

test "a module's own instance with a mask from an older edit: said so, × takes it off" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const shadows = sb.Start.shadows.mask();
    var parts: [sb.Parametric.max_parts]@import("bz_pipe").mask.Component = undefined;
    try doc.changeMask("capture_sharpening", shadows.components(&parts), .{}, 1);
    try doc.commit();
    try testing.expect(doc.edit.find(.capture_sharpening, "").?.mask.len != 0);

    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1800, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .task = .detail } } };
    defer d.ui.deinit();
    d.scene.side.fold(keyOf("capture_sharpening"), .toggle, false);
    try d.run();
    try testing.expect(d.showsPart("A mask from an older edit"));
    try testing.expect(!d.shows("Lightness"));
    const x = d.crossOf("Mask", 0) orelse return error.NoCross;
    try d.clickAt(x[0], x[1]);
    try testing.expectEqual(0, doc.edit.find(.capture_sharpening, "").?.mask.len);
    try d.run();
    try testing.expect(!d.shows("Mask"));
}

test "denoise with a mask: offered in Detail, its Mask part says what it costs, at most three" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1800, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .task = .detail } } };
    defer d.ui.deinit();
    try d.run();
    for (0..3) |_| {
        try d.click("+ Add a masked adjustment", 0);
        try d.clickLast("Denoise");
        try d.click("Denoise · Sky (light blue)", 0);
        try d.run();
    }
    try testing.expect(doc.edit.find(.denoise, "sky") != null and doc.edit.find(.denoise, "sky-3") != null);
    try testing.expect(d.showsPart("one more denoise"));
    // A fourth is not offered.
    try d.click("+ Add a masked adjustment", 0);
    try d.clickLast("Denoise");
    try d.run();
    try testing.expectEqual(null, doc.edit.find(.denoise, "sky-4"));
    try testing.expect(sb.noRoom(&doc.edit, .denoise) and !sb.noRoom(&doc.edit, .sharpen));
}

test "the Masks tab: every sub-module, under its tab's name; a header opened opens its Mask part" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1800, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .task = .detail } } };
    defer d.ui.deinit();
    try d.run();
    try d.click("+ Add a masked adjustment", 0);
    try d.clickLast("Sharpen");
    try d.click("Sharpen · Shadows", 0);
    try d.click("Base", 0);
    try d.click("+ Add a masked adjustment", 0);
    try d.clickLast("Exposure");
    try d.click("Exposure · Highlights", 0);
    try d.click("Masks", 0);
    try testing.expect(sb.changedIn(&d.scene.side, &doc, .masks));
    try testing.expect(d.shows("Exposure · highlights") and d.shows("Sharpen · shadows"));
    try testing.expect(d.shows("BASE") and d.shows("DETAIL") and !d.shows("COLOUR"));
    try testing.expect(d.at("BASE", 0).?[1] < d.at("Exposure · highlights", 0).?[1]);
    try testing.expect(d.at("Exposure · highlights", 0).?[1] < d.at("DETAIL", 0).?[1]);
    try testing.expect(d.at("DETAIL", 0).?[1] < d.at("Sharpen · shadows", 0).?[1]);
    try testing.expect(!d.shows("White balance") and !d.shows("Hot pixels") and !d.shows("Sharpen"));
    // Opened from here: its Mask part with it, named for M.
    d.scene.side.focus = null;
    d.ui.requestFrame();
    try d.run();
    try testing.expect(!d.shows("Lightness"));
    try d.click("Sharpen · shadows", 0);
    try d.run();
    try testing.expect(d.shows("Lightness"));
    try testing.expectEqualStrings("sharpen:shadows", d.scene.side.mask_key.?.slice());
}

test "presets: Low, Medium and High set a module's values as one change, its mask kept; none once a slider moves" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1800, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .task = .detail } } };
    defer d.ui.deinit();
    try d.run();
    d.scene.side.fold(keyOf("denoise"), .toggle, false);
    d.ui.requestFrame();
    try d.run();
    // Off and unchanged: Medium, its defaults, chosen.
    try testing.expectEqual(modules.Level.medium, modules.presetOf(d.scene.side.defaultsOf(.denoise, "")).?);
    try testing.expect(d.shows("Low") and d.shows("Medium") and d.shows("High"));
    try d.click("High", 0);
    const own = doc.edit.find(.denoise, "") orelse return error.NotSet;
    try testing.expect(own.enabled and std.meta.eql(own.params, modules.presets(.denoise)[2]));
    {
        var s = try history(tmp.dir);
        defer s.deinit(testing.allocator);
        const h = s.active().history.items;
        try testing.expectEqual(1, h.len);
        try testing.expectEqualStrings("high", h[0].op.preset.name);
    }
    // A slider moved: none chosen; High again sets it back, one more entry.
    try doc.change("denoise.luminance", "70");
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual(null, modules.presetOf(doc.edit.find(.denoise, "").?.params));
    try d.click("High", 0);
    try testing.expect(std.meta.eql(doc.edit.find(.denoise, "").?.params, modules.presets(.denoise)[2]));

    // A sub-module's preset keeps its mask, opacity and refinement.
    try doc.changeMask("sharpen:sky", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } }}, .{ .feather = 10 }, 0.5);
    try doc.applyPreset("sharpen:sky", .low);
    const sky = doc.edit.find(.sharpen, "sky").?;
    try testing.expect(std.meta.eql(sky.params, modules.presets(.sharpen)[0]));
    try testing.expectEqual(1, sky.mask.len);
    try testing.expectEqual(0.5, sky.opacity);
    try testing.expectEqual(10, sky.refine.feather);
    // A module without presets is refused; undo takes the preset back whole.
    try testing.expectError(error.InvalidValue, doc.applyPreset("exposure", .low));
    try doc.undo();
    try testing.expectEqual(modules.Level.medium, modules.presetOf(doc.edit.find(.sharpen, "sky").?.params).?);
}
