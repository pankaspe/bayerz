const std = @import("std");
const core = @import("bz_core");
const filter = @import("../filter.zig");
const Index = @import("../Index.zig");
const timeline = @import("../timeline.zig");
const testing = std.testing;
const gpa = testing.allocator;
const Facts = filter.Facts;

const d17 = timeline.dayFromCivil(2026, 12, 17);
const d23 = timeline.dayFromCivil(2025, 4, 23);

const photos = [_]Facts{
    .{ .name = "_C090002.ORF", .camera = "OM-1", .model = "OM-1", .lens = "12-100mm F4", .rating = 3, .edited = true, .day = d17, .iso = 200, .focal = 1000, .aperture = 40 },
    .{ .name = "_C090004.ORF", .camera = "OM-1", .lens = "12-100mm F4", .rating = 5, .mode = .high_res, .day = d17, .iso = 800, .focal = 120, .aperture = 40 },
    .{ .name = "_C090019.ORF", .camera = "OM-1", .lens = "60mm Macro", .rating = Index.rating_rejected, .mode = .bracket, .day = d17, .iso = 3200, .focal = 600, .aperture = 28 },
    .{ .name = "P1000077.RW2", .camera = "Panasonic DC-GH5M2", .model = "DC-GH5M2", .lens = "", .edited = true, .mode = .live_nd, .day = d23, .iso = 6400 },
    .{ .name = "senza_data.ORF" },
};

fn run(f: *const filter.Filter, keep: []bool) !filter.Counts {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    // Counts' lists live in the arena: the tests copy what they look at.
    errdefer arena.deinit();
    const c = try filter.apply(arena.allocator(), f, &photos, keep);
    kept_arena = arena;
    return c;
}

var kept_arena: ?std.heap.ArenaAllocator = null;

fn done() void {
    if (kept_arena) |*a| a.deinit();
    kept_arena = null;
}

test "an empty filter lets every photo through and counts every choice" {
    var f: filter.Filter = .{};
    defer f.deinit(gpa);
    try testing.expect(f.empty());
    var keep: [photos.len]bool = undefined;
    const c = try run(&f, &keep);
    defer done();
    try testing.expectEqual(@as(u32, 5), c.shown);
    for (keep) |k| try testing.expect(k);
    try testing.expectEqualSlices(u32, &.{ 5, 2, 2, 2, 1, 1 }, &c.stars);
    try testing.expectEqual(@as(u32, 1), c.rejected);
    try testing.expectEqual(@as(u32, 4), c.not_rejected);
    try testing.expectEqual(@as(u32, 2), c.edited);
    try testing.expectEqual(@as(u32, 2), c.modes.get(.single));
    try testing.expectEqual(@as(u32, 1), c.modes.get(.high_res));
    try testing.expectEqual(@as(usize, 2), c.cameras.len);
    try testing.expectEqualStrings("OM-1", c.cameras[0].text);
    try testing.expectEqual(@as(u32, 3), c.cameras[0].count);
    // Shown by the model alone, picked by the whole name.
    try testing.expectEqualStrings("Panasonic DC-GH5M2", c.cameras[1].text);
    try testing.expectEqualStrings("DC-GH5M2", c.cameras[1].label);
    // No lens known: not a choice.
    try testing.expectEqual(@as(usize, 2), c.lenses.len);
    try testing.expectEqual(@as(usize, 2), c.days.len);
    try testing.expectEqual(d17, c.days[0].day);
    try testing.expectEqual(filter.Range{ .min = 200, .max = 6400 }, c.iso);
    try testing.expectEqual(filter.Range{ .min = 120, .max = 1000 }, c.focal);
}

test "a group's counts follow the other groups, never its own" {
    var f: filter.Filter = .{};
    defer f.deinit(gpa);
    try f.cameras.toggle(gpa, "om-1");
    f.stars = 3;
    f.stars_more = true;
    var keep: [photos.len]bool = undefined;
    const c = try run(&f, &keep);
    defer done();
    try testing.expectEqualSlices(bool, &.{ true, true, false, false, false }, &keep);
    try testing.expectEqual(@as(u32, 2), c.shown);
    // The stars among the OM-1's photos: all three, whatever the stars asked.
    try testing.expectEqual(@as(u32, 3), c.stars[0]);
    try testing.expectEqual(@as(u32, 2), c.stars[3]);
    // The cameras among the photos of 3 stars or more: the GH5 II has none.
    try testing.expectEqual(@as(usize, 1), c.cameras.len);
    try testing.expectEqual(@as(u32, 2), c.cameras[0].count);
    // Modes among what both let through.
    try testing.expectEqual(@as(u32, 1), c.modes.get(.high_res));
    try testing.expectEqual(@as(u32, 0), c.modes.get(.bracket));
}

test "rejected, edited, modes, days and ranges narrow" {
    var keep: [photos.len]bool = undefined;
    {
        var f: filter.Filter = .{ .rejected = .no, .edited = .yes };
        defer f.deinit(gpa);
        _ = try run(&f, &keep);
        defer done();
        try testing.expectEqualSlices(bool, &.{ true, false, false, true, false }, &keep);
    }
    {
        var f: filter.Filter = .{};
        defer f.deinit(gpa);
        f.modes.insert(.live_nd);
        f.modes.insert(.bracket);
        _ = try run(&f, &keep);
        defer done();
        try testing.expectEqualSlices(bool, &.{ false, false, true, true, false }, &keep);
    }
    {
        var f: filter.Filter = .{ .iso = .{ .min = 800 }, .focal = .{ .max = 600 } };
        defer f.deinit(gpa);
        try f.toggleDay(gpa, d17);
        _ = try run(&f, &keep);
        defer done();
        try testing.expectEqualSlices(bool, &.{ false, true, true, false, false }, &keep);
        try testing.expectEqual(@as(usize, 3), f.active());
        try f.toggleDay(gpa, d17);
        try testing.expectEqual(@as(usize, 2), f.active());
    }
}

test "words typed: fields, comparisons, ranges, negation, any word" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const ts = try filter.terms(a, "camera:om iso>=800 -rejected \"60mm Macro\" focal=10..60 f<4 stars>=1 day=2026-12-17 mode=high_res name:_C09 edited");
    try testing.expectEqual(@as(usize, 11), ts.len);
    try testing.expectEqual(filter.Field.camera, ts[0].field);
    try testing.expectEqual(filter.Op.has, ts[0].op);
    try testing.expectEqual(filter.Op.ge, ts[1].op);
    try testing.expectEqual(@as(u32, 800), ts[1].lo);
    try testing.expect(ts[2].negated);
    try testing.expectEqual(filter.Field.rejected, ts[2].field);
    try testing.expectEqual(filter.Field.any, ts[3].field);
    try testing.expectEqualStrings("60mm Macro", ts[3].text);
    try testing.expectEqual(filter.Op.range, ts[4].op);
    try testing.expectEqual(@as(u32, 100), ts[4].lo);
    try testing.expectEqual(@as(u32, 600), ts[4].hi);
    try testing.expectEqual(@as(u32, 40), ts[5].lo);
    try testing.expectEqual(d17, ts[7].day);
    try testing.expectEqual(filter.Mode.high_res, ts[8].mode);

    try testing.expect(filter.matches(ts[0], photos[0]));
    try testing.expect(!filter.matches(ts[0], photos[3]));
    try testing.expect(filter.matches(ts[1], photos[1]));
    try testing.expect(!filter.matches(ts[1], photos[0]));
    try testing.expect(!filter.matches(ts[1], photos[4])); // ISO not known
    try testing.expect(!filter.matches(ts[2], photos[2]));
    try testing.expect(filter.matches(ts[3], photos[2]));
    try testing.expect(filter.matches(ts[4], photos[1]));
    try testing.expect(!filter.matches(ts[4], photos[0]));
    try testing.expect(filter.matches(ts[5], photos[2]));
    try testing.expect(!filter.matches(ts[5], photos[0]));
    try testing.expect(filter.matches(ts[6], photos[0]));
    try testing.expect(!filter.matches(ts[6], photos[4]));
    try testing.expect(filter.matches(ts[9], photos[2]));
    try testing.expect(filter.matches(ts[10], photos[3]));

    // Not a term: words to look for as typed.
    for ([_][]const u8{ "iso>=lots", "day=2025-02-30", "mode=nope", "stars>=9", "colour:red", "a:b", ":", "-", "\"" }) |w| {
        const t = try filter.terms(a, w);
        try testing.expectEqual(filter.Field.any, t[0].field);
    }
    try testing.expectEqual(@as(usize, 0), (try filter.terms(a, "   ")).len);
}

test "the files' kinds narrow, are counted and written" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const files = [_]Facts{ .{ .name = "a.ORF" }, .{ .name = "a.JPG", .rating = 4 }, .{ .name = "b.jpeg" }, .{ .name = "c.rw2" } };
    var keep: [files.len]bool = undefined;
    var f = try filter.read(gpa, "type=jpg");
    defer f.deinit(gpa);
    try testing.expectEqual(@as(usize, 1), f.active());
    const c = try filter.apply(arena.allocator(), &f, &files, &keep);
    try testing.expectEqualSlices(bool, &.{ false, true, true, false }, &keep);
    try testing.expectEqual(@as(u32, 2), c.kinds.get(.jpg));
    try testing.expectEqual(@as(u32, 2), c.kinds.get(.raw));
    try testing.expect(c.given.contains(.raw) and c.given.contains(.jpg) and !c.given.contains(.other));
    // The other groups count what the kind lets through.
    try testing.expectEqual(@as(u32, 1), c.stars[4]);
    try testing.expectEqual(@as(u32, 2), c.stars[0]);
    f.kinds.insert(.raw);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try filter.write(&f, &out.writer);
    try testing.expectEqualStrings("type=raw,jpg", out.written());
    var g = try filter.read(gpa, out.written());
    defer g.deinit(gpa);
    try testing.expect(f.eql(&g));
    // A RAW not read yet is a RAW; an unknown kind is a word.
    try testing.expect(try filter.passesByName(arena.allocator(), &f, "x.3FR"));
    f.kinds.remove(.raw);
    try testing.expect(!try filter.passesByName(arena.allocator(), &f, "x.3FR"));
    var h = try filter.read(gpa, "type=gif");
    defer h.deinit(gpa);
    try testing.expectEqualStrings("type=gif", h.text.items);
}

test "a RAW with its JPEG is of both kinds, one photo" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const files = [_]Facts{ .{ .name = "a.ORF", .jpeg = true }, .{ .name = "b.ORF" } };
    var keep: [files.len]bool = undefined;
    for ([_][]const u8{ "type=jpg", "type=raw", "type=raw,jpg" }, [_][2]bool{ .{ true, false }, .{ true, true }, .{ true, true } }) |line, want| {
        var f = try filter.read(gpa, line);
        defer f.deinit(gpa);
        const c = try filter.apply(arena.allocator(), &f, &files, &keep);
        try testing.expectEqualSlices(bool, &want, &keep);
        try testing.expectEqual(@as(u32, 1), c.kinds.get(.jpg));
        try testing.expectEqual(@as(u32, 2), c.kinds.get(.raw));
        try testing.expectEqual(@as(u32, 2), c.any_kind);
        try testing.expectEqual(@as(u32, 2), c.total);
    }
}

test "the typed words narrow with the chosen" {
    var f: filter.Filter = .{};
    defer f.deinit(gpa);
    try f.setText(gpa, "macro");
    var keep: [photos.len]bool = undefined;
    const c = try run(&f, &keep);
    defer done();
    try testing.expectEqualSlices(bool, &.{ false, false, true, false, false }, &keep);
    try testing.expectEqual(@as(u32, 1), c.stars[0]);
}

test "a filter written as a line reads back the same" {
    var f: filter.Filter = .{ .stars = 2, .stars_more = true, .rejected = .no, .edited = .yes, .iso = .{ .min = 200, .max = 6400 }, .focal = .{ .min = 125 } };
    defer f.deinit(gpa);
    f.modes.insert(.high_res);
    f.modes.insert(.focus_stack);
    try f.cameras.add(gpa, "OM Digital Solutions OM-1");
    try f.lenses.add(gpa, "M.Zuiko 12-40mm F2.8 PRO");
    try f.toggleDay(gpa, d23);
    try f.setText(gpa, "iso>=800 alpi");
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try filter.write(&f, &out.writer);
    try testing.expectEqualStrings("stars>=2 -rejected edited mode=high_res,focus_stack camera=\"OM Digital Solutions OM-1\" lens=\"M.Zuiko 12-40mm F2.8 PRO\" day=2025-04-23 iso=200..6400 focal=12.5.. iso>=800 alpi", out.written());
    var g = try filter.read(gpa, out.written());
    defer g.deinit(gpa);
    try testing.expect(f.eql(&g));
    var h = try g.clone(gpa);
    defer h.deinit(gpa);
    try testing.expect(h.eql(&f));
    h.clear(gpa);
    try testing.expect(h.empty());
}

test "stars asked exactly by default, or that many and more" {
    var keep: [photos.len]bool = undefined;
    var f: filter.Filter = .{ .stars = 3 };
    defer f.deinit(gpa);
    const c = try run(&f, &keep);
    defer done();
    try testing.expectEqualSlices(bool, &.{ true, false, false, false, false }, &keep);
    // Each count exact, whatever is asked: 3 none (the rejected among them), one of 3, one of 5.
    try testing.expectEqualSlices(u32, &.{ 3, 0, 0, 1, 0, 1 }, &c.stars_exact);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try filter.write(&f, &out.writer);
    try testing.expectEqualStrings("stars=3", out.written());
    var g = try filter.read(gpa, out.written());
    defer g.deinit(gpa);
    try testing.expect(f.eql(&g) and !g.stars_more);
    // And more: the 5 too; a line saved before (`stars>=3`) reads so.
    var h = try filter.read(gpa, "stars>=3");
    defer h.deinit(gpa);
    try testing.expect(h.stars == 3 and h.stars_more);
    try testing.expect(!f.eql(&h));
    done();
    _ = try run(&h, &keep);
    try testing.expectEqualSlices(bool, &.{ true, true, false, false, false }, &keep);
}

test "a picked text toggles, any case, and stays within bounds" {
    var p: filter.Picks = .{};
    defer p.deinit(gpa);
    try p.toggle(gpa, "OM-1");
    try testing.expect(p.has("om-1"));
    try p.toggle(gpa, "om-1");
    try testing.expect(!p.has("OM-1"));
    for (0..filter.max_picks + 5) |i| {
        var buf: [8]u8 = undefined;
        try p.add(gpa, try std.fmt.bufPrint(&buf, "c{d}", .{i}));
    }
    try testing.expectEqual(@as(usize, filter.max_picks), p.items.items.len);
    try p.add(gpa, "");
    try testing.expectEqual(@as(usize, filter.max_picks), p.items.items.len);
}

fn readOne(a: std.mem.Allocator, bytes: []const u8) !void {
    var f = try filter.read(a, bytes);
    defer f.deinit(a);
    var arena: std.heap.ArenaAllocator = .init(a);
    defer arena.deinit();
    var keep: [photos.len]bool = undefined;
    _ = try filter.apply(arena.allocator(), &f, &photos, &keep);
    var out: std.Io.Writer.Allocating = .init(a);
    defer out.deinit();
    // A writer in memory fails only for want of it.
    filter.write(&f, &out.writer) catch return error.OutOfMemory;
    // What was written reads back the same.
    var g = try filter.read(a, out.written());
    defer g.deinit(a);
    if (!f.eql(&g)) return error.NotTheSame;
}

test "ISO speeds picked: any of them, kept in order, counted with every speed listed" {
    var f: filter.Filter = .{};
    defer f.deinit(gpa);
    try f.toggleIso(gpa, 3200);
    try f.toggleIso(gpa, 200);
    try f.toggleIso(gpa, 0);
    try testing.expectEqualSlices(u32, &.{ 200, 3200 }, f.isos.items);
    var keep: [photos.len]bool = undefined;
    {
        const c = try run(&f, &keep);
        defer done();
        try testing.expectEqualSlices(bool, &.{ true, false, true, false, false }, &keep);
        // Every speed listed, lowest first, counted as if the ISO group were let go.
        try testing.expectEqual(@as(usize, 4), c.isos.len);
        try testing.expectEqual(@as(u32, 200), c.isos[0].value);
        try testing.expectEqual(@as(u32, 1), c.isos[3].count);
        // Focal lengths listed lowest first, counted among the photos the ISO picks let through.
        try testing.expectEqual(@as(usize, 3), c.focals.len);
        try testing.expectEqual(@as(u32, 120), c.focals[0].value);
        try testing.expectEqual(@as(u32, 0), c.focals[0].count);
        try testing.expectEqual(@as(u32, 1), c.focals[1].count);
    }
    f.rejected = .no;
    {
        const c = try run(&f, &keep);
        defer done();
        // A speed whose photos are all turned away by another group: listed, none.
        try testing.expectEqual(@as(u32, 3200), c.isos[2].value);
        try testing.expectEqual(@as(u32, 0), c.isos[2].count);
    }
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try filter.write(&f, &out.writer);
    try testing.expectEqualStrings("-rejected iso=200,3200", out.written());
    var g = try filter.read(gpa, out.written());
    defer g.deinit(gpa);
    try testing.expect(f.eql(&g));
    try f.toggleIso(gpa, 200);
    try testing.expectEqualSlices(u32, &.{3200}, f.isos.items);
    f.clear(gpa);
    try testing.expect(f.empty());

    // Typed: a list of speeds, any of them.
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const ts = try filter.terms(arena.allocator(), "iso=800,6400 iso=8x,1");
    try testing.expect(filter.matches(ts[0], photos[1]));
    try testing.expect(filter.matches(ts[0], photos[3]));
    try testing.expect(!filter.matches(ts[0], photos[0]));
    try testing.expectEqual(filter.Field.any, ts[1].field);
}

test "reading and applying a line survives every allocation failing" {
    try core.testing.expectAllocationFailureSafe(readOne, "stars>=2 -rejected mode=hdr camera=\"OM-1\" day=2026-12-17 iso=..3200 iso=200,400 foo");
}

test "fuzz: filter line" {
    try core.testing.fuzzParser(readOne, &.{ "type=raw,jpg,other", "stars>=3 edited camera=\"OM-1\" iso=200..6400 focal=12..100", "mode=live_nd,bracket -rejected day=2025-04-23 \"a b\"", "iso=200,400,800 iso=1,2" });
}

test "a file only its name is known of passes by its name alone" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "", "dsf", "-orf", "name=_dsf2161.raf" }) |line| {
        var f = try filter.read(gpa, line);
        defer f.deinit(gpa);
        try testing.expect(try filter.passesByName(a, &f, "_DSF2161.RAF"));
    }
    for ([_][]const u8{ "orf", "-rejected", "stars=0", "iso=200", "dsf edited", "-dsf" }) |line| {
        var f = try filter.read(gpa, line);
        defer f.deinit(gpa);
        try testing.expect(!try filter.passesByName(a, &f, "_DSF2161.RAF"));
    }
}

const tagged_photos = [_]Facts{
    .{ .name = "a.ORF", .tags = "alba\nMonte Rosa", .rating = 3 },
    .{ .name = "b.ORF", .tags = "Alba" },
    .{ .name = "c.ORF", .tags = "città" },
    .{ .name = "d.ORF" },
};

fn passed(line: []const u8) ![4]bool {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var f = try filter.read(gpa, line);
    defer f.deinit(gpa);
    var keep: [4]bool = undefined;
    _ = try filter.apply(arena.allocator(), &f, &tagged_photos, &keep);
    return keep;
}

test "tags: any of those picked, with the other groups; typed; none at all" {
    try testing.expectEqual([4]bool{ true, true, false, false }, try passed("tag=\"ALBA\""));
    try testing.expectEqual([4]bool{ true, false, true, false }, try passed("tag=\"monte rosa\" tag=\"CITTÀ\""));
    try testing.expectEqual([4]bool{ true, false, false, false }, try passed("tag=\"alba\" stars>=1"));
    try testing.expectEqual([4]bool{ false, false, false, true }, try passed("-tagged"));
    try testing.expectEqual([4]bool{ true, true, true, false }, try passed("tagged"));
    try testing.expectEqual([4]bool{ true, false, false, false }, try passed("rosa"));
    try testing.expectEqual([4]bool{ true, false, false, false }, try passed("tag:alba tag:rosa"));
    try testing.expectEqual([4]bool{ false, false, true, true }, try passed("-tag:alba"));
    try testing.expectEqual([4]bool{ false, false, false, false }, try passed("tag:\xff"));
}

test "tags counted whatever their capitals, most photos first" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var f: filter.Filter = .{};
    defer f.deinit(gpa);
    var keep: [4]bool = undefined;
    const c = try filter.apply(arena.allocator(), &f, &tagged_photos, &keep);
    try testing.expect(c.given_tags);
    try testing.expectEqual(@as(usize, 3), c.tags.len);
    try testing.expectEqualStrings("alba", c.tags[0].text);
    try testing.expectEqual(@as(u32, 2), c.tags[0].count);
    try testing.expectEqual(@as(u32, 1), c.untagged);
    // Its own choice does not lower the others' counts.
    try f.tags.toggle(gpa, "Alba");
    const d = try filter.apply(arena.allocator(), &f, &tagged_photos, &keep);
    try testing.expectEqual(@as(u32, 2), d.shown);
    try testing.expectEqual(@as(usize, 3), d.tags.len);
}

test "a filter of tags as a line and back" {
    for ([_][]const u8{ "tag=\"Monte Rosa\" tag=\"città\"", "-tagged", "stars>=3 tag=\"alba\" rosa" }) |line| {
        var f = try filter.read(gpa, line);
        defer f.deinit(gpa);
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try filter.write(&f, &out.writer);
        try testing.expectEqualStrings(line, out.written());
        var g = try f.clone(gpa);
        defer g.deinit(gpa);
        try testing.expect(f.eql(&g));
        g.clear(gpa);
        try testing.expect(g.empty());
    }
}
