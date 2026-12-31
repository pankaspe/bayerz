const std = @import("std");
const Watch = @import("../Watch.zig");
const testing = std.testing;
const io = testing.io;

test "a file written beside and renamed into place, with pauses, is one change" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var w = Watch.init(testing.allocator, io) catch return error.SkipZigTest;
    defer w.deinit();
    try testing.expect(try w.add(root, 1));
    const Writer = struct {
        fn run(dir: std.Io.Dir) void {
            write(dir) catch {};
        }
        fn write(dir: std.Io.Dir) !void {
            const f = try dir.createFile(io, "a.tmp", .{});
            try io.sleep(.fromMilliseconds(5), .awake);
            try f.writeStreamingAll(io, "edit");
            f.close(io);
            try io.sleep(.fromMilliseconds(5), .awake);
            try dir.rename("a.tmp", dir, "a.bz", io);
        }
    };
    const t = try std.Thread.spawn(.{}, Writer.run, .{tmp.dir});
    var bits: std.StaticBitSet(256) = .empty;
    const first = w.changed(&bits, 2000);
    t.join();
    try testing.expect(first and bits.isSet(1));
    try tmp.dir.access(io, "a.bz", .{});
    try testing.expect(!w.changed(&bits, 0));
}

test "a place's folder watched: a file made in it marks the place changed" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    var w = Watch.init(testing.allocator, io) catch return error.SkipZigTest;
    defer w.deinit();
    try testing.expect(try w.add(root, 3));
    // One that is not there is left out; the others can still be watched.
    try testing.expect(try w.add("/no/such/folder/here", 4));
    var bits: std.StaticBitSet(256) = .empty;
    try testing.expect(!w.changed(&bits, 0));
    (try tmp.dir.createFile(io, "new.orf", .{})).close(io);
    try testing.expect(w.changed(&bits, 1000));
    try testing.expect(bits.isSet(3));
    try testing.expectEqual(@as(usize, 1), bits.count());
    // Dropped: forgotten at once, and what the kernel says after is nobody's.
    w.drop(3);
    try testing.expectEqual(@as(u32, 0), w.places.count());
    _ = w.changed(&bits, 100);
    try testing.expectEqual(@as(usize, 0), bits.count());
    // A watched folder removed: its place changed, its watch gone.
    try tmp.dir.createDirPath(io, "sub");
    const sub = try std.fs.path.join(testing.allocator, &.{ root, "sub" });
    defer testing.allocator.free(sub);
    try testing.expect(try w.add(sub, 5));
    try tmp.dir.deleteDir(io, "sub");
    try testing.expect(w.changed(&bits, 1000));
    try testing.expect(bits.isSet(5));
    try testing.expectEqual(@as(u32, 0), w.places.count());
}
