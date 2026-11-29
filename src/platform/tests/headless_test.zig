const std = @import("std");
const platform = @import("../root.zig");
const testing = std.testing;
const gpa = testing.allocator;
const Allocator = std.mem.Allocator;
const Headless = platform.Headless;
const Event = platform.Event;
const ms = std.time.ns_per_ms;

fn small() !Headless {
    return Headless.init(gpa, try platform.Geometry.fromLogical(4, 3, .one));
}

test "the headless platform keeps the contract" {
    var h = try small();
    defer h.deinit();
    var report: platform.conformance.Report = .{};
    platform.conformance.check(gpa, h.platform(), &report) catch |e| {
        std.log.err("conformance: {s}", .{report.what});
        return e;
    };
    try testing.expectEqualStrings("Bayerz — conformance", h.title.items);
    try testing.expectEqual(platform.Cursor.default, h.cursor);
    try testing.expectEqual(@as(usize, 2), h.frames.items.len);
}

test "scripted events arrive at their time, in order, the clock following them" {
    var h = try small();
    defer h.deinit();
    const p = h.platform();
    try h.push(20 * ms, .close);
    try h.push(10 * ms, .{ .pointer_motion = .{ .pos = .{ .x = 1, .y = 2 } } });
    try h.push(10 * ms, .{ .focus = true });
    var buf: [8]Event = undefined;
    // Nothing is due yet: a poll returns empty, the clock stays.
    try testing.expectEqual(@as(usize, 0), (try p.wait(&buf, 0)).events.len);
    try testing.expectEqual(@as(u64, 0), p.now());
    // A timeout shorter than the next event moves the clock by the timeout.
    try testing.expectEqual(@as(usize, 0), (try p.wait(&buf, 4 * ms)).events.len);
    try testing.expectEqual(@as(u64, 4 * ms), p.now());
    // Equal times keep the order they were pushed in.
    const b = try p.wait(&buf, null);
    try testing.expectEqual(@as(usize, 2), b.events.len);
    try testing.expect(b.events[0].kind == .pointer_motion);
    try testing.expect(b.events[1].kind == .focus);
    try testing.expectEqual(@as(u64, 10 * ms), p.now());
    const c = try p.wait(&buf, null);
    try testing.expect(c.events[0].kind == .close);
    try testing.expectEqual(@as(u64, 20 * ms), c.events[0].time);
    // The script is over: waiting forever would never end.
    try testing.expectError(error.Disconnected, p.wait(&buf, null));
    try testing.expectEqual(@as(usize, 0), (try p.wait(&buf, 5 * ms)).events.len);
}

test "events that do not fit stay queued" {
    var h = try small();
    defer h.deinit();
    for (0..5) |i| try h.push(0, .{ .key = .{ .key = .a, .action = .press, .scancode = @intCast(i) } });
    var buf: [2]Event = undefined;
    var seen: u32 = 0;
    while (seen < 5) {
        const b = try h.platform().wait(&buf, 0);
        try testing.expect(b.events.len > 0);
        for (b.events) |e| {
            try testing.expectEqual(seen, e.kind.key.scancode);
            seen += 1;
        }
    }
}

test "a wake ends a wait once, and does not stand for an event" {
    var h = try small();
    defer h.deinit();
    const p = h.platform();
    try h.push(50 * ms, .close);
    var buf: [4]Event = undefined;
    p.wake();
    const b = try p.wait(&buf, null);
    try testing.expect(b.woken);
    try testing.expectEqual(@as(usize, 0), b.events.len);
    try testing.expectEqual(@as(u64, 0), p.now());
    const c = try p.wait(&buf, null);
    try testing.expect(!c.woken);
    try testing.expect(c.events[0].kind == .close);
}

test "a wake from another thread is seen" {
    var h = try small();
    defer h.deinit();
    const p = h.platform();
    const t = try std.Thread.spawn(.{}, platform.Platform.wake, .{p});
    t.join();
    var buf: [1]Event = undefined;
    try testing.expect((try p.wait(&buf, 0)).woken);
}

test "a resize changes the size frames must have" {
    var h = try small();
    defer h.deinit();
    const p = h.platform();
    const bigger = try platform.Geometry.fromLogical(5, 3, .integer(2));
    try h.push(1, .{ .resize = bigger });
    var buf: [4]Event = undefined;
    _ = try p.wait(&buf, null);
    try testing.expectEqual(bigger, p.windowGeometry());
    var pixels: [12]u32 = @splat(0);
    try testing.expectError(error.FrameSize, p.present(.{ .width = 4, .height = 3, .stride = 4, .pixels = &pixels }));
    var big: [60]u32 = @splat(0);
    try p.present(.{ .width = 10, .height = 6, .stride = 10, .pixels = &big });
}

test "a frame with a wider stride is kept packed" {
    var h = try small();
    defer h.deinit();
    var pixels: [3 * 6]u32 = undefined;
    for (&pixels, 0..) |*px, i| px.* = @intCast(i);
    try h.platform().present(.{ .width = 4, .height = 3, .stride = 6, .pixels = pixels[0 .. 2 * 6 + 4] });
    const f = h.frames.items[0];
    try testing.expectEqualSlices(u32, &.{ 0, 1, 2, 3, 6, 7, 8, 9, 12, 13, 14, 15 }, f.pixels);
}

test "the script refuses events that break the contract" {
    var h = try small();
    defer h.deinit();
    try testing.expectError(error.InvalidEvent, h.push(0, .{ .pointer_motion = .{ .pos = .{ .x = std.math.nan(f32), .y = 0 } } }));
    try testing.expectError(error.InvalidEvent, h.push(0, .{ .zoom = .{ .pos = .{ .x = 0, .y = 0 }, .factor = 0 } }));
    try testing.expectError(error.InvalidEvent, h.push(0, .{ .scroll = .{ .pos = .{ .x = 0, .y = 0 }, .delta = .{ .x = std.math.inf(f32), .y = 0 }, .source = .wheel } }));
    try testing.expectError(error.InvalidEvent, h.push(0, .{ .text = .{} }));
    try testing.expectError(error.InvalidEvent, h.push(0, .{ .resize = .{ .physical = .{ .w = 0, .h = 1 }, .scale = .one } }));
    try testing.expectError(error.InvalidEvent, h.push(0, .frame_ready));
    try h.push(10, .close);
    var buf: [1]Event = undefined;
    _ = try h.platform().wait(&buf, null);
    try testing.expectError(error.InvalidEvent, h.push(5, .close));
}

test "scripted text arrives sanitised, in pieces" {
    var h = try small();
    defer h.deinit();
    try h.pushText(0, "ciao\x1b, perché \xff");
    var buf: [4]Event = undefined;
    const b = try h.platform().wait(&buf, 0);
    try testing.expectEqual(@as(usize, 1), b.events.len);
    try testing.expectEqualStrings("ciao, perché \u{FFFD}", b.events[0].kind.text.slice());
}

test "another program's clipboard is read sanitised" {
    var h = try small();
    defer h.deinit();
    const p = h.platform();
    try testing.expect(try p.readClipboard(gpa) == null);
    try h.setForeignClipboard("a\x00b\r\n\xfe");
    const got = (try p.readClipboard(gpa)).?;
    defer gpa.free(got);
    try testing.expectEqualStrings("ab\n\u{FFFD}", got);
    try testing.expectError(error.InvalidText, p.setClipboard("\xff"));
}

test "a frame is written as a PNG of its size" {
    var h = try small();
    defer h.deinit();
    var pixels: [12]u32 = @splat(0xff102030);
    try h.platform().present(.{ .width = 4, .height = 3, .stride = 4, .pixels = &pixels });
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try h.writePng(testing.io, 0, &out.writer);
    const png = out.written();
    try testing.expectEqualSlices(u8, "\x89PNG\r\n\x1a\n", png[0..8]);
    try testing.expectEqual(@as(u32, 4), std.mem.readInt(u32, png[16..20], .big));
    try testing.expectEqual(@as(u32, 3), std.mem.readInt(u32, png[20..24], .big));
}

/// A UI in miniature: paints the window grey, and white under the last click; redraws only
/// after an event, and only when a frame may be shown.
fn tinyUi(h: *Headless) !void {
    const p = h.platform();
    var buf: [8]Event = undefined;
    var dirty = true;
    var ready = true;
    var click: ?platform.Point = null;
    var pixels: std.ArrayList(u32) = .empty;
    defer pixels.deinit(h.gpa);
    while (true) {
        if (dirty and ready) {
            const g = p.windowGeometry();
            try pixels.resize(h.gpa, @as(usize, g.physical.w) * g.physical.h);
            @memset(pixels.items, 0xff808080);
            if (click) |c| {
                const at = g.scale.pointToPhysical(c);
                const x: u32 = @intFromFloat(@floor(at.x));
                const y: u32 = @intFromFloat(@floor(at.y));
                if (x < g.physical.w and y < g.physical.h) pixels.items[y * g.physical.w + x] = 0xffffffff;
            }
            try p.present(.{ .width = g.physical.w, .height = g.physical.h, .stride = g.physical.w, .pixels = pixels.items });
            dirty = false;
            ready = false;
        }
        const b = p.wait(&buf, null) catch |e| switch (e) {
            error.Disconnected => return,
        };
        for (b.events) |e| switch (e.kind) {
            .frame_ready => ready = true,
            .pointer_button => |pb| if (pb.pressed) {
                click = pb.pos;
                dirty = true;
            },
            .resize, .scale => dirty = true,
            .close => return,
            else => {},
        };
    }
}

test "a scripted session gives the frames a UI drew" {
    var h = try small();
    defer h.deinit();
    try h.push(10 * ms, .{ .pointer_button = .{ .pos = .{ .x = 2.5, .y = 1.2 }, .button = .left, .pressed = true } });
    try h.push(20 * ms, .{ .pointer_motion = .{ .pos = .{ .x = 0, .y = 0 } } });
    try h.push(30 * ms, .{ .scale = try platform.Geometry.fromLogical(4, 3, .integer(2)) });
    try h.push(40 * ms, .close);
    try tinyUi(&h);
    // The first frame, the click, the new scale; the motion drew nothing.
    try testing.expectEqual(@as(usize, 3), h.frames.items.len);
    const f1 = h.frames.items[1];
    try testing.expectEqual(@as(u64, 10 * ms), f1.time);
    try testing.expectEqual(@as(u32, 0xffffffff), f1.pixels[1 * 4 + 2]);
    try testing.expectEqual(@as(u32, 0xff808080), f1.pixels[0]);
    const f2 = h.frames.items[2];
    try testing.expectEqual(@as(u32, 8), f2.width);
    try testing.expectEqual(@as(u32, 0xffffffff), f2.pixels[2 * 8 + 5]);
}

fn session(a: Allocator) !void {
    var h = try Headless.init(a, try platform.Geometry.fromLogical(4, 3, .one));
    defer h.deinit();
    try h.push(10 * ms, .{ .pointer_button = .{ .pos = .{ .x = 1, .y = 1 }, .button = .left, .pressed = true } });
    try h.pushText(15 * ms, "è");
    try h.push(40 * ms, .close);
    try h.platform().setTitle("t");
    try h.platform().setClipboard("x");
    tinyUi(&h) catch |e| switch (e) {
        error.FrameSize, error.FrameNotReady => unreachable,
        else => |other| return other,
    };
}

test "the headless platform frees everything when allocations fail" {
    try testing.checkAllAllocationFailures(gpa, session, .{});
}

test "headless keeps the UI's bar, counts a minimise, toggles maximised and says so next" {
    var h = try Headless.init(gpa, try platform.Geometry.fromLogical(800, 600, .one));
    defer h.deinit();
    const p = h.platform();
    var chrome: platform.Chrome = .{ .bar = .{ .w = 800, .h = 36 } };
    chrome.addHole(.{ .w = 40, .h = 36 });
    p.setChrome(&chrome);
    try testing.expectEqual(1, h.chrome.hole_count);
    try testing.expect(h.chrome.isCaption(.{ .x = 100, .y = 10 }));
    p.windowAction(.minimize);
    try testing.expectEqual(1, h.minimized);
    try testing.expect(!p.windowState().maximized);
    p.windowAction(.toggle_maximize);
    try testing.expect(p.windowState().maximized);
    var buf: [4]platform.Event = undefined;
    const got = try p.wait(&buf, 0);
    try testing.expectEqual(1, got.events.len);
    try testing.expect(got.events[0].kind.window_state.maximized);
    // A scripted state is the state once handed out.
    try h.push(5, .{ .window_state = .{ .tiled = true } });
    _ = try p.wait(&buf, null);
    try testing.expect(p.windowState().tiled);
    try testing.expect(!p.windowState().maximized);
}
