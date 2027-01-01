const std = @import("std");
const core = @import("bz_core");
const darkroom = @import("../root.zig");
const Library = darkroom.Library;
const testing = std.testing;
const io = testing.io;

test "RAW photos by their extension, any case" {
    for ([_][]const u8{ "a.ORF", "b.orf", "c.Dng", "x.y.dng", "P1000077.RW2", "p.rw2", "_C090009.ORI" }) |n| try testing.expect(Library.isRaw(n));
    for ([_][]const u8{ "a.jpg", "orf", "a.orf.xmp", "a.orf.bayerz", "a.rw2.bz", "a.3fr", "" }) |n| try testing.expect(!Library.isRaw(n));
}

test "a folder listed: folders first, then photos, RAW or not, by name; in and out" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "b.ORF", "A.dng", "c.jpg", ".hidden.orf", "a.ORF.bayerz", "Z.orf" }) |n| (try d.createFile(io, n, .{})).close(io);
    try d.createDirPath(io, "trip/day 1");
    try d.createDirPath(io, "Alps");
    try d.createDirPath(io, ".cache");
    try d.symLink(io, "trip", "link", .{ .is_directory = true });
    try d.symLink(io, "b.ORF", "linked.orf", .{});
    const root = try core.path.realIn(d, io, ".", testing.allocator);
    defer testing.allocator.free(root);

    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open(root);
    try testing.expect(lib.failure == null);
    const want = [_]struct { []const u8, bool }{
        .{ "Alps", true },        .{ "link", true },   .{ "trip", true },
        .{ "A.dng", false },      .{ "b.ORF", false }, .{ "c.jpg", false },
        .{ "linked.orf", false }, .{ "Z.orf", false },
    };
    try testing.expectEqual(want.len, lib.entries.items.len);
    for (want, lib.entries.items) |x, e| {
        try testing.expectEqualStrings(x[0], e.name);
        try testing.expectEqual(x[1], e.folder);
    }

    // Into "trip", then up: "trip" is the one chosen.
    try lib.go(.{ .into = 2 });
    try testing.expect(std.mem.endsWith(u8, lib.folder, "/trip"));
    try testing.expectEqual(@as(usize, 1), lib.entries.items.len);
    try testing.expectEqualStrings("day 1", lib.entries.items[0].name);
    try lib.go(.up);
    try testing.expectEqualStrings(root, lib.folder);
    try testing.expectEqual(@as(?usize, 2), lib.selected);
    // Into a photo: nothing.
    try lib.go(.{ .into = 4 });
    try testing.expectEqualStrings(root, lib.folder);
}

test "a folder that cannot be read is listed empty, with why" {
    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open("/nonexistent/bayerz-library");
    try testing.expect(lib.failure != null);
    try testing.expectEqual(@as(usize, 0), lib.entries.items.len);
    try testing.expectEqualStrings("/nonexistent", lib.parent().?);
    try lib.open("/");
    try testing.expect(lib.parent() == null);
}

test "listing a folder fails cleanly when memory runs out" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_][]const u8{ "b.ORF", "A.dng" }) |n| (try tmp.dir.createFile(io, n, .{})).close(io);
    try tmp.dir.createDirPath(io, "sub");
    const root = try core.path.realIn(tmp.dir, io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const Run = struct {
        fn run(gpa: std.mem.Allocator, folder: []const u8) !void {
            var lib: Library = .init(gpa, io);
            defer lib.deinit();
            try lib.open(folder);
            try lib.go(.{ .into = 0 });
            try lib.go(.up);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{root});
}

test "the file dialog's thread starts with a GPU driver loaded (its TLS needs a full stack)" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const gpu = @import("bz_gpu");
    const dbus = @import("bz_platform").dbus;
    var ctx = gpu.Context.init(testing.allocator, .{ .validation = false }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return error.SkipZigTest,
        else => return e,
    };
    defer ctx.deinit();
    var s: dbus.address.Socket = .{ .abstract = false, .len = 0, .bytes = undefined };
    const p = "/nonexistent/bayerz-bus";
    @memcpy(s.bytes[0..p.len], p);
    s.len = p.len;
    const d = try dbus.Dialog.start(testing.allocator, s, .{ .title = "t" }, null);
    defer d.finish();
    while (!d.done.load(.acquire)) std.atomic.spinLoopHint();
    var o = (d.take().?) catch unreachable;
    defer o.deinit(testing.allocator);
    try testing.expectEqual(.no_portal, std.meta.activeTag(o));
}

test "an entry of no kind said is opened to see, as a link is" {
    try testing.expect(Library.kindOf(.unknown) == .look);
    try testing.expect(Library.kindOf(.sym_link) == .look);
    try testing.expect(Library.kindOf(.directory) == .folder);
    try testing.expect(Library.kindOf(.file) == .file);
    try testing.expect(Library.kindOf(.block_device) == .skip);
}

test "a folder of a place whose disk is gone, listed from the index; folders counted" {
    const Index = @import("bz_library").Index;
    var x: Index = try .init(testing.allocator);
    defer x.deinit();
    const p = try x.addPlace("/media/disk/foto", .{ .uuid = "ABCD-1234", .inside = "foto" });
    const other = try x.addPlace("/home/me/Pictures", null);
    for ([_][]const u8{ "2025/Alpi/a.ORF", "2025/Alpi/b.ORF", "2025/Liguria/c.RW2", "2025/top.dng", "root.orf", "2025/.hidden/x.orf" }) |path| {
        _ = try x.put(.{ .place = p, .path = path, .size = 1, .mtime = 1, .head = 1 });
    }
    _ = try x.put(.{ .place = other, .path = "2025/elsewhere.orf", .size = 1, .mtime = 1, .head = 1 });

    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.openFromIndex("/media/disk/foto/2025", &x, p, "2025");
    try testing.expect(lib.offline);
    const want = [_]struct { []const u8, bool, ?u32 }{
        .{ "Alpi", true, 2 }, .{ "Liguria", true, 1 }, .{ "top.dng", false, null },
    };
    try testing.expectEqual(want.len, lib.entries.items.len);
    for (want, lib.entries.items) |wnt, e| {
        try testing.expectEqualStrings(wnt[0], e.name);
        try testing.expectEqual(wnt[1], e.folder);
        try testing.expectEqual(wnt[2], e.count);
    }
    // The place's own folder: one folder, one photo.
    try lib.openFromIndex("/media/disk/foto", &x, p, "");
    try testing.expectEqual(@as(usize, 2), lib.entries.items.len);
    try testing.expectEqual(@as(?u32, 5), lib.entries.items[0].count);
    // Listed from the disk again: the flag goes.
    try lib.open("/");
    try testing.expect(!lib.offline);
}

/// A Library listing `n` photos in a temporary folder, the first `folders` of them folders.
fn listed(tmp: *testing.TmpDir, n: usize, folders: usize) !Library {
    for (0..n) |i| {
        var name: [16]u8 = undefined;
        if (i < folders) {
            try tmp.dir.createDirPath(io, try std.fmt.bufPrint(&name, "d{d:0>2}", .{i}));
        } else (try tmp.dir.createFile(io, try std.fmt.bufPrint(&name, "p{d:0>2}.orf", .{i}), .{})).close(io);
    }
    const root = try core.path.realIn(tmp.dir, io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var lib: Library = .init(testing.allocator, io);
    errdefer lib.deinit();
    try lib.open(root);
    try testing.expectEqual(n, lib.entries.items.len);
    return lib;
}

fn expectPicked(lib: *const Library, want: []const usize) !void {
    for (0..lib.entries.items.len) |i| try testing.expectEqual(std.mem.indexOfScalar(usize, want, i) != null, lib.isPicked(i));
}

test "picking as a file manager: one, Ctrl toggles, Shift a range from the anchor, all, none" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var lib = try listed(&tmp, 10, 2);
    defer lib.deinit();
    try expectPicked(&lib, &.{});

    lib.choose(3);
    try expectPicked(&lib, &.{3});
    lib.toggle(5);
    try expectPicked(&lib, &.{ 3, 5 });
    try testing.expectEqual(Library.Picked{ .photos = 2, .folders = 0 }, lib.pickedCount());
    // Shift: from the last clicked (5) to 8, the others let go.
    lib.extend(8, false);
    try expectPicked(&lib, &.{ 5, 6, 7, 8 });
    try testing.expectEqual(@as(?usize, 8), lib.selected);
    // Shift again: still from 5, now backwards.
    lib.extend(1, false);
    try expectPicked(&lib, &.{ 1, 2, 3, 4, 5 });
    try testing.expectEqual(Library.Picked{ .photos = 4, .folders = 1 }, lib.pickedCount());
    // Ctrl+Shift adds a range to what is picked.
    lib.toggle(9);
    lib.extend(8, true);
    try expectPicked(&lib, &.{ 1, 2, 3, 4, 5, 8, 9 });
    // Ctrl toggles one off; the keys move alone with Ctrl.
    lib.toggle(3);
    try expectPicked(&lib, &.{ 1, 2, 4, 5, 8, 9 });
    lib.moveTo(0);
    try testing.expectEqual(@as(?usize, 0), lib.selected);
    try expectPicked(&lib, &.{ 1, 2, 4, 5, 8, 9 });

    lib.pickAll();
    try testing.expectEqual(Library.Picked{ .photos = 8, .folders = 2 }, lib.pickedCount());
    lib.clearPicks();
    try expectPicked(&lib, &.{});
    try testing.expectEqual(@as(?usize, 0), lib.selected);
    // Out of the list: nothing.
    lib.choose(10);
    lib.toggle(99);
    lib.extend(10, false);
    try expectPicked(&lib, &.{});
}

test "picking: Shift with nothing chosen picks only the one reached; a new listing picks none" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var lib = try listed(&tmp, 4, 0);
    defer lib.deinit();
    lib.extend(2, false);
    try expectPicked(&lib, &.{2});
    lib.pickAll();
    const root = try testing.allocator.dupe(u8, lib.folder);
    defer testing.allocator.free(root);
    try lib.open(root);
    try expectPicked(&lib, &.{});
    try testing.expectEqual(@as(?usize, null), lib.anchor);
}

test "a rectangle: alone it starts afresh, with Ctrl it adds to what was picked" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var lib = try listed(&tmp, 6, 0);
    defer lib.deinit();
    lib.choose(0);
    lib.bandBegin(false);
    try expectPicked(&lib, &.{});
    lib.bandReset();
    lib.bandPick(2);
    lib.bandPick(3);
    try expectPicked(&lib, &.{ 2, 3 });
    try testing.expectEqual(@as(?usize, 3), lib.selected);
    // The rectangle shrinks: what it left is let go.
    lib.bandReset();
    lib.bandPick(2);
    try expectPicked(&lib, &.{2});

    lib.bandBegin(true);
    lib.bandReset();
    lib.bandPick(5);
    try expectPicked(&lib, &.{ 2, 5 });
}

test "listed again after files went: the picks and the chosen kept by name" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "a.ORF", "b.ORF", "c.ORF", "d.ORF" }) |n| (try d.createFile(io, n, .{})).close(io);
    try d.createDirPath(io, "sub");
    const root = try core.path.realIn(d, io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open(root);
    // sub, a, b, c, d: b and d picked, c chosen.
    lib.choose(2);
    lib.toggle(4);
    lib.moveTo(3);

    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const picked = try lib.pickedPhotos(arena.allocator());
    try testing.expectEqual(@as(usize, 2), picked.len);
    try testing.expect(std.mem.endsWith(u8, picked[0], "/b.ORF"));
    try testing.expect(std.mem.endsWith(u8, picked[1], "/d.ORF"));

    try d.deleteFile(io, "b.ORF");
    try lib.relist(null);
    try testing.expectEqual(@as(usize, 4), lib.entries.items.len);
    try testing.expectEqualStrings("c.ORF", lib.entries.items[lib.selected.?].name);
    try testing.expect(lib.isPicked(3));
    try testing.expectEqual(@as(usize, 1), lib.picked.count());

    // The chosen one gone: the one now at its place.
    try d.deleteFile(io, "c.ORF");
    try lib.relist(null);
    try testing.expectEqualStrings("d.ORF", lib.entries.items[lib.selected.?].name);

    // Renamed: chosen alone under its new name.
    try d.rename("a.ORF", d, "z.ORF", io);
    try lib.relist("z.ORF");
    try testing.expectEqualStrings("z.ORF", lib.entries.items[lib.selected.?].name);
    try testing.expectEqual(@as(usize, 1), lib.picked.count());

    // Nothing picked is nothing, the chosen photo too; a folder is never a photo.
    lib.clearPicks();
    try testing.expectEqual(@as(usize, 0), (try lib.pickedPhotos(arena.allocator())).len);
    lib.choose(0);
    try testing.expectEqual(@as(usize, 0), (try lib.pickedPhotos(arena.allocator())).len);
}

test "the timeline: every place's photos by path, in outings; picks kept by path; the same listing changes nothing" {
    const gpa = std.testing.allocator;
    const timeline = @import("bz_library").timeline;
    const Index = @import("bz_library").Index;
    var x: Index = try .init(gpa);
    defer x.deinit();
    const a = try x.addPlace("/data", null);
    const b = try x.addPlace("/card", null);
    const day = 20_000 * std.time.s_per_day;
    _ = try x.put(.{ .place = a, .path = "Alpi/1.ORF", .size = 1, .mtime = 0, .head = 0, .taken = day });
    _ = try x.put(.{ .place = b, .path = "DCIM/2.ORF", .size = 1, .mtime = 0, .head = 0, .taken = day + 60 });
    _ = try x.put(.{ .place = a, .path = "Sera/3.ORF", .size = 1, .mtime = 0, .head = 0, .taken = day + 9 * 3600 });
    var lib: Library = .init(gpa, io);
    defer lib.deinit();
    var t = try timeline.build(gpa, &x);
    defer t.deinit(gpa);
    // The card's disk is mounted elsewhere now, and not the data's.
    try lib.showTimeline(&x, t, &.{ "/data", "/media/card" }, &.{ false, true });
    try std.testing.expect(lib.timeline);
    try std.testing.expectEqual(@as(usize, 3), lib.entries.items.len);
    try std.testing.expectEqualStrings("/data/Sera/3.ORF", lib.entries.items[0].name);
    try std.testing.expectEqualStrings("/media/card/DCIM/2.ORF", try lib.pathOf(gpa, 2));
    try std.testing.expectEqualStrings("2.ORF", lib.shownName(lib.entries.items[2]));
    try std.testing.expectEqual(@as(usize, 2), lib.sections.items.len);
    try std.testing.expectEqualStrings("/data/Sera", lib.sections.items[0].folder);
    try std.testing.expect(!lib.sections.items[0].connected);
    try std.testing.expectEqual(@as(?usize, 1), lib.sectionOf(2));
    try std.testing.expectEqual(@as(?usize, 0), lib.sectionOf(0));
    try std.testing.expectEqual(@as(?usize, null), lib.sectionOf(3));
    try std.testing.expectEqual(@as(?[]const u8, null), lib.parent());
    lib.choose(2);
    lib.toggle(1);
    const listing = lib.listing;
    try lib.showTimeline(&x, t, &.{ "/data", "/media/card" }, &.{ false, true });
    try std.testing.expectEqual(listing, lib.listing);
    // A photo comes in before them: the picks follow their paths.
    _ = try x.put(.{ .place = a, .path = "Sera/4.ORF", .size = 1, .mtime = 0, .head = 0, .taken = day + 10 * 3600 });
    var t2 = try timeline.build(gpa, &x);
    defer t2.deinit(gpa);
    try lib.showTimeline(&x, t2, &.{ "/data", "/media/card" }, &.{ false, true });
    try std.testing.expect(lib.listing != listing);
    try std.testing.expect(lib.isPicked(2) and lib.isPicked(3) and !lib.isPicked(0) and !lib.isPicked(1));
    try std.testing.expectEqual(@as(?usize, 2), lib.selected);
    const paths = try lib.pickedPhotos(gpa);
    defer gpa.free(paths);
    try std.testing.expectEqual(@as(usize, 2), paths.len);
    try std.testing.expectEqualStrings("/data/Alpi/1.ORF", paths[0]);
    // A folder opened leaves the timeline.
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try core.path.realIn(tmp.dir, io, ".", gpa);
    defer gpa.free(root);
    try lib.open(root);
    try std.testing.expect(!lib.timeline);
    try std.testing.expectEqual(@as(usize, 0), lib.sections.items.len);
}

test "narrowed by a filter: folders stay, picks and the chosen kept by name, the nearest chosen when it goes" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "a.ORF", "b.ORF", "c.ORF", "d.ORF" }) |n| (try d.createFile(io, n, .{})).close(io);
    try d.createDirPath(io, "sub");
    const root = try core.path.realIn(d, io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open(root);
    try testing.expectEqual(@as(usize, 5), lib.full.items.len);
    lib.choose(2); // b
    lib.toggle(4); // d
    const listing = lib.listing;
    // sub, a, b, c, d: b and c go (a folder always stays).
    try lib.narrow(&.{ false, true, false, false, true });
    try testing.expect(lib.narrowed);
    try testing.expect(lib.listing != listing);
    try testing.expectEqual(@as(usize, 3), lib.entries.items.len);
    try testing.expectEqualStrings("sub", lib.entries.items[0].name);
    try testing.expectEqualStrings("d.ORF", lib.entries.items[2].name);
    try testing.expect(lib.isPicked(2) and !lib.isPicked(1));
    // b went: the keys at the entry now where it was (d).
    try testing.expectEqual(@as(?usize, 2), lib.selected);
    // The same again changes nothing.
    const again = lib.listing;
    try lib.narrow(&.{ false, true, false, false, true });
    try testing.expectEqual(again, lib.listing);
    // Everything back.
    try lib.narrow(null);
    try testing.expect(!lib.narrowed);
    try testing.expectEqual(@as(usize, 5), lib.entries.items.len);
    try testing.expect(lib.isPicked(4));
    try testing.expectEqualStrings("d.ORF", lib.entries.items[lib.selected.?].name);
}

test "the timeline narrowed: outings without a photo left go, the rest renumbered" {
    const gpa = std.testing.allocator;
    const timeline = @import("bz_library").timeline;
    const Index = @import("bz_library").Index;
    var x: Index = try .init(gpa);
    defer x.deinit();
    const a = try x.addPlace("/data", null);
    const day = 20_000 * std.time.s_per_day;
    _ = try x.put(.{ .place = a, .path = "1.ORF", .size = 1, .mtime = 0, .head = 0, .taken = day });
    _ = try x.put(.{ .place = a, .path = "2.ORF", .size = 1, .mtime = 0, .head = 0, .taken = day + 60 });
    _ = try x.put(.{ .place = a, .path = "3.ORF", .size = 1, .mtime = 0, .head = 0, .taken = day + 9 * 3600 });
    var lib: Library = .init(gpa, io);
    defer lib.deinit();
    var t = try timeline.build(gpa, &x);
    defer t.deinit(gpa);
    try lib.showTimeline(&x, t, &.{"/data"}, &.{true});
    // Newest outing first (3 alone), photos inside oldest first (1, 2).
    try testing.expectEqual(@as(usize, 2), lib.sections.items.len);
    try lib.narrow(&.{ false, true, false });
    try testing.expectEqual(@as(usize, 1), lib.entries.items.len);
    try testing.expectEqualStrings("/data/1.ORF", lib.entries.items[0].name);
    try testing.expectEqual(@as(usize, 1), lib.sections.items.len);
    try testing.expectEqual(@as(usize, 0), lib.sections.items[0].first);
    try testing.expectEqual(@as(usize, 1), lib.sections.items[0].count);
    try lib.narrow(null);
    try testing.expectEqual(@as(usize, 2), lib.sections.items.len);
    try testing.expectEqual(@as(usize, 2), lib.sections.items[1].count);
}

test "series shown as stacks: closed by their most starred frame, opened in place, filtered" {
    const modes = @import("bz_raw").modes;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "a.ORF", "b.ORF", "c.ORF", "d.ORF", "e.ORF", "f.ORF" }) |n| (try d.createFile(io, n, .{})).close(io);
    const root = try core.path.realIn(d, io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open(root);

    const t0: i64 = 1_700_000_000;
    const bracket = struct {
        fn of(n: u32) modes.Series {
            return .{ .kind = .bracket, .shot = n, .of = 3 };
        }
    }.of;
    const shots = [_]modes.Shot{
        .{ .series = null, .camera = "1", .time = t0 },
        .{ .series = bracket(1), .camera = "1", .time = t0 + 30 },
        .{ .series = bracket(2), .camera = "1", .time = t0 + 31 },
        .{ .series = bracket(3), .camera = "1", .time = t0 + 32 },
        .{ .series = .{ .kind = .burst }, .camera = "1", .time = t0 + 90 },
        .{ .series = .{ .kind = .burst }, .camera = "1", .time = t0 + 90 },
    };
    try lib.setSeries(&shots, &.{ 0, 0, 3, 1, 0, 0 });
    try lib.narrow(null);
    // a, the bracket by c (3 stars), the burst by e.
    try testing.expectEqual(@as(usize, 3), lib.entries.items.len);
    try testing.expect(!lib.narrowed);
    try testing.expectEqualStrings("c.ORF", lib.entries.items[1].name);
    try testing.expect(lib.entries.items[1].stack.closed());
    try testing.expectEqual(@as(u32, 3), lib.entries.items[1].stack.count);
    try testing.expectEqualStrings("e.ORF", lib.entries.items[2].name);
    try testing.expectEqual(@as(u32, 2), lib.entries.items[2].stack.count);
    try testing.expect(!lib.entries.items[0].stack.closed());
    try testing.expectEqual(@as(usize, 6), lib.photosShown());

    // The cover picked: its frames opened, copied, deleted.
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    lib.choose(1);
    const frames = try lib.pickedFrames(arena.allocator());
    try testing.expectEqual(@as(usize, 3), frames.len);
    try testing.expect(std.mem.endsWith(u8, frames[0], "/b.ORF") and std.mem.endsWith(u8, frames[2], "/d.ORF"));
    try testing.expectEqual(@as(usize, 1), (try lib.pickedPhotos(arena.allocator())).len);

    // Opened: its frames in place, numbered; the chosen cover stays chosen.
    try testing.expect(try lib.toggleSeries(1));
    try lib.narrow(null);
    try testing.expectEqual(@as(usize, 5), lib.entries.items.len);
    for (lib.entries.items[1..4], 0..) |e, k| {
        try testing.expect(e.stack.opened());
        try testing.expectEqual(@as(u32, @intCast(k)), e.stack.at);
    }
    try testing.expectEqualStrings("c.ORF", lib.entries.items[lib.selected.?].name);
    // A frame chosen, the series closed: the cover is chosen and picked.
    lib.choose(3);
    try testing.expect(try lib.toggleSeries(3));
    try lib.narrow(null);
    try testing.expectEqual(@as(usize, 3), lib.entries.items.len);
    try testing.expectEqual(@as(?usize, 1), lib.selected);
    try testing.expect(lib.isPicked(1));

    // A filter letting one frame of each through: no stacks left.
    try lib.narrow(&.{ true, false, false, true, false, true });
    try testing.expect(lib.narrowed);
    try testing.expectEqual(@as(usize, 3), lib.entries.items.len);
    for (lib.entries.items) |e| try testing.expectEqual(@as(u32, 0), e.stack.count);
    // Two of the bracket: a stack of two.
    try lib.narrow(&.{ false, true, true, false, false, false });
    try testing.expectEqual(@as(usize, 1), lib.entries.items.len);
    try testing.expectEqual(@as(u32, 2), lib.entries.items[0].stack.count);
    try testing.expectEqual(@as(usize, 2), lib.photosShown());
}

test "series: a photo in none is never stacked, nor is one alone" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "a.ORF", "b.ORF" }) |n| (try d.createFile(io, n, .{})).close(io);
    try d.createDirPath(io, "sub");
    const root = try core.path.realIn(d, io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open(root);
    // A burst's first frame then a bracket's: two series of one frame each.
    try lib.setSeries(&.{ .{ .series = null }, .{ .series = .{ .kind = .burst } }, .{ .series = .{ .kind = .bracket, .shot = 1, .of = 3 } } }, &.{ 0, 0, 0 });
    try lib.narrow(null);
    try testing.expectEqual(@as(usize, 3), lib.entries.items.len);
    for (lib.full.items) |e| try testing.expect(e.series == null);
    try testing.expect(!try lib.toggleSeries(1));
}

test "RAW files of formats not read yet are listed and counted, never shown, rated or exported" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_][]const u8{ "a.IIQ", "b.iiq", "c.3Fr", "d.ORF", "e.jpg", "f.iiq.bz" }) |n| (try tmp.dir.createFile(io, n, .{})).close(io);
    try tmp.dir.createDirPath(io, "sub");
    const root = try core.path.realIn(tmp.dir, io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open(root);
    // The folder, a.IIQ, b.iiq, c.3Fr, d.ORF, e.jpg.
    try testing.expectEqual(@as(usize, 6), lib.entries.items.len);
    try testing.expectEqual(@as(usize, 5), lib.photosShown());
    try testing.expectEqual(@as(u32, 3), lib.unread.total());
    for (lib.entries.items, [_]bool{ false, false, false, false, true, true }) |e, shows| try testing.expectEqual(shows, e.shows());
    // Every one is opened or moved; those read are rated, the RAW alone is exported.
    lib.pickAll();
    const n = lib.pickedCount();
    try testing.expectEqual(@as(usize, 5), n.photos);
    try testing.expectEqual(@as(usize, 2), n.readable());
    try testing.expectEqual(@as(usize, 1), n.exportable());
    const paths = try lib.pickedFrames(arena.allocator());
    try testing.expectEqual(@as(usize, 5), paths.len);
    try testing.expectEqual(@as(usize, 2), (try Library.readable(arena.allocator(), paths)).len);
    const developed = try Library.developed(arena.allocator(), paths);
    try testing.expectEqual(@as(usize, 1), developed.len);
    try testing.expect(std.mem.endsWith(u8, developed[0], "/d.ORF"));
    try testing.expectEqualStrings("1 3FR, 2 IIQ", try lib.unread.words(arena.allocator()));
    // Another folder: its own.
    try lib.go(.{ .into = 0 });
    try testing.expectEqual(@as(u32, 0), lib.unread.total());
}

test "a RAW and its JPEG shown as one photo, in a folder and inside a series; a filter lets both through" {
    const modes = @import("bz_raw").modes;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "a.JPG", "a.ORF", "b.JPG", "b.ORF", "c.JPG", "c.ORF", "d.JPG" }) |n| (try d.createFile(io, n, .{})).close(io);
    try d.createDirPath(io, "sub");
    const root = try core.path.realIn(d, io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open(root);
    // c's two files were taken at different times: two photos.
    try lib.setPairs(&.{ null, 10, 10, 10, 10, 10, 5000, 10 });
    try lib.narrow(null);
    try testing.expectEqual(@as(usize, 6), lib.photosShown() + 1);
    try testing.expectEqual(@as(usize, 5), lib.photosListed());
    try testing.expect(!lib.narrowed);
    try testing.expectEqualStrings("a.ORF", lib.entries.items[1].name);
    try testing.expectEqualStrings("a.JPG", lib.jpegName(lib.entries.items[1]).?);
    try testing.expect(lib.jpegName(lib.entries.items[3]) == null);

    // Paired all: a, b, c a burst whose frames the JPEGs lie between; d alone.
    try lib.setPairs(&@as([8]?i64, @splat(10)));
    var shots: [8]modes.Shot = @splat(.{ .series = null });
    for ([_]usize{ 2, 4, 6 }) |i| shots[i] = .{ .series = .{ .kind = .burst }, .camera = "1", .time = 100 };
    try lib.setSeries(&shots, &@as([8]u8, @splat(0)));
    try lib.narrow(null);
    try testing.expectEqual(@as(usize, 3), lib.entries.items.len);
    try testing.expectEqual(@as(u32, 3), lib.entries.items[1].stack.count);
    try testing.expectEqualStrings("d.JPG", lib.entries.items[2].name);
    try testing.expectEqual(@as(usize, 4), lib.photosShown());
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    lib.choose(1);
    const frames = try lib.pickedFrames(arena.allocator());
    try testing.expectEqual(@as(usize, 3), frames.len);
    for (frames) |f| try testing.expect(std.mem.endsWith(u8, f, ".ORF"));
    try testing.expect(try lib.toggleSeries(1));
    try lib.narrow(null);
    try testing.expectEqual(@as(usize, 5), lib.entries.items.len);

    // The filter's word on a JPEG that follows is not asked.
    try lib.narrow(&.{ true, false, true, false, false, false, false, false });
    try testing.expectEqual(@as(usize, 2), lib.entries.items.len);
    try testing.expectEqualStrings("a.ORF", lib.entries.items[1].name);
}
