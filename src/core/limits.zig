//! Hard limits on what Bayerz accepts. Every check against untrusted input uses these
//! constants; none is repeated elsewhere.

const std = @import("std");

/// Largest width or height of any image, in pixels.
pub const max_dimension: u32 = 65_535;

/// Largest number of pixels of any image (200 MP). Covers every current sensor, including
/// pixel-shift high-resolution modes.
pub const max_pixels: u64 = 200_000_000;

/// Most values one image may hold, all channels counted: linear raw with three per pixel at
/// the largest size.
pub const max_samples: u64 = max_pixels * 3;

/// Largest file read whole into memory (1 GiB). Larger than any RAW file.
pub const max_file_size: u64 = 1 << 30;

/// Most entries one TIFF IFD may have. Real files have tens; more is not an IFD.
pub const max_ifd_entries: u16 = 4096;

/// Most IFDs followed along one chain (the `next` links of a TIFF container).
pub const max_ifd_chain: u8 = 64;

/// Most IFDs visited in one TIFF tree (chains, SubIFDs, EXIF, GPS, interoperability).
pub const max_ifd_tree: u16 = 256;

/// Deepest nesting of IFDs followed in one TIFF tree (IFD0 is depth 0).
pub const max_ifd_depth: u8 = 4;

comptime {
    // Pixel counts are computed in u64 and used as usize indices: both must hold them.
    if (max_pixels > @as(u64, max_dimension) * max_dimension) @compileError("max_pixels exceeds max_dimension²");
    if (max_pixels > std.math.maxInt(usize)) @compileError("max_pixels does not fit in usize on this target");
}
