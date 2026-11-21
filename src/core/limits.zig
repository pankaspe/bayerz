//! Hard limits on what Bayerz accepts (design_doc/architecture.md §6). Every check against
//! untrusted input uses these constants; none is repeated elsewhere.

/// Largest width or height of any image, in pixels.
pub const max_dimension: u32 = 65_535;

/// Largest number of pixels of any image (200 MP). Covers every current sensor, including
/// pixel-shift high-resolution modes.
pub const max_pixels: u64 = 200_000_000;

comptime {
    // An image at the limit must be addressable with u32 coordinates and fit in usize.
    if (max_pixels > @as(u64, max_dimension) * max_dimension) @compileError("max_pixels exceeds max_dimension²");
}
