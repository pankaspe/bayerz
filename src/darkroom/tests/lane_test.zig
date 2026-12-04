const std = @import("std");
const testing = std.testing;
const platform = @import("bz_platform");
const Lane = @import("../Lane.zig").Lane;

/// Waits for `go`, then doubles its number.
const Task = struct {
    n: u32,
    go: *std.atomic.Value(bool),
    out: u32 = 0,

    pub fn run(t: *Task) void {
        while (!t.go.load(.acquire)) std.atomic.spinLoopHint();
        t.out = t.n * 2;
    }
};

fn waitTake(l: *Lane(Task)) !Task {
    var tries: u32 = 0;
    while (tries < 5000) : (tries += 1) {
        if (l.take()) |t| return t;
        try std.Io.sleep(testing.io, .fromMilliseconds(1), .awake);
    }
    return error.NeverDone;
}

test "a lane runs one task at a time off the caller's thread, hands it back once, wakes the window" {
    var headless = try platform.Headless.init(testing.allocator, try platform.Geometry.fromLogical(4, 3, .one));
    defer headless.deinit();
    var l: Lane(Task) = .{ .io = testing.io };
    l.setWake(headless.platform());
    try l.start();
    var go: std.atomic.Value(bool) = .init(false);
    try testing.expect(!l.busy());
    l.give(.{ .n = 21, .go = &go });
    // Running, held: busy, looked at, not yet done.
    try testing.expect(l.busy());
    try testing.expectEqual(21, l.current().?.n);
    try testing.expectEqual(null, l.take());
    go.store(true, .release);
    const done = try waitTake(&l);
    try testing.expectEqual(42, done.out);
    try testing.expect(headless.woken.load(.acquire));
    try testing.expect(!l.busy());
    try testing.expectEqual(null, l.take());
    try testing.expectEqual(null, l.current());
    // Again.
    l.give(.{ .n = 5, .go = &go });
    try testing.expectEqual(10, (try waitTake(&l)).out);
    try testing.expectEqual(null, l.stop());
}

test "stopping a lane waits for its task and hands back what was not taken" {
    var l: Lane(Task) = .{ .io = testing.io };
    try l.start();
    var go: std.atomic.Value(bool) = .init(true);
    l.give(.{ .n = 3, .go = &go });
    const left = l.stop().?;
    // Done before the thread ended, or never started: either way the caller's.
    try testing.expectEqual(3, left.n);
    try testing.expect(!l.busy());
    // A lane never started stops at once.
    var idle: Lane(Task) = .{ .io = testing.io };
    try testing.expectEqual(null, idle.stop());
}
