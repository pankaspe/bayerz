//! bz_codec: output encoders.

const std = @import("std");

/// Netpbm: 16-bit greyscale (PGM) and RGB (PPM).
pub const pnm = @import("pnm.zig");

/// Length-limited Huffman codes.
pub const huffman = @import("huffman.zig");
/// Deflate and zlib compression.
pub const deflate = @import("deflate.zig");

/// A picture ready to be written, and the rounding of an image to one.
pub const Raster = @import("Raster.zig");
/// How a written picture names its colours.
pub const Color = @import("color.zig").Color;
/// ICC profiles: Bayerz's own written, matrix/TRC files read.
pub const icc = @import("icc.zig");
/// EXIF: camera, lens, shooting data and place, for the encoders.
pub const exif = @import("exif.zig");
/// PNG writer.
pub const png = @import("png.zig");
/// Baseline JPEG writer.
pub const jpeg = @import("jpeg.zig");
/// WebP writer.
pub const webp = @import("webp.zig");
/// The constants of WebP's lossy coding, for its reader too.
pub const vp8_tables = @import("vp8_tables.zig");
/// TIFF writer.
pub const tiff = @import("tiff.zig");
comptime {
    _ = @import("vp8l.zig");
    _ = @import("vp8.zig");
    _ = @import("png_filter.zig");
    _ = @import("jpeg_tables.zig");
    _ = @import("jpeg_dct.zig");
}

test {
    std.testing.refAllDecls(@This());
}
