const std = @import("std");
const core = @import("bz_core");
const files = @import("../files.zig");
const testing = std.testing;
const io = testing.io;
const gpa = testing.allocator;

fn write(d: std.Io.Dir, name: []const u8, bytes: []const u8) !void {
    var f = try d.createFile(io, name, .{});
    defer f.close(io);
    try f.writeStreamingAll(io, bytes);
}

fn expectFile(d: std.Io.Dir, name: []const u8, bytes: []const u8) !void {
    const got = try d.readFileAlloc(io, name, gpa, .limited(1 << 20));
    defer gpa.free(got);
    try testing.expectEqualStrings(bytes, got);
}

fn gone(d: std.Io.Dir, name: []const u8) !void {
    try testing.expectError(error.FileNotFound, d.statFile(io, name, .{}));
}

test "names a photo may be given" {
    for ([_][]const u8{ "P1000077.RW2", "Alpi, 2025 — vetta.ORF", "a.orf" }) |n| try testing.expect(files.validName(n));
    for ([_][]const u8{ "", ".hidden.orf", "a/b.orf", "a\x00.orf", "tab\t.orf", " a.orf", "a.orf ", "\xff.orf" }) |n| try testing.expect(!files.validName(n));
    try testing.expect(!files.validName(&@as([253]u8, @splat('x'))));
    try testing.expect(files.validName(&@as([252]u8, @splat('x'))));
}

test "a typed name keeps the photo's extension" {
    var buf: [files.max_name]u8 = undefined;
    try testing.expectEqualStrings("vetta.ORF", files.renamed(&buf, "_5070008.ORF", "vetta").?);
    try testing.expectEqualStrings("vetta.ORF", files.renamed(&buf, "_5070008.ORF", " vetta.orf ").?);
    try testing.expectEqualStrings("vetta.jpg.ORF", files.renamed(&buf, "_5070008.ORF", "vetta.jpg").?);
    try testing.expectEqualStrings("Città.RW2", files.renamed(&buf, "P1.RW2", "Città").?);
    try testing.expect(files.renamed(&buf, "_5070008.ORF", "") == null);
    try testing.expect(files.renamed(&buf, "_5070008.ORF", ".ORF") == null);
    try testing.expect(files.renamed(&buf, "_5070008.ORF", "a/b") == null);
    try testing.expect(files.renamed(&buf, "_5070008.ORF", ".nascosta") == null);
}

test "the name a file takes in a trash already holding its name" {
    var buf: [files.max_name]u8 = undefined;
    try testing.expectEqualStrings("P1.RW2", files.trashedName(&buf, "P1.RW2", 0).?);
    try testing.expectEqualStrings("P1.2.RW2", files.trashedName(&buf, "P1.RW2", 1).?);
    try testing.expectEqualStrings("P1.3.RW2.bz", files.trashedName(&buf, "P1.RW2.bz", 2).?);
    try testing.expectEqualStrings("senza.2", files.trashedName(&buf, "senza", 1).?);
    var small: [4]u8 = undefined;
    try testing.expect(files.trashedName(&small, "P1.RW2", 1) == null);
}

test "a trashinfo file as the specification writes it" {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try files.trashInfo(&out.writer, "/home/u/Foto/Città e #1.ORF", .{ .year = 2026, .month = 1, .day = 9, .hour = 7, .minute = 5, .second = 3 });
    try testing.expectEqualStrings(
        "[Trash Info]\nPath=/home/u/Foto/Citt%C3%A0%20e%20%231.ORF\nDeletionDate=2026-01-09T07:05:03\n",
        out.written(),
    );
}

test "a photo renamed with its sidecar; a name taken changes nothing" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try write(d, "a.ORF", "raw a");
    try write(d, "a.ORF.bz", "edit a");
    try write(d, "b.ORF", "raw b");
    try write(d, "c.ORF.bz", "stray edit");
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);

    try files.rename(io, root, "a.ORF", "vetta.ORF");
    try expectFile(d, "vetta.ORF", "raw a");
    try expectFile(d, "vetta.ORF.bz", "edit a");
    try gone(d, "a.ORF");
    try gone(d, "a.ORF.bz");

    // Onto another photo, or onto a sidecar left without its photo: refused, nothing moved.
    try testing.expectError(error.PathAlreadyExists, files.rename(io, root, "vetta.ORF", "b.ORF"));
    try testing.expectError(error.PathAlreadyExists, files.rename(io, root, "vetta.ORF", "c.ORF"));
    try expectFile(d, "vetta.ORF", "raw a");
    try expectFile(d, "vetta.ORF.bz", "edit a");
    try expectFile(d, "c.ORF.bz", "stray edit");
    try testing.expectError(error.InvalidName, files.rename(io, root, "vetta.ORF", "../x.ORF"));

    // A photo without a sidecar.
    try files.rename(io, root, "b.ORF", "bb.ORF");
    try expectFile(d, "bb.ORF", "raw b");
}

test "copied and moved to a folder with the sidecar, never over a file there" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "from");
    try d.createDirPath(io, "to");
    const big = try gpa.alloc(u8, 200 << 10);
    defer gpa.free(big);
    for (big, 0..) |*b, i| b.* = @truncate(i *% 131);
    try write(d, "from/a.ORF", big);
    try write(d, "from/a.ORF.bz", "edit a");
    try write(d, "from/b.ORF", "raw b");
    try write(d, "from/c.ORF", "raw c");
    try write(d, "to/c.ORF", "another c");
    const from = try d.realPathFileAlloc(io, "from", gpa);
    defer gpa.free(from);
    const to = try d.realPathFileAlloc(io, "to", gpa);
    defer gpa.free(to);
    const a = try std.fs.path.join(gpa, &.{ from, "a.ORF" });
    defer gpa.free(a);
    const b = try std.fs.path.join(gpa, &.{ from, "b.ORF" });
    defer gpa.free(b);
    const c = try std.fs.path.join(gpa, &.{ from, "c.ORF" });
    defer gpa.free(c);

    try testing.expectEqual(files.Outcome.done, try files.transfer(io, a, to, .copy));
    try expectFile(d, "to/a.ORF", big);
    try expectFile(d, "to/a.ORF.bz", "edit a");
    try expectFile(d, "from/a.ORF", big);
    // The time it was last changed goes with the copy.
    const was = try d.statFile(io, "from/a.ORF", .{});
    const now = try d.statFile(io, "to/a.ORF", .{});
    try testing.expectEqual(was.mtime.nanoseconds, now.mtime.nanoseconds);

    // Copied again: already there.
    try testing.expectEqual(files.Outcome.exists, try files.transfer(io, a, to, .copy));
    try testing.expectEqual(files.Outcome.exists, try files.transfer(io, c, to, .move));
    try expectFile(d, "to/c.ORF", "another c");
    try expectFile(d, "from/c.ORF", "raw c");
    try testing.expectError(error.SameFolder, files.transfer(io, b, from, .move));

    try testing.expectEqual(files.Outcome.done, try files.transfer(io, b, to, .move));
    try expectFile(d, "to/b.ORF", "raw b");
    try gone(d, "from/b.ORF");
}

test "a photo moved with its sidecar; a sidecar's name taken there keeps both" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "from");
    try d.createDirPath(io, "to");
    try write(d, "from/a.ORF", "raw a");
    try write(d, "from/a.ORF.bz", "edit a");
    try write(d, "from/d.ORF", "raw d");
    try write(d, "from/d.ORF.bz", "edit d");
    try write(d, "to/d.ORF.bz", "someone's edit");
    const from = try d.realPathFileAlloc(io, "from", gpa);
    defer gpa.free(from);
    const to = try d.realPathFileAlloc(io, "to", gpa);
    defer gpa.free(to);
    const a = try std.fs.path.join(gpa, &.{ from, "a.ORF" });
    defer gpa.free(a);
    const dd = try std.fs.path.join(gpa, &.{ from, "d.ORF" });
    defer gpa.free(dd);

    try testing.expectEqual(files.Outcome.done, try files.transfer(io, a, to, .move));
    try expectFile(d, "to/a.ORF", "raw a");
    try expectFile(d, "to/a.ORF.bz", "edit a");
    try gone(d, "from/a.ORF");
    try gone(d, "from/a.ORF.bz");

    try testing.expectEqual(files.Outcome.exists, try files.transfer(io, dd, to, .move));
    try expectFile(d, "from/d.ORF", "raw d");
    try expectFile(d, "from/d.ORF.bz", "edit d");
    try gone(d, "to/d.ORF");
}

test "deleted for good with its sidecar" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try write(d, "a.ORF", "raw a");
    try write(d, "a.ORF.bz", "edit a");
    try write(d, "b.ORF", "raw b");
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    for ([_][]const u8{ "a.ORF", "b.ORF" }) |n| {
        const p = try std.fs.path.join(gpa, &.{ root, n });
        defer gpa.free(p);
        try files.deleteForever(io, p);
    }
    try gone(d, "a.ORF");
    try gone(d, "a.ORF.bz");
    try gone(d, "b.ORF");
}

test "to the home trash on the same disk, with trashinfo files to put them back" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "Foto");
    try write(d, "Foto/a.ORF", "raw a");
    try write(d, "Foto/a.ORF.bz", "edit a");
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const home = try std.fs.path.join(gpa, &.{ root, "share", "Trash" });
    defer gpa.free(home);
    const t: files.Trash = .{ .home = home, .uid = files.userId() };
    const date: files.Date = .{ .year = 2026, .month = 12, .day = 19, .hour = 10, .minute = 0, .second = 0 };
    const a = try std.fs.path.join(gpa, &.{ root, "Foto", "a.ORF" });
    defer gpa.free(a);

    try files.toTrash(gpa, io, t, a, date);
    try gone(d, "Foto/a.ORF");
    try gone(d, "Foto/a.ORF.bz");
    try expectFile(d, "share/Trash/files/a.ORF", "raw a");
    try expectFile(d, "share/Trash/files/a.ORF.bz", "edit a");
    const info = try std.fmt.allocPrint(gpa, "[Trash Info]\nPath={s}\nDeletionDate=2026-12-19T10:00:00\n", .{a});
    defer gpa.free(info);
    try expectFile(d, "share/Trash/info/a.ORF.trashinfo", info);

    // Another photo of that name trashed later: a name of its own there.
    try write(d, "Foto/a.ORF", "raw a, again");
    try files.toTrash(gpa, io, t, a, date);
    try expectFile(d, "share/Trash/files/a.2.ORF", "raw a, again");
    try expectFile(d, "share/Trash/files/a.ORF", "raw a");
    try d.access(io, "share/Trash/info/a.2.ORF.trashinfo", .{});
}

test "home trash from the environment" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings("/x/Trash", (try files.Trash.homeOf(a, "/x", "/home/u")).?);
    try testing.expectEqualStrings("/home/u/.local/share/Trash", (try files.Trash.homeOf(a, "rel", "/home/u")).?);
    try testing.expect(try files.Trash.homeOf(a, null, null) == null);
}

/// Two folders on two disks (`/dev/shm` is one of its own), or null where there are not.
const TwoDisks = struct {
    tmp: testing.TmpDir,
    from: []u8,
    to: []u8,

    fn init() !?TwoDisks {
        if (@import("builtin").os.tag != .linux) return null;
        var tmp = testing.tmpDir(.{});
        errdefer tmp.cleanup();
        const from = try std.fmt.allocPrint(gpa, "/dev/shm/bayerz-test-{s}", .{tmp.sub_path});
        errdefer gpa.free(from);
        std.Io.Dir.cwd().createDirPath(io, from) catch {
            gpa.free(from);
            tmp.cleanup();
            return null;
        };
        const real = try tmp.dir.realPathFileAlloc(io, ".", gpa);
        defer gpa.free(real);
        return .{ .tmp = tmp, .from = from, .to = try gpa.dupe(u8, real) };
    }

    fn deinit(t: *TwoDisks) void {
        std.Io.Dir.cwd().deleteTree(io, t.from) catch {};
        gpa.free(t.from);
        gpa.free(t.to);
        t.tmp.cleanup();
    }
};

test "moved between disks: photo and sidecar there, nothing left here" {
    var t = try TwoDisks.init() orelse return error.SkipZigTest;
    defer t.deinit();
    var from = try std.Io.Dir.openDirAbsolute(io, t.from, .{});
    defer from.close(io);
    try write(from, "a.ORF", "raw a");
    try write(from, "a.ORF.bz", "edit a");
    const a = try std.fs.path.join(gpa, &.{ t.from, "a.ORF" });
    defer gpa.free(a);
    try testing.expectEqual(files.Outcome.done, try files.transfer(io, a, t.to, .move));
    try expectFile(t.tmp.dir, "a.ORF", "raw a");
    try expectFile(t.tmp.dir, "a.ORF.bz", "edit a");
    try gone(from, "a.ORF");
    try gone(from, "a.ORF.bz");
}

test "an original that cannot be deleted leaves no second photo" {
    var t = try TwoDisks.init() orelse return error.SkipZigTest;
    defer t.deinit();
    if (core.testing.isRoot()) return error.SkipZigTest;
    var from = try std.Io.Dir.openDirAbsolute(io, t.from, .{});
    defer from.close(io);
    try write(from, "a.ORF", "raw a");
    try write(from, "a.ORF.bz", "edit a");
    const a = try std.fs.path.join(gpa, &.{ t.from, "a.ORF" });
    defer gpa.free(a);
    try std.Io.Dir.cwd().setFilePermissions(io, t.from, core.permissions(0o500), .{});
    defer std.Io.Dir.cwd().setFilePermissions(io, t.from, core.permissions(0o700), .{}) catch {};
    try testing.expectError(error.AccessDenied, files.transfer(io, a, t.to, .move));
    try expectFile(from, "a.ORF.bz", "edit a");
    try gone(t.tmp.dir, "a.ORF");
    try gone(t.tmp.dir, "a.ORF.bz");
}

test "a sidecar left in the folder by another photo is never taken over" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "from");
    try d.createDirPath(io, "to");
    try write(d, "from/a.ORF", "raw a");
    try write(d, "to/a.ORF.bz", "someone's edit");
    const from = try d.realPathFileAlloc(io, "from/a.ORF", gpa);
    defer gpa.free(from);
    const to = try d.realPathFileAlloc(io, "to", gpa);
    defer gpa.free(to);
    for ([_]files.Mode{ .copy, .move }) |m| try testing.expectEqual(files.Outcome.exists, try files.transfer(io, from, to, m));
    try gone(d, "to/a.ORF");
    try expectFile(d, "from/a.ORF", "raw a");
}

test "trashed through a linked folder: the trash is at the top of the photo's own disk" {
    var t = try TwoDisks.init() orelse return error.SkipZigTest;
    defer t.deinit();
    // The folder is on the other disk, reached by a link in this one.
    var other = try std.Io.Dir.openDirAbsolute(io, t.from, .{});
    defer other.close(io);
    try other.createDirPath(io, "foto");
    try write(other, "foto/a.ORF", "raw a");
    const target = try std.fs.path.join(gpa, &.{ t.from, "foto" });
    defer gpa.free(target);
    try t.tmp.dir.symLink(io, target, "foto", .{ .is_directory = true });
    const a = try std.fs.path.join(gpa, &.{ t.to, "foto", "a.ORF" });
    defer gpa.free(a);
    // The other disk taken as the home trash's: found from the real folder.
    const home = try std.fs.path.join(gpa, &.{ t.from, "share", "Trash" });
    defer gpa.free(home);
    try files.toTrash(gpa, io, .{ .home = home, .uid = files.userId() }, a, .{ .year = 2026, .month = 12, .day = 23, .hour = 1, .minute = 2, .second = 3 });
    const info = try std.fmt.allocPrint(gpa, "[Trash Info]\nPath={s}/a.ORF\nDeletionDate=2026-12-23T01:02:03\n", .{target});
    defer gpa.free(info);
    try expectFile(other, "share/Trash/info/a.ORF.trashinfo", info);
}

test "folders: made, renamed, never over what is there" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    try files.makeFolder(io, root, "Città 2026");
    try write(d, "Città 2026/a.ORF", "raw");
    try testing.expectError(error.PathAlreadyExists, files.makeFolder(io, root, "Città 2026"));
    for ([_][]const u8{ "", ".x", "a/b", "../x" }) |n| try testing.expectError(error.InvalidName, files.makeFolder(io, root, n));
    try files.makeFolder(io, root, "Alpi");
    try testing.expectError(error.PathAlreadyExists, files.renameFolder(io, root, "Città 2026", "Alpi"));
    try write(d, "file", "in the way");
    try testing.expectError(error.PathAlreadyExists, files.renameFolder(io, root, "Città 2026", "file"));
    try files.renameFolder(io, root, "Città 2026", "Milano");
    try expectFile(d, "Milano/a.ORF", "raw");
    try gone(d, "Città 2026");
    try testing.expectError(error.FileNotFound, files.renameFolder(io, root, "none", "some"));
}

test "a folder counted, then to the trash whole; a file beside it of its sidecar's name stays" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "Foto/uscita/jpg");
    try write(d, "Foto/uscita/a.ORF", "raw");
    try write(d, "Foto/uscita/a.ORF.bz", "edit");
    try write(d, "Foto/uscita/jpg/a.jpg", "jpeg");
    try write(d, "Foto/uscita/.hidden", "x");
    try write(d, "Foto/uscita.bz", "not its sidecar");
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const path = try std.fs.path.join(gpa, &.{ root, "Foto", "uscita" });
    defer gpa.free(path);
    const n = try files.countInside(gpa, io, path, 100);
    try testing.expectEqual(files.Inside{ .photos = 2, .others = 1, .folders = 1 }, n);
    try testing.expect((try files.countInside(gpa, io, path, 2)).more);
    const jpg = try std.fs.path.join(gpa, &.{ path, "none" });
    defer gpa.free(jpg);
    // One that cannot be read is not said empty.
    try testing.expect(!(try files.countInside(gpa, io, jpg, 100)).empty());

    const home = try std.fs.path.join(gpa, &.{ root, "Trash" });
    defer gpa.free(home);
    try files.folderToTrash(gpa, io, .{ .home = home, .uid = files.userId() }, path, .{ .year = 2026, .month = 12, .day = 25, .hour = 9, .minute = 0, .second = 0 });
    try gone(d, "Foto/uscita");
    try expectFile(d, "Trash/files/uscita/a.ORF", "raw");
    try expectFile(d, "Trash/files/uscita/a.ORF.bz", "edit");
    try expectFile(d, "Trash/files/uscita/jpg/a.jpg", "jpeg");
    try d.access(io, "Trash/info/uscita.trashinfo", .{});
    try expectFile(d, "Foto/uscita.bz", "not its sidecar");
}
