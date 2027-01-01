//! Paths as Bayerz keeps them: names separated by '/' on every system. On Windows an absolute
//! one is `C:/Photos/2026` or `//server/share/Photos`; the system takes '/' as well as its own
//! '\', so they open as they are. What the system gives comes in through `slashes` or `real`;
//! what other programs and people are given goes out through `native`.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;

pub const Style = enum { posix, windows };

/// This system's.
pub const here: Style = if (builtin.os.tag == .windows) .windows else .posix;

/// The bytes of `p` that name where it starts: `/`, `C:/`, `//server/share` (and the '/' after
/// it); 0: not absolute. A path from '/' alone is absolute on Windows too (on the disk in use).
pub fn topLen(style: Style, p: []const u8) usize {
    if (style == .windows) {
        if (p.len >= 3 and std.ascii.isAlphabetic(p[0]) and p[1] == ':' and isSep(style, p[2])) return 3;
        if (p.len >= 2 and isSep(style, p[0]) and isSep(style, p[1])) {
            const server = nameEnd(style, p, 2);
            if (server == 2 or server == p.len) return 0;
            const share = nameEnd(style, p, server + 1);
            if (share == server + 1) return 0;
            return @min(share + 1, p.len);
        }
    }
    return if (p.len > 0 and isSep(style, p[0])) 1 else 0;
}

fn isSep(style: Style, c: u8) bool {
    return c == '/' or (style == .windows and c == '\\');
}

fn nameEnd(style: Style, p: []const u8, from: usize) usize {
    var i = from;
    while (i < p.len and !isSep(style, p[i])) i += 1;
    return i;
}

pub fn isAbsolute(p: []const u8) bool {
    return topLen(here, p) > 0;
}

/// Whether `p` is an absolute path as Bayerz writes it: a start, then names as `validRelative`
/// has them, or nothing.
pub fn validAbsolute(style: Style, p: []const u8) bool {
    const top = topLen(style, p);
    if (top == 0) return false;
    if (style == .windows and p.len >= 2 and p[0] == '/' and p[1] == '/') {
        // The server and the share are names too.
        return validRelative(style, p[2..]);
    }
    if (p[top - 1] != '/') return false;
    return p.len == top or validRelative(style, p[top..]);
}

/// '/'-separated names: none empty, ".", ".." or with a NUL; on Windows none with a '\' or a
/// ':' either, which would lead elsewhere.
pub fn validRelative(style: Style, p: []const u8) bool {
    var it = std.mem.splitScalar(u8, p, '/');
    while (it.next()) |name| {
        if (name.len == 0 or std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) return false;
        if (std.mem.indexOfScalar(u8, name, 0) != null) return false;
        if (style == .windows and std.mem.indexOfAny(u8, name, "\\:") != null) return false;
    }
    return true;
}

/// `path` inside `folder` (both absolute, or both relative to the same one), relative to it;
/// "" for the folder itself, null when it is not inside.
pub fn within(folder: []const u8, path: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, path, folder)) return null;
    if (path.len == folder.len) return "";
    // A start keeps its '/': `/`, `C:/`.
    if (folder.len > 0 and folder[folder.len - 1] == '/') return path[folder.len..];
    if (path[folder.len] != '/') return null;
    return path[folder.len + 1 ..];
}

/// `p` without the '/'s at its end, but for a start's own.
pub fn trimEnd(style: Style, p: []const u8) []const u8 {
    const top = topLen(style, p);
    var n = p.len;
    while (n > top and p[n - 1] == '/') n -= 1;
    return p[0..n];
}

/// `parts` one inside the other; owned by the caller.
pub fn join(gpa: Allocator, parts: []const []const u8) Allocator.Error![]u8 {
    const out = try std.fs.path.join(gpa, parts);
    slashes(out);
    return out;
}

/// A path the system gave, written as Bayerz keeps it, in place.
pub fn slashes(p: []u8) void {
    if (here == .windows) std.mem.replaceScalar(u8, p, '\\', '/');
}

/// `p` as this system's programs write it, in `arena` when it changes.
pub fn native(arena: Allocator, p: []const u8) Allocator.Error![]const u8 {
    if (here != .windows) return p;
    const out = try arena.dupe(u8, p);
    std.mem.replaceScalar(u8, out, '/', '\\');
    return out;
}

/// The real path of `p`, links followed; owned by the caller.
pub fn real(io: std.Io, p: []const u8, gpa: Allocator) std.Io.Dir.RealPathFileAllocError![:0]u8 {
    return realIn(.cwd(), io, p, gpa);
}

/// The real path of `p` in the folder `dir`.
pub fn realIn(dir: std.Io.Dir, io: std.Io, p: []const u8, gpa: Allocator) std.Io.Dir.RealPathFileAllocError![:0]u8 {
    const out = try dir.realPathFileAlloc(io, p, gpa);
    slashes(out);
    return out;
}

test {
    _ = @import("tests/path_test.zig");
}
