//! Pixel-level SIMD helpers. A pixel is one `@Vector(4, f32)`: R, G, B and A, where A is
//! padding or a mask value (design_doc/architecture.md §7). Every function here is plain Zig
//! that also compiles to SPIR-V, so kernels can share it with the GPU.

const std = @import("std");

/// One RGBA pixel, linear scene-referred values.
pub const Pixel = @Vector(4, f32);

/// All four lanes set to `v`.
pub inline fn splat(v: f32) Pixel {
    return @splat(v);
}

/// Dot product of the RGB lanes; A is ignored.
pub inline fn dot3(a: Pixel, b: Pixel) f32 {
    const p = a * b;
    return p[0] + p[1] + p[2];
}

/// Each lane clamped to [lo, hi].
pub inline fn clamp(v: Pixel, lo: f32, hi: f32) Pixel {
    return @min(@max(v, splat(lo)), splat(hi));
}

/// Linear interpolation: `a` at t = 0, `b` at t = 1.
pub inline fn lerp(a: Pixel, b: Pixel, t: f32) Pixel {
    return a + (b - a) * splat(t);
}

/// `v` with lane 3 (A) replaced by `alpha`.
pub inline fn withAlpha(v: Pixel, alpha: f32) Pixel {
    var r = v;
    r[3] = alpha;
    return r;
}

test dot3 {
    try std.testing.expectEqual(@as(f32, 32), dot3(.{ 1, 2, 3, 100 }, .{ 4, 5, 6, 100 }));
}

test clamp {
    try std.testing.expectEqual(Pixel{ 0, 0.5, 1, 1 }, clamp(.{ -1, 0.5, 2, 7 }, 0, 1));
}

test lerp {
    try std.testing.expectEqual(Pixel{ 2, 2, 2, 2 }, lerp(splat(0), splat(4), 0.5));
    try std.testing.expectEqual(splat(4), lerp(splat(0), splat(4), 1));
}

test withAlpha {
    try std.testing.expectEqual(Pixel{ 1, 2, 3, 0 }, withAlpha(.{ 1, 2, 3, 4 }, 0));
}
