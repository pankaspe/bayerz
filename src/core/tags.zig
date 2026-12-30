//! Tags: short words of the user's on a photo ("alba", "Monte Rosa"). A photo's tags are one
//! text, a tag a line, in order, none twice; capitals make no difference between two tags but
//! are kept as written.

const std = @import("std");
const Allocator = std.mem.Allocator;
const text = @import("text.zig");

/// Characters of a tag, at most.
pub const max_chars = 32;
/// Bytes of a photo's tags, at most.
pub const max_set = 1024;

/// 1 to 32 printable characters with no space at the ends, none a comma, a double quote or a
/// backslash.
pub fn valid(tag: []const u8) bool {
    if (tag.len == 0 or tag.len > 4 * max_chars or tag[0] == ' ' or tag[tag.len - 1] == ' ') return false;
    return text.printableText(tag, ",\"\\") and text.count(tag) <= max_chars;
}

/// What a line of tags takes as it is typed: a comma stands between two.
pub fn typedChar(c: u21) ?u21 {
    return if (text.printable(c) and c != '"' and c != '\\') c else null;
}

/// The small letter of `cp` in the Latin, Greek and Cyrillic alphabets; of the same length in
/// UTF-8.
fn lower(cp: u21) u21 {
    return switch (cp) {
        'A'...'Z' => cp + 32,
        0xc0...0xd6, 0xd8...0xde => cp + 32,
        0x100...0x12f, 0x132...0x137, 0x14a...0x177 => cp | 1,
        0x139...0x148, 0x179...0x17e => if (cp & 1 == 1) cp + 1 else cp,
        0x178 => 0xff,
        0x391...0x3a1, 0x3a3...0x3a9 => cp + 32,
        0x400...0x40f => cp + 80,
        0x410...0x42f => cp + 32,
        else => cp,
    };
}

/// `s` (valid UTF-8) in small letters.
pub fn fold(a: Allocator, s: []const u8) Allocator.Error![]u8 {
    const out = try a.alloc(u8, s.len);
    var it = std.unicode.Utf8View.initUnchecked(s).iterator();
    var n: usize = 0;
    while (it.nextCodepoint()) |cp| n += std.unicode.utf8Encode(lower(cp), out[n..]) catch unreachable;
    std.debug.assert(n == out.len);
    return out;
}

/// The order of `x` and `y` (valid UTF-8), capitals or not.
pub fn order(x: []const u8, y: []const u8) std.math.Order {
    var i = std.unicode.Utf8View.initUnchecked(x).iterator();
    var j = std.unicode.Utf8View.initUnchecked(y).iterator();
    while (true) {
        const p = i.nextCodepoint() orelse return if (j.nextCodepoint() == null) .eq else .lt;
        const q = j.nextCodepoint() orelse return .gt;
        const o = std.math.order(lower(p), lower(q));
        if (o != .eq) return o;
    }
}

pub fn eql(x: []const u8, y: []const u8) bool {
    return x.len == y.len and order(x, y) == .eq;
}

/// Whether `want` is somewhere in `have` (both valid UTF-8), capitals or not.
pub fn contains(have: []const u8, want: []const u8) bool {
    if (want.len > have.len) return false;
    var i: usize = 0;
    while (i + want.len <= have.len) : (i = text.after(have, i)) {
        const end = i + want.len;
        // Only between characters.
        if (end < have.len and have[end] & 0xc0 == 0x80) continue;
        if (order(have[i..end], want) == .eq) return true;
        if (i == have.len) break;
    }
    return false;
}

/// The tags of a set, in order.
pub const Iterator = struct {
    rest: []const u8,

    pub fn next(it: *Iterator) ?[]const u8 {
        if (it.rest.len == 0) return null;
        const end = std.mem.indexOfScalar(u8, it.rest, '\n') orelse it.rest.len;
        defer it.rest = it.rest[@min(end + 1, it.rest.len)..];
        return it.rest[0..end];
    }
};

pub fn iterate(set: []const u8) Iterator {
    return .{ .rest = set };
}

pub fn count(set: []const u8) usize {
    return if (set.len == 0) 0 else std.mem.count(u8, set, "\n") + 1;
}

/// Whether `tag` is in `set`.
pub fn has(set: []const u8, tag: []const u8) bool {
    var it = iterate(set);
    while (it.next()) |x| if (eql(x, tag)) return true;
    return false;
}

/// Whether `set` is what `change` could have made.
pub fn validSet(set: []const u8) bool {
    if (set.len > max_set) return false;
    if (set.len > 0 and set[set.len - 1] == '\n') return false;
    var it = iterate(set);
    var last: ?[]const u8 = null;
    while (it.next()) |x| {
        if (!valid(x)) return false;
        if (last) |l| if (order(l, x) != .lt) return false;
        last = x;
    }
    return true;
}

pub const Error = Allocator.Error || error{
    /// Over `max_set` bytes.
    TooManyTags,
};

/// `set` with the tags of `add` and without those of `remove` (each a set, or tags a line in
/// any order); one it has already keeps its spelling. Owned by the caller.
pub fn change(gpa: Allocator, set: []const u8, add: []const u8, remove: []const u8) Error![]u8 {
    var list: std.ArrayList([]const u8) = .empty;
    defer list.deinit(gpa);
    var it = iterate(set);
    while (it.next()) |x| if (!has(remove, x)) try list.append(gpa, x);
    var more = iterate(add);
    next: while (more.next()) |x| {
        if (!valid(x) or has(remove, x)) continue;
        var at: usize = 0;
        while (at < list.items.len) : (at += 1) switch (order(list.items[at], x)) {
            .lt => {},
            .eq => continue :next,
            .gt => break,
        };
        try list.insert(gpa, at, x);
    }
    const out = try std.mem.join(gpa, "\n", list.items);
    errdefer gpa.free(out);
    if (out.len > max_set) return error.TooManyTags;
    return out;
}

/// The tags typed in `line`, commas between them, spaces around each left out, as a set
/// (owned); null when one is not a tag.
pub fn typed(gpa: Allocator, line: []const u8) Error!?[]u8 {
    var list: std.ArrayList(u8) = .empty;
    defer list.deinit(gpa);
    var it = std.mem.splitScalar(u8, line, ',');
    while (it.next()) |part| {
        const x = std.mem.trim(u8, part, " ");
        if (x.len == 0) continue;
        if (!valid(x)) return null;
        if (list.items.len > 0) try list.append(gpa, '\n');
        try list.appendSlice(gpa, x);
    }
    return try change(gpa, "", list.items, "");
}

test {
    _ = @import("tests/tags_test.zig");
}
