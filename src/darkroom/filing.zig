//! The Library's file operations on a lane of their own (copying to a slow disk takes a
//! while): the photos picked copied or moved to a folder, put in the trash or deleted for
//! good, one after another, how far it is shown meanwhile, stopped between two photos when
//! asked, a report at the end.

const std = @import("std");
const core = @import("bz_core");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const platform = @import("bz_platform");
const files = @import("bz_library").files;
const strings = @import("bz_ui").strings;
const Language = strings.Language;
const Str = strings.Str;

pub const Kind = enum { copy, move, trash, delete };

pub const Result = enum {
    /// Not reached: stopped before it.
    left,
    done,
    /// A file of its name already in the folder: left as it was.
    exists,
    failed,
};

/// What the window and the lane share while it runs.
pub const Shared = struct {
    /// Photos finished.
    done: std.atomic.Value(u32) = .init(0),
    /// Asked to stop after the photo in hand.
    stop: std.atomic.Value(bool) = .init(false),
    /// Woken after each photo.
    wake: ?platform.Platform = null,
};

/// One request: what to do to which photos.
pub const Task = struct {
    gpa: Allocator,
    io: std.Io,
    kind: Kind,
    /// Absolute, owned.
    paths: []const []const u8,
    /// The JPEG that goes with each, by its name in the same folder (owned).
    jpegs: []const ?[]const u8,
    /// Where to copy or move to (absolute, owned).
    folder: ?[]const u8 = null,
    /// The trashes (its `home` owned).
    trash: files.Trash = .{ .home = "", .uid = 0 },
    date: files.Date = .{ .year = 1970, .month = 1, .day = 1, .hour = 0, .minute = 0, .second = 0 },
    shared: *Shared,
    /// One a photo, by the lane.
    results: []Result,
    /// The first failure's reason.
    first_error: ?anyerror = null,
    /// JPEGs left behind by a RAW already in the trash or deleted, and why the first was.
    jpegs_left: u32 = 0,
    jpeg_error: ?anyerror = null,

    /// A task for `paths` and the JPEGs that go with them (`jpegs`: one each, or empty for none;
    /// copied).
    pub fn init(gpa: Allocator, io: std.Io, kind: Kind, paths: []const []const u8, jpegs: []const ?[]const u8, folder: ?[]const u8, trash: ?files.Trash, date: files.Date) Allocator.Error!Task {
        const shared = try gpa.create(Shared);
        errdefer gpa.destroy(shared);
        shared.* = .{};
        const owned = try gpa.alloc([]const u8, paths.len);
        var made: usize = 0;
        errdefer {
            for (owned[0..made]) |p| gpa.free(p);
            gpa.free(owned);
        }
        for (paths) |p| {
            owned[made] = try gpa.dupe(u8, p);
            made += 1;
        }
        std.debug.assert(jpegs.len == 0 or jpegs.len == paths.len);
        const with = try gpa.alloc(?[]const u8, paths.len);
        @memset(with, null);
        errdefer freeNames(gpa, with);
        for (jpegs, with[0..jpegs.len]) |j, *o| if (j) |name| {
            o.* = try gpa.dupe(u8, name);
        };
        const to = if (folder) |f| try gpa.dupe(u8, f) else null;
        errdefer if (to) |f| gpa.free(f);
        var t = if (trash) |x| x else files.Trash{ .home = "", .uid = 0 };
        t.home = try gpa.dupe(u8, t.home);
        errdefer gpa.free(t.home);
        const results = try gpa.alloc(Result, paths.len);
        @memset(results, .left);
        return .{ .gpa = gpa, .io = io, .kind = kind, .paths = owned, .jpegs = with, .folder = to, .trash = t, .date = date, .shared = shared, .results = results };
    }

    fn freeNames(gpa: Allocator, names: []const ?[]const u8) void {
        for (names) |n| if (n) |x| gpa.free(x);
        gpa.free(names);
    }

    pub fn deinit(t: *Task) void {
        freeNames(t.gpa, t.jpegs);
        for (t.paths) |p| t.gpa.free(p);
        t.gpa.free(t.paths);
        if (t.folder) |f| t.gpa.free(f);
        t.gpa.free(t.trash.home);
        t.gpa.free(t.results);
        t.gpa.destroy(t.shared);
        t.* = undefined;
    }

    pub fn run(t: *Task) void {
        for (t.paths, t.jpegs, t.results) |p, j, *r| {
            if (t.shared.stop.load(.acquire)) break;
            r.* = t.one(p, j) catch |err| blk: {
                if (!@import("builtin").is_test) std.log.warn("{s}: {t} failed ({t})", .{ p, t.kind, err });
                if (t.first_error == null) t.first_error = err;
                break :blk .failed;
            };
            _ = t.shared.done.fetchAdd(1, .release);
            if (t.shared.wake) |w| w.wake();
        }
    }

    /// The photo at `path`, and its JPEG with it.
    fn one(t: *Task, path: []const u8, jpeg: ?[]const u8) !Result {
        if (t.kind == .copy or t.kind == .move) {
            const mode: files.Mode = if (t.kind == .copy) .copy else .move;
            return switch (try if (jpeg) |j| files.transferPair(t.io, path, j, t.folder.?, mode) else files.transfer(t.io, path, t.folder.?, mode)) {
                .done => .done,
                .exists => .exists,
            };
        }
        // The RAW first: were it to stay, its JPEG stays too.
        const r = try t.away(path);
        if (jpeg) |j| {
            const with = try core.path.join(t.gpa, &.{ std.fs.path.dirname(path) orelse "/", j });
            defer t.gpa.free(with);
            _ = t.away(with) catch |err| switch (err) {
                // Taken away meanwhile: what was asked.
                error.FileNotFound => {},
                // The RAW is gone all the same: done, and the JPEG told.
                else => {
                    if (!@import("builtin").is_test) std.log.warn("{s}: {t} failed ({t})", .{ with, t.kind, err });
                    t.jpegs_left += 1;
                    if (t.jpeg_error == null) t.jpeg_error = err;
                },
            };
        }
        return r;
    }

    /// The file at `path` to the trash, or deleted.
    fn away(t: *Task, path: []const u8) !Result {
        return switch (t.kind) {
            .copy, .move => unreachable,
            .trash => blk: {
                try files.toTrash(t.gpa, t.io, t.trash, path, t.date);
                break :blk .done;
            },
            .delete => blk: {
                try files.deleteForever(t.io, path);
                break :blk .done;
            },
        };
    }

    /// The photos finished so far, of `paths.len`.
    pub fn progress(t: *const Task) u32 {
        return t.shared.done.load(.acquire);
    }

    /// Asks the lane to stop after the photo in hand.
    pub fn stopSoon(t: *const Task) void {
        t.shared.stop.store(true, .release);
    }

    /// The results counted, once the lane gave the task back.
    pub fn report(t: *const Task) Report {
        var out: Report = .{ .first_error = t.first_error, .jpegs_left = t.jpegs_left, .jpeg_error = t.jpeg_error };
        for (t.results) |r| switch (r) {
            .left => out.left += 1,
            .done => out.done += 1,
            .exists => out.exists += 1,
            .failed => out.failed += 1,
        };
        return out;
    }
};

pub const Report = struct {
    done: u32 = 0,
    exists: u32 = 0,
    failed: u32 = 0,
    left: u32 = 0,
    first_error: ?anyerror = null,
    /// Of the photos done, those whose JPEG stayed.
    jpegs_left: u32 = 0,
    jpeg_error: ?anyerror = null,
};

/// What the user is told once a task is done: what was done (to `folder`, its name), what was
/// already there, what failed and why, what was left when stopped.
pub fn reportText(arena: Allocator, l: Language, kind: Kind, r: Report, folder: []const u8) Allocator.Error![]const u8 {
    var parts: std.ArrayList([]const u8) = .empty;
    if (r.done > 0) {
        const s: Str = switch (kind) {
            .copy => .filing_copied,
            .move => .filing_moved,
            .trash => .filing_trashed,
            .delete => .filing_deleted,
        };
        try parts.append(arena, try say(arena, l, s, &.{ try photos(arena, l, r.done), folder }));
    }
    if (r.jpegs_left > 0) try parts.append(arena, try say(arena, l, .filing_jpegs_left, &.{ try std.fmt.allocPrint(arena, "{d}", .{r.jpegs_left}), why(l, r.jpeg_error) }));
    if (r.exists > 0) try parts.append(arena, try say(arena, l, .filing_exists, &.{try photos(arena, l, r.exists)}));
    if (r.failed > 0) try parts.append(arena, try say(arena, l, .filing_failed, &.{ try photos(arena, l, r.failed), why(l, r.first_error) }));
    if (r.left > 0) try parts.append(arena, try say(arena, l, .filing_left, &.{try photos(arena, l, r.left)}));
    return std.mem.join(arena, "; ", parts.items);
}

fn say(arena: Allocator, l: Language, s: Str, args: []const []const u8) Allocator.Error![]const u8 {
    return strings.format(arena, l, s, args) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        // The templates are ours, checked by the strings' own tests.
        else => unreachable,
    };
}

/// "1 photo", "3 photos".
pub fn photos(arena: Allocator, l: Language, n: u32) Allocator.Error![]const u8 {
    if (n == 1) return strings.get(l, .library_one_photo);
    return say(arena, l, .library_photos, &.{try std.fmt.allocPrint(arena, "{d}", .{n})});
}

/// Why a photo was not done, in words.
pub fn why(l: Language, err: ?anyerror) []const u8 {
    const e = err orelse return "";
    const s: Str = switch (e) {
        error.NoTrash, error.Unsupported => .why_no_trash,
        error.NotVerified => .why_not_verified,
        error.NoSpaceLeft, error.DiskQuota => .why_full,
        error.AccessDenied, error.PermissionDenied => .why_denied,
        error.ReadOnlyFileSystem => .why_read_only,
        error.SameFolder => .why_same_folder,
        error.FileNotFound => .why_gone,
        error.InvalidName, error.NameTooLong, error.BadPathName => .why_name,
        else => return @errorName(e),
    };
    return strings.get(l, s);
}

/// The local time of `seconds` since 1970, as the trash writes it: by the C library's clock
/// zone, else UTC.
pub fn localDate(seconds: i64) files.Date {
    var tm: Tm = undefined;
    if (localTime(seconds, &tm)) return .{
        .year = @intCast(std.math.clamp(tm.year + 1900, 0, 9999)),
        .month = @intCast(std.math.clamp(tm.mon + 1, 1, 12)),
        .day = @intCast(std.math.clamp(tm.mday, 1, 31)),
        .hour = @intCast(std.math.clamp(tm.hour, 0, 23)),
        .minute = @intCast(std.math.clamp(tm.min, 0, 59)),
        .second = @intCast(std.math.clamp(tm.sec, 0, 60)),
    };
    return utcDate(seconds);
}

/// `seconds` since 1970 by UTC.
pub fn utcDate(seconds: i64) files.Date {
    const es: std.time.epoch.EpochSeconds = .{ .secs = @intCast(@max(seconds, 0)) };
    const day = es.getEpochDay().calculateYearDay();
    const md = day.calculateMonthDay();
    const ds = es.getDaySeconds();
    return .{
        .year = day.year,
        .month = md.month.numeric(),
        .day = @as(u8, md.day_index) + 1,
        .hour = ds.getHoursIntoDay(),
        .minute = ds.getMinutesIntoHour(),
        .second = ds.getSecondsIntoMinute(),
    };
}

fn localTime(seconds: i64, out: *Tm) bool {
    if (builtin.os.tag == .windows) return _localtime64_s(out, &seconds) == 0;
    const t: c_long = @intCast(seconds);
    return localtime_r(&t, out) != null;
}

/// The C library's `struct tm` on Linux (glibc and musl alike) and macOS; Windows' has no last
/// two.
const Tm = extern struct {
    sec: c_int,
    min: c_int,
    hour: c_int,
    mday: c_int,
    mon: c_int,
    year: c_int,
    wday: c_int,
    yday: c_int,
    isdst: c_int,
    gmtoff: c_long,
    zone: ?[*:0]const u8,
};

extern "c" fn _localtime64_s(out: *Tm, t: *const i64) c_int;
extern "c" fn localtime_r(t: *const c_long, out: *Tm) ?*Tm;

test {
    _ = @import("tests/filing_test.zig");
}
