//! What a file says about itself, read without decoding pixels: container, EXIF and, for
//! Olympus / OM System cameras, the maker note.

const std = @import("std");
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const ByteSource = @import("ByteSource.zig");
const Tiff = @import("Tiff.zig");
const Exif = @import("Exif.zig");
const olympus = @import("olympus.zig");
const panasonic = @import("panasonic.zig");
const canon = @import("canon.zig");
const Metadata = @This();

tiff: Tiff,
ifd0: Tiff.Ifd,
exif: Exif,
olympus_note: ?olympus.MakerNote = null,
/// An RW2's maker note, when it can be read.
panasonic_note: ?Tiff.Ifd = null,
/// Why an Olympus maker note could not be read, when one is there but broken.
maker_note_problem: ?Diagnostic = null,

/// `NotTiff`: not a container Bayerz reads (yet); `InvalidIfd`: a damaged one.
pub const Error = Tiff.Error;

/// Reads the metadata of the file in `src`.
pub fn read(src: ByteSource, diag: ?*Diagnostic) Error!Metadata {
    const t = try Tiff.open(src, .{ .raw_magics = true }, diag);
    const ifd0 = try t.ifd(t.first_ifd, diag);
    var m: Metadata = .{ .tiff = t, .ifd0 = ifd0, .exif = .read(t, ifd0) };
    if (m.exif.maker_note) |note| {
        var d: Diagnostic = .{ .reason = "" };
        if (olympus.open(t, note, &d)) |mn| {
            m.olympus_note = mn;
        } else |err| switch (err) {
            error.NotOlympus => {},
            error.InvalidMakerNote, error.InvalidIfd => m.maker_note_problem = d,
        }
    }
    if (t.kind == .rw2) m.panasonic_note = panasonic.note(t, ifd0);
    // Canon's older bodies name the lens only in their note.
    if (m.exif.lens_model == null) if (canon.note(m)) |note| {
        m.exif.lens_model = note.text(canon.tag.lens_model, Exif.max_text);
    };
    return m;
}
