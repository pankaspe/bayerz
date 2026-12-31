//! Files' permissions as Unix writes them, for every system.

const std = @import("std");
const Permissions = std.Io.File.Permissions;

/// `mode` (0o644) where files have modes; elsewhere (Windows) what a new file gets by itself:
/// there the folder it is in decides, and the user's own folders are closed to others.
pub fn permissions(mode: u16) Permissions {
    return if (@hasDecl(Permissions, "fromMode")) .fromMode(@intCast(mode)) else .default_file;
}

test "a mode is kept where files have one" {
    const p = permissions(0o640);
    if (@hasDecl(Permissions, "toMode")) try std.testing.expectEqual(0o640, p.toMode()) else try std.testing.expectEqual(Permissions.default_file, p);
}
