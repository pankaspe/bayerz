//! Colour equalizer: hue, saturation and brightness changed by colour, in Oklab's perceptual
//! LCh. Three curves over the hue circle, each the sum of up to six nodes; a node is a value at a
//! hue, fading out over its width. A node at value 0 does nothing: the free ones wait at their
//! own colours. Greys are spared on their own. An adjustment: off until added, repeatable,
//! masked. Before AgX, in the scene's light.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");
const eq = kernels.colour_equalizer;

pub const name = "colour_equalizer";
pub const doc = "Changes the hue, saturation and brightness of each colour on its own";
pub const section: pipe.Section = .color_grading;
pub const masks = true;
pub const presence: pipe.Presence = .off;
pub const repeatable = true;

/// Nodes per curve.
pub const nodes = eq.nodes;

pub const Params = struct {
    hue_1: f32 = 0,
    hue_1_at: f32 = 25,
    hue_1_width: f32 = 60,
    hue_2: f32 = 0,
    hue_2_at: f32 = 95,
    hue_2_width: f32 = 60,
    hue_3: f32 = 0,
    hue_3_at: f32 = 145,
    hue_3_width: f32 = 60,
    hue_4: f32 = 0,
    hue_4_at: f32 = 200,
    hue_4_width: f32 = 60,
    hue_5: f32 = 0,
    hue_5_at: f32 = 260,
    hue_5_width: f32 = 60,
    hue_6: f32 = 0,
    hue_6_at: f32 = 330,
    hue_6_width: f32 = 60,
    saturation_1: f32 = 0,
    saturation_1_at: f32 = 25,
    saturation_1_width: f32 = 60,
    saturation_2: f32 = 0,
    saturation_2_at: f32 = 95,
    saturation_2_width: f32 = 60,
    saturation_3: f32 = 0,
    saturation_3_at: f32 = 145,
    saturation_3_width: f32 = 60,
    saturation_4: f32 = 0,
    saturation_4_at: f32 = 200,
    saturation_4_width: f32 = 60,
    saturation_5: f32 = 0,
    saturation_5_at: f32 = 260,
    saturation_5_width: f32 = 60,
    saturation_6: f32 = 0,
    saturation_6_at: f32 = 330,
    saturation_6_width: f32 = 60,
    brightness_1: f32 = 0,
    brightness_1_at: f32 = 25,
    brightness_1_width: f32 = 60,
    brightness_2: f32 = 0,
    brightness_2_at: f32 = 95,
    brightness_2_width: f32 = 60,
    brightness_3: f32 = 0,
    brightness_3_at: f32 = 145,
    brightness_3_width: f32 = 60,
    brightness_4: f32 = 0,
    brightness_4_at: f32 = 200,
    brightness_4_width: f32 = 60,
    brightness_5: f32 = 0,
    brightness_5_at: f32 = 260,
    brightness_5_width: f32 = 60,
    brightness_6: f32 = 0,
    brightness_6_at: f32 = 330,
    brightness_6_width: f32 = 60,

    pub const meta = .{
        .hue_1 = .{ .min = -90.0, .max = 90.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Hue turned at node 1's colour, in degrees: + towards the next colour round the wheel" },
        .hue_1_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Node 1's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .hue_1_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "How wide a range of colours node 1 reaches, in degrees of hue" },
        .hue_2 = .{ .min = -90.0, .max = 90.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Hue turned at node 2's colour, in degrees: + towards the next colour round the wheel" },
        .hue_2_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Node 2's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .hue_2_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "How wide a range of colours node 2 reaches, in degrees of hue" },
        .hue_3 = .{ .min = -90.0, .max = 90.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Hue turned at node 3's colour, in degrees: + towards the next colour round the wheel" },
        .hue_3_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Node 3's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .hue_3_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "How wide a range of colours node 3 reaches, in degrees of hue" },
        .hue_4 = .{ .min = -90.0, .max = 90.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Hue turned at node 4's colour, in degrees: + towards the next colour round the wheel" },
        .hue_4_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Node 4's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .hue_4_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "How wide a range of colours node 4 reaches, in degrees of hue" },
        .hue_5 = .{ .min = -90.0, .max = 90.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Hue turned at node 5's colour, in degrees: + towards the next colour round the wheel" },
        .hue_5_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Node 5's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .hue_5_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "How wide a range of colours node 5 reaches, in degrees of hue" },
        .hue_6 = .{ .min = -90.0, .max = 90.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Hue turned at node 6's colour, in degrees: + towards the next colour round the wheel" },
        .hue_6_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "Node 6's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .hue_6_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .hue, .doc = "How wide a range of colours node 6 reaches, in degrees of hue" },
        .saturation_1 = .{ .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .saturation, .doc = "Saturation at node 1's colour: -100 grey, +100 twice as colourful" },
        .saturation_1_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "Node 1's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .saturation_1_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "How wide a range of colours node 1 reaches, in degrees of hue" },
        .saturation_2 = .{ .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .saturation, .doc = "Saturation at node 2's colour: -100 grey, +100 twice as colourful" },
        .saturation_2_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "Node 2's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .saturation_2_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "How wide a range of colours node 2 reaches, in degrees of hue" },
        .saturation_3 = .{ .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .saturation, .doc = "Saturation at node 3's colour: -100 grey, +100 twice as colourful" },
        .saturation_3_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "Node 3's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .saturation_3_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "How wide a range of colours node 3 reaches, in degrees of hue" },
        .saturation_4 = .{ .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .saturation, .doc = "Saturation at node 4's colour: -100 grey, +100 twice as colourful" },
        .saturation_4_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "Node 4's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .saturation_4_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "How wide a range of colours node 4 reaches, in degrees of hue" },
        .saturation_5 = .{ .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .saturation, .doc = "Saturation at node 5's colour: -100 grey, +100 twice as colourful" },
        .saturation_5_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "Node 5's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .saturation_5_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "How wide a range of colours node 5 reaches, in degrees of hue" },
        .saturation_6 = .{ .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .group = .saturation, .doc = "Saturation at node 6's colour: -100 grey, +100 twice as colourful" },
        .saturation_6_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "Node 6's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .saturation_6_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .saturation, .doc = "How wide a range of colours node 6 reaches, in degrees of hue" },
        .brightness_1 = .{ .min = -2.0, .max = 2.0, .unit = .ev, .advanced = true, .group = .brightness, .doc = "Brightness at node 1's colour, in stops" },
        .brightness_1_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "Node 1's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .brightness_1_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "How wide a range of colours node 1 reaches, in degrees of hue" },
        .brightness_2 = .{ .min = -2.0, .max = 2.0, .unit = .ev, .advanced = true, .group = .brightness, .doc = "Brightness at node 2's colour, in stops" },
        .brightness_2_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "Node 2's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .brightness_2_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "How wide a range of colours node 2 reaches, in degrees of hue" },
        .brightness_3 = .{ .min = -2.0, .max = 2.0, .unit = .ev, .advanced = true, .group = .brightness, .doc = "Brightness at node 3's colour, in stops" },
        .brightness_3_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "Node 3's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .brightness_3_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "How wide a range of colours node 3 reaches, in degrees of hue" },
        .brightness_4 = .{ .min = -2.0, .max = 2.0, .unit = .ev, .advanced = true, .group = .brightness, .doc = "Brightness at node 4's colour, in stops" },
        .brightness_4_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "Node 4's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .brightness_4_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "How wide a range of colours node 4 reaches, in degrees of hue" },
        .brightness_5 = .{ .min = -2.0, .max = 2.0, .unit = .ev, .advanced = true, .group = .brightness, .doc = "Brightness at node 5's colour, in stops" },
        .brightness_5_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "Node 5's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .brightness_5_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "How wide a range of colours node 5 reaches, in degrees of hue" },
        .brightness_6 = .{ .min = -2.0, .max = 2.0, .unit = .ev, .advanced = true, .group = .brightness, .doc = "Brightness at node 6's colour, in stops" },
        .brightness_6_at = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "Node 6's colour: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .brightness_6_width = .{ .min = 10.0, .max = 180.0, .unit = .degrees, .advanced = true, .group = .brightness, .doc = "How wide a range of colours node 6 reaches, in degrees of hue" },
    };
};

/// The curves, as `kernels.colour_equalizer.Curve` orders them.
pub const Curve = eq.Curve;

/// A node of a curve, as the parameters hold it.
pub const Node = struct { value: f32, at: f32, width: f32 };

/// The field names of node `n` (0-based) of curve `c`: value, at, width.
pub fn fieldNames(c: Curve, n: usize) [3][]const u8 {
    switch (c) {
        inline else => |tag| {
            const table = comptime blk: {
                @setEvalBranchQuota(10_000);
                var out: [nodes][3][]const u8 = undefined;
                for (&out, 1..) |*o, k| {
                    const base = @tagName(tag) ++ "_" ++ std.fmt.comptimePrint("{d}", .{k});
                    o.* = .{ base, base ++ "_at", base ++ "_width" };
                }
                const final = out;
                break :blk final;
            };
            return table[n];
        },
    }
}

/// Node `n` of curve `c` of `p`.
pub fn node(p: Params, c: Curve, n: usize) Node {
    const names = fieldNames(c, n);
    var out: Node = .{ .value = 0, .at = 0, .width = 0 };
    inline for (@typeInfo(Params).@"struct".field_names) |f| {
        if (std.mem.eql(u8, f, names[0])) out.value = @field(p, f);
        if (std.mem.eql(u8, f, names[1])) out.at = @field(p, f);
        if (std.mem.eql(u8, f, names[2])) out.width = @field(p, f);
    }
    return out;
}

/// `p` with node `n` of curve `c` set to `v`.
pub fn withNode(p: Params, c: Curve, n: usize, v: Node) Params {
    const names = fieldNames(c, n);
    var out = p;
    inline for (@typeInfo(Params).@"struct".field_names) |f| {
        if (std.mem.eql(u8, f, names[0])) @field(out, f) = v.value;
        if (std.mem.eql(u8, f, names[1])) @field(out, f) = v.at;
        if (std.mem.eql(u8, f, names[2])) @field(out, f) = v.width;
    }
    return out;
}

/// Node `n` of curve `c` as the defaults have it: free, at its own colour.
pub fn freeNode(c: Curve, n: usize) Node {
    return node(.{}, c, n);
}

/// Whether node `n` of curve `c` is in use: a value, or moved or widened from its free place.
pub fn used(p: Params, c: Curve, n: usize) bool {
    return !std.meta.eql(node(p, c, n), freeNode(c, n));
}

/// The kernels' form of the parameters: values in degrees, shares of chroma and stops.
pub fn settingsOf(p: Params) eq.Settings {
    var s: eq.Settings = .{};
    for (std.enums.values(Curve)) |c| for (0..nodes) |n| {
        const v = node(p, c, n);
        s.curves[@backingInt(c)][n] = .{ .at = v.at, .width = v.width, .value = if (c == .saturation) v.value / 100 else v.value };
    };
    return s;
}

/// A look: a name and the parameters it sets.
pub const Look = struct { name: []const u8, params: Params };

const Set = struct { Curve, f32, f32, f32 };

fn look(comptime set: []const Set) Params {
    @setEvalBranchQuota(100_000);
    var p: Params = .{};
    var next: [3]usize = @splat(0);
    for (set) |e| {
        const c = e[0];
        p = withNode(p, c, next[@backingInt(c)], .{ .at = e[1], .value = e[2], .width = e[3] });
        next[@backingInt(c)] += 1;
    }
    return p;
}

/// The looks offered, by name: (curve, hue, value, width) per node.
pub const looks = [_]Look{
    .{ .name = "deeper_sky", .params = look(&.{
        .{ .hue, 215, 6, 60 },
        .{ .saturation, 250, 15, 90 },
        .{ .brightness, 255, -0.35, 90 },
    }) },
    .{ .name = "natural_foliage", .params = look(&.{
        .{ .hue, 120, 8, 70 },
        .{ .saturation, 130, -15, 90 },
        .{ .brightness, 135, 0.1, 80 },
    }) },
    .{ .name = "skin", .params = look(&.{
        .{ .hue, 45, 4, 50 },
        .{ .saturation, 50, -10, 60 },
        .{ .brightness, 55, 0.15, 60 },
    }) },
    .{ .name = "autumn", .params = look(&.{
        .{ .hue, 100, -10, 60 },
        .{ .hue, 140, -15, 60 },
        .{ .saturation, 60, 25, 70 },
        .{ .saturation, 100, 15, 60 },
        .{ .saturation, 145, -10, 60 },
    }) },
    .{ .name = "muted", .params = look(&.{
        .{ .saturation, 0, -15, 120 },
        .{ .saturation, 60, -15, 120 },
        .{ .saturation, 120, -30, 120 },
        .{ .saturation, 180, -25, 120 },
        .{ .saturation, 240, -25, 120 },
        .{ .saturation, 300, -15, 120 },
    }) },
};

/// The look called `look_name`, if any.
pub fn lookNamed(look_name: []const u8) ?*const Look {
    for (&looks) |*l| if (std.mem.eql(u8, l.name, look_name)) return l;
    return null;
}

/// The look `p` is, if any.
pub fn lookOf(p: Params) ?*const Look {
    for (&looks) |*l| if (std.meta.eql(l.params, p)) return l;
    return null;
}

test settingsOf {
    try std.testing.expect(settingsOf(.{}).neutral());
    const s = settingsOf(.{ .saturation_5 = 40, .saturation_5_at = 250, .hue_2 = -10 });
    try std.testing.expectEqual(@as(f32, 0.4), s.curves[1][4].value);
    try std.testing.expectEqual(@as(f32, 250), s.curves[1][4].at);
    try std.testing.expectEqual(@as(f32, -10), s.curves[0][1].value);
    try std.testing.expectEqual(@as(f32, 95), s.curves[0][1].at);
}

test "nodes by curve and index" {
    const p = withNode(.{}, .brightness, 3, .{ .value = 1, .at = 10, .width = 90 });
    try std.testing.expectEqual(@as(f32, 1), p.brightness_4);
    try std.testing.expectEqual(@as(f32, 10), p.brightness_4_at);
    try std.testing.expect(used(p, .brightness, 3) and !used(p, .brightness, 2) and !used(p, .hue, 3));
    try std.testing.expectEqualStrings("saturation_6_width", fieldNames(.saturation, 5)[2]);
    for (&looks) |*l| {
        try pipe.param.check(Params, l.params);
        try std.testing.expectEqual(l, lookOf(l.params).?);
    }
    try std.testing.expectEqual(null, lookOf(.{}));
    try std.testing.expect(lookNamed("skin") != null and lookNamed("sky") == null);
}
