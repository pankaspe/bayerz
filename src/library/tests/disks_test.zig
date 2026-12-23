const std = @import("std");
const core = @import("bz_core");
const disks = @import("../disks.zig");
const Index = @import("../Index.zig");
const testing = std.testing;

const mountinfo =
    \\22 1 259:2 / / rw,relatime shared:1 - ext4 /dev/nvme0n1p2 rw
    \\60 22 0:5 / /dev rw,nosuid shared:2 - devtmpfs devtmpfs rw
    \\90 22 8:17 / /run/media/me/DATA rw,nosuid,nodev,relatime shared:50 - ext4 /dev/sdb1 rw
    \\91 22 8:33 / /run/media/me/My\040Disk rw,nosuid shared:51 - exfat /dev/sdc1 rw
    \\bad line
    \\92 22 0:40 / relative rw - tmpfs tmpfs rw
;

const links = [_]disks.Link{
    .{ .uuid = "aaaa-1111", .device = "nvme0n1p2" },
    .{ .uuid = "bbbb-2222", .device = "sdb1" },
    .{ .uuid = "CCCC-3333", .device = "sdc1" },
};

test "mounts read from mountinfo, escapes undone, odd lines left out" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const m = try disks.parseMounts(arena.allocator(), mountinfo);
    try testing.expectEqual(@as(usize, 4), m.len);
    try testing.expectEqualStrings("/run/media/me/My Disk", m[3].point);
    try testing.expectEqualStrings("/dev/sdc1", m[3].source);
    try testing.expectEqualStrings("/run/media/me/DATA", disks.mountOf(m, "/run/media/me/DATA/fotografia").?.point);
    try testing.expectEqualStrings("/", disks.mountOf(m, "/run/media/me/DATAX").?.point);
}

test "a folder's disk, and where it is now" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const m = try disks.parseMounts(a, mountinfo);
    const d = disks.diskOf(m, &links, "/run/media/me/My Disk/foto/2025").?;
    try testing.expectEqualStrings("CCCC-3333", d.uuid);
    try testing.expectEqualStrings("foto/2025", d.inside);
    try testing.expect(disks.diskOf(m, &links, "/dev/shm") == null);
    const place: Index.Place = .{ .root = "/run/media/me/My Disk/foto/2025", .disk = d };
    try testing.expectEqualStrings("/run/media/me/My Disk/foto/2025", (try disks.whereNow(a, m, &links, place)).?);
    // The disk mounted elsewhere: found there.
    const moved = try disks.parseMounts(a, "1 1 0:1 / /mnt/usb rw - exfat /dev/sdc1 rw\n");
    try testing.expectEqualStrings("/mnt/usb/foto/2025", (try disks.whereNow(a, moved, &links, place)).?);
    // Unplugged: nowhere.
    try testing.expect((try disks.whereNow(a, m[0..2], &links, place)) == null);
    try testing.expect((try disks.whereNow(a, m, links[0..2], place)) == null);
    // Without a disk: its folder.
    try testing.expectEqualStrings("/x", (try disks.whereNow(a, m, &links, .{ .root = "/x" })).?);
    // A place at the top of its disk.
    const top = disks.diskOf(m, &links, "/run/media/me/DATA").?;
    try testing.expectEqualStrings("", top.inside);
    try testing.expectEqualStrings("/run/media/me/DATA", (try disks.whereNow(a, m, &links, .{ .root = "/old", .disk = top })).?);
}

test "this system's mounts read" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const s = try disks.System.read(arena.allocator(), testing.io);
    try testing.expect(disks.mountOf(s.mounts, "/") != null);
}

fn parse(gpa: std.mem.Allocator, bytes: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const m = try disks.parseMounts(arena.allocator(), bytes);
    for (m) |x| _ = disks.mountOf(m, x.point);
}

test "reading mountinfo survives every allocation failing" {
    try core.testing.expectAllocationFailureSafe(parse, mountinfo);
}

test "fuzz: mountinfo" {
    try core.testing.fuzzParser(parse, &.{mountinfo});
}

test "a disk mounted at several points: the folder stays where it is" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const subvolumes = try disks.parseMounts(a,
        \\22 1 0:30 /@ / rw - btrfs /dev/nvme0n1p2 rw
        \\23 22 0:30 /@home /home rw - btrfs /dev/nvme0n1p2 rw
        \\24 22 0:30 /@snapshots /.snapshots rw - btrfs /dev/nvme0n1p2 rw
        \\25 22 0:30 /@log /var/log rw - btrfs /dev/nvme0n1p2 rw
    );
    const d = disks.diskOf(subvolumes, &links, "/home/me/Foto").?;
    try testing.expectEqualStrings("/home/me/Foto", (try disks.whereNow(a, subvolumes, &links, .{ .root = "/home/me/Foto", .disk = d })).?);
    // Moved elsewhere: under the whole file system's mount, not a folder of it bound after.
    const bound = try disks.parseMounts(a,
        \\30 1 8:33 / /mnt/usb rw - exfat /dev/sdc1 rw
        \\31 1 8:33 /musica /srv/musica rw - exfat /dev/sdc1 rw
    );
    try testing.expectEqualStrings("/mnt/usb/foto", (try disks.whereNow(a, bound, &links, .{ .root = "/run/media/me/X/foto", .disk = .{ .uuid = "CCCC-3333", .inside = "foto" } })).?);
}
