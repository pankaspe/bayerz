//! The log saved for someone else to read: both files one after the other, the names of photos
//! and folders, the home folder and the user's name left out. The same photo has the same
//! stand-in throughout (`photo-1.ORF`), so that what happened to it can still be followed.

const std = @import("std");
const bz_library = @import("bz_library");
const core = @import("bz_core");
const logging = @import("logging.zig");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Writer = std.Io.Writer;

/// Bayerz's own files, named as they are.
const own_files = [_][]const u8{ "settings.zon", "index.bzx", "galleries.txt", "filters.txt", "export-queue.txt", logging.file_name, logging.old_name };

/// Copies the log `bytes` to `w`. `home` and `user` are left out wherever they are.
pub fn anonymous(gpa: Allocator, bytes: []const u8, home: ?[]const u8, user: ?[]const u8, w: *Writer) (Allocator.Error || Writer.Error)!void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var c: Copy = .{ .a = arena.allocator(), .w = w, .home = trimmed(home), .user = user orelse "" };
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 and lines.peek() == null) break;
        try c.line(line);
        try w.writeByte('\n');
    }
}

/// `/home/me` of `/home/me/`; a root left out would take every path apart.
fn trimmed(home: ?[]const u8) []const u8 {
    const h = std.mem.trimEnd(u8, home orelse "", "/");
    return if (h.len > 1) h else "";
}

const Copy = struct {
    a: Allocator,
    w: *Writer,
    home: []const u8,
    user: []const u8,
    photos: std.StringHashMapUnmanaged(usize) = .empty,
    files: std.StringHashMapUnmanaged(usize) = .empty,
    folders: std.StringHashMapUnmanaged(usize) = .empty,

    /// The quoted names replaced, the rest looked through.
    fn line(c: *Copy, text: []const u8) !void {
        var rest = text;
        while (std.mem.indexOfScalar(u8, rest, '"')) |q| {
            try c.plain(rest[0..q]);
            const after = rest[q + 1 ..];
            const close = std.mem.indexOfScalar(u8, after, '"') orelse {
                // A line cut inside a name.
                return c.name(after);
            };
            try c.name(after[0..close]);
            rest = after[close + 1 ..];
        }
        try c.plain(rest);
    }

    fn name(c: *Copy, path: []const u8) !void {
        const base = std.fs.path.basename(path);
        for (own_files) |f| if (std.mem.eql(u8, base, f)) return c.w.writeAll(f);
        // The edit beside a photo is that photo's.
        const edit = ".bz";
        const of = if (std.mem.endsWith(u8, base, edit)) base[0 .. base.len - edit.len] else base;
        if (bz_library.scan.isPhoto(of)) {
            const ext = std.fs.path.extension(of);
            return c.w.print("photo-{d}{s}{s}", .{ try number(c.a, &c.photos, of), ext, if (of.len < base.len) edit else "" });
        }
        const ext = logging.extension(base);
        if (ext.len > 0) return c.w.print("file-{d}{s}", .{ try number(c.a, &c.files, base), ext });
        try c.w.print("folder-{d}", .{try number(c.a, &c.folders, path)});
    }

    /// Text between names: a path that is not quoted ends at the next space.
    fn plain(c: *Copy, text: []const u8) !void {
        var i: usize = 0;
        while (i < text.len) {
            const at = text[i..];
            const starts = i == 0 or !isWord(text[i - 1]);
            if (c.home.len > 0 and std.mem.startsWith(u8, at, c.home)) {
                try c.w.writeAll("(path)");
                i += std.mem.indexOfScalar(u8, at, ' ') orelse at.len;
            } else if (starts and at.len > 1 and at[0] == '/' and isWord(at[1])) {
                try c.w.writeAll("(path)");
                i += std.mem.indexOfScalar(u8, at, ' ') orelse at.len;
            } else if (starts and c.user.len > 0 and std.mem.startsWith(u8, at, c.user) and (at.len == c.user.len or !isWord(at[c.user.len]))) {
                try c.w.writeAll("(user)");
                i += c.user.len;
            } else {
                try c.w.writeByte(at[0]);
                i += 1;
            }
        }
    }
};

fn isWord(ch: u8) bool {
    return std.ascii.isAlphanumeric(ch) or ch == '_' or ch >= 0x80;
}

/// The number of `key`, the next one when new; `key` outlives the map (it lies in the log).
fn number(a: Allocator, map: *std.StringHashMapUnmanaged(usize), key: []const u8) Allocator.Error!usize {
    if (map.get(key)) |n| return n;
    const n = map.count() + 1;
    try map.put(a, key, n);
    return n;
}

const intro =
    \\Bayerz log, saved by Bayerz 
++ core.version ++
    \\.
    \\The names of photos and folders are left out: photo-1.ORF is the same photo wherever it
    \\appears. Times are UTC. Nothing here was sent anywhere: this file is yours to give or not.
    \\
    \\
;

/// The log in `logs`: both files, the old one first (the caller's).
pub fn both(gpa: Allocator, io: Io, logs: Io.Dir) ![]u8 {
    var all: Writer.Allocating = .init(gpa);
    defer all.deinit();
    for ([_][]const u8{ logging.old_name, logging.file_name }) |f| {
        const bytes = logs.readFileAlloc(io, f, gpa, .limited(4 * logging.max_bytes)) catch |err| switch (err) {
            error.FileNotFound => continue,
            else => return err,
        };
        defer gpa.free(bytes);
        all.writer.writeAll(bytes) catch return error.OutOfMemory;
    }
    return all.toOwnedSlice();
}

/// Saves a copy of the log in `logs` to `folder`, never over a file, `note` (what the person
/// was doing) before it; its name in `buf`.
pub fn save(gpa: Allocator, io: Io, logs: Io.Dir, folder: []const u8, home: ?[]const u8, user: ?[]const u8, note: []const u8, ms: i64, buf: *[64]u8) ![]const u8 {
    const bytes = try both(gpa, io, logs);
    defer gpa.free(bytes);
    var out: Writer.Allocating = .init(gpa);
    defer out.deinit();
    out.writer.writeAll(intro) catch return error.OutOfMemory;
    if (note.len > 0) out.writer.print("What was being done: {s}\n\n", .{note}) catch return error.OutOfMemory;
    anonymous(gpa, bytes, home, user, &out.writer) catch return error.OutOfMemory;

    var time: [32]u8 = undefined;
    var tw: Writer = .fixed(&time);
    logging.writeTime(&tw, ms) catch unreachable;
    const day = time[0..10];
    const dir = try Io.Dir.cwd().openDir(io, folder, .{});
    defer dir.close(io);
    for (1..100) |n| {
        const name = if (n == 1)
            std.fmt.bufPrint(buf, "bayerz-log-{s}.txt", .{day}) catch unreachable
        else
            std.fmt.bufPrint(buf, "bayerz-log-{s}-{d}.txt", .{ day, n }) catch unreachable;
        const file = dir.createFile(io, name, .{ .exclusive = true }) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
        defer file.close(io);
        errdefer dir.deleteFile(io, name) catch {};
        try file.writeStreamingAll(io, out.written());
        return name;
    }
    return error.PathAlreadyExists;
}
