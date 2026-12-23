const std = @import("std");
const raw = @import("bz_raw");
const bz_export = @import("bz_export");
const Exports = @import("../Exports.zig");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

fn orfBytes() ![]u8 {
    const px = try raw.testing.sensorPattern(gpa, 64, 48, 3);
    defer gpa.free(px);
    return raw.testing.compressedOrf(gpa, px, 64, 48);
}

fn settle(e: *Exports) !usize {
    var finished: usize = 0;
    var rounds: usize = 0;
    while (!e.idle()) : (rounds += 1) {
        try testing.expect(rounds < 20_000);
        if (try e.step()) finished += 1;
        if (e.lane.busy()) try io.sleep(.fromMilliseconds(1), .awake);
    }
    if (try e.step()) finished += 1;
    return finished;
}

test "photos exported one after another, failures said, the queue kept on disk until done" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF.bz", .data = "not a sidecar the darkroom reads" });
    try tmp.dir.writeFile(io, .{ .sub_path = "b.ORF", .data = "not a RAW" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const data = try std.fs.path.join(gpa, &.{ root, "data" });
    defer gpa.free(data);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);
    const b = try std.fs.path.join(gpa, &.{ root, "b.ORF" });
    defer gpa.free(b);
    const gone = try std.fs.path.join(gpa, &.{ root, "gone.ORF" });
    defer gpa.free(gone);
    const recipe: bz_export.Recipe = .{ .long_edge = 32, .folder = .of("out"), .name = .of("{name}_web") };

    // Asked, then the program quit before the lane began: all kept for the next run.
    {
        var e: Exports = try .init(gpa, io, data, null);
        defer e.deinit();
        try testing.expectEqual(3, try e.add(recipe, .srgb, &.{ a, b, gone }));
        try testing.expect(e.has(a) and !e.has("/elsewhere.ORF"));
        e.save();
    }
    var e: Exports = try .init(gpa, io, data, null);
    defer e.deinit();
    try testing.expectEqual(3, e.queue.count());
    try testing.expectEqual(3, e.left());
    try e.start(.in_process, null);
    defer e.stop();
    // Held by the person, or paused by the darkroom: nothing begun.
    e.held = true;
    try testing.expect(!try e.step());
    try testing.expect(!e.lane.busy());
    e.held = false;
    e.paused = true;
    try testing.expect(!try e.step());
    try testing.expect(!e.lane.busy());
    e.paused = false;
    try testing.expectEqual(3, try settle(&e));
    try testing.expectEqual(3, e.finished);
    try testing.expectEqual(2, e.failed);
    try testing.expectEqual(0, e.left());
    try testing.expect(e.failures.items[0].why == .unreadable);
    try testing.expect(e.failures.items[1].why == .missing);
    // Written beside the RAW in its folder, at the recipe's size.
    const written = e.last_file.?;
    try testing.expect(std.mem.endsWith(u8, written, "/out/a_web.jpg"));
    const st = try std.Io.Dir.cwd().statFile(io, written, .{});
    try testing.expect(st.size > 0);
    // Nothing left: the queue's file gone.
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "data/" ++ bz_export.queue.file_name, .{}));

    // Again: never over the first, the next free name.
    _ = try e.add(recipe, .srgb, &.{a});
    try testing.expectEqual(1, e.asked);
    try testing.expectEqual(1, try settle(&e));
    try testing.expect(std.mem.endsWith(u8, e.last_file.?, ".jpg") and !std.mem.endsWith(u8, e.last_file.?, "/out/a_web.jpg"));

    // Cancelled: what waits dropped.
    e.held = true;
    _ = try e.add(recipe, .srgb, &.{ a, a });
    e.cancel();
    try testing.expect(e.idle());
    try testing.expectEqual(0, e.left());
}

test "two windows: each its own queue, what a closed one left taken once" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const data = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(data);
    {
        var a: Exports = try .init(gpa, io, data, null);
        defer a.deinit();
        _ = try a.add(.{}, .srgb, &.{ "/a.ORF", "/b.ORF" });
        a.save();
        var b: Exports = try .init(gpa, io, data, null);
        defer b.deinit();
        try testing.expectEqual(0, b.queue.count());
        _ = try b.add(.{}, .srgb, &.{"/c.ORF"});
        b.save();
        // Emptied in one: the other's stays.
        b.cancel();
        b.save();
        try tmp.dir.access(io, bz_export.queue.file_name, .{});
        _ = try b.add(.{}, .srgb, &.{"/c.ORF"});
        b.save();
    }
    var c: Exports = try .init(gpa, io, data, null);
    defer c.deinit();
    try testing.expectEqual(3, c.queue.count());
    try testing.expectEqual(3, c.asked);
    var d: Exports = try .init(gpa, io, data, null);
    defer d.deinit();
    try testing.expectEqual(0, d.queue.count());
}

test "memory gone while the last photo is taken in: freed once" {
    var e: Exports = try .init(gpa, io, null, null);
    const none: []const u8 = "/a.ORF";
    e.lane.task = .{ .gpa = gpa, .io = io, .reader = .in_process, .developer = undefined, .path = try gpa.dupe(u8, none), .recipe = .{}, .space = .srgb, .home = null, .why = .{ .missing = error.FileNotFound } };
    e.lane.state = .done;
    var failing: testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    e.gpa = failing.allocator();
    e.stop();
    e.gpa = gpa;
    e.deinit();
}
