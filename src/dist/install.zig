//! An install that `bayerz update` may change: one folder per version and two links.
//!
//!   ROOT/versions/X.Y.Z/   bayerz, bayerz-decode, LICENSE
//!   ROOT/current  -> versions/X.Y.Z   what runs (the `bayerz` on the PATH links through it)
//!   ROOT/previous -> versions/A.B.C   what `--rollback` goes back to
//!
//! Switching `current` is one rename, so both programs change together, and a program that
//! is running keeps its own folder. A package manager never lays files out this way, so
//! anything else is left alone.

const std = @import("std");
const Io = std.Io;
const Dir = Io.Dir;
const path = Dir.path;
const release = @import("release.zig");

/// Where a program found in an install sits.
pub const Location = struct {
    /// The install's folder.
    root: []const u8,
    /// The version folder the program runs from.
    version: []const u8,
};

/// The install `exe` (the real path of the running `bayerz`) belongs to, judged by its path
/// alone: `ROOT/versions/NAME/bayerz`.
pub fn locate(exe: []const u8) ?Location {
    if (!std.mem.eql(u8, path.basename(exe), "bayerz")) return null;
    const dir = path.dirname(exe) orelse return null;
    const versions = path.dirname(dir) orelse return null;
    if (!std.mem.eql(u8, path.basename(versions), "versions")) return null;
    const root = path.dirname(versions) orelse return null;
    if (!isName(path.basename(dir))) return null;
    return .{ .root = root, .version = path.basename(dir) };
}

/// A plain folder name: no separator, not `.` or `..`, not hidden (staging folders are).
fn isName(name: []const u8) bool {
    return name.len != 0 and name.len <= max_name and name[0] != '.' and std.mem.indexOfAny(u8, name, "/\x00") == null;
}

pub const max_name = 64;
/// One byte more than the longest link: a link that fills it was cut short.
pub const NameBuffer = [max_name + "versions/".len + 1]u8;

pub const Link = enum { current, previous };

pub const LinkError = error{
    /// The link is not a symbolic link to `versions/NAME`.
    NotManaged,
} || Dir.ReadLinkError;

/// The version folder `link` points to; null when there is no such link.
pub fn read(io: Io, root: Dir, link: Link, buf: *NameBuffer) LinkError!?[]const u8 {
    const n = root.readLink(io, @tagName(link), buf) catch |e| switch (e) {
        error.FileNotFound => return null,
        error.NotLink => return error.NotManaged,
        else => |x| return x,
    };
    if (n == buf.len) return error.NotManaged;
    const target = buf[0..n];
    const prefix = "versions/";
    if (!std.mem.startsWith(u8, target, prefix) or !isName(target[prefix.len..])) return error.NotManaged;
    return target[prefix.len..];
}

/// Keeps other updates of the same install out until `unlock`.
pub fn lock(io: Io, root: Dir) !Io.File {
    const file = try root.createFile(io, ".lock", .{ .truncate = false, .permissions = .fromMode(0o644) });
    errdefer file.close(io);
    if (!try file.tryLock(io, .exclusive)) return error.Busy;
    return file;
}

pub fn unlock(io: Io, file: Io.File) void {
    file.unlock(io);
    file.close(io);
}

/// Writes `programs` into `versions/NAME`, ready for `activate`. Files go first into a hidden
/// folder, synced, which is then renamed: `versions/NAME` is whole or absent. An older
/// `versions/NAME` that is not current is set aside (`previous` may point to it), to come back
/// with `unstage` or go with the next prune.
pub fn stage(io: Io, root: Dir, name: []const u8, programs: *release.Programs) !void {
    std.debug.assert(isName(name));
    var buf: NameBuffer = undefined;
    if (try read(io, root, .current, &buf)) |current| {
        if (std.mem.eql(u8, current, name)) return error.AlreadyCurrent;
    }
    var versions = try root.openDir(io, "versions", .{});
    defer versions.close(io);
    var staging_buf: [max_name + 16]u8 = undefined;
    const staging = std.fmt.bufPrint(&staging_buf, ".{s}.partial", .{name}) catch unreachable;
    try versions.deleteTree(io, staging);
    try versions.createDir(io, staging, .fromMode(0o755));
    {
        var dir = try versions.openDir(io, staging, .{});
        defer dir.close(io);
        for (release.Programs.names, programs.slices()) |file_name, data| {
            const mode: u32 = if (std.mem.eql(u8, file_name, "LICENSE")) 0o644 else 0o755;
            var file = try dir.createFile(io, file_name, .{ .exclusive = true, .permissions = .fromMode(mode) });
            defer file.close(io);
            try file.writeStreamingAll(io, data.*);
            try file.sync(io);
        }
        try syncDir(io, dir);
    }
    var aside_buf: [max_name + 16]u8 = undefined;
    const aside = std.fmt.bufPrint(&aside_buf, ".{s}.old", .{name}) catch unreachable;
    try versions.deleteTree(io, aside);
    versions.rename(name, versions, aside, io) catch |e| switch (e) {
        error.FileNotFound => {},
        else => return e,
    };
    try versions.rename(staging, versions, name, io);
    try syncDir(io, versions);
}

/// Undoes `stage` for `name`, when it is not to be used: the folder it set aside comes back.
/// The folder `current` points to is never touched.
pub fn unstage(io: Io, root: Dir, name: []const u8) void {
    var buf: NameBuffer = undefined;
    const current = read(io, root, .current, &buf) catch return;
    if (current) |c| if (std.mem.eql(u8, c, name)) return;
    var versions = root.openDir(io, "versions", .{}) catch return;
    defer versions.close(io);
    versions.deleteTree(io, name) catch return;
    var aside_buf: [max_name + 16]u8 = undefined;
    const aside = std.fmt.bufPrint(&aside_buf, ".{s}.old", .{name}) catch unreachable;
    versions.rename(aside, versions, name, io) catch {};
}

pub const Activated = struct {
    /// Why old versions could not be cleared: the switch itself is done.
    tidy: ?anyerror = null,
};

/// Makes `versions/NAME` current and the current one previous; versions neither link points
/// to are then removed, as well as they can be. An error means `current` is unchanged.
pub fn activate(io: Io, root: Dir, name: []const u8) !Activated {
    std.debug.assert(isName(name));
    var buf: NameBuffer = undefined;
    const current = try read(io, root, .current, &buf) orelse return error.NotManaged;
    try point(io, root, .previous, current);
    try point(io, root, .current, name);
    syncDir(io, root) catch |e| return .{ .tidy = e };
    prune(io, root) catch |e| return .{ .tidy = e };
    return .{};
}

pub const Switch = struct {
    from: NameBuffer = undefined,
    from_len: usize = 0,
    to: NameBuffer = undefined,
    to_len: usize = 0,

    pub fn fromName(s: *const Switch) []const u8 {
        return s.from[0..s.from_len];
    }

    pub fn toName(s: *const Switch) []const u8 {
        return s.to[0..s.to_len];
    }
};

/// Swaps `current` and `previous`.
pub fn rollback(io: Io, root: Dir) !Switch {
    var s: Switch = .{};
    var cur_buf: NameBuffer = undefined;
    var prev_buf: NameBuffer = undefined;
    const current = try read(io, root, .current, &cur_buf) orelse return error.NotManaged;
    const previous = try read(io, root, .previous, &prev_buf) orelse return error.NoPrevious;
    var versions = try root.openDir(io, "versions", .{});
    defer versions.close(io);
    var check_buf: [max_name + 16]u8 = undefined;
    const check = std.fmt.bufPrint(&check_buf, "{s}/bayerz", .{previous}) catch unreachable;
    versions.access(io, check, .{}) catch return error.NoPrevious;
    @memcpy(s.from[0..current.len], current);
    s.from_len = current.len;
    @memcpy(s.to[0..previous.len], previous);
    s.to_len = previous.len;
    try point(io, root, .current, s.toName());
    try point(io, root, .previous, s.fromName());
    try syncDir(io, root);
    return s;
}

/// Points `link` at `versions/NAME`, replacing it in one rename.
fn point(io: Io, root: Dir, link: Link, name: []const u8) !void {
    var buf: NameBuffer = undefined;
    const target = std.fmt.bufPrint(&buf, "versions/{s}", .{name}) catch unreachable;
    try root.symLinkAtomic(io, target, @tagName(link), .{ .is_directory = true });
}

/// Removes every entry of `versions` that neither link points to.
fn prune(io: Io, root: Dir) !void {
    var cur_buf: NameBuffer = undefined;
    var prev_buf: NameBuffer = undefined;
    const current = try read(io, root, .current, &cur_buf) orelse return;
    const previous = try read(io, root, .previous, &prev_buf);
    var versions = try root.openDir(io, "versions", .{ .iterate = true });
    defer versions.close(io);
    // One entry at a time: a folder is not changed while it is walked.
    var rounds: usize = 0;
    while (rounds < 1024) : (rounds += 1) {
        var name_buf: [256]u8 = undefined;
        const stale = blk: {
            var it = versions.iterate();
            while (try it.next(io)) |e| {
                if (std.mem.eql(u8, e.name, current)) continue;
                if (previous) |p| if (std.mem.eql(u8, e.name, p)) continue;
                if (e.name.len > name_buf.len) continue;
                @memcpy(name_buf[0..e.name.len], e.name);
                break :blk name_buf[0..e.name.len];
            }
            return;
        };
        try versions.deleteTree(io, stale);
    }
}

fn syncDir(io: Io, dir: Dir) !void {
    // A folder opened to walk paths cannot be synced; one opened to read it can.
    var file = dir.openFile(io, ".", .{}) catch return;
    defer file.close(io);
    file.sync(io) catch |e| switch (e) {
        // Some file systems cannot sync a folder; the files in it are synced already.
        error.InputOutput, error.Canceled => return e,
        else => {},
    };
}
