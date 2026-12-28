//! What a crash left in the log, offered at the next start as a report the person reads whole
//! and gives, or not: saved, copied, or put in a new GitHub issue in the browser. Nothing is
//! sent from here. The names of photos and folders are left out before anything is shown.

const std = @import("std");
const bz_ui = @import("bz_ui");
const core = @import("bz_core");
const log_copy = @import("log_copy.zig");
const logging = @import("logging.zig");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Writer = std.Io.Writer;
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const w = bz_ui.widgets;

/// Written to the log once a crash has been offered: it is not offered again.
pub const offered = "crash report offered";
pub const issues = "https://github.com/pankaspe/bayerz/issues/new";
/// The longest address given to the browser: GitHub refuses those over 8 KB.
pub const max_url = 7000;
/// The lines shown of what came before.
const max_before = 24;
/// The most lines a crash and what was written among them take.
const max_split = 200;
/// The most of one line.
const max_line = 300;
/// The most characters of what the person was doing: what the field shows.
const max_note = 80;

/// A log line's words after its time and level; null: not a line of the log.
fn message(line: []const u8) ?[]const u8 {
    const time = "2026-12-22 21:05:09.120Z ".len;
    if (line.len <= time or line[time - 2] != 'Z') return null;
    const colon = std.mem.indexOfPos(u8, line, time, ": ") orelse return null;
    return line[colon + 2 ..];
}

fn says(line: []const u8, start: []const u8) bool {
    return std.mem.startsWith(u8, message(line) orelse return false, start);
}

fn ofCrash(line: []const u8) bool {
    return says(line, "crash: ");
}

/// The log `bytes` ends with a crash not offered yet.
pub fn pending(bytes: []const u8) bool {
    var lines = std.mem.splitBackwardsScalar(u8, bytes, '\n');
    while (lines.next()) |l| {
        if (ofCrash(l)) return true;
        if (says(l, offered)) return false;
    }
    return false;
}

/// What a report is about.
pub const About = union(enum) {
    /// The last crash in the log.
    crash,
    /// The session of this process, still running.
    process: i64,
};

/// The lines of a report, in the log's bytes.
pub const Report = struct {
    /// The session's start, the system, the graphics card.
    head: []const []const u8 = &.{},
    crash: []const []const u8 = &.{},
    /// What came before the crash, or the session's last lines.
    before: []const []const u8 = &.{},

    /// The report on `about` from the log `bytes`, null when it is not there.
    pub fn read(arena: Allocator, bytes: []const u8, about: About) Allocator.Error!?Report {
        var lines: std.ArrayList([]const u8) = .empty;
        var it = std.mem.splitScalar(u8, bytes, '\n');
        while (it.next()) |l| if (l.len > 0) try lines.append(arena, cut(l));
        const all = lines.items;

        var end = all.len;
        var crash: []const []const u8 = &.{};
        if (about == .crash) {
            while (end > 0 and !ofCrash(all[end - 1])) end -= 1;
            if (end == 0) return null;
            // Another thread's or window's line may stand between its lines: that came before.
            var own: std.ArrayList([]const u8) = .empty;
            var others: std.ArrayList([]const u8) = .empty;
            var first = end;
            // Its second line, which names the process, was met: the next is its first.
            var named = false;
            while (first > 0) {
                const l = all[first - 1];
                if (!ofCrash(l)) {
                    if (own.items.len + others.items.len >= max_split) break;
                    try others.append(arena, l);
                    first -= 1;
                    continue;
                }
                const names = says(l, "crash: Bayerz ") and processOf(l) != null;
                // An older crash's: this one's first line is not in the log.
                if (named and (names or says(l, "crash:  "))) break;
                try own.append(arena, l);
                first -= 1;
                if (named) break;
                named = names;
            }
            std.mem.reverse([]const u8, own.items);
            std.mem.reverse([]const u8, others.items);
            crash = own.items;
            @memcpy(all[first..][0..others.items.len], others.items);
            end = first + others.items.len;
        }
        const process: ?[]const u8 = switch (about) {
            .process => |p| try std.fmt.allocPrint(arena, "{d}", .{p}),
            .crash => for (crash) |l| {
                if (processOf(l)) |p| break p;
            } else null,
        };
        // Where its session starts: another window's may stand between.
        var start = end;
        while (start > 0) {
            start -= 1;
            if (!says(all[start], "session started: ")) continue;
            const p = process orelse break;
            if (std.mem.eql(u8, processOf(all[start]) orelse continue, p)) break;
        } else {
            if (about == .process) return null;
        }
        var head: std.ArrayList([]const u8) = .empty;
        var before: std.ArrayList([]const u8) = .empty;
        for (all[start..end]) |l| {
            const facts = for ([_][]const u8{ "session started: ", "system: ", "graphics card: ", "developing on " }) |s| {
                if (says(l, s)) break true;
            } else false;
            if (!facts) try before.append(arena, l) else if (head.items.len < 3) try head.append(arena, l);
        }
        const from = before.items.len -| max_before;
        return .{ .head = head.items, .crash = crash, .before = before.items[from..] };
    }

    /// The report as text, with the last `last` of the lines before and `trace` of the crash's.
    pub fn write(r: *const Report, out: *Writer, last: usize, trace: usize) Writer.Error!void {
        if (r.head.len == 0) try out.writeAll("Bayerz " ++ core.version ++ "\n");
        for (r.head) |l| try out.print("{s}\n", .{l});
        if (r.crash.len > 0) {
            try out.writeByte('\n');
            for (r.crash[0..@min(trace, r.crash.len)], 0..) |l, i| try out.print("{s}\n", .{if (i == 0) l else message(l).?});
        }
        const from = r.before.len -| last;
        if (from == r.before.len) return;
        try out.writeAll(if (r.crash.len > 0) "\nBefore it:\n" else "\nLast lines:\n");
        for (r.before[from..]) |l| try out.print("{s}\n", .{l});
    }

    /// The address of a new GitHub issue holding the report, shortened until it can be opened:
    /// the oldest lines go first, then the end of the trace.
    pub fn url(r: *const Report, arena: Allocator, note: []const u8) Allocator.Error![]const u8 {
        var last = r.before.len;
        var trace = r.crash.len;
        while (true) {
            var body: Writer.Allocating = .init(arena);
            r.issue(&body.writer, note, last, trace) catch return error.OutOfMemory;
            var out: Writer.Allocating = .init(arena);
            r.address(&out.writer, body.written()) catch return error.OutOfMemory;
            if (out.written().len <= max_url or (last == 0 and trace <= 2)) return out.written();
            if (last > 0) last -= 1 else trace -= 1;
        }
    }

    fn issue(r: *const Report, out: *Writer, note: []const u8, last: usize, trace: usize) Writer.Error!void {
        if (note.len > 0) try out.print("{s}\n\n", .{note});
        try out.writeAll("```\n");
        try r.write(out, last, trace);
        try out.writeAll("```\n");
    }

    fn address(r: *const Report, out: *Writer, body: []const u8) Writer.Error!void {
        try out.writeAll(issues ++ "?title=");
        try encode(out, if (r.crash.len > 0) message(r.crash[0]).? else "Problem: ");
        try out.writeAll("&body=");
        try encode(out, body);
    }
};

/// `line`, whole characters of at most `max_line` bytes.
fn cut(line: []const u8) []const u8 {
    if (line.len <= max_line) return line;
    var n: usize = max_line;
    while (n > 0 and line[n] & 0xc0 == 0x80) n -= 1;
    return line[0..n];
}

/// The number after `process ` in a session's or a crash's line.
fn processOf(line: []const u8) ?[]const u8 {
    const word = ", process ";
    const at = std.mem.lastIndexOf(u8, line, word) orelse return null;
    const rest = line[at + word.len ..];
    const n = std.mem.indexOfNone(u8, rest, "0123456789") orelse rest.len;
    return if (n > 0) rest[0..n] else null;
}

/// `bytes` as part of an address.
pub fn encode(out: *Writer, bytes: []const u8) Writer.Error!void {
    for (bytes) |c| switch (c) {
        'a'...'z', 'A'...'Z', '0'...'9', '-', '_', '.', '~' => try out.writeByte(c),
        else => try out.print("%{X:0>2}", .{c}),
    };
}

pub const Asked = enum { none, save, copy, github };

/// What became of what was asked, under the report.
pub const Said = enum {
    copied,
    no_clipboard,
    opened,
    /// No browser: the address is in the clipboard.
    not_opened,
    /// The same, for a page with no report in its address.
    page_not_opened,

    pub fn text(s: Said) Str {
        return switch (s) {
            .copied => .report_copied,
            .no_clipboard => .file_no_clipboard,
            .opened => .report_opened,
            .not_opened => .report_not_opened,
            .page_not_opened => .page_not_opened,
        };
    }
};

pub const State = struct {
    gpa: Allocator,
    /// The last run ended with a crash: the line under the bars.
    offering: bool = false,
    /// Written down that it was offered.
    noted: bool = false,
    /// This run was started after a crash: the report is on that one, until it is dismissed or
    /// given (saved, copied, opened).
    crashed: bool = false,
    arena: std.heap.ArenaAllocator.State = .{},
    report: ?Report = null,
    /// What the person was doing, in their words.
    note: w.Edit = .{ .limit = max_note, .all = false },
    said: ?Said = null,

    pub fn deinit(s: *State) void {
        s.forget();
    }

    fn forget(s: *State) void {
        var arena = s.arena.promote(s.gpa);
        arena.deinit();
        s.arena = .{};
        s.report = null;
        s.said = null;
    }

    /// Looks in `logs` for a crash of a run before this one; once, at the start.
    pub fn look(s: *State, io: Io, logs: Io.Dir) void {
        const bytes = log_copy.both(s.gpa, io, logs) catch return;
        defer s.gpa.free(bytes);
        s.crashed = pending(bytes);
        s.offering = s.crashed;
    }

    /// Reads the report from `logs`, the names left out.
    pub fn open(s: *State, io: Io, logs: Io.Dir, home: ?[]const u8, user: ?[]const u8, process: i64) !void {
        const bytes = try log_copy.both(s.gpa, io, logs);
        defer s.gpa.free(bytes);
        if (s.crashed) {
            try s.take(bytes, home, user, .crash);
            if (s.report != null) return;
        }
        try s.take(bytes, home, user, .{ .process = process });
    }

    /// The crash was dealt with: the next report is on this run.
    pub fn settled(s: *State) void {
        s.offering = false;
        s.crashed = false;
    }

    pub fn take(s: *State, bytes: []const u8, home: ?[]const u8, user: ?[]const u8, about: About) Allocator.Error!void {
        s.forget();
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        errdefer arena.deinit();
        var out: Writer.Allocating = .init(arena.allocator());
        log_copy.anonymous(s.gpa, bytes, home, user, &out.writer) catch return error.OutOfMemory;
        s.report = try Report.read(arena.allocator(), out.written(), about);
        s.arena = arena.state;
    }

    /// The whole report as text, what the person wrote first.
    pub fn text(s: *const State, arena: Allocator) Allocator.Error![]const u8 {
        const r = if (s.report) |*x| x else return "";
        var out: Writer.Allocating = .init(arena);
        const note = s.typed();
        if (note.len > 0) out.writer.print("{s}\n\n", .{note}) catch return error.OutOfMemory;
        r.write(&out.writer, r.before.len, r.crash.len) catch return error.OutOfMemory;
        return out.written();
    }

    pub fn typed(s: *const State) []const u8 {
        return std.mem.trim(u8, s.note.slice(), " ");
    }
};

pub const Answer = enum { none, see, dismiss };

/// The line under the bars after a crash.
pub fn strip(ui: *Ui, id: Id) Ui.Error!Answer {
    const t = &ui.theme;
    var answer: Answer = .none;
    try ui.open(.none, .{ .width = .fill, .direction = .column });
    try ui.open(.none, .{ .width = .fill, .height = .px(36), .padding = .xy(12, 0), .gap = 8, .align_y = .center, .fill = t.panel });
    try ui.textIn(.none, .{ .str = .report_offer }, .{ .size = t.text_size, .color = t.text }, .{ .width = .fill, .clip = true });
    if (try w.button(ui, seeId(id), .{ .str = .report_see }, .{})) answer = .see;
    if (try w.button(ui, dismissId(id), .{ .str = .report_dismiss }, .{})) answer = .dismiss;
    ui.close();
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
    ui.close();
    return answer;
}

/// The report's sheet, while `open.*`; `saved` is what became of the last copy saved.
pub fn sheet(ui: *Ui, s: *State, id: Id, open: *bool, saved: ?Ui.Label, area: Ui.Rect) Ui.Error!Asked {
    var asked: Asked = .none;
    const t = &ui.theme;
    const text: Ui.TextStyle = .{ .size = t.text_size, .color = t.text };
    const small: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    const sh = try w.sheet(ui, id, open, .{ .str = .sheet_report }, .{ .area = area, .width = 640 }) orelse return .none;
    defer sh.end();
    const r = if (s.report) |*x| x else {
        try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .settings_log_none }, text, .{});
        return .none;
    };
    try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = if (r.crash.len > 0) .report_crash else .report_session }, text, .{});

    try ui.open(.none, .{ .width = .fill, .direction = .column, .gap = 4, .padding = .{ .right = 8 } });
    try ui.text(.none, .{ .str = .report_doing }, small);
    const field = noteId(id);
    if (ui.interaction(field).focused) {
        if (try w.textField(ui, field, &s.note, .{ .accept = w.labelChar, .quiet = true })) |_| {
            ui.setFocus(.none);
            ui.requestFrame();
        }
    } else _ = try w.textField(ui, field, &s.note, .{ .accept = w.labelChar, .quiet = true });
    ui.close();

    // The rest of the sheet and the air above it take about 330.
    const sc = try w.scroll(ui, Id.from(id, @src(), 0), .{ .up_to = std.math.clamp(area.h - 330, 100, 360), .padding = .{ .right = 12 } });
    var out: Writer.Allocating = .init(ui.arena());
    r.write(&out.writer, r.before.len, r.crash.len) catch return error.OutOfMemory;
    var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, out.written(), "\n"), '\n');
    var i: usize = 0;
    while (lines.next()) |l| : (i += 1) {
        if (l.len == 0) try ui.leaf(.none, .{ .height = .px(8) }) else try w.paragraph(ui, Id.from(id, @src(), i), .{ .data = l }, .{ .size = t.small_size, .color = t.text }, .{});
    }
    try sc.end();

    try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .report_note }, small, .{});
    if (saved orelse if (s.said) |x| Ui.Label{ .str = x.text() } else null) |x| try w.paragraph(ui, Id.from(id, @src(), 0), x, text, .{});
    try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center, .align_x = .end });
    if (try w.button(ui, saveId(id), .{ .str = .report_save }, .{})) asked = .save;
    if (try w.button(ui, copyId(id), .{ .str = .report_copy }, .{})) asked = .copy;
    if (try w.button(ui, githubId(id), .{ .str = .report_github }, .{ .kind = .primary })) asked = .github;
    ui.close();
    return asked;
}

pub fn seeId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

pub fn dismissId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

pub fn noteId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

pub fn saveId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

pub fn copyId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

pub fn githubId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

/// The log `--png-report` shows, and the tests read.
pub const sample =
    \\2026-12-24 20:31:02.101Z info: session started: Bayerz 0.13.10 (fast, znver3), process 4242
    \\2026-12-24 20:31:02.102Z info: system: Fedora Linux 43, Linux 6.18.5, 12 processors
    \\2026-12-24 20:31:02.390Z info: graphics card: AMD Radeon RX 6650 XT (RADV NAVI23)
    \\2026-12-24 20:33:40.007Z warning: "/home/ada/Foto estate/_1010001.ORF": the edit is from a newer version
    \\2026-12-24 20:34:11.518Z error: crash: Segmentation fault at 0x10
    \\2026-12-24 20:34:11.518Z error: crash: Bayerz 0.13.10 (fast, znver3), process 4242, thread 4251
    \\2026-12-24 20:34:11.519Z error: crash:   bayerz 0x2f41c3
    \\2026-12-24 20:34:11.519Z error: crash:   bayerz 0x2f0a17
    \\2026-12-24 20:34:11.519Z error: crash:   libc.so.6+0x8b2aa
    \\
;

test {
    _ = @import("tests/crash_report_test.zig");
}
