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

/// A linear gradient: no effect at `from`, full effect at `to` and beyond, eased between.
/// Positions are fractions of the upright picture's width and height (0, 0 the top left corner).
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

/// A point of a path and its two handles, as offsets from it (fractions of the picture's width
/// and height, like positions): the curve leaves along `out` and arrives along `in`. Both 0: a
/// corner.
pub const Node = struct {
    at: [2]f32,
    in: [2]f32 = .{ 0, 0 },
    out: [2]f32 = .{ 0, 0 },

    pub fn isCorner(n: Node) bool {
        return n.in[0] == 0 and n.in[1] == 0 and n.out[0] == 0 and n.out[1] == 0;
    }
};

/// A closed path of cubic curves through its nodes (the last back to the first): full effect
/// inside, fading to none over `feather` (a fraction of the picture's longer side) outside.
/// Where it crosses itself, any loop is inside.
pub const Path = struct {
    nodes: []const Node,
    feather: f32 = 0.02,

    pub const min_nodes = 3;
    pub const max_nodes = 256;
    /// The widest feather: the whole picture.
    pub const max_feather = 1;
};

pub const Source = union(enum) {
    range: Range,
    gradient: Gradient,
    ellipse: Ellipse,
    path: Path,
    /// A named mask of the edit, by name.
    named: []const u8,
};

pub const Component = struct {
    op: Op,
    source: Source,
};

/// What is done to a mask once its components are combined, in this order: its edges made to
/// follow the picture's (a guided filter of radius `feather`), softened (`blur`), and its
/// contrast changed around one half. Radii are in pixels of the whole picture at its full size,
/// so a smaller view uses smaller ones.
pub const Refine = struct {
    feather: f32 = 0,
    blur: f32 = 0,
    /// From -1 (flatter) through 0 (unchanged) to 1 (steeper): 0 and 1 stay where they are.
    contrast: f32 = 0,

    pub const max_radius = 500;

    pub fn isNone(r: Refine) bool {
        return r.feather == 0 and r.blur == 0 and r.contrast == 0;
    }

    pub fn check(r: Refine) Error!void {
        if (!(r.feather >= 0 and r.feather <= max_radius)) return error.InvalidMask;
        if (!(r.blur >= 0 and r.blur <= max_radius)) return error.InvalidMask;
        if (!(r.contrast >= -1 and r.contrast <= 1)) return error.InvalidMask;
    }

    pub fn hash(r: Refine, h: *std.hash.Wyhash) void {
        floats(h, &.{ r.feather, r.blur, r.contrast });
    }
};

pub const Error = error{InvalidMask};

/// The most components a mask may have.
pub const max_components = 32;

/// Positions of shapes may lie this far outside the picture (a gradient that starts off it).
const max_position = 4;
/// The smallest size of a shape, in fractions of the picture: far below a pixel, far above
/// what would make its slopes overflow.
const min_size = 1e-4;

/// Whether `components` make a mask: each range's points in order and on its scale, each shape
/// finite with radii above 0 and a gradient of some length. A reference to a named mask is
/// checked by the edit, which knows the names; `allow_named` false refuses any (a named mask
/// cannot name another).
pub fn check(components: []const Component, allow_named: bool) Error!void {
    if (problem(components, allow_named)) |_| return error.InvalidMask;
}

/// What is wrong with `components`, in words, or null when they make a mask.
pub fn problem(components: []const Component, allow_named: bool) ?[]const u8 {
    if (components.len > max_components) return "32 parts at most";
    for (components) |c| switch (c.source) {
        .range => |r| if (rangeProblem(r)) |why| return why,
        .gradient => |g| {
            for (g.from ++ g.to) |v| if (!(@abs(v) <= max_position)) return "gradient positions are fractions of the picture, -4 to 4";
            // Closer than this, the gradient's slope would overflow (no pixel tells them apart).
            if (!(@abs(g.to[0] - g.from[0]) >= min_size or @abs(g.to[1] - g.from[1]) >= min_size)) return "a gradient needs two different points (0.0001 apart at least)";
        },
        .ellipse => |e| {
            for (e.centre) |v| if (!(@abs(v) <= max_position)) return "ellipse centre is a fraction of the picture, -4 to 4";
            for (e.radii) |v| if (!(v >= min_size and v <= max_position)) return "ellipse radii above 0 (0.0001 at least), up to 4";
            if (!(@abs(e.angle) <= 360)) return "ellipse angle of -360 to 360 degrees";
            if (!(e.feather >= 0 and e.feather <= max_position)) return "ellipse feather of 0 to 4";
        },
        .path => |pa| if (pathProblem(pa)) |why| return why,
        .named => if (!allow_named) return "a named mask cannot use another",
    };
    return null;
}

fn pathProblem(pa: Path) ?[]const u8 {
    if (pa.nodes.len < Path.min_nodes) return "a path needs three points at least";
    if (pa.nodes.len > Path.max_nodes) return "a path has 256 points at most";
    if (!(pa.feather >= 0 and pa.feather <= Path.max_feather)) return "a path's feather is 0 to 1";
    var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
    var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
    for (pa.nodes) |n| {
        for (n.at) |v| if (!(@abs(v) <= max_position)) return "path points are fractions of the picture, -4 to 4";
        for (n.in ++ n.out) |v| if (!(@abs(v) <= max_position)) return "path handles are fractions of the picture, -4 to 4";
        for (0..2) |j| {
            lo[j] = @min(lo[j], n.at[j]);
            hi[j] = @max(hi[j], n.at[j]);
        }
    }
    if (!(hi[0] - lo[0] >= min_size and hi[1] - lo[1] >= min_size)) return "a path's points must not all lie on a line (0.0001 apart at least)";
    return null;
}

fn rangeProblem(r: Range) ?[]const u8 {
    const p = r.points;
    for (p) |v| if (!std.math.isFinite(v)) return "range points must be numbers";
    if (!(p[0] <= p[1] and p[1] <= p[2] and p[2] <= p[3])) return "the four points of a range must not go down: P0 ≤ P1 ≤ P2 ≤ P3";
    if (r.channel == .hue) {
        if (!(p[0] >= 0 and p[0] < 360)) return "a hue range starts at 0 to 359 degrees";
        if (!(p[3] - p[0] <= 360)) return "a hue range spans 360 degrees at most";
    } else if (!(p[0] >= 0 and p[3] <= 100)) return "luminance, red, green, blue and chroma ranges are within 0 to 100";
    return null;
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
            .path => |pa| {
                floats(h, &.{pa.feather});
                for (pa.nodes) |n| floats(h, &(n.at ++ n.in ++ n.out));
                h.update(std.mem.asBytes(&@as(u32, @intCast(pa.nodes.len))));
            },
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
        // Tiny but not zero: their slopes would overflow to infinity and give NaN weights.
        .{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 0 }, .to = .{ 1e-45, 0 } } } },
        .{ .op = .add, .source = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 1e-45, 0.1 } } } },
        .{ .op = .add, .source = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.1, 0.1 }, .feather = -1 } } },
        .{ .op = .add, .source = .{ .named = "sky" } },
    };
    for (bad) |c| try testing.expectError(error.InvalidMask, check(&.{c}, false));

    const tri = [_]Node{ .{ .at = .{ 0.2, 0.2 } }, .{ .at = .{ 0.8, 0.3 }, .in = .{ 0.05, -0.1 }, .out = .{ -0.05, 0.1 } }, .{ .at = .{ 0.4, 0.9 } } };
    try check(&.{.{ .op = .add, .source = .{ .path = .{ .nodes = &tri } } }}, false);
    const flat = [_]Node{ .{ .at = .{ 0.2, 0.5 } }, .{ .at = .{ 0.5, 0.5 } }, .{ .at = .{ 0.8, 0.5 } } };
    const far = [_]Node{ .{ .at = .{ 0.2, 0.2 } }, .{ .at = .{ 0.8, 0.3 } }, .{ .at = .{ 0.4, 5 } } };
    const wild = [_]Node{ .{ .at = .{ 0.2, 0.2 } }, .{ .at = .{ 0.8, 0.3 }, .out = .{ std.math.nan(f32), 0 } }, .{ .at = .{ 0.4, 0.9 } } };
    const bad_paths = [_]Path{
        .{ .nodes = tri[0..2] },
        .{ .nodes = &flat },
        .{ .nodes = &far },
        .{ .nodes = &wild },
        .{ .nodes = &tri, .feather = -0.1 },
        .{ .nodes = &tri, .feather = 1.5 },
    };
    for (bad_paths) |pa| try testing.expectError(error.InvalidMask, check(&.{.{ .op = .add, .source = .{ .path = pa } }}, false));
    const many: [Path.max_nodes + 1]Node = @splat(.{ .at = .{ 0.5, 0.5 } });
    try testing.expectError(error.InvalidMask, check(&.{.{ .op = .add, .source = .{ .path = .{ .nodes = &many } } }}, false));
    const too_many: [max_components + 1]Component = @splat(.{ .op = .add, .source = .{ .named = "a" } });
    try testing.expectError(error.InvalidMask, check(&too_many, true));
}

fn hashOf(components: []const Component) u64 {
    var h: std.hash.Wyhash = .init(0);
    hash(components, &h);
    return h.final();
}

test "refinements in range" {
    try (Refine{}).check();
    try (Refine{ .feather = 500, .blur = 0.5, .contrast = -1 }).check();
    for ([_]Refine{ .{ .feather = -1 }, .{ .blur = 501 }, .{ .contrast = 1.5 }, .{ .feather = std.math.nan(f32) } }) |r| {
        try testing.expectError(error.InvalidMask, r.check());
    }
    try testing.expect((Refine{}).isNone() and !(Refine{ .blur = 1 }).isNone());
}

test "the hash sees every part, and the order" {
    const a: Component = .{ .op = .add, .source = .{ .named = "sky" } };
    const b: Component = .{ .op = .intersect, .source = .{ .range = .{ .channel = .luminance, .points = .{ 0, 10, 20, 30 } } } };
    try testing.expectEqual(hashOf(&.{ a, b }), hashOf(&.{ a, b }));
    try testing.expect(hashOf(&.{ a, b }) != hashOf(&.{ b, a }));
    var c = b;
    c.source.range.invert = true;
    try testing.expect(hashOf(&.{ a, b }) != hashOf(&.{ a, c }));
    const tri = [_]Node{ .{ .at = .{ 0.2, 0.2 } }, .{ .at = .{ 0.8, 0.3 } }, .{ .at = .{ 0.4, 0.9 } } };
    var moved = tri;
    moved[1].out = .{ 0.01, 0 };
    try testing.expect(hashOf(&.{.{ .op = .add, .source = .{ .path = .{ .nodes = &tri } } }}) != hashOf(&.{.{ .op = .add, .source = .{ .path = .{ .nodes = &moved } } }}));
    try testing.expect(hashOf(&.{.{ .op = .add, .source = .{ .path = .{ .nodes = &tri } } }}) != hashOf(&.{.{ .op = .add, .source = .{ .path = .{ .nodes = &tri, .feather = 0.1 } } }}));
    try testing.expect(hashOf(&.{.{ .op = .add, .source = .{ .named = "ab" } }}) !=
        hashOf(&.{ .{ .op = .add, .source = .{ .named = "a" } }, .{ .op = .add, .source = .{ .named = "b" } } }));
}
