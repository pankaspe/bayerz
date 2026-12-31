const std = @import("std");
const core = @import("bz_core");
const describe = @import("bz_describe");
const Index = @import("../Index.zig");
const scan = @import("../scan.zig");
const testing = std.testing;
const io = testing.io;
const gpa = testing.allocator;

test "RAW photos by their extension, any case" {
    for ([_][]const u8{ "a.ORF", "b.orf", "c.Dng", "x.y.dng", "P1000077.RW2", "_C090009.ORI" }) |n| try testing.expect(scan.isRaw(n));
    for ([_][]const u8{ "a.jpg", "orf", "a.orf.xmp", "a.rw2.bz", "a.3fr", "" }) |n| try testing.expect(!scan.isRaw(n));
}

test "pictures listed beside the RAWs, never taken for one" {
    for ([_][]const u8{ "a.jpg", "b.JPG", "c.Jpeg", "d.png", "e.WebP", "f.tif", "g.TIFF" }) |n| try testing.expect(scan.isPicture(n) and scan.isPhoto(n) and !scan.isRaw(n));
    for ([_][]const u8{ "a.orf", "a.jpg.bz", "jpg", "a.gif", "" }) |n| try testing.expect(!scan.isPicture(n));
    try testing.expect(scan.isPhoto("a.orf"));
}

fn write(d: std.Io.Dir, name: []const u8, bytes: []const u8) !void {
    var f = try d.createFile(io, name, .{});
    defer f.close(io);
    try f.writeStreamingAll(io, bytes);
}

test "a place listed: photos in every folder, hidden ones and linked folders left out" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "2025/Alpi");
    try d.createDirPath(io, ".cache");
    try d.createDirPath(io, "vuota");
    try write(d, "a.ORF", "one");
    try write(d, "2025/Alpi/b.rw2", "two!");
    try write(d, "2025/Alpi/b.jpg", "jpeg");
    try write(d, ".cache/c.orf", "hidden");
    try d.symLink(io, "2025", "loop", .{ .is_directory = true });
    try d.symLink(io, "a.ORF", "linked.orf", .{});
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);

    var l = try scan.list(gpa, io, root);
    defer l.deinit();
    try testing.expect(!l.incomplete);
    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(gpa);
    for (l.files.items) |f| try names.append(gpa, f.path);
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lt);
    try testing.expectEqual(@as(usize, 4), names.items.len);
    try testing.expectEqualStrings("2025/Alpi/b.jpg", names.items[0]);
    try testing.expectEqualStrings("2025/Alpi/b.rw2", names.items[1]);
    try testing.expectEqualStrings("a.ORF", names.items[2]);
    try testing.expectEqualStrings("linked.orf", names.items[3]);
    for (l.files.items) |f| if (std.mem.eql(u8, f.path, "2025/Alpi/b.rw2")) try testing.expectEqual(@as(u64, 4), f.size);
    try testing.expectEqualStrings("", l.folders.items[0]);
    try testing.expectEqual(@as(usize, 4), l.folders.items.len); // "", 2025, vuota, 2025/Alpi

    // A place that is not there: incomplete, nothing listed.
    var none = try scan.list(gpa, io, "/no/such/place/anywhere");
    defer none.deinit();
    try testing.expect(none.incomplete);
    try testing.expectEqual(@as(usize, 0), none.files.items.len);
}

const summary =
    \\{"camera":{"make":"OM Digital Solutions","model":"OM-1","serial_number":"BHX01"},
    \\ "lens":{"model":"M.Zuiko 12-40mm F2.8 PRO"},
    \\ "capture":{"date_time_original":"2025:08:31 10:00:00","iso":200,
    \\   "focal_length_mm":{"numerator":12,"denominator":1},"f_number":{"numerator":28,"denominator":10},
    \\   "exposure_time_s":{"numerator":1,"denominator":250}},
    \\ "mode":{"stack":{"kind":"live_nd","stops":6}}}
;

test "a photo's sidecar seen at listing: its time, none without one" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try write(d, "a.ORF", "one");
    try write(d, "a.ORF.bz", ".{}");
    try write(d, "b.ORF", "two");
    try d.createDirPath(io, "c.ORF.bz");
    try write(d, "c.ORF", "three");
    try testing.expect(scan.sidecarTime(io, d, "a.ORF") != Index.no_sidecar);
    try testing.expect(scan.sidecarTime(io, d, "a.ORF") != Index.sidecar_unread);
    try testing.expectEqual(Index.no_sidecar, scan.sidecarTime(io, d, "b.ORF"));
    try testing.expectEqual(Index.no_sidecar, scan.sidecarTime(io, d, "c.ORF"));
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    var l = try scan.list(gpa, io, root);
    defer l.deinit();
    for (l.files.items) |f| try testing.expectEqual(std.mem.eql(u8, f.path, "a.ORF"), f.sidecar != Index.no_sidecar);
}

test "a record made of what the helper read" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const place = try x.addPlace("/p", null);
    var f = try describe.Facts.read(gpa, summary);
    defer f.deinit();
    const p = try scan.photoOf(&x, place, .{ .path = "a.ORF", .size = 3, .mtime = 4, .sidecar = 9 }, 5, .{ .sidecar = 9, .rating = 3, .edited = true }, &f);
    try testing.expectEqualStrings("OM Digital Solutions OM-1", x.string(p.camera));
    try testing.expectEqualStrings("OM-1", x.string(p.model));
    try testing.expectEqualStrings("BHX01", x.string(p.serial));
    try testing.expectEqualStrings("M.Zuiko 12-40mm F2.8 PRO", x.string(p.lens));
    try testing.expectEqual(@as(u32, 200), p.iso);
    try testing.expectEqual(@as(u32, 120), p.focal);
    try testing.expectEqual(@as(u16, 28), p.aperture);
    try testing.expectApproxEqRel(@as(f32, 0.004), p.exposure, 1e-6);
    try testing.expect(p.taken != Index.no_time);
    try testing.expectEqual(@as(?u8, 6), p.mode.stack.?.stops);
    try testing.expectEqual(@as(i64, 9), p.sidecar);
    try testing.expectEqual(@as(u8, 3), p.stars());
    try testing.expect(p.edited);
    const u = try scan.photoOf(&x, place, .{ .path = "b.ORF", .size = 3, .mtime = 4 }, 5, .{}, null);
    try testing.expect(u.unreadable);
    try testing.expectEqual(Index.no_sidecar, u.sidecar);
}

test "a scan reads only new and changed files, takes out those gone, counts the moved" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const place = try x.addPlace("/p", null);
    const other = try x.addPlace("/q", null);
    _ = try x.put(.{ .place = place, .path = "same.orf", .size = 1, .mtime = 1, .head = 1, .sidecar = Index.no_sidecar });
    _ = try x.put(.{ .place = place, .path = "rated.orf", .size = 5, .mtime = 5, .head = 5, .sidecar = 50, .rating = 2 });
    _ = try x.put(.{ .place = place, .path = "edited.orf", .size = 2, .mtime = 2, .head = 2 });
    _ = try x.put(.{ .place = place, .path = "old/moved.orf", .size = 3, .mtime = 3, .head = 3, .taken = 30 });
    _ = try x.put(.{ .place = other, .path = "elsewhere.orf", .size = 4, .mtime = 4, .head = 4 });

    var l: scan.Listing = .{ .arena = .init(gpa) };
    defer l.deinit();
    try l.files.append(gpa, .{ .path = "same.orf", .size = 1, .mtime = 1 });
    try l.files.append(gpa, .{ .path = "rated.orf", .size = 5, .mtime = 5, .sidecar = 51 });
    try l.files.append(gpa, .{ .path = "edited.orf", .size = 2, .mtime = 22 });
    try l.files.append(gpa, .{ .path = "new/moved.orf", .size = 3, .mtime = 33 });

    var p = try scan.plan(gpa, &x, place, &l);
    defer p.deinit(gpa);
    try testing.expectEqual(@as(usize, 2), p.read.len);
    try testing.expectEqualStrings("edited.orf", p.read[0].path);
    try testing.expectEqualStrings("new/moved.orf", p.read[1].path);
    try testing.expectEqualSlices(bool, &.{ false, false, false, true, false }, p.gone);
    // The sidecar alone changed: only it is read again.
    try testing.expectEqual(@as(usize, 1), p.marks.len);
    try testing.expectEqualStrings("rated.orf", p.marks[0].path);
    try scan.recordMarks(&x, place, p.marks, &.{.{ .sidecar = 51, .rating = Index.rating_rejected }});
    try testing.expect(x.photos.items[x.find(place, "rated.orf").?].rejected());

    const read = [_]Index.Photo{
        .{ .place = place, .path = "edited.orf", .size = 2, .mtime = 22, .head = 2 },
        .{ .place = place, .path = "new/moved.orf", .size = 3, .mtime = 33, .head = 3, .taken = 30 },
    };
    const o = try scan.apply(&x, &read, p.gone);
    try testing.expectEqual(scan.Outcome{ .added = 1, .changed = 1, .removed = 1, .moved = 1 }, o);
    try testing.expectEqual(@as(usize, 5), x.photos.items.len);
    try testing.expect(x.find(place, "old/moved.orf") == null);
    try testing.expectEqual(@as(i64, 22), x.photos.items[x.find(place, "edited.orf").?].mtime);
    try testing.expect(x.find(other, "elsewhere.orf") != null);

    // An incomplete listing takes nothing out.
    var half: scan.Listing = .{ .arena = .init(gpa), .incomplete = true };
    defer half.deinit();
    var q = try scan.plan(gpa, &x, place, &half);
    defer q.deinit(gpa);
    for (q.gone) |g| try testing.expect(!g);
}

test "a folder that cannot be read keeps its own photos, the others gone are taken out" {
    if (@import("builtin").os.tag != .linux or core.testing.isRoot()) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "lost+found");
    try d.createDirPath(io, "z");
    try write(d, "z/here.ORF", "one");
    try d.setFilePermissions(io, "lost+found", core.permissions(0), .{});
    defer d.setFilePermissions(io, "lost+found", core.permissions(0o700), .{}) catch {};
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    var l = try scan.list(gpa, io, root);
    defer l.deinit();
    try testing.expect(!l.incomplete);
    try testing.expectEqual(@as(usize, 1), l.unread.items.len);

    var x: Index = try .init(gpa);
    defer x.deinit();
    const place = try x.addPlace("/p", null);
    _ = try x.put(.{ .place = place, .path = "z/gone.ORF", .size = 1, .mtime = 1, .head = 1 });
    _ = try x.put(.{ .place = place, .path = "lost+found/kept.ORF", .size = 1, .mtime = 1, .head = 2 });
    _ = try x.put(.{ .place = place, .path = "z/here.ORF", .size = 3, .mtime = 1, .head = 3 });
    var p = try scan.plan(gpa, &x, place, &l);
    defer p.deinit(gpa);
    for (x.photos.items, p.gone) |q, g| try testing.expectEqual(std.mem.eql(u8, q.path, "z/gone.ORF"), g);
}
