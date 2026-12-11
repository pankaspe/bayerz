//! Crop and straighten: the picture turned to level its horizon, then cut to a rectangle. The
//! picture's last resampling does it (with the lens corrections), so it is read once. Masks
//! and drawn shapes stay where they are on the whole photo: cropping never moves them.

const std = @import("std");
const pipe = @import("bz_pipe");
const kernels = @import("bz_kernels");
const Edit = @import("Edit.zig");
const Crop = kernels.crop.Crop;

pub const name = "crop";
pub const doc = "Straightens the photo and cuts it to a rectangle, freely or at a fixed shape";
pub const section: pipe.Section = .base;
/// It cuts the whole picture: masks are drawn on the picture before it.
pub const masks = false;
pub const presence: pipe.Presence = .on;
pub const repeatable = false;

/// The shapes a crop may keep: the long side over the short one, either way round.
pub const Aspect = enum {
    free,
    /// The photo's own.
    original,
    square,
    four_five,
    three_two,
    four_three,
    sixteen_nine,

    /// The long side over the short (the photo's own for `original`); null: any.
    pub fn ratio(a: Aspect, photo: f64) ?f64 {
        return switch (a) {
            .free => null,
            .original => if (photo >= 1) photo else 1 / photo,
            .square => 1,
            .four_five => 5.0 / 4.0,
            .three_two => 3.0 / 2.0,
            .four_three => 4.0 / 3.0,
            .sixteen_nine => 16.0 / 9.0,
        };
    }
};

pub const Params = struct {
    angle: f32 = 0,
    aspect: Aspect = .original,
    x: f32 = 50,
    y: f32 = 50,
    width: f32 = 100,
    height: f32 = 100,

    pub const meta = .{
        .angle = .{ .min = -45.0, .max = 45.0, .unit = .degrees, .doc = "How far the photo is turned to straighten it: positive clockwise" },
        .aspect = .{ .doc = "The shape kept while the crop is drawn: free, original (the photo's), square, four_five, three_two, four_three, sixteen_nine; either way round" },
        .x = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "The kept part's centre, across the photo from its left edge" },
        .y = .{ .min = 0.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "The kept part's centre, down the photo from its top edge" },
        .width = .{ .min = 1.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "The kept part's width, of the photo's" },
        .height = .{ .min = 1.0, .max = 100.0, .unit = .percent, .advanced = true, .doc = "The kept part's height, of the photo's" },
    };
};

/// The kernels' form of the parameters (not yet fitted to a photo).
pub fn cropOf(p: Params) Crop {
    return .{
        .angle = p.angle,
        .x = @as(f64, p.x) / 100,
        .y = @as(f64, p.y) / 100,
        .width = @as(f64, p.width) / 100,
        .height = @as(f64, p.height) / 100,
    };
}

/// The parameters of `c`, `aspect` kept.
pub fn paramsOf(c: Crop, aspect: Aspect) Params {
    return .{
        .angle = @floatCast(c.angle),
        .aspect = aspect,
        .x = @floatCast(c.x * 100),
        .y = @floatCast(c.y * 100),
        .width = @floatCast(c.width * 100),
        .height = @floatCast(c.height * 100),
    };
}

/// The crop edit `e` makes: its own instance's when on, else none.
pub fn of(e: *const Edit) Crop {
    const own = e.find(.crop, "") orelse return .whole;
    if (!own.enabled) return .whole;
    return cropOf(own.params.crop);
}

test cropOf {
    try std.testing.expect(cropOf(.{}).isWhole());
    const p: Params = .{ .angle = 2.5, .x = 40, .y = 60, .width = 50, .height = 25 };
    const back = paramsOf(cropOf(p), p.aspect);
    try std.testing.expectEqual(p, back);
    try std.testing.expectEqual(@as(?f64, 1.5), Aspect.three_two.ratio(1));
    try std.testing.expectEqual(@as(?f64, 1.5), Aspect.original.ratio(2.0 / 3.0));
    try std.testing.expectEqual(@as(?f64, null), Aspect.free.ratio(1.5));
}
