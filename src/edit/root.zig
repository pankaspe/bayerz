//! bz_edit: edits kept next to their pictures. A sidecar (`IMG.ORF.bz`) holds the edit of one
//! picture, its history and the version of the format, in ZON; a preset (`NAME.bzp`) part of an
//! edit, to give to others.

const std = @import("std");

pub const Sidecar = @import("Sidecar.zig");
pub const Variant = Sidecar.Variant;
pub const Preset = @import("Preset.zig");
/// The presets saved for single modules, in one file.
pub const ModulePresets = @import("ModulePresets.zig");
/// A photo's rating written into its sidecar.
pub const rating = @import("rating.zig");
/// The part of ZON sidecars are written in.
pub const zon = @import("zon.zig");

/// The extension added to a picture's name for its sidecar.
pub const extension = ".bz";

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/sidecar_test.zig");
    _ = @import("tests/rating_test.zig");
}
