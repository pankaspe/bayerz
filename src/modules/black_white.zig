//! Black and white: the photo made grey, its colours deciding how light each part turns out (a
//! lens filter, eight colours lightened or darkened), then finished as a print: contrast, fade,
//! toning and grain. Two stages of one module: the mix on the scene's light, after the colour
//! equalizers and before the colour gradings (a grading can tone the grey) and AgX; the finish
//! on the formed picture, after AgX, through the same mask. An adjustment: off until added,
//! repeatable, masked.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");
const bw = kernels.black_white;

pub const name = "black_white";
pub const doc = "Makes the photo black and white, its colours deciding each part's light, finished with contrast, fade, toning and grain";
pub const section: pipe.Section = .color_grading;
pub const masks = true;
pub const presence: pipe.Presence = .off;
pub const repeatable = true;

pub const Filter = bw.Filter;
pub const Toning = bw.Toning;
pub const Colour = bw.Colour;

pub const Params = struct {
    filter: Filter = .none,
    contrast: f32 = 0,
    fade: f32 = 0,
    grain: f32 = 0,
    grain_size: f32 = 1.5,
    red: f32 = 0,
    orange: f32 = 0,
    yellow: f32 = 0,
    green: f32 = 0,
    aqua: f32 = 0,
    blue: f32 = 0,
    purple: f32 = 0,
    magenta: f32 = 0,
    toning: Toning = .none,
    toning_strength: f32 = 50,
    mix_red: f32 = 0,
    mix_green: f32 = 0,
    mix_blue: f32 = 0,

    pub const meta = .{
        .filter = .{ .group = .filter, .doc = "A lens filter: the colours of its own hue come out lighter, the opposite ones darker (red: dark skies, yellow: a little; green: foliage; blue: haze)" },
        .contrast = .{ .whole = true, .group = .finish, .min = -100.0, .max = 100.0, .unit = .percent, .doc = "Darker shadows and brighter lights about the middle; negative for a flatter print" },
        .fade = .{ .whole = true, .group = .finish, .min = 0.0, .max = 100.0, .unit = .percent, .doc = "Blacks lifted to a grey, a matte print" },
        .grain = .{ .whole = true, .group = .finish, .min = 0.0, .max = 100.0, .unit = .percent, .doc = "Film grain over the photo, most in the midtones" },
        .grain_size = .{ .group = .finish, .min = kernels.grain.min_size, .max = kernels.grain.max_size, .advanced = true, .doc = "The grain's size, in pixels of the photo at full size" },
        .red = .{ .group = .colours, .min = -bw.max_stops, .max = bw.max_stops, .unit = .ev, .advanced = true, .doc = "Red parts of the photo lighter or darker, in stops" },
        .orange = .{ .group = .colours, .min = -bw.max_stops, .max = bw.max_stops, .unit = .ev, .advanced = true, .doc = "Orange parts (skin, brick) lighter or darker, in stops" },
        .yellow = .{ .group = .colours, .min = -bw.max_stops, .max = bw.max_stops, .unit = .ev, .advanced = true, .doc = "Yellow parts lighter or darker, in stops" },
        .green = .{ .group = .colours, .min = -bw.max_stops, .max = bw.max_stops, .unit = .ev, .advanced = true, .doc = "Green parts (foliage) lighter or darker, in stops" },
        .aqua = .{ .group = .colours, .min = -bw.max_stops, .max = bw.max_stops, .unit = .ev, .advanced = true, .doc = "Aqua parts (water, a pale sky) lighter or darker, in stops" },
        .blue = .{ .group = .colours, .min = -bw.max_stops, .max = bw.max_stops, .unit = .ev, .advanced = true, .doc = "Blue parts (the sky) lighter or darker, in stops" },
        .purple = .{ .group = .colours, .min = -bw.max_stops, .max = bw.max_stops, .unit = .ev, .advanced = true, .doc = "Purple parts lighter or darker, in stops" },
        .magenta = .{ .group = .colours, .min = -bw.max_stops, .max = bw.max_stops, .unit = .ev, .advanced = true, .doc = "Magenta parts lighter or darker, in stops" },
        .toning = .{ .group = .toning, .advanced = true, .doc = "A tint over the grey: sepia, warm, selenium (cool purple shadows) or cool" },
        .toning_strength = .{ .whole = true, .group = .toning, .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "How strong the toning is" },
        .mix_red = .{ .whole = true, .group = .mix, .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "More or less of the red channel in the grey, beyond the filter's" },
        .mix_green = .{ .whole = true, .group = .mix, .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "More or less of the green channel in the grey, beyond the filter's" },
        .mix_blue = .{ .whole = true, .group = .mix, .min = -100.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "More or less of the blue channel in the grey, beyond the filter's" },
    };
};

/// Colour `c`'s stops in `p`.
pub fn colour(p: Params, c: Colour) f32 {
    switch (c) {
        inline else => |tag| return @field(p, @tagName(tag)),
    }
}

/// `p` with colour `c` at `stops` (within range).
pub fn withColour(p: Params, c: Colour, stops: f32) Params {
    var out = p;
    switch (c) {
        inline else => |tag| @field(out, @tagName(tag)) = std.math.clamp(stops, -bw.max_stops, bw.max_stops),
    }
    return out;
}

/// The kernels' form of the mix.
pub fn mixOf(p: Params) bw.Mix {
    const f = bw.filter_weights[@backingInt(p.filter)];
    var m: bw.Mix = .{ .weights = .{ f[0] * (1 + p.mix_red / 100), f[1] * (1 + p.mix_green / 100), f[2] * (1 + p.mix_blue / 100) } };
    for (std.enums.values(Colour)) |c| m.colours[@backingInt(c)] = colour(p, c);
    return m;
}

/// The kernels' form of the finish.
pub fn finishOf(p: Params) bw.Finish {
    return .{
        .contrast = p.contrast / 100,
        .fade = p.fade / 100,
        .toning = p.toning,
        .toning_strength = p.toning_strength / 100,
        .grain = p.grain / 100,
        .grain_size = p.grain_size,
    };
}

/// The two colours whose hues lie on either side of `hue` (Oklab's degrees), and how much of
/// each acts there (summing to one): what moving that hue's light moves.
pub fn nearest(hue: f32) [2]struct { colour: Colour, share: f32 } {
    const h = @mod(hue, 360);
    var k: usize = 7;
    for (bw.hues, 0..) |at, i| {
        if (h >= at) k = i;
    }
    // Before the first hue: between magenta and red.
    if (h < bw.hues[0]) k = 7;
    const next = (k + 1) % 8;
    const a = bw.hues[k];
    var b = bw.hues[next];
    var x = h;
    if (b <= a) b += 360;
    if (x < a) x += 360;
    const t = std.math.clamp((x - a) / (b - a), 0, 1);
    const s = 0.5 + 0.5 * @cos(std.math.pi * t);
    return .{ .{ .colour = @fromBackingInt(@intCast(k)), .share = s }, .{ .colour = @fromBackingInt(@intCast(next)), .share = 1 - s } };
}

/// A look: a name and the parameters it sets.
pub const Look = struct { name: []const u8, params: Params };

/// The looks offered, in the grid's order. Values tuned on photos, to be confirmed on the
/// author's own.
pub const looks = [_]Look{
    .{ .name = "classic", .params = .{ .filter = .yellow, .contrast = 15 } },
    .{ .name = "dramatic", .params = .{ .filter = .red, .contrast = 40, .grain = 30, .blue = -0.5 } },
    .{ .name = "soft_matte", .params = .{ .contrast = -20, .fade = 40, .grain = 10 } },
    .{ .name = "vintage", .params = .{ .filter = .orange, .contrast = -10, .fade = 20, .grain = 45, .toning = .sepia, .toning_strength = 70 } },
    .{ .name = "noir", .params = .{ .filter = .orange, .contrast = 70, .grain = 25, .blue = -0.7, .aqua = -0.4 } },
    .{ .name = "high_key", .params = .{ .filter = .blue, .contrast = -25, .fade = 10, .yellow = 0.4, .orange = 0.5, .red = 0.3 } },
    .{ .name = "infrared", .params = .{ .filter = .red, .contrast = 30, .green = 1.6, .yellow = 1.2, .aqua = -1, .blue = -1.5 } },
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

test mixOf {
    const m = mixOf(.{});
    try std.testing.expectEqual(bw.filter_weights[0], m.weights);
    try std.testing.expect(!m.coloured());
    const r = mixOf(.{ .filter = .red, .mix_green = 100, .blue = -1 });
    try std.testing.expectApproxEqAbs(@as(f32, 0.3), r.weights[1], 1e-6);
    try std.testing.expectEqual(@as(f32, -1), r.colours[@backingInt(Colour.blue)]);
}

test finishOf {
    try std.testing.expect(finishOf(.{}).neutral());
    const f = finishOf(.{ .contrast = -50, .grain = 20, .toning = .cool });
    try std.testing.expectEqual(@as(f32, -0.5), f.contrast);
    try std.testing.expectEqual(@as(f32, 0.2), f.grain);
    try std.testing.expectEqual(@as(f32, 0.5), f.toning_strength);
}

test nearest {
    const at_blue = nearest(260);
    try std.testing.expectEqual(Colour.blue, at_blue[0].colour);
    try std.testing.expectApproxEqAbs(@as(f32, 1), at_blue[0].share, 1e-6);
    const between = nearest(345);
    try std.testing.expectEqual(Colour.magenta, between[0].colour);
    try std.testing.expectEqual(Colour.red, between[1].colour);
    const low = nearest(10);
    try std.testing.expectEqual(Colour.magenta, low[0].colour);
    try std.testing.expectEqual(Colour.red, low[1].colour);
    try std.testing.expect(low[1].share > low[0].share);
    try std.testing.expectApproxEqAbs(@as(f32, 1), low[0].share + low[1].share, 1e-6);
}

test withColour {
    const p = withColour(.{}, .green, 5);
    try std.testing.expectEqual(bw.max_stops, p.green);
    try std.testing.expectEqual(bw.max_stops, colour(p, .green));
}

test "looks are within range and apart; the defaults are none" {
    for (&looks, 0..) |*l, i| {
        try pipe.param.check(Params, l.params);
        try std.testing.expectEqual(l, lookOf(l.params).?);
        for (looks[0..i]) |o| try std.testing.expect(!std.meta.eql(o.params, l.params));
    }
    try std.testing.expectEqual(null, lookOf(.{}));
    try std.testing.expect(lookNamed("noir") != null and lookNamed("film") == null);
}
