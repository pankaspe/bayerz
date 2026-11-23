//! A mask as data: where a module acts, as a weight in [0, 1] per pixel, built from components
//! combined in order. The kernels that evaluate it come with the parametric ranges and the
//! drawn shapes; this file only says what a mask is and which masks are well formed.
//!
//! The weight starts at 0 when the first component adds, at 1 (the whole picture) when it
//! intersects or subtracts; each component then combines its own weight `w` into it:
//! add `m + w − m·w`, intersect `m·w`, subtract `m·(1 − w)`. No components: the whole picture.

const std = @import("std");

pub const Op = enum { add, intersect, subtract };

/// What a parametric range reads of a pixel. Luminance and R, G, B are on the perceptual
/// 0-100 scale (an 18 % grey at 50); hue is in degrees; chroma on 0-100.
pub const Channel = enum { luminance, red, green, blue, hue, chroma };

/// A trapezoid on one channel: no effect below `points[0]`, rising to full at `points[1]`,
/// full up to `points[2]`, none again from `points[3]`. On hue the points may run past 360
/// (340, 350, 370, 380: the reds on both sides of 0°).
pub const Range = struct {
    channel: Channel,
    points: [4]f32,
    invert: bool = false,
};

/// A linear gradient: no effect at `from`, full effect at `to` and beyond. Positions are
/// fractions of the picture's width and height (0, 0 the top left corner).
pub const Gradient = struct {
    from: [2]f32,
    to: [2]f32,
};

/// An ellipse: full effect inside, fading to none over `feather` (a fraction of the radii)
/// outside. `centre` as a gradient's positions; the radii are fractions of the picture's longer
/// side, so a circle stays round; `angle` in degrees, clockwise.
pub const Ellipse = struct {
    centre: [2]f32,
    radii: [2]f32,
    angle: f32 = 0,
    feather: f32 = 0.5,
};

pub const Source = union(enum) {
    range: Range,
    gradient: Gradient,
    ellipse: Ellipse,
    /// A named mask of the edit, by name.
    named: []const u8,
};

pub const Component = struct {
    op: Op,
    source: Source,
};

pub const Error = error{InvalidMask};

/// The most components a mask may have.
pub const max_components = 32;

/// Positions of shapes may lie this far outside the picture (a gradient that starts off it).
const max_position = 4;

/// Whether `components` make a mask: each range's points in order and on its scale, each shape
/// finite with radii above 0 and a gradient of some length. A reference to a named mask is
/// checked by the edit, which knows the names; `allow_named` false refuses any (a named mask
/// cannot name another).
pub fn check(components: []const Component, allow_named: bool) Error!void {
    if (components.len > max_components) return error.InvalidMask;
    for (components) |c| switch (c.source) {
        .range => |r| try checkRange(r),
        .gradient => |g| {
            for (g.from ++ g.to) |v| if (!(@abs(v) <= max_position)) return error.InvalidMask;
            if (g.from[0] == g.to[0] and g.from[1] == g.to[1]) return error.InvalidMask;
        },
        .ellipse => |e| {
            for (e.centre) |v| if (!(@abs(v) <= max_position)) return error.InvalidMask;
            for (e.radii) |v| if (!(v > 0 and v <= max_position)) return error.InvalidMask;
            if (!(@abs(e.angle) <= 360) or !(e.feather >= 0 and e.feather <= max_position)) return error.InvalidMask;
        },
        .named => if (!allow_named) return error.InvalidMask,
    };
}

fn checkRange(r: Range) Error!void {
    const p = r.points;
    for (p) |v| if (!std.math.isFinite(v)) return error.InvalidMask;
    if (!(p[0] <= p[1] and p[1] <= p[2] and p[2] <= p[3])) return error.InvalidMask;
    if (r.channel == .hue) {
        if (!(p[0] >= 0 and p[0] < 360 and p[3] - p[0] <= 360)) return error.InvalidMask;
    } else if (!(p[0] >= 0 and p[3] <= 100)) return error.InvalidMask;
}

/// Feeds `components` to `h` canonically (the order counts: it is the order they combine in).
pub fn hash(components: []const Component, h: *std.hash.Wyhash) void {
    for (components) |c| {
        h.update(@tagName(c.op));
        h.update(@tagName(c.source));
        switch (c.source) {
            .range => |r| {
                h.update(@tagName(r.channel));
                for (r.points) |v| floats(h, &.{v});
                h.update(if (r.invert) "1" else "0");
            },
            .gradient => |g| floats(h, &(g.from ++ g.to)),
            .ellipse => |e| floats(h, &(e.centre ++ e.radii ++ [2]f32{ e.angle, e.feather })),
            .named => |n| {
                h.update(n);
                h.update(&.{0});
            },
        }
        h.update(";");
    }
}

fn floats(h: *std.hash.Wyhash, vs: []const f32) void {
    for (vs) |v| h.update(std.mem.asBytes(&@as(u32, @bitCast(v + 0.0))));
}

const testing = std.testing;

test "well formed masks pass, the rest is refused" {
    const sky: []const Component = &.{
        .{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } } },
        .{ .op = .intersect, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } },
        .{ .op = .subtract, .source = .{ .ellipse = .{ .centre = .{ 0.3, 0.3 }, .radii = .{ 0.1, 0.05 }, .angle = 30 } } },
    };
    try check(sky, false);
    try check(&.{}, false);
    try check(&.{.{ .op = .add, .source = .{ .range = .{ .channel = .hue, .points = .{ 340, 350, 370, 380 } } } }}, false);
    try check(&.{.{ .op = .add, .source = .{ .named = "sky" } }}, true);

    const bad = [_]Component{
        .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 40, 60, 70 } } } },
        .{ .op = .add, .source = .{ .range = .{ .channel = .red, .points = .{ -1, 0, 10, 20 } } } },
        .{ .op = .add, .source = .{ .range = .{ .channel = .chroma, .points = .{ 0, 0, 10, 101 } } } },
        .{ .op = .add, .source = .{ .range = .{ .channel = .blue, .points = .{ 0, std.math.nan(f32), 10, 20 } } } },
        .{ .op = .add, .source = .{ .range = .{ .channel = .hue, .points = .{ 360, 361, 362, 363 } } } },
        .{ .op = .add, .source = .{ .range = .{ .channel = .hue, .points = .{ 10, 20, 300, 371 } } } },
        .{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0.5, 0.5 }, .to = .{ 0.5, 0.5 } } } },
        .{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 0 }, .to = .{ std.math.inf(f32), 0 } } } },
        .{ .op = .add, .source = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0, 0.1 } } } },
        .{ .op = .add, .source = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.1, 0.1 }, .feather = -1 } } },
        .{ .op = .add, .source = .{ .named = "sky" } },
    };
    for (bad) |c| try testing.expectError(error.InvalidMask, check(&.{c}, false));
    const too_many: [max_components + 1]Component = @splat(.{ .op = .add, .source = .{ .named = "a" } });
    try testing.expectError(error.InvalidMask, check(&too_many, true));
}

fn hashOf(components: []const Component) u64 {
    var h: std.hash.Wyhash = .init(0);
    hash(components, &h);
    return h.final();
}

test "the hash sees every part, and the order" {
    const a: Component = .{ .op = .add, .source = .{ .named = "sky" } };
    const b: Component = .{ .op = .intersect, .source = .{ .range = .{ .channel = .luminance, .points = .{ 0, 10, 20, 30 } } } };
    try testing.expectEqual(hashOf(&.{ a, b }), hashOf(&.{ a, b }));
    try testing.expect(hashOf(&.{ a, b }) != hashOf(&.{ b, a }));
    var c = b;
    c.source.range.invert = true;
    try testing.expect(hashOf(&.{ a, b }) != hashOf(&.{ a, c }));
    try testing.expect(hashOf(&.{.{ .op = .add, .source = .{ .named = "ab" } }}) !=
        hashOf(&.{ .{ .op = .add, .source = .{ .named = "a" } }, .{ .op = .add, .source = .{ .named = "b" } } }));
}
