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

const ms = std.time.ns_per_ms;

const Scene = struct {
    doc: *Document,
    side: sb.Sidebar = .{},
    canvas: bz_ui.canvas.Canvas = .{},
    histogram: sb.Histogram = @splat(@splat(1)),

    fn build(s: *Scene, ui: *Ui) !void {
        s.side.held = false;
        try ui.open(.none, .{ .width = .px(320), .height = .fill, .direction = .column });
        try sb.sidebar(ui, ui.id(@src()), &s.side, s.doc, &s.canvas, &s.histogram);
        try s.side.apply(s.doc);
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

    /// A click on the `nth` text `s`.
    fn click(d: *Driver, s: []const u8, nth: usize) !void {
        const p = d.at(s, nth) orelse return error.NotShown;
        try d.clickAt(p[0] + 4, p[1] - 4);
    }

    fn clickAt(d: *Driver, x: f32, y: f32) !void {
        try d.send(&.{ motion(x, y), button(x, y, true), button(x, y, false) });
        // Past a double click.
        d.now += 500 * ms;
    }
};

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

test "the modules by section, made from their declarations; each change in the sidecar" {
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

    // Sections in order, modules closed (the edit has none); the demosaic, with nothing to
    // set, is not listed.
    for ([_][]const u8{ "Modules", "History", "Base", "Tone", "Highlights", "Capture sharpening", "White balance", "Exposure", "AgX" }) |s| {
        try testing.expect(d.shows(s));
    }
    try testing.expect(!d.shows("Demosaic"));
    try testing.expect(d.at("Base", 0).?[1] < d.at("Highlights", 0).?[1]);
    try testing.expect(d.at("Exposure", 0).?[1] < d.at("Tone", 0).?[1]);
    // In the order the picture goes through them, said once on top.
    try testing.expect(d.shows("Applied in this order, top to bottom."));
    try testing.expect(d.at("White balance", 0).?[1] < d.at("Capture sharpening", 0).?[1]);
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

    // Its switch, at the right of its header: off, recorded at once.
    const header = d.at("Exposure", 0).?;
    try d.clickAt(320 - 25, header[1] - 4);
    try testing.expectEqualStrings("exposure.enabled=false", try lastEntry(tmp.dir, &buf));
    try testing.expect(!doc.edit.find(.exposure, "").?.enabled);

    // An enum of two: side by side. Highlights is always on: no switch in its header.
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

    // The history's tab: later.
    try d.click("History", 0);
    try testing.expect(d.shows("The history comes in a later version."));
    try testing.expect(!d.shows("White balance"));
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

test "the modules in the order the picture goes through them" {
    const order = [_]modules.Id{ .highlights, .demosaic, .white_balance, .capture_sharpening, .exposure, .agx };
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
