const std = @import("std");
const Index = @import("../Index.zig");
const timeline = @import("../timeline.zig");
const testing = std.testing;
const gpa = testing.allocator;

const h: i64 = 3600;

fn put(x: *Index, place: u16, path: []const u8, taken: i64) !void {
    _ = try x.put(.{ .place = place, .path = path, .size = 1, .mtime = 0, .head = 0, .taken = taken });
}

fn names(x: *const Index, t: timeline.Timeline, o: timeline.Outing, out: [][]const u8) [][]const u8 {
    for (t.order[o.first..][0..o.count], 0..) |i, k| out[k] = x.photos.items[i].path;
    return out[0..o.count];
}

test "outings: a gap of three hours starts one, the newest first, each in shooting order" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const a = try x.addPlace("/data", null);
    const b = try x.addPlace("/card", null);
    const day = 20_000 * std.time.s_per_day;
    // Morning outing over two folders, most in Alpi.
    try put(&x, a, "Alpi/3.ORF", day + 9 * h + 20);
    try put(&x, a, "Alpi/1.ORF", day + 9 * h);
    try put(&x, b, "DCIM/2.ORF", day + 9 * h + 10);
    try put(&x, a, "Alpi/4.ORF", day + 11 * h + 59 * 60);
    // Evening: just over three hours after the last.
    try put(&x, a, "Sera/5.ORF", day + 15 * h);
    try put(&x, a, "Sera/6.ORF", day + 15 * h + 1);
    // No date.
    try put(&x, b, "z.RW2", Index.no_time);
    try put(&x, a, "a.ORF", Index.no_time);
    var t = try timeline.build(gpa, &x);
    defer t.deinit(gpa);
    try testing.expectEqual(@as(usize, 3), t.outings.len);
    var buf: [8][]const u8 = undefined;
    const evening = t.outings[0];
    try testing.expectEqual(@as(u32, 2), evening.count);
    try testing.expectEqualStrings("Sera", evening.folder);
    try testing.expectEqual(day + 15 * h, evening.start);
    const morning = t.outings[1];
    const m = names(&x, t, morning, &buf);
    try testing.expectEqual(@as(usize, 4), m.len);
    for ([_][]const u8{ "Alpi/1.ORF", "DCIM/2.ORF", "Alpi/3.ORF", "Alpi/4.ORF" }, m) |want, got| try testing.expectEqualStrings(want, got);
    try testing.expectEqualStrings("Alpi", morning.folder);
    try testing.expectEqual(a, morning.place);
    try testing.expectEqual(day + 11 * h + 59 * 60, morning.end);
    const undated = t.outings[2];
    try testing.expect(!undated.dated());
    const u = names(&x, t, undated, &buf);
    try testing.expectEqualStrings("a.ORF", u[0]);
    try testing.expectEqualStrings("z.RW2", u[1]);
    try testing.expectEqualStrings("", undated.folder);
}

test "outings: exactly three hours apart are two; an empty index has none" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    var empty = try timeline.build(gpa, &x);
    empty.deinit(gpa);
    const a = try x.addPlace("/data", null);
    try put(&x, a, "1.ORF", 1000);
    try put(&x, a, "2.ORF", 1000 + 3 * h - 1);
    try put(&x, a, "3.ORF", 1000 + 6 * h - 1);
    // Dates far apart do not overflow.
    try put(&x, a, "far.ORF", std.math.maxInt(i64));
    try put(&x, a, "before.ORF", std.math.minInt(i64) + 1);
    var t = try timeline.build(gpa, &x);
    defer t.deinit(gpa);
    try testing.expectEqual(@as(usize, 4), t.outings.len);
    try testing.expectEqual(@as(u32, 1), t.outings[1].count);
    try testing.expectEqual(@as(u32, 2), t.outings[2].count);
    for (t.outings) |o| try testing.expect(o.dated());
}

test "outings: out of memory fails cleanly" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    const a = try x.addPlace("/data", null);
    try put(&x, a, "a/1.ORF", 10);
    try put(&x, a, "b/2.ORF", 20 + 4 * h);
    try put(&x, a, "3.ORF", Index.no_time);
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(al: std.mem.Allocator, ix: *const Index) !void {
            var t = try timeline.build(al, ix);
            t.deinit(al);
        }
    }.run, .{&x});
}

test "days: calendar dates both ways, weekdays" {
    const d = timeline.dayFromCivil(2026, 12, 19);
    const c = timeline.civil(d);
    try testing.expectEqual(@as(i32, 2026), c.year);
    try testing.expectEqual(@as(u8, 12), c.month);
    try testing.expectEqual(@as(u8, 19), c.day);
    // A Saturday.
    try testing.expectEqual(@as(u3, 5), c.weekday);
    try testing.expectEqual(@as(i64, 0), timeline.dayFromCivil(1970, 1, 1));
    try testing.expectEqual(@as(u3, 3), timeline.civil(0).weekday);
    // Leap day, and before 1970.
    const leap = timeline.civil(timeline.dayFromCivil(2024, 2, 29));
    try testing.expectEqual(@as(u8, 2), leap.month);
    try testing.expectEqual(@as(u8, 29), leap.day);
    const old = timeline.civil(timeline.dayFromCivil(1969, 12, 31));
    try testing.expectEqual(@as(i32, 1969), old.year);
    try testing.expectEqual(@as(i64, -1), timeline.dayOf(-1));
    var day: i64 = -800_000;
    while (day < 800_000) : (day += 997) {
        const x = timeline.civil(day);
        try testing.expectEqual(day, timeline.dayFromCivil(x.year, x.month, x.day));
    }
}

test "days: named from today" {
    const today = timeline.dayFromCivil(2026, 12, 19);
    try testing.expectEqual(timeline.Title.today, timeline.title(today, today));
    try testing.expectEqual(timeline.Title.yesterday, timeline.title(today - 1, today));
    try testing.expectEqual(timeline.Title.weekday, timeline.title(today - 6, today));
    try testing.expectEqual(timeline.Title.date, timeline.title(today - 7, today));
    try testing.expectEqual(timeline.Title.date_year, timeline.title(timeline.dayFromCivil(2025, 12, 31), today));
    // A camera's clock ahead of today.
    try testing.expectEqual(timeline.Title.date, timeline.title(today + 2, today));
}
