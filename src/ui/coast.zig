//! What the fingers leave behind on a touchpad: how fast they went when they lifted
//! (`Track`), and the scrolling that goes on from there, slowing down (`Coast`).

const std = @import("std");
const Point = @import("layout.zig").Point;

/// The speed falls to 1/e in this long.
pub const slowing_ms: f32 = 325;
/// Slower than this at the end (logical pixels a second) nothing goes on.
pub const least_speed: f32 = 80;
/// It is still once this slow.
pub const still_speed: f32 = 12;
/// No faster than this, whatever the fingers did.
pub const most_speed: f32 = 8000;
/// The speed is that of this last stretch.
const window_ms = 90;
/// Fingers that stood this long before they lifted leave nothing.
const rest_ms = 60;

/// The last movements of a gesture, by the device's clock (milliseconds, it may wrap).
pub const Track = struct {
    const capacity = 16;
    const Sample = struct { at: u32 = 0, delta: Point = .{} };

    samples: [capacity]Sample = @splat(.{}),
    len: usize = 0,

    pub fn add(t: *Track, at: u32, delta: Point) void {
        if (t.len > 0 and at -% t.samples[t.len - 1].at > rest_ms) t.len = 0;
        if (t.len == capacity) {
            std.mem.copyForwards(Sample, t.samples[0 .. capacity - 1], t.samples[1..]);
            t.len -= 1;
        }
        t.samples[t.len] = .{ .at = at, .delta = delta };
        t.len += 1;
    }

    /// Logical pixels a second, for fingers lifted at `at`; null when too slow to go on.
    pub fn speed(t: *const Track, at: u32) ?Point {
        if (t.len < 2) return null;
        const last = t.samples[t.len - 1].at;
        if (at -% last > rest_ms) return null;
        var first = t.len - 1;
        while (first > 0 and last -% t.samples[first - 1].at <= window_ms) first -= 1;
        const span: f32 = @floatFromInt(last -% t.samples[first].at);
        if (span <= 0) return null;
        // A movement is what came before its time: the first one's is outside the stretch.
        var sum: Point = .{};
        for (t.samples[first + 1 .. t.len]) |s| {
            sum.x += s.delta.x;
            sum.y += s.delta.y;
        }
        const v: Point = .{ .x = sum.x / span * 1000, .y = sum.y / span * 1000 };
        const size = std.math.hypot(v.x, v.y);
        if (!std.math.isFinite(size) or size < least_speed) return null;
        const k = @min(1, most_speed / size);
        return .{ .x = v.x * k, .y = v.y * k };
    }
};

/// Scrolling that goes on from `speed`, begun at `since` (nanoseconds).
pub const Coast = struct {
    speed: Point,
    since: u64,
    /// How far it went as last told.
    told: Point = .{},

    /// What it moved since the last step.
    pub fn step(c: *Coast, now: u64) Point {
        const far = slowing_ms / 1000 * (1 - c.left(now));
        const at: Point = .{ .x = c.speed.x * far, .y = c.speed.y * far };
        defer c.told = at;
        return .{ .x = at.x - c.told.x, .y = at.y - c.told.y };
    }

    pub fn still(c: *const Coast, now: u64) bool {
        return std.math.hypot(c.speed.x, c.speed.y) * c.left(now) < still_speed;
    }

    /// The share of its speed left.
    fn left(c: *const Coast, now: u64) f32 {
        const ms = @as(f64, @floatFromInt(now -| c.since)) / std.time.ns_per_ms;
        return @floatCast(@exp(-ms / slowing_ms));
    }
};
