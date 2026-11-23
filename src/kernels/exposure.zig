//! Exposure: linear light times 2^EV. A stop is a doubling; scene-referred values are not
//! clipped, so brightening and darkening are exact inverses (up to rounding).

const std = @import("std");
const core = @import("bz_core");

/// The factor for `ev` stops.
pub fn gain(ev: f32) f32 {
    return std.math.exp2(ev);
}

/// What the GPU entry point receives as push constants.
pub const Push = extern struct {
    /// `gain(ev)`.
    factor: f32,
    /// Pixels in the buffer.
    count: u32,
};

/// One pixel scaled by `factor` (alpha untouched). The CPU driver and the GPU entry point
/// both call this.
pub inline fn pixel(p: core.Pixel, factor: f32) core.Pixel {
    return core.simd.withAlpha(p * core.simd.splat(factor), p[3]);
}

/// Scales the colour of every pixel of `image` by `gain(ev)`, in place (alpha untouched).
pub fn apply(io: std.Io, image: core.Image, ev: f32) error{Canceled}!void {
    const ctx: Context = .{ .image = image, .factor = gain(ev) };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), image.height, 16);
    try core.parallel.forRange(io, image.height, grain, &ctx, band);
}

const Context = struct {
    image: core.Image,
    factor: f32,
};

fn band(c: *const Context, begin: usize, end: usize) void {
    for (begin..end) |y| {
        for (c.image.row(@intCast(y))) |*p| p.* = pixel(p.*, c.factor);
    }
}

test "stops are doublings" {
    try std.testing.expectEqual(@as(f32, 1), gain(0));
    try std.testing.expectEqual(@as(f32, 4), gain(2));
    try std.testing.expectEqual(@as(f32, 0.5), gain(-1));
    try std.testing.expectApproxEqRel(@as(f32, 1.4142135), gain(0.5), 1e-6);
}

test "an image, and back" {
    const gpa = std.testing.allocator;
    var image = try core.Image.init(gpa, 37, 40);
    defer image.deinit(gpa);
    image.view().fill(.{ 0.2, 0.5, 1.5, 0.3 });
    try apply(std.testing.io, image, 1.5);
    const p: [4]f32 = image.row(7)[11];
    try std.testing.expectApproxEqRel(@as(f32, 0.2 * 2.828427), p[0], 1e-6);
    try std.testing.expectApproxEqRel(@as(f32, 1.5 * 2.828427), p[2], 1e-6);
    try std.testing.expectEqual(@as(f32, 0.3), p[3]);
    try apply(std.testing.io, image, -1.5);
    const q: [4]f32 = image.row(39)[36];
    try std.testing.expectApproxEqRel(@as(f32, 0.5), q[1], 1e-6);
}
