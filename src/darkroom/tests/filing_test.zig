const std = @import("std");
const core = @import("bz_core");
const filing = @import("../filing.zig");
const testing = std.testing;
const io = testing.io;
const gpa = testing.allocator;

fn write(d: std.Io.Dir, name: []const u8, bytes: []const u8) !void {
    var f = try d.createFile(io, name, .{});
    defer f.close(io);
    try f.writeStreamingAll(io, bytes);
}

const date: @import("bz_library").files.Date = .{ .year = 2026, .month = 12, .day = 19, .hour = 9, .minute = 30, .second = 0 };

test "photos copied to a folder: done, already there, failed, counted" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "from");
    try d.createDirPath(io, "to");
    try write(d, "from/a.ORF", "a");
    try write(d, "from/a.ORF.bz", "edit");
    try write(d, "from/b.ORF", "b");
    try write(d, "to/b.ORF", "other b");
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const paths = [_][]const u8{
        try std.fs.path.join(a, &.{ root, "from", "a.ORF" }),
        try std.fs.path.join(a, &.{ root, "from", "b.ORF" }),
        try std.fs.path.join(a, &.{ root, "from", "missing.ORF" }),
    };
    var t = try filing.Task.init(gpa, io, .copy, &paths, &.{}, try std.fs.path.join(a, &.{ root, "to" }), null, date);
    defer t.deinit();
    t.run();
    try testing.expectEqual(@as(u32, 3), t.progress());
    try testing.expectEqualSlices(filing.Result, &.{ .done, .exists, .failed }, t.results);
    const r = t.report();
    try testing.expectEqual(@as(u32, 1), r.done);
    try testing.expectEqual(@as(u32, 1), r.exists);
    try testing.expectEqual(@as(u32, 1), r.failed);
    try testing.expectEqual(error.FileNotFound, r.first_error.?);
    try d.access(io, "to/a.ORF.bz", .{});
}

test "stopped when asked: the photos after are left" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try write(d, "a.ORF", "a");
    try write(d, "b.ORF", "b");
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const paths = [_][]const u8{ try std.fs.path.join(a, &.{ root, "a.ORF" }), try std.fs.path.join(a, &.{ root, "b.ORF" }) };
    var t = try filing.Task.init(gpa, io, .delete, &paths, &.{}, null, null, date);
    defer t.deinit();
    t.stopSoon();
    t.run();
    try testing.expectEqual(@as(u32, 2), t.report().left);
    try d.access(io, "a.ORF", .{});
}

test "photos to the trash and deleted for good" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try write(d, "a.ORF", "a");
    try write(d, "b.ORF", "b");
    const root = try d.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const trashed = [_][]const u8{try std.fs.path.join(a, &.{ root, "a.ORF" })};
    var t = try filing.Task.init(gpa, io, .trash, &trashed, &.{}, null, .{ .home = try std.fs.path.join(a, &.{ root, "Trash" }), .uid = @import("bz_library").files.userId() }, date);
    defer t.deinit();
    t.run();
    try testing.expectEqual(@as(u32, 1), t.report().done);
    try d.access(io, "Trash/files/a.ORF", .{});
    try d.access(io, "Trash/info/a.ORF.trashinfo", .{});

    const deleted = [_][]const u8{try std.fs.path.join(a, &.{ root, "b.ORF" })};
    var u = try filing.Task.init(gpa, io, .delete, &deleted, &.{}, null, null, date);
    defer u.deinit();
    u.run();
    try testing.expectEqual(@as(u32, 1), u.report().done);
    try testing.expectError(error.FileNotFound, d.access(io, "b.ORF", .{}));
}

fn makeTask(alloc: std.mem.Allocator) !void {
    var t = try filing.Task.init(alloc, io, .copy, &.{ "/a/b.ORF", "/a/c.ORF" }, &.{ "b.JPG", null }, "/x", .{ .home = "/h/Trash", .uid = 1 }, date);
    t.deinit();
}

test "a task made when memory runs out frees what it took" {
    try core.testing.expectAllocationFailureSafe(struct {
        fn f(alloc: std.mem.Allocator, _: []const u8) anyerror!void {
            try makeTask(alloc);
        }
    }.f, "");
}

test "dates by UTC" {
    const d0 = filing.utcDate(0);
    try testing.expectEqual(@as(u16, 1970), d0.year);
    try testing.expectEqual(@as(u8, 1), d0.month);
    try testing.expectEqual(@as(u8, 1), d0.day);
    // 2026-12-19T09:30:15Z
    const d = filing.utcDate(1797672615);
    try testing.expectEqual(@as(u16, 2026), d.year);
    try testing.expectEqual(@as(u8, 12), d.month);
    try testing.expectEqual(@as(u8, 19), d.day);
    try testing.expectEqual(@as(u8, 9), d.hour);
    try testing.expectEqual(@as(u8, 30), d.minute);
    try testing.expectEqual(@as(u8, 15), d.second);
    // The local clock differs from UTC by whole quarter hours at most a day.
    const l = filing.localDate(1797672615);
    try testing.expectEqual(@as(u8, 15), l.second);
}

test "what the user is told once done" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings("3 photos copied to Backup", try filing.reportText(a, .english, .copy, .{ .done = 3 }, "Backup"));
    try testing.expectEqualStrings("1 photo moved to the trash", try filing.reportText(a, .english, .trash, .{ .done = 1 }, ""));
    try testing.expectEqualStrings(
        "2 photos moved to Alpi; 1 photo already there, left unchanged; 1 photo not completed (the disk is full); 4 photos not completed (stopped)",
        try filing.reportText(a, .english, .move, .{ .done = 2, .exists = 1, .failed = 1, .left = 4, .first_error = error.NoSpaceLeft }, "Alpi"),
    );
    try testing.expectEqualStrings("1 photo not completed (the trash isn't available on that disk)", try filing.reportText(a, .english, .trash, .{ .failed = 1, .first_error = error.NoTrash }, ""));
    try testing.expectEqualStrings("WeirdError", filing.why(.english, error.WeirdError));
    try testing.expectEqualStrings("Copia in Backup completata: 3 foto", try filing.reportText(a, .italian, .copy, .{ .done = 3 }, "Backup"));
    try testing.expectEqualStrings("Operazione non riuscita (il disco è pieno): 1 foto", try filing.reportText(a, .italian, .move, .{ .failed = 1, .first_error = error.NoSpaceLeft }, ""));
}

test "a RAW's JPEG goes with it: moved, then to the trash, then deleted; one photo told" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "to");
    for ([_][]const u8{ "a.ORF", "a.JPG", "b.ORF", "b.JPG", "c.ORF", "c.JPG" }) |n| try write(d, n, n);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try d.realPathFileAlloc(io, ".", a);
    const trash: @import("bz_library").files.Trash = .{ .home = try std.fs.path.join(a, &.{ root, "Trash" }), .uid = @import("bz_library").files.userId() };
    for ([_]filing.Kind{ .move, .trash, .delete }, [_][]const u8{ "a", "b", "c" }) |kind, stem| {
        const path = try std.fmt.allocPrint(a, "{s}/{s}.ORF", .{ root, stem });
        const jpeg = try std.fmt.allocPrint(a, "{s}.JPG", .{stem});
        var t = try filing.Task.init(gpa, io, kind, &.{path}, &.{jpeg}, if (kind == .move) try std.fs.path.join(a, &.{ root, "to" }) else null, trash, date);
        defer t.deinit();
        t.run();
        try testing.expectEqual(@as(u32, 1), t.report().done);
        try testing.expectError(error.FileNotFound, d.statFile(io, jpeg, .{}));
        try testing.expectError(error.FileNotFound, d.statFile(io, std.fs.path.basename(path), .{}));
    }
    try d.access(io, "to/a.ORF", .{});
    try d.access(io, "to/a.JPG", .{});
    try d.access(io, "Trash/files/b.ORF", .{});
    try d.access(io, "Trash/files/b.JPG", .{});
}

test "a JPEG that stays when its RAW is deleted: the RAW told done, the JPEG told apart" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try write(d, "a.ORF", "a");
    try write(d, "b.ORF", "b");
    // Not to be deleted as a file.
    try d.createDirPath(io, "b.JPG/in");
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try d.realPathFileAlloc(io, ".", a);
    const paths = [_][]const u8{ try std.fs.path.join(a, &.{ root, "a.ORF" }), try std.fs.path.join(a, &.{ root, "b.ORF" }) };
    var t = try filing.Task.init(gpa, io, .delete, &paths, &.{ "gone.JPG", "b.JPG" }, null, null, date);
    defer t.deinit();
    t.run();
    const r = t.report();
    try testing.expectEqual(@as(u32, 2), r.done);
    try testing.expectEqual(@as(u32, 0), r.failed);
    try testing.expectEqual(@as(u32, 1), r.jpegs_left);
    try testing.expectError(error.FileNotFound, d.access(io, "b.ORF", .{}));
    try testing.expectEqualStrings(
        "2 photos deleted; JPEGs of these photos left behind: 1 (permission denied)",
        try filing.reportText(a, .english, .delete, .{ .done = 2, .jpegs_left = 1, .jpeg_error = error.AccessDenied }, ""),
    );
}
