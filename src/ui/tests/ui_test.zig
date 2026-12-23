const std = @import("std");
const font = @import("bz_font");
const platform = @import("bz_platform");
const core = @import("bz_core");
const Ui = @import("../Ui.zig");
const widgets = @import("../widgets.zig");
const draw = @import("../draw.zig");
const Id = Ui.Id;
const Draw = Ui.Draw;

const Fixture = struct {
    regular: font.Font,
    semibold: font.Font,

    fn init() !Fixture {
        return .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    }

    fn ui(fx: *const Fixture, gpa: std.mem.Allocator, w: u32, h: u32, scale: u32) !Ui {
        return .init(gpa, .{ .regular = &fx.regular, .semibold = &fx.semibold }, try .fromLogical(w, h, .integer(scale)), .{});
    }
};

const ms = std.time.ns_per_ms;

fn piece(s: []const u8) platform.text.Piece {
    var it = platform.text.Pieces.init(s);
    return it.next().?;
}

fn motion(t: u64, x: f32, y: f32) platform.Event {
    return .{ .time = t, .kind = .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } } };
}

fn button(t: u64, x: f32, y: f32, pressed: bool) platform.Event {
    return .{ .time = t, .kind = .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = pressed } } };
}

fn key(t: u64, k: platform.Key, mods: platform.Modifiers) platform.Event {
    return .{ .time = t, .kind = .{ .key = .{ .key = k, .action = .press, .mods = mods } } };
}

fn scroll(t: u64, x: f32, y: f32, dy: f32) platform.Event {
    return .{ .time = t, .kind = .{ .scroll = .{ .pos = .{ .x = x, .y = y }, .delta = .{ .x = 0, .y = dy }, .source = .wheel } } };
}

/// Three boxes in a column at x 0-100: A (y 0-30, a pointer cursor), B and C (focusable).
/// `shift` pushes them down; A's fill shows its hover.
const Scene = struct {
    shift: f32 = 0,
    wake: ?u64 = null,
    // Answers of the last frame built.
    a: Ui.Interaction = .{},
    b: Ui.Interaction = .{},
    c: Ui.Interaction = .{},
    ids: [3]Id = @splat(.none),
    outcome: Ui.Outcome = undefined,

    fn build(s: *Scene, ui: *Ui) !void {
        try ui.open(.none, .{ .direction = .column });
        if (s.shift > 0) try ui.leaf(.none, .{ .height = .px(s.shift) });
        const ids: [3]Id = .{ ui.idIndex(@src(), 0), ui.idIndex(@src(), 1), ui.idIndex(@src(), 2) };
        s.ids = ids;
        s.a = ui.interaction(ids[0]);
        s.b = ui.interaction(ids[1]);
        s.c = ui.interaction(ids[2]);
        for (ids) |id| if (ui.keyFor(id)) |k| if (k.key == .enter) ui.consumeKey();
        try ui.leaf(ids[0], .{ .width = .px(100), .height = .px(30), .hit = true, .cursor = .pointer, .fill = if (s.a.hovered) 0xff505050 else 0xff404040 });
        try ui.leaf(ids[1], .{ .width = .px(100), .height = .px(30), .focusable = true, .fill = 0xff404040 });
        try ui.leaf(ids[2], .{ .width = .px(100), .height = .px(30), .focusable = true, .fill = 0xff404040 });
        ui.close();
        if (s.wake) |w| ui.wakeAt(w);
    }

    fn frame(s: *Scene, ui: *Ui, now: u64) !void {
        try ui.begin(now);
        try s.build(ui);
        s.outcome = try ui.end();
    }

    /// Frames while one is wanted; how many.
    fn run(s: *Scene, ui: *Ui, now: u64) !u32 {
        var n: u32 = 0;
        while (ui.needsFrame(now)) : (n += 1) {
            if (n > 16) return error.NeverSettles;
            try s.frame(ui, now);
        }
        return n;
    }
};

test "a press and a release over a box are two frames: pressed, then clicked" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var s: Scene = .{};
    try std.testing.expectEqual(1, try s.run(&ui, 0));
    try ui.feed(&.{ motion(1, 10, 10), button(2, 10, 10, true), button(3, 10, 10, false) });
    try s.frame(&ui, 3);
    try std.testing.expect(s.a.pressed and s.a.held and s.a.hovered);
    try std.testing.expectEqual(0, s.a.clicks);
    try std.testing.expect(s.outcome.again);
    try s.frame(&ui, 3);
    try std.testing.expect(s.a.released and !s.a.held and s.a.hovered);
    try std.testing.expectEqual(1, s.a.clicks);
    try std.testing.expectEqual(.pointer, s.outcome.cursor);
    try std.testing.expect(!s.outcome.again);
    try std.testing.expectEqual(null, ui.timeout(3));
}

test "two quick clicks in one place are a double click; a slow one starts again" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var s: Scene = .{};
    _ = try s.run(&ui, 0);
    var clicks: [3]u8 = undefined;
    for ([_]u64{ 10, 200, 900 }, &clicks) |t, *c| {
        try ui.feed(&.{ button(t * ms, 10, 10, true), button(t * ms + 50 * ms, 11, 10, false) });
        c.* = 0;
        while (ui.needsFrame(t * ms)) {
            try s.frame(&ui, t * ms);
            if (s.a.released) c.* = s.a.clicks;
        }
    }
    try std.testing.expectEqual([3]u8{ 1, 2, 1 }, clicks);
}

test "a release away from the box is no click; a held box keeps the others from hover" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var s: Scene = .{};
    _ = try s.run(&ui, 0);
    try ui.feed(&.{ button(1, 10, 10, true), motion(2, 10, 45) });
    _ = try s.run(&ui, 2);
    try std.testing.expect(s.a.held and !s.a.hovered and !s.b.hovered);
    try std.testing.expectEqual(35, s.a.drag.y);
    try ui.feed(&.{button(3, 10, 45, false)});
    _ = try s.run(&ui, 3);
    try std.testing.expect(s.b.hovered);
    try std.testing.expect(!s.a.held);
}

test "↓ moves the focus through the focusable boxes, ↑ back, Esc lets it go; a click gives or takes it" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var s: Scene = .{};
    _ = try s.run(&ui, 0);
    // Tab moves nothing: nothing is being typed.
    try ui.feed(&.{key(0, .tab, .{})});
    _ = try s.run(&ui, 0);
    try std.testing.expect(!s.b.focused and !s.c.focused);
    const steps = [_]struct { k: platform.Key, b: bool }{
        .{ .k = .down, .b = true },
        .{ .k = .down, .b = false },
        .{ .k = .down, .b = true },
        .{ .k = .up, .b = false },
    };
    for (steps, 0..) |st, i| {
        try ui.feed(&.{key(i, st.k, .{})});
        // The focused box looks at each key (for Enter): the arrows still move on.
        _ = try s.run(&ui, i);
        try std.testing.expectEqual(st.b, s.b.focused);
        try std.testing.expectEqual(!st.b, s.c.focused);
        try std.testing.expect(s.b.focus_visible or s.c.focus_visible);
    }
    try ui.feed(&.{key(5, .escape, .{})});
    _ = try s.run(&ui, 5);
    try std.testing.expect(!s.b.focused and !s.c.focused);
    // A takes no focus: clicking it leaves none.
    try ui.feed(&.{ button(10, 10, 10, true), button(11, 10, 10, false) });
    _ = try s.run(&ui, 11);
    try std.testing.expect(!s.b.focused and !s.c.focused);
    // B by the pointer: focused, but not shown as by the keyboard.
    try ui.feed(&.{ button(12, 10, 40, true), button(13, 10, 40, false) });
    _ = try s.run(&ui, 13);
    try std.testing.expect(s.b.focused and !s.b.focus_visible);
}

test "keys and text go to the focused box, the rest to whoever takes them" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var s: Scene = .{};
    _ = try s.run(&ui, 0);
    try ui.feed(&.{ key(1, .a, .{}), .{ .time = 2, .kind = .{ .text = piece("é") } } });
    try ui.begin(1);
    try s.build(&ui);
    try std.testing.expectEqual(null, ui.keyFor(s.ids[1]));
    try std.testing.expectEqual(.a, ui.takeKey().?.key);
    try std.testing.expectEqual(null, ui.takeKey());
    _ = try ui.end();
    try ui.begin(2);
    try s.build(&ui);
    try std.testing.expectEqual(null, ui.textFor(s.ids[1]));
    _ = try ui.end();

    ui.setFocus(s.ids[1]);
    _ = try s.run(&ui, 2);
    try ui.feed(&.{ key(3, .b, .{}), .{ .time = 4, .kind = .{ .text = piece("é") } } });
    try ui.begin(3);
    try s.build(&ui);
    try std.testing.expectEqual(null, ui.keyFor(s.ids[2]));
    try std.testing.expectEqual(.b, ui.keyFor(s.ids[1]).?.key);
    try std.testing.expectEqual(.b, ui.keyFor(s.ids[1]).?.key);
    ui.consumeKey();
    try std.testing.expectEqual(null, ui.keyFor(s.ids[1]));
    try std.testing.expectEqual(null, ui.takeKey());
    _ = try ui.end();
    try ui.begin(4);
    try s.build(&ui);
    try std.testing.expectEqualStrings("é", ui.textFor(s.ids[1]).?);
    try std.testing.expectEqual(null, ui.textFor(s.ids[1]));
    _ = try ui.end();
}

test "frames only when something changes: idle motion is taken without one, a same frame is not shown" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var s: Scene = .{};
    _ = try s.run(&ui, 0);
    try std.testing.expect(!ui.needsFrame(0));
    // Over nothing, then elsewhere over nothing: no frame.
    try ui.feed(&.{ motion(1, 300, 200), motion(2, 310, 210) });
    try std.testing.expect(!ui.needsFrame(2));
    try std.testing.expectEqual(310, ui.pointerPos().?.x);
    // Onto A: a frame, drawn differently (A's hover).
    try ui.feed(&.{motion(3, 10, 10)});
    try std.testing.expectEqual(1, try s.run(&ui, 3));
    try std.testing.expect(s.a.hovered and s.outcome.changed);
    // Asked for, drawn the same: not shown again.
    ui.requestFrame();
    try std.testing.expectEqual(1, try s.run(&ui, 3));
    try std.testing.expect(!s.outcome.changed);
    // A wake-up: the wait is until then.
    s.wake = 500;
    ui.requestFrame();
    _ = try s.run(&ui, 100);
    s.wake = null;
    try std.testing.expectEqual(400, ui.timeout(100));
    try std.testing.expectEqual(0, ui.timeout(500));
    _ = try s.run(&ui, 500);
    try std.testing.expectEqual(null, ui.timeout(500));
}

test "a frame whose layout moves a box from under the pointer is followed by another" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var s: Scene = .{};
    try ui.feed(&.{motion(0, 10, 10)});
    _ = try s.run(&ui, 0);
    try std.testing.expect(s.a.hovered);
    s.shift = 100;
    ui.requestFrame();
    try std.testing.expectEqual(2, try s.run(&ui, 1));
    try std.testing.expect(!s.a.hovered);
    try std.testing.expectEqual(100, s.a.rect.?.y);
}

test "a widget's state lasts while frames ask for it, and goes when one does not" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    const id: Id = @fromBackingInt(@intCast(42));
    for (0..3) |_| {
        try ui.begin(0);
        const v = try ui.state(u32, id, 7);
        v.* += 1;
        _ = try ui.end();
    }
    try ui.begin(0);
    try std.testing.expectEqual(10, (try ui.state(u32, id, 0)).*);
    // Another type under the same id: made again from its initial value.
    try std.testing.expectEqual(5, (try ui.state(u64, id, 5)).*);
    try std.testing.expectEqual(1, ui.stats.state_mismatches);
    _ = try ui.end();
    try ui.begin(0);
    _ = try ui.end();
    try std.testing.expectEqual(0, ui.states.count());
}

test "ids follow the call, the loop index and the container; a repeated one is told apart" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    try ui.begin(0);
    var inner: [2]Id = undefined;
    for (0..2) |i| {
        try ui.open(ui.idIndex(@src(), i), .{});
        inner[i] = ui.id(@src());
        ui.close();
    }
    try std.testing.expect(inner[0] != inner[1]);
    try std.testing.expect(ui.idIndex(@src(), 0) != ui.idIndex(@src(), 0));
    const same = ui.id(@src());
    try ui.leaf(same, .{ .hit = true });
    try ui.leaf(same, .{ .hit = true });
    try std.testing.expectEqual(1, ui.stats.duplicate_ids);
    _ = try ui.end();
}

test "text is measured with the font, drawn on its baseline; words come through the lookup" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    try ui.begin(0);
    const id = ui.id(@src());
    try ui.text(id, .{ .str = .mode_library }, .{ .size = 13 });
    try ui.text(.none, try ui.format(.demo_clicked, &.{try ui.print("{d}", .{3})}), .{});
    _ = try ui.end();
    const want = font.layout.width(&fx.regular, 13, "Library");
    const rect = ui.rects.get(id).?;
    try std.testing.expectApproxEqAbs(want, rect.w, 1e-4);
    var texts: u32 = 0;
    for (ui.packet()) |d| if (d == .text) {
        texts += 1;
        if (texts == 2) try std.testing.expectEqualStrings("Clicked 3 times", d.text.s);
    };
    try std.testing.expectEqual(2, texts);
    const m = fx.regular.lineMetrics().scaled(fx.regular.scaleFor(13));
    try std.testing.expectApproxEqAbs(m.ascent + m.descent, rect.h, 1e-4);
    try std.testing.expectApproxEqAbs(m.ascent, ui.packet()[0].text.y, 1e-4);
}

test "at scale 2 boxes land on whole physical pixels and text doubles" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 200, 100, 2);
    defer ui.deinit();
    try ui.begin(0);
    try ui.open(.none, .{ .padding = .all(0.3) });
    try ui.leaf(.none, .{ .width = .px(10.3), .height = .px(5), .fill = 0xffffffff });
    try ui.text(.none, .{ .data = "x" }, .{ .size = 12 });
    ui.close();
    _ = try ui.end();
    try std.testing.expectEqual(Draw{ .rect = .{ .area = .{ .x0 = 1, .y0 = 1, .x1 = 21, .y1 = 11 }, .color = 0xffffffff } }, ui.packet()[0]);
    try std.testing.expectEqual(24, ui.packet()[1].text.px);
}

test "a clip cuts its children's drawing and their place under the pointer" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var child: Id = .none;
    var hovered: [2]bool = undefined;
    for ([_]platform.Point{ .{ .x = 75, .y = 75 }, .{ .x = 25, .y = 25 } }, &hovered) |p, *h| {
        try ui.feed(&.{motion(0, p.x, p.y)});
        for (0..2) |_| {
            try ui.begin(0);
            try ui.open(.none, .{ .width = .px(50), .height = .px(50), .clip = true });
            child = ui.id(@src());
            h.* = ui.interaction(child).hovered;
            try ui.leaf(child, .{ .width = .px(100), .height = .px(100), .hit = true, .fill = 0xff808080 });
            ui.close();
            _ = try ui.end();
        }
    }
    try std.testing.expectEqual([2]bool{ false, true }, hovered);
    const p = ui.packet();
    try std.testing.expectEqual(Draw{ .push_clip = .{ .x0 = 0, .y0 = 0, .x1 = 50, .y1 = 50 } }, p[0]);
    try std.testing.expect(p[1] == .rect);
    try std.testing.expect(p[2] == .pop_clip);
}

fn scrollFrames(ui: *Ui, got: *[2]f32) !void {
    while (ui.needsFrame(0)) {
        try ui.begin(0);
        try ui.open(.none, .{});
        for (0..2) |i| {
            const id = ui.idIndex(@src(), i);
            got[i] += ui.interaction(id).scroll.y;
            try ui.leaf(id, .{ .width = .px(100), .height = .px(100), .scrollable = true });
        }
        ui.close();
        _ = try ui.end();
    }
}

test "scrolling goes to the scrollable box under the pointer, one box a frame" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var got: [2]f32 = .{ 0, 0 };
    const batch = [_]platform.Event{ scroll(0, 10, 10, 5), scroll(1, 10, 10, 7), scroll(2, 150, 10, 3) };
    try ui.feed(&batch);
    try scrollFrames(&ui, &got);
    // The first frame had no boxes yet: its scrolling went nowhere.
    try std.testing.expectEqual([2]f32{ 0, 0 }, got);
    // A second later: new gestures, each where it begins.
    const s = std.time.ns_per_s;
    try ui.feed(&.{ scroll(s, 10, 10, 5), scroll(s + 1, 10, 10, 7) });
    try scrollFrames(&ui, &got);
    try ui.feed(&.{scroll(3 * s, 150, 10, 3)});
    try scrollFrames(&ui, &got);
    try std.testing.expectEqual([2]f32{ 12, 3 }, got);
}

test "a scrolling gesture stays where it began until it pauses" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    var got: [2]f32 = .{ 0, 0 };
    try scrollFrames(&ui, &got);

    // Begun over the first box, it moves on over the second: still the first's.
    try ui.feed(&.{ scroll(1000 * ms, 10, 10, 4), scroll(1100 * ms, 150, 10, 4), scroll(1350 * ms, 150, 10, 4) });
    try scrollFrames(&ui, &got);
    try std.testing.expectEqual([2]f32{ 12, 0 }, got);
    // After a pause, over the second: the second's.
    try ui.feed(&.{scroll(1700 * ms, 150, 10, 2)});
    try scrollFrames(&ui, &got);
    try std.testing.expectEqual([2]f32{ 12, 2 }, got);
}

test "a resize lays the frame out again; a close is told once" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    const geo = try platform.Geometry.fromLogical(640, 300, .one);
    try ui.feed(&.{ .{ .time = 0, .kind = .{ .resize = geo } }, .{ .time = 0, .kind = .close } });
    try ui.begin(0);
    const id = ui.id(@src());
    try ui.leaf(id, .{ .width = .fill, .height = .px(10) });
    try std.testing.expect(ui.takeClose());
    try std.testing.expect(!ui.takeClose());
    _ = try ui.end();
    try std.testing.expectEqual(640, ui.rects.get(id).?.w);
}

var painted: Ui.Rect = .{};

fn paintCross(color: *const u32, p: *Ui.Painter, area: Ui.Rect) std.mem.Allocator.Error!void {
    painted = area;
    try p.line(.{ .x = area.x, .y = area.y }, .{ .x = area.x + area.w, .y = area.y + area.h }, 1, color.*);
}

/// Has the renderer's calls and counts them.
const FakeRenderer = struct {
    pub const Rect = struct { x0: f32, y0: f32, x1: f32, y1: f32 };
    pub const Style = struct { color: u32, radius: f32 = 0, border: f32 = 0 };
    pub const Box = struct { x0: i32, y0: i32, x1: i32, y1: i32 };
    calls: [6]u32 = @splat(0),
    depth: i32 = 0,
    faces: [2]u8 = .{ 0, 0 },

    pub fn rect(r: *FakeRenderer, _: Rect, _: Style) !void {
        r.calls[0] += 1;
    }
    pub fn line(r: *FakeRenderer, _: f32, _: f32, _: f32, _: f32, _: f32, _: u32) !void {
        r.calls[1] += 1;
    }
    pub fn text(r: *FakeRenderer, face: u8, _: f32, x: f32, _: f32, _: []const u8, _: u32) !f32 {
        r.calls[2] += 1;
        r.faces[face] += 1;
        return x;
    }
    pub fn pushClip(r: *FakeRenderer, _: Box) !void {
        r.calls[3] += 1;
        r.depth += 1;
    }
    pub fn popClip(r: *FakeRenderer) void {
        r.calls[4] += 1;
        r.depth -= 1;
    }
    pub fn shape(r: *FakeRenderer, _: *const font.Font.Shape, _: f32, _: f32, _: f32, _: u32) !void {
        r.calls[5] += 1;
    }
    pub const Photo = struct { offset: u32, width: u32, height: u32 };
    pub const Part = struct { x: u32, y: u32, width: u32, height: u32 };
    pub const Marks = struct { highlights: bool, shadows: bool, stripes: bool };
    pub fn photo(_: *FakeRenderer, _: Photo, _: Part, _: i32, _: i32, _: u32, _: u32, _: Marks) !void {}
    pub fn imageOnce(_: *FakeRenderer, _: u32, _: u32, _: []const u32, _: i32, _: i32, _: u32, _: u32) !void {}
};

test "an element's own drawing gets its box; the packet replays into a renderer" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    try ui.begin(0);
    try ui.open(.none, .{ .padding = .all(10), .clip = true, .fill = 0xff202020, .border = 1, .border_color = 0xff808080 });
    try ui.leaf(.none, .{ .width = .px(40), .height = .px(20), .paint = try ui.paintWith(u32, 0xffff0000, paintCross) });
    try ui.text(.none, .{ .data = "a" }, .{ .weight = .semibold });
    ui.close();
    _ = try ui.end();
    try std.testing.expectEqual(Ui.Rect{ .x = 10, .y = 10, .w = 40, .h = 20 }, painted);
    var r: FakeRenderer = .{};
    try draw.replay(ui.packet(), &r, [2]u8{ 0, 1 });
    try std.testing.expectEqual([6]u32{ 2, 1, 1, 1, 1, 0 }, r.calls);
    try std.testing.expectEqual(0, r.depth);
    try std.testing.expectEqual([2]u8{ 0, 1 }, r.faces);
}

test "a headless platform drives the frames: two clicks, then nothing to wait for" {
    const fx = try Fixture.init();
    const gpa = std.testing.allocator;
    var h = try platform.Headless.init(gpa, try .fromLogical(400, 300, .one));
    defer h.deinit();
    const p = h.platform();
    for ([_]u64{ 10, 20 }) |t| {
        try h.push(t * ms, .{ .pointer_button = .{ .pos = .{ .x = 10, .y = 10 }, .button = .left, .pressed = true } });
        try h.push(t * ms + 1, .{ .pointer_button = .{ .pos = .{ .x = 10, .y = 10 }, .button = .left, .pressed = false } });
    }
    var ui = try fx.ui(gpa, 400, 300, 1);
    defer ui.deinit();
    var s: Scene = .{};
    var clicks: u32 = 0;
    var buf: [8]platform.Event = undefined;
    while (true) {
        while (ui.needsFrame(p.now())) {
            try s.frame(&ui, p.now());
            if (s.a.clicks > 0) clicks += 1;
        }
        const batch = p.wait(&buf, ui.timeout(p.now())) catch break;
        try ui.feed(batch.events);
    }
    try std.testing.expectEqual(2, clicks);
}

/// A scene and events made from bytes; every frame checked.
fn session(gpa: std.mem.Allocator, bytes: []const u8) !void {
    const fx = try Fixture.init();
    var r: Reader = .{ .bytes = bytes };
    var ui = try fx.ui(gpa, 64 + @as(u32, r.byte()), 64 + @as(u32, r.byte()), 1 + r.byte() % 2);
    defer ui.deinit();
    var specs: [24]u8 = undefined;
    for (&specs) |*v| v.* = r.byte();
    var t: u64 = 0;
    var ops: u32 = 0;
    while (!r.done() and ops < 64) : (ops += 1) {
        t += @as(u64, r.byte()) * ms;
        const x: f32 = @floatFromInt(r.byte());
        const y: f32 = @floatFromInt(r.byte());
        const e: platform.event.Kind = switch (r.byte() % 9) {
            0 => .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } },
            1, 2 => |k| .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = if (r.byte() % 4 == 0) .right else .left, .pressed = k == 1 } },
            3 => .{ .key = .{ .key = if (r.byte() % 2 == 0) .tab else .a, .action = .press, .mods = .{ .shift = x > 128 } } },
            4 => .{ .scroll = .{ .pos = .{ .x = x, .y = y }, .delta = .{ .x = 0, .y = 3 }, .source = .wheel } },
            5 => .{ .text = piece("x") },
            6 => .{ .resize = try .fromLogical(1 + @as(u32, r.byte()), 1 + @as(u32, r.byte()), .one) },
            7 => .pointer_leave,
            else => .close,
        };
        try ui.feed(&.{.{ .time = t, .kind = e }});
        var frames: u32 = 0;
        while (ui.needsFrame(t)) : (frames += 1) {
            if (frames > 8) @panic("frames never settle");
            try ui.begin(t);
            try buildFrom(&ui, &specs);
            _ = ui.takeKey();
            _ = try ui.end();
            try check(&ui);
        }
    }
}

const Reader = struct {
    bytes: []const u8,
    at: usize = 0,

    fn byte(r: *Reader) u8 {
        if (r.at >= r.bytes.len) return 0;
        defer r.at += 1;
        return r.bytes[r.at];
    }

    fn done(r: *const Reader) bool {
        return r.at >= r.bytes.len;
    }
};

fn buildFrom(ui: *Ui, specs: []const u8) !void {
    var depth: u32 = 0;
    for (specs, 0..) |v, i| {
        const id = ui.idIndex(@src(), i);
        const size: Ui.Size = switch (v % 4) {
            0 => .px(@floatFromInt(v / 4)),
            1 => .fit_content,
            2 => .flex(@floatFromInt(1 + v % 3)),
            else => .{ .grow = .{ .min = 5, .max = 40 } },
        };
        const el: Ui.Element = .{
            .width = size,
            .height = if (v & 0x10 != 0) .fill else .px(12),
            .direction = if (v & 0x20 != 0) .column else .row,
            .hit = v & 0x40 != 0,
            .focusable = v & 0x80 != 0,
            .scrollable = v & 0x08 != 0,
            .clip = v & 0x04 != 0,
            .fill = 0xff000000 | @as(u32, v),
            .padding = .all(@floatFromInt(v % 3)),
            .gap = @floatFromInt(v % 5),
        };
        _ = ui.interaction(id);
        if (v % 7 == 0) {
            try ui.textIn(id, .{ .data = "Ab" }, .{}, el);
        } else if (v % 5 == 0 and depth > 0) {
            ui.close();
            depth -= 1;
        } else if (v % 3 == 0) {
            try ui.open(id, el);
            depth += 1;
            _ = try ui.state(u16, id, v);
        } else try ui.leaf(id, el);
    }
    while (depth > 0) : (depth -= 1) ui.close();
}

fn check(ui: *Ui) !void {
    var depth: i32 = 0;
    for (ui.packet()) |d| switch (d) {
        .push_clip => depth += 1,
        .pop_clip => {
            depth -= 1;
            if (depth < 0) @panic("clip popped too soon");
        },
        .rect => |v| inline for (.{ v.area.x0, v.area.y0, v.area.x1, v.area.y1 }) |f| if (!std.math.isFinite(f)) @panic("rect not finite"),
        .text => |v| if (!std.math.isFinite(v.x) or !std.math.isFinite(v.y)) @panic("text not finite"),
        .line, .shape, .photo => {},
        .image => |v| if (v.pixels.len != @as(usize, v.width) * v.height) @panic("image not its size"),
    };
    if (depth != 0) @panic("clips unbalanced");
    if (ui.focus != .none and !ui.seen.contains(ui.focus)) @panic("focus on a box not shown");
    if (ui.stats.duplicate_ids != 0) @panic("duplicate ids");
}

const seeds = [_][]const u8{
    "\x80\x60\x01" ++ "\x41\x93\xc0\x13\x46\x07\xd3\x55\x42\x81\xa6\x15\x2c\x93\x0a\x47\x11\x60\xe1\x33\x27\x99\x04\x0f" ++ "\x01\x0a\x0a\x00\x02\x0a\x0a\x01\x03\x0a\x0a\x02\x00\x0a\x0a\x03\x01\x0a\x0a\x03\x00\x14\x14\x04",
    "\x10\x10\x00" ++ "\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3\xc3" ++ "\x00\x05\x05\x03\x00\x05\x05\x03\x00\x05\x05\x06\x09\x09\x00\x05\x05\x05",
};

test "fuzz: scenes and events from bytes keep every frame sound" {
    try core.testing.fuzzParser(session, &seeds);
}

test "frames survive every failed allocation" {
    for (seeds) |s| try core.testing.expectAllocationFailureSafe(session, s);
}

test "a float kept within is cut as the element it is written in, and lies under the others" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    try ui.feed(&.{motion(0, 10, 45)});
    var hovered = false;
    for (0..2) |_| {
        try ui.begin(0);
        // A view from y 50, scrolled by 20: its cell begins above it.
        try ui.open(.none, .{ .direction = .column });
        try ui.leaf(.none, .{ .width = .px(100), .height = .px(50) });
        try ui.open(.none, .{ .width = .px(100), .height = .px(100), .clip = true, .direction = .column, .scroll = .{ .y = 20 } });
        try ui.open(.none, .{ .width = .px(100), .height = .px(60) });
        try ui.leaf(.none, .{ .width = .px(10), .height = .px(10), .fill = 0xff0000ff, .float = .{ .at = .{ .start, .start } } });
        const mark = ui.id(@src());
        hovered = ui.interaction(mark).hovered;
        try ui.leaf(mark, .{ .width = .px(40), .height = .px(40), .hit = true, .fill = 0xff00ff00, .float = .{ .within = true, .at = .{ .start, .start } } });
        ui.close();
        ui.close();
        ui.close();
        _ = try ui.end();
    }
    // Above the view it is not there for the pointer.
    try std.testing.expect(!hovered);
    const p = ui.packet();
    var at: ?usize = null;
    for (p, 0..) |cmd, i| if (cmd == .rect and cmd.rect.color == 0xff00ff00) {
        at = i;
    };
    try std.testing.expectEqual(Draw{ .push_clip = .{ .x0 = 0, .y0 = 50, .x1 = 100, .y1 = 150 } }, p[at.? - 1]);
    try std.testing.expect(p[at.? + 1] == .pop_clip);
    // The free one was written before it, and is over it.
    try std.testing.expectEqual(@as(u32, 0xff0000ff), p[p.len - 1].rect.color);
}

/// A list 100 tall of 5000, and a slider's like box: turns of a window at 60 frames a second.
const Coasting = struct {
    ui: *Ui,
    now: u64 = 1000 * ms,
    offset: f32 = 0,
    pushed: f32 = 0,

    fn turn(c: *Coasting) !void {
        c.ui.turn();
        var n: usize = 0;
        while (c.ui.needsFrame(c.now)) : (n += 1) {
            if (n > 8) return error.NeverSettles;
            try c.ui.begin(c.now);
            try c.ui.open(.none, .{ .direction = .column });
            const list = c.ui.id(@src());
            const s = try widgets.scroll(c.ui, list, .{ .width = .px(100), .height = .px(100) });
            c.offset = s.offset;
            try c.ui.leaf(.none, .{ .width = .px(100), .height = .px(5000) });
            try s.end();
            const knob = c.ui.id(@src());
            c.pushed += c.ui.interaction(knob).pushed.y;
            try c.ui.leaf(knob, .{ .width = .px(100), .height = .px(50), .hit = true, .wheel = true, .wheel_zone = .{ .at = 0.5, .half = 50 } });
            c.ui.close();
            _ = try c.ui.end();
        }
    }

    fn pass(c: *Coasting, turns: usize) !void {
        for (0..turns) |_| {
            c.now += 16 * ms;
            try c.turn();
        }
    }

    fn send(c: *Coasting, y: f32, dy: f32, stop: bool) !void {
        c.now += 10 * ms;
        try c.ui.feed(&.{.{ .time = c.now, .kind = .{ .scroll = .{ .pos = .{ .x = 50, .y = y }, .delta = .{ .x = 0, .y = dy }, .source = .finger, .stop = stop, .inverted = true, .device_ms = @truncate(c.now / ms) } } }});
        try c.turn();
    }

    /// Fingers move by 10 every 10 ms, eight times, then lift.
    fn flick(c: *Coasting, y: f32) !void {
        for (0..8) |_| try c.send(y, 10, false);
        try c.send(y, 0, true);
    }
};

test "a list goes on when the fingers lift, slows down and stops; resting them or a press stops it" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    ui.animate = true;
    var c: Coasting = .{ .ui = &ui };
    try c.pass(2);

    try c.flick(50);
    const at_lift = c.offset;
    try std.testing.expect(at_lift >= 80 * Ui.finger_travel);
    try c.pass(4);
    const soon = c.offset - at_lift;
    try std.testing.expect(soon > 20);
    try c.pass(200);
    const rest = c.offset;
    // 1000 a second for 325 ms at 1/e.
    try std.testing.expectApproxEqAbs(at_lift + 1000 * 0.325 * Ui.finger_travel, rest, 12);
    // Still: nothing asks for a frame.
    try std.testing.expectEqual(null, ui.timeout(c.now));
    try c.pass(4);
    try std.testing.expectEqual(rest, c.offset);

    try c.flick(50);
    try c.pass(2);
    try ui.feed(&.{.{ .time = c.now, .kind = .hold }});
    try c.pass(1);
    const held = c.offset;
    try c.pass(10);
    try std.testing.expectEqual(held, c.offset);

    try c.flick(50);
    try c.pass(2);
    try ui.feed(&.{button(c.now, 50, 50, true)});
    try c.pass(1);
    const pressed = c.offset;
    try c.pass(10);
    try std.testing.expectEqual(pressed, c.offset);
    try ui.feed(&.{button(c.now, 50, 50, false)});
    try c.pass(1);

    // Fingers that stood still before they lifted leave nothing.
    for (0..8) |_| try c.send(50, 10, false);
    c.now += 200 * ms;
    try c.send(50, 0, true);
    const stood = c.offset;
    try c.pass(10);
    try std.testing.expectEqual(stood, c.offset);

    // Animations reduced: it stops with the fingers.
    ui.animate = false;
    try c.flick(50);
    const reduced = c.offset;
    try c.pass(10);
    try std.testing.expectEqual(reduced, c.offset);
}

test "a list at its end stops there; a slider follows the fingers and never goes on" {
    const fx = try Fixture.init();
    var ui = try fx.ui(std.testing.allocator, 400, 300, 1);
    defer ui.deinit();
    ui.animate = true;
    var c: Coasting = .{ .ui = &ui };
    try c.pass(2);
    try c.send(50, 2700, false);
    c.now += 400 * ms;
    try c.flick(50);
    try c.pass(6);
    try std.testing.expectEqual(4900, c.offset);
    try std.testing.expectEqual(null, ui.coast);

    c.now += 400 * ms;
    try c.flick(125);
    // Natural scrolling: down for the content is up for the fingers.
    try std.testing.expectEqual(-80, c.pushed);
    try c.pass(10);
    try std.testing.expectEqual(-80, c.pushed);
}
