//! bz_core: foundations shared by every other module. Depends on std only.

const std = @import("std");
const build_options = @import("build_options");

/// Owned RGBA f32 image and views on it.
pub const Image = @import("Image.zig");
/// Pixel rectangle.
pub const Rect = @import("Rect.zig");
/// Region of interest: rectangle + scale.
pub const Roi = @import("Roi.zig");
/// The eight turns and mirrors of the EXIF orientation tag.
pub const Orientation = @import("Orientation.zig").Orientation;
/// Structured error details for external data.
pub const Diagnostic = @import("Diagnostic.zig");
/// Size limits on untrusted input.
pub const limits = @import("limits.zig");
/// Pixel-level SIMD helpers.
pub const simd = @import("simd.zig");
/// One RGBA pixel (`simd.Pixel`).
pub const Pixel = simd.Pixel;
/// 3×3 matrices.
pub const Mat3 = @import("Mat3.zig");
/// Vectorised log2, exp2 and pow with stated errors.
pub const fastmath = @import("fastmath.zig");
/// Encoded values to whole samples (shared by the encoders and the GPU).
pub const quantize = @import("quantize.zig");
/// Transfer functions (sRGB, BT.709/2020, power) with exact references.
pub const transfer = @import("transfer.zig");
/// Colour science: primaries, adaptation (CAT16), Lab, ΔE 2000.
pub const color = @import("color.zig");
/// RGB output spaces as matrix/TRC profiles hold them, and the built-in ones.
pub const profile = @import("profile.zig");
/// Colour transforms made of lookup tables, as ICC profiles of that kind hold them.
pub const lut = @import("lut.zig");
/// A generic coated offset press: its colours, its separation, its profile's grids.
pub const press = @import("press.zig");
/// Linux's system calls; nothing on another system.
pub const linux = @import("linux.zig").linux;
/// Who may use a file, on the systems that say it with a mode.
pub const permissions = @import("permissions.zig").permissions;
/// Paths as Bayerz keeps them on every system: '/' between names.
pub const path = @import("path.zig");
/// Data parallelism on `std.Io`.
pub const parallel = @import("parallel.zig");
/// Small systems of linear equations.
pub const linear = @import("linear.zig");
/// What a user's short text may hold: printable UTF-8.
pub const text = @import("text.zig");
/// A photo's tags: one text, a tag a line.
pub const tags = @import("tags.zig");

/// The time spent in the named phases of one task.
pub const Phases = @import("Phases.zig");

/// Leak-checking process allocator for executables.
pub const ProcessAllocator = @import("ProcessAllocator.zig");

/// Test helpers for parsers and encoders. Reference only from tests.
pub const testing = @import("testing.zig");

/// Bayerz version, as declared in build.zig.zon.
pub const version: []const u8 = build_options.version;

/// The version parsed as a semantic version; checked at compile time.
pub const semantic_version: std.SemanticVersion = std.SemanticVersion.parse(version) catch
    @compileError("build.zig.zon version is not a semantic version: " ++ version);

test "version is a valid semantic version" {
    try std.testing.expectEqualStrings(version, std.fmt.comptimePrint("{d}.{d}.{d}", .{
        semantic_version.major,
        semantic_version.minor,
        semantic_version.patch,
    }));
}

test {
    std.testing.refAllDecls(@This());
}
