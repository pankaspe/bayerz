//! Retouching as data: spots that cover something small (sensor dust, a twig, a vapour trail)
//! with the picture from elsewhere. Each spot is a shape, where it acts, and an offset, where
//! its picture comes from.
//!
//! Positions are fractions of the camera's picture as the sensor sees it (before the lens is
//! corrected, the crop cut and the picture turned upright): dust lies at the same place on every
//! photo of a shoot, so spots copied to another photo land on it. Sizes are fractions of the
//! picture's longer side, so a circle stays round.

const std = @import("std");
const mask = @import("mask.zig");

/// How a spot is filled. `heal` takes the texture from its source and the light and colour from
/// around the spot, so no edge shows; `clone` copies the source as it is.
pub const Mode = enum { heal, clone };

/// A disc: `centre` as positions, `radius` a fraction of the longer side.
pub const Circle = struct {
    centre: [2]f32,
    radius: f32,
};

pub const Shape = union(enum) {
    circle: Circle,
    /// A closed path of cubic curves, as a mask's (`mask.Node`); positions as above.
    path: []const mask.Node,
};

pub const Spot = struct {
    shape: Shape,
    /// Where the picture comes from: the shape moved by this much, in fractions of the
    /// picture's width and height.
    source: [2]f32,
    /// How far beyond the shape the effect fades out, a fraction of the longer side.
    feather: f32 = 0.002,
    mode: Mode = .heal,
    /// How much of the effect is kept, 0 to 1.
    opacity: f32 = 1,
};

/// The most spots one picture may have.
pub const max_spots = 256;
/// The widest circle, a fraction of the longer side.
pub const max_radius = 0.25;
/// The widest feather, a fraction of the longer side.
pub const max_feather = 0.1;
/// The farthest source, a fraction of the picture's width or height.
pub const max_offset = 1;
/// The smallest size of a shape: far below a pixel.
const min_size = 1e-4;

/// What is wrong with `spots`, in words, or null when they are well formed.
pub fn problem(spots: []const Spot) ?[]const u8 {
    if (spots.len > max_spots) return "256 spots at most";
    for (spots) |s| if (spotProblem(s)) |why| return why;
    return null;
}

fn spotProblem(s: Spot) ?[]const u8 {
    for (s.source) |v| if (!(@abs(v) <= max_offset)) return "a spot's source is an offset of -1 to 1 of the picture";
    if (!(s.feather >= 0 and s.feather <= max_feather)) return "a spot's feather is 0 to 0.1";
    if (!(s.opacity >= 0 and s.opacity <= 1)) return "a spot's opacity is 0 to 1";
    switch (s.shape) {
        .circle => |c| {
            for (c.centre) |v| if (!(v >= 0 and v <= 1)) return "a circle's centre is a fraction of the picture, 0 to 1";
            if (!(c.radius >= min_size and c.radius <= max_radius)) return "a circle's radius is 0.0001 to 0.25";
        },
        .path => |nodes| {
            if (nodes.len < mask.Path.min_nodes) return "a path needs three points at least";
            if (nodes.len > mask.Path.max_nodes) return "a path has 256 points at most";
            var lo: [2]f32 = @splat(std.math.inf(f32));
            var hi: [2]f32 = @splat(-std.math.inf(f32));
            for (nodes) |n| {
                for (n.at) |v| if (!(v >= 0 and v <= 1)) return "path points are fractions of the picture, 0 to 1";
                for (n.in ++ n.out) |v| if (!(@abs(v) <= 1)) return "path handles are fractions of the picture, -1 to 1";
                for (0..2) |j| {
                    lo[j] = @min(lo[j], n.at[j]);
                    hi[j] = @max(hi[j], n.at[j]);
                }
            }
            if (!(hi[0] - lo[0] >= min_size and hi[1] - lo[1] >= min_size)) return "a path's points must not all lie on a line";
        },
    }
    return null;
}

/// Feeds `spots` to `h` canonically, in order (later spots read what earlier ones left).
pub fn hash(spots: []const Spot, h: *std.hash.Wyhash) void {
    for (spots) |s| {
        h.update(@tagName(s.shape));
        switch (s.shape) {
            .circle => |c| floats(h, &(c.centre ++ [1]f32{c.radius})),
            .path => |nodes| {
                for (nodes) |n| floats(h, &(n.at ++ n.in ++ n.out));
                h.update(std.mem.asBytes(&@as(u32, @intCast(nodes.len))));
            },
        }
        floats(h, &(s.source ++ [2]f32{ s.feather, s.opacity }));
        h.update(@tagName(s.mode));
        h.update(";");
    }
}

fn floats(h: *std.hash.Wyhash, vs: []const f32) void {
    for (vs) |v| h.update(std.mem.asBytes(&@as(u32, @bitCast(v + 0.0))));
}

/// A copy of `spots` owned by the caller (free with `free`).
pub fn dupe(gpa: std.mem.Allocator, spots: []const Spot) std.mem.Allocator.Error![]const Spot {
    if (spots.len == 0) return &.{};
    const out = try gpa.dupe(Spot, spots);
    var done: usize = 0;
    errdefer {
        for (out[0..done]) |s| if (s.shape == .path) gpa.free(s.shape.path);
        gpa.free(out);
    }
    for (out) |*s| {
        if (s.shape == .path) s.shape.path = try gpa.dupe(mask.Node, s.shape.path);
        done += 1;
    }
    return out;
}

/// Frees what `dupe` returned.
pub fn free(gpa: std.mem.Allocator, spots: []const Spot) void {
    if (spots.len == 0) return;
    for (spots) |s| if (s.shape == .path) gpa.free(s.shape.path);
    gpa.free(spots);
}

/// Whether two lists of spots are the same.
pub fn eql(a: []const Spot, b: []const Spot) bool {
    var ha: std.hash.Wyhash = .init(0);
    var hb: std.hash.Wyhash = .init(0);
    hash(a, &ha);
    hash(b, &hb);
    return a.len == b.len and ha.final() == hb.final();
}

const testing = std.testing;

test "well formed spots pass, the rest is refused" {
    const tri = [_]mask.Node{ .{ .at = .{ 0.2, 0.2 } }, .{ .at = .{ 0.3, 0.2 }, .out = .{ 0.01, 0.02 } }, .{ .at = .{ 0.25, 0.3 } } };
    const good = [_]Spot{
        .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 } }, .source = .{ 0.03, 0 } },
        .{ .shape = .{ .path = &tri }, .source = .{ 0, -0.1 }, .mode = .clone, .opacity = 0.5, .feather = 0 },
    };
    try testing.expectEqual(null, problem(&good));
    try testing.expectEqual(null, problem(&.{}));
    const flat = [_]mask.Node{ .{ .at = .{ 0.2, 0.5 } }, .{ .at = .{ 0.5, 0.5 } }, .{ .at = .{ 0.8, 0.5 } } };
    const off = [_]mask.Node{ .{ .at = .{ 0.2, 0.2 } }, .{ .at = .{ 0.3, 0.2 } }, .{ .at = .{ 0.25, 1.5 } } };
    const nan = std.math.nan(f32);
    const bad = [_]Spot{
        .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0 } }, .source = .{ 0.1, 0 } },
        .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.3 } }, .source = .{ 0.1, 0 } },
        .{ .shape = .{ .circle = .{ .centre = .{ 1.2, 0.5 }, .radius = 0.01 } }, .source = .{ 0.1, 0 } },
        .{ .shape = .{ .circle = .{ .centre = .{ nan, 0.5 }, .radius = 0.01 } }, .source = .{ 0.1, 0 } },
        .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 } }, .source = .{ 2, 0 } },
        .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 } }, .source = .{ 0.1, 0 }, .feather = 0.2 },
        .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 } }, .source = .{ 0.1, 0 }, .opacity = 1.5 },
        .{ .shape = .{ .path = tri[0..2] }, .source = .{ 0.1, 0 } },
        .{ .shape = .{ .path = &flat }, .source = .{ 0.1, 0 } },
        .{ .shape = .{ .path = &off }, .source = .{ 0.1, 0 } },
    };
    for (bad) |s| try testing.expect(problem(&.{s}) != null);
    const many: [max_spots + 1]Spot = @splat(good[0]);
    try testing.expect(problem(&many) != null);
}

test "copies, equality and the hash" {
    const gpa = testing.allocator;
    const tri = [_]mask.Node{ .{ .at = .{ 0.2, 0.2 } }, .{ .at = .{ 0.3, 0.2 } }, .{ .at = .{ 0.25, 0.3 } } };
    const spots = [_]Spot{
        .{ .shape = .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 } }, .source = .{ 0.03, 0 } },
        .{ .shape = .{ .path = &tri }, .source = .{ 0, -0.1 } },
    };
    const copy = try dupe(gpa, &spots);
    defer free(gpa, copy);
    try testing.expect(eql(&spots, copy));
    try testing.expect(copy[1].shape.path.ptr != &tri);
    var moved = spots;
    moved[0].mode = .clone;
    try testing.expect(!eql(&spots, &moved));
    try testing.expect(!eql(&spots, &.{ spots[1], spots[0] }));
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator, s: []const Spot) !void {
            free(a, try dupe(a, s));
        }
    }.run, .{@as([]const Spot, &spots)});
}
