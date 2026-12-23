const std = @import("std");
const library = @import("bz_library");
const sources = @import("../sources.zig");
const Index = library.Index;
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

/// Seconds of 12:00 on a civil date.
fn at(year: i32, month: u8, day: u8) i64 {
    return library.timeline.dayFromCivil(year, month, day) * 86400 + 12 * 3600;
}

test "years and months counted from the index, newest first; places counted; undated apart" {
    var x = try Index.init(gpa);
    defer x.deinit();
    const a = try x.addPlace("/data", null);
    const b = try x.addPlace("/ext", null);
    _ = try x.put(.{ .place = a, .path = "1.ORF", .size = 1, .mtime = 0, .head = 0, .taken = at(2025, 4, 23) });
    _ = try x.put(.{ .place = a, .path = "2.ORF", .size = 1, .mtime = 0, .head = 0, .taken = at(2025, 4, 2) });
    _ = try x.put(.{ .place = a, .path = "3.ORF", .size = 1, .mtime = 0, .head = 0, .taken = at(2026, 7, 23) });
    _ = try x.put(.{ .place = b, .path = "4.ORF", .size = 1, .mtime = 0, .head = 0, .taken = at(2025, 12, 31) });
    _ = try x.put(.{ .place = b, .path = "5.ORF", .size = 1, .mtime = 0, .head = 0 });
    var st = try sources.State.init(gpa, io, null);
    defer st.deinit();
    try st.count(&x);
    try testing.expectEqual(@as(usize, 2), st.years.len);
    try testing.expectEqual(@as(i32, 2026), st.years[0].year);
    try testing.expectEqual(@as(usize, 1), st.years[0].count);
    try testing.expectEqual(@as(i32, 2025), st.years[1].year);
    try testing.expectEqual(@as(usize, 3), st.years[1].count);
    try testing.expectEqual(@as(usize, 2), st.years[1].months.len);
    try testing.expectEqual(sources.monthKey(at(2025, 12, 1)), st.years[1].months[0].key);
    try testing.expectEqual(@as(usize, 2), st.years[1].months[1].count);
    try testing.expectEqual(@as(usize, 1), st.undated);
    try testing.expectEqualSlices(usize, &.{ 3, 2 }, st.place_counts);
}

test "marked paths follow the marked photos; a gallery let go of moves the last one used" {
    var st = try sources.State.init(gpa, io, null);
    defer st.deinit();
    _ = try st.set.add(gpa, 0, &.{.{ .path = "/a.ORF" }});
    try testing.expect((try st.markedPaths()).contains("/a.ORF"));
    _ = st.set.take(gpa, 0, &.{"/a.ORF"});
    try testing.expect(!(try st.markedPaths()).contains("/a.ORF"));
    _ = try st.set.create(gpa, "A");
    const b = try st.set.create(gpa, "B");
    st.last = b;
    st.removed(1);
    try testing.expectEqual(@as(?usize, 1), st.last);
    st.removed(1);
    try testing.expectEqual(@as(?usize, null), st.last);
}

test "the galleries' tab shown while photos are dragged, the one chosen otherwise" {
    var st = try sources.State.init(gpa, io, null);
    defer st.deinit();
    try testing.expectEqual(sources.Tab.folders, sources.shownTab(&st, false));
    try testing.expectEqual(sources.Tab.galleries, sources.shownTab(&st, true));
    st.tab = .dates;
    try testing.expectEqual(sources.Tab.dates, sources.shownTab(&st, false));
    try testing.expectEqual(sources.Tab.galleries, sources.shownTab(&st, true));
}

fn photo(x: *Index, place: u16, path: []const u8) !void {
    _ = try x.put(.{ .place = place, .path = path, .size = 1, .mtime = 0, .head = 0 });
}

fn treeIndex(x: *Index) !void {
    const a = try x.addPlace("/data/foto", null);
    const b = try x.addPlace("/card", null);
    try photo(x, a, "top.ORF");
    try photo(x, a, "liguria/a.ORF");
    try photo(x, a, "liguria/cinque terre/b.ORF");
    try photo(x, a, "liguria/portofino/c.ORF");
    try photo(x, a, "varie/d.ORF");
    try photo(x, b, "e.ORF");
}

fn shape(st: *const sources.State, out: []u8) []const u8 {
    // Each row as depth, a mark (+ closed with folders inside, - open, . none), its name.
    var w: std.Io.Writer = .fixed(out);
    for (st.rows) |r| w.print("{d}{s}{s};", .{ r.depth, if (r.open) "-" else if (r.nested) "+" else ".", if (r.depth == 0) "@" else r.name() }) catch unreachable;
    return w.buffered();
}

test "tree: places closed at first, a folder opened shows the ones inside, from the index" {
    var x = try Index.init(gpa);
    defer x.deinit();
    try treeIndex(&x);
    var st = try sources.State.init(gpa, io, null);
    defer st.deinit();
    var buf: [256]u8 = undefined;
    try st.tree(&x);
    try testing.expectEqualStrings("0+@;0.@;", shape(&st, &buf));
    try st.fold(st.rows[0].key, true);
    try st.tree(&x);
    try testing.expectEqualStrings("0-@;1+liguria;1.varie;0.@;", shape(&st, &buf));
    try testing.expectEqual(@as(usize, 3), st.rows[1].photos);
    try st.fold(st.rows[1].key, true);
    try st.tree(&x);
    try testing.expectEqualStrings("0-@;1-liguria;2.cinque terre;2.portofino;1.varie;0.@;", shape(&st, &buf));
    try testing.expectEqualStrings("liguria/portofino", st.rows[3].inside);
    // The place closed: the ones inside out of sight, their state kept for when it opens.
    try st.fold(st.rows[0].key, false);
    try st.tree(&x);
    try testing.expectEqualStrings("0+@;0.@;", shape(&st, &buf));
    try st.fold(st.rows[0].key, true);
    try st.tree(&x);
    try testing.expectEqualStrings("0-@;1-liguria;2.cinque terre;2.portofino;1.varie;0.@;", shape(&st, &buf));
    // The pinned folders alone.
    st.setPinnedOnly(true);
    try st.tree(&x);
    try testing.expectEqualStrings("0.@;0.@;", shape(&st, &buf));
}

test "tree: a folder shown opens the ones holding it; the deepest row in sight lit" {
    var x = try Index.init(gpa);
    defer x.deinit();
    try treeIndex(&x);
    var st = try sources.State.init(gpa, io, null);
    defer st.deinit();
    var buf: [256]u8 = undefined;
    try st.reveal(&x, 0, "liguria/portofino");
    try st.tree(&x);
    try testing.expectEqualStrings("0-@;1-liguria;2.cinque terre;2.portofino;1.varie;0.@;", shape(&st, &buf));
    try testing.expectEqual(@as(?usize, 3), sources.litRow(st.rows, 0, "liguria/portofino"));
    try testing.expectEqual(@as(?usize, 0), sources.litRow(st.rows, 0, ""));
    try testing.expectEqual(@as(?usize, 5), sources.litRow(st.rows, 1, ""));
    // Closed above it: the folder holding it in sight is lit.
    try st.fold(st.rows[1].key, false);
    try st.tree(&x);
    try testing.expectEqual(@as(?usize, 1), sources.litRow(st.rows, 0, "liguria/portofino"));
    // Not a name that only starts the same; a place out of range is ignored.
    try testing.expectEqual(@as(?usize, 0), sources.litRow(st.rows, 0, "ligurian"));
    try st.reveal(&x, 9, "a/b");
}

test "tree keys: up and down move, left closes or goes up, right opens or goes in" {
    var x = try Index.init(gpa);
    defer x.deinit();
    try treeIndex(&x);
    var st = try sources.State.init(gpa, io, null);
    defer st.deinit();
    try st.reveal(&x, 0, "liguria/portofino");
    try st.tree(&x);
    // 0 place, 1 liguria (open), 2 cinque terre, 3 portofino, 4 varie, 5 card.
    const rows = st.rows;
    try testing.expectEqual(@as(?usize, 2), sources.treeStep(rows, 3, .up).?.to);
    try testing.expectEqual(@as(?usize, 4), sources.treeStep(rows, 3, .down).?.to);
    try testing.expectEqual(@as(?usize, 5), sources.treeStep(rows, 5, .down).?.to);
    try testing.expectEqual(@as(?usize, 0), sources.treeStep(rows, 0, .up).?.to);
    try testing.expectEqual(@as(?usize, 1), sources.treeStep(rows, 3, .left).?.to);
    try testing.expectEqual(@as(?bool, false), sources.treeStep(rows, 1, .left).?.fold);
    try testing.expectEqual(@as(?usize, 2), sources.treeStep(rows, 1, .right).?.to);
    try testing.expectEqual(@as(?usize, 4), sources.treeStep(rows, 4, .right).?.to);
    try testing.expectEqual(@as(?usize, 5), sources.treeStep(rows, 5, .left).?.to);
    try testing.expectEqual(@as(?usize, 0), sources.treeStep(rows, 4, .home).?.to);
    try testing.expectEqual(@as(?usize, 5), sources.treeStep(rows, 1, .end).?.to);
    try testing.expect(sources.treeStep(rows, 1, .a) == null);
    try testing.expect(sources.treeStep(rows, 9, .up) == null);
    try st.fold(rows[1].key, false);
    try st.tree(&x);
    try testing.expectEqual(@as(?bool, true), sources.treeStep(st.rows, 1, .right).?.fold);
}

test "tree: out of memory leaks nothing" {
    var x = try Index.init(gpa);
    defer x.deinit();
    try treeIndex(&x);
    const Run = struct {
        fn run(al: std.mem.Allocator, ix: *const Index) !void {
            var st = try sources.State.init(al, io, null);
            defer st.deinit();
            try st.reveal(ix, 0, "liguria/portofino");
            try st.tree(ix);
        }
    };
    try testing.checkAllAllocationFailures(gpa, Run.run, .{&x});
}

test "two windows' marks are both kept; a file of a newer Bayerz is never written over" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(dir);
    {
        var a = try sources.State.init(gpa, io, dir);
        defer a.deinit();
        var b = try sources.State.init(gpa, io, dir);
        defer b.deinit();
        _ = try a.set.add(gpa, 0, &.{.{ .path = "/a.ORF" }});
        a.unsaved = true;
        try testing.expect(a.store(io));
        _ = try b.set.add(gpa, 0, &.{.{ .path = "/b.ORF" }});
        b.unsaved = true;
        try testing.expect(b.store(io));
        try testing.expect(b.set.isMarked("/a.ORF") and !b.unsaved);
        // Unmarked in the first window: gone from both.
        _ = a.set.take(gpa, 0, &.{"/a.ORF"});
        a.unsaved = true;
        try testing.expect(a.store(io));
    }
    {
        var c = try sources.State.init(gpa, io, dir);
        defer c.deinit();
        try testing.expect(c.set.isMarked("/b.ORF") and !c.set.isMarked("/a.ORF"));
    }
    const newer = "bayerz-galleries 2\nmarked\nsomething new\n";
    try tmp.dir.writeFile(io, .{ .sub_path = "galleries.txt", .data = newer });
    var d = try sources.State.init(gpa, io, dir);
    defer d.deinit();
    _ = try d.set.add(gpa, 0, &.{.{ .path = "/a.ORF" }});
    d.unsaved = true;
    try testing.expect(!d.store(io));
    d.storeLast(io);
    const still = try tmp.dir.readFileAlloc(io, "galleries.txt", gpa, .limited(1 << 10));
    defer gpa.free(still);
    try testing.expectEqualStrings(newer, still);
}

test "a change that cannot be written is tried again at the end" {
    if (@import("builtin").os.tag != .linux or std.os.linux.getuid() == 0) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(dir);
    var st = try sources.State.init(gpa, io, dir);
    defer st.deinit();
    try std.Io.Dir.cwd().setFilePermissions(io, dir, .fromMode(0o500), .{});
    _ = try st.set.add(gpa, 0, &.{.{ .path = "/a.ORF" }});
    st.unsaved = true;
    _ = st.store(io);
    try testing.expect(st.unsaved);
    try std.Io.Dir.cwd().setFilePermissions(io, dir, .fromMode(0o700), .{});
    st.storeLast(io);
    try testing.expect(!st.unsaved);
    try tmp.dir.access(io, "galleries.txt", .{});
}
