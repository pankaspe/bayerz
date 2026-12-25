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
const nikon = @import("nikon.zig");
const Metadata = @This();

tiff: Tiff,
ifd0: Tiff.Ifd,
exif: Exif,
olympus_note: ?olympus.MakerNote = null,
/// An RW2's maker note, when it can be read.
panasonic_note: ?Tiff.Ifd = null,
/// The lens told by its shortest and longest focal length and the widest aperture at each: from the
/// Nikon bodies that do not name it.
lens_range: ?[4]f64 = null,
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
    if (m.exif.lens_model == null or m.exif.iso == null) if (nikon.note(m)) |note| {
        if (m.exif.lens_model == null) m.lens_range = nikon.lensRange(note);
        if (m.exif.iso == null) m.exif.iso = nikon.sensitivity(note);
    };
    return m;
}

/// The lens's name as the file has it, or made in `buf` from what it says of the lens.
pub fn lensName(m: *const Metadata, buf: *[64]u8) ?[]const u8 {
    if (m.olympus_note) |note| if (note.summary().lens_model) |v| return v;
    if (m.exif.lens_model) |v| return v;
    const r = m.lens_range orelse return null;
    var w: std.Io.Writer = .fixed(buf);
    w.print("{d}", .{r[0]}) catch return null;
    if (r[1] != r[0]) w.print("-{d}", .{r[1]}) catch return null;
    w.print("mm f/{d}", .{r[2]}) catch return null;
    if (r[3] != r[2]) w.print("-{d}", .{r[3]}) catch return null;
    return w.buffered();
}
