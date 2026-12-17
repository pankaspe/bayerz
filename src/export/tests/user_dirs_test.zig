//! Tests of `user_dirs`: the pictures folder read from `user-dirs.dirs`.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const user_dirs = @import("../user_dirs.zig");

fn expectFolder(want: ?[]const u8, bytes: []const u8) !void {
    const got = user_dirs.pictures(bytes);
    if (want) |w| {
        try testing.expect(got != null);
        try testing.expectEqualStrings(w, got.?.slice());
    } else try testing.expect(got == null);
}

test "the pictures folder as xdg-user-dirs writes it" {
    const italian =
        \\# This file is written by xdg-user-dirs-update
        \\XDG_DESKTOP_DIR="$HOME/Scrivania"
        \\XDG_PICTURES_DIR="$HOME/Immagini"
        \\XDG_VIDEOS_DIR="$HOME/Video"
        \\
    ;
    try expectFolder("~/Immagini", italian);
    try expectFolder("~/Foto e immagini", "XDG_PICTURES_DIR=\"$HOME/Foto e immagini/\"");
    try expectFolder("~/Fotografía", "XDG_PICTURES_DIR=\"$HOME/Fotografía\"\r\n");
    try expectFolder("/srv/photos", "XDG_PICTURES_DIR=\"/srv/photos\"");
    // The last line counts.
    try expectFolder("~/B", "XDG_PICTURES_DIR=\"$HOME/A\"\nXDG_PICTURES_DIR=\"$HOME/B\"");
}

test "no folder when the file names none it can offer" {
    try expectFolder(null, "");
    try expectFolder(null, "# XDG_PICTURES_DIR=\"$HOME/Pictures\"");
    try expectFolder(null, "XDG_DESKTOP_DIR=\"$HOME/Desktop\"");
    // Disabled: $HOME itself.
    try expectFolder(null, "XDG_PICTURES_DIR=\"$HOME/\"");
    try expectFolder(null, "XDG_PICTURES_DIR=\"$HOME\"");
    // Not quoted, relative, another variable, escapes, a control character.
    try expectFolder(null, "XDG_PICTURES_DIR=$HOME/Pictures");
    try expectFolder(null, "XDG_PICTURES_DIR=\"Pictures\"");
    try expectFolder(null, "XDG_PICTURES_DIR=\"$XDG/Pictures\"");
    try expectFolder(null, "XDG_PICTURES_DIR=\"$HOME/a\\\"b\"");
    try expectFolder(null, "XDG_PICTURES_DIR=\"/a\x01b\"");
    try expectFolder(null, "XDG_PICTURES_DIR=\"/a\xffb\"");
    // Too long for a recipe: never cut.
    var long: [240]u8 = @splat('a');
    const head = "XDG_PICTURES_DIR=\"/";
    @memcpy(long[0..head.len], head);
    long[long.len - 1] = '"';
    try expectFolder(null, &long);
    // A bad last line undoes a good one before it.
    try expectFolder(null, "XDG_PICTURES_DIR=\"$HOME/A\"\nXDG_PICTURES_DIR=\"x\"");
}

fn readAny(_: std.mem.Allocator, bytes: []const u8) anyerror!void {
    if (user_dirs.pictures(bytes)) |t| try testing.expect(t.slice().len > 1);
}

test "any user-dirs.dirs is read safely" {
    try core.testing.expectAllocationFailureSafe(readAny, "XDG_PICTURES_DIR=\"$HOME/Immagini\"");
    try core.testing.fuzzParser(readAny, &.{ "XDG_PICTURES_DIR=\"$HOME/Immagini\"\n", "XDG_PICTURES_DIR=\"/x\"" });
}
