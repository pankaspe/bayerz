//! The README's build-from-source steps name the version being released and the one Zig
//! the build accepts, both taken from build.zig.zon.

const std = @import("std");
const options = @import("options");

const readme = @embedFile("readme");

fn expectContains(needle: []const u8) !void {
    if (std.mem.indexOf(u8, readme, needle) == null) {
        std.debug.print("README.md lacks \"{s}\"\n", .{needle});
        return error.TestExpectedEqual;
    }
}

test "the clone command checks out this version's tag" {
    try expectContains("git clone --branch v" ++ options.version ++ " ");
    try std.testing.expectEqual(1, std.mem.count(u8, readme, "git clone --branch"));
}

test "the Zig version named is the one the build accepts" {
    try expectContains("Requires **Zig " ++ options.zig_version ++ "** exactly");
    try expectContains("badge/Zig-" ++ options.zig_version ++ "-");
    try expectContains("Current version: **`" ++ options.version ++ "`**");
    try expectContains("badge/version-" ++ options.version ++ "-");
}
