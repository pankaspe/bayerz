const std = @import("std");
const Watch = @import("../Watch.zig");
const testing = std.testing;
const io = testing.io;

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
