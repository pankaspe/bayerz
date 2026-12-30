//! Tags given to the Library's photos: the chosen photo's in its panel, each with a × and a
//! line to add more (`panel`); and the box the key T opens over one or more photos (`box`),
//! with every tag the Library knows, ticked when all the photos have it, dashed when some do.

const std = @import("std");
const Allocator = std.mem.Allocator;
const tags = @import("bz_core").tags;
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const w = bz_ui.widgets;

pub const State = struct {
    /// The panel's line, and the photo it is typed for (a hash of its path).
    edit: w.Edit = .{ .limit = 160 },
    of: u64 = 0,
    box: ?Box = null,

    pub fn deinit(st: *State, gpa: Allocator) void {
        st.close(gpa);
        st.* = undefined;
    }

    /// The box opened over the photos `paths` (absolute; copied), whose tags together are
    /// `had` (a set).
    pub fn open(st: *State, gpa: Allocator, paths: []const []const u8, had: []const u8) Allocator.Error!void {
        st.close(gpa);
        var b: Box = .{ .paths = &.{}, .first = try gpa.dupe(u8, had) };
        errdefer gpa.free(b.first);
        const copy = try gpa.alloc([]u8, paths.len);
        var n: usize = 0;
        errdefer {
            for (copy[0..n]) |p| gpa.free(p);
            gpa.free(copy);
        }
        for (paths) |p| {
            copy[n] = try gpa.dupe(u8, p);
            n += 1;
        }
        b.paths = copy;
        st.box = b;
    }

    pub fn close(st: *State, gpa: Allocator) void {
        const b = st.box orelse return;
        for (b.paths) |p| gpa.free(p);
        gpa.free(b.paths);
        gpa.free(b.first);
        st.box = null;
    }
};

pub const Box = struct {
    /// Absolute (owned): the photos it was opened over, whatever is picked since.
    paths: [][]u8,
    /// The tags listed first (a set, owned): those the photos had when it opened, and those
    /// made since; still, so no row moves under the pointer.
    first: []u8,
    edit: w.Edit = .{ .limit = 160 },
    /// The row the arrows are on; null: what is typed.
    at: ?usize = null,
    problem: ?Str = null,
};

/// What to change of the photos: sets, in the frame's arena.
pub const Change = struct { add: []const u8 = "", remove: []const u8 = "" };

/// One of the box's rows: a tag, and how many of the photos have it.
pub const Row = struct { tag: []const u8, count: usize };

/// The rows of a box: `first`'s tags, then the rest of `known`, both in order, those that
/// hold what is typed after the last comma (in `a`).
pub fn rowsOf(a: Allocator, first: []const u8, known: []const []const u8, line: []const u8, of: []const []const u8) Allocator.Error![]Row {
    const want = std.mem.trim(u8, line[if (std.mem.lastIndexOfScalar(u8, line, ',')) |c| c + 1 else 0..], " ");
    var out: std.ArrayList(Row) = .empty;
    var it = tags.iterate(first);
    while (it.next()) |x| if (tags.contains(x, want)) try out.append(a, .{ .tag = x, .count = countOf(of, x) });
    const rest = try a.alloc([]const u8, known.len);
    var n: usize = 0;
    for (known) |x| if (tags.contains(x, want) and !tags.has(first, x)) {
        rest[n] = x;
        n += 1;
    };
    std.mem.sort([]const u8, rest[0..n], {}, struct {
        fn before(_: void, x: []const u8, y: []const u8) bool {
            return tags.order(x, y) == .lt;
        }
    }.before);
    for (rest[0..n]) |x| try out.append(a, .{ .tag = x, .count = countOf(of, x) });
    return out.items;
}

fn countOf(of: []const []const u8, tag: []const u8) usize {
    var n: usize = 0;
    for (of) |set| n += @intFromBool(tags.has(set, tag));
    return n;
}

/// The tags of `set` written as one of `known` where it has them (in `a`).
pub fn spelled(a: Allocator, set: []const u8, known: []const []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = tags.iterate(set);
    while (it.next()) |x| {
        const as = for (known) |k| {
            if (tags.eql(k, x)) break k;
        } else x;
        if (out.items.len > 0) try out.append(a, '\n');
        try out.appendSlice(a, as);
    }
    return out.items;
}

/// Rows shown before the list scrolls.
const rows_shown = 9;
const row_height = 28;

pub const BoxOptions = struct {
    area: Rect,
    /// The tags the Library knows, none twice.
    known: []const []const u8,
    /// The tags of each of the box's photos now (sets).
    of: []const []const u8,
};

/// The box while it is open; what to change of its photos, if anything was asked.
pub fn box(ui: *Ui, st: *State, gpa: Allocator, o: BoxOptions) Ui.Error!?Change {
    const b = if (st.box) |*x| x else return null;
    const t = &ui.theme;
    const a = ui.arena();
    const id = ui.id(@src());
    var shown = true;
    var change: ?Change = null;
    const n = b.paths.len;
    const note: Ui.Label = if (n == 1) .{ .data = std.fs.path.basename(b.paths[0]) } else try ui.format(.tags_photos, &.{try ui.print("{d}", .{n})});
    if (try w.sheet(ui, id, &shown, .{ .str = .tags_title }, .{ .area = o.area, .width = 400, .note = note })) |sh| {
        const fid = Id.from(id, @src(), 0);
        // The line keeps the keys while the box is open.
        if (ui.focus != fid) ui.setFocus(fid);
        const listed = try rowsOf(a, b.first, o.known, b.edit.slice(), o.of);
        const sid = Id.from(id, @src(), 1);
        var escape = false;
        if (ui.peekKey()) |k| if (k.action != .release) switch (k.key) {
            .down, .up => {
                ui.consumeKey();
                b.at = moved(b.at, listed.len, k.key == .down);
                if (b.at) |at| {
                    const top = @as(f32, @floatFromInt(at)) * row_height;
                    try w.scrollReveal(ui, sid, top, top + row_height);
                }
                ui.requestFrame();
            },
            .escape => escape = k.action == .press,
            else => {},
        };
        const was = std.hash.Wyhash.hash(0, b.edit.slice());
        const done = try w.textField(ui, fid, &b.edit, .{ .accept = tags.typedChar, .quiet = true, .hint = .{ .str = .tags_hint }, .icon = w.paintPlus });
        if (std.hash.Wyhash.hash(0, b.edit.slice()) != was) {
            b.at = null;
            b.problem = null;
            ui.requestFrame();
        }
        if (b.problem) |p| try ui.text(.none, .{ .str = p }, .{ .size = t.text_size, .color = t.text });

        const sc = try w.scroll(ui, sid, .{ .up_to = rows_shown * row_height });
        for (listed, 0..) |r, i| {
            const got = try boxRow(ui, Id.from(sid, @src(), std.hash.Wyhash.hash(0, r.tag)), r, n, b.at == i);
            if (got) change = try toggled(a, r, n);
        }
        if (listed.len == 0) {
            const typing = std.mem.trim(u8, b.edit.slice(), " ,").len > 0;
            try w.paragraph(ui, Id.from(id, @src(), 2), .{ .str = if (typing) .tags_new else .tags_none }, .{ .size = t.text_size - 1, .color = t.text_dim }, .{ .top = 4, .bottom = 4 });
        }
        try sc.end();
        try w.paragraph(ui, Id.from(id, @src(), 3), .{ .str = .tags_keys }, .{ .size = t.small_size, .color = t.text_dim }, .{});
        sh.end();

        if (done == true) {
            if (b.at) |at| {
                if (at < listed.len) change = try toggled(a, listed[at], n);
            } else if (std.mem.trim(u8, b.edit.slice(), " ,").len == 0) {
                shown = false;
            } else if (try given(a, &b.edit, o.known, &b.problem)) |add| {
                change = .{ .add = add };
                // New ones join the rows at the top.
                const first = tags.change(gpa, b.first, add, "") catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.TooManyTags => null,
                };
                if (first) |f| {
                    gpa.free(b.first);
                    b.first = f;
                }
            }
            ui.requestFrame();
        } else if (escape) shown = false;
    }
    if (!shown) {
        st.close(gpa);
        ui.requestFrame();
    }
    return change;
}

/// The arrows' row after one press, of `count`; null: the line typed, over the first.
pub fn moved(at: ?usize, count: usize, down: bool) ?usize {
    if (count == 0) return null;
    const i = at orelse return if (down) 0 else null;
    if (down) return @min(i + 1, count - 1);
    return if (i == 0) null else @min(i, count) - 1;
}

/// A click on a row: the tag taken from every photo when all have it, else given to all.
fn toggled(a: Allocator, r: Row, photos: usize) Allocator.Error!Change {
    const tag = try a.dupe(u8, r.tag);
    return if (r.count == photos) .{ .remove = tag } else .{ .add = tag };
}

/// The tags typed in `e` (then emptied), or null with `problem` set.
fn given(a: Allocator, e: *w.Edit, known: []const []const u8, problem: *?Str) Allocator.Error!?[]const u8 {
    const set = tags.typed(a, e.slice()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooManyTags => null,
    } orelse {
        problem.* = .tags_invalid;
        return null;
    };
    problem.* = null;
    e.set("");
    return try spelled(a, set, known);
}

fn boxRow(ui: *Ui, id: Id, r: Row, photos: usize, lit: bool) Ui.Error!bool {
    const t = &ui.theme;
    const row = try w.listRow(ui, id, .{ .selected = lit, .height = row_height, .padding = .{ .left = 6, .right = 10 } });
    const state: Tick = if (r.count == 0) .none else if (r.count == photos) .all else .some;
    try ui.leaf(.none, .{ .width = .px(22), .height = .px(18), .paint = try ui.paintWith(TickPaint, .{ .state = state, .fill = t.accent, .mark = t.on_accent, .edge = t.text_dim }, paintTick) });
    try ui.textIn(.none, .{ .data = r.tag }, .{ .size = t.text_size, .color = t.text }, .{ .width = .fill, .clip = true });
    if (state == .some) try ui.text(.none, try ui.format(.tags_some, &.{ try ui.print("{d}", .{r.count}), try ui.print("{d}", .{photos}) }), .{ .size = t.small_size, .color = t.text_dim });
    row.end();
    return row.clicked;
}

const Tick = enum { none, some, all };
const TickPaint = struct { state: Tick, fill: u32, mark: u32, edge: u32 };

/// A box: empty, dashed for some, ticked for all.
fn paintTick(v: *const TickPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const x = @round(a.x + 1);
    const y = @round(a.y + (a.h - 15) / 2);
    const r: Rect = .{ .x = x, .y = y, .w = 15, .h = 15 };
    if (v.state == .none) return p.rect(r, v.edge, 3, 1.2);
    try p.rect(r, v.fill, 3, 0);
    if (v.state == .some) return p.rect(.{ .x = x + 3.5, .y = y + 6.5, .w = 8, .h = 2 }, v.mark, 0, 0);
    try p.line(.{ .x = x + 3.2, .y = y + 7.6 }, .{ .x = x + 6.3, .y = y + 10.8 }, 1.8, v.mark);
    try p.line(.{ .x = x + 6.3, .y = y + 10.8 }, .{ .x = x + 11.8, .y = y + 4.4 }, 1.8, v.mark);
}

pub const PanelOptions = struct {
    /// The photo's path, and its tags (a set).
    path: []const u8,
    set: []const u8,
    known: []const []const u8,
    /// Its disk not connected: nothing changes.
    offline: bool,
};

pub const Panel = struct { change: ?Change = null, problem: ?Str = null };

/// The chosen photo's tags, each with a ×, then a line to add more. What to change of it, or
/// why what was typed is no tag.
pub fn panel(ui: *Ui, id: Id, st: *State, o: PanelOptions) Ui.Error!Panel {
    const t = &ui.theme;
    const a = ui.arena();
    var out: Panel = .{};
    const of = std.hash.Wyhash.hash(0, o.path);
    // Typed for another photo: never given to this one.
    if (st.of != of) {
        st.of = of;
        st.edit.set("");
    }
    const area = Id.from(id, @src(), 0);
    const width = if (ui.interaction(area).rect) |r| r.w else 280;
    try ui.open(area, .{ .width = .fill, .direction = .column, .gap = 5 });
    var it = tags.iterate(o.set);
    const style: Ui.TextStyle = .{ .size = t.text_size - 1, .color = t.text };
    var left: f32 = 0;
    var open = false;
    while (it.next()) |x| {
        const cross: f32 = if (o.offline) 0 else 20;
        const wide = @min(@ceil(ui.measure(x, style).x) + 14 + cross, width);
        if (open and left < wide) {
            ui.close();
            open = false;
        }
        if (!open) {
            try ui.open(.none, .{ .width = .fill, .direction = .row, .gap = 5 });
            open = true;
            left = width;
        }
        left -= wide + 5;
        const tid = Id.from(area, @src(), std.hash.Wyhash.hash(0, x));
        try ui.open(tid, .{ .width = .px(wide), .height = .px(22), .direction = .row, .align_y = .center, .radius = t.radius_sm, .fill = t.control, .padding = .{ .left = 7, .right = if (o.offline) 7 else 1 } });
        try ui.textIn(.none, .{ .data = x }, style, .{ .width = .fill, .clip = true });
        if (!o.offline) if (try w.iconButton(ui, Id.from(tid, @src(), 0), w.paintDelete, .{ .width = 19, .height = 20, .tip = try ui.format(.tags_remove_tip, &.{x}) })) {
            out.change = .{ .remove = try a.dupe(u8, x) };
        };
        ui.close();
    }
    if (open) ui.close();
    ui.close();
    if (o.offline) return out;
    const fid = Id.from(id, @src(), 0);
    const typing = ui.focus == fid;
    const done = try w.textField(ui, fid, &st.edit, .{ .accept = tags.typedChar, .quiet = true, .hint = .{ .str = .tags_add_hint }, .icon = w.paintPlus });
    try w.tooltip(ui, fid, try w.withKey(ui, .{ .str = .tags_add_tip }, .{ .data = "T" }));
    if (typing) if (done) |entered| {
        if (entered and std.mem.trim(u8, st.edit.slice(), " ,").len > 0) {
            if (try given(a, &st.edit, o.known, &out.problem)) |add| out.change = .{ .add = add };
        } else {
            // Enter or Escape with nothing to add: back to the photos.
            st.edit.set("");
            ui.setFocus(.none);
        }
        ui.requestFrame();
    };
    return out;
}

test {
    _ = @import("tests/tagging_test.zig");
}
