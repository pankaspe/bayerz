const std = @import("std");
const platform = @import("../root.zig");
const Headless = platform.Headless;
const Zoom = platform.Zoom;
const testing = std.testing;

test "the interface larger: fewer logical pixels of the same buffer, the pointer in them" {
    var h = try Headless.init(testing.allocator, try .fromLogical(1200, 900, .{ .per120 = 150 }));
    defer h.deinit();
    var z: Zoom = .{ .under = h.platform(), .percent = 125 };
    const p = z.platform();
    const g = p.windowGeometry();
    try testing.expectEqual(188, g.scale.per120);
    try testing.expectEqual(1500, g.physical.w);
    try testing.expectApproxEqAbs(957.4, g.logical().w, 0.1);

    try h.push(1, .{ .pointer_enter = .{ .pos = .{ .x = 1200, .y = 900 } } });
    try h.push(1, .{ .pointer_button = .{ .pos = .{ .x = 1200, .y = 900 }, .button = .left, .pressed = true } });
    try h.push(1, .{ .scroll = .{ .pos = .{ .x = 1200, .y = 900 }, .delta = .{ .x = 0, .y = 1200 }, .steps = .{ .x = 0, .y = 1 }, .source = .wheel } });
    try h.push(1, .{ .zoom = .{ .pos = .{ .x = 1200, .y = 900 }, .factor = 2 } });
    try h.push(1, .{ .resize = try .fromLogical(600, 400, .{ .per120 = 150 }) });
    var buf: [8]platform.Event = undefined;
    const e = (try p.wait(&buf, null)).events;
    // The window's far corner is the UI's.
    const l = g.logical();
    for ([_]platform.Point{ e[0].kind.pointer_enter.pos, e[1].kind.pointer_button.pos, e[2].kind.scroll.pos, e[3].kind.zoom.pos }) |pos| {
        try testing.expectApproxEqAbs(l.w, pos.x, 0.01);
        try testing.expectApproxEqAbs(l.h, pos.y, 0.01);
    }
    try testing.expectApproxEqAbs(l.w, e[2].kind.scroll.delta.y, 0.01);
    try testing.expectEqual(1, e[2].kind.scroll.steps.y);
    try testing.expectEqual(2, e[3].kind.zoom.factor);
    try testing.expectEqual(188, e[4].kind.resize.scale.per120);
    try testing.expectEqual(750, e[4].kind.resize.physical.w);
}

test "the UI's bar is told to the window in the window's pixels" {
    var h = try Headless.init(testing.allocator, try .fromLogical(1200, 900, .one));
    defer h.deinit();
    var z: Zoom = .{ .under = h.platform(), .percent = 150 };
    var c: platform.Chrome = .{ .bar = .{ .w = 800, .h = 36 }, .maximize = .{ .x = 700, .w = 40, .h = 36 } };
    c.addHole(.{ .x = 10, .w = 100, .h = 36 });
    z.platform().setChrome(&c);
    try testing.expectEqual(platform.Platform.Rect{ .w = 1200, .h = 54 }, h.chrome.bar.?);
    try testing.expectEqual(platform.Platform.Rect{ .x = 1050, .w = 60, .h = 54 }, h.chrome.maximize.?);
    try testing.expectEqual(platform.Platform.Rect{ .x = 15, .w = 150, .h = 54 }, h.chrome.holes[0]);
}

test "a scale past what is drawn stays within it" {
    const g = try platform.Geometry.fromPhysical(800, 600, .{ .per120 = 960 });
    try testing.expectEqual(960, Zoom.zoomed(g, 150).scale.per120);
    const small = try platform.Geometry.fromPhysical(800, 600, .{ .per120 = 30 });
    try testing.expectEqual(30, Zoom.zoomed(small, 90).scale.per120);
}
