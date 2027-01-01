const std = @import("std");
const core = @import("bz_core");
const pairs = @import("../pairs.zig");
const Index = @import("../Index.zig");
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

/// Every file taken at `at`.
const Taken = struct {
    at: ?i64,
    pub fn taken(t: Taken, _: []const u8) ?i64 {
        return t.at;
    }
};

test "a RAW and the JPEG of its name pair; two of a kind, other folders, other times and times not known do not" {
    const list = [_]pairs.File{
        .{ .path = "a.ORF", .taken = 7 }, .{ .path = "a.JPG", .taken = 7 }, // a pair
        .{ .path = "b.ORF", .taken = 7 }, .{ .path = "x/b.JPG", .taken = 7 }, // another folder
        .{ .path = "c.ORF", .taken = 7 }, .{ .path = "c.DNG", .taken = 7 }, .{ .path = "c.jpg", .taken = 7 }, // two RAWs
        .{ .path = "d.ORF", .taken = 7 }, .{ .path = "d.jpg", .taken = 7 }, .{ .path = "d.jpeg", .taken = 7 }, // two JPEGs
        .{ .path = "e.ORF", .taken = 100 }, .{ .path = "e.JPG", .taken = 103 }, // another time
        .{ .path = "f.ORF", .taken = 100 }, .{ .path = "f.jpeg", .taken = 102 }, // a pair
        .{ .path = "g.ORF", .taken = 100 }, .{ .path = "g.JPG" }, // one time not known
        .{ .path = "h.ORF", .taken = 7 }, .{ .path = "h.PNG", .taken = 7 }, // not a JPEG
        .{ .path = "i.ORF", .taken = 7 },                    .{ .path = "i.JPG", .taken = 7, .place = 1 }, // another place
        .{ .path = "k.ORF", .taken = std.math.minInt(i64) }, .{ .path = "k.JPG", .taken = std.math.maxInt(i64) },
        .{ .path = "l.ORF" }, .{ .path = "l.JPG" }, // neither time known
        .{}, // a folder
    };
    var jpeg: [list.len]?u32 = undefined;
    try pairs.find(gpa, &list, &jpeg);
    for (jpeg, 0..) |j, i| try testing.expectEqual(@as(?u32, switch (i) {
        0 => 1,
        12 => 13,
        else => null,
    }), j);
    // By name, the times not looked at.
    try pairs.byName(gpa, &list, &jpeg);
    for ([_]usize{ 0, 10, 12, 14, 20, 22 }) |i| try testing.expectEqual(@as(?u32, @intCast(i + 1)), jpeg[i]);
    for ([_]usize{ 2, 4, 5, 7, 16, 18 }) |i| try testing.expectEqual(@as(?u32, null), jpeg[i]);
}

test "pairing fails cleanly when memory runs out" {
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator) !void {
            var jpeg: [2]?u32 = undefined;
            try pairs.find(a, &.{ .{ .path = "a.ORF", .taken = 1 }, .{ .path = "a.JPG", .taken = 1 } }, &jpeg);
        }
    }.run, .{});
}

test "the index counts a RAW and its JPEG once, until it changes" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const p = try x.addPlace("/foto", null);
    for ([_][]const u8{ "g/a.ORF", "g/a.JPG", "g/b.JPG" }) |n| _ = try x.put(.{ .place = p, .path = n, .size = 1, .mtime = 1, .head = 1, .taken = 7 });
    try testing.expectEqual(@as(usize, 3), x.photoCount());
    try x.pairUp();
    try testing.expectEqual(@as(usize, 2), x.photoCount());
    try testing.expect(!x.isFollower(0) and x.isFollower(1) and !x.isFollower(2));
    const kids = try @import("../folders.zig").children(gpa, &x, p, "", &.{});
    defer gpa.free(kids);
    try testing.expectEqual(@as(u32, 2), kids[0].photos);
    x.removeMarked(&.{ true, false, false });
    try testing.expectEqual(@as(usize, 2), x.photoCount());
    try testing.expect(!x.isFollower(1));
    try x.pairUp();
    try testing.expectEqual(@as(usize, 2), x.photoCount());
}

test "the JPEGs of photos on the disk; one asked for by itself goes by itself; times part them" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "a.ORF", "a.JPG", "b.ORF", "c.ORF", "c.JPG" }) |n| try write(d, n, n);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try core.path.realIn(d, io, ".", a);
    const ap = try core.path.join(a, &.{ root, "a.ORF" });
    const bp = try core.path.join(a, &.{ root, "b.ORF" });
    const cp = try core.path.join(a, &.{ root, "c.ORF" });
    const cj = try core.path.join(a, &.{ root, "c.JPG" });
    const got = try pairs.onDisk(a, io, &.{ ap, bp, cp, cj, "/none/here.ORF" }, Taken{ .at = 7 });
    try testing.expectEqualStrings("a.JPG", got[0].?);
    for (got[1..]) |g| try testing.expect(g == null);
    const Apart = struct {
        pub fn taken(_: @This(), path: []const u8) ?i64 {
            return if (std.mem.endsWith(u8, path, ".JPG")) 1000 else 10;
        }
    };
    try testing.expect((try pairs.onDisk(a, io, &.{ap}, Apart{}))[0] == null);
    // Times not read: the RAW goes alone, never with a JPEG that may not be its own.
    try testing.expect((try pairs.onDisk(a, io, &.{ap}, Taken{ .at = null }))[0] == null);
}

test "a pair copied, moved and renamed together, sidecars with it; a name taken leaves both" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    for ([_][]const u8{ "from", "to", "full", "rawfull" }) |n| try d.createDirPath(io, n);
    try write(d, "from/a.ORF", "raw");
    try write(d, "from/a.ORF.bz", "edit");
    try write(d, "from/a.JPG", "jpeg");
    try write(d, "full/a.JPG", "other jpeg");
    try write(d, "rawfull/a.ORF", "other raw");
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try d.realPathFileAlloc(io, ".", a);
    const path = try std.fs.path.join(a, &.{ root, "from", "a.ORF" });
    const from = try std.fs.path.join(a, &.{ root, "from" });
    const to = try std.fs.path.join(a, &.{ root, "to" });

    // Either name taken: nothing goes, and nothing there is touched.
    for ([_][]const u8{ "full", "rawfull" }) |n| for ([_]files.Mode{ .copy, .move }) |m| {
        try testing.expectEqual(files.Outcome.exists, try files.transferPair(io, path, "a.JPG", try std.fs.path.join(a, &.{ root, n }), m));
        try expectFile(d, "from/a.ORF", "raw");
        try expectFile(d, "from/a.JPG", "jpeg");
    };
    try expectFile(d, "full/a.JPG", "other jpeg");
    try gone(d, "full/a.ORF");
    try expectFile(d, "rawfull/a.ORF", "other raw");
    try gone(d, "rawfull/a.JPG");

    try testing.expectEqual(files.Outcome.done, try files.transferPair(io, path, "a.JPG", to, .copy));
    try expectFile(d, "from/a.JPG", "jpeg");
    try expectFile(d, "to/a.JPG", "jpeg");
    try expectFile(d, "to/a.ORF.bz", "edit");

    // Renamed: the JPEG by its own extension; a name taken by either leaves both.
    try write(d, "from/c.JPG", "c jpeg");
    try write(d, "from/e.ORF", "e raw");
    for ([_][]const u8{ "c.ORF", "e.ORF" }) |n| {
        try testing.expectError(error.PathAlreadyExists, files.renamePair(io, from, "a.ORF", n, "a.JPG"));
        try expectFile(d, "from/a.ORF", "raw");
        try expectFile(d, "from/a.JPG", "jpeg");
    }
    try files.renamePair(io, from, "a.ORF", "vetta.ORF", "a.JPG");
    try expectFile(d, "from/vetta.ORF", "raw");
    try expectFile(d, "from/vetta.ORF.bz", "edit");
    try expectFile(d, "from/vetta.JPG", "jpeg");
    try gone(d, "from/a.JPG");

    try d.createDirPath(io, "moved");
    const v = try std.fs.path.join(a, &.{ from, "vetta.ORF" });
    try testing.expectEqual(files.Outcome.done, try files.transferPair(io, v, "vetta.JPG", try std.fs.path.join(a, &.{ root, "moved" }), .move));
    try expectFile(d, "moved/vetta.ORF", "raw");
    try expectFile(d, "moved/vetta.JPG", "jpeg");
    try gone(d, "from/vetta.JPG");
    try gone(d, "from/vetta.ORF");

    // A RAW that is not there any more: its JPEG stays where it was.
    try d.deleteFile(io, "from/e.ORF");
    try write(d, "from/e.JPG", "e jpeg");
    for ([_]files.Mode{ .copy, .move }) |m| {
        try testing.expectError(error.FileNotFound, files.transferPair(io, try std.fs.path.join(a, &.{ from, "e.ORF" }), "e.JPG", to, m));
        try expectFile(d, "from/e.JPG", "e jpeg");
        try gone(d, "to/e.JPG");
    }
}

test "a folder's photos counted with each pair as one, also when the count stops" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const d = tmp.dir;
    try d.createDirPath(io, "f/sub");
    for ([_][]const u8{ "f/a.ORF", "f/a.JPG", "f/a.ORF.bz", "f/b.JPG", "f/sub/a.JPG", "f/note.txt" }) |n| try write(d, n, "x");
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const f = try d.realPathFileAlloc(io, "f", arena.allocator());
    const n = try files.countInside(gpa, io, f, 100);
    try testing.expectEqual(@as(u32, 3), n.photos);
    try testing.expectEqual(@as(u32, 1), n.others);
    const cut = try files.countInside(gpa, io, f, 4);
    try testing.expect(cut.more and cut.photos <= 3);
}
