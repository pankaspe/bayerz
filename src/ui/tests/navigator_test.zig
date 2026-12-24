const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const Ui = @import("../Ui.zig");
const cv = @import("../canvas.zig");
const nav = @import("../navigator.zig");

const ms = std.time.ns_per_ms;
const words: [6]u32 = @splat(0x336699);

const Driver = struct {
    ui: Ui,
    c: cv.Canvas = .{},
    id: Ui.Id = .none,
    now: u64 = 0,
    shown: bool = true,

    fn run(d: *Driver) !void {
        var n: u32 = 0;
        while (d.ui.needsFrame(d.now)) : (n += 1) {
            if (n > 16) return error.NeverSettles;
            try d.ui.begin(d.now);
            const ui = &d.ui;
            try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
            const canvas_id = ui.id(@src());
            try cv.canvas(ui, canvas_id, &d.c);
            d.id = ui.id(@src());
            if (!d.shown) nav.letGo(ui, &d.c) else if (ui.interaction(canvas_id).rect) |r| try nav.navigator(ui, d.id, &d.c, .{ .words = &words, .width = 3, .height = 2 }, d.c.inner(r));
            ui.close();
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

    fn drawn(d: *const Driver) bool {
        for (d.ui.packet()) |c| if (c == .image) return true;
        return false;
    }
};

fn motion(x: f32, y: f32) platform.event.Kind {
    return .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } };
}

fn button(x: f32, y: f32, pressed: bool) platform.event.Kind {
    return .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = pressed } };
}

test "the navigator: only while zoomed in; a press brings the view there, its frame dragged keeps hold, the wheel zooms" {
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(1000, 800, .one), .{}) };
    defer d.ui.deinit();
    d.c.reset(6000, 4000);
    try d.run();
    try testing.expect(!d.drawn());
    d.c.toggleZoom(.{ 500, 400 });
    d.ui.requestFrame();
    try d.run();
    try testing.expect(d.drawn());
    // In the bottom right corner, the photo's shape.
    const r = d.ui.interaction(d.id).rect.?;
    try testing.expectEqual(Ui.Rect{ .x = 1000 - 12 - 176, .y = 800 - 12 - 117, .w = 176, .h = 117 }, r);

    // Pressed near a corner: the view goes there, its edge no further than the photo's.
    try d.send(&.{ motion(r.x + 2, r.y + 2), button(r.x + 2, r.y + 2, true) });
    try testing.expectEqual([2]f64{ 500, 400 }, [2]f64{ d.c.view.cx, d.c.view.cy });
    try testing.expect(d.c.dragging);
    try d.send(&.{button(r.x + 2, r.y + 2, false)});
    try testing.expect(!d.c.dragging);
    try testing.expect(d.c.settled(d.now));
    // The frame (the first sixth across, a fifth down) held off its middle: it follows by as much.
    try d.send(&.{ motion(r.x + 20, r.y + 15), button(r.x + 20, r.y + 15, true) });
    try testing.expectApproxEqAbs(@as(f64, 500), d.c.view.cx, 1e-3);
    try d.send(&.{ motion(r.x + 20 + 44, r.y + 15), button(r.x + 20 + 44, r.y + 15, false) });
    try testing.expectApproxEqAbs(@as(f64, 2000), d.c.view.cx, 1);
    try testing.expectApproxEqAbs(@as(f64, 400), d.c.view.cy, 1);
    // The wheel zooms around the middle; the canvas under it does not take it.
    try d.send(&.{.{ .scroll = .{ .pos = .{ .x = r.x + 9, .y = r.y + 9 }, .delta = .{ .x = 0, .y = -15 }, .steps = .{ .x = 0, .y = -1 }, .source = .wheel } }});
    try testing.expectApproxEqAbs(@as(f64, cv.wheel_factor), d.c.view.zoom.?, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 2000), d.c.view.cx, 1);
    // Fitted again: gone.
    d.c.view.zoom = null;
    d.ui.requestFrame();
    try d.run();
    try testing.expect(!d.drawn());
}

test "the navigator's size keeps the photo's shape, never a sliver; the view moved stays on the photo" {
    try testing.expectEqual([2]f32{ 132, 176 }, nav.sizeOf(3000, 4000));
    try testing.expectEqual([2]f32{ 176, 36 }, nav.sizeOf(10000, 500));
    var c: cv.Canvas = .{ .viewport = .{ 1000, 800 } };
    c.view = .{ .width = 6000, .height = 600, .zoom = 1, .cx = 3000, .cy = 300 };
    nav.moveTo(&c, 5, 0);
    // Shorter than the viewport down: centred.
    try testing.expectEqual([2]f64{ 5500, 300 }, [2]f64{ c.view.cx, c.view.cy });
    nav.moveTo(&c, std.math.nan(f64), 0);
    try testing.expectEqual(@as(f64, 5500), c.view.cx);
}

test "the navigator gone while its frame is held: the photo is not left as if still dragged" {
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    // Fitted by a key, or hidden by one.
    for ([_]bool{ true, false }) |fitted| {
        var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(1000, 800, .one), .{}) };
        defer d.ui.deinit();
        d.c.reset(6000, 4000);
        try d.run();
        d.c.toggleZoom(.{ 500, 400 });
        d.ui.requestFrame();
        try d.run();
        const r = d.ui.interaction(d.id).rect.?;
        try d.send(&.{ motion(r.x + 20, r.y + 15), button(r.x + 20, r.y + 15, true) });
        try testing.expect(d.c.dragging);
        if (fitted) d.c.view.zoom = null else d.shown = false;
        d.ui.requestFrame();
        try d.run();
        try testing.expect(!d.c.dragging);
        try d.send(&.{button(r.x + 20, r.y + 15, false)});
        try testing.expect(!d.c.dragging and d.c.settled(d.now));
    }
}
