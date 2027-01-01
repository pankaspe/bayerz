//! Colour grading: shadows, midtones and highlights each given a tint (a hue and a strength),
//! a saturation and a brilliance, in Oklab; a vibrance over the whole that spares skin. The
//! zones are read on the photo's brightness, between two edges. An adjustment: off until
//! added, repeatable, masked. Before AgX, after the colour equalizers.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");
const cg = kernels.colour_grading;

pub const name = "colour_grading";
pub const doc = "Gives shadows, midtones and highlights their own colour, saturation and brilliance";
pub const section: pipe.Section = .color_grading;
pub const masks = true;
pub const presence: pipe.Presence = .off;
pub const repeatable = true;

pub const Params = struct {
    shadows_hue: f32 = 220,
    shadows_strength: f32 = 0,
    shadows_saturation: f32 = 0,
    shadows_brilliance: f32 = 0,
    midtones_hue: f32 = 40,
    midtones_strength: f32 = 0,
    midtones_saturation: f32 = 0,
    midtones_brilliance: f32 = 0,
    highlights_hue: f32 = 60,
    highlights_strength: f32 = 0,
    highlights_saturation: f32 = 0,
    highlights_brilliance: f32 = 0,
    vibrance: f32 = 0,
    shadows_end: f32 = 35,
    highlights_start: f32 = 70,
    softness: f32 = 12,
    match: Match = .none,
    amount: f32 = 100,

    pub const meta = .{
        .shadows_hue = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .track = .hue, .group = .shadows, .doc = "The shadows' tint: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .shadows_strength = .{ .min = 0.0, .max = 100.0, .unit = .percent, .group = .shadows, .doc = "How strongly the shadows take their tint" },
        .shadows_saturation = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .saturation, .group = .shadows, .doc = "The shadows' colours: -100 grey, +100 twice as colourful" },
        .shadows_brilliance = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .exposure, .group = .shadows, .doc = "The shadows' light: +100 one stop brighter, -100 one stop darker" },
        .midtones_hue = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .track = .hue, .group = .midtones, .doc = "The midtones' tint: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .midtones_strength = .{ .min = 0.0, .max = 100.0, .unit = .percent, .group = .midtones, .doc = "How strongly the midtones take their tint" },
        .midtones_saturation = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .saturation, .group = .midtones, .doc = "The midtones' colours: -100 grey, +100 twice as colourful" },
        .midtones_brilliance = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .exposure, .group = .midtones, .doc = "The midtones' light: +100 one stop brighter, -100 one stop darker" },
        .highlights_hue = .{ .min = 0.0, .max = 360.0, .unit = .degrees, .track = .hue, .group = .highlights, .doc = "The highlights' tint: its hue in degrees (25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta)" },
        .highlights_strength = .{ .min = 0.0, .max = 100.0, .unit = .percent, .group = .highlights, .doc = "How strongly the highlights take their tint" },
        .highlights_saturation = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .saturation, .group = .highlights, .doc = "The highlights' colours: -100 grey, +100 twice as colourful" },
        .highlights_brilliance = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .exposure, .group = .highlights, .doc = "The highlights' light: +100 one stop brighter, -100 one stop darker" },
        .vibrance = .{ .min = -100.0, .max = 100.0, .unit = .percent, .track = .saturation, .group = .whole, .doc = "Colour for the dull colours of the whole photo, little for vivid ones, less for skin" },
        .shadows_end = .{ .min = 5.0, .max = 95.0, .advanced = true, .group = .zones, .doc = "Where the shadows give way to the midtones, on the photo's brightness from 0 black to 100 white" },
        .highlights_start = .{ .min = 5.0, .max = 95.0, .advanced = true, .group = .zones, .doc = "Where the midtones give way to the highlights, on the photo's brightness from 0 black to 100 white" },
        .softness = .{ .min = 1.0, .max = 30.0, .advanced = true, .group = .zones, .doc = "How gradually one zone gives way to the next, on the same brightness" },
        .match = .{ .group = .match, .doc = "What the zones' tints and saturations were measured from: none, the camera's own JPEG, or another photo" },
        .amount = .{ .min = 0.0, .max = 100.0, .unit = .percent, .group = .match, .doc = "How much of the grading is applied, 100 all of it; after a match, of the zones' tints and saturations only" },
    };
};

/// What a grading's tints and saturations were measured from.
pub const Match = enum { none, camera, photo };

/// The zones, as `kernels.colour_grading.Zone` orders them.
pub const Zone = cg.Zone;

/// A zone's own parameters.
pub const ZoneParams = struct { hue: f32, strength: f32, saturation: f32, brilliance: f32 };

/// Zone `z` of `p`.
pub fn zone(p: Params, z: Zone) ZoneParams {
    switch (z) {
        inline else => |tag| {
            const n = @tagName(tag);
            return .{
                .hue = @field(p, n ++ "_hue"),
                .strength = @field(p, n ++ "_strength"),
                .saturation = @field(p, n ++ "_saturation"),
                .brilliance = @field(p, n ++ "_brilliance"),
            };
        },
    }
}

/// `p` with zone `z` set to `v`.
pub fn withZone(p: Params, z: Zone, v: ZoneParams) Params {
    var out = p;
    switch (z) {
        inline else => |tag| {
            const n = @tagName(tag);
            @field(out, n ++ "_hue") = v.hue;
            @field(out, n ++ "_strength") = v.strength;
            @field(out, n ++ "_saturation") = v.saturation;
            @field(out, n ++ "_brilliance") = v.brilliance;
        },
    }
    return out;
}

/// Whether zone `z` of `p` changes anything.
pub fn changed(p: Params, z: Zone) bool {
    const v = zone(p, z);
    return v.strength != 0 or v.saturation != 0 or v.brilliance != 0;
}

/// The zone across from `z`, whose tint takes the complementary hue (none for the midtones).
pub fn opposite(z: Zone) ?Zone {
    return switch (z) {
        .shadows => .highlights,
        .highlights => .shadows,
        .midtones => null,
    };
}

/// The hue across the wheel from `h`, on 0-360.
pub fn complementary(h: f32) f32 {
    return @mod(h + 180, 360);
}

/// How much of `p`'s brilliance and vibrance applies: a match sets neither, so its amount
/// leaves them whole.
fn restAmount(p: Params) f32 {
    return if (p.match == .none) p.amount / 100 else 1;
}

/// The kernels' form of the parameters: shares and stops.
pub fn settingsOf(p: Params) cg.Settings {
    var s: cg.Settings = .{ .vibrance = p.vibrance / 100 * restAmount(p), .shadows_end = p.shadows_end, .highlights_start = p.highlights_start, .softness = p.softness };
    for (std.enums.values(Zone)) |z| {
        const v = zone(p, z);
        const k = p.amount / 100;
        s.zones[@backingInt(z)] = .{ .hue = v.hue, .strength = v.strength / 100 * k, .saturation = v.saturation / 100 * k, .stops = v.brilliance / 100 * cg.max_stops * restAmount(p) };
    }
    return s;
}

/// `p` with its zones' tints and saturations set to `fit` (a `kernels.colour_match.Fit`),
/// measured from `from`, the amount back to all of it; brilliance and vibrance kept as much as
/// they applied, and the zone edges. A zone with no tint keeps its hue.
pub fn matched(p: Params, fit: kernels.colour_match.Fit, from: Match) Params {
    var out = p;
    out.match = from;
    out.amount = 100;
    out.vibrance *= restAmount(p);
    for (std.enums.values(Zone), fit) |z, g| {
        var v = zone(p, z);
        v.brilliance *= restAmount(p);
        const c = std.math.hypot(g.tint[0], g.tint[1]);
        v.strength = std.math.clamp(c / cg.max_tint * 100, 0, 100);
        if (c > 1e-6) v.hue = @mod(std.math.radiansToDegrees(std.math.atan2(g.tint[1], g.tint[0])), 360);
        v.saturation = std.math.clamp((g.gain - 1) * 100, -100, 100);
        out = withZone(out, z, v);
    }
    return out;
}

/// Zone `z` of `p` as a range of a mask's brightness: its four points (0-100, the outer ones
/// past the scale for the zones at its ends), for showing where it falls.
pub fn zoneRange(p: Params, z: Zone) [4]f32 {
    const f = settingsOf(p).fades();
    return switch (z) {
        .shadows => .{ -1, -1, f[0], f[1] },
        .midtones => .{ f[0], f[1], f[2], f[3] },
        .highlights => .{ f[2], f[3], 101, 101 },
    };
}

/// The zone a brightness `v` (0-100) is most in.
pub fn zoneAt(p: Params, v: f32) Zone {
    const f = settingsOf(p).fades();
    const w = cg.zoneWeights(v, f[0], f[1], f[2], f[3]);
    if (w[0] >= w[1] and w[0] >= w[2]) return .shadows;
    return if (w[2] > w[1]) .highlights else .midtones;
}

/// What a look is for: the part of the menu it is listed in.
pub const LookGroup = enum { base, cinema, film };

/// A look: a name, its group and the parameters it sets.
pub const Look = struct { name: []const u8, group: LookGroup, params: Params };

/// The looks offered, by name; those of a group together, in the groups' order.
pub const looks = [_]Look{
    .{ .name = "warm_shadows", .group = .base, .params = .{
        .shadows_hue = 50,
        .shadows_strength = 25,
        .shadows_saturation = 10,
    } },
    .{ .name = "golden_hour", .group = .base, .params = .{
        .shadows_hue = 35,
        .shadows_strength = 14,
        .midtones_hue = 60,
        .midtones_strength = 22,
        .midtones_saturation = 8,
        .highlights_hue = 68,
        .highlights_strength = 36,
        .highlights_saturation = 8,
        .vibrance = 10,
    } },
    .{ .name = "vivid_landscape", .group = .base, .params = .{
        .shadows_saturation = 10,
        .midtones_saturation = 15,
        .vibrance = 35,
    } },
    .{ .name = "teal_orange", .group = .cinema, .params = .{
        .shadows_hue = 215,
        .shadows_strength = 30,
        .midtones_saturation = 5,
        .highlights_hue = 60,
        .highlights_strength = 22,
        .vibrance = 15,
    } },
    .{ .name = "bleach_bypass", .group = .cinema, .params = .{
        .shadows_saturation = -45,
        .shadows_brilliance = -20,
        .midtones_saturation = -50,
        .highlights_saturation = -40,
        .highlights_brilliance = 15,
    } },
    .{ .name = "tungsten_night", .group = .cinema, .params = .{
        .shadows_hue = 235,
        .shadows_strength = 34,
        .shadows_brilliance = -10,
        .midtones_hue = 225,
        .midtones_strength = 12,
        .midtones_saturation = -5,
        .highlights_hue = 65,
        .highlights_strength = 26,
        .highlights_saturation = 5,
        .vibrance = 10,
    } },
    .{ .name = "cinema_print", .group = .cinema, .params = .{
        .shadows_hue = 195,
        .shadows_strength = 28,
        .shadows_brilliance = -20,
        .midtones_hue = 60,
        .midtones_strength = 7,
        .midtones_saturation = 10,
        .highlights_hue = 80,
        .highlights_strength = 24,
        .highlights_brilliance = 5,
        .vibrance = 12,
    } },
    .{ .name = "muted_cinema", .group = .cinema, .params = .{
        .shadows_hue = 225,
        .shadows_strength = 14,
        .shadows_saturation = -25,
        .shadows_brilliance = 5,
        .midtones_hue = 200,
        .midtones_strength = 4,
        .midtones_saturation = -28,
        .highlights_hue = 90,
        .highlights_strength = 4,
        .highlights_saturation = -25,
        .highlights_brilliance = -5,
    } },
    .{ .name = "cool_film", .group = .film, .params = .{
        .shadows_hue = 235,
        .shadows_strength = 20,
        .midtones_saturation = -15,
        .highlights_hue = 85,
        .highlights_strength = 10,
        .highlights_brilliance = -10,
    } },
    .{ .name = "soft_portrait", .group = .film, .params = .{
        .shadows_hue = 40,
        .shadows_strength = 10,
        .shadows_saturation = -15,
        .shadows_brilliance = 20,
        .midtones_hue = 45,
        .midtones_strength = 9,
        .midtones_saturation = -12,
        .midtones_brilliance = 12,
        .highlights_hue = 60,
        .highlights_strength = 18,
        .highlights_saturation = -15,
        .vibrance = 10,
    } },
    .{ .name = "vivid_slide", .group = .film, .params = .{
        .shadows_hue = 265,
        .shadows_strength = 8,
        .shadows_saturation = 20,
        .shadows_brilliance = -30,
        .midtones_saturation = 25,
        .highlights_hue = 60,
        .highlights_strength = 4,
        .highlights_saturation = 18,
        .highlights_brilliance = 5,
        .vibrance = 25,
    } },
    .{ .name = "vintage_slide", .group = .film, .params = .{
        .shadows_hue = 20,
        .shadows_strength = 24,
        .shadows_saturation = 8,
        .shadows_brilliance = -35,
        .midtones_hue = 45,
        .midtones_strength = 9,
        .midtones_saturation = 14,
        .midtones_brilliance = -8,
        .highlights_hue = 80,
        .highlights_strength = 22,
        .vibrance = 5,
    } },
    .{ .name = "faded_print", .group = .film, .params = .{
        .shadows_hue = 340,
        .shadows_strength = 20,
        .shadows_saturation = -35,
        .shadows_brilliance = 20,
        .midtones_hue = 30,
        .midtones_strength = 6,
        .midtones_saturation = -35,
        .midtones_brilliance = 5,
        .highlights_hue = 90,
        .highlights_strength = 20,
        .highlights_saturation = -35,
        .highlights_brilliance = -8,
    } },
};

/// The look called `look_name`, if any.
pub fn lookNamed(look_name: []const u8) ?*const Look {
    for (&looks) |*l| if (std.mem.eql(u8, l.name, look_name)) return l;
    return null;
}

/// The look `p` is, if any (its zone edges and how much of it applies aside).
pub fn lookOf(p: Params) ?*const Look {
    for (&looks) |*l| if (std.meta.eql(l.params, bare(p))) return l;
    return null;
}

/// Whether `p` changes no colour, however much of it applies.
pub fn untouched(p: Params) bool {
    return std.meta.eql(Params{}, bare(p));
}

/// `p` applied whole, with the default zone edges.
fn bare(p: Params) Params {
    var out = withEdgesOf(p, .{});
    out.amount = 100;
    return out;
}

/// `p` with the zone edges of `from`.
pub fn withEdgesOf(p: Params, from: Params) Params {
    var out = p;
    out.shadows_end = from.shadows_end;
    out.highlights_start = from.highlights_start;
    out.softness = from.softness;
    return out;
}

test settingsOf {
    try std.testing.expect(settingsOf(.{}).neutral());
    const s = settingsOf(.{ .midtones_strength = 40, .highlights_brilliance = -50, .vibrance = 20 });
    try std.testing.expectEqual(@as(f32, 0.4), s.zones[1].strength);
    try std.testing.expectEqual(@as(f32, 40), s.zones[1].hue);
    try std.testing.expectEqual(@as(f32, -0.5), s.zones[2].stops);
    try std.testing.expectEqual(@as(f32, 0.2), s.vibrance);
}

test matched {
    const fit: kernels.colour_match.Fit = .{ .{}, .{ .tint = .{ 0, 0.1 }, .gain = 1.3 }, .{ .tint = .{ -0.4, 0 }, .gain = 3 } };
    const p = matched(.{ .shadows_hue = 10, .midtones_brilliance = 20, .vibrance = 5, .match = .photo, .amount = 40 }, fit, .camera);
    try std.testing.expectEqual(Match.camera, p.match);
    try std.testing.expectEqual(@as(f32, 100), p.amount);
    // No tint: the hue stays, no strength.
    try std.testing.expectEqual(@as(f32, 10), p.shadows_hue);
    try std.testing.expectEqual(@as(f32, 0), p.shadows_strength);
    try std.testing.expectApproxEqAbs(@as(f32, 90), p.midtones_hue, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 50), p.midtones_strength, 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 30), p.midtones_saturation, 1e-3);
    try std.testing.expectEqual(@as(f32, 20), p.midtones_brilliance);
    // Past the grading's reach: cut to it.
    try std.testing.expectApproxEqAbs(@as(f32, 180), p.highlights_hue, 1e-3);
    try std.testing.expectEqual(@as(f32, 100), p.highlights_strength);
    try std.testing.expectEqual(@as(f32, 100), p.highlights_saturation);
    try pipe.param.check(Params, p);
    // After a match the amount scales tints and saturations, not brilliance.
    const half = settingsOf(.{ .match = .photo, .midtones_strength = 40, .midtones_saturation = 20, .midtones_brilliance = 50, .amount = 50 });
    try std.testing.expectApproxEqAbs(@as(f32, 0.2), half.zones[1].strength, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), half.zones[1].saturation, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), half.zones[1].stops, 1e-6);
    // Otherwise everything.
    const look = settingsOf(.{ .midtones_strength = 40, .midtones_brilliance = 50, .vibrance = 20, .amount = 50 });
    try std.testing.expectApproxEqAbs(@as(f32, 0.2), look.zones[1].strength, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), look.zones[1].stops, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), look.vibrance, 1e-6);
    try std.testing.expect(settingsOf(.{ .midtones_strength = 40, .vibrance = 20, .amount = 0 }).neutral());
    // A match over part of a look keeps the light it had.
    const over = matched(.{ .midtones_brilliance = 40, .vibrance = 20, .amount = 50 }, @splat(.{}), .camera);
    try std.testing.expectApproxEqAbs(@as(f32, 20), over.midtones_brilliance, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 10), over.vibrance, 1e-4);
}

test "zones by name, the opposite, the zone at a brightness" {
    const p = withZone(.{}, .highlights, .{ .hue = 10, .strength = 5, .saturation = 0, .brilliance = 0 });
    try std.testing.expectEqual(@as(f32, 10), p.highlights_hue);
    try std.testing.expect(changed(p, .highlights) and !changed(p, .shadows));
    try std.testing.expectEqual(Zone.shadows, opposite(.highlights).?);
    try std.testing.expectEqual(null, opposite(.midtones));
    try std.testing.expectEqual(@as(f32, 30), complementary(210));
    try std.testing.expectEqual(Zone.shadows, zoneAt(.{}, 5));
    try std.testing.expectEqual(Zone.midtones, zoneAt(.{}, 53));
    try std.testing.expectEqual(Zone.highlights, zoneAt(.{}, 95));
    try std.testing.expectEqual([4]f32{ -1, -1, 23, 47 }, zoneRange(.{}, .shadows));
    for (&looks) |*l| {
        try pipe.param.check(Params, l.params);
        try std.testing.expectEqual(l, lookOf(l.params).?);
        try std.testing.expectEqual(l, lookOf(withEdgesOf(l.params, .{ .shadows_end = 20 })).?);
    }
    var partly = looks[0].params;
    partly.amount = 40;
    try std.testing.expectEqual(&looks[0], lookOf(partly).?);
    partly.match = .camera;
    try std.testing.expectEqual(null, lookOf(partly));
    try std.testing.expect(untouched(.{ .amount = 40, .softness = 5 }) and !untouched(.{ .vibrance = 1 }));
    for (looks[1..], looks[0 .. looks.len - 1]) |l, prev| try std.testing.expect(@backingInt(l.group) >= @backingInt(prev.group));
    try std.testing.expectEqual(null, lookOf(.{}));
    try std.testing.expect(lookNamed("cool_film") != null and lookNamed("cool") == null);
}
