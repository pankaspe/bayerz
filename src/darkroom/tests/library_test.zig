const std = @import("std");
const darkroom = @import("../root.zig");
const Library = darkroom.Library;
const testing = std.testing;
const io = testing.io;

test "RAW photos by their extension, any case" {
    for ([_][]const u8{ "a.ORF", "b.orf", "c.Dng", "x.y.dng", "P1000077.RW2", "p.rw2", "_C090009.ORI" }) |n| try testing.expect(Library.isRaw(n));
    for ([_][]const u8{ "a.jpg", "orf", "a.orf.xmp", "a.orf.bayerz", "a.rw2.bz", "a.cr2", "" }) |n| try testing.expect(!Library.isRaw(n));
}

test "a folder listed: folders first, then RAW photos, by name; in and out" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "b.ORF", "A.dng", "c.jpg", ".hidden.orf", "a.ORF.bayerz", "Z.orf" }) |n| (try d.createFile(io, n, .{})).close(io);
    try d.createDirPath(io, "trip/day 1");
    try d.createDirPath(io, "Alps");
    try d.createDirPath(io, ".cache");
    try d.symLink(io, "trip", "link", .{ .is_directory = true });
    try d.symLink(io, "b.ORF", "linked.orf", .{});
    const root = try d.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);

    var lib: Library = .init(testing.allocator, io);
    defer lib.deinit();
    try lib.open(root);
    try testing.expect(lib.failure == null);
    const want = [_]struct { []const u8, bool }{
        .{ "Alps", true },   .{ "link", true },   .{ "trip", true },
        .{ "A.dng", false }, .{ "b.ORF", false }, .{ "linked.orf", false },
        .{ "Z.orf", false },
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
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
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
