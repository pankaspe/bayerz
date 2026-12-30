//! Ratings and tags written into the photos' sidecars on a lane of their own, so that a key pressed over
//! many photos never waits on the disk. The window shows each change at once and reads the
//! sidecar again once the lane gives it back.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_edit = @import("bz_edit");
const tags = @import("bz_core").tags;
const Rating = bz_edit.Sidecar.Rating;
const strings = @import("bz_ui").strings;
const filing = @import("filing.zig");

/// One photo to rate, or whose tags change.
pub const Item = struct {
    /// Absolute (owned).
    path: []u8,
    rating: ?Rating = null,
    /// Tags given and taken away (`core.tags`; owned).
    add: []u8 = &.{},
    remove: []u8 = &.{},
    /// Why it was not written, by the lane.
    failed: ?anyerror = null,
};

pub const Task = struct {
    gpa: Allocator,
    io: std.Io,
    /// In the order asked (owned).
    items: []Item,

    pub fn run(t: *Task) void {
        for (t.items) |*it| bz_edit.rating.change(t.gpa, t.io, std.Io.Dir.cwd(), it.path, .{ .rating = it.rating, .add = it.add, .remove = it.remove }) catch |err| {
            std.log.info("rating or tags: {s}: not written ({t})", .{ it.path, err });
            it.failed = err;
        };
    }

    pub fn deinit(t: *Task) void {
        freeItems(t.gpa, t.items);
        t.* = undefined;
    }
};

pub fn freeItem(gpa: Allocator, it: Item) void {
    gpa.free(it.path);
    gpa.free(it.add);
    gpa.free(it.remove);
}

pub fn freeItems(gpa: Allocator, items: []Item) void {
    for (items) |it| freeItem(gpa, it);
    gpa.free(items);
}

/// The tags `set` of the photo `path` once what `items` still ask of them is written (in `a`,
/// or `set` itself).
pub fn tagsAfter(a: Allocator, set: []const u8, path: []const u8, items: []const Item) Allocator.Error![]const u8 {
    var now = set;
    for (items) |it| {
        if (it.add.len + it.remove.len == 0 or !std.mem.eql(u8, it.path, path)) continue;
        now = tags.change(a, now, it.add, it.remove) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.TooManyTags => now,
        };
    }
    return now;
}

/// Why a rating or a tag was not written, in words.
pub fn why(l: strings.Language, err: anyerror) []const u8 {
    return switch (err) {
        error.NewerSchema => strings.get(l, .why_newer_sidecar),
        error.InvalidSidecar, error.TooLarge => strings.get(l, .why_bad_sidecar),
        error.TooManyTags => strings.get(l, .why_too_many_tags),
        else => filing.why(l, err),
    };
}

/// The rating keys: 1 to 5 stars, 0 none, X rejected (or back from rejected: `toggle`).
pub const Key = union(enum) { set: Rating, toggle_rejected };

/// The rating a key asks for, typed on the main keys or the keypad.
pub fn ofKey(k: @import("bz_platform").Key) ?Key {
    return switch (k) {
        .@"0", .keypad_0 => .{ .set = .none },
        .@"1", .keypad_1 => .{ .set = .one },
        .@"2", .keypad_2 => .{ .set = .two },
        .@"3", .keypad_3 => .{ .set = .three },
        .@"4", .keypad_4 => .{ .set = .four },
        .@"5", .keypad_5 => .{ .set = .five },
        .x => .toggle_rejected,
        else => null,
    };
}

/// What `key` makes of a photo rated `was`.
pub fn apply(key: Key, was: Rating) Rating {
    return switch (key) {
        .set => |r| r,
        .toggle_rejected => if (was == .rejected) .none else .rejected,
    };
}

test {
    _ = @import("tests/rating_test.zig");
}
