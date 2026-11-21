//! bz_core: foundations shared by every other module (design_doc/architecture.md §3).
//! Depends on std only.

const std = @import("std");
const build_options = @import("build_options");

/// Test helpers for parsers and encoders. Reference only from tests.
pub const testing = @import("testing.zig");

/// Leak-checking process allocator for executables.
pub const ProcessAllocator = @import("ProcessAllocator.zig");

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
