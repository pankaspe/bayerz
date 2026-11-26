//! bz_analysis: measurements of pictures, for people and for programs (the CLI's `analyze` and
//! `compare`, later the MCP server and the darkroom's indicators). What the sensor clipped, the
//! tones of a developed picture, and how two developed pictures differ.

const std = @import("std");

/// Photosites at the sensor's white level: light lost before any edit.
pub const sensor = @import("sensor.zig");
/// The tones of a developed picture: histograms, clipping, lightness.
pub const tones = @import("tones.zig");
/// How two developed pictures of one size differ, in ΔE 2000.
pub const difference = @import("difference.zig");
/// From encoded samples to CIE Lab.
pub const lab = @import("lab.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/analysis_test.zig");
}
