const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const Ui = @import("bz_ui").Ui;
const tagging = @import("../tagging.zig");
const gpa = testing.allocator;

test "the box's rows: the photos' tags first, then the others, by what is typed" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const known = [_][]const u8{ "roccia", "Alba", "Monte Rosa", "cresta" };
    const of = [_][]const u8{ "cresta\nMonte Rosa", "Monte Rosa" };
    const all = try tagging.rowsOf(a, "cresta\nMonte Rosa", &known, "", &of);
    try testing.expectEqual(@as(usize, 4), all.len);
    try testing.expectEqualStrings("cresta", all[0].tag);
    try testing.expectEqual(@as(usize, 1), all[0].count);
    try testing.expectEqual(@as(usize, 2), all[1].count);
    try testing.expectEqualStrings("Alba", all[2].tag);
    try testing.expectEqual(@as(usize, 0), all[2].count);
    // What is typed after the last comma narrows.
    const some = try tagging.rowsOf(a, "cresta\nMonte Rosa", &known, "alba, RO", &of);
    try testing.expectEqual(@as(usize, 2), some.len);
    try testing.expectEqualStrings("Monte Rosa", some[0].tag);
    try testing.expectEqualStrings("roccia", some[1].tag);
}

test "a tag typed takes the spelling the Library has" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    try testing.expectEqualStrings("Alba\nmare", try tagging.spelled(arena.allocator(), "alba\nmare", &.{ "Alba", "roccia" }));
}

test "the arrows go from the line down the rows and back" {
    try testing.expectEqual(@as(?usize, 0), tagging.moved(null, 3, true));
    try testing.expectEqual(@as(?usize, null), tagging.moved(null, 3, false));
    try testing.expectEqual(@as(?usize, 2), tagging.moved(2, 3, true));
    try testing.expectEqual(@as(?usize, null), tagging.moved(0, 3, false));
    try testing.expectEqual(@as(?usize, null), tagging.moved(5, 0, true));
    try testing.expectEqual(@as(?usize, 1), tagging.moved(9, 2, false));
}

test "the box keeps its photos and frees them" {
    var st: tagging.State = .{};
    defer st.deinit(gpa);
    try st.open(gpa, &.{ "/a.ORF", "/b.ORF" }, "alba");
    try st.open(gpa, &.{"/c.ORF"}, "");
    try testing.expectEqualStrings("/c.ORF", st.box.?.paths[0]);
}

const Box = struct {
    ui: Ui,
    st: tagging.State = .{},
    set: []const u8,
    now: u64 = 0,
    add: std.ArrayList(u8) = .empty,
    remove: std.ArrayList(u8) = .empty,

    fn run(d: *Box) !void {
        var n: u32 = 0;
        while (d.ui.needsFrame(d.now)) : (n += 1) {
            if (n > 16) return error.NeverSettles;
            try d.ui.begin(d.now);
            const c = try tagging.box(&d.ui, &d.st, gpa, .{ .area = .{ .w = 800, .h = 600 }, .known = &.{ "alba", "Roccia" }, .of = &.{d.set} });
            if (c) |x| {
                try d.add.appendSlice(gpa, x.add);
                try d.remove.appendSlice(gpa, x.remove);
            }
            _ = try d.ui.end();
        }
    }

    fn send(d: *Box, kind: platform.event.Kind) !void {
        d.now += 10 * std.time.ns_per_ms;
        try d.ui.feed(&.{.{ .time = d.now, .kind = kind }});
        try d.run();
    }

    fn key(d: *Box, k: platform.Key) !void {
        try d.send(.{ .key = .{ .key = k, .action = .press, .mods = .{} } });
    }

    fn typed(d: *Box, s: []const u8) !void {
        var it = platform.text.Pieces.init(s);
        while (it.next()) |p| try d.send(.{ .text = p });
    }

    /// What was asked since the last look.
    fn expectAsked(d: *Box, add: []const u8, remove: []const u8) !void {
        try testing.expectEqualStrings(add, d.add.items);
        try testing.expectEqualStrings(remove, d.remove.items);
        d.add.clearRetainingCapacity();
        d.remove.clearRetainingCapacity();
    }
};

test "the box by keys: a tag typed, one taken by the arrows, one refused, Escape" {
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Box = .{ .ui = .init(gpa, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(800, 600, .one), .{}), .set = "alba" };
    defer d.ui.deinit();
    defer d.st.deinit(gpa);
    defer d.add.deinit(gpa);
    defer d.remove.deinit(gpa);
    try d.st.open(gpa, &.{"/a.ORF"}, "alba");
    d.ui.requestFrame();
    try d.run();
    // Typed: with the spelling already known.
    try d.typed("roccia, neve");
    try d.key(.enter);
    try d.expectAsked("neve\nRoccia", "");
    try testing.expectEqual(@as(usize, 0), d.st.box.?.edit.len);
    // The first row is a tag the photo has: taken away.
    try d.key(.down);
    try d.key(.enter);
    try d.expectAsked("", "alba");
    // Past the longest a tag can be: said, nothing asked.
    try d.typed("abcdefghijklmnopqrstuvwxyzabcdefghi");
    try d.key(.enter);
    try d.expectAsked("", "");
    try testing.expect(d.st.box.?.problem != null);
    try d.key(.escape);
    if (d.st.box != null) try d.key(.escape);
    try testing.expect(d.st.box == null);
}

test "a photo's tags with what is still to write, in the order asked" {
    const rating = @import("../rating.zig");
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const items = [_]rating.Item{
        .{ .path = try a.dupe(u8, "/a.ORF"), .add = try a.dupe(u8, "neve") },
        .{ .path = try a.dupe(u8, "/b.ORF"), .add = try a.dupe(u8, "mare") },
        .{ .path = try a.dupe(u8, "/a.ORF"), .rating = .three },
        .{ .path = try a.dupe(u8, "/a.ORF"), .add = try a.dupe(u8, "alba"), .remove = try a.dupe(u8, "Neve") },
    };
    try testing.expectEqualStrings("alba\ncresta", try rating.tagsAfter(a, "cresta", "/a.ORF", &items));
    try testing.expectEqualStrings("cresta", try rating.tagsAfter(a, "cresta", "/c.ORF", &items));
}
