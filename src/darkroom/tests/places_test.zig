const std = @import("std");
const core = @import("bz_core");
const testing = std.testing;
const io = testing.io;
const gpa = testing.allocator;
const Places = @import("../Places.zig");

fn write(d: std.Io.Dir, name: []const u8, bytes: []const u8) !void {
    var f = try d.createFile(io, name, .{});
    defer f.close(io);
    try f.writeStreamingAll(io, bytes);
}

/// Something changed in the place 0: where folders are not watched, it is asked to be read again.
fn changedOnDisk(ps: *Places) !void {
    if (ps.watch == null) try ps.rescan(0);
}

/// Steps until nothing is under way, or `until` holds.
fn settle(ps: *Places, until: ?*const fn (*Places) bool) !void {
    var tries: u32 = 0;
    while (tries < 4000) : (tries += 1) {
        _ = try ps.step();
        if (until) |f| {
            if (f(ps)) return;
        } else if (!ps.busy()) return;
        try std.Io.sleep(io, .fromMilliseconds(2), .awake);
    }
    return error.NeverSettled;
}

fn hasFour(ps: *Places) bool {
    return ps.index.photos.items.len == 4 and !ps.busy();
}

test "a place added is scanned, watched, saved, and read back" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "photos/2025/Alpi");
    try d.createDirPath(io, "data");
    try write(d, "photos/a.ORF", "not a raw file");
    try write(d, "photos/2025/b.orf", "nor this");
    try write(d, "photos/2025/Alpi/c.RW2", "nor this one");
    try write(d, "photos/2025/notes.txt", "left out");
    const base = try core.path.realIn(d, io, ".", gpa);
    defer gpa.free(base);
    const data = try core.path.join(gpa, &.{ base, "data" });
    defer gpa.free(data);
    const photos = try core.path.join(gpa, &.{ base, "photos" });
    defer gpa.free(photos);

    {
        var ps = try Places.init(gpa, io, data);
        defer ps.deinit();
        try ps.start(.in_process);
        defer ps.stop();
        const added = try ps.add(photos);
        try testing.expectEqual(@as(u16, 0), added.added);
        // Again, or a folder inside it: the same place.
        try testing.expectEqual(@as(u16, 0), (try ps.add(photos)).already);
        const inner = try core.path.join(gpa, &.{ photos, "2025" });
        defer gpa.free(inner);
        try testing.expectEqual(@as(u16, 0), (try ps.add(inner)).already);
        try testing.expect(ps.connected(0));
        try settle(&ps, null);
        try testing.expectEqual(@as(usize, 3), ps.index.photos.items.len);
        for (ps.index.photos.items) |p| try testing.expect(p.unreadable);
        try testing.expectEqual(@as(u32, 3), ps.last.?.outcome.added);

        // A file added while open: the watch sees it, only it is read. Written aside and moved
        // in, so it arrives whole (created then written, a slow scan could read it twice).
        try write(d, "d.dng", "new");
        try d.rename("d.dng", d, "photos/2025/Alpi/d.dng", io);
        try changedOnDisk(&ps);
        try settle(&ps, hasFour);
        try testing.expect(ps.index.find(0, "2025/Alpi/d.dng") != null);
        try testing.expectEqual(@as(u32, 1), ps.last.?.outcome.added);
        try testing.expectEqual(@as(u32, 0), ps.last.?.outcome.changed);
    }
    {
        // Read back from the data folder.
        var ps = try Places.init(gpa, io, data);
        defer ps.deinit();
        try testing.expect(ps.refused == null);
        try testing.expectEqual(@as(usize, 1), ps.index.places.items.len);
        try testing.expectEqual(@as(usize, 4), ps.index.photos.items.len);
        try ps.start(.in_process);
        defer ps.stop();
        try settle(&ps, null);
        // Nothing changed: nothing read again.
        try testing.expectEqual(@as(u32, 0), ps.last.?.outcome.added + ps.last.?.outcome.changed + ps.last.?.outcome.removed);
        try ps.remove(0);
        try testing.expectEqual(@as(usize, 0), ps.index.places.items.len);
        try testing.expectEqual(@as(usize, 0), ps.index.photos.items.len);
    }
    // The files are untouched.
    (try d.openFile(io, "photos/a.ORF", .{})).close(io);
}

test "a sidecar saved is one scan of its place" {
    const bz_edit = @import("bz_edit");
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, "a.ORF", "not a raw file");
    const base = try core.path.realIn(tmp.dir, io, ".", gpa);
    defer gpa.free(base);
    var ps = try Places.init(gpa, io, null);
    defer ps.deinit();
    try ps.start(.in_process);
    defer ps.stop();
    _ = try ps.add(base);
    try settle(&ps, null);
    if (ps.watch == null) return error.SkipZigTest;
    const before = ps.scans;
    try bz_edit.rating.write(gpa, io, tmp.dir, "a.ORF", .four);
    // Past the longest wait of the watch, whatever else would come has come.
    for (0..300) |_| {
        _ = try ps.step();
        try std.Io.sleep(io, .fromMilliseconds(3), .awake);
    }
    try testing.expectEqual(before + 1, ps.scans);
    try testing.expectEqual(@as(u8, 4), ps.index.photos.items[ps.index.find(0, "a.ORF").?].stars());
}

test "a damaged index file is set aside for a fresh one" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, "index.bzx", "BZIX garbage");
    const base = try core.path.realIn(tmp.dir, io, ".", gpa);
    defer gpa.free(base);
    var ps = try Places.init(gpa, io, base);
    defer ps.deinit();
    try testing.expect(ps.refused != null);
    try testing.expectEqual(@as(usize, 0), ps.index.places.items.len);
}

fn ratedRejected(ps: *Places) bool {
    const i = ps.index.find(0, "a.ORF") orelse return false;
    return ps.index.photos.items[i].rejected() and !ps.busy();
}

test "a photo's sidecar read with it: its rating and edit; a sidecar changed alone read again alone" {
    const bz_edit = @import("bz_edit");
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "photos");
    try write(d, "photos/a.ORF", "not a raw file");
    try write(d, "photos/b.ORF", "nor this");
    var pd = try d.openDir(io, "photos", .{});
    defer pd.close(io);
    try bz_edit.rating.write(gpa, io, pd, "a.ORF", .three);
    const base = try core.path.realIn(d, io, ".", gpa);
    defer gpa.free(base);
    const photos = try core.path.join(gpa, &.{ base, "photos" });
    defer gpa.free(photos);

    var ps = try Places.init(gpa, io, null);
    defer ps.deinit();
    try ps.start(.in_process);
    defer ps.stop();
    _ = try ps.add(photos);
    try settle(&ps, null);
    const a = ps.index.photos.items[ps.index.find(0, "a.ORF").?];
    try testing.expectEqual(@as(u8, 3), a.stars());
    try testing.expect(!a.edited);
    try testing.expect(a.sidecar != @import("bz_library").Index.no_sidecar);
    const b = ps.index.photos.items[ps.index.find(0, "b.ORF").?];
    try testing.expectEqual(@as(u8, 0), b.rating);
    try testing.expectEqual(@as(i64, @import("bz_library").Index.no_sidecar), b.sidecar);

    // Rejected: the watch sees the sidecar, only it is read (the photo not read again).
    try bz_edit.rating.write(gpa, io, pd, "a.ORF", .rejected);
    try changedOnDisk(&ps);
    try settle(&ps, ratedRejected);
    try testing.expectEqual(@as(u32, 0), ps.last.?.outcome.changed);
    try testing.expectEqual(@as(u32, 0), ps.last.?.outcome.added);
}

test "a sidecar's marks: none without one, nothing from one that cannot be read" {
    const library = @import("bz_library");
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try write(tmp.dir, "x.ORF", "raw");
    try write(tmp.dir, "x.ORF.bz", "not a sidecar at all");
    const base = try core.path.realIn(tmp.dir, io, ".", gpa);
    defer gpa.free(base);
    const none = Places.marksOf(gpa, io, base, .{ .path = "x.ORF", .size = 3, .mtime = 0 });
    try testing.expectEqual(library.Index.Marks{}, none);
    const bad = Places.marksOf(gpa, io, base, .{ .path = "x.ORF", .size = 3, .mtime = 0, .sidecar = 77 });
    try testing.expectEqual(@as(i64, 77), bad.sidecar);
    try testing.expectEqual(@as(u8, 0), bad.rating);
}

fn dirKnown(ps: *const Places, place: u16, name: []const u8) bool {
    if (place >= ps.dirs.items.len) return false;
    for (ps.dirs.items[place].list) |d| if (std.mem.eql(u8, d, name)) return true;
    return false;
}

test "folders with no photo are known; one renamed, and a place renamed or in one renamed, are followed" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "arch/photos/2025");
    try d.createDirPath(io, "arch/photos/vuota");
    try write(d, "arch/photos/2025/b.orf", "not a raw file");
    const base = try core.path.realIn(d, io, ".", gpa);
    defer gpa.free(base);
    const P = struct {
        fn of(b: []const u8, rest: []const u8) ![]const u8 {
            return core.path.join(gpa, &.{ b, rest });
        }
    };
    const photos = try P.of(base, "arch/photos");
    defer gpa.free(photos);
    var ps = try Places.init(gpa, io, null);
    defer ps.deinit();
    try ps.start(.in_process);
    defer ps.stop();
    _ = try ps.add(photos);
    try settle(&ps, null);
    try testing.expect(dirKnown(&ps, 0, "vuota") and dirKnown(&ps, 0, "2025"));

    // A folder inside: scanned again, its photo found by its new path.
    const from = try P.of(photos, "2025");
    defer gpa.free(from);
    const to = try P.of(photos, "duemila");
    defer gpa.free(to);
    try d.rename("arch/photos/2025", d, "arch/photos/duemila", io);
    try ps.folderRenamed(from, to);
    try settle(&ps, null);
    try testing.expect(ps.index.find(0, "duemila/b.orf") != null and ps.index.find(0, "2025/b.orf") == null);
    try testing.expect(dirKnown(&ps, 0, "duemila") and !dirKnown(&ps, 0, "2025"));

    // The folder holding the place: the place goes with it, its photos not read again.
    const arch = try P.of(base, "arch");
    defer gpa.free(arch);
    const archive = try P.of(base, "archivio");
    defer gpa.free(archive);
    try d.rename("arch", d, "archivio", io);
    try ps.folderRenamed(arch, archive);
    const now = try P.of(archive, "photos");
    defer gpa.free(now);
    try testing.expectEqualStrings(now, ps.index.places.items[0].root);
    try testing.expect(ps.connected(0));
    try settle(&ps, null);
    try testing.expect(ps.index.find(0, "duemila/b.orf") != null);
    try testing.expectEqual(@as(u32, 0), ps.last.?.outcome.added + ps.last.?.outcome.removed);
}
