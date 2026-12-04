//! LICENSE ships in the release archive beside `bayerz`, which embeds IBM Plex Sans: it
//! starts with the GNU AGPL and ends with the font's licence, word for word as the font
//! carries it.

const std = @import("std");

const license = @embedFile("license");
const ofl = @embedFile("ofl");

test "LICENSE begins with the GNU AGPL, version 3" {
    try std.testing.expect(std.mem.startsWith(u8, std.mem.trimStart(u8, license, " "), "GNU AFFERO GENERAL PUBLIC LICENSE"));
    try std.testing.expect(std.mem.indexOf(u8, license, "Version 3, 19 November 2007") != null);
}

test "LICENSE ends with the font's OFL as the font carries it" {
    try std.testing.expect(std.mem.endsWith(u8, std.mem.trimEnd(u8, license, "\n"), std.mem.trimEnd(u8, ofl, "\n")));
    try std.testing.expectEqual(1, std.mem.count(u8, license, "SIL OPEN FONT LICENSE Version 1.1"));
}
