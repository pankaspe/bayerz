//! The sensor's samples as recorded: one value per photosite, row-major, the whole raw area
//! (masked borders included). Black and white levels, crop, CFA and colour come with the
//! camera database.

const std = @import("std");
const SensorImage = @This();

width: u32,
height: u32,
/// `width * height` samples, owned (free with `deinit`).
pixels: []u16,

/// Frees the samples.
pub fn deinit(s: *SensorImage, gpa: std.mem.Allocator) void {
    gpa.free(s.pixels);
    s.* = undefined;
}

/// The samples of row `y`.
pub fn row(s: SensorImage, y: u32) []u16 {
    return s.pixels[@as(usize, y) * s.width ..][0..s.width];
}

/// FNV-1a 64 of the samples, each as two little-endian bytes: a fingerprint to compare a
/// decode with a reference decoder's.
pub fn fingerprint(s: SensorImage) u64 {
    var h: u64 = 0xcbf29ce484222325;
    for (s.pixels) |v| {
        h = (h ^ (v & 0xff)) *% 0x100000001b3;
        h = (h ^ (v >> 8)) *% 0x100000001b3;
    }
    return h;
}
