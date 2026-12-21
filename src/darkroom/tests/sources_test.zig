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
