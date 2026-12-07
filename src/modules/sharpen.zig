//! Sharpen: the bite, on the formed picture (after AgX), on its luminance alone so edges gain no
//! colour fringes. Off until switched on; repeatable and masked, so a subject and a sky can be
//! sharpened apart. Its radius is in pixels of the full picture: on a picture made smaller the
//! sharpening shrinks with it (output sharpening, at export, is for the final size).

const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");

pub const name = "sharpen";
pub const doc = "Sharpens the formed picture's detail, on its luminance only: no colour fringes, halos under control";
pub const section: pipe.Section = .detail;
pub const masks = true;
pub const presence: pipe.Presence = .off;
pub const repeatable = true;

const own: kernels.unsharp.Settings = .{};

pub const Params = struct {
    amount: f32 = own.amount * 100,
    radius: f32 = own.radius,
    threshold: f32 = own.threshold * 100,
    edges: f32 = own.edges * 100,
    halo_light: f32 = own.halo_light * 100,
    halo_dark: f32 = own.halo_dark * 100,
    fine: f32 = own.fine * 100,
    medium: f32 = own.medium * 100,
    coarse: f32 = own.coarse * 100,

    pub const meta = .{
        .amount = .{ .min = 0.0, .max = 500.0, .unit = .percent, .doc = "How much detail is added: 100 the detail once more, 300 hard (for the web)" },
        .radius = .{ .min = 0.3, .max = 3.0, .doc = "The size of the detail sharpened, in pixels: under 1 the finest texture, 2-3 larger shapes" },
        .threshold = .{ .min = 0.0, .max = 5.0, .unit = .percent, .doc = "Differences smaller than this are not sharpened, so faint noise stays as it is" },
        .edges = .{ .min = 0.0, .max = 100.0, .unit = .percent, .doc = "Spares flat areas (sky, skin): 0 sharpens everywhere, 100 only strong edges" },
        .halo_light = .{ .min = 0.0, .max = 100.0, .unit = .percent, .doc = "How much of the bright rim beside an edge is kept: 0 none (no light halos), 100 all" },
        .halo_dark = .{ .min = 0.0, .max = 100.0, .unit = .percent, .doc = "How much of the dark rim beside an edge is kept: 0 none (no dark halos), 100 all" },
        .fine = .{ .min = 0.0, .max = 200.0, .unit = .percent, .advanced = true, .doc = "Detail of the radius' own size" },
        .medium = .{ .min = 0.0, .max = 200.0, .unit = .percent, .advanced = true, .doc = "Detail twice the radius: structure" },
        .coarse = .{ .min = 0.0, .max = 200.0, .unit = .percent, .advanced = true, .doc = "Detail four times the radius: shapes, a touch of local contrast" },
    };
};

/// Low, medium (the defaults) and high.
pub const presets = [3]Params{
    .{ .amount = 60, .radius = 0.8 },
    .{},
    .{ .amount = 180, .radius = 1.2, .edges = 20 },
};

/// The kernels' form of the parameters.
pub fn settingsOf(p: Params) kernels.unsharp.Settings {
    return .{
        .amount = p.amount / 100,
        .radius = p.radius,
        .threshold = p.threshold / 100,
        .edges = p.edges / 100,
        .halo_light = p.halo_light / 100,
        .halo_dark = p.halo_dark / 100,
        .fine = p.fine / 100,
        .medium = p.medium / 100,
        .coarse = p.coarse / 100,
    };
}

test settingsOf {
    const std = @import("std");
    try std.testing.expectEqual(own, settingsOf(.{}));
    const s = settingsOf(.{ .amount = 300, .edges = 40, .coarse = 50 });
    try std.testing.expectEqual(@as(f32, 3), s.amount);
    try std.testing.expectEqual(@as(f32, 0.4), s.edges);
    try std.testing.expectEqual(@as(f32, 0.5), s.coarse);
}
