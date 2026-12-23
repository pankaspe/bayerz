const std = @import("std");
const core = @import("bz_core");
const galleries = @import("../galleries.zig");
const Index = @import("../Index.zig");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

fn names(g: *const galleries.Gallery) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (g.refs.items) |r| {
        try out.appendSlice(gpa, std.fs.path.basename(r.path));
        try out.append(gpa, ' ');
    }
    return out.toOwnedSlice(gpa);
}

fn expectOrder(g: *const galleries.Gallery, want: []const u8) !void {
    const got = try names(g);
    defer gpa.free(got);
    try testing.expectEqualStrings(want, got);
}

test "a gallery made, photos put in once each, taken out, moved, renamed, let go of" {
    var s = try galleries.Set.init(gpa);
    defer s.deinit(gpa);
    const i = try s.create(gpa, "  Monte Rosa ");
    try testing.expectEqual(@as(usize, 1), i);
    try testing.expectEqualStrings("Monte Rosa", s.list.items[i].name);
    try testing.expectError(error.NameTaken, s.create(gpa, "monte rosa"));
    try testing.expectError(error.InvalidName, s.create(gpa, "   "));
    try testing.expectError(error.InvalidName, s.create(gpa, "a\tb"));

    const refs = [_]galleries.Ref{ .{ .path = "/p/a.ORF" }, .{ .path = "/p/b.ORF" }, .{ .path = "/p/c.ORF" }, .{ .path = "/p/d.ORF" }, .{ .path = "/p/a.ORF" }, .{ .path = "relative.ORF" } };
    try testing.expectEqual(@as(usize, 4), try s.add(gpa, i, &refs));
    try testing.expectEqual(@as(usize, 0), try s.add(gpa, i, refs[0..2]));
    try expectOrder(&s.list.items[i], "a.ORF b.ORF c.ORF d.ORF ");

    try s.move(gpa, i, &.{ "/p/d.ORF", "/p/b.ORF" }, "/p/a.ORF");
    try expectOrder(&s.list.items[i], "b.ORF d.ORF a.ORF c.ORF ");
    try s.move(gpa, i, &.{"/p/b.ORF"}, null);
    try expectOrder(&s.list.items[i], "d.ORF a.ORF c.ORF b.ORF ");
    // Before one of those moved: before the next one not moved.
    try s.move(gpa, i, &.{ "/p/a.ORF", "/p/c.ORF" }, "/p/a.ORF");
    try expectOrder(&s.list.items[i], "d.ORF a.ORF c.ORF b.ORF ");

    try testing.expectEqual(@as(usize, 1), s.take(gpa, i, &.{ "/p/c.ORF", "/p/none.ORF" }));
    try testing.expect(try s.repath(gpa, i, 0, "/q/d.ORF"));
    // Where the gallery has a photo already: refused, never the same photo twice.
    try testing.expect(!try s.repath(gpa, i, 0, "/p/b.ORF"));
    try testing.expect(!try s.repath(gpa, i, 0, "/q/d.ORF"));
    try testing.expectEqual(@as(?usize, 0), s.list.items[i].find("/q/d.ORF"));

    _ = try s.create(gpa, "Altro");
    try s.rename(gpa, i, "Rosa");
    try testing.expectError(error.NameTaken, s.rename(gpa, i, "altro"));
    try s.rename(gpa, i, "ROSA");
    const held = try s.holding(gpa, "/p/a.ORF", null);
    defer gpa.free(held);
    try testing.expectEqualSlices(usize, &.{1}, held);
    s.remove(gpa, i);
    s.remove(gpa, 0);
    try testing.expectEqual(@as(usize, 2), s.list.items.len);
    try testing.expectEqual(@as(?usize, 1), s.named("altro"));
}

test "the marked photos, written and read back with their fingerprints" {
    var s = try galleries.Set.init(gpa);
    defer s.deinit(gpa);
    _ = try s.add(gpa, 0, &.{.{ .path = "/p/a b\tc.ORF", .size = 12, .head = 0xabcdef, .taken = 1_700_000_000, .serial = "BHX123" }});
    const g = try s.create(gpa, "Ritratti");
    _ = try s.add(gpa, g, &.{ .{ .path = "/p/x.ORF" }, .{ .path = "/p/y.RW2", .taken = -5 } });
    try testing.expect(s.isMarked("/p/a b\tc.ORF"));
    try testing.expect(!s.isMarked("/p/x.ORF"));
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try galleries.write(&s, &out.writer);
    try testing.expectEqualStrings(
        "bayerz-galleries 1\nmarked\nphoto\t12\tabcdef\t1700000000\tBHX123\t/p/a b\tc.ORF\n" ++
            "gallery\tRitratti\nphoto\t0\t0\t-\t\t/p/x.ORF\nphoto\t0\t0\t-5\t\t/p/y.RW2\n",
        out.written(),
    );
    var back = try galleries.parse(gpa, out.written());
    defer back.deinit(gpa);
    try testing.expectEqual(@as(usize, 2), back.list.items.len);
    const r = back.list.items[0].refs.items[0];
    try testing.expectEqualStrings("/p/a b\tc.ORF", r.path);
    try testing.expectEqual(@as(u64, 0xabcdef), r.head);
    try testing.expectEqual(@as(i64, 1_700_000_000), r.taken);
    try testing.expectEqualStrings("BHX123", r.serial);
    try testing.expectEqual(Index.no_time, back.list.items[1].refs.items[0].taken);
    try testing.expectEqual(@as(i64, -5), back.list.items[1].refs.items[1].taken);
}

test "lines that do not read are left out; a file of another kind is no galleries" {
    var none = try galleries.parse(gpa, "something else\nmarked\nphoto\t1\t1\t-\t\t/a.ORF\n");
    defer none.deinit(gpa);
    try testing.expectEqual(@as(usize, 1), none.list.items.len);
    try testing.expectEqual(@as(usize, 0), none.list.items[0].refs.items.len);
    var s = try galleries.parse(gpa, "bayerz-galleries 1\r\n" ++
        "photo\t1\tzz\t-\t\t/bad-head.ORF\n" ++
        "photo\t1\t1\t-\t\trelative.ORF\n" ++
        "photo\t1\t1\t-\t\t/ok.ORF\r\n" ++
        "gallery\t\n" ++
        "photo\t1\t1\t-\t\t/lost.ORF\n" ++
        "gallery\tA\ngallery\ta\nphoto\t1\t1\t-9223372036854775808\t\t/min.ORF\nphoto\t2\t2\t3\t\t/a.ORF\n" ++
        "photo\t1\t1\t-\t\n");
    defer s.deinit(gpa);
    try testing.expectEqual(@as(usize, 2), s.list.items.len);
    try expectOrder(&s.list.items[0], "ok.ORF ");
    try expectOrder(&s.list.items[1], "");
}

test "galleries kept in a folder; a missing file is the marked photos alone" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const dir = try std.fs.path.join(gpa, &.{ root, "made" });
    defer gpa.free(dir);
    var none = try galleries.load(gpa, io, dir);
    defer none.deinit(gpa);
    try testing.expectEqual(@as(usize, 1), none.list.items.len);
    _ = try none.create(gpa, "Uscite");
    try galleries.save(gpa, io, dir, &none);
    var back = try galleries.load(gpa, io, dir);
    defer back.deinit(gpa);
    try testing.expectEqualStrings("Uscite", back.list.items[1].name);
}

fn parseOne(a: std.mem.Allocator, bytes: []const u8) !void {
    var s = try galleries.parse(a, bytes);
    s.deinit(a);
}

test "reading galleries survives every allocation failing" {
    try core.testing.expectAllocationFailureSafe(parseOne, "bayerz-galleries 1\nmarked\nphoto\t1\t2\t3\tS\t/a.ORF\ngallery\tG\nphoto\t1\t2\t-\t\t/b.ORF\n");
}

test "fuzz: galleries file" {
    try core.testing.fuzzParser(parseOne, &.{ "bayerz-galleries 1\nmarked\nphoto\t1\t2\t3\tS\t/a.ORF\ngallery\tG\nphoto\t1\t2\t-\t\t/b.ORF\n", "bayerz-galleries 1\ngallery\t\n" });
}

test "what another window changed is taken in: photos put in and out, a gallery made" {
    const head = "bayerz-galleries 1\nmarked\n";
    const p = "photo\t1\t1\t-\t\t/p/";
    var was = try galleries.parse(gpa, head ++ p ++ "a.ORF\n" ++ p ++ "b.ORF\ngallery\tAlpi\n" ++ p ++ "a.ORF\ngallery\tVia\n" ++ p ++ "v.ORF\ngallery\tMare\n");
    defer was.deinit(gpa);
    // There: b unmarked, c marked, Alpi with d, Mare let go of, Nuova made.
    var now = try galleries.parse(gpa, head ++ p ++ "a.ORF\n" ++ p ++ "c.ORF\ngallery\tAlpi\n" ++ p ++ "a.ORF\n" ++ p ++ "d.ORF\ngallery\tVia\n" ++ p ++ "v.ORF\ngallery\tNuova\n" ++ p ++ "n.ORF\n");
    defer now.deinit(gpa);
    // Here: a unmarked, e marked, Via let go of, m put in Mare.
    var s = try galleries.parse(gpa, head ++ p ++ "b.ORF\n" ++ p ++ "e.ORF\ngallery\tAlpi\n" ++ p ++ "a.ORF\ngallery\tMare\n" ++ p ++ "m.ORF\n");
    defer s.deinit(gpa);
    try s.merge(gpa, &was, &now);
    try expectOrder(&s.list.items[0], "e.ORF c.ORF ");
    try expectOrder(&s.list.items[s.named("Alpi").?], "a.ORF d.ORF ");
    try expectOrder(&s.list.items[s.named("Mare").?], "m.ORF ");
    try expectOrder(&s.list.items[s.named("Nuova").?], "n.ORF ");
    try testing.expect(s.named("Via") == null);
}

test "a large gallery read in one go" {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try out.writer.writeAll("bayerz-galleries 1\nmarked\n");
    const n = 50_000;
    for (0..n) |i| try out.writer.print("photo\t1\t1\t-\t\t/p/{d}.ORF\n", .{i});
    const start = std.Io.Timestamp.now(io, .awake);
    var s = try galleries.parse(gpa, out.written());
    defer s.deinit(gpa);
    try testing.expectEqual(@as(usize, n), s.list.items[0].refs.items.len);
    // One line at a time it took minutes.
    try testing.expect(start.durationTo(.now(io, .awake)).toSeconds() < 20);
}
