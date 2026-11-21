//! bz_codec: output encoders.

const std = @import("std");

/// Netpbm: 16-bit greyscale (PGM) and RGB (PPM).
pub const pnm = @import("pnm.zig");

test {
    std.testing.refAllDecls(@This());
}
