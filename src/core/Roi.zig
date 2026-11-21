//! Region of interest: what part of an image a pipeline stage must produce, and at what scale
//! (design_doc/architecture.md §7). `rect` is in output coordinates, i.e. already scaled:
//! full-image coordinates are `rect / scale`.

const std = @import("std");
const Rect = @import("Rect.zig");
const Roi = @This();

rect: Rect,
/// Output pixels per full-resolution pixel, in (0, 1]. 1 is full resolution.
scale: f32 = 1,

pub const Error = error{InvalidScale};

/// The whole image at full resolution.
pub fn full(width: u32, height: u32) Roi {
    return .{ .rect = .sized(width, height) };
}

/// The whole image scaled to fit in `max_width` × `max_height`, never enlarged.
pub fn fit(width: u32, height: u32, max_width: u32, max_height: u32) Roi {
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
    const r = fit(5184, 3888, 1000, 1000);
    try std.testing.expectEqual(@as(u32, 1000), r.rect.width);
    try std.testing.expectEqual(@as(u32, 750), r.rect.height);
    try std.testing.expectApproxEqAbs(@as(f32, 1000.0 / 5184.0), r.scale, 1e-6);

    const small = fit(100, 50, 1000, 1000); // never enlarged
    try std.testing.expectEqual(Roi.full(100, 50), small);

    const thin = fit(10000, 1, 100, 100); // never below one pixel
    try std.testing.expectEqual(@as(u32, 1), thin.rect.height);
}

test validate {
    try full(10, 10).validate();
    try std.testing.expectError(error.InvalidScale, (Roi{ .rect = .sized(1, 1), .scale = 0 }).validate());
    try std.testing.expectError(error.InvalidScale, (Roi{ .rect = .sized(1, 1), .scale = 1.5 }).validate());
    try std.testing.expectError(error.InvalidScale, (Roi{ .rect = .sized(1, 1), .scale = std.math.nan(f32) }).validate());
}
