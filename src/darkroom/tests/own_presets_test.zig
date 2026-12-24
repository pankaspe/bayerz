//! Tests of `own_presets`: the names its history entries take (the menu and the sheets are driven
//! in `sidebar_test`).

const std = @import("std");
const testing = std.testing;
const pipe = @import("bz_pipe");
const own = @import("../own_presets.zig");

test "a preset's title makes a name the history can hold" {
    const cases = [_][2][]const u8{
        .{ "Montagna al sole", "own-montagna-al-sole" },
        .{ "Città è là", "own-citta-e-la" },
        .{ "B&W  -- 2", "own-bw-2" },
        .{ "日本", "own" },
        .{ "- low -", "own-low" },
        .{ "abcdefghijklmnopqrstuvwxyz012345", "own-abcdefghijklmnopqrstuvwxyz01" },
    };
    for (cases) |c| {
        var buf: [pipe.max_name]u8 = undefined;
        const name = own.entryName(c[0], &buf);
        try testing.expectEqualStrings(c[1], name);
        try testing.expect(pipe.validName(name));
    }
}
