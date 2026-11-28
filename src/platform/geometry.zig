//! Logical and physical pixels. The UI lays out in logical pixels; buffers are physical. A
//! scale is kept in 120ths (120 = 1.0): Wayland's fractional scale, Windows' DPI / 96 and
//! macOS's backing factor are all exact there, so a size converts the same way on every OS.

const std = @import("std");

/// Largest width or height of a window's buffer, in physical pixels (Vulkan's common limit).
pub const max_side: u32 = 16_384;

/// A point or a distance in logical pixels.
pub const Point = struct {
    x: f32,
    y: f32,

    pub fn finite(p: Point) bool {
        return std.math.isFinite(p.x) and std.math.isFinite(p.y);
    }
};

/// A size in logical pixels.
pub const Size = struct { w: f32, h: f32 };

/// A size in physical pixels.
pub const PhysicalSize = struct { w: u32, h: u32 };

/// Physical pixels per logical pixel, in 120ths.
pub const Scale = struct {
    per120: u32,

    pub const one: Scale = .{ .per120 = 120 };
    /// From a quarter to eight: every display today, and nothing that is not one.
    pub const min: u32 = 30;
    pub const max: u32 = 960;

    pub fn integer(n: u32) Scale {
        return .{ .per120 = n *| 120 };
    }

    pub fn valid(s: Scale) bool {
        return s.per120 >= min and s.per120 <= max;
    }

    pub fn factor(s: Scale) f32 {
        return @as(f32, @floatFromInt(s.per120)) / 120.0;
    }

    /// A logical length to physical pixels, rounded half away from zero (as Wayland's
    /// fractional scale rounds a buffer's size).
    pub fn toPhysical(s: Scale, logical: u32) u64 {
        return (@as(u64, logical) * s.per120 + 60) / 120;
    }

    pub fn pointToPhysical(s: Scale, p: Point) Point {
        const f = s.factor();
        return .{ .x = p.x * f, .y = p.y * f };
    }

    pub fn pointToLogical(s: Scale, p: Point) Point {
        const f = s.factor();
        return .{ .x = p.x / f, .y = p.y / f };
    }
};

pub const Error = error{InvalidGeometry};

/// A window's size: its buffer in physical pixels and the scale it is shown at. The physical
/// size is the truth; the logical one is derived from it.
pub const Geometry = struct {
    physical: PhysicalSize,
    scale: Scale,

    /// From a logical size (Wayland: what the compositor configures).
    pub fn fromLogical(w: u32, h: u32, scale: Scale) Error!Geometry {
        if (!scale.valid()) return error.InvalidGeometry;
        const pw = scale.toPhysical(w);
        const ph = scale.toPhysical(h);
        if (pw > max_side or ph > max_side) return error.InvalidGeometry;
        return check(.{ .physical = .{ .w = @intCast(pw), .h = @intCast(ph) }, .scale = scale });
    }

    /// From a physical size (Windows: what the window procedure is told).
    pub fn fromPhysical(w: u32, h: u32, scale: Scale) Error!Geometry {
        return check(.{ .physical = .{ .w = w, .h = h }, .scale = scale });
    }

    pub fn check(g: Geometry) Error!Geometry {
        if (!g.scale.valid()) return error.InvalidGeometry;
        if (g.physical.w == 0 or g.physical.h == 0) return error.InvalidGeometry;
        if (g.physical.w > max_side or g.physical.h > max_side) return error.InvalidGeometry;
        return g;
    }

    pub fn logical(g: Geometry) Size {
        const f = g.scale.factor();
        return .{
            .w = @as(f32, @floatFromInt(g.physical.w)) / f,
            .h = @as(f32, @floatFromInt(g.physical.h)) / f,
        };
    }
};
