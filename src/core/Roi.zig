//! Region of interest: what part of an image a pipeline stage must produce, and at what scale
//! (design_doc/architecture.md §7). `rect` is in output coordinates, i.e. already scaled:
//! full-image coordinates are `rect / scale`.

const std = @import("std");
const Rect = @import("Rect.zig");
const Roi = @This();

/// The region, in output (scaled) coordinates.
rect: Rect,
/// Output pixels per full-resolution pixel, in (0, 1]. 1 is full resolution.
scale: f32 = 1,

/// Why a Roi is invalid.
pub const Error = error{ InvalidScale, EmptyTarget };

/// The whole image at full resolution.
pub fn full(width: u32, height: u32) Roi {
    return .{ .rect = .sized(width, height) };
}

/// The whole image scaled to fit in `max_width` × `max_height`, never enlarged.
/// A zero-sized target has no valid scale: `error.EmptyTarget`.
pub fn fit(width: u32, height: u32, max_width: u32, max_height: u32) Error!Roi {
    if (max_width == 0 or max_height == 0) return error.EmptyTarget;
    if (width == 0 or height == 0) return full(width, height);
    const sx = @as(f64, @floatFromInt(max_width)) / @as(f64, @floatFromInt(width));
    const sy = @as(f64, @floatFromInt(max_height)) / @as(f64, @floatFromInt(height));
    const s = @min(1.0, sx, sy);
    return .{
        .rect = .sized(scaledLength(width, s), scaledLength(height, s)),
        .scale = @floatCast(s),
    };
}

/// Checks the invariant on `scale`; use on any Roi built from outside data.
pub fn validate(roi: Roi) Error!void {
    if (!(roi.scale > 0 and roi.scale <= 1)) return error.InvalidScale; // also rejects NaN
}

fn scaledLength(length: u32, s: f64) u32 {
    // At least one pixel, never more than the original.
    const v: u32 = @intFromFloat(@floor(@as(f64, @floatFromInt(length)) * s));
    return std.math.clamp(v, 1, length);
}

test fit {
    const r = try fit(5184, 3888, 1000, 1000);
    try std.testing.expectEqual(@as(u32, 1000), r.rect.width);
    try std.testing.expectEqual(@as(u32, 750), r.rect.height);
    try std.testing.expectApproxEqAbs(@as(f32, 1000.0 / 5184.0), r.scale, 1e-6);

    const small = try fit(100, 50, 1000, 1000); // never enlarged
    try std.testing.expectEqual(Roi.full(100, 50), small);

    const thin = try fit(10000, 1, 100, 100); // never below one pixel
    try std.testing.expectEqual(@as(u32, 1), thin.rect.height);

    try std.testing.expectError(error.EmptyTarget, fit(100, 100, 0, 50));
    try std.testing.expectError(error.EmptyTarget, fit(100, 100, 50, 0));
    // Every successful fit is valid.
    try (try fit(65535, 3, 1, 1)).validate();
}

test validate {
    try full(10, 10).validate();
    try std.testing.expectError(error.InvalidScale, (Roi{ .rect = .sized(1, 1), .scale = 0 }).validate());
    try std.testing.expectError(error.InvalidScale, (Roi{ .rect = .sized(1, 1), .scale = 1.5 }).validate());
    try std.testing.expectError(error.InvalidScale, (Roi{ .rect = .sized(1, 1), .scale = std.math.nan(f32) }).validate());
}
