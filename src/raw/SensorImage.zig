//! The sensor's samples as recorded, row-major, the whole raw area (masked borders included).
//! Black and white levels, crop, CFA and colour come with the camera database.

const std = @import("std");
const SensorImage = @This();

width: u32,
height: u32,
/// Values per photosite: 1 behind a colour filter array, 3 or 4 for linear raw.
channels: u8 = 1,
/// `width * height * channels` values, owned (free with `deinit`).
pixels: []u16,

/// Frees the samples.
pub fn deinit(s: *SensorImage, gpa: std.mem.Allocator) void {
    gpa.free(s.pixels);
    s.* = undefined;
}

/// The values of row `y`.
pub fn row(s: SensorImage, y: u32) []u16 {
    const n = @as(usize, s.width) * s.channels;
    return s.pixels[y * n ..][0..n];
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
