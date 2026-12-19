//! The index's photos in time: grouped into outings, a new one after `gap` without photos,
//! the newest outing first and each one's photos in the order they were taken; photos with no
//! date last. Each outing is named by the folder most of its photos are in. Days are the
//! camera's clock's (the time EXIF writes, no zone), so a day is the one on the camera.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Index = @import("Index.zig");

/// Hours without photos that end an outing.
pub const gap: i64 = 3 * 3600;

pub const Outing = struct {
    /// Its photos: `order[first..][0..count]`.
    first: u32,
    count: u32,
    /// When its first and last photos were taken; `Index.no_time` for the photos with no date.
    start: i64,
    end: i64,
    /// The folder most of its photos are in: its place, and its path inside it ("" for the
    /// place's own), a slice of an index path.
    place: u16,
    folder: []const u8,

    pub fn dated(o: Outing) bool {
        return o.start != Index.no_time;
    }
};

pub const Timeline = struct {
    /// Indices into the index's photos, outing after outing.
    order: []u32,
    outings: []Outing,

    pub fn deinit(t: *Timeline, gpa: Allocator) void {
        gpa.free(t.order);
        gpa.free(t.outings);
        t.* = undefined;
    }
};

/// The index's photos in outings (valid while the index is not changed).
pub fn build(gpa: Allocator, x: *const Index) Allocator.Error!Timeline {
    const photos = x.photos.items;
    const order = try gpa.alloc(u32, photos.len);
    errdefer gpa.free(order);
    var dated: usize = 0;
    for (photos, 0..) |p, i| if (p.taken != Index.no_time) {
        order[dated] = @intCast(i);
        dated += 1;
    };
    var undated = dated;
    for (photos, 0..) |p, i| if (p.taken == Index.no_time) {
        order[undated] = @intCast(i);
        undated += 1;
    };
    std.sort.pdq(u32, order[0..dated], photos, earlier);
    std.sort.pdq(u32, order[dated..], photos, byPath);

    // Outings found oldest first, then written newest first; each keeps its photos in order.
    var spans: std.ArrayList([2]usize) = .empty;
    defer spans.deinit(gpa);
    var from: usize = 0;
    for (1..dated + 1) |i| {
        if (i < dated and (std.math.sub(i64, photos[order[i]].taken, photos[order[i - 1]].taken) catch gap) < gap) continue;
        try spans.append(gpa, .{ from, i });
        from = i;
    }
    const n_out = spans.items.len + @intFromBool(dated < photos.len);
    const outings = try gpa.alloc(Outing, n_out);
    errdefer gpa.free(outings);
    const sorted = try gpa.dupe(u32, order[0..dated]);
    defer gpa.free(sorted);
    var counts: std.HashMapUnmanaged(Folder, u32, FolderContext, 80) = .empty;
    defer counts.deinit(gpa);
    var at: usize = 0;
    var k: usize = 0;
    var s = spans.items.len;
    while (s > 0) {
        s -= 1;
        const span = spans.items[s];
        const n = span[1] - span[0];
        @memcpy(order[at..][0..n], sorted[span[0]..span[1]]);
        outings[k] = try outingOf(gpa, x, order, at, n, &counts);
        at += n;
        k += 1;
    }
    if (dated < photos.len) outings[k] = try outingOf(gpa, x, order, dated, photos.len - dated, &counts);
    return .{ .order = order, .outings = outings };
}

const Folder = struct { place: u16, path: []const u8 };

const FolderContext = struct {
    pub fn hash(_: FolderContext, f: Folder) u64 {
        return std.hash.Wyhash.hash(f.place, f.path);
    }
    pub fn eql(_: FolderContext, a: Folder, b: Folder) bool {
        return a.place == b.place and std.mem.eql(u8, a.path, b.path);
    }
};

fn outingOf(gpa: Allocator, x: *const Index, order: []const u32, first: usize, n: usize, counts: anytype) Allocator.Error!Outing {
    const photos = x.photos.items;
    counts.clearRetainingCapacity();
    // The first folder met wins a tie.
    var best: Folder = folderOf(photos[order[first]]);
    var most: u32 = 0;
    for (order[first..][0..n]) |i| {
        const f = folderOf(photos[i]);
        const gop = try counts.getOrPut(gpa, f);
        if (!gop.found_existing) gop.value_ptr.* = 0;
        gop.value_ptr.* += 1;
        if (gop.value_ptr.* > most) {
            most = gop.value_ptr.*;
            best = f;
        }
    }
    return .{
        .first = @intCast(first),
        .count = @intCast(n),
        .start = photos[order[first]].taken,
        .end = photos[order[first + n - 1]].taken,
        .place = best.place,
        .folder = best.path,
    };
}

fn folderOf(p: Index.Photo) Folder {
    const slash = std.mem.lastIndexOfScalar(u8, p.path, '/') orelse return .{ .place = p.place, .path = "" };
    return .{ .place = p.place, .path = p.path[0..slash] };
}

fn earlier(photos: []const Index.Photo, a: u32, b: u32) bool {
    const x = photos[a];
    const y = photos[b];
    if (x.taken != y.taken) return x.taken < y.taken;
    return byPath(photos, a, b);
}

fn byPath(photos: []const Index.Photo, a: u32, b: u32) bool {
    const x = photos[a];
    const y = photos[b];
    if (x.place != y.place) return x.place < y.place;
    return std.mem.order(u8, x.path, y.path) == .lt;
}

// --- Days.

/// The day (since 1970-01-01) a photo was taken on, by the camera's clock.
pub fn dayOf(taken: i64) i64 {
    return @divFloor(taken, std.time.s_per_day);
}

pub const Civil = struct {
    year: i32,
    /// 1-12.
    month: u8,
    /// 1-31.
    day: u8,
    /// 0 Monday … 6 Sunday.
    weekday: u3,
};

/// The calendar date of `day` (days since 1970-01-01, proleptic Gregorian).
pub fn civil(day: i64) Civil {
    const z = day + 719468;
    const era = @divFloor(z, 146097);
    const doe = z - era * 146097;
    const yoe = @divFloor(doe - @divFloor(doe, 1460) + @divFloor(doe, 36524) - @divFloor(doe, 146096), 365);
    const doy = doe - (365 * yoe + @divFloor(yoe, 4) - @divFloor(yoe, 100));
    const mp = @divFloor(5 * doy + 2, 153);
    const d = doy - @divFloor(153 * mp + 2, 5) + 1;
    const m = if (mp < 10) mp + 3 else mp - 9;
    const y = yoe + era * 400 + @intFromBool(m <= 2);
    return .{
        .year = @intCast(std.math.clamp(y, std.math.minInt(i32), std.math.maxInt(i32))),
        .month = @intCast(m),
        .day = @intCast(d),
        // 1970-01-01 was a Thursday.
        .weekday = @intCast(@mod(day + 3, 7)),
    };
}

/// Days since 1970-01-01 of a calendar date (`month` 1-12).
pub fn dayFromCivil(year: i32, month: u8, day: u8) i64 {
    const y: i64 = @as(i64, year) - @intFromBool(month <= 2);
    const era = @divFloor(y, 400);
    const yoe = y - era * 400;
    const m: i64 = month;
    const doy = @divFloor(153 * (if (m > 2) m - 3 else m + 9) + 2, 5) + @as(i64, day) - 1;
    const doe = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
    return era * 146097 + doe - 719468;
}

/// How a day is named, seen from `today`.
pub const Title = enum {
    today,
    yesterday,
    /// Within the week before: its weekday's name.
    weekday,
    /// This year: weekday, day and month.
    date,
    /// Another year: with the year.
    date_year,
};

pub fn title(day: i64, today: i64) Title {
    const ago = today - day;
    if (ago == 0) return .today;
    if (ago == 1) return .yesterday;
    if (ago > 1 and ago < 7) return .weekday;
    return if (civil(day).year == civil(today).year) .date else .date_year;
}

test {
    _ = @import("tests/timeline_test.zig");
}
