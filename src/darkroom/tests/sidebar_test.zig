const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const bz_ui = @import("bz_ui");
const edit = @import("bz_edit");
const modules = @import("bz_modules");
const Document = @import("../Document.zig");
const sb = @import("../sidebar.zig");
const own_presets = @import("../own_presets.zig");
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
    /// The tool's strip drawn right of the sidebar, as the window draws it over the photo.
    strip: bool = false,
    /// The person's presets, their sheets over the sidebar; what those ask made in memory.
    own: ?*own_presets.State = null,

    fn build(s: *Scene, ui: *Ui) !void {
        s.side.own = s.own;
        if (s.own) |o| if (o.ask) |change| {
            const r = o.list.apply(testing.allocator, change);
            o.done(if (r) |_| null else |err| switch (err) {
                error.NameTaken => .own_presets_taken,
                error.TooMany => .own_presets_full,
                else => return err,
            });
            ui.requestFrame();
        };
        s.side.held = false;
        s.side.beginFrame();
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .row });
        try ui.open(.none, .{ .width = .px(320), .height = .fill, .direction = .column });
        try sb.sidebar(ui, ui.id(@src()), &s.side, s.doc, &s.clip, &s.canvas, .{ .kind = &s.scope, .data = null }, s.info);
        if (s.strip) try sb.toolStrip(ui, ui.id(@src()), &s.side, s.doc, .{ .x = 320, .w = 680, .h = 1400 });
        ui.close();
        // The mask panel right of the sidebar here (left of it in the window), x 320 to 620.
        try ui.open(.none, .{ .width = .px(sb.panel_width), .height = .fill, .direction = .column });
        try sb.maskPanel(ui, ui.id(@src()), &s.side, s.doc, &s.canvas, false, false, 0);
        ui.close();
        ui.close();
        if (s.side.closeMasks()) ui.requestFrame();
        if (s.own) |o| try own_presets.sheets(ui, o, .{ .w = 620, .h = 1400 });
        s.side.keys(ui);
        try s.side.apply(ui, s.doc, &s.clip);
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

    /// The middle of the slider knob drawn just below the baseline `y` of its label.
    fn knobNear(d: *const Driver, y: f32) ?[2]f32 {
        for (d.ui.packet()) |c| switch (c) {
            .rect => |r| {
                const w = r.area.x1 - r.area.x0;
                const h = r.area.y1 - r.area.y0;
                const cy = (r.area.y0 + r.area.y1) / 2;
                if (r.color == d.ui.theme.text and @abs(w - h) < 0.5 and w >= 12 and w <= 14 and cy > y and cy < y + 30) return .{ (r.area.x0 + r.area.x1) / 2, cy };
            },
            else => {},
        };
        return null;
    }

    /// A mask's thumbnail of 40 × 30 is drawn.
    fn drawsImage(d: *const Driver) bool {
        for (d.ui.packet()) |c| switch (c) {
            .image => |im| if (im.width == 40 and im.height == 30) return true,
            else => {},
        };
        return false;
    }

    /// A knob is drawn lit: taking the wheel.
    fn lit(d: *const Driver) bool {
        for (d.ui.packet()) |c| switch (c) {
            .rect => |r| if (r.color == d.ui.theme.accent and r.border == 2 and r.area.x1 - r.area.x0 >= 16) return true,
            else => {},
        };
        return false;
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

/// Where a layer's eye is, across a sidebar 320 wide.
const eye_x = 320 - 16;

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

fn shiftMotion(x: f32, y: f32) platform.event.Kind {
    return .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y }, .mods = .{ .shift = true } } };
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

test "the layer stack: DEVELOP's modules from their declarations, AgX on top; each change in the sidecar" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    var buf: [128]u8 = undefined;

    // The adjustments (none yet) above DEVELOP, whose modules are listed closed, the last
    // applied on top; the button under them all.
    for ([_][]const u8{ "Modules", "Masks", "History", "Show", "ADJUSTMENTS", "DEVELOP", "AgX", "Exposure", "Capture sharpening", "White balance", "Raw denoise", "Sensor", "+ Add an adjustment mask" }) |s| {
        try testing.expect(d.shows(s));
    }
    try testing.expect(!d.shows("Highlights") and !d.shows("Hot pixels") and !d.shows("Demosaic") and !d.shows("Sharpen"));
    try testing.expect(d.showsPart("No adjustments yet"));
    const order = [_][]const u8{ "ADJUSTMENTS", "DEVELOP", "AgX", "Exposure", "Capture sharpening", "White balance", "Raw denoise", "Sensor", "+ Add an adjustment mask" };
    for (order[0 .. order.len - 1], order[1..]) |above, below| try testing.expect(d.at(above, 0).?[1] < d.at(below, 0).?[1]);
    // What each is set to, at its right.
    try testing.expect(d.shows("Auto") and d.shows("As shot") and d.shows("Off") and d.shows("Reconstruct · Low"));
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
    try d.click("Exposure", 0);

    // The picture's own exposure has no eye to close: where it is, nothing happens.
    const header = d.at("Exposure", 0).?;
    try d.clickAt(eye_x, header[1] - 4);
    try testing.expect(std.mem.startsWith(u8, try lastEntry(tmp.dir, &buf), "exposure.ev="));
    // The Sensor row has no eye (each of its parts switches inside): a click there opens it,
    // and changes nothing. Highlights' Off is a choice of its menu, recorded at once, and the
    // row's value says so; and on again, the method kept, one entry.
    const sensor = d.at("Sensor", 0).?;
    try d.clickAt(eye_x, sensor[1] - 4);
    try testing.expect(std.mem.startsWith(u8, try lastEntry(tmp.dir, &buf), "exposure.ev="));
    try testing.expect(d.shows("Hot pixels") and d.shows("Highlights") and d.shows("False colours") and d.shows("RCD"));
    try d.click("Reconstruct", 0);
    try d.clickLast("Off");
    try testing.expectEqualStrings("highlights.enabled=false", try lastEntry(tmp.dir, &buf));
    try testing.expect(!doc.edit.find(.highlights, "").?.enabled);
    const before_on = try entries(tmp.dir);
    // Raw denoise's value is the first Off, the menu the second.
    try d.click("Off", 1);
    try d.clickLast("Reconstruct");
    try testing.expectEqualStrings("highlights.enabled=true", try lastEntry(tmp.dir, &buf));
    try testing.expectEqual(before_on + 1, try entries(tmp.dir));
    try d.click("Sensor", 0);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Reconstruct · Low"));
    // Capture sharpening's the same, on while the edit lacks it.
    const sharpening = d.at("Capture sharpening", 0).?;
    try d.clickAt(eye_x, sharpening[1] - 4);
    try testing.expectEqualStrings("capture_sharpening.enabled=false", try lastEntry(tmp.dir, &buf));
    try testing.expect(!doc.edit.find(.capture_sharpening, "").?.enabled);

    // "Show": one category only; All again.
    try d.click("All", 0);
    try d.clickLast("Detail");
    try testing.expect(d.shows("Capture sharpening") and !d.shows("AgX") and !d.shows("Sensor"));
    try d.click("Detail", 0);
    try d.clickLast("All");
    try testing.expect(d.shows("AgX") and d.shows("Sensor"));
    // DEVELOP folds and unfolds.
    try d.click("DEVELOP", 0);
    try testing.expect(!d.shows("AgX") and d.shows("+ Add an adjustment mask"));
    try d.click("DEVELOP", 0);
    try testing.expect(d.shows("AgX"));

    // In Sensor: the highlights' method from its menu, the purple fringe and the false colours
    // side by side, the hot pixels' and the chromatic aberration's switches.
    try d.click("Sensor", 0);
    try d.click("Reconstruct", 0);
    try d.clickLast("Clip");
    try testing.expectEqualStrings("highlights.method=clip", try lastEntry(tmp.dir, &buf));
    try d.click("High", 0);
    try testing.expectEqualStrings("chromatic_aberration.fringe=high", try lastEntry(tmp.dir, &buf));
    try testing.expectEqual(.high, doc.edit.find(.chromatic_aberration, "").?.params.chromatic_aberration.fringe);
    const lateral = d.at("colour edges towards the corners", 0).?;
    try d.clickAt(eye_x - 8, lateral[1] - 8);
    try testing.expectEqualStrings("chromatic_aberration.lateral=false", try lastEntry(tmp.dir, &buf));
    try testing.expect(!doc.edit.find(.chromatic_aberration, "").?.params.chromatic_aberration.lateral);
    try d.click("High", 1);
    try testing.expectEqualStrings("demosaic.false_colour=high", try lastEntry(tmp.dir, &buf));
    try testing.expectEqual(.high, doc.edit.find(.demosaic, "").?.params.demosaic.false_colour);
    const hot = d.at("stuck bright dots", 0).?;
    try d.clickAt(eye_x - 8, hot[1] - 8);
    try testing.expectEqualStrings("hot_pixels.enabled=false", try lastEntry(tmp.dir, &buf));
    try d.click("Sensor", 0);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Clip · High"));

    // On a file of pixels already made, and of a monochrome sensor, what works on the mosaic or on
    // colours says so where its value was; a click changes nothing.
    const before_linear = try entries(tmp.dir);
    for ([_]sb.Holds{ .pixels, .grey }) |holds| {
        d.scene.side.holds = holds;
        d.ui.requestFrame();
        try d.run();
        try testing.expect(d.shows("Not used"));
        try d.click("Sensor", 0);
        try testing.expect(d.shows(if (holds == .grey) "Monochrome" else "Already done") and !d.shows("RCD"));
        try testing.expect(d.shows("Clip"));
        // The purple fringe and the false colours stay on pixels of three colours.
        try testing.expectEqual(holds == .pixels, d.at("High", 1) != null);
        const dots = d.at("stuck bright dots", 0).?;
        try d.clickAt(eye_x - 8, dots[1] - 8);
        try d.click("Sensor", 0);
        try d.click("Raw denoise", 0);
        try testing.expect(d.showsPart("raw denoise works on the sensor's colour mosaic"));
        try d.click("Raw denoise", 0);
        try d.click("White balance", 0);
        try testing.expectEqual(holds == .pixels, d.shows("Temperature"));
        try d.click("White balance", 0);
    }
    try testing.expectEqual(before_linear, try entries(tmp.dir));
    d.scene.side.holds = .bayer;
    d.ui.requestFrame();
    try d.run();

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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .camera_ev = 0.37 } } };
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

test "the wheel: a gesture begun on the sidebar scrolls it, over a knob too; begun over a knob it moves the slider, lit; Ctrl anywhere over it; one entry each turn" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    // Short: the list scrolls. Modules open freely: one in focus would be brought to the top.
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 600, .one), .{}), .scene = .{ .doc = &doc, .side = .{ .accordion = false } } };
    defer d.ui.deinit();
    try d.run();
    try d.click("Exposure", 0);
    const label = d.at("Exposure", 1) orelse return error.NoSlider;

    // Over the slider's words, away from its knob: the list scrolls, nothing changes.
    try d.wheel(label[0] + 4, label[1] - 4, 1, .{});
    try testing.expectEqual(@as(f32, 0), exposureEv(&doc));
    const scrolled = d.at("Exposure", 1).?;
    try testing.expect(scrolled[1] < label[1]);
    // The same gesture passing over the knob: the list goes on scrolling.
    const over = d.knobNear(scrolled[1]) orelse return error.NoKnob;
    try d.wheel(over[0], over[1], 1, .{});
    try testing.expectEqual(@as(f32, 0), exposureEv(&doc));
    try testing.expect(d.at("Exposure", 1).?[1] < scrolled[1]);

    // After a pause, a gesture begun over the knob: half a hundredth of the range a notch, up
    // is more; the knob lit; shown at once, recorded once the wheel is still.
    d.now += 400 * ms;
    try d.run();
    const at = d.at("Exposure", 1).?;
    const knob = d.knobNear(at[1]) orelse return error.NoKnob;
    try d.wheel(knob[0], knob[1], -1, .{});
    try d.wheel(knob[0], knob[1], -1, .{});
    try testing.expectApproxEqAbs(@as(f32, 0.2), exposureEv(&doc), 1e-5);
    try testing.expect(d.lit());
    try testing.expect(d.scene.side.held);
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "shot.orf.bz", .{}));
    try d.settle();
    try testing.expect(!d.scene.side.held);
    try testing.expect(!d.lit());
    try testing.expectEqual(1, try entries(tmp.dir));
    try testing.expectEqual(at[1], d.at("Exposure", 1).?[1]);

    // Shift: coarse, two and a half steps a notch.
    const moved = d.knobNear(at[1]).?;
    try d.wheel(moved[0], moved[1], -1, .{ .shift = true });
    try testing.expectApproxEqAbs(@as(f32, 0.7), exposureEv(&doc), 1e-5);
    try d.settle();

    // Ctrl: anywhere over the slider.
    try d.wheel(at[0] + 4, at[1] - 4, 1, .{ .ctrl = true });
    try testing.expectApproxEqAbs(@as(f32, 0.6), exposureEv(&doc), 1e-5);
    try d.settle();

    // A touchpad's small moves add up, though the value is kept to two digits: thirty moves of
    // a pixel are two notches.
    const pad = d.knobNear(at[1]).?;
    const from = exposureEv(&doc);
    var n: usize = 0;
    while (n < 30) : (n += 1) try d.send(&.{.{ .scroll = .{ .pos = .{ .x = pad[0], .y = pad[1] }, .delta = .{ .x = 0, .y = -1 }, .source = .finger } }});
    try testing.expectApproxEqAbs(from + 0.2, exposureEv(&doc), 1e-4);
    const had = try entries(tmp.dir);
    try d.settle();
    try testing.expectEqual(had + 1, try entries(tmp.dir));
}

test "the modules in the order the picture goes through them" {
    const order = [_]modules.Id{ .hot_pixels, .highlights, .chromatic_aberration, .denoise, .demosaic, .retouch, .lens, .crop, .white_balance, .capture_sharpening, .exposure, .graduated_density, .vignette, .local_contrast, .colour_equalizer, .black_white, .colour_grading, .agx, .sharpen };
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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try testing.expect(d.shows("This photo is read-only: nothing will be changed"));
    try d.click("Sensor", 0);
    try d.click("Reconstruct", 0);
    try d.clickLast("Clip");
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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1000, .one), .{}), .scene = .{ .doc = &doc } };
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
    const head = d.at("Changes, latest first", 0).?;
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
    try d.click("The unedited photo", 0);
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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 600, .one), .{}), .scene = .{ .doc = &doc } };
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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1000, .one), .{}), .scene = .{ .doc = &first } };
    defer d.ui.deinit();
    defer if (d.scene.clip) |*c| c.deinit(testing.allocator);
    try d.run();
    try d.click("History", 0);
    try testing.expect(d.shows("Nothing copied yet"));
    // Nothing to paste: the key does nothing.
    try d.send(&.{key(.v, .{ .ctrl = true, .shift = true })});
    try testing.expectEqual(2, first.sidecar.active().history.items.len);

    try d.click("Copy edit", 0);
    try testing.expect(d.shows("Copied the edit of first.orf"));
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
    try testing.expect(d.shows("This photo already has that edit"));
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
    try testing.expect(d.shows("Copied the edit of shot.orf"));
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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 900, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    d.scene.info.facts = &facts;
    try d.run();
    try d.click("Info", 0);
    try testing.expectEqual(2, d.scene.side.tab);
    for ([_][]const u8{ "Camera", "OM Digital Solutions OM-1", "Lens", "OLYMPUS M.12-100mm F4.0", "Shot", "Shutter", "1/640 s", "ISO", "200", "File", "shot.orf", "/photos/2026", "5184 × 3888 px", "Megapixels", "20.2 MP" }) |s| {
        if (!d.shows(s)) {
            std.debug.print("not shown: {s}\n", .{s});
            return error.NotShown;
        }
    }
    try testing.expect(!d.shows("Aperture") and !d.shows("Firmware"));

    // Made by the camera of several exposures: its tag, in its colour, before the words.
    var high = try Facts.read(testing.allocator,
        \\{"camera":{"make":"OM Digital Solutions","model":"OM-1"},"capture":{"iso":200},"mode":{"stack":{"kind":"high_res_tripod"}}}
    );
    defer high.deinit();
    d.scene.info.facts = &high;
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("HR") and d.shows("Tripod High Res") and d.shows("20.2 MP"));
    var plate = false;
    for (d.ui.packet()) |c| switch (c) {
        .rect => |r| if (r.color == d.ui.theme.computed) {
            plate = true;
        },
        else => {},
    };
    try testing.expect(plate);

    // Facts that could not be read: said so; the file's rows stay.
    d.scene.info.facts = null;
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Can't read the shooting data from the file.") and d.shows("shot.orf") and !d.shows("Lens"));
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

    // What the panel cannot show: a shape after the tones, a second range on one scale, a
    // subtraction.
    const shape = [_]pipe.mask.Component{ c[0], .{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 0 }, .to = .{ 0, 1 } } } } };
    try testing.expectEqual(null, P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &shape }));
    const twice = [_]pipe.mask.Component{ c[0], .{ .op = .intersect, .source = c[0].source } };
    try testing.expectEqual(null, P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &twice }));
    const sub = [_]pipe.mask.Component{ c[0], .{ .op = .subtract, .source = c[1].source } };
    try testing.expectEqual(null, P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &sub }));
}

test "the panel's mask with shapes: the shapes first, added or taken away, then the tones met with them" {
    const pipe = @import("bz_pipe");
    const P = sb.Parametric;
    var m: P = .{};
    try testing.expect(m.addShape(.start(.gradient, false)));
    try testing.expect(m.addShape(.start(.ellipse, true)));
    m.points[0] = .{ 20, 30, 100, 100 };
    m.named = .of("sky");
    var buf: [P.max_parts]pipe.mask.Component = undefined;
    const c = m.components(&buf);
    try testing.expectEqual(4, c.len);
    try testing.expectEqual(pipe.mask.Op.add, c[0].op);
    try testing.expect(c[0].source == .gradient);
    try testing.expectEqual(pipe.mask.Op.subtract, c[1].op);
    try testing.expect(c[1].source == .ellipse);
    try testing.expectEqual(pipe.mask.Op.intersect, c[2].op);
    try testing.expectEqualStrings("sky", c[2].source.named);
    try testing.expectEqual(pipe.mask.Op.intersect, c[3].op);
    try testing.expectEqual(pipe.mask.Channel.luminance, c[3].source.range.channel);
    try testing.expectEqual(null, pipe.mask.problem(c, true));

    // Read back as written: the same shapes, named mask and ranges.
    const back = P.of(.{ .name = "sky", .params = modules.defaults(.exposure), .mask = c }).?;
    try testing.expectEqual(@as(u8, 2), back.shape_len);
    try testing.expect(std.meta.eql(m.shapes, back.shapes));
    try testing.expectEqualStrings("sky", back.named.?.slice());
    try testing.expectEqual(m.points, back.points);

    // Shapes alone: no tones (a whole scale is left out).
    var only: P = .{};
    _ = only.addShape(.start(.ellipse, false));
    try testing.expectEqual(1, only.components(&buf).len);
    // A first shape that takes away: everything but it, read back so.
    only.shapes[0].subtract = true;
    const away = only.components(&buf);
    try testing.expectEqual(pipe.mask.Op.subtract, away[0].op);
    try testing.expect(P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = away }).?.shapes[0].subtract);

    // A shape met by intersecting is not one the panel draws.
    const met = [_]pipe.mask.Component{.{ .op = .intersect, .source = c[1].source }};
    try testing.expectEqual(null, P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &met }));

    // 8 at most; one taken out moves the others up and leaves the tail blank, so equal masks
    // compare equal.
    var full: P = .{};
    for (0..P.max_shapes) |_| try testing.expect(full.addShape(.start(.gradient, false)));
    try testing.expect(!full.addShape(.start(.ellipse, false)));
    var nine: [P.max_shapes + 1]pipe.mask.Component = undefined;
    for (&nine) |*part| part.* = .{ .op = .add, .source = c[0].source };
    try testing.expectEqual(null, P.of(.{ .name = "a", .params = modules.defaults(.exposure), .mask = &nine }));
    var two: P = .{};
    _ = two.addShape(.start(.gradient, false));
    _ = two.addShape(.start(.ellipse, false));
    _ = two.addShape(.start(.gradient, true));
    two.removeShape(1);
    var expected: P = .{};
    _ = expected.addShape(.start(.gradient, false));
    _ = expected.addShape(.start(.gradient, true));
    try testing.expect(std.meta.eql(expected, two));
}

test "a shape as a guide and back: a gradient as a line, an ellipse as a turned oval, on a wide photo" {
    const P = sb.Parametric;
    const size: [2]u32 = .{ 600, 400 };
    // Full at the top, none at the middle: a level line whose band reaches up.
    const g: P.Shape = .{ .form = .{ .gradient = .{ .from = .{ 0.5, 0.5 }, .to = .{ 0.5, 0.15 } } } };
    const line = sb.shapeGuide(g, size).line;
    try testing.expectApproxEqAbs(@as(f64, 0.325), line.centre[1], 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 0), line.angle, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.35 * 400.0 / 600.0), line.band, 1e-6);
    const same = sb.shapeFromGuide(.{ .line = line }, g, size).form.gradient;
    for (0..2) |i| {
        try testing.expectApproxEqAbs(g.form.gradient.from[i], same.from[i], 1e-4);
        try testing.expectApproxEqAbs(g.form.gradient.to[i], same.to[i], 1e-4);
    }
    // Turned a quarter clockwise: full to the right.
    var turned = line;
    turned.angle = 90;
    const right = sb.shapeFromGuide(.{ .line = turned }, g, size).form.gradient;
    try testing.expect(right.to[0] > right.from[0]);
    try testing.expectApproxEqAbs(right.from[1], right.to[1], 1e-4);
    // A band dragged to nothing keeps a hair of width (a gradient needs two points).
    var hard = line;
    hard.band = 0;
    try testing.expectEqual(null, @import("bz_pipe").mask.problem(&.{.{ .op = .add, .source = .{ .gradient = sb.shapeFromGuide(.{ .line = hard }, g, size).form.gradient } }}, false));

    // Radii are of the longer side: in fractions of each side the oval is taller.
    const e: P.Shape = .{ .subtract = true, .form = .{ .ellipse = .{ .centre = .{ 0.4, 0.6 }, .radii = .{ 0.3, 0.1 }, .angle = 30, .feather = 0.5 } } };
    const o = sb.shapeGuide(e, size).oval;
    try testing.expectApproxEqAbs(@as(f64, 0.3), o.axes[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 0.15), o.axes[1], 1e-6);
    try testing.expectEqual(@as(f64, 1), o.inner);
    try testing.expectApproxEqAbs(@as(f64, 1.5), o.outer, 1e-6);
    try testing.expect(o.shaped);
    try testing.expectApproxEqAbs(@as(f64, 30), o.angle, 1e-6);
    const back = sb.shapeFromGuide(.{ .oval = o }, e, size);
    try testing.expect(back.subtract);
    try testing.expectApproxEqAbs(@as(f32, 0.3), back.form.ellipse.radii[0], 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 0.1), back.form.ellipse.radii[1], 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 0.5), back.form.ellipse.feather, 1e-4);
    // Its size dragged out (the curves farther): larger radii, the same fade.
    var grown = o;
    grown.inner = 1.2;
    grown.outer = 1.8;
    const big = sb.shapeFromGuide(.{ .oval = grown }, e, size).form.ellipse;
    try testing.expectApproxEqAbs(@as(f32, 0.36), big.radii[0], 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 0.5), big.feather, 1e-4);
    // Its fade dragged to nothing keeps a little, so the edge stays apart from the curve.
    var edge = o;
    edge.outer = edge.inner;
    try testing.expectApproxEqAbs(@as(f32, 0.02), sb.shapeFromGuide(.{ .oval = edge }, e, size).form.ellipse.feather, 1e-6);
    // A line cannot move an ellipse (nor an oval a gradient).
    try testing.expect(std.meta.eql(e, sb.shapeFromGuide(.{ .line = line }, e, size)));
}

test "drawn shapes: G and E draw on the open mask; a drag is one entry; subtract; Delete; Esc" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const s = &d.scene.side;
    s.photo = .{ 600, 400 };
    try d.run();
    // No Mask part open: G is the graduated density's tool.
    try testing.expectEqual(null, s.maskBar());
    // A masked exposure (the sky start), opened with its Mask part.
    const k = sb.newKey(&doc.edit, .exposure, "sky");
    s.mask = .{ .key = k, .mask = sb.Start.sky.mask(), .record = true };
    s.fold(k, .toggle, false);
    s.openPanel(k);
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqualStrings("exposure:sky", s.maskBar().?.slice());
    try testing.expect(d.showsPart("Shapes where on the photo") and d.showsPart("Range which tones"));
    try testing.expect(d.showsPart("+ Gradient") and d.showsPart("+ Ellipse"));

    // G: a gradient on the mask, first, the tones met with it; edited on the photo.
    try d.send(&.{key(.g, .{})});
    var inst = doc.edit.find(.exposure, "sky").?;
    try testing.expectEqual(@as(usize, 4), inst.mask.len);
    try testing.expect(inst.mask[0].source == .gradient);
    try testing.expectEqual(@import("bz_pipe").mask.Op.add, inst.mask[0].op);
    for (inst.mask[1..]) |part| try testing.expectEqual(@import("bz_pipe").mask.Op.intersect, part.op);
    try testing.expectEqual(@as(u8, 0), s.shapeOn(&doc).?.index);
    try testing.expectEqual(null, doc.edit.find(.graduated_density, "layer"));
    const line = s.guideOf(&doc, .{ 600, 400 }).?.line;
    try testing.expect(d.showsPart("Gradient"));
    const before = try entries(tmp.dir);

    // Dragged on the photo: shown while held, one entry once let go.
    var moved = line;
    moved.centre = .{ 0.5, 0.6 };
    s.moveGuide(&doc, .{ .line = moved }, true);
    try d.ui.begin(d.now);
    s.held = true;
    try s.apply(&d.ui, &doc, &d.scene.clip);
    _ = try d.ui.end();
    moved.centre = .{ 0.5, 0.7 };
    s.moveGuide(&doc, .{ .line = moved }, false);
    try s.apply(&d.ui, &doc, &d.scene.clip);
    try doc.commit();
    try testing.expectEqual(before + 1, try entries(tmp.dir));
    const g = doc.edit.find(.exposure, "sky").?.mask[0].source.gradient;
    try testing.expectApproxEqAbs(@as(f32, 0.7), (g.from[1] + g.to[1]) / 2, 1e-3);
    // A press let go without moving makes no entry.
    s.moveGuide(&doc, .{ .line = moved }, false);
    try s.apply(&d.ui, &doc, &d.scene.clip);
    try doc.commit();
    try testing.expectEqual(before + 1, try entries(tmp.dir));

    // E: an ellipse after it; taking away, and the next shape takes away too.
    try d.send(&.{key(.e, .{})});
    try testing.expectEqual(@as(u8, 1), s.shapeOn(&doc).?.index);
    try testing.expect(s.guideOf(&doc, .{ 600, 400 }).? == .oval);
    s.shape_ask = .{ .subtract = true };
    d.ui.requestFrame();
    try d.run();
    inst = doc.edit.find(.exposure, "sky").?;
    try testing.expect(inst.mask[1].source == .ellipse);
    try testing.expectEqual(@import("bz_pipe").mask.Op.subtract, inst.mask[1].op);
    try testing.expect(s.shape_subtract);
    // The other shape is a pin on the photo.
    var pins: [bz_ui.canvas.max_pins][2]f64 = undefined;
    var which: [bz_ui.canvas.max_pins]u8 = undefined;
    try testing.expectEqual(@as(usize, 1), s.shapePins(&doc, &pins, &which));
    try testing.expectEqual(@as(u8, 0), which[0]);

    // Delete: the ellipse taken out, nothing edited.
    try d.send(&.{key(.delete, .{})});
    inst = doc.edit.find(.exposure, "sky").?;
    try testing.expectEqual(@as(usize, 4), inst.mask.len);
    try testing.expectEqual(null, s.shapeOn(&doc));
    // The gradient picked again (its pin), then Esc: put away, still in the mask.
    s.shape_ask = .{ .select = 0 };
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual(@as(u8, 0), s.shapeOn(&doc).?.index);
    try d.send(&.{key(.escape, .{})});
    try testing.expectEqual(null, s.shapeOn(&doc));
    try testing.expect(doc.edit.find(.exposure, "sky").?.mask[0].source == .gradient);
}

test "a path on the mask: P draws it, Backspace takes a point back, Esc gives up; closed it is one entry; its points and feather edited" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const s = &d.scene.side;
    s.photo = .{ 600, 400 };
    const k = sb.newKey(&doc.edit, .exposure, "sky");
    s.mask = .{ .key = k, .mask = sb.Start.sky.mask(), .record = true };
    s.fold(k, .toggle, false);
    s.openPanel(k);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.showsPart("+ Path"));
    const before = try entries(tmp.dir);

    // P: a path begun, nothing in the mask yet; the photo's guide is it, being drawn.
    try d.send(&.{key(.p, .{})});
    try testing.expect(s.drawing != null);
    try testing.expectEqual(null, s.shapeOn(&doc));
    var g = s.guideOf(&doc, .{ 600, 400 }).?.path;
    try testing.expect(g.drawing and g.len == 0);
    try testing.expectEqualStrings("exposure:sky", s.maskBar().?.slice());
    // Two points drawn (the canvas says so): kept, still drawing; Enter cannot close two.
    _ = g.push(.{ .at = .{ 0.2, 0.2 } });
    _ = g.push(.{ .at = .{ 0.8, 0.2 } });
    s.moveGuide(&doc, .{ .path = g }, false);
    try testing.expectEqual(@as(u8, 2), s.guideOf(&doc, .{ 600, 400 }).?.path.len);
    try d.send(&.{key(.enter, .{})});
    try testing.expect(s.drawing != null);
    // Backspace takes the last back; Esc gives the path up; the mask as it was.
    try d.send(&.{key(.backspace, .{})});
    try testing.expectEqual(@as(u8, 1), s.drawing.?.guide.len);
    try d.send(&.{key(.escape, .{})});
    try testing.expectEqual(null, s.drawing);
    try testing.expectEqual(@as(usize, 3), doc.edit.find(.exposure, "sky").?.mask.len);

    // Again, four points, closed: in the mask first, one entry, edited on the photo.
    try d.send(&.{key(.p, .{})});
    g = .{};
    for ([_][2]f64{ .{ 0.2, 0.2 }, .{ 0.8, 0.2 }, .{ 0.8, 0.8 }, .{ 0.2, 0.8 } }) |at| _ = g.push(.{ .at = at });
    g.nodes[1].out = .{ 0.05, 0.0 };
    g.nodes[1].in = .{ -0.05, 0.0 };
    s.moveGuide(&doc, .{ .path = g }, false);
    d.ui.requestFrame();
    try d.run();
    try doc.commit();
    try testing.expectEqual(before + 1, try entries(tmp.dir));
    try testing.expectEqual(null, s.drawing);
    var inst = doc.edit.find(.exposure, "sky").?;
    try testing.expectEqual(@as(usize, 4), inst.mask.len);
    const pa = inst.mask[0].source.path;
    try testing.expectEqual(@as(usize, 4), pa.nodes.len);
    try testing.expectApproxEqAbs(@as(f32, 0.05), pa.nodes[1].out[0], 1e-6);
    try testing.expectEqual(@as(f32, 0.02), pa.feather);
    try testing.expectEqual(@as(u8, 0), s.shapeOn(&doc).?.index);
    try testing.expect(d.showsPart("Path"));

    // A point dragged and chosen: one entry once let go; Delete takes that point out.
    var moved = s.guideOf(&doc, .{ 600, 400 }).?.path;
    try testing.expect(!moved.drawing);
    moved.nodes[2].at = .{ 0.7, 0.9 };
    moved.chosen = 2;
    s.moveGuide(&doc, .{ .path = moved }, true);
    try d.ui.begin(d.now);
    s.held = true;
    try s.apply(&d.ui, &doc, &d.scene.clip);
    _ = try d.ui.end();
    s.moveGuide(&doc, .{ .path = moved }, false);
    try s.apply(&d.ui, &doc, &d.scene.clip);
    try doc.commit();
    try testing.expectEqual(before + 2, try entries(tmp.dir));
    try testing.expectEqual(@as(?u8, 2), s.path_node);
    try testing.expectEqual(@as(?u8, 2), s.guideOf(&doc, .{ 600, 400 }).?.path.chosen);
    try testing.expectApproxEqAbs(@as(f32, 0.9), doc.edit.find(.exposure, "sky").?.mask[0].source.path.nodes[2].at[1], 1e-6);
    try d.send(&.{key(.delete, .{})});
    inst = doc.edit.find(.exposure, "sky").?;
    try testing.expectEqual(@as(usize, 3), inst.mask[0].source.path.nodes.len);
    try testing.expect(s.shapeOn(&doc) != null);
    // Three points left: Delete takes no more of them (the path stays, the node unchosen).
    s.path_node = 0;
    try d.send(&.{key(.delete, .{})});
    try testing.expectEqual(@as(usize, 3), doc.edit.find(.exposure, "sky").?.mask[0].source.path.nodes.len);

    // The feather from the strip: recorded.
    s.shape_ask = .{ .path_feather = .{ .value = 0.05, .held = false } };
    d.ui.requestFrame();
    try d.run();
    try testing.expectApproxEqAbs(@as(f32, 0.05), doc.edit.find(.exposure, "sky").?.mask[0].source.path.feather, 1e-6);
    // Done: put away, in the mask still.
    try d.send(&.{key(.escape, .{})});
    try testing.expectEqual(null, s.shapeOn(&doc));
    try testing.expect(doc.edit.find(.exposure, "sky").?.mask[0].source == .path);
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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();

    // The module, then the start chosen from the menus: one entry, the instance and its mask.
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Exposure");
    try d.click("Exposure · Shadows", 0);
    const added = doc.edit.find(.exposure, "shadows") orelse return error.NotAdded;
    try testing.expectEqual(1, try entries(tmp.dir));
    try testing.expectEqual([4]f32{ 0, 0, 25, 45 }, sb.Parametric.of(added.*).?.points[0]);
    try d.run();
    // Its layer: its name, then its module.
    try testing.expect(d.shows("Shadows") and @abs(d.at("Shadows", 0).?[1] - d.at("Exposure", 0).?[1]) < 4);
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
    try d.click("Show on the photo", 0);
    try testing.expectEqualStrings("exposure:shadows", doc.maskShown() orelse return error.NotShown);
    try d.click("Show on the photo", 0);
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
    try testing.expect(d.shows("Dark"));
    try testing.expect(!d.shows("Save as a named mask"));
    // The layer is that named mask alone: the panel changes the mask itself, for all its users.
    try testing.expect(d.showsPart("Only used by this layer."));
}

test "one module open at a time: opening one closes the other, Shift opens a second beside it, the rest step back" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    const exposure = "Brightens or darkens the photo, in stops.";
    const agx = "Turns light into a picture: range, curve and look.";
    const t = &d.ui.theme;
    // Nothing open, nothing stepping back.
    try testing.expect(!d.showsPart(exposure) and !d.showsPart(agx));
    try testing.expectEqual(t.text, d.colorOf("Sensor").?);

    // Opened: in focus, the others quieter.
    try d.click("Exposure", 0);
    try testing.expect(d.showsPart(exposure) and !d.showsPart(agx));
    try testing.expectEqual(t.text, d.colorOf("Exposure").?);
    try testing.expectEqual(t.text_dim, d.colorOf("Sensor").?);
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
    try testing.expectEqual(t.text, d.colorOf("Sensor").?);

    // Any number open (Settings): each header opens and closes its own.
    d.scene.side.accordion = false;
    d.ui.requestFrame();
    try d.run();
    try d.click("Exposure", 0);
    try d.click("AgX", 0);
    try testing.expect(d.showsPart(exposure) and d.showsPart(agx));
    try testing.expectEqual(t.text, d.colorOf("Sensor").?);
}

test "the module put in focus is brought to the top of a list that scrolls" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 600, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    const before = d.at("White balance", 0).?;
    try d.click("White balance", 0);
    const after = d.at("White balance", 0).?;
    try testing.expect(after[1] < before[1]);
    // Its row at the top of DEVELOP's list, under its caption.
    try testing.expect(after[1] < d.at("DEVELOP", 0).?[1] + 40);
}

test "categories: each module in one, the empty ones not offered; DEVELOP and the adjustments; what differs" {
    try testing.expectEqualSlices(sb.Category, &.{ .raw, .base, .detail, .colour, .effects }, sb.Category.shown);
    try testing.expectEqual(sb.Category.effects, sb.categoryOf(.graduated_density).?);
    try testing.expectEqual(sb.Category.effects, sb.categoryOf(.vignette).?);
    try testing.expectEqual(sb.Category.colour, sb.categoryOf(.colour_equalizer).?);
    try testing.expect(!sb.inDevelop(.colour_equalizer));
    for (std.enums.values(modules.Id)) |id| {
        if (id == .demosaic) try testing.expectEqual(null, sb.categoryOf(id)) else try testing.expect(sb.categoryOf(id) != null);
    }
    try testing.expectEqual(sb.Category.raw, sb.categoryOf(.denoise).?);
    try testing.expectEqual(sb.Category.base, sb.categoryOf(.agx).?);
    try testing.expectEqual(sb.Category.detail, sb.categoryOf(.sharpen).?);
    try testing.expect(sb.onRaw(.hot_pixels) and sb.onRaw(.highlights) and sb.onRaw(.denoise));
    try testing.expect(!sb.onRaw(.white_balance) and !sb.onRaw(.agx) and !sb.onRaw(.sharpen));
    // DEVELOP holds the modules' own instances; named ones and Sharpen are adjustments.
    const own: modules.Edit.Instance = .{ .name = "", .params = modules.defaults(.exposure) };
    const sky: modules.Edit.Instance = .{ .name = "sky", .params = modules.defaults(.exposure) };
    const sharpen: modules.Edit.Instance = .{ .name = "", .params = modules.defaults(.sharpen) };
    try testing.expect(!sb.isAdjustment(own) and sb.isAdjustment(sky) and sb.isAdjustment(sharpen));
    try testing.expect(sb.inDevelop(.denoise) and !sb.inDevelop(.sharpen) and !sb.inDevelop(.demosaic));

    const wb: modules.Edit.Instance = .{ .name = "", .params = modules.defaults(.white_balance) };
    try testing.expect(!sb.differs(wb, modules.defaults(.white_balance)));
    var hot: modules.Edit.Instance = .{ .name = "", .params = modules.defaults(.hot_pixels) };
    try testing.expect(!sb.differs(hot, modules.defaults(.hot_pixels)));
    // Off where it runs by default; on where it does not.
    hot.enabled = false;
    try testing.expect(sb.differs(hot, modules.defaults(.hot_pixels)));
    try testing.expect(sb.differs(sharpen, modules.defaults(.sharpen)));
    // A named one, even with its defaults.
    try testing.expect(sb.differs(sky, modules.defaults(.exposure)));
    var ev = modules.defaults(.exposure);
    ev.exposure.ev = 1;
    try testing.expect(sb.differs(.{ .name = "", .params = ev }, modules.defaults(.exposure)));
}

/// Where a layer's mask thumbnail is, across a sidebar 320 wide.
const thumb_x = 320 - 46;

test "an adjustment's mask: none in DEVELOP; its thumbnail opens it with its layer" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();

    // A module's own instance takes no mask: capture sharpening open, no Mask part.
    d.scene.side.fold(keyOf("capture_sharpening"), .toggle, false);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Iterations") or d.shows("Auto radius"));
    try testing.expect(!d.shows("Mask") and !d.shows("Lightness"));

    // An adjustment's: on the whole photo first (its mask empty), named "Layer".
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Sharpen");
    try d.click("Sharpen · Whole photo", 0);
    try d.run();
    const layer = doc.edit.find(.sharpen, "layer") orelse return error.NotAdded;
    try testing.expectEqual(0, layer.mask.len);
    try testing.expect(d.shows("Layer") and d.shows("Lightness"));
    // Its mask panel open beside it; its Mask line closes it, the layer closed; then its
    // thumbnail opens both, named for M.
    try testing.expectEqualStrings("sharpen:layer", d.scene.side.panel.?.slice());
    try d.click("Mask", 0);
    try testing.expect(!d.shows("Lightness") and d.scene.side.panel == null);
    try d.click("Layer", 0);
    try testing.expect(!d.shows("Lightness") and d.scene.side.focus == null);
    try d.clickAt(thumb_x, d.at("Layer", 0).?[1] - 4);
    try d.run();
    try testing.expect(d.shows("Lightness") and d.shows("Pick from the photo"));
    try testing.expectEqualStrings("sharpen:layer", d.scene.side.panel.?.slice());
    try testing.expectEqualStrings("sharpen:layer", d.scene.side.mask_key.?.slice());
}

test "a layer's row folded closes its mask panel and its mask on the photo" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Sharpen");
    try d.click("Sharpen · Whole photo", 0);
    try d.run();
    try testing.expectEqualStrings("sharpen:layer", d.scene.side.panel.?.slice());
    d.scene.side.mask_key = keyOf("sharpen:layer");
    d.scene.side.show_mask = true;
    // Its title folds the row: the panel goes with it, and the mask shown.
    try d.click("Layer", 0);
    try d.run();
    try testing.expectEqual(null, d.scene.side.panel);
    try testing.expect(!d.scene.side.show_mask);
    try testing.expect(!d.shows("Lightness"));
}

test "the mask panel stays while its row never opened or a path of it is drawn, then closes" {
    var s: sb.Sidebar = .{};
    const sky: sb.Key = .fromSlice("exposure:sky");
    // Opened on a folded row: stays.
    s.openPanel(sky);
    s.panel_row_now = false;
    try testing.expect(!s.followPanelRow());
    try testing.expect(s.panel != null);
    // Its row seen open, then folded while a path is drawn: stays until the path is done.
    s.panel_row_now = true;
    try testing.expect(!s.followPanelRow());
    s.drawing = .{ .key = sky, .guide = .{} };
    s.panel_row_now = false;
    try testing.expect(!s.followPanelRow());
    try testing.expect(s.panel != null);
    s.drawing = null;
    try testing.expect(s.followPanelRow());
    try testing.expectEqual(null, s.panel);
    // A row not drawn this frame (its group folded) changes nothing.
    s.openPanel(sky);
    s.panel_row_now = true;
    _ = s.followPanelRow();
    s.panel_row_now = null;
    try testing.expect(!s.followPanelRow());
    try testing.expect(s.panel != null);
    // Another layer's panel forgets the first row.
    s.openPanel(.fromSlice("exposure:b"));
    s.panel_row_now = false;
    try testing.expect(!s.followPanelRow());
    try testing.expect(s.panel != null);
}

fn keyOf(text: []const u8) sb.Key {
    var k: sb.Key = .{};
    @memcpy(k.buf[0..text.len], text);
    k.len = @intCast(text.len);
    return k;
}

test "adjustments: the last applied on top, in their own room above DEVELOP; × takes one out" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    // Raw denoise is not offered: it stays in DEVELOP.
    try d.click("+ Add an adjustment mask", 0);
    try testing.expect(d.at("Raw denoise", 1) == null);
    try d.clickLast("Sharpen");
    try d.click("Sharpen · Shadows", 0);
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Exposure");
    try d.click("Exposure · Sky (light blue)", 0);
    try d.run();
    try testing.expect(doc.edit.find(.sharpen, "shadows") != null and doc.edit.find(.exposure, "sky") != null);
    // Sharpen applies after the exposure: above it; both above DEVELOP.
    const sharp = d.at("Shadows", 0) orelse return error.NotShown;
    const sky = d.at("Sky", 0) orelse return error.NotShown;
    try testing.expect(sharp[1] < sky[1] and sky[1] < d.at("DEVELOP", 0).?[1]);
    try testing.expect(!d.showsPart("No adjustments yet"));
    // "Show" Base: the sky stays, the sharpening goes.
    try d.click("All", 0);
    try d.clickLast("Base");
    try testing.expect(d.shows("Sky") and !d.shows("Shadows"));
    try d.click("Base", 0);
    try d.clickLast("All");
    // Open (as added), its × takes it out.
    try testing.expect(d.scene.side.focus.?.eql(keyOf("exposure:sky")));
    const x = d.crossOf("Sky", 0) orelse return error.NoCross;
    try d.clickAt(x[0], x[1]);
    try testing.expectEqual(null, doc.edit.find(.exposure, "sky"));
    d.ui.requestFrame();
    try d.run();
    try testing.expect(!d.shows("Sky"));
}

test "a sub-module's mask: the ↺ puts back the start it was born with" {
    try testing.expectEqual(sb.Start.shadows, sb.Start.of("shadows").?);
    try testing.expectEqual(sb.Start.sky, sb.Start.of("sky-12").?);
    try testing.expectEqual(sb.Start.empty, sb.Start.of("mask-2").?);
    try testing.expectEqual(sb.Start.empty, sb.Start.of("layer").?);
    for ([_][]const u8{ "face", "sky-", "sky-2a", "skyline", "" }) |n| try testing.expectEqual(null, sb.Start.of(n));

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Sharpen");
    try d.click("Sharpen · Shadows", 0);
    try d.run();
    // At its start: the ↺ faint, in the head of its mask panel.
    const faint = d.resetOf("Mask of Sharpen · Shadows") orelse return error.NoReset;

    const label = d.at("Lightness", 0) orelse return error.NoRange;
    try d.send(&.{ motion(label[0] + 37, label[1]), button(label[0] + 37, label[1], true), motion(label[0] + 77, label[1]), button(label[0] + 77, label[1], false) });
    d.now += 500 * ms;
    const start = sb.Start.shadows.mask().points[0];
    try testing.expect(sb.Parametric.of(doc.edit.find(.sharpen, "shadows").?.*).?.points[0][0] != start[0]);
    const r = d.resetOf("Mask of Sharpen · Shadows") orelse return error.NoReset;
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
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    d.scene.side.fold(keyOf("capture_sharpening"), .toggle, false);
    try d.run();
    try testing.expect(d.showsPart("an edit made with an older version"));
    try testing.expect(!d.shows("Lightness"));
    const x = d.crossOf("Mask", 0) orelse return error.NoCross;
    try d.clickAt(x[0], x[1]);
    try testing.expectEqual(0, doc.edit.find(.capture_sharpening, "").?.mask.len);
    try d.run();
    try testing.expect(!d.shows("Mask"));
}

test "a masked raw denoise from an older edit: an adjustment, said so, × takes it out" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const sky = sb.Start.sky.mask();
    var parts: [sb.Parametric.max_parts]@import("bz_pipe").mask.Component = undefined;
    try doc.changeMask("denoise:sky", sky.components(&parts), .{}, 1);
    try doc.commit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    const row = d.at("Sky", 0) orelse return error.NotShown;
    try testing.expect(row[1] < d.at("DEVELOP", 0).?[1]);
    try d.click("Sky", 0);
    try testing.expect(d.showsPart("can't add new ones") and !d.shows("Lightness"));
    const x = d.crossOf("Sky", 0) orelse return error.NoCross;
    try d.clickAt(x[0], x[1]);
    try testing.expectEqual(null, doc.edit.find(.denoise, "sky"));
}

test "presets: Low, Medium and High set a module's values as one change, its mask kept; none once a slider moves" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    d.scene.side.fold(keyOf("denoise"), .toggle, false);
    d.ui.requestFrame();
    try d.run();
    // Raw denoise off until asked for: Off first; its defaults are Medium's.
    try testing.expectEqual(modules.Level.medium, modules.presetOf(d.scene.side.defaultsOf(.denoise, "")).?);
    try testing.expect(d.shows("Off") and d.shows("Low") and d.shows("Medium") and d.shows("High"));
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
    // Off switches it off, its values kept.
    try d.click("Off", 0);
    try testing.expect(!doc.edit.find(.denoise, "").?.enabled);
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

fn rightClick(d: *Driver, x: f32, y: f32) !void {
    try d.send(&.{ motion(x, y), .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .right, .pressed = true } }, .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .right, .pressed = false } } });
    d.now += 500 * ms;
}

fn lastSet(dir: std.Io.Dir, buf: []u8) ![]const u8 {
    return lastEntry(dir, buf);
}

test "layers: renamed with F2 or the menu; gathered with Ctrl+G under one row, one eye for all; ungrouped" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Exposure");
    try d.click("Exposure · Shadows", 0);
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Exposure");
    try d.click("Exposure · Highlights", 0);
    try d.run();
    var buf: [128]u8 = undefined;

    // F2: the layer in focus (the one added last) renamed in place; one entry.
    try testing.expect(d.scene.side.focus.?.eql(keyOf("exposure:highlights")));
    try d.send(&.{key(.f2, .{})});
    try testing.expectEqualStrings("Highlights", d.scene.side.label_typed.slice());
    try d.send(&.{ typed("Bright"), key(.enter, .{}) });
    try testing.expectEqualStrings("Bright", doc.edit.find(.exposure, "highlights").?.label);
    try testing.expectEqualStrings("exposure:highlights.label=Bright", try lastSet(tmp.dir, &buf));
    try testing.expect(d.shows("Bright"));
    // The menu of a right click: Rename.
    const shadows = d.at("Shadows", 0) orelse return error.NotShown;
    try rightClick(&d, shadows[0] + 4, shadows[1] - 4);
    try d.clickLast("Rename");
    try d.send(&.{ typed("Deep"), key(.enter, .{}) });
    try testing.expectEqualStrings("Deep", doc.edit.find(.exposure, "shadows").?.label);
    // Its own name typed back: no label. Escape: nothing.
    try rightClick(&d, d.at("Deep", 0).?[0] + 4, d.at("Deep", 0).?[1] - 4);
    try d.clickLast("Rename");
    try d.send(&.{ typed("Shadows"), key(.enter, .{}) });
    try testing.expectEqualStrings("", doc.edit.find(.exposure, "shadows").?.label);
    try testing.expectEqualStrings("exposure:shadows.label=", try lastSet(tmp.dir, &buf));
    const had = try entries(tmp.dir);
    try d.send(&.{key(.f2, .{})});
    try d.send(&.{ typed("Gone"), key(.escape, .{}) });
    try testing.expectEqualStrings("Bright", doc.edit.find(.exposure, "highlights").?.label);
    try testing.expectEqual(had, try entries(tmp.dir));

    // Ctrl+G: the exposures under one row, closed; kept with the variant, no entry.
    try d.send(&.{key(.g, .{ .ctrl = true })});
    try testing.expect(doc.groups().contains(.exposure));
    {
        var saved = try history(tmp.dir);
        defer saved.deinit(testing.allocator);
        try testing.expect(saved.active().groups.contains(.exposure));
    }
    try testing.expectEqual(had, try entries(tmp.dir));
    try testing.expect(d.shows("Exposure ×2") and !d.shows("Bright") and !d.shows("Shadows"));
    // Its eye hides both, as one entry.
    const row = d.at("Exposure ×2", 0).?;
    try d.clickAt(eye_x, row[1] - 4);
    try testing.expect(!doc.edit.find(.exposure, "highlights").?.enabled and !doc.edit.find(.exposure, "shadows").?.enabled);
    try testing.expectEqualStrings("exposure:*.enabled=false", try lastSet(tmp.dir, &buf));
    try testing.expectEqual(had + 1, try entries(tmp.dir));
    try d.clickAt(eye_x, row[1] - 4);
    try testing.expect(doc.edit.find(.exposure, "highlights").?.enabled);
    // A click opens it: its layers under it.
    try d.click("Exposure ×2", 0);
    try testing.expect(d.shows("Bright") and d.shows("Shadows"));
    try testing.expect(d.at("Bright", 0).?[1] < d.at("Shadows", 0).?[1]);
    // The menu of a right click: ungrouped.
    try rightClick(&d, row[0] + 4, row[1] - 4);
    try d.clickLast("Ungroup the Exposure layers");
    try testing.expect(!doc.groups().contains(.exposure));
    try testing.expect(!d.shows("Exposure ×2") and d.shows("Bright"));
    // The DEVELOP modules have no group nor label.
    d.scene.side.fold(keyOf("exposure"), .toggle, false);
    try d.send(&.{key(.g, .{ .ctrl = true })});
    try testing.expect(doc.groups().contains(.exposure));
    try d.send(&.{key(.g, .{ .ctrl = true })});
    try testing.expect(!doc.groups().contains(.exposure));
    try d.send(&.{key(.f2, .{})});
    try testing.expectEqual(null, d.scene.side.renaming);
}

test "a layer's mask thumbnail: the soft disc until read, then the mask itself" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Exposure");
    try d.click("Exposure · Shadows", 0);
    try d.run();
    var at: [sb.Thumbs.max]usize = undefined;
    const list = sb.thumbed(&doc.edit, &at);
    try testing.expectEqual(1, list.len);
    try testing.expect(!d.drawsImage());
    // Read (as the developing lane does): drawn, the photo's shape.
    const th = &d.scene.side.thumbs;
    th.size = .{ 40, 30 };
    th.len = 1;
    th.keys[0] = keyOf("exposure:shadows");
    th.sums[0] = sb.thumbSum(&doc.edit, list[0]);
    @memset(&th.values[0], 200);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.drawsImage());
    // Its values moved: still its mask. Its mask moved: the disc until read again.
    try doc.change("exposure:shadows.ev", "1");
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.drawsImage());
    var parts: [sb.Parametric.max_parts]@import("bz_pipe").mask.Component = undefined;
    const m = sb.Start.highlights.mask();
    try doc.changeMask("exposure:shadows", m.components(&parts), m.refine, m.opacity);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(!d.drawsImage());
}

/// The colour equalizer's graph: the box of its veiled hues (an image one row high and over
/// 100 logical pixels tall).
fn graphBox(d: *const Driver) ?[4]f32 {
    for (d.ui.packet()) |c| switch (c) {
        .image => |im| if (im.height == 1 and im.box.y1 - im.box.y0 > 100) return .{ @floatFromInt(im.box.x0), @floatFromInt(im.box.y0), @floatFromInt(im.box.x1 - im.box.x0), @floatFromInt(im.box.y1 - im.box.y0) },
        else => {},
    };
    return null;
}

test "colour equalizer: an adjustment; a look from its menu; a node placed, dragged, widened and taken away, one entry each" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const E = modules.colour_equalizer;
    try d.run();
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Colour equalizer");
    try d.click("Colour equalizer · Whole photo", 0);
    try d.run();
    const inst = doc.edit.find(.colour_equalizer, "layer") orelse return error.NotAdded;
    try testing.expect(std.meta.eql(inst.params, modules.defaults(.colour_equalizer)));
    try testing.expect(d.shows("Adjust on the photo") and d.shows("No node selected"));

    // A look: one entry under its name, named in the layer's row.
    try d.click("None", 0);
    try d.clickLast("Deeper sky");
    try testing.expect(std.meta.eql(doc.edit.find(.colour_equalizer, "layer").?.params.colour_equalizer, E.looks[0].params));
    {
        var s = try history(tmp.dir);
        defer s.deinit(testing.allocator);
        const h = s.active().history.items;
        try testing.expectEqualStrings("deeper_sky", h[h.len - 1].op.preset.name);
    }
    try testing.expect(d.shows("Deeper sky"));
    try d.clickLast("Deeper sky");
    try d.clickLast("None");
    try testing.expect(std.meta.eql(doc.edit.find(.colour_equalizer, "layer").?.params, modules.defaults(.colour_equalizer)));

    // A press on the graph places a saturation node there; dragged up, one entry when let go.
    const box = graphBox(&d) orelse return error.NoGraph;
    const x = box[0] + box[2] * 250 / 360;
    const y = box[1] + box[3] / 2;
    var s0 = try history(tmp.dir);
    const before_drag = s0.active().history.items.len;
    s0.deinit(testing.allocator);
    try d.send(&.{ motion(x, y), button(x, y, true), motion(x, y - 12), motion(x, y - 24) });
    try testing.expect(d.scene.side.held);
    {
        const p = doc.edit.find(.colour_equalizer, "layer").?.params.colour_equalizer;
        const n = E.node(p, .saturation, 0);
        try testing.expectApproxEqAbs(@as(f32, 250), n.at, 1);
        try testing.expect(n.value > 30 and n.value < 50);
    }
    try d.send(&.{button(x, y - 24, false)});
    d.now += 500 * ms;
    try testing.expect(d.showsPart("Blue · 250° · width 60°"));
    {
        var s = try history(tmp.dir);
        defer s.deinit(testing.allocator);
        const h = s.active().history.items;
        try testing.expectEqual(before_drag + 1, h.len);
        try testing.expectEqualStrings(sb.curves_entry, h[h.len - 1].op.preset.name);
    }
    // The wheel over it: wider.
    try d.wheel(x, y - 24, -1, .{});
    try testing.expectEqual(@as(f32, 65), E.node(doc.edit.find(.colour_equalizer, "layer").?.params.colour_equalizer, .saturation, 0).width);
    try d.settle();
    // A double click takes it away.
    try d.send(&.{ motion(x, y - 24), button(x, y - 24, true), button(x, y - 24, false), button(x, y - 24, true), button(x, y - 24, false) });
    d.now += 500 * ms;
    try d.run();
    try testing.expect(std.meta.eql(doc.edit.find(.colour_equalizer, "layer").?.params, modules.defaults(.colour_equalizer)));
    try testing.expect(d.shows("No node selected"));
    // The history names them.
    try d.click("History", 0);
    try testing.expect(d.shows("Look: Deeper sky") and d.shows("Look: None") and d.shows("Curves"));
}

test "colour equalizer: setParams shows, commit records one entry; refused for another module or a value out of range" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const E = modules.colour_equalizer;
    try doc.change("colour_equalizer:sky.enabled", "true");
    var p: E.Params = .{};
    p = E.withNode(p, .brightness, 0, .{ .at = 250, .value = -0.5, .width = 90 });
    try doc.setParams("colour_equalizer:sky", sb.curves_entry, .{ .colour_equalizer = p });
    p = E.withNode(p, .brightness, 0, .{ .at = 255, .value = -0.6, .width = 90 });
    try doc.setParams("colour_equalizer:sky", sb.curves_entry, .{ .colour_equalizer = p });
    try testing.expectEqual(@as(f32, -0.6), doc.edit.find(.colour_equalizer, "sky").?.params.colour_equalizer.brightness_1);
    try doc.commit();
    {
        var s = try history(tmp.dir);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(2, s.active().history.items.len);
    }
    try testing.expectError(error.InvalidValue, doc.setParams("exposure:sky", "x", .{ .colour_equalizer = p }));
    var bad = p;
    bad.hue_1 = 500;
    try testing.expectError(error.OutOfRange, doc.setParams("colour_equalizer:sky", "x", .{ .colour_equalizer = bad }));
    try testing.expectError(error.NoSuchInstance, doc.setParams("colour_equalizer:none", "x", .{ .colour_equalizer = p }));
    try doc.undo();
    try testing.expect(std.meta.eql(doc.edit.find(.colour_equalizer, "sky").?.params, modules.defaults(.colour_equalizer)));
    // A pending change of another kind is recorded first.
    try doc.setParams("colour_equalizer:sky", sb.curves_entry, .{ .colour_equalizer = p });
    try doc.set("colour_equalizer:sky.enabled", "false");
    try doc.commit();
    var s = try history(tmp.dir);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(3, s.active().history.items.len);
}

test "colour equalizer: the colour names and the node a press on the photo takes" {
    try testing.expectEqual(bz_ui.Str.hue_blue, sb.hueName(260));
    try testing.expectEqual(bz_ui.Str.hue_red, sb.hueName(355));
    try testing.expectEqual(bz_ui.Str.hue_red, sb.hueName(-5));
    try testing.expectEqual(bz_ui.Str.hue_green, sb.hueName(145));
    const E = modules.colour_equalizer;
    var p: E.Params = .{};
    // None used: the first free one.
    try testing.expectEqual(@as(?usize, 0), sb.ceqNodeFor(p, .hue, 100));
    p = E.withNode(p, .hue, 0, .{ .at = 250, .value = 5, .width = 60 });
    // Within its half width: it; far: a free one.
    try testing.expectEqual(@as(?usize, 0), sb.ceqNodeFor(p, .hue, 270));
    try testing.expectEqual(@as(?usize, 1), sb.ceqNodeFor(p, .hue, 100));
    try testing.expectEqual(bz_ui.Str.look_skin, sb.lookWord("skin"));
}

/// The boxes of the grading's three wheel discs, left to right.
fn wheelBoxes(d: *const Driver) ?[3][4]f32 {
    var out: [3][4]f32 = undefined;
    var n: usize = 0;
    for (d.ui.packet()) |c| switch (c) {
        .image => |im| if (im.width == im.height and im.width > 40 and n < 3) {
            out[n] = .{ @floatFromInt(im.box.x0), @floatFromInt(im.box.y0), @floatFromInt(im.box.x1 - im.box.x0), @floatFromInt(im.box.y1 - im.box.y0) };
            n += 1;
        },
        else => {},
    };
    return if (n == 3) out else null;
}

test "colour grading: an adjustment; a look; a wheel dragged, mirrored with Shift, cleared; the chosen zone's sliders" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const G = modules.colour_grading;
    try d.run();
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Colour grading");
    try d.click("Colour grading · Whole photo", 0);
    try d.run();
    _ = doc.edit.find(.colour_grading, "layer") orelse return error.NotAdded;
    try testing.expect(d.shows("Adjust on the photo") and d.shows("Shadows") and d.shows("Midtones") and d.shows("Highlights"));
    try testing.expect(d.shows("Strength") and d.shows("Brilliance") and d.shows("Vibrance"));

    // A look: one entry under its name.
    try d.click("None", 0);
    try d.clickLast("Teal & orange");
    try testing.expect(std.meta.eql(doc.edit.find(.colour_grading, "layer").?.params.colour_grading, G.lookNamed("teal_orange").?.params));
    {
        var s = try history(tmp.dir);
        defer s.deinit(testing.allocator);
        const h = s.active().history.items;
        try testing.expectEqualStrings("teal_orange", h[h.len - 1].op.preset.name);
    }
    // Part of it: still that look.
    var partly = G.lookNamed("teal_orange").?.params;
    partly.amount = 40;
    try doc.changeParams("colour_grading:layer", "amount", .{ .colour_grading = partly });
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Teal & orange") and d.shows("Amount") and !d.shows("Custom"));
    // The list has its groups' names, which choose nothing.
    try testing.expect(!d.shows("Cinema"));
    try d.clickLast("Teal & orange");
    try testing.expect(d.shows("Base") and d.shows("Cinema") and d.shows("Film") and d.shows("Faded print"));
    try d.clickLast("Film");
    try testing.expectEqual(@as(f32, 40), doc.edit.find(.colour_grading, "layer").?.params.colour_grading.amount);
    try testing.expect(d.shows("Faded print"));
    try d.clickLast("None");
    try d.run();
    try testing.expect(G.untouched(doc.edit.find(.colour_grading, "layer").?.params.colour_grading));

    // The shadows' wheel (chosen at first): a press right of its centre, halfway out, a warm
    // red; dragged, one entry when let go.
    const boxes = wheelBoxes(&d) orelse return error.NoWheels;
    const b = boxes[0];
    const cx = b[0] + b[2] / 2;
    const cy = b[1] + b[3] / 2;
    var s0 = try history(tmp.dir);
    const before = s0.active().history.items.len;
    s0.deinit(testing.allocator);
    try d.send(&.{ motion(cx + b[2] / 4, cy), button(cx + b[2] / 4, cy, true), motion(cx, cy - b[2] / 4) });
    try testing.expect(d.scene.side.held);
    try d.send(&.{button(cx, cy - b[2] / 4, false)});
    d.now += 500 * ms;
    try d.run();
    {
        const p = doc.edit.find(.colour_grading, "layer").?.params.colour_grading;
        try testing.expectApproxEqAbs(@as(f32, 90), p.shadows_hue, 2);
        try testing.expectApproxEqAbs(@as(f32, 50), p.shadows_strength, 3);
        try testing.expectEqual(@as(f32, 0), p.highlights_strength);
        var s = try history(tmp.dir);
        defer s.deinit(testing.allocator);
        const h = s.active().history.items;
        try testing.expectEqual(before + 1, h.len);
        try testing.expectEqualStrings(sb.tint_entry, h[h.len - 1].op.preset.name);
    }
    // Shift: the highlights take the complementary hue at the same strength.
    try d.send(&.{ motion(cx, cy - b[2] / 4), button(cx, cy - b[2] / 4, true) });
    try d.send(&.{ shiftMotion(cx - b[2] / 4, cy), shiftMotion(cx - b[2] / 4 - 1, cy) });
    try d.send(&.{button(cx - b[2] / 4 - 1, cy, false)});
    try d.run();
    {
        const p = doc.edit.find(.colour_grading, "layer").?.params.colour_grading;
        try testing.expectApproxEqAbs(@as(f32, 180), p.shadows_hue, 2);
        try testing.expectApproxEqAbs(@as(f32, 0), @mod(p.highlights_hue + 1, 360) - 1, 2);
        try testing.expectEqual(p.shadows_strength, p.highlights_strength);
    }
    // The highlights' wheel chosen: its sliders. A double click on the shadows' clears them.
    const h = boxes[2];
    try d.send(&.{ motion(h[0] + h[2] / 2, h[1] + h[3] / 2 + 20), button(h[0] + h[2] / 2, h[1] + h[3] / 2 + 20, true), button(h[0] + h[2] / 2, h[1] + h[3] / 2 + 20, false) });
    try d.run();
    try testing.expectEqual(@as(usize, 2), d.scene.side.cg_zone);
    try d.send(&.{ motion(cx, cy + 20), button(cx, cy + 20, true), button(cx, cy + 20, false), button(cx, cy + 20, true), button(cx, cy + 20, false) });
    d.now += 500 * ms;
    try d.run();
    try testing.expectEqual(@as(f32, 0), doc.edit.find(.colour_grading, "layer").?.params.colour_grading.shadows_strength);
}

test "colour grading: Match from the camera (greyed without one) or another photo; then its source and amount" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const G = modules.colour_grading;
    const side = &d.scene.side;
    try d.run();
    try d.click("+ Add an adjustment mask", 0);
    try d.clickLast("Colour grading");
    try d.click("Colour grading · Whole photo", 0);
    try d.run();
    try testing.expect(d.shows("Match") and !d.shows("Measured from the camera's JPEG"));

    // No camera JPEG: its row is shown, and does nothing.
    try d.click("Match", 0);
    try d.run();
    try testing.expect(d.shows("Like the camera") and d.shows("No other photo is open"));
    try d.clickLast("Like the camera");
    try d.run();
    try testing.expectEqual(null, side.match);
    try d.send(&.{key(.escape, .{})});
    try d.run();

    // With one, and another photo open.
    side.match_camera = true;
    side.match_photos[0] = .{ .tab = 7, .name = "other.orf" };
    side.match_photos_len = 1;
    d.ui.requestFrame();
    try d.run();
    try d.click("Match", 0);
    try d.run();
    try d.clickLast("Like the camera");
    try d.run();
    try testing.expectEqualStrings("colour_grading:layer", side.match.?.key.slice());
    try testing.expect(side.match.?.from == .camera);
    side.match = null;
    try d.click("Match", 0);
    try d.run();
    try d.clickLast("other.orf");
    try d.run();
    try testing.expectEqual(@as(u64, 7), side.match.?.from.photo);
    side.match = null;

    // While measured: a note, and Match does nothing.
    side.match_busy = sb.Key.of(doc.edit.find(.colour_grading, "layer").?.*);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Measuring…"));
    try d.click("Match", 0);
    try d.run();
    try testing.expect(!d.shows("Like the camera"));
    side.match_busy = null;
    d.ui.requestFrame();
    try d.run();

    // Matched: one entry, its source, and the amount under the look.
    try doc.changeParams("colour_grading:layer", "match_camera", .{ .colour_grading = G.matched(.{}, .{ .{}, .{ .tint = .{ 0.02, 0 }, .gain = 1.2 }, .{} }, .camera) });
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.shows("Measured from the camera's JPEG") and d.shows("Amount"));
    {
        var h = try history(tmp.dir);
        defer h.deinit(testing.allocator);
        const items = h.active().history.items;
        try testing.expectEqualStrings("match_camera", items[items.len - 1].op.preset.name);
    }

    try d.click("History", 0);
    try testing.expect(d.shows("Match: the camera"));
    try d.click("Modules", 0);

    // The add menu's grading matched to the camera at once.
    try d.click("+ Add an adjustment mask", 0);
    try d.run();
    try d.clickLast("Colour grading · Like the camera");
    try d.run();
    try testing.expect(doc.edit.find(.colour_grading, "camera") != null);
    try testing.expectEqualStrings("colour_grading:camera", side.match.?.key.slice());
}

test "colour grading: a zone shown over the photo, then the mask alone again" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    try doc.change("colour_grading:warm.shadows_strength", "30");
    const g = doc.generation;
    try doc.showZone("colour_grading:warm", .shadows);
    try testing.expect(doc.generation != g);
    {
        var p = try doc.plan();
        defer p.deinit();
        try testing.expect(p.options.show_mask);
    }
    const g2 = doc.generation;
    try doc.showZone("colour_grading:warm", .shadows);
    try testing.expectEqual(g2, doc.generation);
    try doc.showMask("colour_grading:warm");
    try testing.expectEqual(null, doc.shown_zone);
    var p = try doc.plan();
    defer p.deinit();
    // No mask of its own and no zone: nothing shown.
    try testing.expect(!p.options.show_mask);
}

test "the graduated density tool: G adds a layer on the whole photo with its guide; a drag on it is one entry; Done, G again, Shift+G another" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    const s = &d.scene.side;
    try testing.expectEqual(null, s.guideOf(&doc, .{ 400, 300 }));
    try d.send(&.{key(.g, .{})});
    const inst = doc.edit.find(.graduated_density, "layer").?;
    // On the whole photo (a mask that starts white: no parts), the defaults, opened in the stack.
    try testing.expectEqual(@as(usize, 0), inst.mask.len);
    try testing.expectEqual(@as(f32, -1), inst.params.graduated_density.density);
    try testing.expectEqualStrings("graduated_density:layer", s.toolKey(&doc).?.slice());
    try testing.expect(s.opened(s.toolKey(&doc).?));
    try testing.expect(d.showsPart("Graduated density") and d.showsPart("Density -1.00 EV Hardness 50 %"));
    try testing.expect(d.showsPart("Drag the line or its centre"));
    const g = s.guideOf(&doc, .{ 400, 300 }).?.line;
    try testing.expectEqual(@as(f64, 0.5), g.centre[1]);
    try testing.expectApproxEqAbs(@as(f64, 0.3), g.band, 1e-6);
    const before = try entries(tmp.dir);

    // A drag on the photo: shown as it goes, one entry once let go.
    var moved = g;
    moved.centre[1] = 0.37;
    s.moveGuide(&doc, .{ .line = moved }, true);
    try d.ui.begin(d.now);
    s.held = true;
    try s.apply(&d.ui, &doc, &d.scene.clip);
    _ = try d.ui.end();
    try testing.expectEqual(@as(f32, 37), doc.edit.find(.graduated_density, "layer").?.params.graduated_density.y);
    moved.centre[1] = 0.3;
    moved.angle = 12.345;
    moved.band = 0.06;
    s.moveGuide(&doc, .{ .line = moved }, false);
    try s.apply(&d.ui, &doc, &d.scene.clip);
    try doc.commit();
    try testing.expectEqual(before + 1, try entries(tmp.dir));
    const p = doc.edit.find(.graduated_density, "layer").?.params.graduated_density;
    try testing.expectEqual(@as(f32, 30), p.y);
    try testing.expectEqual(@as(f32, 12.3), p.angle);
    try testing.expectEqual(@as(f32, 90), p.hardness);

    // Done (Esc): the tool away, the layer kept. G again: back on the same layer.
    try d.send(&.{key(.escape, .{})});
    try testing.expectEqual(null, s.toolKey(&doc));
    try testing.expect(doc.edit.find(.graduated_density, "layer") != null);
    try d.send(&.{key(.g, .{})});
    try testing.expectEqualStrings("graduated_density:layer", s.toolKey(&doc).?.slice());
    try d.send(&.{key(.g, .{ .shift = true })});
    try testing.expectEqualStrings("graduated_density:layer-2", s.toolKey(&doc).?.slice());
}

fn doneShown(d: *const Driver) usize {
    var n: usize = 0;
    while (d.at("Done", n) != null) n += 1;
    return n;
}

test "a strip's Done: one click, and the next frame shows the tool put away, no other event" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(1000, 1400, .one), .{}), .scene = .{ .doc = &doc, .strip = true } };
    defer d.ui.deinit();
    const s = &d.scene.side;
    s.photo = .{ 600, 400 };
    try d.run();
    const without = doneShown(&d);

    // A tool's strip.
    try d.send(&.{key(.g, .{})});
    try testing.expectEqual(without + 1, doneShown(&d));
    try d.clickLast("Done");
    try testing.expectEqual(null, s.toolKey(&doc));
    try testing.expectEqual(without, doneShown(&d));

    // A shape's strip.
    const k = sb.newKey(&doc.edit, .exposure, "sky");
    s.mask = .{ .key = k, .mask = sb.Start.sky.mask(), .record = true };
    s.fold(k, .toggle, false);
    s.openPanel(k);
    d.ui.requestFrame();
    try d.run();
    try d.send(&.{key(.g, .{})});
    try testing.expect(s.shapeOn(&doc) != null);
    try testing.expectEqual(without + 1, doneShown(&d));
    try d.clickLast("Done");
    try testing.expectEqual(null, s.shapeOn(&doc));
    try testing.expectEqual(without, doneShown(&d));

    // Asked by the bar under the photo during one frame, nothing after: shown all the same.
    s.shape_ask = .{ .add = .ellipse };
    d.ui.requestFrame();
    try d.run();
    try testing.expect(s.shapeOn(&doc) != null);
    try testing.expectEqual(without + 1, doneShown(&d));
}

test "a path's feather held on its strip, the pointer still between values: frames settle, one entry once let go" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(1000, 1400, .one), .{}), .scene = .{ .doc = &doc, .strip = true } };
    defer d.ui.deinit();
    const s = &d.scene.side;
    s.photo = .{ 600, 400 };
    // A layer whose mask takes a path away, the path edited on the photo.
    const k = sb.newKey(&doc.edit, .exposure, "sky");
    var m: sb.Parametric = .{};
    var sh = sb.Parametric.Shape.start(.path, true);
    sh.form.path.feather = 0.02;
    _ = m.addShape(sh);
    s.mask = .{ .key = k, .mask = m, .record = true };
    s.fold(k, .toggle, false);
    s.openPanel(k);
    d.ui.requestFrame();
    try d.run();
    s.shape_ask = .{ .select = 0 };
    d.ui.requestFrame();
    try d.run();
    try testing.expect(s.shapeOn(&doc) != null);
    const before = try entries(tmp.dir);

    // Pressed, moved a few pixels (to a value between the edit's), then held still: each
    // event settles (it used to ask for frames for ever, the window frozen).
    const p = d.at("Feather", 0) orelse return error.NotShown;
    const x = p[0] + 4;
    const y = p[1] - 4;
    try d.send(&.{ motion(x, y), button(x, y, true) });
    for (0..5) |i| try d.send(&.{motion(x + 3 + 7 * @as(f32, @floatFromInt(i)), y)});
    d.now += 100 * ms;
    try d.run();
    const held = doc.edit.find(.exposure, "sky").?.mask[0].source.path.feather;
    try testing.expect(held > 0.02);
    try d.send(&.{button(x + 31, y, false)});
    try doc.commit();
    try testing.expectEqual(before + 1, try entries(tmp.dir));
    try testing.expectEqual(held, doc.edit.find(.exposure, "sky").?.mask[0].source.path.feather);
    try testing.expectEqual(@round(held * 1e4) / 1e4, held);
}

test "the vignette tool: V adds a layer with its oval; a drag is one entry; G switches to the other tool, V again puts it away" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    const s = &d.scene.side;
    try d.send(&.{key(.v, .{})});
    const inst = doc.edit.find(.vignette, "layer").?;
    try testing.expectEqual(@as(usize, 0), inst.mask.len);
    try testing.expectEqual(@as(f32, -1), inst.params.vignette.amount);
    try testing.expectEqual(modules.Id.vignette, s.toolModule(&doc).?);
    try testing.expect(s.opened(s.toolKey(&doc).?));
    try testing.expect(d.showsPart("Vignette") and d.showsPart("Amount -1.00 EV Size 50 % Feather 50 % Roundness 0 %"));
    try testing.expect(d.showsPart("the solid oval to resize it"));
    // A 400 × 300 photo: the oval inscribed in it (half axes 200 and 150: half of each side).
    const o = s.guideOf(&doc, .{ 400, 300 }).?.oval;
    try testing.expectEqual([2]f64{ 0.5, 0.5 }, o.axes);
    try testing.expectApproxEqAbs(@as(f64, 0.75), o.mid(), 1e-6);
    // Round: a circle of the same area, so wider than tall in fractions of each side.
    try doc.change("vignette:layer.roundness", "100");
    const round = s.guideOf(&doc, .{ 400, 300 }).?.oval;
    try testing.expectApproxEqAbs(@as(f64, @sqrt(200.0 * 150.0) / 400.0), round.axes[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f64, @sqrt(200.0 * 150.0) / 300.0), round.axes[1], 1e-6);
    const before = try entries(tmp.dir);

    // Moved and resized on the photo, one entry once let go.
    var moved = round;
    moved.centre = .{ 0.4, 0.55 };
    s.moveGuide(&doc, .{ .oval = moved }, true);
    try d.ui.begin(d.now);
    s.held = true;
    try s.apply(&d.ui, &doc, &d.scene.clip);
    _ = try d.ui.end();
    try testing.expectEqual(@as(f32, 40), doc.edit.find(.vignette, "layer").?.params.vignette.x);
    moved.inner = 0.85;
    moved.outer = 1.15;
    s.moveGuide(&doc, .{ .oval = moved }, false);
    try s.apply(&d.ui, &doc, &d.scene.clip);
    try doc.commit();
    try testing.expectEqual(before + 1, try entries(tmp.dir));
    const p = doc.edit.find(.vignette, "layer").?.params.vignette;
    try testing.expectEqual(@as(f32, 55), p.y);
    try testing.expectEqual(@as(f32, 73), p.size);
    try testing.expectEqual(@as(f32, 19), p.feather);
    try testing.expectEqual(@as(f32, 100), p.roundness);

    // G: the graduated density's tool instead (a new layer); V: back on the vignette; V again: away.
    try d.send(&.{key(.g, .{})});
    try testing.expectEqual(modules.Id.graduated_density, s.toolModule(&doc).?);
    try d.send(&.{key(.v, .{})});
    try testing.expectEqualStrings("vignette:layer", s.toolKey(&doc).?.slice());
    try d.send(&.{key(.v, .{})});
    try testing.expectEqual(null, s.toolKey(&doc));
    try d.send(&.{key(.v, .{ .shift = true })});
    try testing.expectEqualStrings("vignette:layer-2", s.toolKey(&doc).?.slice());
}

test "the crop tool: C shows the photo whole; a corner dragged is one entry, kept within the photo; R levels along a line; Esc" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const s = &d.scene.side;
    s.photo = .{ 600, 400 };
    try d.run();
    // Off: the photo as it is, no guide.
    try testing.expect(s.shownCrop(&doc).isWhole());
    try testing.expectEqual(null, s.guideOf(&doc, .{ 600, 400 }));
    try d.send(&.{key(.c, .{})});
    try testing.expectEqual(sb.Sidebar.CropMode.frame, s.cropping.?);
    try testing.expect(s.shownCrop(&doc).spill);
    const g = s.guideOf(&doc, .{ 600, 400 }).?.crop;
    try testing.expectEqual([4]f64{ 0, 0, 1, 1 }, g.rect);
    // The photo's own shape kept: 3:2.
    try testing.expectApproxEqAbs(@as(f64, 1.5), g.ratio.?, 1e-9);
    // No sidecar yet: nothing recorded.
    const before: usize = 0;

    // The bottom right corner dragged in: shown as it goes, one entry once let go.
    var moved = g;
    moved.rect = .{ 0, 0, 0.5, 0.5 };
    s.moveCrop(&doc, moved, g, true);
    try d.ui.begin(d.now);
    s.held = true;
    try s.apply(&d.ui, &doc, &d.scene.clip);
    _ = try d.ui.end();
    const p = doc.edit.find(.crop, "").?.params.crop;
    try testing.expectApproxEqAbs(@as(f32, 50), p.width, 1e-3);
    try testing.expectApproxEqAbs(@as(f32, 25), p.x, 1e-3);
    s.moveCrop(&doc, moved, g, false);
    try s.apply(&d.ui, &doc, &d.scene.clip);
    try doc.commit();
    try testing.expectEqual(before + 1, try entries(tmp.dir));
    // Out past the photo's edge: as far as it goes.
    var out = moved;
    out.rect = .{ 0.6, 0.6, 1.2, 1.2 };
    s.moveCrop(&doc, out, moved, false);
    try s.apply(&d.ui, &doc, &d.scene.clip);
    const q = modules.crop.cropOf(doc.edit.find(.crop, "").?.params.crop);
    try testing.expect(q.fits(600, 400));
    try testing.expect(q.x > 0.5);

    // R: a line falling 3° to the right drawn and let go turns the photo back 3°, the kept part
    // as large as its shape allows; then the frame again.
    try d.send(&.{key(.r, .{})});
    try testing.expectEqual(sb.Sidebar.CropMode.level, s.cropping.?);
    try testing.expect(s.guideOf(&doc, .{ 600, 400 }).?.crop.level);
    // Whole first, so the levelled crop is the largest.
    s.params = .{ .key = .fromSlice("crop"), .name = sb.crop_entry, .params = .{ .crop = .{} }, .record = true };
    try s.apply(&d.ui, &doc, &d.scene.clip);
    const t = std.math.degreesToRadians(@as(f64, 3));
    var line = s.guideOf(&doc, .{ 600, 400 }).?.crop;
    line.line = .{ .{ 0.1, 0.4 }, .{ 0.1 + 0.8 * @cos(t), 0.4 + 0.8 * @sin(t) * 600.0 / 400.0 } };
    s.moveCrop(&doc, line, null, true);
    try testing.expectEqual(null, s.params);
    s.moveCrop(&doc, line, null, false);
    try s.apply(&d.ui, &doc, &d.scene.clip);
    const lv = doc.edit.find(.crop, "").?.params.crop;
    try testing.expectApproxEqAbs(@as(f32, -3), lv.angle, 0.01);
    const k = modules.crop.cropOf(lv);
    try testing.expect(k.fits(600, 400) and k.isLargest(600, 400));
    try testing.expectEqual(sb.Sidebar.CropMode.frame, s.cropping.?);
    try testing.expect(d.showsPart("Crop"));

    // Esc: the tool away, the crop kept and shown.
    try d.send(&.{key(.escape, .{})});
    try testing.expectEqual(null, s.cropping);
    try testing.expect(!s.shownCrop(&doc).isWhole() and !s.shownCrop(&doc).spill);
}

test "crop: a shape keeps the centre and fills what it can, the same way round; flip turns it; an angle refits" {
    const W = 6000;
    const H = 4000;
    const p: modules.crop.Params = .{ .x = 40, .y = 50, .width = 50, .height = 100 };
    const sq = sb.shaped(p, .square, W, H);
    const k = modules.crop.cropOf(sq);
    try testing.expectApproxEqAbs(@as(f64, 1), k.width * W / (k.height * H), 1e-3);
    try testing.expectApproxEqAbs(@as(f32, 40), sq.x, 1e-3);
    try testing.expect(k.fits(W, H));
    // 3:2 on a tall kept part: tall.
    const tall = sb.shaped(p, .three_two, W, H);
    const kt = modules.crop.cropOf(tall);
    try testing.expectApproxEqAbs(@as(f64, 2.0 / 3.0), kt.width * W / (kt.height * H), 1e-3);
    const f = modules.crop.cropOf(sb.flipped(tall, W, H));
    try testing.expectApproxEqAbs(@as(f64, 1.5), f.width * W / (f.height * H), 1e-3);
    // From the whole photo, an angle crops in as much as it must.
    const a = modules.crop.cropOf(sb.angled(.{}, 4, W, H));
    try testing.expectEqual(@as(f64, 4), a.angle);
    try testing.expect(a.fits(W, H) and a.isLargest(W, H) and a.width < 1);
    // Back to level: the whole photo again.
    const back = modules.crop.cropOf(sb.angled(modules.crop.paramsOf(a, .original), 0, W, H));
    try testing.expectApproxEqAbs(@as(f64, 1), back.width, 1e-4);
    // A small crop turned stays its size where it fits.
    const small = modules.crop.cropOf(sb.angled(.{ .width = 30, .height = 30 }, 10, W, H));
    try testing.expectApproxEqAbs(@as(f64, 0.3), small.width, 1e-4);
}

/// A document whose exposures `a` and `b` are both made of the named mask `sky` alone, `c` has
/// a mask of its own.
fn twoUsers(doc: *Document) !void {
    const sky: []const @import("bz_pipe").mask.Component = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } }};
    try doc.changeNamedMask("sky", sky, .{});
    const uses: []const @import("bz_pipe").mask.Component = &.{.{ .op = .add, .source = .{ .named = "sky" } }};
    try doc.changeMask("exposure:a", uses, .{}, 1);
    try doc.changeMask("exposure:b", uses, .{}, 1);
    try doc.changeMask("exposure:c", sky, .{}, 1);
    try doc.commit();
}

test "the mask panel on a named mask: a range moved changes it for every layer, one entry; the opacity the layer's; Detach; Esc" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    try twoUsers(&doc);
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const s = &d.scene.side;
    const k = keyOf("exposure:a");
    s.fold(k, .toggle, false);
    try d.run();
    // The module says which mask, and how many layers use it; its line opens the panel.
    try testing.expect(d.showsPart("Sky · 2 layers"));
    try testing.expectEqual(null, s.panel);
    try d.click("Sky · 2 layers", 0);
    try testing.expectEqualStrings("exposure:a", s.panel.?.slice());
    try testing.expect(d.showsPart("Used by 2 layers") and d.shows("Detach") and d.shows("Mask of Exposure · A"));
    try testing.expect(d.showsPart("55 – 100"));

    // A range moved: the named mask changes, both layers with it, one entry.
    const before = try entries(tmp.dir);
    // Its full part (55 to 100) dragged left.
    const label = d.at("Lightness", 0) orelse return error.NoRange;
    try d.send(&.{ motion(label[0] + 200, label[1]), button(label[0] + 200, label[1], true), motion(label[0] + 180, label[1]), motion(label[0] + 160, label[1]), button(label[0] + 160, label[1], false) });
    d.now += 500 * ms;
    try testing.expectEqual(before + 1, try entries(tmp.dir));
    const moved = doc.edit.findMask("sky").?.components[0].source.range.points;
    try testing.expect(moved[0] != 40);
    try testing.expectEqualStrings("sky", sb.namedOnly(doc.edit.find(.exposure, "a").?.*).?);
    try testing.expectEqualStrings("sky", sb.namedOnly(doc.edit.find(.exposure, "b").?.*).?);

    // The opacity is the layer's: the other keeps its own, the mask stays shared.
    var m = sb.editedMask(&doc, doc.edit.find(.exposure, "a").?.*).?;
    m.opacity = 0.5;
    s.queueMaskFor(&doc, k, m, true);
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual(@as(f32, 0.5), doc.edit.find(.exposure, "a").?.opacity);
    try testing.expectEqual(@as(f32, 1), doc.edit.find(.exposure, "b").?.opacity);
    try testing.expectEqual(moved, doc.edit.findMask("sky").?.components[0].source.range.points);
    try testing.expectEqual(before + 2, try entries(tmp.dir));

    // Detach: a copy for this layer, the other keeps the mask; nothing more to detach after.
    try d.click("Detach", 0);
    try testing.expectEqualStrings("sky_2", sb.namedOnly(doc.edit.find(.exposure, "a").?.*).?);
    try testing.expectEqualStrings("sky", sb.namedOnly(doc.edit.find(.exposure, "b").?.*).?);
    try testing.expectEqual(moved, doc.edit.findMask("sky_2").?.components[0].source.range.points);
    try testing.expectEqual(before + 3, try entries(tmp.dir));
    try d.run();
    try testing.expect(d.showsPart("Only used by this layer.") and d.shows("Sky 2"));

    // Esc closes the panel; another layer in focus takes it, one without a mask closes it.
    try d.send(&.{key(.escape, .{})});
    try testing.expectEqual(null, s.panel);
    s.openPanel(k);
    s.fold(keyOf("exposure:c"), .toggle, false);
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqualStrings("exposure:c", s.panel.?.slice());
    try testing.expect(d.shows("Layer mask"));
    s.fold(keyOf("exposure"), .toggle, false);
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual(null, s.panel);
}

test "the Masks tab: named masks with their users, renamed, duplicated, deleted with a copy left each; own masks; Edit opens the panel" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    try twoUsers(&doc);
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1800, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const s = &d.scene.side;
    try d.run();
    try d.click("Masks", 0);
    try testing.expectEqual(@as(usize, 3), s.tab);
    try testing.expect(d.shows("NAMED MASKS") and d.shows("Sky") and d.shows("2 layers"));
    try testing.expect(d.shows("IN ONE LAYER ONLY") and d.shows("Exposure · C"));
    try testing.expect(!d.shows("Exposure · A"));

    // Unfolded: its users, and what can be done.
    try d.click("Sky", 0);
    try testing.expect(d.shows("USED BY") and d.shows("Exposure · A") and d.shows("Exposure · B"));
    try testing.expect(d.shows("Edit") and d.shows("Rename") and d.shows("Duplicate"));

    // Renamed: the layers follow, one entry.
    var before = try entries(tmp.dir);
    try d.click("Rename", 0);
    for (0..3) |_| try d.send(&.{key(.backspace, .{})});
    try d.send(&.{ typed("c"), typed("i"), typed("e"), typed("l"), typed("o"), key(.enter, .{}) });
    try testing.expect(doc.edit.findMask("cielo") != null and doc.edit.findMask("sky") == null);
    try testing.expectEqualStrings("cielo", sb.namedOnly(doc.edit.find(.exposure, "b").?.*).?);
    try testing.expectEqual(before + 1, try entries(tmp.dir));
    try testing.expect(d.shows("Cielo") and d.shows("USED BY"));

    // Duplicated: a copy used by no layer, unfolded.
    try d.click("Duplicate", 0);
    try testing.expect(doc.edit.findMask("cielo_2") != null);
    try testing.expect(d.shows("Cielo 2") and d.shows("not used"));
    try testing.expectEqualStrings("cielo_2", s.masks_open.?.slice());
    // Not used: Edit greyed; deleted at once.
    before = try entries(tmp.dir);
    const x = d.crossOf("Duplicate", 0) orelse return error.NoCross;
    try d.clickAt(x[0], x[1]);
    try testing.expectEqual(null, doc.edit.findMask("cielo_2"));
    try testing.expectEqual(before + 1, try entries(tmp.dir));

    // Used: asks first, Cancel keeps it; Delete leaves each layer a copy.
    try d.click("Cielo", 0);
    const x2 = d.crossOf("Duplicate", 0) orelse return error.NoCross;
    try d.clickAt(x2[0], x2[1]);
    try testing.expect(d.showsPart("Each of the 2 layers using it will keep a copy"));
    try d.click("Cancel", 0);
    try testing.expect(doc.edit.findMask("cielo") != null);
    try d.clickAt(x2[0], x2[1]);
    before = try entries(tmp.dir);
    try d.clickLast("Delete");
    try testing.expectEqual(null, doc.edit.findMask("cielo"));
    try testing.expectEqualStrings("cielo_2", sb.namedOnly(doc.edit.find(.exposure, "a").?.*).?);
    try testing.expectEqualStrings("cielo_3", sb.namedOnly(doc.edit.find(.exposure, "b").?.*).?);
    try testing.expectEqual(before + 1, try entries(tmp.dir));

    // Edit: back to the modules, the layer open, its panel beside.
    try d.click("Cielo 3", 0);
    try d.click("Edit", 0);
    try testing.expectEqual(@as(usize, 0), s.tab);
    try testing.expectEqualStrings("exposure:b", s.panel.?.slice());
    try testing.expect(s.opened(keyOf("exposure:b")));
    // A layer's own mask: a click goes to it, its panel open.
    try d.click("Masks", 0);
    try d.click("Exposure · C", 0);
    try testing.expectEqual(@as(usize, 0), s.tab);
    try testing.expectEqualStrings("exposure:c", s.panel.?.slice());
}

test "retouching: Q takes the tool up with its row open; the spots listed, one chosen from the list, its fill changed, taken away by its ×; one entry each" {
    const pipe = @import("bz_pipe");
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(1000, 1400, .one), .{}), .scene = .{ .doc = &doc, .strip = true } };
    defer d.ui.deinit();
    const nodes = [_]pipe.mask.Node{ .{ .at = .{ 0.6, 0.2 } }, .{ .at = .{ 0.7, 0.25 } }, .{ .at = .{ 0.65, 0.4 } } };
    try doc.setSpot(0, .{ .shape = .{ .circle = .{ .centre = .{ 0.3, 0.4 }, .radius = 0.01 } }, .source = .{ 0.05, 0 } });
    try doc.setSpot(1, .{ .shape = .{ .path = &nodes }, .source = .{ -0.1, 0 }, .mode = .clone });
    try d.run();
    const s = &d.scene.side;
    try testing.expect(!s.retouching);
    try d.send(&.{key(.q, .{})});
    try testing.expect(s.retouching);
    try testing.expect(s.opened(sb.Key.fromSlice("retouch")));
    try testing.expect(d.shows("Spot 1 · Circle · Heal") and d.shows("Spot 2 · Lasso · Clone"));
    // The strip over the photo: no spot chosen, the next one's fill.
    try testing.expect(d.shows("Click a spot or draw an outline"));
    const before = try entries(tmp.dir);

    // Chosen from the list: its controls, in the row and on the strip.
    try d.click("Spot 2 · Lasso · Clone", 0);
    try testing.expectEqual(@as(?usize, 1), s.spot);
    try testing.expect(d.shows("Spot 2"));
    try testing.expect(d.showsPart("Feather") and d.showsPart("Opacity"));
    // Its fill: Heal, one entry.
    try d.click("Heal", 0);
    try testing.expectEqual(pipe.retouch.Mode.heal, doc.edit.find(.retouch, "").?.spots[1].mode);
    try testing.expectEqual(before + 1, try entries(tmp.dir));

    // Delete takes the chosen one away; the first is left, none chosen.
    try d.send(&.{key(.delete, .{})});
    try testing.expectEqual(@as(usize, 1), doc.edit.find(.retouch, "").?.spots.len);
    try testing.expectEqual(null, s.spot);
    try testing.expectEqual(before + 2, try entries(tmp.dir));
    try testing.expect(!d.shows("Spot 2 · Lasso · Heal"));

    // Esc puts the tool away, Q again takes it up; the bar's Done too.
    try d.send(&.{key(.escape, .{})});
    try testing.expect(!s.retouching);
    try d.send(&.{key(.q, .{})});
    try testing.expect(s.retouching);
    try d.click("Done", 0);
    try testing.expect(!s.retouching);
}

test "the mask shown goes away when its layer closes, not when it was never open" {
    var s: sb.Sidebar = .{};
    const sky: sb.Key = .fromSlice("exposure:sky");
    // Shown on a layer never opened (M, `--mask`): stays.
    s.mask_key = sky;
    s.show_mask = true;
    s.followMaskLayer();
    s.followMaskLayer();
    try testing.expect(s.show_mask);
    // Its row opened, then folded.
    s.fold(sky, .toggle, false);
    s.followMaskLayer();
    try testing.expect(s.show_mask);
    s.fold(sky, .toggle, true);
    s.followMaskLayer();
    try testing.expect(!s.show_mask);
    // Its mask panel open, then shut.
    s.show_mask = true;
    s.openPanel(sky);
    s.followMaskLayer();
    try testing.expect(s.show_mask);
    s.openPanel(null);
    s.followMaskLayer();
    try testing.expect(!s.show_mask);
}

test "the Lens row's line counts a map of the falloff as vignetting" {
    const l: @import("bz_raw").SensorImage.Lens = .{ .distortion = .{ 0.01, 0, 0, 1 } };
    try testing.expectEqual(.lens_recorded_distortion, sb.lensRecorded(l, false));
    try testing.expectEqual(.lens_recorded_both, sb.lensRecorded(l, true));
    try testing.expectEqual(.lens_recorded_vignetting, sb.lensRecorded(.{}, true));
    try testing.expectEqual(.lens_recorded_none, sb.lensRecorded(.{}, false));
}

test "with animations: a module opened slides open and is brought to the top, ending as without them; a frame or few a step" {
    var ends: [2][3][2]f32 = undefined;
    for ([_]bool{ false, true }, &ends) |animate, *end| {
        var tmp = testing.tmpDir(.{});
        defer tmp.cleanup();
        var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
        defer doc.deinit();
        const regular: font.Font = try .init(font.plex.regular);
        const semibold: font.Font = try .init(font.plex.semibold);
        var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 600, .one), .{}), .scene = .{ .doc = &doc } };
        defer d.ui.deinit();
        d.ui.animate = animate;
        d.ui.turn();
        try d.run();
        // AgX, then White balance: the first folds while the other unfolds.
        for ([_]modules.Id{ .agx, .white_balance }) |id| {
            d.scene.side.fold(.of(.{ .name = "", .params = modules.defaults(id), .enabled = true }), .toggle, false);
            d.ui.requestFrame();
            var places: usize = 0;
            var last: f32 = -1;
            for (0..30) |_| {
                d.now += 10 * ms;
                d.ui.turn();
                var built: u32 = 0;
                while (d.ui.needsFrame(d.now)) : (built += 1) {
                    try testing.expect(built < 8);
                    try d.ui.begin(d.now);
                    try d.scene.build(&d.ui);
                    _ = try d.ui.end();
                }
                const y = d.at("White balance", 0).?[1];
                if (y != last) places += 1;
                last = y;
            }
            // On its way in steps, not at once.
            try testing.expect(!animate or places > 5);
        }
        end.* = .{ d.at("White balance", 0).?, d.at("DEVELOP", 0).?, d.at("ADJUSTMENTS", 0).? };
    }
    try testing.expectEqual(ends[0], ends[1]);
}

test "commands by name: a module of DEVELOP opened, a new layer added on the whole photo, a tool's with the tool on" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    const side = &d.scene.side;
    side.tab = 2;
    try d.run();
    try testing.expect(!side.keyLayer().groups and !side.keyLayer().renames);

    side.goTo(.white_balance);
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual(0, side.tab);
    try testing.expect(d.shows("Temperature"));
    try testing.expectEqual(null, side.goto);
    // A part of the Sensor row opens the row.
    side.goTo(.highlights);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(side.opened(sb.sensorKey()));

    const before = doc.edit.instances.items.len;
    side.addLayer(&doc, .colour_grading);
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual(before + 1, doc.edit.instances.items.len);
    try testing.expect(doc.edit.find(.colour_grading, "layer") != null);
    try testing.expectEqual(null, side.tool);
    try testing.expect(side.keyLayer().groups and side.keyLayer().renames);

    side.addLayer(&doc, .vignette);
    d.ui.requestFrame();
    try d.run();
    try testing.expect(doc.edit.find(.vignette, "layer") != null);
    try testing.expectEqual(modules.Id.vignette, side.toolModule(&doc).?);
}

test "history: the pointer resting on a change looks at it, from row to row sooner, no more once it leaves" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    try doc.change("exposure.ev", "0.5");
    try doc.change("exposure.ev", "1");
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1000, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try d.click("History", 0);
    const st = &d.scene.side.history;
    const half = d.at("+0.50 EV", 0).?;
    const start = d.at("Unedited", 0).?;
    try d.send(&.{motion(half[0], half[1] - 4)});
    try testing.expectEqual(null, st.peek);
    d.now += 200 * ms;
    try d.run();
    try testing.expectEqual(Document.Peek{ .step = 1 }, st.peek.?);
    try testing.expectEqual(2, doc.sidecar.active().inEffect());
    // The next row: the one before it stays till then.
    try d.send(&.{motion(start[0], start[1] - 4)});
    try testing.expectEqual(Document.Peek{ .step = 1 }, st.peek.?);
    d.now += 60 * ms;
    try d.run();
    try testing.expectEqual(Document.Peek{ .step = 0 }, st.peek.?);
    // Off the rows: at once.
    try d.send(&.{motion(600, 900)});
    try testing.expectEqual(null, st.peek);
}

/// The presets' button in the open row titled `title`: three lines, left of the ↺.
fn presetsAt(d: *const Driver, title: []const u8) ?[2]f32 {
    const r = d.resetOf(title) orelse return null;
    return .{ r.x - 28, r.y };
}

test "a person's presets: saved from a module's menu, applied, shown, renamed, deleted" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular = try font.Font.init(font.plex.regular);
    const semibold = try font.Font.init(font.plex.semibold);
    var own: own_presets.State = .{};
    defer own.deinit(testing.allocator);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc, .own = &own } };
    defer d.ui.deinit();
    try doc.change("agx.contrast", "20");
    try d.run();
    try d.click("AgX", 0);
    const at = presetsAt(&d, "AgX") orelse return error.NoButton;
    try d.clickAt(at[0], at[1]);
    try testing.expect(d.shows("Defaults") and d.shows("Save these values…"));

    // Saved under a name, nothing of the edit changed.
    const before = doc.sidecar.active().history.items.len;
    try d.click("Save these values…", 0);
    try testing.expect(d.shows("Save a preset: AgX"));
    try d.click("Save", 0);
    try testing.expect(d.showsPart("must be 1 to 32 characters"));
    try d.send(&.{ typed("Città al sole"), key(.enter, .{}) });
    try testing.expectEqual(null, own.naming);
    try testing.expectEqual(1, own.list.items.items.len);
    try testing.expectEqual(before, doc.sidecar.active().history.items.len);

    // Back to the defaults, then the preset: one entry each; the closed row says its name.
    try d.clickAt(at[0], at[1]);
    try d.click("Defaults", 0);
    try testing.expect(std.meta.eql(doc.edit.find(.agx, "").?.params, modules.defaults(.agx)));
    try d.clickAt(at[0], at[1]);
    try d.click("Città al sole", 0);
    try testing.expectEqual(20, doc.edit.find(.agx, "").?.params.agx.contrast);
    try testing.expectEqual(before + 2, doc.sidecar.active().history.items.len);
    try testing.expect(!d.shows("Città al sole"));
    try d.click("AgX", 0);
    try testing.expect(d.shows("Città al sole"));
    try d.click("History", 0);
    try testing.expect(d.showsPart("Preset: Citta al sole"));
    try d.click("Modules", 0);

    // The same name again: said, and replaced.
    try d.click("AgX", 0);
    try d.clickAt(at[0], at[1]);
    try d.click("Save these values…", 0);
    try testing.expect(d.shows("Replace"));
    try d.send(&.{key(.escape, .{})});
    try testing.expectEqual(null, own.naming);

    // A second one; a name taken is refused; deleted once asked.
    try own.list.apply(testing.allocator, .{ .put = .{ .title = edit.ModulePresets.Title.of("Other").?, .params = modules.defaults(.agx) } });
    try d.clickAt(at[0], at[1]);
    try d.click("Rename or delete…", 0);
    try d.click("Rename", 1);
    try d.send(&.{ typed("Città al sole"), key(.enter, .{}) });
    try testing.expect(d.showsPart("A preset with this name already exists"));
    try d.send(&.{ typed("Shade"), key(.enter, .{}) });
    try testing.expect(own.list.find(.agx, "Other") == null and own.list.find(.agx, "Shade") != null);
    const row = d.at("Rename", 0).?;
    try d.clickAt(row[0] + 74, row[1] - 4);
    try testing.expect(d.shows("Delete “Città al sole”?"));
    try d.click("Delete", 0);
    try testing.expectEqual(1, own.list.items.items.len);
    // The photo keeps its values.
    try testing.expectEqual(20, doc.edit.find(.agx, "").?.params.agx.contrast);
}

test "how the photo was taken stands under the scope on every tab" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular = try font.Font.init(font.plex.regular);
    const semibold = try font.Font.init(font.plex.semibold);
    var facts = try Facts.read(testing.allocator,
        \\{"camera":{"make":"OM Digital Solutions","model":"OM-1"},"lens":{"model":"OLYMPUS M.12-100mm F4.0"},
        \\"capture":{"exposure_time_s":{"numerator":1,"denominator":640},"iso":200}}
    );
    defer facts.deinit();
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try testing.expect(!d.shows("ISO 200"));
    d.scene.info.facts = &facts;
    d.ui.requestFrame();
    try d.run();
    for ([_][]const u8{ "Masks", "History", "Modules" }) |tab| {
        try d.click(tab, 0);
        try testing.expect(d.shows("ISO 200") and d.shows("1/640 s") and d.shows("OM-1 · OLYMPUS M.12-100mm F4.0"));
    }
}

test "a key and a click of the same frame are both done, the key first" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var doc = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer doc.deinit();
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(620, 1400, .one), .{}), .scene = .{ .doc = &doc } };
    defer d.ui.deinit();
    try d.run();
    try doc.change("exposure.ev", "1");
    try doc.change("exposure.ev", "2");
    d.scene.side.key_action = .undo;
    d.scene.side.action = .{ .pin = null };
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual(null, d.scene.side.key_action);
    try testing.expectEqual(null, d.scene.side.action);
    // The point pinned is the one undone to.
    try testing.expectEqual(1, doc.edit.find(.exposure, "").?.params.exposure.ev);
    try testing.expectEqual(1, doc.sidecar.active().snapshots.items.len);
}
