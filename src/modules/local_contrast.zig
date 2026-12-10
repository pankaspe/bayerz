//! Local contrast: texture and depth brought out (or softened) at three sizes, without
//! changing the photo's overall contrast; steps of light larger than the edge threshold are
//! kept as they are, so no halos. On the scene's light before AgX, after the exposures and
//! before the colour modules (their zones see the light it leaves); colours kept. An
//! adjustment: off until added, repeatable, masked. Its sizes are of the whole photo: a
//! smaller view shows the same detail at its own size.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");
const lc = kernels.local_contrast;

pub const name = "local_contrast";
pub const doc = "Brings out texture and depth without changing the photo's overall contrast";
pub const section: pipe.Section = .detail;
pub const masks = true;
pub const presence: pipe.Presence = .off;
pub const repeatable = true;

pub const Params = struct {
    fine: f32 = 25,
    medium: f32 = 35,
    coarse: f32 = 20,
    shadows: f32 = 100,
    highlights: f32 = 70,
    threshold: f32 = 1.5,

    pub const meta = .{
        .fine = .{ .whole = true, .group = .size, .min = -100.0, .max = 100.0, .unit = .percent, .doc = "Texture: the finest detail (a few pixels of the whole photo), from -100 smoothed away to +100 twice as strong" },
        .medium = .{ .whole = true, .group = .size, .min = -100.0, .max = 100.0, .unit = .percent, .doc = "Detail of medium size (tens of pixels): shapes within the subject" },
        .coarse = .{ .whole = true, .group = .size, .min = -100.0, .max = 100.0, .unit = .percent, .doc = "Clarity: large areas of light against their surroundings (hundreds of pixels), depth" },
        .shadows = .{ .whole = true, .group = .where, .min = 0.0, .max = 100.0, .unit = .percent, .doc = "How much it acts in the shadows: lower to leave their noise alone" },
        .highlights = .{ .whole = true, .group = .where, .min = 0.0, .max = 100.0, .unit = .percent, .doc = "How much it acts in the highlights: lower to keep clouds and skin soft" },
        .threshold = .{ .group = .where, .min = 0.5, .max = 4.0, .unit = .ev, .advanced = true, .doc = "Steps of light larger than this (in stops) are edges, kept as they are: lower for no halos at all, higher for more depth" },
    };
};

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) lc.Settings {
    return .{
        .fine = p.fine / 100,
        .medium = p.medium / 100,
        .coarse = p.coarse / 100,
        .shadows = p.shadows / 100,
        .highlights = p.highlights / 100,
        .threshold = p.threshold,
    };
}

/// A look: a name and the parameters it sets.
pub const Look = struct { name: []const u8, params: Params };

/// The looks offered, by name, in the menu's order: four strengths, then for kinds of photo.
/// Natural is the defaults.
pub const looks = [_]Look{
    .{ .name = "subtle", .params = .{ .fine = 10, .medium = 15, .coarse = 10 } },
    .{ .name = "natural", .params = .{} },
    .{ .name = "strong", .params = .{ .fine = 45, .medium = 60, .coarse = 40, .highlights = 60 } },
    .{ .name = "dramatic", .params = .{ .fine = 70, .medium = 90, .coarse = 75, .shadows = 90, .highlights = 50, .threshold = 2 } },
    .{ .name = "texture", .params = .{ .fine = 50, .medium = 15, .coarse = 0 } },
    .{ .name = "clarity", .params = .{ .fine = 0, .medium = 25, .coarse = 50 } },
    .{ .name = "landscape", .params = .{ .fine = 35, .medium = 40, .coarse = 40, .shadows = 80, .highlights = 60 } },
    .{ .name = "soft_skin", .params = .{ .fine = -40, .medium = -10, .coarse = 10, .shadows = 100, .highlights = 100 } },
    .{ .name = "architecture", .params = .{ .fine = 30, .medium = 45, .coarse = 20, .highlights = 80, .threshold = 1 } },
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
    const s = settingsOf(.{});
    try std.testing.expectEqual(@as(f32, 0.25), s.fine);
    try std.testing.expectEqual(@as(f32, 0.7), s.highlights);
    try std.testing.expectEqual(@as(f32, 1.5), s.threshold);
    try std.testing.expect(settingsOf(.{ .fine = 0, .medium = 0, .coarse = 0 }).neutral());
}

test "looks are within range and apart; the defaults are Natural" {
    for (&looks, 0..) |*l, i| {
        try pipe.param.check(Params, l.params);
        try std.testing.expectEqual(l, lookOf(l.params).?);
        for (looks[0..i]) |o| try std.testing.expect(!std.meta.eql(o.params, l.params));
    }
    try std.testing.expectEqualStrings("natural", lookOf(.{}).?.name);
    try std.testing.expectEqual(null, lookOf(.{ .fine = 26 }));
    try std.testing.expect(lookNamed("dramatic") != null and lookNamed("drama") == null);
}
