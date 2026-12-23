//! Which disk a folder lives on, so a place on an external disk is found again wherever the
//! disk is mounted next, and shown as not connected while it is not: the filesystem's UUID
//! (`/dev/disk/by-uuid`) and the folder's path from the mount point. Read from
//! `/proc/self/mountinfo`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Index = @import("Index.zig");

/// The longest mountinfo read; more is left out.
pub const max_mountinfo = 1 << 20;
/// Mounts kept at most.
pub const max_mounts = 4096;

pub const Mount = struct {
    /// Where it is mounted (escapes undone).
    point: []const u8,
    /// What is mounted: a device path such as `/dev/sdb1`, or a name (`tmpfs`).
    source: []const u8,
    /// The folder of its file system mounted there: "/" but for a subvolume or a bind mount.
    root: []const u8 = "/",
};

/// The mounts listed in `bytes` (a `/proc/self/mountinfo`), texts in `arena`. A line not of
/// the form expected is left out.
pub fn parseMounts(arena: Allocator, bytes: []const u8) Allocator.Error![]Mount {
    var out: std.ArrayList(Mount) = .empty;
    var lines = std.mem.splitScalar(u8, bytes[0..@min(bytes.len, max_mountinfo)], '\n');
    while (lines.next()) |line| {
        if (out.items.len >= max_mounts) break;
        // id parent major:minor root point options [optional...] - fstype source super
        var f = std.mem.tokenizeScalar(u8, line, ' ');
        var fields: [5][]const u8 = undefined;
        var n: usize = 0;
        while (n < 5) : (n += 1) fields[n] = f.next() orelse break;
        if (n < 5) continue;
        while (f.next()) |x| if (std.mem.eql(u8, x, "-")) break;
        _ = f.next() orelse continue; // fstype
        const source = f.next() orelse continue;
        const point = try unescape(arena, fields[4]);
        if (point.len == 0 or point[0] != '/') continue;
        try out.append(arena, .{ .point = point, .source = try unescape(arena, source), .root = try unescape(arena, fields[3]) });
    }
    return out.toOwnedSlice(arena);
}

/// `\ooo` (three octal digits) as the byte it stands for; anything else as it is.
fn unescape(arena: Allocator, s: []const u8) Allocator.Error![]const u8 {
    if (std.mem.indexOfScalar(u8, s, '\\') == null) return arena.dupe(u8, s);
    var out = try arena.alloc(u8, s.len);
    var n: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        if (s[i] == '\\' and i + 3 < s.len and isOctal(s[i + 1 ..][0..3])) {
            const v = @as(u16, s[i + 1] - '0') << 6 | @as(u16, s[i + 2] - '0') << 3 | (s[i + 3] - '0');
            out[n] = @truncate(v);
            i += 4;
        } else {
            out[n] = s[i];
            i += 1;
        }
        n += 1;
    }
    return out[0..n];
}

fn isOctal(d: *const [3]u8) bool {
    for (d) |c| if (c < '0' or c > '7') return false;
    return true;
}

/// The mount holding the absolute `path`: the one with the longest point it is inside (the
/// last listed of equals: a later mount hides an earlier one).
pub fn mountOf(mounts: []const Mount, path: []const u8) ?Mount {
    var best: ?Mount = null;
    for (mounts) |m| {
        if (Index.within(m.point, path) == null) continue;
        if (best == null or m.point.len >= best.?.point.len) best = m;
    }
    return best;
}

/// A UUID's device as `/dev/disk/by-uuid` links it: the link's name and the device's own
/// name (the link's target without its folders, `sdb1`).
pub const Link = struct { uuid: []const u8, device: []const u8 };

/// The disk of `path`: the UUID linked to its mount's device, and `path` from the mount point.
pub fn diskOf(mounts: []const Mount, links: []const Link, path: []const u8) ?Index.Disk {
    const m = mountOf(mounts, path) orelse return null;
    if (!std.mem.startsWith(u8, m.source, "/dev/")) return null;
    const device = std.fs.path.basename(m.source);
    for (links) |l| if (std.mem.eql(u8, l.device, device)) {
        return .{ .uuid = l.uuid, .inside = Index.within(m.point, path).? };
    };
    return null;
}

/// Where the place's folder is now: under the mount of its disk's UUID when the disk is known
/// (null while that disk is not mounted), else its recorded folder. A disk mounted at several
/// points (subvolumes, bind mounts): where the folder was recorded when it is still there, else
/// under the whole file system's mount. In `arena`.
pub fn whereNow(arena: Allocator, mounts: []const Mount, links: []const Link, place: Index.Place) Allocator.Error!?[]const u8 {
    const d = place.disk orelse return place.root;
    const device = for (links) |l| {
        if (std.mem.eql(u8, l.uuid, d.uuid)) break l.device;
    } else return null;
    if (diskOf(mounts, links, place.root)) |now| {
        if (std.mem.eql(u8, now.uuid, d.uuid) and std.mem.eql(u8, now.inside, d.inside)) return place.root;
    }
    // The last mount of the device, the one in force; one of its whole file system first.
    var found: ?Mount = null;
    for (mounts) |m| if (std.mem.startsWith(u8, m.source, "/dev/") and std.mem.eql(u8, std.fs.path.basename(m.source), device)) {
        const whole = std.mem.eql(u8, m.root, "/");
        if (found == null or whole or !std.mem.eql(u8, found.?.root, "/")) found = m;
    };
    const p = (found orelse return null).point;
    if (d.inside.len == 0) return try arena.dupe(u8, p);
    if (std.mem.eql(u8, p, "/")) return try std.fmt.allocPrint(arena, "/{s}", .{d.inside});
    return try std.fmt.allocPrint(arena, "{s}/{s}", .{ p, d.inside });
}

/// What the system says now: its mounts and its UUID links, in `arena`. Either missing (no
/// `/proc`, no `/dev/disk/by-uuid`) leaves it empty: places are then found by their folders.
pub const System = struct {
    mounts: []const Mount = &.{},
    links: []const Link = &.{},

    pub fn read(arena: Allocator, io: std.Io) Allocator.Error!System {
        var s: System = .{};
        // /proc's files say they are empty: read to the end.
        var file = std.Io.Dir.openFileAbsolute(io, "/proc/self/mountinfo", .{}) catch return s;
        defer file.close(io);
        var r = file.readerStreaming(io, &.{});
        const info = r.interface.allocRemaining(arena, .limited(max_mountinfo)) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return s,
        };
        const mounts = try parseMounts(arena, info);
        // `/dev/mapper/name` (encrypted, LVM) is a link to `/dev/dm-N`, as the UUID's is.
        for (mounts) |*m| if (std.mem.startsWith(u8, m.source, "/dev/")) {
            var buf: [256]u8 = undefined;
            const n = std.Io.Dir.readLinkAbsolute(io, m.source, &buf) catch continue;
            m.source = try std.fmt.allocPrint(arena, "/dev/{s}", .{std.fs.path.basename(buf[0..n])});
        };
        s.mounts = mounts;
        s.links = try readLinks(arena, io);
        return s;
    }
};

fn readLinks(arena: Allocator, io: std.Io) Allocator.Error![]const Link {
    var dir = std.Io.Dir.openDirAbsolute(io, "/dev/disk/by-uuid", .{ .iterate = true }) catch return &.{};
    defer dir.close(io);
    var out: std.ArrayList(Link) = .empty;
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        if (out.items.len >= max_mounts) break;
        if (e.name.len == 0 or e.name.len > Index.max_uuid) continue;
        var buf: [256]u8 = undefined;
        const n = dir.readLink(io, e.name, &buf) catch continue;
        try out.append(arena, .{ .uuid = try arena.dupe(u8, e.name), .device = try arena.dupe(u8, std.fs.path.basename(buf[0..n])) });
    }
    return out.toOwnedSlice(arena);
}

test {
    _ = @import("tests/disks_test.zig");
}
