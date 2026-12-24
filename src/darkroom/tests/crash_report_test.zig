//! Tests of `crash_report`: a crash found in the log, its report, the line that offers it and
//! the sheet driven by clicks.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const font = @import("bz_font");
const bz_ui = @import("bz_ui");
const crash_report = @import("../crash_report.zig");
const logging = @import("../logging.zig");
const Allocator = std.mem.Allocator;
const Ui = bz_ui.Ui;
const Report = crash_report.Report;
const sample = crash_report.sample;
const gpa = testing.allocator;
const io = testing.io;

const next_start = "2026-12-24 20:40:00.000Z info: session started: Bayerz 0.13.10 (fast, znver3), process 4300\n";

test "a crash is offered once; a session killed is none" {
    try testing.expect(crash_report.pending(sample));
    try testing.expect(crash_report.pending(sample ++ next_start));
    const told = sample ++ next_start ++ "2026-12-24 20:40:01.000Z info: " ++ crash_report.offered ++ "\n";
    try testing.expect(!crash_report.pending(told));
    // One after that is another.
    try testing.expect(crash_report.pending(told ++ sample));
    try testing.expect(!crash_report.pending(next_start ++ next_start));
    try testing.expect(!crash_report.pending(""));
    // A photo named so is no crash.
    try testing.expect(!crash_report.pending("2026-12-24 20:40:01.000Z warning: \"a: crash: b.ORF\": not read\n"));
}

test "the report: its session's facts, the crash, what came before" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    // Another window started meanwhile is not the one that stopped.
    const at = std.mem.indexOf(u8, sample, "2026-12-24 20:33").?;
    const log = try std.mem.concat(a, u8, &.{ "2026-12-24 20:00:00.000Z info: an older one\n", sample[0..at], next_start, sample[at..], next_start });
    const r = (try Report.read(a, log, .crash)).?;
    try testing.expectEqual(3, r.head.len);
    try testing.expect(std.mem.endsWith(u8, r.head[0], "process 4242"));
    try testing.expectEqual(5, r.crash.len);
    try testing.expectEqual(1, r.before.len);
    var out: std.Io.Writer.Allocating = .init(a);
    try r.write(&out.writer, r.before.len, r.crash.len);
    try testing.expect(std.mem.indexOf(u8, out.written(), "\ncrash:   libc.so.6+0x8b2aa\n\nBefore it:\n2026-12-24 20:33") != null);

    // The session running: its own lines, the crash of another left out.
    const own = (try Report.read(a, try std.mem.concat(a, u8, &.{ log, "2026-12-24 20:41:00.000Z error: odd\n" }), .{ .process = 4300 })).?;
    try testing.expectEqual(0, own.crash.len);
    try testing.expectEqual(1, own.before.len);
    try testing.expectEqual(null, try Report.read(a, log, .{ .process = 1 }));
    try testing.expectEqual(null, try Report.read(a, next_start, .crash));
}

test "the address holds the report whole, or its newest lines when it is long" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const r = (try Report.read(a, sample, .crash)).?;
    const url = try r.url(a, "zoom & più");
    try testing.expect(std.mem.startsWith(u8, url, "https://github.com/pankaspe/bayerz/issues/new?title=crash%3A%20Segmentation%20fault%20at%200x10&body=zoom%20%26%20pi%C3%B9%0A%0A%60%60%60%0A"));
    try testing.expect(std.mem.endsWith(u8, url, "%0A%60%60%60%0A"));
    try testing.expectEqual(null, std.mem.indexOfAny(u8, url["https://".len..], " \n\"<>`"));

    const wide = try a.alloc([2]u8, 1000);
    @memset(wide, "è".*);
    const many: []const u8 = @ptrCast(wide);
    var log: std.Io.Writer.Allocating = .init(a);
    try log.writer.writeAll(sample[0..std.mem.indexOf(u8, sample, "2026-12-24 20:34").?]);
    for (0..40) |i| try log.writer.print("2026-12-24 20:33:41.000Z error: line {d} {s}\n", .{ i, many });
    try log.writer.writeAll(sample[std.mem.indexOf(u8, sample, "2026-12-24 20:34").?..]);
    for (0..200) |i| try log.writer.print("2026-12-24 20:34:11.519Z error: crash:   bayerz 0x{x}\n", .{i});
    const long = (try Report.read(a, log.written(), .crash)).?;
    const short = try long.url(a, many[0..160]);
    try testing.expect(short.len <= crash_report.max_url);
    try testing.expect(std.mem.indexOf(u8, short, "Segmentation") != null);
}

fn target(a: Allocator, bytes: []const u8) !void {
    _ = crash_report.pending(bytes);
    for ([_]crash_report.About{ .crash, .{ .process = 4242 } }) |about| {
        var s: crash_report.State = .{ .gpa = a };
        defer s.deinit();
        try s.take(bytes, "/home/ada", "ada", about);
        var arena: std.heap.ArenaAllocator = .init(a);
        defer arena.deinit();
        const text = try s.text(arena.allocator());
        if (std.mem.indexOf(u8, text, "/home/ada") != null) @panic("the home folder is in the report");
        if (s.report) |*r| if ((try r.url(arena.allocator(), "")).len > crash_report.max_url) @panic("an address too long");
    }
}

test "the report when memory runs out" {
    try core.testing.expectAllocationFailureSafe(target, sample ++ next_start);
}

test "fuzz: a report never holds the home folder, its address always opens" {
    try core.testing.fuzzParser(target, &.{ sample, next_start, "2026-12-24 20:34:11.518Z error: crash: \n" });
}

const Scene = struct {
    regular: font.Font,
    semibold: font.Font,
    ui: Ui = undefined,
    state: crash_report.State = .{ .gpa = gpa, .offering = true },
    strip: bz_ui.Id = .none,
    id: bz_ui.Id = .none,
    open: bool = false,
    asked: crash_report.Asked = .none,
    now: u64 = 0,

    fn init(s: *Scene) !void {
        s.* = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
        s.ui = .init(gpa, .{ .regular = &s.regular, .semibold = &s.semibold }, try .fromLogical(900, 700, .one), .{});
    }

    fn deinit(s: *Scene) void {
        s.state.deinit();
        s.ui.deinit();
    }

    fn frame(s: *Scene) !void {
        const ui = &s.ui;
        s.now += 20 * std.time.ns_per_ms;
        try ui.begin(s.now);
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        s.strip = ui.id(@src());
        if (s.state.offering) switch (try crash_report.strip(ui, s.strip)) {
            .none => {},
            .see => {
                s.state.offering = false;
                try s.state.take(sample, "/home/ada", "ada", .crash);
                s.open = true;
            },
            .dismiss => s.state.offering = false,
        };
        ui.close();
        s.id = ui.id(@src());
        if (s.open) {
            const asked = try crash_report.sheet(ui, &s.state, s.id, &s.open, null, .{ .w = 900, .h = 700 });
            if (asked != .none) s.asked = asked;
        }
        _ = try ui.end();
    }

    fn click(s: *Scene, id: bz_ui.Id) !void {
        const r = s.ui.interaction(id).rect orelse return error.NotShown;
        const x = r.x + r.w / 2;
        const y = r.y + r.h / 2;
        try s.ui.feed(&.{.{ .time = s.now, .kind = .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } } }});
        try s.frame();
        for ([_]bool{ true, false }) |down| {
            try s.ui.feed(&.{.{ .time = s.now, .kind = .{ .pointer_button = .{ .button = .left, .pressed = down, .pos = .{ .x = x, .y = y } } } }});
            try s.frame();
        }
        for (0..20) |_| try s.frame();
    }

    fn says(s: *Scene, words: []const u8) bool {
        for (s.ui.packet()) |d| if (d == .text and std.mem.indexOf(u8, d.text.s, words) != null) return true;
        return false;
    }
};

test "offered, seen whole without names, then what the person asks" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    for (0..5) |_| try s.frame();
    try testing.expect(s.says("stopped because of an error"));
    try s.click(crash_report.seeId(s.strip));
    try testing.expect(!s.state.offering);
    try testing.expect(s.says("Segmentation fault"));
    try testing.expect(s.says("photo-1.ORF"));
    try testing.expect(!s.says("ada"));
    try testing.expectEqual(crash_report.Asked.none, s.asked);
    inline for (.{ .{ crash_report.saveId, .save }, .{ crash_report.copyId, .copy }, .{ crash_report.githubId, .github } }) |x| {
        try s.click(x[0](s.id));
        try testing.expectEqual(@as(crash_report.Asked, x[1]), s.asked);
    }
}

test "dismissed: nothing more is said" {
    var s: Scene = undefined;
    try s.init();
    defer s.deinit();
    for (0..5) |_| try s.frame();
    try s.click(crash_report.dismissId(s.strip));
    try testing.expect(!s.open and !s.state.offering);
    try testing.expect(!s.says("stopped because of an error"));
}

test "looked for in the log's folder, the old file too" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var s: crash_report.State = .{ .gpa = gpa };
    defer s.deinit();
    s.look(io, tmp.dir);
    try testing.expect(!s.offering);
    try tmp.dir.writeFile(io, .{ .sub_path = logging.old_name, .data = sample });
    try tmp.dir.writeFile(io, .{ .sub_path = logging.file_name, .data = next_start });
    s.look(io, tmp.dir);
    try testing.expect(s.offering);
    try s.open(io, tmp.dir, null, null, 4300);
    try testing.expectEqual(5, s.report.?.crash.len);
}

test "lines of other threads and windows among the crash's: it is whole, they came before" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const other = "2026-12-24 20:34:11.518Z info: thumbnails: 12 made\n";
    // Before the line naming the process, and after it.
    for ([_][]const u8{ "2026-12-24 20:34:11.518Z error: crash: Bayerz", "2026-12-24 20:34:11.519Z error: crash:   bayerz 0x2f41c3" }) |where| {
        const at = std.mem.indexOf(u8, sample, where).?;
        const log = try std.mem.concat(a, u8, &.{ sample[0..at], other, next_start, sample[at..] });
        const r = (try Report.read(a, log, .crash)).?;
        try testing.expectEqual(5, r.crash.len);
        try testing.expect(std.mem.endsWith(u8, r.crash[0], "Segmentation fault at 0x10"));
        try testing.expect(std.mem.endsWith(u8, r.head[0], "process 4242"));
        try testing.expect(std.mem.endsWith(u8, r.before[r.before.len - 1], "12 made"));
    }
    // Two crashes one after the other: the last alone.
    const twice = (try Report.read(a, sample ++ sample, .crash)).?;
    try testing.expectEqual(5, twice.crash.len);
}

test "a crash dealt with: the next report is on this run" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = logging.file_name, .data = sample ++ next_start });
    var s: crash_report.State = .{ .gpa = gpa };
    defer s.deinit();
    s.look(io, tmp.dir);
    try s.open(io, tmp.dir, null, null, 4300);
    try testing.expectEqual(5, s.report.?.crash.len);
    s.settled();
    try s.open(io, tmp.dir, null, null, 4300);
    try testing.expectEqual(0, s.report.?.crash.len);
    try testing.expect(std.mem.endsWith(u8, s.report.?.head[0], "process 4300"));
    // The crash gone from the log meanwhile: this run's, not nothing.
    s.crashed = true;
    try tmp.dir.writeFile(io, .{ .sub_path = logging.file_name, .data = next_start });
    try s.open(io, tmp.dir, null, null, 4300);
    try testing.expectEqual(0, s.report.?.crash.len);
}
