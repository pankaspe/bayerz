//! From an edit to what the fixed chain of the kernels runs (`kernels.develop.Options`, the same
//! on the CPU and the GPU). Instances of exposure without a mask scale every pixel alike, so
//! together they are one factor, folded into the input colour matrix as before; an instance
//! with a mask needs the mask kernels, which the chain does not have yet.

const std = @import("std");
const kernels = @import("bz_kernels");
const Edit = @import("Edit.zig");

pub const Error = error{
    /// A mask the chain cannot apply yet.
    MasksUnsupported,
};

pub fn options(e: *const Edit) Error!kernels.develop.Options {
    var ev: f64 = 0;
    for (e.instances.items) |i| switch (i.params) {
        .exposure => |p| {
            if (i.mask.len != 0) return error.MasksUnsupported;
            // Without a mask, opacity blends the scaled light with the light itself: a factor
            // of 1 + (2^ev − 1)·opacity, which stays a factor. At full opacity the stops add.
            ev += if (i.opacity == 1) p.ev else std.math.log2(1 + (std.math.exp2(@as(f64, p.ev)) - 1) * i.opacity);
        },
        .demosaic, .agx => {},
    };
    return .{ .ev = @floatCast(ev) };
}

const testing = std.testing;

test "exposures add up, opacity scales the light, masks wait" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try testing.expectEqual(@as(f32, 0), (try options(&e)).ev);
    try e.set(gpa, "exposure.ev", "1.5", null);
    try testing.expectEqual(@as(f32, 1.5), (try options(&e)).ev);
    try e.set(gpa, "exposure:sky.ev", "-0.5", null);
    try testing.expectEqual(@as(f32, 1), (try options(&e)).ev);

    // Half of a doubling: a factor of 1.5.
    try e.set(gpa, "exposure:sky.ev", "1", null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{}, 0.5, null);
    try testing.expectApproxEqAbs(@as(f32, 1.5 + std.math.log2(1.5)), (try options(&e)).ev, 1e-6);

    try e.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 0.5 }, .to = .{ 0, 0 } } } }}, 1, null);
    try testing.expectError(error.MasksUnsupported, options(&e));
}
