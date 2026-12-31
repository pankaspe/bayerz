const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const Ui = @import("../Ui.zig");
const cv = @import("../canvas.zig");
const icons = @import("../icons.zig");
const w = @import("../widgets.zig");
const View = cv.View;

const ms = std.time.ns_per_ms;

test "fitted: the whole picture, centred, never enlarged; developed pixel for pixel" {
    const v: View = .{ .width = 6000, .height = 4000 };
    try testing.expectApproxEqAbs(@as(f64, 1.0 / 6.0), v.fitScale(1000, 800), 1e-12);
    const o = v.origin(1000, 800);
    try testing.expectEqual(@as(f64, 0), o[0]);
    try testing.expectEqual(@as(f64, 67), o[1]);
    const want = v.wanted(1000, 800).?;
    try testing.expectEqual(cv.Region{ .x = 0, .y = 0, .width = 6000, .height = 4000 }, want.region);
    try testing.expectEqual(@as(u32, 1000), want.width);
    try testing.expectEqual(@as(u32, 667), want.height);
    // Drawn where it was developed for: the box is the develop's size.
    const placed = v.place(1000, 800, want).?;
    try testing.expectEqual(cv.Placed{ .part_x = 0, .part_y = 0, .part_width = 1000, .part_height = 667, .x = 0, .y = 67, .width = 1000, .height = 667 }, placed);

    const small: View = .{ .width = 400, .height = 300 };
    try testing.expectEqual(@as(f64, 1), small.fitScale(1000, 800));
    try testing.expectEqual([2]f64{ 300, 250 }, small.origin(1000, 800));
    try testing.expectEqual(@as(u32, 400), small.wanted(1000, 800).?.width);
    // Nothing to show.
    try testing.expectEqual(null, (View{}).wanted(1000, 800));
    try testing.expectEqual(null, v.wanted(0, 800));
}

test "zoom keeps the point under the pointer, stays over the picture, fits at or under the fit" {
    var v: View = .{ .width = 6000, .height = 4000 };
    // The picture's point under (250, 400): x = 1500, y = (400 − 67) × 6 = 1998.
    v.zoomTo(1000, 800, 1, .{ 250, 400 });
    try testing.expectEqual(@as(?f64, 1), v.zoom);
    const o = v.origin(1000, 800);
    try testing.expectApproxEqAbs(@as(f64, 1500), 250 - o[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 1998), 400 - o[1], 1e-9);
    // Panned past a corner: held when the picture's edge reaches the viewport's centre.
    v.zoomTo(1000, 800, 1, .{ 0, 0 });
    v.pan(1000, 800, 1e6, 1e6);
    try testing.expectEqual([2]f64{ 500, 400 }, v.origin(1000, 800));
    v.pan(1000, 800, -1e6, -1e6);
    try testing.expectEqual([2]f64{ -5500, -3600 }, v.origin(1000, 800));
    try testing.expect(v.pannable(1000, 800));
    // At most `max_zoom`; crossing the fitting scale, fitted.
    v.zoomTo(1000, 800, 1000, .{ 500, 400 });
    try testing.expectEqual(@as(?f64, cv.max_zoom), v.zoom);
    v.zoomTo(1000, 800, 0.1, .{ 500, 400 });
    try testing.expectEqual(null, v.zoom);
    // From Fit on down to a quarter of the fitting scale (1/6 here), centred, not panned.
    v.zoomTo(1000, 800, 0.1, .{ 100, 100 });
    try testing.expectEqual(@as(?f64, 0.1), v.zoom);
    try testing.expectEqual([2]f64{ 200, 200 }, v.origin(1000, 800));
    try testing.expect(!v.pannable(1000, 800));
    v.pan(1000, 800, 300, 300);
    try testing.expectEqual([2]f64{ 200, 200 }, v.origin(1000, 800));
    v.zoomTo(1000, 800, 0.001, .{ 500, 400 });
    try testing.expectApproxEqAbs(@as(f64, 1.0 / 24.0), v.zoom.?, 1e-12);
    // Developed whole at the size it takes.
    try testing.expectEqual(@as(u32, 250), v.wanted(1000, 800).?.width);
    // Back up across the fitting scale: fitted.
    v.zoomTo(1000, 800, 1, .{ 500, 400 });
    try testing.expectEqual(null, v.zoom);
    // Not finite: nothing changes.
    v.zoomTo(1000, 800, std.math.nan(f64), .{ 500, 400 });
    v.pan(1000, 800, std.math.inf(f64), 0);
    try testing.expectEqual(null, v.zoom);

    // A picture narrower than the viewport stays centred across.
    var tall: View = .{ .width = 400, .height = 6000 };
    tall.zoomTo(1000, 800, 1, .{ 100, 100 });
    try testing.expectEqual(@as(f64, 300), tall.origin(1000, 800)[0]);
}

test "steps of the keys" {
    const v: View = .{ .width = 6000, .height = 4000 };
    try testing.expectEqual(@as(f64, 0.25), v.step(1000, 800, 1));
    try testing.expectEqual(@as(f64, 1.0 / 8.0), v.step(1000, 800, -1));
    var z = v;
    z.zoom = 1;
    try testing.expectEqual(@as(f64, 2), z.step(1000, 800, 1));
    try testing.expectEqual(@as(f64, 2.0 / 3.0), z.step(1000, 800, -1));
    z.zoom = cv.max_zoom;
    try testing.expectEqual(@as(f64, cv.max_zoom), z.step(1000, 800, 1));
    z.zoom = 1.0 / 16.0;
    try testing.expectEqual(@as(f64, 0), z.step(1000, 800, -1));
}

test "zoomed: the visible part, at 100 % its own size, past it not enlarged; an older develop placed where its part now is" {
    var v: View = .{ .width = 6000, .height = 4000 };
    v.zoomTo(1000, 800, 1, .{ 500, 400 });
    const a = v.wanted(1000, 800).?;
    try testing.expectEqual(@as(u32, 1000), a.region.width);
    try testing.expectEqual(@as(u32, 800), a.region.height);
    try testing.expectEqual(a.region.width, a.width);
    v.zoomTo(1000, 800, 2, .{ 500, 400 });
    const b = v.wanted(1000, 800).?;
    try testing.expectEqual(@as(u32, 500), b.region.width);
    try testing.expectEqual(@as(u32, 500), b.width);
    // Drawn doubled, filling the viewport.
    const placed = v.place(1000, 800, b).?;
    try testing.expectEqual(@as(u32, 1000), placed.width);
    try testing.expectEqual(@as(u32, 500), placed.part_width);
    // Panned by 101 viewport pixels: the old develop moves with the picture, and its part
    // now off the viewport is not drawn.
    v.pan(1000, 800, -101, 0);
    const moved = v.place(1000, 800, b).?;
    try testing.expectEqual(@as(u32, 50), moved.part_x);
    try testing.expectEqual(@as(i32, -1), moved.x);
    // The preview is drawn enlarged under it.
    const preview = v.previewWanted(1000, 800).?;
    const pp = v.place(1000, 800, preview).?;
    try testing.expect(pp.part_width < preview.width);
    try testing.expect(pp.width >= 1000);
    // At 50 %: a quarter of the region's pixels, drawn pixel for pixel.
    v.zoom = 0.5;
    v.clamp(1000, 800);
    const half = v.wanted(1000, 800).?;
    // Whole pixels around what shows: one more where the edge falls inside a pixel.
    try testing.expect(half.region.width == 2000 or half.region.width == 2001);
    try testing.expect(half.width == 1000 or half.width == 1001);
    const hp = v.place(1000, 800, half).?;
    try testing.expectEqual(hp.width, hp.part_width);
}

// The widget, driven by events.

const Fonts = struct {
    regular: font.Font,
    semibold: font.Font,
};

const Scene = struct {
    c: cv.Canvas = .{},
    id: Ui.Id = .none,
    caption: []const u8 = "",
    /// The last pin pressed.
    pinned: ?usize = null,
    /// What the spots' presses, drags and wheel did, in turn; a line drawn's nodes.
    spot_events: [8]cv.SpotEvent = undefined,
    spot_count: usize = 0,
    drawn: [cv.max_path_nodes]@import("../path.zig").Node = undefined,
    drawn_len: usize = 0,

    fn build(s: *Scene, ui: *Ui) !void {
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        s.id = ui.id(@src());
        try cv.canvas(ui, s.id, &s.c);
        if (s.c.pin_pressed) |i| s.pinned = i;
        if (s.c.spot_event) |e| {
            if (s.spot_count < s.spot_events.len) s.spot_events[s.spot_count] = e;
            s.spot_count += 1;
            if (e == .drawn) {
                s.drawn_len = s.c.drawnNodes(ui.geometry.scale.factor(), &s.drawn).len;
                s.c.trail_len = 0;
            }
            s.c.spot_event = null;
        }
        _ = try cv.bar(ui, ui.id(@src()), &s.c, s.caption, &.{}, null);
        ui.close();
    }
};

const Driver = struct {
    ui: Ui,
    scene: Scene = .{},
    now: u64 = 0,
    /// The pointer's shape the last frame asked for.
    cursor: platform.Cursor = .default,
    /// Frames made so far.
    made: u32 = 0,

    fn run(d: *Driver) !void {
        var n: u32 = 0;
        while (d.ui.needsFrame(d.now)) : (n += 1) {
            if (n > 16) return error.NeverSettles;
            try d.ui.begin(d.now);
            try d.scene.build(&d.ui);
            d.cursor = (try d.ui.end()).cursor;
            d.made += 1;
        }
    }

    fn send(d: *Driver, kinds: []const platform.event.Kind) !void {
        for (kinds) |k| {
            d.now += 10 * ms;
            try d.ui.feed(&.{.{ .time = d.now, .kind = k }});
            try d.run();
        }
    }

    /// Stand-ins for the picture: rects of the panel's grey as wide as the fitted picture.
    fn frames(d: *const Driver) u32 {
        var n: u32 = 0;
        for (d.ui.packet()) |c| if (c == .rect and c.rect.color == d.ui.theme.panel and c.rect.area.x1 - c.rect.area.x0 == 1000) {
            n += 1;
        };
        return n;
    }

    fn photos(d: *const Driver) u32 {
        var n: u32 = 0;
        for (d.ui.packet()) |c| n += @intFromBool(c == .photo);
        return n;
    }
};

fn motion(x: f32, y: f32) platform.event.Kind {
    return .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } };
}

fn button(x: f32, y: f32, pressed: bool) platform.event.Kind {
    return .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = pressed } };
}

fn key(k: platform.Key, action: platform.event.KeyAction, mods: platform.Modifiers) platform.event.Kind {
    return .{ .key = .{ .key = k, .action = action, .mods = mods } };
}

test "the canvas: drawn layers, drag pans, the wheel zooms at the pointer, a double click toggles, the keys" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    // 500 × 430 logical at scale 2: the canvas is 1000 × 800 physical above the 30 px bar.
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .integer(2)), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(6000, 4000);
    try d.run();
    const c = &d.scene.c;
    try testing.expectEqual([2]u32{ 1000, 800 }, c.viewport);
    // Nothing developed yet: no photo drawn, the preview wanted, no sharp view; the
    // picture's frame stands in its place, in the panel's grey.
    try testing.expectEqual(@as(u32, 0), d.photos());
    try testing.expectEqual(@as(u32, 1), d.frames());
    const preview = c.previewWant().?;
    try testing.expectEqual(@as(u32, 1000), preview.width);
    try testing.expectEqual(null, c.sharpWant());
    c.after.preview = .{ .offset = 0, .want = preview, .stamp = 1 };
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual(@as(u32, 1), d.photos());
    try testing.expectEqual(@as(u32, 0), d.frames());

    // A double click: 100 % around it; the sharp view now wanted.
    try d.send(&.{ motion(125, 200), button(125, 200, true), button(125, 200, false), button(125, 200, true), button(125, 200, false) });
    try testing.expectEqual(@as(?f64, 1), c.view.zoom);
    const sharp = c.sharpWant().?;
    try testing.expectEqual(@as(u32, 1000), sharp.width);
    try testing.expect(!c.dragging);
    // A drag pans; a develop waits while it lasts.
    const before = c.view.cx;
    try d.send(&.{ button(200, 200, true), motion(180, 200) });
    try testing.expect(c.dragging);
    try testing.expect(!c.settled(d.now));
    try d.send(&.{button(180, 200, false)});
    try testing.expect(c.settled(d.now));
    try testing.expectApproxEqAbs(before + 40, c.view.cx, 1e-9);
    // The wheel: a notch towards the user zooms out by `wheel_factor`, and waits to settle.
    try d.send(&.{.{ .scroll = .{ .pos = .{ .x = 250, .y = 200 }, .delta = .{ .x = 0, .y = 15 }, .steps = .{ .x = 0, .y = 1 }, .source = .wheel } }});
    try testing.expectApproxEqAbs(@as(f64, 1.0 / cv.wheel_factor), c.view.zoom.?, 1e-9);
    try testing.expect(!c.settled(d.now));
    try testing.expect(c.settled(d.now + cv.settle_ns));

    // Keys: Z fits, Ctrl+= a step up, J the highlights, Shift+J the shadows, Y the split.
    try d.send(&.{key(.z, .press, .{})});
    try testing.expectEqual(null, c.view.zoom);
    try d.send(&.{key(.equal, .press, .{ .ctrl = true })});
    try testing.expectEqual(@as(?f64, 0.25), c.view.zoom);
    try d.send(&.{ key(.j, .press, .{}), key(.y, .press, .{}) });
    try testing.expect(c.highlights and !c.shadows and c.compare == .vertical);
    try d.send(&.{ key(.j, .press, .{ .shift = true }), key(.j, .press, .{}) });
    try testing.expect(!c.highlights and c.shadows);
    try testing.expect(c.needsBefore());
    // \ tapped toggles "before"; held, it comes back on release.
    try d.send(&.{ key(.backslash, .press, .{}), key(.backslash, .release, .{}) });
    try testing.expect(c.show_before);
    try d.send(&.{ key(.backslash, .press, .{}), key(.backslash, .release, .{}) });
    try testing.expect(!c.show_before);
    try d.send(&.{key(.backslash, .press, .{})});
    try testing.expect(c.show_before);
    d.now += cv.hold_ns;
    try d.send(&.{key(.backslash, .release, .{})});
    try testing.expect(!c.show_before);

    // The split line dragged (at 250 logical: half of 500), not the picture.
    try d.send(&.{ motion(250, 100), button(250, 100, true), motion(375, 100), button(375, 100, false) });
    try testing.expectApproxEqAbs(@as(f32, 0.75), c.split_at, 1e-6);
    // Split: the preview drawn on both sides (no "before" developed yet: only the edit's).
    try testing.expectEqual(@as(u32, 1), d.photos());

    // The bar's zoom: a click fits, another shows 100 %.
    try d.send(&.{ motion(30, 415), button(30, 415, true), button(30, 415, false) });
    try testing.expectEqual(null, c.view.zoom);
    d.now += 500 * ms;
    try d.send(&.{ button(30, 415, true), button(30, 415, false) });
    try testing.expectEqual(@as(?f64, 1), c.view.zoom);
}

test "each clipped share shows with its switch" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(600, 400);
    d.scene.c.shares = .{ .highlights = 0.0123, .shadows = 0.5 };
    try d.run();
    try testing.expect(!shows(&d.ui, "Highlights 1.23 %"));
    try d.send(&.{key(.j, .press, .{})});
    try testing.expect(shows(&d.ui, "Highlights 1.23 %"));
    try testing.expect(!shows(&d.ui, "Shadows 50.00 %"));
    // Only the shadows: the photo's marks follow.
    try d.send(&.{ key(.j, .press, .{}), key(.j, .press, .{ .shift = true }) });
    try testing.expect(!shows(&d.ui, "Highlights 1.23 %"));
    try testing.expect(shows(&d.ui, "Shadows 50.00 %"));
    d.scene.c.after.preview = .{ .offset = 0, .want = d.scene.c.previewWant().?, .stamp = 1 };
    d.ui.requestFrame();
    try d.run();
    var seen = false;
    for (d.ui.packet()) |c| if (c == .photo) {
        try testing.expect(!c.photo.highlights and c.photo.shadows);
        seen = true;
    };
    try testing.expect(seen);
    // A new photo keeps the clipping switches, and nothing else.
    d.scene.c.compare = .side_by_side;
    d.scene.c.reset(10, 10);
    try testing.expect(!d.scene.c.highlights and d.scene.c.shadows and d.scene.c.compare == .off);
}

test "the bar's caption: in the middle of the room the zoom and the switches leave" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(900, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(600, 400);
    d.scene.caption = "OM-1 · 80 mm · f/5.6 · 1/640 s · ISO 200";
    try d.run();
    var zoom_end: ?f32 = null;
    var caption: ?Ui.Rect = null;
    for (d.ui.packet()) |c| switch (c) {
        .text => |t| {
            if (std.mem.startsWith(u8, t.s, "Fit")) zoom_end = t.x + d.ui.measure(t.s, .{ .size = d.ui.theme.small_size }).x;
            if (std.mem.eql(u8, t.s, d.scene.caption)) caption = .{ .x = t.x, .y = t.y, .w = d.ui.measure(t.s, .{ .size = d.ui.theme.small_size }).x, .h = 0 };
        },
        else => {},
    };
    const cap = caption orelse return error.NotShown;
    try testing.expect(cap.x > zoom_end.?);
    // Room left on either side: the switches take the right, so it sits left of the bar's middle.
    try testing.expect(cap.x + cap.w < 900 - 100 and cap.x > 150);
    // None: nothing drawn for it.
    d.scene.caption = "";
    d.ui.requestFrame();
    try d.run();
    try testing.expect(!shows(&d.ui, "OM-1 · 80 mm · f/5.6 · 1/640 s · ISO 200"));
}

test "a narrow bar: the caption and the shares give way, every switch stays in the window" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    for ([_]u32{ 900, 500, 330 }) |width| {
        var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(width, 600, .one), .{}) };
        defer d.ui.deinit();
        d.scene.caption = "OM-1 · OLYMPUS M.12-100mm F4.0 · 100 mm · f/6.3 · 1/30 s · ISO 200";
        d.scene.c.highlights = true;
        d.scene.c.shadows = true;
        d.scene.c.shares = .{ .highlights = 0.1, .shadows = 0.2 };
        try d.run();
        var it = d.ui.rects.iterator();
        while (it.next()) |r| try testing.expect(r.value_ptr.x + r.value_ptr.w <= @as(f32, @floatFromInt(width)) + 0.01);
    }
}

fn shows(ui: *const Ui, s: []const u8) bool {
    for (ui.packet()) |c| switch (c) {
        .text => |t| if (std.mem.eql(u8, t.s, s)) return true,
        else => {},
    };
    return false;
}

test "the bar: a sun and a moon for the clipping switches, each naming itself and its key; stripes reach the photo" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(600, 400);
    try d.run();
    var shapes = [2]bool{ false, false };
    for (d.ui.packet()) |c| if (c == .shape) {
        if (c.shape.shape.id == icons.sun.id) shapes[0] = true;
        if (c.shape.shape.id == icons.moon.id) shapes[1] = true;
    };
    try testing.expect(shapes[0] and shapes[1]);
    // The switches from the right: assessment, before and after, before, shadows, highlights, 30 wide
    // with 2 between.
    const tips = [_]struct { x: f32, s: []const u8 }{
        .{ .x = 351, .s = "Clipped highlights · J" },
        .{ .x = 383, .s = "Clipped shadows · Shift+J" },
        .{ .x = 415, .s = "Before the edit · \\" },
        .{ .x = 447, .s = "Before and after · Y" },
        .{ .x = 479, .s = "Colour assessment: shows the photo in a white frame on 18 % grey · A" },
        .{ .x = 30, .s = "Fit to window or 100 % · Z" },
    };
    for (tips) |tip| {
        try d.send(&.{motion(tip.x, 415)});
        d.now += w.tooltip_delay_ns;
        try d.run();
        try testing.expect(shows(&d.ui, tip.s));
    }
    // A click on the sun: the highlights on.
    try d.send(&.{ motion(351, 415), button(351, 415, true), button(351, 415, false) });
    try testing.expect(d.scene.c.highlights);
    d.scene.c.stripes = true;
    d.scene.c.after.preview = .{ .offset = 0, .want = d.scene.c.previewWant().?, .stamp = 1 };
    d.ui.requestFrame();
    try d.run();
    var striped = false;
    for (d.ui.packet()) |c| if (c == .photo) {
        striped = c.photo.stripes and c.photo.highlights;
    };
    try testing.expect(striped);
    // A new photo keeps the setting.
    d.scene.c.reset(10, 10);
    try testing.expect(d.scene.c.stripes);
}

test "picking: a click marks a point, a drag an area (shown as it goes), Esc gives up; nothing pans" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    // Fitted at half its size, the picture fills the 500 × 400 canvas from its corner.
    d.scene.c.reset(1000, 800);
    try d.run();
    const c = &d.scene.c;
    c.picking = true;
    try d.send(&.{ motion(100, 100), button(100, 100, true), button(100, 100, false) });
    try testing.expect(!c.picking);
    const point = c.picked.?.point;
    try testing.expectApproxEqAbs(@as(f64, 0.2), point[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.25), point[1], 1e-9);
    try testing.expectEqual(null, c.view.zoom);

    // Zoomed, a drag marks an area and leaves the view where it is.
    c.picked = null;
    c.view.zoomTo(500, 400, 1, .{ 0, 0 });
    const cx = c.view.cx;
    c.picking = true;
    d.now += 500 * ms;
    try d.send(&.{ motion(50, 40), button(50, 40, true), motion(150, 140), motion(250, 240) });
    var outlined = false;
    for (d.ui.packet()) |p| if (p == .rect and p.rect.color == 0xffffffff and p.rect.border == 1) {
        outlined = true;
    };
    try testing.expect(outlined);
    try d.send(&.{button(250, 240, false)});
    try testing.expectEqual(cx, c.view.cx);
    const area = c.picked.?.area;
    // At 100 % from the corner: pixels 50…250 of 1000 across, 40…240 of 800 down.
    try testing.expectApproxEqAbs(@as(f64, 0.05), area[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.05), area[1], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.2), area[2], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.25), area[3], 1e-9);

    // Esc gives up; the key is not the canvas's otherwise.
    c.picked = null;
    c.picking = true;
    try d.send(&.{key(.escape, .press, .{})});
    try testing.expect(!c.picking);
    try testing.expectEqual(null, c.picked);
}

fn rects(ui: *const Ui, color: u32) u32 {
    var n: u32 = 0;
    for (ui.packet()) |c| n += @intFromBool(c == .rect and c.rect.color == color);
    return n;
}

test "the margin: the photo fitted inside it, zoomed still within it; the pointer maps through it" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    // A 500 × 400 canvas, margin 24: a 452 × 352 viewport from (24, 24).
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(904, 704);
    d.scene.c.margin = 24;
    d.ui.requestFrame();
    try d.run();
    const c = &d.scene.c;
    try testing.expectEqual([2]u32{ 452, 352 }, c.viewport);
    try testing.expectEqual(@as(f32, 24), c.inset);
    try testing.expectApproxEqAbs(@as(f64, 50), c.zoomPercent(), 1e-9);
    // Fitted: the photo's frame sits at the margin.
    var seen = false;
    for (d.ui.packet()) |p| if (p == .rect and p.rect.color == d.ui.theme.panel and p.rect.area.x0 == 24 and p.rect.area.y0 == 24) {
        seen = true;
    };
    try testing.expect(seen);
    // A double click on the photo's top-left corner (at the margin): 100 % with that corner
    // kept, the view clipped to the viewport.
    try d.send(&.{ motion(24, 24), button(24, 24, true), button(24, 24, false), button(24, 24, true), button(24, 24, false) });
    try testing.expectEqual(@as(?f64, 1), c.view.zoom);
    const want = c.sharpWant().?;
    try testing.expectEqual(cv.Region{ .x = 0, .y = 0, .width = 452, .height = 352 }, want.region);
    // The margin is clamped so a pixel of photo stays.
    c.margin = 1000;
    d.ui.requestFrame();
    try d.run();
    try testing.expect(c.viewport[0] >= 1 and c.viewport[1] >= 1);
    // Picking maps through the margin: fitted, the viewport's corner is the picture's.
    c.margin = 24;
    c.view.zoom = null;
    c.picking = true;
    d.ui.requestFrame();
    try d.run();
    try d.send(&.{ motion(24, 24), button(24, 24, true), button(24, 24, false) });
    try testing.expectEqual(cv.Pick{ .point = .{ 0, 0 } }, c.picked.?);
    c.picked = null;
    c.picking = true;
    try d.send(&.{ motion(250, 200), button(250, 200, true), button(250, 200, false) });
    try testing.expectEqual(cv.Pick{ .point = .{ 0.5, 0.5 } }, c.picked.?);
}

test "room around the photo: a path drawn and seen in the margin; Ctrl+- past Fit down to a quarter of it, Ctrl+0 back" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    // A 500 × 400 canvas, margin 24: a 452 × 352 viewport from (24, 24), the photo at 50 %.
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(904, 704);
    d.scene.c.margin = 24;
    const c = &d.scene.c;
    c.guide = .{ .path = .{ .drawing = true } };
    try d.run();
    // A click in the margin, off the photo: a node outside the picture.
    try d.send(&.{ motion(10, 10), button(10, 10, true), button(10, 10, false) });
    const g = c.guide.?.path;
    try testing.expectEqual(@as(u8, 1), g.len);
    try testing.expectApproxEqAbs(@as(f64, -28.0 / 904.0), g.nodes[0].at[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, -28.0 / 704.0), g.nodes[0].at[1], 1e-9);
    // Its square drawn there, within every clip around it (not cut at the viewport).
    var clips: [16]@import("../draw.zig").Box = undefined;
    var depth: usize = 0;
    var seen = false;
    for (d.ui.packet()) |q| switch (q) {
        .push_clip => |bx| {
            clips[depth] = bx;
            depth += 1;
        },
        .pop_clip => depth -= 1,
        .rect => |r| if (r.color == 0xf0ffffff and r.area.x0 == 6 and r.area.y0 == 6) {
            for (clips[0..depth]) |bx| try testing.expect(bx.x0 <= 6 and bx.y0 <= 6);
            seen = true;
        },
        else => {},
    };
    try testing.expect(seen);

    // Ctrl+- from Fit: the steps under it, then held at a quarter of the fitting scale.
    c.guide = null;
    d.ui.requestFrame();
    try d.run();
    try d.send(&.{key(.minus, .press, .{ .ctrl = true })});
    try testing.expectEqual(@as(?f64, 1.0 / 3.0), c.view.zoom);
    try d.send(&.{ key(.minus, .press, .{ .ctrl = true }), key(.minus, .press, .{ .ctrl = true }), key(.minus, .press, .{ .ctrl = true }) });
    try testing.expectEqual(@as(?f64, 0.125), c.view.zoom);
    try testing.expectApproxEqAbs(@as(f64, 12.5), c.zoomPercent(), 1e-9);
    // Not pannable: no hand over it.
    try d.send(&.{motion(250, 200)});
    try testing.expectEqual(platform.Cursor.default, d.cursor);
    try d.send(&.{key(.@"0", .press, .{ .ctrl = true })});
    try testing.expectEqual(null, c.view.zoom);
}

test "colour assessment: A or the button, 18 % grey behind a white frame round the photo, the frame a share of the shorter side" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(800, 400);
    d.scene.c.margin = 20;
    d.scene.c.frame = 0.1;
    try d.run();
    const c = &d.scene.c;
    try testing.expectEqual(@as(u32, 0), rects(&d.ui, 0xffffffff));
    try d.send(&.{key(.a, .press, .{})});
    try testing.expect(c.assess);
    // 400 - 2·20 = 360 shorter side: a frame of 36; the viewport 500 - 2·56 by 400 - 2·56.
    try testing.expectEqual([2]u32{ 388, 288 }, c.viewport);
    try testing.expectEqual(@as(f32, 56), c.inset);
    // The canvas in the grey, whatever the backdrop; the frame white round the fitted photo
    // (388 × 194, centred), 36 wide.
    var grey = false;
    var frame: ?Ui.Rect = null;
    for (d.ui.packet()) |p| if (p == .rect) {
        if (p.rect.color == cv.assess_grey) grey = true;
        if (p.rect.color == 0xffffffff) frame = .{ .x = p.rect.area.x0, .y = p.rect.area.y0, .w = p.rect.area.x1 - p.rect.area.x0, .h = p.rect.area.y1 - p.rect.area.y0 };
    };
    try testing.expect(grey);
    try testing.expectEqual(Ui.Rect{ .x = 20, .y = 67, .w = 460, .h = 266 }, frame.?);
    // The button turns it off; A again on.
    try d.send(&.{ motion(479, 415), button(479, 415, true), button(479, 415, false) });
    try testing.expect(!c.assess);
    try testing.expectEqual(@as(u32, 0), rects(&d.ui, 0xffffffff));
    // A new photo keeps it, and the margin, frame and backdrop.
    c.assess = true;
    c.backdrop = .black;
    c.reset(10, 10);
    try testing.expect(c.assess and c.margin == 20 and c.frame == 0.1 and c.backdrop == .black);
}

test "the backdrop: the theme's, 18 % grey, black or white behind the photo" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(800, 400);
    for ([_]cv.Backdrop{ .theme, .grey, .black, .white }) |b| {
        d.scene.c.backdrop = b;
        d.ui.requestFrame();
        try d.run();
        try testing.expect(rects(&d.ui, b.color(d.ui.theme.workspace)) >= 1);
    }
    try testing.expectEqual(cv.assess_grey, cv.Backdrop.grey.color(0));
}

test "before and after: Y goes through a line down, a line across, two photos, off (Shift+Y back); so does the bar's button" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(1000, 800);
    try d.run();
    const c = &d.scene.c;
    try testing.expect(!c.needsBefore());
    const order = [_]cv.Compare{ .vertical, .horizontal, .side_by_side, .off };
    for (order) |m| {
        try d.send(&.{key(.y, .press, .{})});
        try testing.expectEqual(m, c.compare);
        try testing.expectEqual(m != .off, c.needsBefore());
    }
    try d.send(&.{key(.y, .press, .{ .shift = true })});
    try testing.expectEqual(cv.Compare.side_by_side, c.compare);
    try d.send(&.{key(.y, .press, .{ .shift = true })});
    try testing.expectEqual(cv.Compare.horizontal, c.compare);

    // Across: the line is caught and dragged up and down (at 200 of the 400 high canvas).
    try d.send(&.{ motion(100, 200), button(100, 200, true), motion(100, 300), button(100, 300, false) });
    try testing.expectApproxEqAbs(@as(f32, 0.75), c.split_at, 1e-6);
    try testing.expectEqual(null, c.view.zoom);

    // The bar's button: each click the next way, its tooltip the way shown.
    const tips = [_]struct { m: cv.Compare, s: []const u8 }{
        .{ .m = .side_by_side, .s = "Before and after: two photos · Y" },
        .{ .m = .off, .s = "Before and after · Y" },
        .{ .m = .vertical, .s = "Before and after: split left and right · Y" },
        .{ .m = .horizontal, .s = "Before and after: split top and bottom · Y" },
    };
    for (tips) |t| {
        d.now += 500 * ms;
        try d.send(&.{ motion(447, 415), button(447, 415, true), button(447, 415, false) });
        try testing.expectEqual(t.m, c.compare);
        // A click hides the tooltip: away and back.
        try d.send(&.{ motion(300, 415), motion(447, 415) });
        d.now += w.tooltip_delay_ns;
        try d.run();
        try testing.expect(shows(&d.ui, t.s));
    }
}

test "two photos: one above the other when landscape, side by side when portrait; same view, the pointer in either" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    const c = &d.scene.c;
    c.reset(1000, 600);
    c.compare = .side_by_side;
    d.ui.requestFrame();
    try d.run();
    // A 500 × 400 canvas: two of 500 × 196 with 8 between.
    try testing.expect(c.stacked());
    try testing.expectEqual([2]u32{ 500, 196 }, c.viewport);
    const area: Ui.Rect = .{ .x = 0, .y = 0, .w = 500, .h = 400 };
    const two = c.panes(area);
    try testing.expectEqual(@as(f32, 204), two[1].y);
    try testing.expectEqual(two[1], c.paneAt(area, 10, 390));
    try testing.expectEqual(two[0], c.paneAt(area, 10, 199));
    // Both developed: the before in the first, the edit in the second, at the same place
    // in each.
    const preview = c.previewWant().?;
    c.before.preview = .{ .offset = 0, .want = preview, .stamp = 1 };
    c.after.preview = .{ .offset = 100, .want = preview, .stamp = 2 };
    d.ui.requestFrame();
    try d.run();
    var ys: [2]i32 = .{ -1, -1 };
    var xs: [2]i32 = .{ -1, -1 };
    for (d.ui.packet()) |p| if (p == .photo) {
        const i: usize = if (p.photo.offset == 0) 0 else 1;
        ys[i] = p.photo.y;
        xs[i] = p.photo.x;
    };
    try testing.expectEqual(xs[0], xs[1]);
    try testing.expectEqual(ys[0] + 204, ys[1]);
    // Each word on its photo's corner (the photo, 327 wide, starts at 87), not the half's.
    var tags: u32 = 0;
    for (d.ui.packet()) |p| if (p == .rect and p.rect.color == 0x99000000) {
        try testing.expectEqual(@as(i32, 97), p.rect.area.x0);
        tags += 1;
    };
    try testing.expectEqual(@as(u32, 2), tags);
    // "Before" held: the before in both halves, at the size each is developed at.
    c.show_before = true;
    d.ui.requestFrame();
    try d.run();
    var befores: u32 = 0;
    for (d.ui.packet()) |p| if (p == .photo) {
        try testing.expectEqual(@as(u32, 0), p.photo.offset);
        befores += 1;
    };
    try testing.expectEqual(@as(u32, 2), befores);
    try testing.expectEqual([2]u32{ 500, 196 }, c.viewport);
    c.show_before = false;

    // The wheel over the second photo's centre zooms there: the picture's centre stays (as
    // near as the fitted photo's rounded corner allows).
    try d.send(&.{ motion(250, 302), .{ .scroll = .{ .pos = .{ .x = 250, .y = 302 }, .delta = .{ .x = 0, .y = -15 }, .steps = .{ .x = 0, .y = -8 }, .source = .wheel } } });
    try testing.expect(c.view.zoom != null);
    try testing.expectApproxEqAbs(@as(f64, 500), c.view.cx, 2);
    try testing.expectApproxEqAbs(@as(f64, 300), c.view.cy, 2);

    // Portrait: two of 246 × 400 side by side.
    c.reset(600, 1000);
    c.compare = .side_by_side;
    d.ui.requestFrame();
    try d.run();
    try testing.expect(!c.stacked());
    try testing.expectEqual([2]u32{ 246, 400 }, c.viewport);
    // Off: one viewport again.
    c.compare = .off;
    d.ui.requestFrame();
    try d.run();
    try testing.expectEqual([2]u32{ 500, 400 }, c.viewport);
}

test "a guide: its line or centre moves it, the round handle turns it (Shift in steps), an edge sets the band; elsewhere pans" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    // Fitted at half its size: the picture fills the 500 × 400 canvas from its corner.
    d.scene.c.reset(1000, 800);
    const c = &d.scene.c;
    c.guide = .{ .line = .{ .centre = .{ 0.5, 0.5 }, .angle = 0, .band = 0.25 } };
    try d.run();
    var lines: u32 = 0;
    for (d.ui.packet()) |p| lines += @intFromBool(p == .line and p.line.color == 0xf0ffffff);
    // The line and the dashes of both edges.
    try testing.expect(lines > 20);
    // The centre is at (250, 200); the band's edges 62.5 above and below; the handle 120 right.
    try testing.expectEqual(cv.GuidePart.centre, c.guidePartAt(c.guide.?, .{ 250, 200 }, 6).?);
    try testing.expectEqual(cv.GuidePart.centre, c.guidePartAt(c.guide.?, .{ 30, 203 }, 6).?);
    try testing.expectEqual(cv.GuidePart.turn, c.guidePartAt(c.guide.?, .{ 372, 199 }, 6).?);
    try testing.expectEqual(cv.GuidePart.edge, c.guidePartAt(c.guide.?, .{ 40, 140 }, 6).?);
    try testing.expectEqual(cv.GuidePart.edge, c.guidePartAt(c.guide.?, .{ 40, 260 }, 6).?);
    try testing.expectEqual(null, c.guidePartAt(c.guide.?, .{ 40, 100 }, 6));

    // Moved by its line: 50 pixels up is 100 of the picture's 800.
    try d.send(&.{ motion(100, 201), button(100, 201, true), motion(100, 170), motion(100, 151) });
    try testing.expect(c.guide_drag != null and c.guide_moved != null);
    try d.send(&.{button(100, 151, false)});
    try testing.expectEqual(null, c.guide_drag);
    try testing.expectApproxEqAbs(@as(f64, 0.375), c.guide.?.line.centre[1], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.5), c.guide.?.line.centre[0], 1e-9);
    try testing.expectEqual(null, c.view.zoom);

    // Turned by its handle, now at (370, 150): to 42.5°, with Shift 45°.
    d.now += 500 * ms;
    try d.send(&.{ motion(370, 150), button(370, 150, true), motion(370, 260) });
    try testing.expectApproxEqAbs(@as(f64, 42.51), c.guide.?.line.angle, 0.01);
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = 370, .y = 261 }, .mods = .{ .shift = true } } }});
    try d.send(&.{.{ .pointer_button = .{ .pos = .{ .x = 370, .y = 261 }, .button = .left, .pressed = false, .mods = .{ .shift = true } } }});
    try testing.expectEqual(@as(f64, 45), c.guide.?.line.angle);

    // Level again, an edge dragged: 100 viewport pixels from the line is a band of 400 of 1000.
    c.guide.?.line.angle = 0;
    d.now += 500 * ms;
    try d.send(&.{ motion(60, 88), button(60, 88, true), motion(60, 50) });
    try d.send(&.{button(60, 50, false)});
    try testing.expectApproxEqAbs(@as(f64, 0.4), c.guide.?.line.band, 1e-9);

    // Zoomed, a drag away from it pans and leaves it.
    c.view.zoomTo(500, 400, 1, .{ 0, 0 });
    const cy = c.view.cy;
    const was = c.guide.?;
    d.now += 500 * ms;
    try d.send(&.{ motion(250, 390), button(250, 390, true), motion(250, 380), motion(250, 370) });
    try d.send(&.{button(250, 370, false)});
    try testing.expect(c.view.cy != cy);
    try testing.expectEqual(was, c.guide.?);
}

test "a crop: its grid shown as soon as the tool is on, stronger while a side is held; the pointer's shape follows the parts on hover" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    // Fitted at half its size; the kept part from (100, 80) to (400, 320) on the screen.
    d.scene.c.reset(1000, 800);
    const c = &d.scene.c;
    c.guide = .{ .crop = .{ .rect = .{ 0.2, 0.2, 0.8, 0.8 } } };
    try d.run();
    const Grid = struct {
        fn lines(u: *const Ui, color: u32) u32 {
            var n: u32 = 0;
            for (u.packet()) |p| n += @intFromBool(p == .line and p.line.color == color);
            return n;
        }
    };
    // Two cuts each way, faint, before anything is pressed.
    try testing.expectEqual(@as(u32, 4), Grid.lines(&d.ui, 0x50ffffff));
    try testing.expectEqual(@as(u32, 0), Grid.lines(&d.ui, 0x90ffffff));

    // Hovering, no button: each motion over another part makes a frame with its shape.
    const Case = struct { x: f32, y: f32, cursor: platform.Cursor };
    for ([_]Case{
        .{ .x = 100, .y = 80, .cursor = .resize_nwse },
        .{ .x = 400, .y = 80, .cursor = .resize_nesw },
        .{ .x = 100, .y = 200, .cursor = .resize_ew },
        .{ .x = 250, .y = 320, .cursor = .resize_ns },
        .{ .x = 250, .y = 200, .cursor = .grab },
    }) |k| {
        const before = d.made;
        try d.send(&.{motion(k.x, k.y)});
        try testing.expect(d.made > before);
        try testing.expectEqual(k.cursor, d.cursor);
    }

    // A side held: the grid stronger; let go: faint again.
    try d.send(&.{ motion(400, 200), button(400, 200, true), motion(380, 200) });
    try testing.expectEqual(@as(u32, 4), Grid.lines(&d.ui, 0x90ffffff));
    try d.send(&.{button(380, 200, false)});
    try d.send(&.{motion(250, 200)});
    try testing.expectEqual(@as(u32, 4), Grid.lines(&d.ui, 0x50ffffff));

    // Levelling: no grid.
    c.guide.?.crop.level = true;
    try d.send(&.{motion(260, 200)});
    try testing.expectEqual(@as(u32, 0), Grid.lines(&d.ui, 0x50ffffff) + Grid.lines(&d.ui, 0x90ffffff));
}

test "an oval: its centre moves it, its curve sets the size, a dashed edge the feather; elsewhere nothing" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    // Fitted at half its size: the oval's half axes 250 × 200 on the screen, centred at (250, 200).
    d.scene.c.reset(1000, 800);
    const c = &d.scene.c;
    c.guide = .{ .oval = .{ .centre = .{ 0.5, 0.5 }, .axes = .{ 0.5, 0.5 }, .inner = 0.35, .outer = 1.15 } };
    try d.run();
    var lines: u32 = 0;
    for (d.ui.packet()) |p| lines += @intFromBool(p == .line and p.line.color == 0xf0ffffff);
    try testing.expect(lines > 48);
    // The curve at 0.75 (437.5 across), the inner edge at 0.35 (337.5), the outer off the screen.
    try testing.expectEqual(cv.GuidePart.centre, c.guidePartAt(c.guide.?, .{ 251, 199 }, 6).?);
    try testing.expectEqual(cv.GuidePart.size, c.guidePartAt(c.guide.?, .{ 436, 200 }, 6).?);
    try testing.expectEqual(cv.GuidePart.size, c.guidePartAt(c.guide.?, .{ 250, 351 }, 6).?);
    try testing.expectEqual(cv.GuidePart.edge, c.guidePartAt(c.guide.?, .{ 339, 200 }, 6).?);
    try testing.expectEqual(null, c.guidePartAt(c.guide.?, .{ 390, 200 }, 6));

    // The size: to 0.6, the ramp as wide.
    try d.send(&.{ motion(437, 200), button(437, 200, true), motion(420, 200), motion(400, 200) });
    try d.send(&.{button(400, 200, false)});
    try testing.expectApproxEqAbs(@as(f64, 0.6), c.guide.?.oval.mid(), 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 0.8), c.guide.?.oval.outer - c.guide.?.oval.inner, 1e-6);
    // The inner edge, now at 0.2 (300 across), to 0.1: the ramp from 0.1 to 1.1.
    d.now += 500 * ms;
    try d.send(&.{ motion(300, 200), button(300, 200, true), motion(290, 200), motion(275, 200) });
    try d.send(&.{button(275, 200, false)});
    try testing.expectApproxEqAbs(@as(f64, 0.1), c.guide.?.oval.inner, 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 1.1), c.guide.?.oval.outer, 1e-6);
    // The centre: 50 screen pixels each way are 100 of the picture.
    d.now += 500 * ms;
    try d.send(&.{ motion(250, 200), button(250, 200, true), motion(270, 220), motion(300, 250) });
    try d.send(&.{button(300, 250, false)});
    try testing.expectApproxEqAbs(@as(f64, 0.6), c.guide.?.oval.centre[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.625), c.guide.?.oval.centre[1], 1e-9);
    try testing.expectEqual(null, c.view.zoom);
}

test "a shaped oval (a mask's ellipse): turned, a handle per half axis and one that turns it; pins pressed" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    // Fitted at half its size, centred at (250, 200); half axes 200 × 200 of the picture (100 on
    // the screen), the first pointing down.
    d.scene.c.reset(1000, 800);
    const c = &d.scene.c;
    c.guide = .{ .oval = .{ .centre = .{ 0.5, 0.5 }, .axes = .{ 0.2, 0.25 }, .inner = 1, .outer = 1.2, .angle = 90, .shaped = true } };
    try d.run();
    // Turned: a point 200 below the centre is on it, one 200 to the right is too (a circle).
    try testing.expectApproxEqAbs(@as(f64, 1), c.ovalDistance(c.guide.?.oval, .{ 500, 600 }), 1e-9);
    // The handles: the first axis's at the middle curve below (110 on the screen), the second's
    // to the left, the turning one 24 beyond the outer curve below.
    try testing.expectEqual(cv.GuidePart.stretch_u, c.guidePartAt(c.guide.?, .{ 250, 310 }, 6).?);
    try testing.expectEqual(cv.GuidePart.stretch_v, c.guidePartAt(c.guide.?, .{ 140, 200 }, 6).?);
    try testing.expectEqual(cv.GuidePart.turn, c.guidePartAt(c.guide.?, .{ 250, 344 }, 6).?);
    // An oval of a vignette has none of them: the curve there is its size.
    var plain = c.guide.?.oval;
    plain.shaped = false;
    try testing.expectEqual(cv.GuidePart.size, c.guidePartAt(.{ .oval = plain }, .{ 250, 310 }, 6).?);

    // The first axis stretched alone: its handle stays under the pointer.
    try d.send(&.{ motion(250, 310), button(250, 310, true), motion(250, 320), motion(250, 330) });
    try d.send(&.{button(250, 330, false)});
    try testing.expectApproxEqAbs(@as(f64, 0.2 * 1.3 / 1.1), c.guide.?.oval.axes[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 0.25), c.guide.?.oval.axes[1], 1e-12);
    // Turned towards the right: level.
    d.now += 500 * ms;
    const turn = c.ovalTurnAt(c.guide.?.oval, 24);
    const tx: f32 = @floatCast(turn[0]);
    const ty: f32 = @floatCast(turn[1]);
    try d.send(&.{ motion(tx, ty), button(tx, ty, true), motion(300, 260), motion(400, 200) });
    try d.send(&.{button(400, 200, false)});
    try testing.expectApproxEqAbs(@as(f64, 0), c.guide.?.oval.angle, 1e-9);

    // Pins: a press on one is taken, the photo not panned.
    c.guide = null;
    c.pins[0] = .{ 0.2, 0.2 };
    c.pins[1] = .{ 0.8, 0.8 };
    c.pin_count = 2;
    d.now += 500 * ms;
    try d.send(&.{ motion(400, 320), button(400, 320, true) });
    try testing.expectEqual(@as(?usize, 1), d.scene.pinned);
    try testing.expectEqual(platform.Cursor.pointer, d.cursor);
    try d.send(&.{button(400, 320, false)});
    try testing.expectEqual(null, c.view.zoom);
}

fn alted(kind: platform.event.Kind) platform.event.Kind {
    var k = kind;
    switch (k) {
        .pointer_motion => |*m| m.mods = .{ .alt = true },
        .pointer_button => |*b| b.mods = .{ .alt = true },
        else => {},
    }
    return k;
}

test "a path drawn: a click a corner, a drag a curve, a press on the first point closes it; then its parts edited" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    // Fitted at half its size: a viewport pixel is two of the picture's.
    d.scene.c.reset(1000, 800);
    const c = &d.scene.c;
    c.guide = .{ .path = .{ .drawing = true } };
    try d.run();
    try d.send(&.{motion(100, 100)});
    try testing.expectEqual(platform.Cursor.crosshair, d.cursor);
    // A click: the first corner, at (200, 200) of the picture.
    try d.send(&.{ button(100, 100, true), button(100, 100, false) });
    var g = c.guide.?.path;
    try testing.expectEqual(@as(u8, 1), g.len);
    try testing.expect(g.drawing);
    try testing.expectApproxEqAbs(@as(f64, 0.2), g.nodes[0].at[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.25), g.nodes[0].at[1], 1e-9);
    // Another; the line to the pointer drawn meanwhile.
    d.now += 500 * ms;
    try d.send(&.{ motion(300, 100), button(300, 100, true), button(300, 100, false), motion(320, 200) });
    try testing.expectEqual(@as(u8, 2), c.guide.?.path.len);
    try testing.expect(c.guide_moved == null or c.guide_moved.? == .path);
    // A drag: a smooth node, its handles pulled opposite each other.
    d.now += 500 * ms;
    try d.send(&.{ motion(300, 300), button(300, 300, true), motion(330, 300), motion(350, 300), button(350, 300, false) });
    g = c.guide.?.path;
    try testing.expectEqual(@as(u8, 3), g.len);
    try testing.expectApproxEqAbs(@as(f64, 0.1), g.nodes[2].out[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, -0.1), g.nodes[2].in[0], 1e-9);
    try testing.expectEqual(@as(f64, 0), g.nodes[2].out[1]);
    // The first point closes it.
    d.now += 500 * ms;
    try d.send(&.{ motion(101, 101), button(101, 101, true), button(101, 101, false) });
    g = c.guide.?.path;
    try testing.expect(!g.drawing);
    try testing.expectEqual(@as(u8, 3), g.len);
    try testing.expect(c.guide_moved.?.path.len == 3);

    // A node dragged: moved, chosen (its handles shown).
    d.now += 500 * ms;
    try d.send(&.{ motion(300, 100), button(300, 100, true), motion(305, 105), motion(310, 110), button(310, 110, false) });
    g = c.guide.?.path;
    try testing.expectApproxEqAbs(@as(f64, 0.62), g.nodes[1].at[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.275), g.nodes[1].at[1], 1e-9);
    try testing.expectEqual(@as(?u8, 1), g.chosen);
    try testing.expectEqual(platform.Cursor.pointer, d.cursor);
    // The smooth node chosen, its handle pulled: the other turns with it, as long as it was.
    d.now += 500 * ms;
    try d.send(&.{ motion(300, 300), button(300, 300, true), button(300, 300, false) });
    try testing.expectEqual(@as(?u8, 2), c.guide.?.path.chosen);
    d.now += 500 * ms;
    try d.send(&.{ motion(350, 300), button(350, 300, true), motion(350, 310), motion(350, 340), button(350, 340, false) });
    g = c.guide.?.path;
    try testing.expectApproxEqAbs(@as(f64, 0.1), g.nodes[2].out[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.1), g.nodes[2].out[1], 1e-9);
    const len_in = @sqrt(g.nodes[2].in[0] * 1000 * g.nodes[2].in[0] * 1000 + g.nodes[2].in[1] * 800 * g.nodes[2].in[1] * 800);
    try testing.expectApproxEqAbs(@as(f64, 100), len_in, 1e-6);
    try testing.expect(g.nodes[2].in[0] < 0 and g.nodes[2].in[1] < 0);
    // With Alt, that handle alone.
    const in_was = g.nodes[2].in;
    d.now += 500 * ms;
    try d.send(&.{ motion(350, 340), alted(button(350, 340, true)), alted(motion(360, 340)), alted(motion(370, 340)), alted(button(370, 340, false)) });
    g = c.guide.?.path;
    try testing.expectApproxEqAbs(@as(f64, 0.14), g.nodes[2].out[0], 1e-9);
    try testing.expectEqual(in_was, g.nodes[2].in);

    // Dragged from inside: all of it moves.
    const was = c.guide.?.path;
    d.now += 500 * ms;
    try d.send(&.{ motion(240, 170), button(240, 170, true), motion(245, 170), motion(250, 170), button(250, 170, false) });
    g = c.guide.?.path;
    for (was.nodes[0..3], g.nodes[0..3]) |a, b| {
        try testing.expectApproxEqAbs(a.at[0] + 0.02, b.at[0], 1e-9);
        try testing.expectApproxEqAbs(a.at[1], b.at[1], 1e-9);
        try testing.expectEqual(a.out, b.out);
    }
    try testing.expectEqual(null, c.view.zoom);
    // Outside it: not taken (a press there pans a zoomed photo).
    try testing.expectEqual(null, c.guidePartAt(c.guide.?, .{ 450, 50 }, 6));

    // A double click on a corner: smooth; again: a corner.
    d.now += 500 * ms;
    try d.send(&.{ motion(110, 100), button(110, 100, true), button(110, 100, false), button(110, 100, true), button(110, 100, false) });
    try testing.expect(!c.guide.?.path.nodes[0].isCorner());
    d.now += 500 * ms;
    try d.send(&.{ button(110, 100, true), button(110, 100, false), button(110, 100, true), button(110, 100, false) });
    try testing.expect(c.guide.?.path.nodes[0].isCorner());
    // On the line between the first two points: a point put there.
    g = c.guide.?.path;
    const mid: [2]f64 = .{ (g.nodes[0].at[0] + g.nodes[1].at[0]) / 2 * 500, (g.nodes[0].at[1] + g.nodes[1].at[1]) / 2 * 400 };
    const mx: f32 = @floatCast(mid[0]);
    const my: f32 = @floatCast(mid[1]);
    d.now += 500 * ms;
    try d.send(&.{ motion(mx, my), button(mx, my, true), button(mx, my, false), button(mx, my, true), button(mx, my, false) });
    g = c.guide.?.path;
    try testing.expectEqual(@as(u8, 4), g.len);
    try testing.expectEqual(@as(?u8, 1), g.chosen);
    try testing.expect(g.nodes[1].isCorner());
}

test "a path drawn freehand: the line followed while held, then a few smooth nodes, closed" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(1000, 800);
    const c = &d.scene.c;
    c.guide = .{ .path = .{ .drawing = true } };
    try d.run();
    var events: [80]platform.event.Kind = undefined;
    events[0] = motion(350, 200);
    events[1] = button(350, 200, true);
    for (events[2..79], 0..) |*e, i| {
        const t = 2 * std.math.pi * @as(f64, @floatFromInt(i + 1)) / 77;
        e.* = motion(@floatCast(250 + 100 * @cos(t)), @floatCast(200 + 100 * @sin(t)));
    }
    events[79] = button(350, 200, false);
    try d.send(events[0..60]);
    // While held: the line drawn as it goes, no node yet.
    try testing.expect(c.trail_len > 40);
    try testing.expectEqual(@as(u8, 0), c.guide.?.path.len);
    var lines: u32 = 0;
    for (d.ui.packet()) |p| lines += @intFromBool(p == .line);
    try testing.expect(lines > 40);
    try d.send(events[60..]);
    const g = c.guide.?.path;
    try testing.expect(!g.drawing);
    try testing.expect(g.len >= 5 and g.len <= cv.max_path_nodes);
    for (g.slice()) |n| try testing.expect(!n.isCorner());
    // About the circle drawn: centre (500, 400) of the picture, radius 200.
    for (g.slice()) |n| {
        const dx = n.at[0] * 1000 - 500;
        const dy = n.at[1] * 800 - 400;
        try testing.expectApproxEqAbs(@as(f64, 200), @sqrt(dx * dx + dy * dy), 6);
    }
    try testing.expectEqual(@as(u16, 0), c.trail_len);
    try testing.expectEqual(cv.GuidePart.inside, c.guidePartAt(c.guide.?, .{ 250, 200 }, 6).?);
}

test "an oval's distance: 1 on it, its power squares it" {
    const o: cv.Oval = .{ .centre = .{ 0.5, 0.5 }, .axes = .{ 0.5, 0.5 }, .inner = 0, .outer = 1 };
    try testing.expectApproxEqAbs(@as(f64, 1), o.distance(0.6, 0.8), 1e-12);
    var sq = o;
    sq.power = 8;
    try testing.expectApproxEqAbs(@as(f64, 1), sq.distance(0, 1), 1e-12);
    try testing.expect(sq.distance(0.7, 0.7) < 0.8);
}

test "the bar's tools: shown after the zoom, lit when in use, the one clicked returned" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var ui: Ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(600, 30, .one), .{});
    defer ui.deinit();
    var c: cv.Canvas = .{};
    c.reset(100, 100);
    const tools = [_]cv.Tool{.{ .paint = cv.paintGraduated, .tip = .{ .data = "Graduated" }, .on = true }};
    var clicked: ?usize = null;
    var bar_id: Ui.Id = .none;
    const Frame = struct {
        fn run(u: *Ui, cc: *cv.Canvas, t: []const cv.Tool, out: *?usize, id: *Ui.Id, now: u64) !void {
            var n: u32 = 0;
            while (u.needsFrame(now)) : (n += 1) {
                if (n > 16) return error.NeverSettles;
                try u.begin(now);
                try u.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
                id.* = u.id(@src());
                if (try cv.bar(u, id.*, cc, "", t, null)) |i| out.* = i;
                u.close();
                _ = try u.end();
            }
        }
    };
    try Frame.run(&ui, &c, &tools, &clicked, &bar_id, 0);
    // Lit: the accent behind it.
    try testing.expect(rects(&ui, ui.theme.accent) >= 1);
    // The zoom's label takes about 70 pixels; the tool follows it.
    var at: ?f32 = null;
    for (ui.packet()) |p| if (p == .rect and p.rect.color == ui.theme.accent) {
        at = (p.rect.area.x0 + p.rect.area.x1) / 2;
    };
    const x = at.?;
    try ui.feed(&.{ .{ .time = 10 * ms, .kind = motion(x, 15) }, .{ .time = 20 * ms, .kind = button(x, 15, true) } });
    try Frame.run(&ui, &c, &tools, &clicked, &bar_id, 20 * ms);
    try ui.feed(&.{.{ .time = 30 * ms, .kind = button(x, 15, false) }});
    try Frame.run(&ui, &c, &tools, &clicked, &bar_id, 30 * ms);
    try testing.expectEqual(@as(?usize, 0), clicked);

    // The CPU's mark: only with a reason, and a press on it is told to the program.
    try testing.expectEqual(null, cv.cpuRect(&ui, bar_id));
    c.cpu_tip = .{ .data = "Developed on the CPU" };
    ui.requestFrame();
    try Frame.run(&ui, &c, &tools, &clicked, &bar_id, 40 * ms);
    const mark = cv.cpuRect(&ui, bar_id).?;
    const mx = mark.x + mark.w / 2;
    try testing.expect(mark.w >= 24 and mx > x and mx < 600);
    try ui.feed(&.{ .{ .time = 50 * ms, .kind = motion(mx, 15) }, .{ .time = 60 * ms, .kind = button(mx, 15, true) } });
    try Frame.run(&ui, &c, &tools, &clicked, &bar_id, 60 * ms);
    try testing.expect(!c.cpu_pressed);
    try ui.feed(&.{.{ .time = 70 * ms, .kind = button(mx, 15, false) }});
    try Frame.run(&ui, &c, &tools, &clicked, &bar_id, 70 * ms);
    try testing.expect(c.cpu_pressed);
}

test "retouching: a click places a disc, a drag draws around something; a spot or its source is picked and moved, the wheel sizes it" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(1000, 800);
    const c = &d.scene.c;
    c.retouching = true;
    // One spot: a square about the middle, its source a fifth of the width to the right.
    const outline = [_][2]f64{ .{ 0.45, 0.45 }, .{ 0.55, 0.45 }, .{ 0.55, 0.55 }, .{ 0.45, 0.55 } };
    const source = [_][2]f64{ .{ 0.65, 0.45 }, .{ 0.75, 0.45 }, .{ 0.75, 0.55 }, .{ 0.65, 0.55 } };
    const marks = [_]cv.SpotMark{.{ .outline = &outline, .source = &source }};
    c.spots = &marks;
    try d.run();
    const view = c.view;
    // A click on nothing: a disc there, nothing panned.
    try d.send(&.{ motion(100, 100), button(100, 100, true), button(100, 100, false) });
    try testing.expectEqual(@as(usize, 1), d.scene.spot_count);
    const placed = d.scene.spot_events[0].place;
    try testing.expectApproxEqAbs(@as(f64, 0.2), placed[0], 0.01);
    try testing.expectApproxEqAbs(@as(f64, 0.25), placed[1], 0.01);
    try testing.expectEqual(view, c.view);
    // A drag around something: a closed line of a few nodes.
    var events: [80]platform.event.Kind = undefined;
    events[0] = motion(150, 300);
    events[1] = button(150, 300, true);
    for (events[2..79], 0..) |*e, i| {
        const t = 2 * std.math.pi * @as(f64, @floatFromInt(i + 1)) / 77;
        e.* = motion(@floatCast(100 + 50 * @cos(t)), @floatCast(300 + 50 * @sin(t)));
    }
    events[79] = button(150, 300, false);
    try d.send(&events);
    try testing.expectEqual(@as(usize, 2), d.scene.spot_count);
    try testing.expect(d.scene.spot_events[1] == .drawn);
    try testing.expect(d.scene.drawn_len >= 3);
    for (d.scene.drawn[0..d.scene.drawn_len]) |n| {
        const dx = n.at[0] - 0.2;
        const dy = (n.at[1] - 0.75) * 0.8;
        try testing.expectApproxEqAbs(@as(f64, 0.1), @sqrt(dx * dx + dy * dy), 0.01);
    }
    try testing.expectEqual(view, c.view);
    // The spot pressed: picked; dragged and let go: moved by the drag.
    try d.send(&.{ motion(250, 200), button(250, 200, true), motion(260, 200), motion(275, 205), button(275, 205, false) });
    try testing.expectEqual(@as(usize, 0), d.scene.spot_events[2].pick);
    const moved = d.scene.spot_events[3].moved;
    try testing.expectEqual(cv.SpotPart.spot, moved.part);
    try testing.expectApproxEqAbs(@as(f64, 0.05), moved.by[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 10.0 / 800.0), moved.by[1], 1e-6);
    // Its source: the same, for the source.
    try d.send(&.{ motion(350, 200), button(350, 200, true), motion(340, 200), motion(330, 200), button(330, 200, false) });
    try testing.expectEqual(cv.SpotPart.source, d.scene.spot_events[5].moved.part);
    try testing.expectApproxEqAbs(@as(f64, -0.04), d.scene.spot_events[5].moved.by[0], 1e-6);
    // The wheel over the spot sizes it; elsewhere it zooms.
    try d.send(&.{ motion(250, 200), .{ .scroll = .{ .pos = .{ .x = 250, .y = 200 }, .delta = .{ .x = 0, .y = -15 }, .steps = .{ .x = 0, .y = -1 }, .source = .wheel } } });
    try testing.expectEqual(@as(f32, -1), d.scene.spot_events[6].resize.steps);
    try testing.expectEqual(view, c.view);
    try d.send(&.{ motion(60, 60), .{ .scroll = .{ .pos = .{ .x = 60, .y = 60 }, .delta = .{ .x = 0, .y = -15 }, .steps = .{ .x = 0, .y = -1 }, .source = .wheel } } });
    try testing.expectEqual(@as(usize, 7), d.scene.spot_count);
    try testing.expect(!std.meta.eql(view, c.view));
    // Drawn: each outline and the line between them.
    var lines: u32 = 0;
    for (d.ui.packet()) |p| lines += @intFromBool(p == .line);
    try testing.expect(lines >= 2 * (4 + 1));
}

test "a point looked at: whole over the edit once named, in the place of before where the two are compared" {
    const fonts: Fonts = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(500, 430, .integer(2)), .{}) };
    defer d.ui.deinit();
    const c = &d.scene.c;
    c.reset(6000, 4000);
    try d.run();
    const want = c.previewWant().?;
    c.after.preview = .{ .offset = 0, .want = want, .stamp = 1 };
    c.before.preview = .{ .offset = 7, .want = want, .stamp = 2 };
    const Shown = struct {
        fn of(dr: *Driver) ![2]u32 {
            dr.ui.requestFrame();
            try dr.run();
            var n: [2]u32 = .{ 0, 0 };
            for (dr.ui.packet()) |x| if (x == .photo) {
                n[@intFromBool(x.photo.offset == 7)] += 1;
            };
            return n;
        }
    };
    // Asked, not there yet: the edit stays, "before" is developed.
    c.peeking = true;
    try testing.expect(c.needsBefore());
    try testing.expectEqual([2]u32{ 1, 0 }, try Shown.of(&d));
    c.peek = "Looking at: Exposure";
    try testing.expectEqual([2]u32{ 0, 1 }, try Shown.of(&d));
    c.compare = .vertical;
    try testing.expectEqual([2]u32{ 1, 1 }, try Shown.of(&d));
    c.compare = .off;
    c.peeking = false;
    c.peek = null;
    try testing.expectEqual([2]u32{ 1, 0 }, try Shown.of(&d));
}

test "under a sheet of the program's the canvas's keys wait" {
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(1000, 800, .one), .{}) };
    defer d.ui.deinit();
    d.scene.c.reset(6000, 4000);
    try d.run();
    d.scene.c.covered = true;
    try d.send(&.{key(.z, .press, .{})});
    try testing.expectEqual(null, d.scene.c.view.zoom);
    d.scene.c.covered = false;
    try d.send(&.{key(.z, .press, .{})});
    try testing.expect(d.scene.c.view.zoom != null);
}
