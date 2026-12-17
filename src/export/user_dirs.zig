//! The user's pictures folder, as `user-dirs.dirs` names it (`XDG_PICTURES_DIR`): localised
//! (`~/Immagini`, `~/Bilder`), so never a fixed `~/Pictures`.

const std = @import("std");
const Recipe = @import("Recipe.zig");

/// When `user-dirs.dirs` names no pictures folder.
pub const fallback = "~/Pictures";

/// The folder `XDG_PICTURES_DIR` names in `bytes` (a `user-dirs.dirs`), as a recipe folder:
/// `~/rest` for `"$HOME/rest"`, else the absolute path; null when the line is missing, the
/// value is not one of those two forms, is `$HOME` itself (the folder disabled) or does not
/// fit a recipe's text. The last such line counts, as for the shell that reads the file.
pub fn pictures(bytes: []const u8) ?Recipe.Text {
    var found: ?Recipe.Text = null;
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        const key = "XDG_PICTURES_DIR=";
        if (!std.mem.startsWith(u8, line, key)) continue;
        found = value(line[key.len..]);
    }
    return found;
}

fn value(quoted: []const u8) ?Recipe.Text {
    if (quoted.len < 2 or quoted[0] != '"' or quoted[quoted.len - 1] != '"') return null;
    const v = quoted[1 .. quoted.len - 1];
    // Escapes and the characters a recipe refuses: not a folder to offer.
    if (std.mem.indexOfAny(u8, v, "\"\\") != null) return null;
    var buf: [Recipe.Text.max]u8 = undefined;
    const folder = if (std.mem.startsWith(u8, v, "$HOME/")) blk: {
        const rest = std.mem.trim(u8, v["$HOME/".len..], "/");
        if (rest.len == 0 or rest.len + 2 > buf.len) return null;
        @memcpy(buf[0..2], "~/");
        @memcpy(buf[2..][0..rest.len], rest);
        break :blk buf[0 .. rest.len + 2];
    } else if (v.len > 1 and v[0] == '/') v else return null;
    // Only whole: a cut or cleaned text would name another folder.
    if (!Recipe.Text.valid(folder)) return null;
    return .of(folder);
}

test {
    _ = @import("tests/user_dirs_test.zig");
}
