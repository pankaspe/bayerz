//! Short eased motion: how far something is on its way (`Slide`), a list brought to a row
//! (`Glide`), and the last picture of what was closed (`Ghost`), so what a program closes is
//! gone at once for the pointer and the keys and only its picture lingers.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Draw = @import("draw.zig").Draw;
const Rect = @import("layout.zig").Rect;
const Id = @import("id.zig").Id;

/// A part unfolding or folding.
pub const fold_ns = 150 * std.time.ns_per_ms;
/// A menu or a sheet coming and going.
pub const pop_ns = 110 * std.time.ns_per_ms;
/// The least time between two steps.
pub const step_ns = 8 * std.time.ns_per_ms;
/// How far above its place a menu or a sheet starts, logical pixels.
pub const pop_rise = 6;

/// Fast out, slow in.
pub fn ease(f: f32) f32 {
    const g = 1 - std.math.clamp(f, 0, 1);
    return 1 - g * g * g;
}

/// A share going from one value to another.
pub const Slide = struct {
    from: f32,
    to: f32,
    since: u64 = 0,
    length: u64 = fold_ns,

    pub fn rest(v: f32) Slide {
        return .{ .from = v, .to = v };
    }

    pub fn at(s: Slide, now: u64) f32 {
        const gone = now -| s.since;
        if (s.from == s.to or gone >= s.length) return s.to;
        return s.from + (s.to - s.from) * ease(@as(f32, @floatFromInt(gone)) / @as(f32, @floatFromInt(s.length)));
    }

    pub fn moving(s: Slide, now: u64) bool {
        return s.from != s.to and now -| s.since < s.length;
    }

    /// Turned towards `to` from wherever it is.
    pub fn aim(s: *Slide, to: f32, now: u64) void {
        if (s.to == to) return;
        s.* = .{ .from = s.at(now), .to = to, .since = now, .length = s.length };
    }
};

/// The way to a place that itself moves (a row of a list whose parts fold): each step covers a
/// share of what is left, the last all of it.
pub const Glide = struct {
    slide: ?Slide = null,
    last: f32 = 0,

    /// The share of what is left to cover now; 1 at the end.
    pub fn step(g: *Glide, now: u64) f32 {
        if (g.slide == null) g.slide = .{ .from = 0, .to = 1, .since = now };
        const v = g.slide.?.at(now);
        defer g.last = v;
        if (v >= 1 or g.last >= 1) return 1;
        return (v - g.last) / (1 - g.last);
    }
};

/// A part of a frame's packet, kept after the frame is gone.
pub const Ghost = struct {
    memory: std.heap.ArenaAllocator,
    draws: []const Draw,
    /// Where it was, whole (logical).
    rect: Rect,

    pub fn of(gpa: Allocator, draws: []const Draw, rect: Rect) Allocator.Error!Ghost {
        var memory: std.heap.ArenaAllocator = .init(gpa);
        errdefer memory.deinit();
        const a = memory.allocator();
        const copy = try a.dupe(Draw, draws);
        for (copy) |*d| switch (d.*) {
            .text => |*t| t.s = try a.dupe(u8, t.s),
            .image => |*i| i.pixels = try a.dupe(u32, i.pixels),
            else => {},
        };
        return .{ .memory = memory, .draws = copy, .rect = rect };
    }

    pub fn deinit(g: *Ghost) void {
        g.memory.deinit();
        g.* = undefined;
    }
};

/// `draws` moved by whole physical pixels and made fainter (`alpha` 0 to 1); a photo only
/// moves. New pixels come from `arena`.
pub fn change(arena: Allocator, draws: []Draw, dx: i32, dy: i32, alpha: f32) Allocator.Error!void {
    const x: f32 = @floatFromInt(dx);
    const y: f32 = @floatFromInt(dy);
    for (draws) |*d| switch (d.*) {
        .rect => |*v| {
            v.area = .{ .x0 = v.area.x0 + x, .y0 = v.area.y0 + y, .x1 = v.area.x1 + x, .y1 = v.area.y1 + y };
            v.color = fainter(v.color, alpha);
        },
        .line => |*v| {
            v.ax += x;
            v.bx += x;
            v.ay += y;
            v.by += y;
            v.color = fainter(v.color, alpha);
        },
        inline .text, .shape => |*v| {
            v.x += x;
            v.y += y;
            v.color = fainter(v.color, alpha);
        },
        .photo => |*v| {
            v.x += dx;
            v.y += dy;
        },
        .image => |*v| {
            v.box = .{ .x0 = v.box.x0 + dx, .y0 = v.box.y0 + dy, .x1 = v.box.x1 + dx, .y1 = v.box.y1 + dy };
            if (alpha < 1) {
                const px = try arena.alloc(u32, v.pixels.len);
                for (v.pixels, px) |c, *o| o.* = fainter(c, alpha);
                v.pixels = px;
            }
        },
        .push_clip => |*b| b.* = .{ .x0 = b.x0 + dx, .y0 = b.y0 + dy, .x1 = b.x1 + dx, .y1 = b.y1 + dy },
        .pop_clip => {},
    };
}

fn fainter(color: u32, alpha: f32) u32 {
    if (alpha >= 1) return color;
    const a: u32 = @intFromFloat(@round(@as(f32, @floatFromInt(color >> 24)) * @max(alpha, 0)));
    return (color & 0x00ffffff) | a << 24;
}

/// An element's part of a frame's packet: its draws are [start, end).
pub const Kept = struct { id: Id, kind: Kind, start: usize, end: usize = 0, rect: Rect };

/// How an element comes and goes (`Element.motion`).
pub const Kind = enum {
    none,
    /// It unfolds and folds in its place (`Ui.beginFold`).
    fold,
    /// It fades in, coming down a little, and out.
    pop,
    /// It fades in and out where it is.
    fade,
};
