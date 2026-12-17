//! Panasonic maker notes. An RW2 keeps its note in the EXIF of the camera's JPEG
//! (JpgFromRaw): "Panasonic\0\0\0", then one IFD whose offsets count from that EXIF's TIFF
//! header.

const std = @import("std");
const Tiff = @import("Tiff.zig");
const Exif = @import("Exif.zig");
const previews = @import("previews.zig");

/// The maker note of the RW2 whose container is `file` and first IFD `ifd0`; null when it has
/// none or it cannot be read.
pub fn note(file: Tiff, ifd0: Tiff.Ifd) ?Tiff.Ifd {
    const e = ifd0.find(previews.jpg_from_raw) orelse return null;
    if (e.isInline()) return null;
    const jpeg = file.src.sub(e.offset, e.byteLen() orelse return null) catch return null;
    const exif = previews.exifOf(jpeg) orelse return null;
    const t = Tiff.open(exif, .{}, null) catch return null;
    const first = t.ifd(t.first_ifd, null) catch return null;
    const x = t.ifd(first.int(Tiff.tag.exif_ifd) orelse return null, null) catch return null;
    const mn = x.find(Exif.tag.maker_note) orelse return null;
    if (mn.isInline()) return null;
    const head = t.src.slice(mn.offset, header.len) catch return null;
    if (!std.mem.eql(u8, head, header)) return null;
    return t.ifd(mn.offset + header.len, null) catch null;
}

pub const header = "Panasonic\x00\x00\x00";

/// Tag numbers of the maker note.
pub const tag = struct {
    pub const burst_mode: u16 = 0x2A;
    pub const sequence_number: u16 = 0x2B;
    pub const bracket_settings: u16 = 0x45;
    pub const hdr: u16 = 0x9E;
    pub const multi_exposure: u16 = 0xB4;
    pub const video_burst_mode: u16 = 0xBB;
};

comptime {
    Tiff.expectUniqueTags(tag);
}
