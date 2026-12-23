//! Tests of `queue`: batches added and taken, the file read back, hostile bytes.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const queue = @import("../queue.zig");
const presets = @import("../presets.zig");
const Recipe = @import("../Recipe.zig");

test "a recipe on one line reads back the same, spaces inside its texts kept" {
    const gpa = testing.allocator;
    const recipes = [_]Recipe{
        .{},
        .{ .size = .box, .width = 1000, .height = 700, .linked = false, .typed = .height, .format = .png, .depth = .@"16", .space = .prophoto, .shooting = false, .name = .of("{name}  due  spazi – àè"), .folder = .of("~/Esportazioni/Città vecchia") },
        .{ .size = .percent, .percent = 33, .format = .tiff, .depth = .@"8", .space = null, .sharpen = .print, .gps = true, .software = false },
    };
    for (recipes) |r| {
        var w: std.Io.Writer.Allocating = .init(gpa);
        defer w.deinit();
        try presets.writeRecipe(r, &w.writer);
        try testing.expect(std.mem.indexOfScalar(u8, w.written(), '\n') == null);
        const back = (try presets.readRecipe(gpa, w.written())).?;
        try testing.expect(back.eql(r));
    }
    try testing.expectEqual(null, try presets.readRecipe(gpa, ".{ .quality = 0 }"));
    try testing.expectEqual(null, try presets.readRecipe(gpa, "nonsense"));
}

test "added, merged with the last batch of the same recipe, taken in order" {
    const gpa = testing.allocator;
    var q: queue.Queue = .{};
    defer q.deinit(gpa);
    const web: Recipe = .{ .long_edge = 1600 };
    try testing.expectEqual(2, try q.add(gpa, web, .srgb, &.{ "/a/1.ORF", "/a/2.ORF" }));
    // The same recipe and space: the same batch.
    try testing.expectEqual(1, try q.add(gpa, web, .srgb, &.{"/a/3.ORF"}));
    try testing.expectEqual(1, q.batches.items.len);
    // Another space: a batch of its own; paths not absolute or with a new line left out.
    try testing.expectEqual(1, try q.add(gpa, web, .adobe_rgb, &.{ "relative.ORF", "/b/x\ny.ORF", "/b/4.ORF" }));
    try testing.expectEqual(2, q.batches.items.len);
    // Nothing valid: no empty batch left.
    try testing.expectEqual(0, try q.add(gpa, .{ .quality = 50 }, .srgb, &.{"nope"}));
    try testing.expectEqual(2, q.batches.items.len);
    try testing.expectEqual(4, q.count());

    const want = [_][]const u8{ "/a/1.ORF", "/a/2.ORF", "/a/3.ORF", "/b/4.ORF" };
    for (want, 0..) |p, i| {
        const n = q.next().?;
        try testing.expectEqualStrings(p, n.path);
        try testing.expectEqual(if (i < 3) queue.Space.srgb else .adobe_rgb, n.batch.space);
        q.pop(gpa);
    }
    try testing.expectEqual(null, q.next());
    try testing.expectEqual(0, q.batches.items.len);
    q.pop(gpa);
}

test "written, then read back: only what is left" {
    const gpa = testing.allocator;
    var q: queue.Queue = .{};
    defer q.deinit(gpa);
    _ = try q.add(gpa, .{ .name = .of("{name} web") }, .srgb, &.{ "/p/a b.ORF", "/p/tab\there.RW2", "/p/c.ORF" });
    _ = try q.add(gpa, .{ .format = .tiff }, .prophoto, &.{"/p/Città.ORF"});
    q.pop(gpa);
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    try queue.write(&q, &w.writer);
    var back = try queue.parse(gpa, w.written());
    defer back.deinit(gpa);
    try testing.expectEqual(3, back.count());
    try testing.expectEqual(2, back.batches.items.len);
    try testing.expectEqualStrings("/p/tab\there.RW2", back.next().?.path);
    try testing.expect(back.batches.items[0].recipe.eql(.{ .name = .of("{name} web") }));
    try testing.expectEqual(.prophoto, back.batches.items[1].space);
    try testing.expectEqualStrings("/p/Città.ORF", back.batches.items[1].left()[0]);
}

test "lines that do not read are left out" {
    const gpa = testing.allocator;
    const bytes = "bayerz-export-queue 1\r\n" ++
        "photo\t/before/any.ORF\n" ++
        "batch\tnowhere\t.{}\n" ++
        "photo\t/refused/batch.ORF\n" ++
        "batch\tsrgb\t.{ .quality = 80 }\n" ++
        "photo\trelative.ORF\n" ++
        "photo\t/ok.ORF\r\n" ++
        "batch\tcmyk\t.{ .format = .png }\n" ++
        "photo\t/png/cmyk.ORF\n" ++
        "batch\tsrgb\t.{}\n" ++
        "bogus line\n";
    var q = try queue.parse(gpa, bytes);
    defer q.deinit(gpa);
    try testing.expectEqual(1, q.batches.items.len);
    try testing.expectEqual(1, q.count());
    try testing.expectEqualStrings("/ok.ORF", q.next().?.path);
    try testing.expectEqual(80, q.batches.items[0].recipe.quality);
    var wrong = try queue.parse(gpa, "bayerz-export-queue 9\nbatch\tsrgb\t.{}\nphoto\t/a.ORF\n");
    defer wrong.deinit(gpa);
    try testing.expectEqual(0, wrong.count());
}

test "save and load; nothing left removes the file" {
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(testing.io, ".", gpa);
    defer gpa.free(dir);
    const sub = try std.fs.path.join(gpa, &.{ dir, "bayerz" });
    defer gpa.free(sub);
    var empty = try queue.load(gpa, testing.io, sub, queue.file_name);
    defer empty.deinit(gpa);
    try testing.expectEqual(0, empty.count());
    var q: queue.Queue = .{};
    defer q.deinit(gpa);
    _ = try q.add(gpa, .{}, .srgb, &.{"/a.ORF"});
    try queue.save(gpa, testing.io, sub, queue.file_name, &q);
    var l = try queue.load(gpa, testing.io, sub, queue.file_name);
    defer l.deinit(gpa);
    try testing.expectEqual(1, l.count());
    q.pop(gpa);
    try queue.save(gpa, testing.io, sub, queue.file_name, &q);
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "bayerz/" ++ queue.file_name, .{}));
}

fn readAny(gpa: std.mem.Allocator, bytes: []const u8) !void {
    var q = try queue.parse(gpa, bytes);
    defer q.deinit(gpa);
    // What is read writes and reads back the same.
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    queue.write(&q, &w.writer) catch return error.OutOfMemory;
    var again = try queue.parse(gpa, w.written());
    defer again.deinit(gpa);
    if (again.count() != q.count() or again.batches.items.len != q.batches.items.len) @panic("the queue changed on the way back");
    for (q.batches.items, again.batches.items) |*a, *b| {
        if (a.space != b.space or !a.recipe.eql(b.recipe)) @panic("a batch changed on the way back");
        for (a.left(), b.left()) |x, y| if (!std.mem.eql(u8, x, y)) @panic("a photo changed on the way back");
    }
}

const sample = "bayerz-export-queue 1\nbatch\tsrgb\t.{ .size = .box, .width = 10, .name = \"{name} x\" }\nphoto\t/a.ORF\nbatch\tcmyk\t.{ .format = .tiff }\nphoto\t/b c.ORF\n";

test "fuzz: any bytes are read, and what is read reads back" {
    try core.testing.fuzzParser(readAny, &.{ sample, "bayerz-export-queue 1\nbatch\tsrgb\t.{}\n" });
}

test "allocation failures are clean" {
    try core.testing.expectAllocationFailureSafe(readAny, sample);
}
