//! The Library's list: one folder's RAW photos and folders, listed by name (folders first),
//! to go in and out of and to open photos from. Hidden entries are left out. A folder of a
//! place is listed from the disk with each folder's photos counted from the index; a folder
//! of a place whose disk is not connected is listed from the index alone.
//!
//! Or the timeline: every place's photos from the index, in outings (`bz_library.timeline`),
//! each entry's name its absolute path, the outings as `sections`.
//!
//! Either list may be narrowed by a filter (`narrow`): `entries` and `sections` then hold what
//! it lets through, `full` and `full_sections` everything listed.
//!
//! A series (a bracket, a burst: `setSeries`) is shown as one stack, its cover, until opened;
//! then its frames follow one another, each marked as one of it.
//!
//! A RAW and the JPEG of its shot (`setPairs`) are one photo, the RAW: `full` has both,
//! `entries` the RAW alone.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const library = @import("bz_library");
const Index = library.Index;
const raw = @import("bz_raw");
const modes = raw.modes;

const Library = @This();

gpa: Allocator,
io: std.Io,
/// Absolute, owned; empty until `open`.
folder: []const u8 = "",
entries: std.ArrayList(Entry) = .empty,
/// The entries' names.
names: std.heap.ArenaAllocator,
/// The entry the keys are at (the viewer shows it); not always picked.
selected: ?usize = null,
/// The entries picked, by index: the selection, many at once.
picked: std.bit_set.Dynamic = .{},
/// Where a range picked with Shift begins.
anchor: ?usize = null,
/// What was picked when a rectangle began (with Ctrl, it adds to that).
band_base: std.bit_set.Dynamic = .{},
/// Why the folder could not be listed.
failure: ?anyerror = null,
/// Listed from the index: the folder's disk is not connected.
offline: bool = false,
/// RAW files among the folder's entries that Bayerz does not read yet.
unread: Unread = .{},
/// Grows at each listing: what follows the list knows it changed.
listing: u64 = 0,
/// The timeline is shown, not `folder` (kept to go back to).
timeline: bool = false,
/// The timeline's outings, in order; empty for a folder.
sections: std.ArrayList(Section) = .empty,
/// The gallery shown (by its number), not `folder`.
gallery: ?usize = null,
/// What the timeline or gallery listed last, to tell a new listing.
timeline_hash: u64 = 0,
/// Everything listed, before a filter narrowed it (`entries` then a part of it).
full: std.ArrayList(Entry) = .empty,
full_sections: std.ArrayList(Section) = .empty,
/// `entries` is a part of `full`.
narrowed: bool = false,
/// Grows at each listing of `full`: a filter made before is to be made again.
full_listing: u64 = 0,
/// The frames of the closed series shown, by their number in `full` (`Stack.frames`).
frames: std.ArrayList(u32) = .empty,
/// The series opened, by their first frame's path (absolute, owned).
opened: std.StringHashMapUnmanaged(void) = .empty,
/// Grows when a series opens or closes: the list is to be narrowed again.
opened_generation: u64 = 0,

/// Entries listed at most (the rest left out).
pub const max_entries = 10_000;

pub const Entry = struct {
    name: []const u8,
    folder: bool,
    /// A folder's photos, in it and below, as the index has them; null outside a place.
    count: ?u32 = null,
    /// The timeline's: the photo's number in the index it was listed from.
    photo: ?u32 = null,
    /// The series it is in (`setSeries`): its first frame's number in `full`.
    series: ?u32 = null,
    series_kind: modes.Series.Kind = .burst,
    /// Its stars: a closed series shows the frame given most.
    stars: u8 = 0,
    /// How it is shown in its series (`narrow`).
    stack: Stack = .{},
    /// A RAW's JPEG: its number in `full`.
    jpeg: ?u32 = null,
    /// It is a RAW's JPEG: never shown by itself.
    follows: bool = false,

    /// A photo Bayerz can show: not a folder, nor a RAW it does not read yet.
    pub fn shows(e: Entry) bool {
        return !e.folder and !isUnread(e.name);
    }
};

/// An entry's place in the series shown.
pub const Stack = struct {
    /// Its series' frames shown: below 2, no stack (in none, or the only frame let through).
    count: u32 = 0,
    /// Its place among them, 0 the first (an open series').
    at: u32 = 0,
    open: bool = false,
    /// A closed series' frames: `Library.frames.items[frames..][0..count]`.
    frames: u32 = 0,

    /// The cover of a series closed.
    pub fn closed(s: Stack) bool {
        return s.count > 1 and !s.open;
    }

    /// A frame of a series opened.
    pub fn opened(s: Stack) bool {
        return s.count > 1 and s.open;
    }

    fn eql(a: Stack, b: Stack) bool {
        return a.count == b.count and a.at == b.at and a.open == b.open;
    }
};

/// An outing of the timeline: its entries, when it was, where most of it is.
pub const Section = struct {
    first: usize,
    count: usize,
    /// Its photos, those inside closed series too.
    photos: usize = 0,
    /// When its first and last photos were taken (`Index.no_time`: no date).
    start: i64,
    end: i64,
    /// The folder most of its photos are in (absolute); its place's disk connected.
    folder: []const u8,
    connected: bool,

    pub fn dated(s: Section) bool {
        return s.start != Index.no_time;
    }
};

pub const Go = union(enum) {
    up,
    /// Into the folder at this index.
    into: usize,
    /// To this folder (absolute), a place's.
    to: []const u8,
    /// To the timeline (listed by the owner of the index).
    timeline,
    /// To a gallery, by its number (listed by the owner of the galleries).
    gallery: usize,
};

pub const isRaw = library.scan.isRaw;
pub const isPicture = library.scan.isPicture;

/// A RAW file of a format Bayerz does not read yet: listed, and opened to say what is missing.
pub fn isUnread(name: []const u8) bool {
    return raw.hasRawExtension(name) and !isRaw(name);
}

/// The RAW files of a folder in formats not read yet, by extension.
pub const Unread = struct {
    counts: [raw.file_extensions.len]u32 = @splat(0),

    fn note(u: *Unread, name: []const u8) void {
        const ext = std.fs.path.extension(name)[1..];
        for (raw.file_extensions, &u.counts) |known, *n| if (std.ascii.eqlIgnoreCase(ext, known)) {
            n.* += 1;
        };
    }

    pub fn total(u: *const Unread) u32 {
        var n: u32 = 0;
        for (u.counts) |c| n += c;
        return n;
    }

    /// "12 3FR, 3 X3F".
    pub fn words(u: *const Unread, arena: Allocator) Allocator.Error![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        for (raw.file_extensions, u.counts) |ext, n| if (n > 0) {
            try out.print(arena, "{s}{d} ", .{ if (out.items.len > 0) ", " else "", n });
            for (ext) |c| try out.append(arena, std.ascii.toUpper(c));
        };
        return out.items;
    }
};

pub fn init(gpa: Allocator, io: std.Io) Library {
    return .{ .gpa = gpa, .io = io, .names = .init(gpa) };
}

pub fn deinit(lib: *Library) void {
    if (lib.folder.len > 0) lib.gpa.free(lib.folder);
    lib.entries.deinit(lib.gpa);
    lib.sections.deinit(lib.gpa);
    lib.full.deinit(lib.gpa);
    lib.full_sections.deinit(lib.gpa);
    lib.picked.deinit(lib.gpa);
    lib.band_base.deinit(lib.gpa);
    lib.frames.deinit(lib.gpa);
    var it = lib.opened.keyIterator();
    while (it.next()) |k| lib.gpa.free(k.*);
    lib.opened.deinit(lib.gpa);
    lib.names.deinit();
    lib.* = undefined;
}

/// Lists `folder` (absolute; copied). A folder that cannot be read is shown empty, `failure`
/// saying why.
pub fn open(lib: *Library, folder: []const u8) Allocator.Error!void {
    std.debug.assert(core.path.isAbsolute(folder));
    const owned = try lib.gpa.dupe(u8, folder);
    if (lib.folder.len > 0) lib.gpa.free(lib.folder);
    lib.folder = owned;
    lib.leaveTimeline();
    lib.entries.clearRetainingCapacity();
    _ = lib.names.reset(.free_all);
    lib.selected = null;
    lib.failure = null;
    lib.offline = false;
    lib.unread = .{};
    lib.listing +%= 1;
    lib.list() catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {
            lib.entries.clearRetainingCapacity();
            lib.failure = err;
        },
    };
    try lib.keepFull();
    try lib.unpick();
}

/// What was just listed kept whole: nothing narrowed yet.
fn keepFull(lib: *Library) Allocator.Error!void {
    lib.full.clearRetainingCapacity();
    lib.full_sections.clearRetainingCapacity();
    try lib.full.appendSlice(lib.gpa, lib.entries.items);
    try lib.full_sections.appendSlice(lib.gpa, lib.sections.items);
    lib.narrowed = false;
    lib.full_listing +%= 1;
}

/// Shows only the entries of `full` that `keep` says (one each; folders always), or all of
/// them (`keep` null); a series closed as its cover alone, the frame of it given most stars
/// (the first of those). What was picked and chosen stays, by name, when still shown (a frame
/// gone into a closed series: its cover); else the keys go on from the entry now nearest.
/// Grows `listing` when what is shown changes.
pub fn narrow(lib: *Library, keep: ?[]const bool) Allocator.Error!void {
    if (keep) |k| std.debug.assert(k.len == lib.full.items.len);
    var arena: std.heap.ArenaAllocator = .init(lib.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var picked: std.StringHashMapUnmanaged(void) = .empty;
    var it = lib.picked.iterator(.{});
    while (it.next()) |i| {
        if (i >= lib.entries.items.len) break;
        try picked.put(a, lib.entries.items[i].name, {});
        // A closed series picked: its frames are.
        const st = lib.entries.items[i].stack;
        if (st.closed()) for (lib.frames.items[st.frames..][0..st.count]) |k| {
            try picked.put(a, lib.full.items[k].name, {});
        };
    }
    const was: ?[]const u8 = if (lib.selected) |i| (if (i < lib.entries.items.len) lib.entries.items[i].name else null) else null;
    const anchor: ?[]const u8 = if (lib.anchor) |i| (if (i < lib.entries.items.len) lib.entries.items[i].name else null) else null;
    // Where the chosen entry is in the whole list, to find its nearest shown.
    var was_full: ?usize = null;
    if (was) |name| for (lib.full.items, 0..) |e, i| if (e.name.ptr == name.ptr) {
        was_full = i;
        break;
    };

    var walk: Walk = .{ .lib = lib, .a = a, .keep = keep };
    try walk.shown.ensureTotalCapacity(a, lib.full.items.len);
    try walk.sections.ensureTotalCapacity(a, lib.full_sections.items.len);
    // Each entry of `full` as the shown entry at or after it.
    walk.at_shown = try a.alloc(usize, lib.full.items.len);
    @memset(walk.at_shown, 0);
    if (lib.full_sections.items.len > 0) {
        for (lib.full_sections.items) |sec| {
            const first = walk.shown.items.len;
            const photos = try walk.range(sec.first, sec.first + sec.count);
            if (walk.shown.items.len > first) {
                var s = sec;
                s.first = first;
                s.count = walk.shown.items.len - first;
                s.photos = photos;
                walk.sections.appendAssumeCapacity(s);
            }
        }
    } else _ = try walk.range(0, lib.full.items.len);
    const shown = walk.shown.items;

    lib.frames.clearRetainingCapacity();
    try lib.frames.appendSlice(lib.gpa, walk.frames.items);
    const same = shown.len == lib.entries.items.len and walk.sections.items.len == lib.sections.items.len and for (shown, lib.entries.items) |x, y| {
        if (x.name.ptr != y.name.ptr or !x.stack.eql(y.stack) or x.jpeg != y.jpeg) break false;
    } else true;
    lib.narrowed = walk.left_out;
    if (same) return;
    lib.entries.clearRetainingCapacity();
    lib.sections.clearRetainingCapacity();
    try lib.entries.appendSlice(lib.gpa, shown);
    try lib.sections.appendSlice(lib.gpa, walk.sections.items);
    lib.listing +%= 1;
    try lib.unpick();
    lib.selected = null;
    for (lib.entries.items, 0..) |e, i| {
        if (picked.contains(e.name)) lib.picked.set(i);
        if (e.stack.closed()) for (lib.frames.items[e.stack.frames..][0..e.stack.count]) |k| {
            if (picked.contains(lib.full.items[k].name)) lib.picked.set(i);
        };
        if (was != null and e.name.ptr == was.?.ptr) lib.selected = i;
        if (anchor != null and e.name.ptr == anchor.?.ptr) lib.anchor = i;
    }
    if (lib.selected == null) if (was_full) |i| if (lib.entries.items.len > 0) {
        lib.selected = @min(walk.at_shown[i], lib.entries.items.len - 1);
    };
    if (lib.anchor == null) lib.anchor = lib.selected;
}

/// What `narrow` makes of `full`.
const Walk = struct {
    lib: *const Library,
    a: Allocator,
    keep: ?[]const bool,
    shown: std.ArrayList(Entry) = .empty,
    sections: std.ArrayList(Section) = .empty,
    frames: std.ArrayList(u32) = .empty,
    at_shown: []usize = &.{},
    /// A photo was not let through.
    left_out: bool = false,

    fn kept(w: *Walk, i: usize) bool {
        const e = w.lib.full.items[i];
        const yes = w.keep == null or e.folder or w.keep.?[i];
        if (!yes) w.left_out = true;
        return yes;
    }

    /// The entries `full[from..to]` shown; how many photos that is, closed series' frames too.
    fn range(w: *Walk, from: usize, to: usize) Allocator.Error!usize {
        const full = w.lib.full.items;
        var photos: usize = 0;
        var i = from;
        while (i < to) {
            const e = full[i];
            if (e.follows) {
                w.at_shown[i] = w.shown.items.len;
                i += 1;
                continue;
            }
            const series = e.series orelse {
                w.at_shown[i] = w.shown.items.len;
                if (w.kept(i)) {
                    w.shown.appendAssumeCapacity(e);
                    photos += @intFromBool(!e.folder);
                }
                i += 1;
                continue;
            };
            var end = i;
            while (end < to and (full[end].series == series or full[end].follows)) end += 1;
            var members: std.ArrayList(u32) = .empty;
            for (i..end) |k| if (!full[k].follows and w.kept(k)) try members.append(w.a, @intCast(k));
            const n: u32 = @intCast(members.items.len);
            photos += n;
            if (n <= 1 or w.lib.opened.contains(try w.lib.fullPath(w.a, series))) {
                for (i..end) |k| {
                    w.at_shown[k] = w.shown.items.len;
                    if (std.mem.indexOfScalar(u32, members.items, @intCast(k))) |at| {
                        var x = full[k];
                        x.stack = if (n <= 1) .{} else .{ .count = n, .at = @intCast(at), .open = true };
                        w.shown.appendAssumeCapacity(x);
                    }
                }
            } else {
                var cover = members.items[0];
                for (members.items) |k| if (full[k].stars > full[cover].stars) {
                    cover = k;
                };
                var x = full[cover];
                x.stack = .{ .count = n, .frames = @intCast(w.frames.items.len) };
                try w.frames.appendSlice(w.a, members.items);
                for (i..end) |k| w.at_shown[k] = w.shown.items.len;
                w.shown.appendAssumeCapacity(x);
            }
            i = end;
        }
        return photos;
    }
};

/// The path of `full`'s entry `k` (absolute; in `arena` for a folder's).
pub fn fullPath(lib: *const Library, arena: Allocator, k: usize) Allocator.Error![]const u8 {
    const e = lib.full.items[k];
    if (lib.byPath()) return e.name;
    return core.path.join(arena, &.{ lib.folder, e.name });
}

/// Each RAW of `full` put with the JPEG of its shot (`library.pairs`), `taken` their times (one
/// an entry, a folder's not looked at). Before `setSeries`; `narrow` shows it.
pub fn setPairs(lib: *Library, taken: []const ?i64) Allocator.Error!void {
    const full = lib.full.items;
    std.debug.assert(taken.len == full.len);
    const files = try lib.gpa.alloc(library.pairs.File, full.len);
    defer lib.gpa.free(files);
    for (files, full, taken) |*f, e, t| f.* = if (e.folder) .{} else .{ .path = e.name, .taken = t };
    const jpeg = try lib.gpa.alloc(?u32, full.len);
    defer lib.gpa.free(jpeg);
    try library.pairs.find(lib.gpa, files, jpeg);
    for (full, jpeg) |*e, j| {
        e.jpeg = j;
        e.follows = false;
    }
    for (jpeg) |j| if (j) |k| {
        full[k].follows = true;
    };
}

/// The name of the JPEG that goes with the entry `e`, if any.
pub fn jpegName(lib: *const Library, e: Entry) ?[]const u8 {
    const k = e.jpeg orelse return null;
    return if (k < lib.full.items.len) lib.shownName(lib.full.items[k]) else null;
}

/// The photos listed before any filter, a RAW and its JPEG one.
pub fn photosListed(lib: *const Library) usize {
    var n: usize = 0;
    for (lib.full.items) |e| n += @intFromBool(!e.folder and !e.follows);
    return n;
}

/// Each photo of `full` put in its series, or in none: `shots` (one each, a folder's with no
/// series) in the list's order, `stars` their ratings' stars. A series is the frames
/// `modes.group` finds one after another. `narrow` shows them.
pub fn setSeries(lib: *Library, shots: []const modes.Shot, stars: []const u8) Allocator.Error!void {
    const full = lib.full.items;
    std.debug.assert(shots.len == full.len and stars.len == full.len);
    // The RAWs' JPEGs left out: they lie between the frames.
    const which = try lib.gpa.alloc(u32, full.len);
    defer lib.gpa.free(which);
    const seen = try lib.gpa.alloc(modes.Shot, full.len);
    defer lib.gpa.free(seen);
    var n: usize = 0;
    for (full, shots, 0..) |*e, s, i| {
        e.series = null;
        if (e.follows) continue;
        which[n] = @intCast(i);
        seen[n] = s;
        n += 1;
    }
    const first = try lib.gpa.alloc(usize, n);
    defer lib.gpa.free(first);
    modes.group(seen[0..n], first);
    for (which[0..n], first, 0..) |i, f, at| {
        const e = &full[i];
        e.stars = stars[i];
        const alone = f == at and (at + 1 >= n or first[at + 1] != at);
        e.series = if (alone) null else which[f];
        if (shots[i].series) |s| e.series_kind = s.kind;
    }
}

/// The entry `i`'s series opened, or closed when open. False when it is in none.
pub fn toggleSeries(lib: *Library, i: usize) Allocator.Error!bool {
    if (i >= lib.entries.items.len) return false;
    const e = lib.entries.items[i];
    const series = e.series orelse return false;
    if (e.stack.count < 2) return false;
    var arena: std.heap.ArenaAllocator = .init(lib.gpa);
    defer arena.deinit();
    const path = try lib.fullPath(arena.allocator(), series);
    if (lib.opened.fetchRemove(path)) |kv| {
        lib.gpa.free(kv.key);
    } else {
        const owned = try lib.gpa.dupe(u8, path);
        errdefer lib.gpa.free(owned);
        try lib.opened.put(lib.gpa, owned, {});
    }
    lib.opened_generation +%= 1;
    return true;
}

/// The photos shown, a closed series' frames counted too.
pub fn photosShown(lib: *const Library) usize {
    var n: usize = 0;
    for (lib.entries.items) |e| {
        if (e.folder) continue;
        n += if (e.stack.closed()) e.stack.count else 1;
    }
    return n;
}

/// Lists the folder again (files came or went): the entries still there stay picked, the
/// chosen one stays chosen (else the one now at its place, `chosen` naming it when given).
pub fn relist(lib: *Library, chosen: ?[]const u8) Allocator.Error!void {
    if (lib.folder.len == 0 or lib.offline or lib.byPath()) return;
    var arena: std.heap.ArenaAllocator = .init(lib.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var picked: std.StringHashMapUnmanaged(void) = .empty;
    var it = lib.picked.iterator(.{});
    while (it.next()) |i| {
        if (i >= lib.entries.items.len) break;
        try picked.put(a, try a.dupe(u8, lib.entries.items[i].name), {});
    }
    const was: ?[]const u8 = if (chosen) |c| try a.dupe(u8, c) else if (lib.selected) |i| (if (i < lib.entries.items.len) try a.dupe(u8, lib.entries.items[i].name) else null) else null;
    const at = lib.selected;
    const folder = try a.dupe(u8, lib.folder);
    try lib.open(folder);
    for (lib.entries.items, 0..) |e, i| if (picked.contains(e.name)) lib.picked.set(i);
    if (was) |name| for (lib.entries.items, 0..) |e, i| if (std.mem.eql(u8, e.name, name)) {
        lib.selected = i;
        lib.anchor = i;
        if (chosen != null) lib.choose(i);
        return;
    };
    // Gone: the entry now where it was, so the keys go on from there.
    if (at) |i| if (lib.entries.items.len > 0) {
        lib.selected = @min(i, lib.entries.items.len - 1);
        lib.anchor = lib.selected;
    };
}

/// The picked photos' paths (absolute, in `arena`), in the list's order (folders left out).
/// Nothing picked is nothing, even with an entry chosen (Esc let the selection go).
pub fn pickedPhotos(lib: *const Library, arena: Allocator) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var it = lib.picked.iterator(.{});
    while (it.next()) |i| {
        if (i >= lib.entries.items.len) break;
        if (!lib.entries.items[i].folder) try out.append(arena, try lib.pathOf(arena, i));
    }
    return out.toOwnedSlice(arena);
}

/// `pickedPhotos` with each closed series picked as all its frames: what is opened, copied,
/// moved or deleted.
pub fn pickedFrames(lib: *const Library, arena: Allocator) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var it = lib.picked.iterator(.{});
    while (it.next()) |i| {
        if (i >= lib.entries.items.len) break;
        try lib.framesOf(arena, i, &out);
    }
    return out.toOwnedSlice(arena);
}

/// `paths` without those of files Bayerz does not read yet (in `arena`): what is rated, marked,
/// put in galleries and exported.
pub fn readable(arena: Allocator, paths: []const []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (paths) |p| if (!isUnread(p)) try out.append(arena, p);
    return out.toOwnedSlice(arena);
}

/// Those of `paths` Bayerz develops (in `arena`): what is exported. A picture that is not a
/// RAW is only shown.
pub fn developed(arena: Allocator, paths: []const []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (paths) |p| if (isRaw(p)) try out.append(arena, p);
    return out.toOwnedSlice(arena);
}

/// The entry `i`'s photos' paths added to `out`: a closed series' frames, else its own (none
/// for a folder).
pub fn framesOf(lib: *const Library, arena: Allocator, i: usize, out: *std.ArrayList([]const u8)) Allocator.Error!void {
    const e = lib.entries.items[i];
    if (e.folder) return;
    if (e.stack.closed()) {
        for (lib.frames.items[e.stack.frames..][0..e.stack.count]) |k| try out.append(arena, try lib.fullPath(arena, k));
    } else try out.append(arena, try lib.pathOf(arena, i));
}

/// The entry `i`'s absolute path (in `arena` for a folder's entry; the timeline's is its
/// name).
pub fn pathOf(lib: *const Library, arena: Allocator, i: usize) Allocator.Error![]const u8 {
    const e = lib.entries.items[i];
    if (lib.byPath()) return e.name;
    return core.path.join(arena, &.{ lib.folder, e.name });
}

/// The name an entry is shown by: the timeline's photos by their file's name.
pub fn shownName(lib: *const Library, e: Entry) []const u8 {
    return if (lib.byPath()) std.fs.path.basename(e.name) else e.name;
}

fn leaveTimeline(lib: *Library) void {
    lib.timeline = false;
    lib.gallery = null;
    lib.sections.clearRetainingCapacity();
    lib.timeline_hash = 0;
}

/// Lists the timeline `t` of the index `x`, each place's folder at `roots` (where it is now,
/// else where it was), `connected` saying which places' disks are. Nothing changes when the
/// timeline is shown and lists the same; else what was picked and chosen stays, by path.
pub fn showTimeline(lib: *Library, x: *const Index, t: library.timeline.Timeline, roots: []const []const u8, connected: []const bool) Allocator.Error!void {
    std.debug.assert(roots.len == x.places.items.len and connected.len == roots.len);
    var hash: std.hash.Wyhash = .init(t.order.len);
    for (t.order) |k| {
        const p = x.photos.items[k];
        hash.update(std.mem.asBytes(&p.place));
        hash.update(p.path);
    }
    for (t.outings) |o| hash.update(std.mem.asBytes(&o.count));
    for (roots, connected) |r, c| {
        hash.update(r);
        hash.update(std.mem.asBytes(&c));
    }
    const h = hash.final() | 1;
    if (lib.timeline and h == lib.timeline_hash) return;

    var arena: std.heap.ArenaAllocator = .init(lib.gpa);
    defer arena.deinit();
    const kept = try lib.keepPicks(arena.allocator());

    lib.timeline = true;
    lib.gallery = null;
    lib.timeline_hash = h;
    lib.entries.clearRetainingCapacity();
    lib.sections.clearRetainingCapacity();
    _ = lib.names.reset(.free_all);
    lib.selected = null;
    lib.failure = null;
    lib.offline = false;
    lib.unread = .{};
    lib.listing +%= 1;
    const names = lib.names.allocator();
    const n = @min(t.order.len, max_timeline);
    try lib.entries.ensureTotalCapacity(lib.gpa, n);
    try lib.sections.ensureTotalCapacity(lib.gpa, t.outings.len);
    for (t.outings) |o| {
        if (o.first >= n) break;
        const count = @min(o.count, n - o.first);
        const folder = if (o.folder.len == 0) try names.dupe(u8, roots[o.place]) else try core.path.join(names, &.{ roots[o.place], o.folder });
        lib.sections.appendAssumeCapacity(.{ .first = o.first, .count = count, .photos = count, .start = o.start, .end = o.end, .folder = folder, .connected = connected[o.place] });
    }
    for (t.order[0..n]) |k| {
        const p = x.photos.items[k];
        lib.entries.appendAssumeCapacity(.{ .name = try core.path.join(names, &.{ roots[p.place], p.path }), .folder = false, .photo = k });
    }
    try lib.keepFull();
    try lib.unpick();
    lib.restorePicks(kept);
}

/// What was picked and chosen in a list by path, to find again in the next.
const Kept = struct {
    picked: std.StringHashMapUnmanaged(void) = .empty,
    chosen: ?[]const u8 = null,
    at: ?usize = null,
};

fn keepPicks(lib: *const Library, a: Allocator) Allocator.Error!Kept {
    var k: Kept = .{};
    if (!lib.byPath()) return k;
    k.at = lib.selected;
    var it = lib.picked.iterator(.{});
    while (it.next()) |i| {
        if (i >= lib.entries.items.len) break;
        try k.picked.put(a, try a.dupe(u8, lib.entries.items[i].name), {});
    }
    if (lib.selected) |i| if (i < lib.entries.items.len) {
        k.chosen = try a.dupe(u8, lib.entries.items[i].name);
    };
    return k;
}

fn restorePicks(lib: *Library, k: Kept) void {
    for (lib.entries.items, 0..) |e, i| if (k.picked.contains(e.name)) lib.picked.set(i);
    if (k.chosen) |name| for (lib.entries.items, 0..) |e, i| if (std.mem.eql(u8, e.name, name)) {
        lib.selected = i;
        lib.anchor = i;
        return;
    };
    if (k.at) |i| if (lib.entries.items.len > 0) {
        lib.selected = @min(i, lib.entries.items.len - 1);
        lib.anchor = lib.selected;
    };
}

/// The entries are photos named by their absolute path (the timeline's, a gallery's).
pub fn byPath(lib: *const Library) bool {
    return lib.timeline or lib.gallery != null;
}

/// Lists gallery `g`: its photos at `paths` (absolute), in its order, `photos` their numbers
/// in the index (null: not in it). Nothing changes when the gallery is shown and lists the
/// same; else what was picked and chosen stays, by path.
pub fn showGallery(lib: *Library, g: usize, paths: []const []const u8, photos: []const ?u32) Allocator.Error!void {
    std.debug.assert(paths.len == photos.len);
    var hash: std.hash.Wyhash = .init(g);
    for (paths, photos) |p, k| {
        hash.update(p);
        const n: u32 = k orelse std.math.maxInt(u32);
        hash.update(std.mem.asBytes(&n));
    }
    const h = hash.final() | 1;
    if (lib.gallery == g and h == lib.timeline_hash) return;
    var arena: std.heap.ArenaAllocator = .init(lib.gpa);
    defer arena.deinit();
    const kept = try lib.keepPicks(arena.allocator());
    lib.timeline = false;
    lib.sections.clearRetainingCapacity();
    lib.gallery = g;
    lib.timeline_hash = h;
    lib.entries.clearRetainingCapacity();
    _ = lib.names.reset(.free_all);
    lib.selected = null;
    lib.failure = null;
    lib.offline = false;
    lib.unread = .{};
    lib.listing +%= 1;
    const names = lib.names.allocator();
    const n = @min(paths.len, max_timeline);
    try lib.entries.ensureTotalCapacity(lib.gpa, n);
    for (paths[0..n], photos[0..n]) |p, k| lib.entries.appendAssumeCapacity(.{ .name = try names.dupe(u8, p), .folder = false, .photo = k });
    try lib.keepFull();
    try lib.unpick();
    lib.restorePicks(kept);
}

/// Photos the timeline lists at most.
pub const max_timeline = Index.max_photos;

/// The section holding entry `i` (the timeline's), by its number.
pub fn sectionOf(lib: *const Library, i: usize) ?usize {
    const s = lib.sections.items;
    var lo: usize = 0;
    var hi: usize = s.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (s[mid].first + s[mid].count <= i) lo = mid + 1 else hi = mid;
    }
    return if (lo < s.len and s[lo].first <= i) lo else null;
}

/// Nothing picked, room to pick every entry.
fn unpick(lib: *Library) Allocator.Error!void {
    const n = lib.entries.items.len;
    try lib.picked.resize(lib.gpa, n, false);
    try lib.band_base.resize(lib.gpa, n, false);
    lib.picked.unsetAll();
    lib.band_base.unsetAll();
    lib.anchor = null;
}

fn list(lib: *Library) !void {
    var dir = try std.Io.Dir.openDirAbsolute(lib.io, lib.folder, .{ .iterate = true });
    defer dir.close(lib.io);
    var it = dir.iterate();
    const a = lib.names.allocator();
    while (try it.next(lib.io)) |e| {
        if (lib.entries.items.len >= max_entries) break;
        if (e.name.len == 0 or e.name[0] == '.') continue;
        const folder = switch (kindOf(e.kind)) {
            .folder => true,
            .file => false,
            .look => if (dir.openDir(lib.io, e.name, .{})) |d| blk: {
                d.close(lib.io);
                break :blk true;
            } else |_| false,
            .skip => continue,
        };
        if (!folder and !library.scan.isPhoto(e.name)) {
            if (!isUnread(e.name)) continue;
            lib.unread.note(e.name);
        }
        try lib.entries.append(lib.gpa, .{ .name = try a.dupe(u8, e.name), .folder = folder });
    }
    std.mem.sort(Entry, lib.entries.items, {}, before);
}

/// What a listed entry is taken for: a link, or an entry whose kind the file system does not
/// say (some network and FUSE ones say none), is opened to see.
pub fn kindOf(kind: std.Io.File.Kind) enum { folder, file, look, skip } {
    return switch (kind) {
        .directory => .folder,
        .file => .file,
        .sym_link, .unknown => .look,
        else => .skip,
    };
}

fn before(_: void, x: Entry, y: Entry) bool {
    if (x.folder != y.folder) return x.folder;
    const n = @min(x.name.len, y.name.len);
    for (x.name[0..n], y.name[0..n]) |p, q| {
        const lp = std.ascii.toLower(p);
        const lq = std.ascii.toLower(q);
        if (lp != lq) return lp < lq;
    }
    if (x.name.len != y.name.len) return x.name.len < y.name.len;
    return std.mem.order(u8, x.name, y.name) == .lt;
}

/// Lists `folder` (absolute; copied), `inside` the place `place`, from the index `x` alone:
/// the place's disk is not connected.
pub fn openFromIndex(lib: *Library, folder: []const u8, x: *const Index, place: u16, inside: []const u8) Allocator.Error!void {
    const owned = try lib.gpa.dupe(u8, folder);
    if (lib.folder.len > 0) lib.gpa.free(lib.folder);
    lib.folder = owned;
    lib.leaveTimeline();
    lib.entries.clearRetainingCapacity();
    _ = lib.names.reset(.free_all);
    lib.selected = null;
    lib.failure = null;
    lib.offline = true;
    lib.unread = .{};
    lib.listing +%= 1;
    const a = lib.names.allocator();
    for (x.photos.items) |p| {
        if (p.place != place) continue;
        const rest = childOf(inside, p.path) orelse continue;
        const slash = std.mem.indexOfScalar(u8, rest, '/');
        const name = rest[0 .. slash orelse rest.len];
        if (name.len == 0 or name[0] == '.') continue;
        if (slash == null) {
            if (lib.entries.items.len >= max_entries) break;
            try lib.entries.append(lib.gpa, .{ .name = try a.dupe(u8, name), .folder = false });
        } else if (lib.indexOfFolder(name) == null) {
            if (lib.entries.items.len >= max_entries) break;
            try lib.entries.append(lib.gpa, .{ .name = try a.dupe(u8, name), .folder = true });
        }
    }
    std.mem.sort(Entry, lib.entries.items, {}, before);
    try lib.keepFull();
    lib.countFolders(x, place, inside);
    try lib.unpick();
}

/// Each listed folder's photos counted from the index `x` (the folder is `inside` the place).
pub fn countFolders(lib: *Library, x: *const Index, place: u16, inside: []const u8) void {
    for (lib.full.items) |*e| if (e.folder) {
        e.count = 0;
    };
    for (x.photos.items, 0..) |p, n| {
        if (p.place != place or x.isFollower(n)) continue;
        const rest = childOf(inside, p.path) orelse continue;
        const slash = std.mem.indexOfScalar(u8, rest, '/') orelse continue;
        if (folderIn(lib.full.items, rest[0..slash])) |i| lib.full.items[i].count.? += 1;
    }
    // The folders shown are the first of both lists, the same.
    for (lib.entries.items, 0..) |*e, i| {
        if (!e.folder or i >= lib.full.items.len) break;
        e.count = lib.full.items[i].count;
    }
}

fn indexOfFolder(lib: *const Library, name: []const u8) ?usize {
    return folderIn(lib.entries.items, name);
}

fn folderIn(entries: []const Entry, name: []const u8) ?usize {
    // Folders come first once sorted; before, anywhere: a short list either way.
    for (entries, 0..) |e, i| if (e.folder and std.mem.eql(u8, e.name, name)) return i;
    return null;
}

/// `path` (relative) below the folder `inside` (relative, "" for the place's own), without it.
fn childOf(inside: []const u8, path: []const u8) ?[]const u8 {
    if (inside.len == 0) return path;
    if (path.len <= inside.len + 1 or !std.mem.startsWith(u8, path, inside) or path[inside.len] != '/') return null;
    return path[inside.len + 1 ..];
}

/// How many of the entries are folders (they come first).
pub fn folders(lib: *const Library) usize {
    var n: usize = 0;
    while (n < lib.entries.items.len and lib.entries.items[n].folder) n += 1;
    return n;
}

/// The folder above, if any.
pub fn parent(lib: *const Library) ?[]const u8 {
    if (lib.byPath()) return null;
    return std.fs.path.dirname(lib.folder);
}

/// Up a folder (the one left chosen in the list), or into one of the list's.
pub fn go(lib: *Library, g: Go) Allocator.Error!void {
    switch (g) {
        .up => {
            const above = lib.parent() orelse return;
            const left = try lib.gpa.dupe(u8, std.fs.path.basename(lib.folder));
            defer lib.gpa.free(left);
            const to = try lib.gpa.dupe(u8, above);
            defer lib.gpa.free(to);
            try lib.open(to);
            for (lib.entries.items, 0..) |e, i| if (e.folder and std.mem.eql(u8, e.name, left)) {
                lib.choose(i);
            };
        },
        .into => |i| {
            if (i >= lib.entries.items.len or !lib.entries.items[i].folder) return;
            const to = try core.path.join(lib.gpa, &.{ lib.folder, lib.entries.items[i].name });
            defer lib.gpa.free(to);
            try lib.open(to);
        },
        .to => |folder| {
            const to = try lib.gpa.dupe(u8, folder);
            defer lib.gpa.free(to);
            try lib.open(to);
        },
        .timeline, .gallery => {},
    }
}

/// The selection: one entry chosen and picked alone.
pub fn choose(lib: *Library, i: usize) void {
    if (i >= lib.entries.items.len) return;
    lib.picked.unsetAll();
    lib.picked.set(i);
    lib.selected = i;
    lib.anchor = i;
}

/// The entry `i` picked or let go, the others kept (Ctrl+click).
pub fn toggle(lib: *Library, i: usize) void {
    if (i >= lib.entries.items.len) return;
    lib.picked.toggle(i);
    lib.selected = i;
    lib.anchor = i;
}

/// The keys moved to `i`, the picks kept (Ctrl+arrows).
pub fn moveTo(lib: *Library, i: usize) void {
    if (i >= lib.entries.items.len) return;
    lib.selected = i;
    lib.anchor = i;
}

/// The entries from the anchor (else the chosen one) to `i` picked (Shift); with `add` the
/// others stay picked (Ctrl+Shift). The anchor stays where it was.
pub fn extend(lib: *Library, i: usize, add: bool) void {
    const n = lib.entries.items.len;
    if (i >= n) return;
    const from = @min(lib.anchor orelse lib.selected orelse i, n - 1);
    if (!add) lib.picked.unsetAll();
    lib.picked.setRangeValue(.{ .start = @min(from, i), .end = @max(from, i) + 1 }, true);
    lib.selected = i;
    lib.anchor = from;
}

/// Every entry picked (Ctrl+A).
pub fn pickAll(lib: *Library) void {
    lib.picked.setAll();
}

/// Nothing picked (Esc, a click on empty space); the keys stay where they are.
pub fn clearPicks(lib: *Library) void {
    lib.picked.unsetAll();
}

pub fn isPicked(lib: *const Library, i: usize) bool {
    return i < lib.picked.bit_length and lib.picked.isSet(i);
}

pub const Picked = struct {
    photos: usize = 0,
    folders: usize = 0,
    /// Those of `photos` Bayerz does not read yet.
    unread: usize = 0,
    /// Those of `photos` that are not RAW: shown, not developed.
    pictures: usize = 0,

    /// Photos picked that Bayerz develops.
    pub fn exportable(p: Picked) usize {
        return p.photos - p.unread - p.pictures;
    }

    /// Photos picked that Bayerz reads.
    pub fn readable(p: Picked) usize {
        return p.photos - p.unread;
    }
};

/// How many photos and folders are picked.
pub fn pickedCount(lib: *const Library) Picked {
    var out: Picked = .{};
    var it = lib.picked.iterator(.{});
    while (it.next()) |i| {
        if (i >= lib.entries.items.len) break;
        const e = lib.entries.items[i];
        if (e.folder) out.folders += 1 else out.photos += 1;
        if (!e.folder and !e.shows()) out.unread += 1;
        if (!e.folder and isPicture(e.name)) out.pictures += 1;
    }
    return out;
}

/// A rectangle begins: what is picked now is its base when `add`, else nothing is.
pub fn bandBegin(lib: *Library, add: bool) void {
    lib.band_base.unsetAll();
    if (add) lib.band_base.setUnion(lib.picked);
    lib.picked.unsetAll();
    lib.picked.setUnion(lib.band_base);
}

/// The rectangle moved: back to its base, the entries it covers to be picked (`bandPick`).
pub fn bandReset(lib: *Library) void {
    lib.picked.unsetAll();
    lib.picked.setUnion(lib.band_base);
}

/// The entry `i` under the rectangle: picked, the keys at it.
pub fn bandPick(lib: *Library, i: usize) void {
    if (i >= lib.entries.items.len) return;
    lib.picked.set(i);
    lib.selected = i;
    lib.anchor = i;
}
