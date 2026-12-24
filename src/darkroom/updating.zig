//! Updates from the window: the latest release looked for when the person asks (never by
//! itself), what is new in it, installed when they say so, and the version before gone back
//! to. The same steps as `bayerz update`, on a lane of their own; what is installed starts
//! with the next start.

const std = @import("std");
const Allocator = std.mem.Allocator;
const dist = @import("bz_dist");
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const w = bz_ui.widgets;
const update = dist.update;
const Lane = @import("Lane.zig").Lane;

pub const Kind = enum { look, install, back };

/// What the window and the lane share while it works.
pub const Shared = struct {
    meter: dist.fetch.Meter = .{},
    /// The download is done and checked: past stopping.
    installing: std.atomic.Value(bool) = .init(false),
};

/// The list of changes of a release, to be read.
pub const News = struct {
    arena: std.heap.ArenaAllocator.State,
    list: dist.changes.Changes,

    pub fn deinit(n: *News, gpa: Allocator) void {
        var arena = n.arena.promote(gpa);
        arena.deinit();
        n.* = undefined;
    }

    /// `text`'s blocks after `from`, up to `to`.
    pub fn read(gpa: Allocator, text: []const u8, from: []const u8, to: dist.release.Version) !News {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        errdefer arena.deinit();
        const list = try dist.changes.between(arena.allocator(), text, try .parse(from), to);
        return .{ .arena = arena.state, .list = list };
    }
};

pub const Task = struct {
    gpa: Allocator,
    io: std.Io,
    source: update.Source,
    version: []const u8,
    kind: Kind,
    shared: *Shared,
    /// What to install (the window's, unchanged meanwhile).
    latest: ?update.Latest = null,
    /// The versions as the person was shown them.
    installed: ?update.Installed = null,
    /// What was found by a look.
    found: ?update.Latest = null,
    news: ?News = null,
    failed: ?anyerror = null,

    pub fn run(t: *Task) void {
        t.work() catch |err| {
            if (!@import("builtin").is_test) std.log.warn("update: {t} failed ({t})", .{ t.kind, err });
            t.failed = err;
        };
    }

    fn work(t: *Task) !void {
        var cause: ?anyerror = null;
        errdefer if (cause) |e| if (!@import("builtin").is_test) std.log.warn("update: {t}", .{e});
        if (t.kind == .back) {
            _ = try update.back(t.io, t.source.location() orelse return error.NotManaged, if (t.installed) |*i| i else return error.NotManaged, &cause);
            return;
        }
        var session: update.Session = .init(t.gpa, t.io, t.source);
        defer session.deinit();
        session.https.meter = &t.shared.meter;
        switch (t.kind) {
            .back => unreachable,
            .look => {
                t.found = try session.latest();
                const found = &t.found.?;
                if (found.order != .gt) return;
                // The update can be installed without its list of changes.
                t.news = t.changes(&session, found) catch |err| blk: {
                    if (err == error.Stopped) return err;
                    if (!@import("builtin").is_test) std.log.warn("update: the list of changes cannot be read ({t})", .{err});
                    break :blk null;
                };
            },
            .install => {
                const l = &t.latest.?;
                var programs = try session.programs(l);
                defer programs.deinit(t.gpa);
                t.shared.installing.store(true, .release);
                // Stopped while the last bytes were checked.
                if (t.shared.meter.stop.load(.acquire)) return error.Stopped;
                const done = try update.apply(t.gpa, t.io, t.source.location() orelse return error.NotManaged, if (t.installed) |*i| i else return error.NotManaged, l.archive.version, &programs, &cause);
                if (done.tidy) |e| if (!@import("builtin").is_test) std.log.warn("update: older versions could not be removed ({t})", .{e});
            },
        }
    }

    fn changes(t: *Task, session: *update.Session, found: *const update.Latest) !?News {
        const text = try session.changes(found) orelse return null;
        defer t.gpa.free(text);
        return try News.read(t.gpa, text, t.version, found.archive.version);
    }

    pub fn deinit(t: *Task) void {
        if (t.found) |*f| f.deinit(t.gpa);
        if (t.news) |*n| n.deinit(t.gpa);
        t.* = undefined;
    }
};

/// What a finished task calls for beyond the sheet.
pub const Done = enum { nothing, installed, went_back };

pub const State = struct {
    gpa: Allocator,
    io: std.Io,
    source: update.Source,
    /// The running version.
    version: []const u8,
    lane: Lane(Task),
    shared: Shared = .{},
    /// What the lane does.
    doing: ?Kind = null,
    latest: ?update.Latest = null,
    news: ?News = null,
    failed: ?struct { kind: Kind, err: anyerror } = null,
    installed: ?update.Installed = null,

    pub fn init(gpa: Allocator, io: std.Io, source: update.Source, version: []const u8) State {
        return .{ .gpa = gpa, .io = io, .source = source, .version = version, .lane = .{ .io = io } };
    }

    pub fn deinit(s: *State) void {
        s.stop();
        s.forget();
    }

    /// Ends the lane: a download is dropped, an install under way finished.
    pub fn stop(s: *State) void {
        s.shared.meter.stop.store(true, .release);
        if (s.lane.stop()) |t| {
            var left = t;
            left.deinit();
        }
        s.doing = null;
    }

    fn forget(s: *State) void {
        if (s.latest) |*l| l.deinit(s.gpa);
        if (s.news) |*n| n.deinit(s.gpa);
        s.latest = null;
        s.news = null;
        s.failed = null;
    }

    /// The sheet was asked for: the latest release looked for, unless something is under way
    /// or a version already waits for the next start.
    pub fn look(s: *State) void {
        if (s.doing != null) return;
        s.installed = .read(s.io, s.source.location());
        s.forget();
        if (s.waiting() == null) s.give(.look);
    }

    pub fn give(s: *State, kind: Kind) void {
        if (s.doing != null) return;
        s.shared.meter.received.store(0, .monotonic);
        s.shared.meter.expected.store(0, .monotonic);
        s.shared.meter.stop.store(false, .release);
        s.shared.installing.store(false, .release);
        s.failed = null;
        s.doing = kind;
        s.lane.give(.{ .gpa = s.gpa, .io = s.io, .source = s.source, .version = s.version, .kind = kind, .shared = &s.shared, .latest = s.latest, .installed = s.installed });
    }

    /// Takes what the lane finished; null: nothing.
    pub fn step(s: *State) ?Done {
        var t = s.lane.take() orelse return null;
        defer t.deinit();
        s.doing = null;
        s.installed = .read(s.io, s.source.location());
        if (t.failed) |err| {
            // Stopping is no failure.
            if (err != error.Stopped) s.failed = .{ .kind = t.kind, .err = err };
            return .nothing;
        }
        switch (t.kind) {
            .look => {
                s.forget();
                s.latest = t.found;
                s.news = t.news;
                t.found = null;
                t.news = null;
                return .nothing;
            },
            .install => return .installed,
            .back => return .went_back,
        }
    }

    /// The version that starts next, when it is not the running one.
    pub fn waiting(s: *const State) ?[]const u8 {
        const i = if (s.installed) |*x| x else return null;
        const loc = s.source.location() orelse return null;
        return if (std.mem.eql(u8, i.current(), loc.version)) null else i.current();
    }

    /// The version going back returns to, when that can be done now.
    fn earlier(s: *const State) ?[]const u8 {
        if (s.doing != null or s.waiting() != null) return null;
        return if (s.installed) |*i| i.previous() else null;
    }
};

/// Why a step failed, in words.
pub fn why(err: anyerror) Str {
    return switch (err) {
        error.NoKey, error.NoPlatform, error.NotARelease, error.NoArchive, error.NotManaged => .update_why_other,
        error.NotFound => .update_why_none,
        error.Network, error.TimedOut, error.BadResponse, error.TooManyRedirects, error.NotHttps => .update_why_network,
        error.Certificates => .update_why_certificates,
        error.Busy => .update_why_busy,
        error.CannotOpen, error.CannotLock, error.CannotWrite, error.CannotSwitch => .update_why_folder,
        error.DoesNotRun => .update_why_does_not_run,
        error.NoPrevious => .update_why_no_previous,
        error.OutOfMemory => .update_why_memory,
        error.Changed, error.AlreadyCurrent => .update_why_changed,
        // A signature, a checksum or a layout that does not hold.
        else => .update_why_untrusted,
    };
}

pub const Asked = enum { none, restart };

const width = 560;
/// Between the sheet's edges: its margins and border taken off.
const inner = width - 34;

/// The sheet, while `open.*`.
pub fn sheet(ui: *Ui, s: *State, id: Id, open: *bool, area: Ui.Rect) !Asked {
    var asked: Asked = .none;
    const t = &ui.theme;
    const text: Ui.TextStyle = .{ .size = t.text_size, .color = t.text };
    const dim: Ui.TextStyle = .{ .size = t.text_size, .color = t.text_dim };
    const small: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    const sh = try w.sheet(ui, id, open, .{ .str = .sheet_updates }, .{ .area = area, .width = width, .note = try ui.format(.about_version, &.{s.version}) }) orelse return .none;
    defer sh.end();
    const words = Id.from(id, @src(), 0);
    const main = mainId(id);
    if (s.doing) |doing| {
        // How far it is, a few times a second.
        ui.wakeAt(ui.now + 100 * std.time.ns_per_ms);
        const installing = doing == .install and s.shared.installing.load(.acquire);
        const got = s.shared.meter.received.load(.monotonic);
        const of = s.shared.meter.expected.load(.monotonic);
        if (doing == .install and !installing) {
            try w.paragraph(ui, words, if (of > 0) try ui.format(.update_downloading_of, &.{ try megabytes(ui, got), try megabytes(ui, of) }) else .{ .str = .update_downloading }, text, .{});
            const part: f32 = if (of > 0) @floatCast(std.math.clamp(@as(f64, @floatFromInt(got)) / @as(f64, @floatFromInt(of)), 0, 1)) else 0;
            try ui.open(.none, .{ .width = .fill, .height = .px(6), .radius = 3, .fill = t.control });
            try ui.leaf(.none, .{ .width = .px(@round(inner * part)), .height = .px(6), .radius = 3, .fill = t.accent });
            ui.close();
        } else try w.paragraph(ui, words, .{ .str = if (doing == .look) .update_looking else .update_installing }, text, .{});
        if (!installing and doing != .back) {
            try buttons(ui);
            if (try w.button(ui, main, .{ .str = .update_stop }, .{})) {
                s.shared.meter.stop.store(true, .release);
                if (doing == .look) open.* = false;
            }
            ui.close();
        }
        return asked;
    }
    if (s.waiting()) |next| {
        try w.paragraph(ui, words, try ui.format(.update_waiting, &.{next}), text, .{});
        try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .update_waiting_note }, dim, .{});
        try buttons(ui);
        if (try w.button(ui, Id.from(id, @src(), 0), .{ .str = .update_later }, .{})) open.* = false;
        if (try w.button(ui, main, .{ .str = .update_restart }, .{ .kind = .primary })) asked = .restart;
        ui.close();
        return asked;
    }
    if (s.failed) |f| {
        try w.paragraph(ui, words, .{ .str = why(f.err) }, text, .{});
        if (f.kind == .install) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .update_unchanged }, dim, .{});
        try buttons(ui);
        if (try w.button(ui, main, .{ .str = .update_again }, .{})) {
            if (f.kind == .look or f.err == error.Changed) s.look() else s.give(f.kind);
            ui.requestFrame();
        }
        ui.close();
    } else if (s.latest) |*l| {
        const name = try ui.print("{f}", .{l.archive.version});
        if (l.order == .gt) {
            try w.paragraph(ui, words, try ui.format(.update_available, &.{name}), .{ .size = t.text_size, .weight = .semibold, .color = t.text }, .{});
            try news(ui, s, Id.from(id, @src(), 0), area.h);
            if (s.installed == null) {
                try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .update_why_other }, dim, .{});
            } else {
                try buttons(ui);
                try ui.textIn(.none, .{ .str = .update_signed }, small, .{ .width = .fill, .clip = true });
                if (try w.button(ui, main, try ui.format(.update_install, &.{name}), .{ .kind = .primary })) {
                    s.give(.install);
                    ui.requestFrame();
                }
                ui.close();
            }
        } else try w.paragraph(ui, words, if (l.order == .eq) .{ .str = .update_none } else try ui.format(.update_older, &.{name}), text, .{});
    } else {
        // A look stopped.
        try buttons(ui);
        if (try w.button(ui, main, .{ .str = .update_again }, .{})) {
            s.look();
            ui.requestFrame();
        }
        ui.close();
    }
    if (s.earlier()) |previous| {
        try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.popup_border });
        try ui.open(.none, .{ .width = .fill, .gap = 12, .align_y = .center });
        try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .update_back_note }, small, .{});
        if (try w.button(ui, backId(id), try ui.format(.update_back, &.{previous}), .{})) {
            s.give(.back);
            ui.requestFrame();
        }
        ui.close();
    }
    return asked;
}

/// The sheet's main button.
pub fn mainId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

/// The button that goes back to the version before.
pub fn backId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

/// A row of buttons at the right; closed by the caller.
fn buttons(ui: *Ui) !void {
    try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center, .align_x = .end });
}

fn megabytes(ui: *Ui, bytes: u64) ![]const u8 {
    return ui.number("{d:.1}", .{@as(f64, @floatFromInt(bytes)) / 1e6});
}

/// What is new, in a box that scrolls.
fn news(ui: *Ui, s: *const State, id: Id, area_h: f32) !void {
    const t = &ui.theme;
    const n = if (s.news) |*x| x else return w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .update_no_news }, .{ .size = t.text_size, .color = t.text_dim }, .{});
    // The rest of the sheet and the air above it take about 260.
    const sc = try w.scroll(ui, id, .{ .up_to = std.math.clamp(area_h - 260, 100, 420) });
    for (n.list.blocks, 0..) |b, i| {
        const row = Id.from(id, @src(), i);
        const label: Ui.Label = .{ .data = b.text };
        switch (b.kind) {
            .version => try w.paragraph(ui, row, label, .{ .size = t.text_size, .weight = .semibold, .color = t.text }, .{ .top = if (i == 0) 0 else 12, .right = 12, .bottom = 4 }),
            .heading => try w.paragraph(ui, row, label, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim }, .{ .top = 4, .right = 12, .bottom = 4 }),
            .paragraph => try w.paragraph(ui, row, label, .{ .size = t.text_size, .color = t.text }, .{ .right = 12, .bottom = 6 }),
            .point => {
                try ui.open(.none, .{ .width = .fill, .gap = 8 });
                try ui.text(.none, .{ .data = "•" }, .{ .size = t.text_size, .color = t.text_dim });
                try w.paragraph(ui, row, label, .{ .size = t.text_size, .color = t.text }, .{ .right = 12, .bottom = 6 });
                ui.close();
            },
        }
    }
    if (n.list.cut) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .update_news_cut }, .{ .size = t.text_size, .color = t.text_dim }, .{});
    try sc.end();
}

/// The list `--png-updates` shows.
pub const sample =
    \\## [9.0.0] - 2030-01-01
    \\
    \\### Added
    \\- **Something new**: said in a line long enough to go on under itself, as most of the lines
    \\  of a list of changes do.
    \\- Something else.
    \\
    \\### Fixed
    \\- What did not work, works.
;

test {
    _ = @import("tests/updating_test.zig");
}
