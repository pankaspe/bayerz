//! Tests of `unsupported`: what the tab says and asks, the issue's address.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const font = @import("bz_font");
const bz_ui = @import("bz_ui");
const unsupported = @import("../unsupported.zig");
const Failure = unsupported.Failure;
const Ui = bz_ui.Ui;
const gpa = testing.allocator;

const sony: unsupported.Missing = .{ .kind = .format, .format = "arw", .camera = "SONY ILCE-7M4" };

test "the issue holds the camera, the format and the reason" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const url = try sony.url(arena.allocator(), "format not read yet");
    try testing.expect(std.mem.startsWith(u8, url, "https://github.com/pankaspe/bayerz/issues/new?title=Camera%3A%20SONY%20ILCE-7M4%20%28ARW%29&body=Camera%3A%20SONY%20ILCE-7M4%0AFile%3A%20ARW%0AMissing%3A%20reading%20the%20file%0AReason%3A%20format%20not%20read%20yet%0A"));
    try testing.expect(std.mem.indexOf(u8, url, "Bayerz%20" ++ core.version) != null);
    try testing.expectEqual(null, std.mem.indexOfAny(u8, url["https://".len..], " \n\"<>`"));
    const none = try (unsupported.Missing{ .kind = .colours, .format = "ORF", .camera = "" }).url(arena.allocator(), "");
    try testing.expect(std.mem.indexOf(u8, none, "not%20named%20by%20the%20file") != null);
    try testing.expect(std.mem.indexOf(u8, none, "the%20camera%27s%20colours") != null);
}

fn owns(a: std.mem.Allocator, bytes: []const u8) !void {
    var f: Failure = try .init(a, bytes, .{ .kind = .format, .format = "a name far too long", .camera = bytes });
    defer f.deinit(a);
    if (f.missing.?.camera.len > 120 or f.missing.?.format.len > 8) return error.TooLong;
}

test "a failure owns its words, long ones cut" {
    try owns(gpa, "àx");
    var long: [400]u8 = undefined;
    for (0..200) |i| long[2 * i ..][0..2].* = "è".*;
    var f: Failure = try .init(gpa, "", .{ .kind = .format, .format = "raf", .camera = &long });
    defer f.deinit(gpa);
    try testing.expect(std.unicode.utf8ValidateSlice(f.missing.?.camera));
    try core.testing.expectAllocationFailureSafe(owns, &long);
}

const Scene = struct {
    regular: font.Font,
    semibold: font.Font,
    ui: Ui = undefined,
    id: bz_ui.Id = .none,
    asked: unsupported.Asked = .none,
    now: u64 = 0,

    fn init(s: *Scene) !void {
        s.* = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
        s.ui = .init(gpa, .{ .regular = &s.regular, .semibold = &s.semibold }, try .fromLogical(900, 700, .one), .{});
    }

    fn frame(s: *Scene, f: *const Failure) !void {
        s.now += 20 * std.time.ns_per_ms;
        try s.ui.begin(s.now);
        s.id = s.ui.id(@src());
        const asked = try unsupported.view(&s.ui, s.id, "a.ARW", f);
        if (asked != .none) s.asked = asked;
        _ = try s.ui.end();
    }

    fn click(s: *Scene, f: *const Failure, id: bz_ui.Id) !void {
        const r = s.ui.interaction(id).rect orelse return error.NotShown;
        const x = r.x + r.w / 2;
        const y = r.y + r.h / 2;
        try s.ui.feed(&.{.{ .time = s.now, .kind = .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } } }});
        try s.frame(f);
        for ([_]bool{ true, false }) |down| {
            try s.ui.feed(&.{.{ .time = s.now, .kind = .{ .pointer_button = .{ .button = .left, .pressed = down, .pos = .{ .x = x, .y = y } } } }});
            try s.frame(f);
        }
    }

    fn says(s: *Scene, words: []const u8) bool {
        for (s.ui.packet()) |d| if (d == .text and std.mem.indexOf(u8, d.text.s, words) != null) return true;
        return false;
    }
};

test "the tab names the camera and asks what is clicked" {
    var s: Scene = undefined;
    try s.init();
    defer s.ui.deinit();
    var f: Failure = try .init(gpa, "format not read yet", sony);
    defer f.deinit(gpa);
    for (0..5) |_| try s.frame(&f);
    try testing.expect(s.says("photos from the SONY ILCE-7M4"));
    inline for (.{ .{ unsupported.reportId, .report }, .{ unsupported.samplesId, .samples }, .{ unsupported.rawdbId, .rawdb }, .{ unsupported.openId, .open } }) |x| {
        try s.click(&f, x[0](s.id));
        try testing.expectEqual(@as(unsupported.Asked, x[1]), s.asked);
    }

    const titles = [_]struct { unsupported.Missing, []const u8 }{
        .{ .{ .kind = .colours, .format = "ORF", .camera = "OLYMPUS E-M1X" }, "colours of the OLYMPUS E-M1X" },
        .{ .{ .kind = .format, .format = "dng", .camera = "Apple iPhone" }, "this kind of DNG" },
        .{ .{ .kind = .format, .format = "x3f", .camera = "" }, "support X3F files" },
    };
    for (titles) |x| {
        var g: Failure = try .init(gpa, "why", x[0]);
        defer g.deinit(gpa);
        for (0..3) |_| try s.frame(&g);
        try testing.expect(s.says(x[1]));
    }
}

test "the buttons fit beside each other in both languages" {
    for ([_]bz_ui.strings.Language{ .english, .italian }) |language| {
        var s: Scene = undefined;
        try s.init();
        defer s.ui.deinit();
        s.ui.options.language = language;
        var f: Failure = try .init(gpa, "format not read yet", sony);
        defer f.deinit(gpa);
        for (0..5) |_| try s.frame(&f);
        const first = s.ui.interaction(unsupported.reportId(s.id)).rect orelse return error.NotShown;
        const last = s.ui.interaction(unsupported.openId(s.id)).rect orelse return error.NotShown;
        // The words above are 560 wide at most, in a window of 900.
        try testing.expect(first.x >= 170 and last.x + last.w <= 730);
        try testing.expectEqual(first.y, last.y);
    }
}

test "a photo that is simply not there: no report" {
    var s: Scene = undefined;
    try s.init();
    defer s.ui.deinit();
    var f: Failure = try .init(gpa, "the file doesn't exist", null);
    defer f.deinit(gpa);
    for (0..3) |_| try s.frame(&f);
    try testing.expect(s.says("the file doesn't exist") and !s.says("GitHub"));
    try testing.expectError(error.NotShown, s.click(&f, unsupported.reportId(s.id)));
}

test "a develop that failed for what the file is can be reported" {
    try testing.expectEqual(.colours, unsupported.missingOf(error.NoCalibration).?);
    try testing.expectEqual(.linear, unsupported.missingOf(error.NotMosaic).?);
    try testing.expectEqual(.pattern, unsupported.missingOf(error.NotBayer).?);
    try testing.expectEqual(null, unsupported.missingOf(error.OutOfMemory));
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const url = try (unsupported.Missing{ .kind = .linear, .format = "dng", .camera = "samsung SM-S908U1" }).url(arena.allocator(), "tradotto");
    try testing.expect(std.mem.indexOf(u8, url, "Reason%3A%20linear%20raw%20of%20two%20or%20four%20colours") != null);
    try testing.expectEqual(null, std.mem.indexOf(u8, url, "tradotto"));
}
