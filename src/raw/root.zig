//! bz_raw: reading RAW files.

const std = @import("std");

/// Bounded random access to a file's bytes.
pub const ByteSource = @import("ByteSource.zig");
/// A file read on demand, block by block.
pub const PagedFile = @import("PagedFile.zig");
/// Bit-level reading, specialised per format at compile time.
pub const bit_reader = @import("bit_reader.zig");
/// JPEG canonical Huffman decoding.
pub const Huffman = @import("Huffman.zig");
/// The TIFF container shared by TIFF-based formats.
pub const Tiff = @import("Tiff.zig");
/// EXIF metadata.
pub const Exif = @import("Exif.zig");
/// Olympus and OM System maker notes.
pub const olympus = @import("olympus.zig");
/// Panasonic maker notes.
pub const panasonic = @import("panasonic.zig");
/// Computational modes (High Res, Live ND, HDR, …) and series (brackets, bursts).
pub const modes = @import("modes.zig");
/// The camera named by a RAW file that is not a TIFF (MRW, X3F).
pub const identify = @import("identify.zig");
/// Everything a file says about itself, without decoding pixels.
pub const Metadata = @import("Metadata.zig");
/// A decoded RAW file: samples, levels, areas, pattern, colour.
pub const SensorImage = @import("SensorImage.zig");
/// Per-model camera data.
pub const CameraDb = @import("CameraDb.zig");
/// From a RAW file to a complete `SensorImage`.
pub const loader = @import("load.zig");
/// Reads a RAW file: see `loader.load`.
pub const load = loader.load;
/// Reads a RAW file, its samples from a given allocator: see `loader.loadInto`.
pub const loadInto = loader.loadInto;
/// Embedded JPEG thumbnails and previews.
pub const previews = @import("previews.zig");
/// Olympus ORF sensor data.
pub const orf = @import("orf.zig");
/// Panasonic RW2 sensor data.
pub const rw2 = @import("rw2.zig");
/// Sony ARW sensor data.
pub const sony = @import("sony.zig");
/// Canon CR2 sensor data.
pub const canon = @import("canon.zig");
/// Canon's CR3 container.
pub const Cr3 = @import("Cr3.zig");
/// The compression of its sensor data.
pub const crx = @import("crx.zig");
/// Fujifilm's RAF container.
pub const Raf = @import("Raf.zig");
/// Fujifilm RAF sensor data.
pub const fuji = @import("fuji.zig");
/// The compression of its sensor data.
pub const fuji_codec = @import("fuji_codec.zig");
/// Nikon NEF and NRW sensor data.
pub const nikon = @import("nikon.zig");
/// Pentax PEF sensor data.
pub const pentax = @import("pentax.zig");
/// Samsung SRW sensor data.
pub const samsung = @import("samsung.zig");
/// Huffman-coded differences from two columns before, shared by the two.
pub const pairs = @import("pairs.zig");
/// Names of lenses that files tell by a number.
pub const lens_names = @import("lens_names.zig");
/// Lens distortion tables to polynomials.
pub const radial = @import("radial.zig");
/// Baseline JPEG read at an eighth of its size: each block's mean (a camera's own JPEG).
pub const jpeg_small = @import("jpeg_small.zig");
/// JPEG pictures, whole or made small while read.
pub const jpeg = @import("jpeg.zig");
/// PNG pictures.
pub const png = @import("png.zig");
/// Finished pictures in TIFF files.
pub const tiff_picture = @import("tiff_picture.zig");
/// WebP pictures.
pub const webp = @import("webp.zig");
/// Pictures made small as their rows come.
pub const shrink = @import("shrink.zig");
/// Lossless JPEG.
pub const ljpeg = @import("ljpeg.zig");
pub const ycc = @import("ycc.zig");
/// DNG sensor data.
pub const dng = @import("dng.zig");
pub const dng_opcodes = @import("dng_opcodes.zig");
/// Test helpers: synthetic files (tests and test tools only).
pub const testing = @import("testing.zig");

/// File extensions of the RAW formats Bayerz knows about, lowercase, without the dot.
/// Single source for every tool that has to recognise a RAW file by name.
pub const file_extensions = [_][]const u8{
    "orf", "ori", "dng", "cr2", "cr3", "nef", "nrw", "arw", "srf", "sr2", "raf",
    "rw2", "raw", "pef", "srw", "3fr", "iiq", "x3f", "erf", "mrw", "kdc", "rwl",
};

/// Whether `path` ends in one of `file_extensions`, ignoring case.
pub fn hasRawExtension(path: []const u8) bool {
    const ext = std.Io.Dir.path.extension(path);
    if (ext.len < 2) return false;
    for (file_extensions) |known| {
        if (std.ascii.eqlIgnoreCase(ext[1..], known)) return true;
    }
    return false;
}

test hasRawExtension {
    try std.testing.expect(hasRawExtension("/photos/_8310007.ORF"));
    try std.testing.expect(hasRawExtension("a.b/IMG.dng"));
    try std.testing.expect(!hasRawExtension("_8310007.ORF.xmp"));
    try std.testing.expect(!hasRawExtension("photo.jpg"));
    try std.testing.expect(!hasRawExtension("orf"));
    try std.testing.expect(!hasRawExtension(""));
}

test {
    std.testing.refAllDecls(@This());
}
