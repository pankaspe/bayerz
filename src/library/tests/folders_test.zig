const std = @import("std");
const Index = @import("../Index.zig");
const folders = @import("../folders.zig");
const testing = std.testing;
const gpa = testing.allocator;

fn put(x: *Index, place: u16, path: []const u8) !void {
    _ = try x.put(.{ .place = place, .path = path, .size = 1, .mtime = 0, .head = 0 });
}

fn sample(x: *Index) !struct { u16, u16 } {
    const a = try x.addPlace("/data/foto", null);
    const b = try x.addPlace("/card", null);
    try put(x, a, "top.ORF");
    try put(x, a, "liguria/a.ORF");
    try put(x, a, "liguria/cinque terre/b.ORF");
    try put(x, a, "liguria/cinque terre/c.ORF");
    try put(x, a, "liguria/portofino/d.ORF");
    try put(x, a, "Alpi/e.ORF");
    try put(x, a, "alpi/f.ORF");
    try put(x, a, "varie/g.ORF");
    try put(x, b, "DCIM/100OMSYS/h.ORF");
    return .{ a, b };
}

test "children: the folders right inside one, counted below, by name with case aside" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const a, const b = try sample(&x);

    const top = try folders.children(gpa, &x, a, "", &.{});
    defer gpa.free(top);
    try testing.expectEqual(@as(usize, 4), top.len);
    const want = [_]struct { []const u8, u32, bool }{ .{ "Alpi", 1, false }, .{ "alpi", 1, false }, .{ "liguria", 4, true }, .{ "varie", 1, false } };
    for (want, top) |wnt, got| {
        try testing.expectEqualStrings(wnt[0], got.name);
        try testing.expectEqual(wnt[1], got.photos);
        try testing.expectEqual(wnt[2], got.nested);
    }

    const lig = try folders.children(gpa, &x, a, "liguria", &.{});
    defer gpa.free(lig);
    try testing.expectEqual(@as(usize, 2), lig.len);
    try testing.expectEqualStrings("cinque terre", lig[0].name);
    try testing.expectEqual(@as(u32, 2), lig[0].photos);
    try testing.expectEqualStrings("portofino", lig[1].name);
    try testing.expect(!lig[1].nested);

    // A folder with photos only: none inside; one not known: none; another place apart.
    const leaf = try folders.children(gpa, &x, a, "liguria/portofino", &.{});
    defer gpa.free(leaf);
    try testing.expectEqual(@as(usize, 0), leaf.len);
    const none = try folders.children(gpa, &x, a, "ligur", &.{});
    defer gpa.free(none);
    try testing.expectEqual(@as(usize, 0), none.len);
    const card = try folders.children(gpa, &x, b, "", &.{});
    defer gpa.free(card);
    try testing.expectEqual(@as(usize, 1), card.len);
    try testing.expectEqualStrings("DCIM", card[0].name);
    try testing.expect(card[0].nested);

    try testing.expect(folders.nested(&x, a, &.{}));
    try testing.expect(folders.nested(&x, b, &.{}));
}

test "nested: a place with photos only in its own folder has none" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const a = try x.addPlace("/flat", null);
    try put(&x, a, "1.ORF");
    try put(&x, a, "2.ORF");
    try testing.expect(!folders.nested(&x, a, &.{}));
    const c = try folders.children(gpa, &x, a, "", &.{});
    defer gpa.free(c);
    try testing.expectEqual(@as(usize, 0), c.len);
    // A place with no photos at all.
    const e = try x.addPlace("/empty", null);
    try testing.expect(!folders.nested(&x, e, &.{}));
}

test "below: inside a folder, not a name that only starts the same" {
    try testing.expectEqualStrings("a/b.ORF", folders.below("", "a/b.ORF").?);
    try testing.expectEqualStrings("b.ORF", folders.below("a", "a/b.ORF").?);
    try testing.expect(folders.below("a", "ab/b.ORF") == null);
    try testing.expect(folders.below("a", "a") == null);
    try testing.expect(folders.below("a", "a/") == null);
    try testing.expect(folders.below("a/b", "a/b.ORF") == null);
}

test "ancestors: the place's own folder first, the folder itself left out" {
    var it = folders.ancestors("a/b c/d");
    try testing.expectEqualStrings("", it.next().?);
    try testing.expectEqualStrings("a", it.next().?);
    try testing.expectEqualStrings("a/b c", it.next().?);
    try testing.expect(it.next() == null);
    var one = folders.ancestors("a");
    try testing.expectEqualStrings("", one.next().?);
    try testing.expect(one.next() == null);
    var root = folders.ancestors("");
    try testing.expect(root.next() == null);
}

test "children: out of memory leaks nothing" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const a, _ = try sample(&x);
    const Run = struct {
        fn run(al: std.mem.Allocator, ix: *const Index, place: u16) !void {
            const c = try folders.children(al, ix, place, "liguria", &.{});
            al.free(c);
        }
    };
    try testing.checkAllAllocationFailures(gpa, Run.run, .{ &x, a });
}

test "children: folders with no photo, from the listing, beside those of the index" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const a, _ = try sample(&x);
    const dirs = [_][]const u8{ "", "liguria", "liguria/portofino", "nuova", "nuova/dentro", "liguria/vuota" };
    const top = try folders.children(gpa, &x, a, "", &dirs);
    defer gpa.free(top);
    try testing.expectEqual(@as(usize, 5), top.len);
    try testing.expectEqualStrings("liguria", top[2].name);
    try testing.expectEqual(@as(u32, 4), top[2].photos);
    try testing.expectEqualStrings("nuova", top[3].name);
    try testing.expectEqual(@as(u32, 0), top[3].photos);
    try testing.expect(top[3].nested);
    const lig = try folders.children(gpa, &x, a, "liguria", &dirs);
    defer gpa.free(lig);
    try testing.expectEqual(@as(usize, 3), lig.len);
    try testing.expectEqualStrings("vuota", lig[2].name);
    const e = try x.addPlace("/empty", null);
    try testing.expect(!folders.nested(&x, e, &.{""}));
    try testing.expect(folders.nested(&x, e, &.{ "", "a" }));
}
