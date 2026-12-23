//! Filters the user saved under a name, kept in `filters.txt` in Bayerz's data folder: one a
//! line, its name, a tab, then the filter as `filter.write` gives it. The file may be edited by
//! hand: a line that does not read is left out, the rest kept.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const filter = @import("filter.zig");

pub const file_name = "filters.txt";
/// Filters kept at most.
pub const max_saved = 64;
/// Bytes of a name, at most.
pub const max_name = 64;
/// Bytes of a filter's line, at most.
pub const max_line = 4 * filter.max_text;
pub const max_bytes = max_saved * (max_name + max_line + 2);

pub const Saved = struct { name: []u8, line: []u8 };

pub const List = struct {
    items: std.ArrayList(Saved) = .empty,

    pub fn deinit(l: *List, gpa: Allocator) void {
        for (l.items.items) |s| free(gpa, s);
        l.items.deinit(gpa);
        l.* = undefined;
    }

    pub fn find(l: *const List, name: []const u8) ?usize {
        for (l.items.items, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) return i;
        return null;
    }

    /// Keeps `line` as `name` (both copied), in place of one of that name; false when the
    /// name or line cannot be kept, or the list is full.
    pub fn put(l: *List, gpa: Allocator, name: []const u8, line: []const u8) Allocator.Error!bool {
        if (!validName(name) or !validLine(line)) return false;
        const n = try gpa.dupe(u8, name);
        errdefer gpa.free(n);
        const t = try gpa.dupe(u8, line);
        errdefer gpa.free(t);
        if (l.find(name)) |i| {
            free(gpa, l.items.items[i]);
            l.items.items[i] = .{ .name = n, .line = t };
            return true;
        }
        if (l.items.items.len >= max_saved) {
            gpa.free(n);
            gpa.free(t);
            return false;
        }
        try l.items.append(gpa, .{ .name = n, .line = t });
        return true;
    }

    pub fn remove(l: *List, gpa: Allocator, i: usize) void {
        if (i >= l.items.items.len) return;
        free(gpa, l.items.orderedRemove(i));
    }
};

fn free(gpa: Allocator, s: Saved) void {
    gpa.free(s.name);
    gpa.free(s.line);
}

/// A name: 1 to `max_name` bytes of UTF-8, no control character, not only spaces.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or name.len > max_name or !std.unicode.utf8ValidateSlice(name)) return false;
    for (name) |c| if (c < 0x20 or c == 0x7f) return false;
    return std.mem.trim(u8, name, " ").len > 0;
}

fn validLine(line: []const u8) bool {
    if (line.len > max_line or !std.unicode.utf8ValidateSlice(line)) return false;
    for (line) |c| if (c < 0x20 or c == 0x7f) return false;
    return true;
}

/// The filters in a file of these bytes; lines that do not read left out.
pub fn parse(gpa: Allocator, bytes: []const u8) Allocator.Error!List {
    var l: List = .{};
    errdefer l.deinit(gpa);
    var lines = std.mem.splitScalar(u8, bytes[0..@min(bytes.len, max_bytes)], '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        const tab = std.mem.indexOfScalar(u8, line, '\t') orelse continue;
        if (l.find(line[0..tab]) != null) continue;
        _ = try l.put(gpa, line[0..tab], line[tab + 1 ..]);
    }
    return l;
}

pub fn write(l: *const List, w: *Writer) Writer.Error!void {
    for (l.items.items) |s| try w.print("{s}\t{s}\n", .{ s.name, s.line });
}

/// The filters' file in `dir` (absolute), its bytes (owned): empty when there is none, null
/// when it is there and cannot be read (never to be written over).
pub fn read(gpa: Allocator, io: std.Io, dir: []const u8) Allocator.Error!?[]u8 {
    const path = try std.fs.path.join(gpa, &.{ dir, file_name });
    defer gpa.free(path);
    return std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_bytes)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return &.{},
        else => return null,
    };
}

/// The filters kept in `dir` (absolute); none when the file is missing or unreadable.
pub fn load(gpa: Allocator, io: std.Io, dir: []const u8) Allocator.Error!List {
    const bytes = try read(gpa, io, dir) orelse return .{};
    defer gpa.free(bytes);
    return parse(gpa, bytes);
}

/// Does to `l` what another window did to the file: from `was` to `now`.
pub fn merge(l: *List, gpa: Allocator, was: *const List, now: *const List) Allocator.Error!void {
    for (now.items.items) |s| {
        if (was.find(s.name)) |i| if (std.mem.eql(u8, was.items.items[i].line, s.line)) continue;
        _ = try l.put(gpa, s.name, s.line);
    }
    for (was.items.items) |s| if (now.find(s.name) == null) if (l.find(s.name)) |i| l.remove(gpa, i);
}

/// Writes `l` to `dir` (absolute, made when missing) in one step.
pub fn save(gpa: Allocator, io: std.Io, dir: []const u8, l: *const List) !void {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    write(l, &out.writer) catch return error.OutOfMemory;
    var folder = try std.Io.Dir.cwd().createDirPathOpen(io, dir, .{});
    defer folder.close(io);
    var atomic = try folder.createFileAtomic(io, file_name, .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(out.written()) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}

test {
    _ = @import("tests/saved_test.zig");
}
