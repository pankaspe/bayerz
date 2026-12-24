//! What is new in a release, for a person to read: the part of a `CHANGELOG.md` between two
//! versions, cut into headings, points and paragraphs, their wrapped lines joined and the
//! Markdown marks taken off.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Version = @import("release.zig").Version;

pub const Block = struct {
    kind: Kind,
    text: []const u8,

    pub const Kind = enum {
        /// `X.Y.Z - DATE`.
        version,
        /// Added, Changed, Fixed.
        heading,
        point,
        paragraph,
    };
};

/// The most blocks given; what is past them is left out.
pub const max_blocks = 400;

pub const Changes = struct {
    blocks: []const Block,
    /// More was written than `max_blocks`.
    cut: bool,
};

pub const Error = Allocator.Error || error{NotText};

/// The blocks of `text` for the versions after `from`, up to `to`, as they stand there (newest
/// first). In `arena`.
pub fn between(arena: Allocator, text: []const u8, from: Version, to: Version) Error!Changes {
    if (!std.unicode.utf8ValidateSlice(text)) return error.NotText;
    var blocks: std.ArrayList(Block) = .empty;
    var words: std.ArrayList(u8) = .empty;
    var kind: ?Block.Kind = null;
    var inside = false;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        const starts: ?struct { Block.Kind, []const u8 } = if (std.mem.startsWith(u8, line, "## "))
            .{ .version, line[3..] }
        else if (std.mem.startsWith(u8, line, "### "))
            .{ .heading, line[4..] }
        else if (std.mem.startsWith(u8, line, "- "))
            .{ .point, line[2..] }
        else
            null;
        if (starts != null or line.len == 0) {
            if (kind) |k| if (!try put(arena, &blocks, k, &words)) return .{ .blocks = blocks.items, .cut = true };
            kind = null;
        }
        if (starts) |s| {
            if (s[0] == .version) {
                const v = versionOf(s[1]);
                inside = if (v) |x| x.order(from) == .gt and x.order(to) != .gt else false;
            }
            if (!inside) continue;
            kind = s[0];
            try plain(arena, &words, s[1]);
        } else if (line.len > 0 and inside) {
            if (kind == null) kind = .paragraph;
            try plain(arena, &words, line);
        }
    }
    if (kind) |k| if (!try put(arena, &blocks, k, &words)) return .{ .blocks = blocks.items, .cut = true };
    return .{ .blocks = blocks.items, .cut = false };
}

/// False: there is no more room.
fn put(arena: Allocator, blocks: *std.ArrayList(Block), kind: Block.Kind, words: *std.ArrayList(u8)) Allocator.Error!bool {
    defer words.clearRetainingCapacity();
    if (words.items.len == 0) return true;
    if (blocks.items.len == max_blocks) return false;
    try blocks.append(arena, .{ .kind = kind, .text = try arena.dupe(u8, words.items) });
    return true;
}

/// The version of a heading `[X.Y.Z] - DATE`.
fn versionOf(heading: []const u8) ?Version {
    if (heading.len == 0 or heading[0] != '[') return null;
    const end = std.mem.indexOfScalar(u8, heading, ']') orelse return null;
    return Version.parse(heading[1..end]) catch null;
}

/// `line` added to `words` after a space, without its marks: bold, code, a link's address and
/// control characters.
fn plain(arena: Allocator, words: *std.ArrayList(u8), line: []const u8) Allocator.Error!void {
    if (words.items.len > 0) try words.append(arena, ' ');
    // The last `)`: looked for once, or a line of `](` would be read again at each.
    const last = std.mem.lastIndexOfScalar(u8, line, ')') orelse 0;
    var i: usize = 0;
    while (i < line.len) {
        const c = line[i];
        if (c == '*' and i + 1 < line.len and line[i + 1] == '*') {
            i += 2;
        } else if (c == '`' or c == '[' or c < 0x20 or c == 0x7f) {
            i += 1;
        } else if (c == ']') {
            i += 1;
            if (i < last and line[i] == '(') if (std.mem.indexOfScalarPos(u8, line, i, ')')) |end| {
                i = end + 1;
            };
        } else {
            try words.append(arena, c);
            i += 1;
        }
    }
}
