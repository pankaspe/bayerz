//! `SHA256SUMS` as `sha256sum` writes it: one "HEX  NAME" line per file.

const std = @import("std");

pub const Digest = [32]u8;

pub const Error = error{
    /// A line that is not 64 hex digits, two spaces (or space and `*`) and a name.
    Malformed,
    /// No line for the name asked.
    NotListed,
    /// The name is listed twice.
    Duplicate,
};

/// The most lines a release lists: a bound on what a hostile file makes us walk.
pub const max_lines = 256;

/// One line: a file and its digest. `name` points into the text.
pub const Entry = struct {
    digest: Digest,
    name: []const u8,
};

/// The lines of a `SHA256SUMS`, each checked as it is read.
pub const Iterator = struct {
    lines: std.mem.SplitIterator(u8, .scalar),
    count: usize = 0,

    pub fn next(it: *Iterator) Error!?Entry {
        const line = it.lines.next() orelse return null;
        it.count += 1;
        if (it.count > max_lines) return error.Malformed;
        if (line.len < 64 + 2 + 1 or (line[65] != ' ' and line[65] != '*') or line[64] != ' ') return error.Malformed;
        var digest: Digest = undefined;
        _ = std.fmt.hexToBytes(&digest, line[0..64]) catch return error.Malformed;
        const name = line[66..];
        if (std.mem.indexOfAny(u8, name, "\r\x00") != null) return error.Malformed;
        return .{ .digest = digest, .name = name };
    }
};

pub fn iterate(text: []const u8) Iterator {
    return .{ .lines = std.mem.splitScalar(u8, if (std.mem.endsWith(u8, text, "\n")) text[0 .. text.len - 1] else text, '\n') };
}

/// The digest listed for `name`. Every line is checked, so a file with any bad line, or more
/// than `max_lines`, is refused whole.
pub fn find(text: []const u8, name: []const u8) Error!Digest {
    var found: ?Digest = null;
    var it = iterate(text);
    while (try it.next()) |e| {
        if (std.mem.eql(u8, e.name, name)) {
            if (found != null) return error.Duplicate;
            found = e.digest;
        }
    }
    return found orelse error.NotListed;
}

test "a listed name gives its digest; bad lines refuse the whole file" {
    const text =
        \\ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  a.tar.gz
        \\e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 *b.tar.gz
        \\
    ;
    const a = try find(text, "a.tar.gz");
    try std.testing.expectEqual(@as(u8, 0xba), a[0]);
    try std.testing.expectEqual(@as(u8, 0xe3), (try find(text, "b.tar.gz"))[0]);
    try std.testing.expectError(error.NotListed, find(text, "c.tar.gz"));
    try std.testing.expectError(error.Duplicate, find(text ++ text, "a.tar.gz"));
    try std.testing.expectError(error.Malformed, find(text ++ "zz  c\n", "a.tar.gz"));
    try std.testing.expectError(error.Malformed, find("", "a"));
}
