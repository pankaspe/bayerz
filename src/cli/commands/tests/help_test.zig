const std = @import("std");
const testing = std.testing;
const help = @import("../help.zig");
const commands = @import("../../commands.zig");

fn wrapped(buf: []u8, text: []const u8, hang: usize) ![]const u8 {
    var w: std.Io.Writer = .fixed(buf);
    try help.wrap(&w, text, hang);
    return w.buffered();
}

test "wrap breaks between words, keeps line breaks and indents" {
    var buf: [4096]u8 = undefined;
    const word = "abcdefghi";
    const long = word ++ (" " ++ word) ++ (" " ++ word) ++ (" " ++ word) ++ (" " ++ word) ++ (" " ++ word) ++ (" " ++ word) ++ (" " ++ word); // 79 columns
    try testing.expectEqualStrings(long ++ "z\n", try wrapped(&buf, long ++ "z", 0));
    try testing.expectEqualStrings(long ++ "\nx\n", try wrapped(&buf, long ++ " x", 0));
    try testing.expectEqualStrings(long ++ "\n    x\n", try wrapped(&buf, long ++ " x", 4));
    try testing.expectEqualStrings("  " ++ long[0..69] ++ "\n  " ++ word ++ "\n", try wrapped(&buf, "  " ++ long, 0));
    try testing.expectEqualStrings("one\n\nSection:\n  two\n", try wrapped(&buf, "one\n\nSection:\n  two", 0));
    // Spaces within a line are kept (columns), trailing ones dropped.
    try testing.expectEqualStrings("  a    b\n", try wrapped(&buf, "  a    b  ", 0));
    try testing.expectEqualStrings("  name   " ++ long[0..69] ++ "\n           " ++ word ++ "\n", try wrapped(&buf, "  name   " ++ long, 9));
    // Columns are characters, not bytes.
    const delta = "ΔE" ++ long[9..] ++ " abcdefg";
    try testing.expectEqualStrings(delta ++ "\n", try wrapped(&buf, delta, 0));
}

test "every command's help fits the width, and its usage the buffer" {
    var buf: [16384]u8 = undefined;
    for (commands.list) |c| {
        try testing.expect(c.usage.len + c.name.len + 16 <= 1024);
        const out = try wrapped(&buf, c.description, 0);
        var lines = std.mem.splitScalar(u8, out, '\n');
        while (lines.next()) |line| {
            if (try std.unicode.utf8CountCodepoints(line) > help.width) {
                // Only a single word longer than the width may overflow.
                try testing.expect(std.mem.indexOfScalar(u8, std.mem.trim(u8, line, " "), ' ') == null);
            }
        }
    }
}

test "the overview fits the width, a long summary going on under its own column" {
    var buf: [16384]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    const cli = @import("../../root.zig");
    var err_buf: [256]u8 = undefined;
    var err: std.Io.Writer = .fixed(&err_buf);
    _ = try cli.run(testing.allocator, testing.io, .{ .decoder = .in_process }, &.{"help"}, &w, &err);
    var lines = std.mem.splitScalar(u8, w.buffered(), '\n');
    var continued: usize = 0;
    while (lines.next()) |line| {
        try testing.expect(try std.unicode.utf8CountCodepoints(line) <= help.width);
        if (std.mem.startsWith(u8, line, "             ")) continued += 1;
    }
    try testing.expect(continued > 0);
}
