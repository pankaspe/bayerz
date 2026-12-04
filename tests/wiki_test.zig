//! The wiki follows the program: its keyboard shortcuts page is the darkroom's `?` sheet in
//! English, and its install page clones this version's tag.

const std = @import("std");
const options = @import("options");
const ui = @import("bz_ui");

const shortcuts_md = @embedFile("shortcuts_md");
const install_md = @embedFile("install_md");

/// The shortcuts page as the sheet gives it.
fn shortcutsPage(arena: std.mem.Allocator) ![]const u8 {
    const say = struct {
        fn f(s: ui.strings.Str) []const u8 {
            return ui.strings.get(.english, s);
        }
    }.f;
    var out: std.Io.Writer.Allocating = .init(arena);
    const w = &out.writer;
    try w.writeAll(
        \\# Keyboard shortcuts
        \\
        \\Every key of the darkroom, as `?` shows them in the window.
        \\
        \\<!-- Generated from the darkroom's shortcuts sheet (`sheet` in src/ui/shell.zig): a test keeps the two equal. -->
        \\
    );
    for (ui.shell.sheet) |group| {
        try w.print("\n## {s}\n\n| Key | What it does |\n| --- | --- |\n", .{say(group.heading)});
        for (group.rows) |row| {
            const key = switch (row.key.key) {
                .str => |s| say(s),
                .data => |d| d,
            };
            const text = if (row.key.with) |with| try ui.strings.format(arena, .english, with, &.{key}) else key;
            try w.print("| `{s}` | {s} |\n", .{ text, say(row.str) });
        }
    }
    try w.writeAll("\n`Ctrl+Y` redoes too. Keys wait while you are typing a number.\n");
    return out.written();
}

test "the shortcuts page is the darkroom's sheet" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const want = try shortcutsPage(arena.allocator());
    if (!std.mem.eql(u8, want, shortcuts_md)) {
        std.debug.print("wiki/darkroom/shortcuts.md should read:\n{s}", .{want});
        return error.TestExpectedEqual;
    }
}

test "the install page clones this version's tag" {
    const clone = "git clone --branch v" ++ options.version ++ " ";
    if (std.mem.indexOf(u8, install_md, clone) == null) {
        std.debug.print("wiki/getting-started/install.md lacks \"{s}\"\n", .{clone});
        return error.TestExpectedEqual;
    }
    try std.testing.expectEqual(1, std.mem.count(u8, install_md, "git clone --branch"));
    try std.testing.expect(std.mem.indexOf(u8, install_md, "\nbayerz " ++ options.version ++ "\n") != null);
}
