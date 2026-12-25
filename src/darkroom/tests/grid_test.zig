const std = @import("std");
const grid = @import("../grid.zig");
const moved = grid.moved;

test "columns: as many cells as fit, at least one" {
    try std.testing.expectEqual(@as(usize, 1), grid.columns(10, 184));
    try std.testing.expectEqual(@as(usize, 1), grid.columns(184, 184));
    try std.testing.expectEqual(@as(usize, 2), grid.columns(2 * 184 + grid.gap, 184));
    try std.testing.expectEqual(@as(usize, 5), grid.columns(1000, 184));
}

test "cell: the box at 5:4, the cell around it" {
    const c: grid.Cell = .{ .box = grid.default_box };
    try std.testing.expectEqual(@as(f32, 184), c.width());
    try std.testing.expectEqual(@as(f32, 138), c.boxHeight());
}

test "moved: nothing chosen starts at the first, End at the last" {
    try std.testing.expectEqual(@as(?usize, 0), moved(null, .right, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 0), moved(null, .down, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 9), moved(null, .end, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, null), moved(null, .a, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, null), moved(3, .right, 0, 4, 2));
}

test "moved: arrows stop at the ends" {
    // 10 cells, 4 a row: 0-3, 4-7, 8-9.
    try std.testing.expectEqual(@as(?usize, 0), moved(0, .left, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 9), moved(9, .right, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 4), moved(5, .left, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 6), moved(5, .right, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 2), moved(2, .up, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 1), moved(5, .up, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 9), moved(5, .down, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 8), moved(4, .down, 10, 4, 2));
}

test "moved: down from above a short last row goes to its last cell" {
    try std.testing.expectEqual(@as(?usize, 9), moved(6, .down, 10, 4, 2));
    try std.testing.expectEqual(@as(?usize, 9), moved(7, .down, 10, 4, 2));
    // In the last row: stays.
    try std.testing.expectEqual(@as(?usize, 8), moved(8, .down, 10, 4, 2));
}

test "moved: pages keep the column" {
    // 30 cells, 3 a row, 2 rows a screen: a page is 6 cells.
    try std.testing.expectEqual(@as(?usize, 7), moved(1, .page_down, 30, 3, 2));
    try std.testing.expectEqual(@as(?usize, 1), moved(7, .page_up, 30, 3, 2));
    try std.testing.expectEqual(@as(?usize, 2), moved(5, .page_up, 30, 3, 2));
    // Past the end: the last row, same column.
    try std.testing.expectEqual(@as(?usize, 28), moved(25, .page_down, 30, 3, 2));
    // 29 cells: the last row is 27-28; column 2 is not in it, the row above's.
    try std.testing.expectEqual(@as(?usize, 26), moved(23, .page_down, 29, 3, 2));
    try std.testing.expectEqual(@as(?usize, 0), moved(9, .home, 30, 3, 2));
    try std.testing.expectEqual(@as(?usize, 29), moved(9, .end, 30, 3, 2));
}

test "moved: a choice past a shorter list starts from its last" {
    try std.testing.expectEqual(@as(?usize, 3), moved(40, .left, 5, 4, 2));
    try std.testing.expectEqual(@as(?usize, 4), moved(40, .right, 5, 4, 2));
}

test "sized: a notch up enlarges by 16, a touchpad by half its scroll, within the limits" {
    try std.testing.expectEqual(@as(f32, 188), grid.sized(172, -1, -40));
    try std.testing.expectEqual(@as(f32, 156), grid.sized(172, 1, 40));
    try std.testing.expectEqual(@as(f32, 167), grid.sized(172, 0, 10));
    try std.testing.expectEqual(grid.max_box, grid.sized(grid.max_box, -3, 0));
    try std.testing.expectEqual(grid.min_box, grid.sized(grid.min_box, 3, 0));
}

test "keptOffset: the cell under the pointer stays under it" {
    const old: grid.Cell = .{ .box = 172 };
    const new: grid.Cell = .{ .box = 300 };
    const rh_old = old.height() + grid.gap;
    const rh_new = new.height() + grid.gap;
    // Cell 13 (5 a row: row 2, column 3), the pointer a quarter down it, 100 px under the view's top.
    const p: @import("bz_ui").Ui.Point = .{ .x = 3 * (old.width() + grid.gap) + 10, .y = 2.25 * rh_old };
    const off = grid.keptOffset(p, 100, old, 5, new, 3, 40);
    // 3 a row: cell 13 is on row 4.
    try std.testing.expectApproxEqAbs(@as(f32, 4.25 * rh_new - 100), off, 0.01);
    // Never above the top; past the last cell, the last.
    try std.testing.expectEqual(@as(f32, 0), grid.keptOffset(.{ .x = 0, .y = 1 }, 300, old, 5, new, 3, 40));
    try std.testing.expectEqual(@as(f32, 0), grid.keptOffset(p, 0, old, 5, new, 3, 0));
    const far = grid.keptOffset(.{ .x = 5000, .y = 1e7 }, 0, old, 5, new, 3, 40);
    try std.testing.expect(far <= 14 * rh_new + 1);
}

test "covered: the cells a rectangle meets" {
    const c: grid.Cell = .{ .box = 172 };
    const cw = c.width() + grid.gap;
    const rh = c.height() + grid.gap;
    // Over the gap between cells 0 and 1 only: neither.
    const in_gap: @import("bz_ui").Ui.Rect = .{ .x = c.width() + 1, .y = 0, .w = grid.gap - 2, .h = 10 };
    try std.testing.expect(!grid.covered(in_gap, 0, 4, c));
    try std.testing.expect(!grid.covered(in_gap, 1, 4, c));
    // From inside cell 1 to inside cell 6 (4 a row): 1, 2, 5, 6.
    const span = grid.spanned(.{ .x = cw + 5, .y = 5 }, .{ .x = 2 * cw + 5, .y = rh + 5 });
    for (0..12) |i| {
        const want = i == 1 or i == 2 or i == 5 or i == 6;
        try std.testing.expectEqual(want, grid.covered(span, i, 4, c));
    }
}

const font = @import("bz_font");
const platform = @import("bz_platform");
const bz_ui = @import("bz_ui");
const Library = @import("../Library.zig");
const Thumbnails = @import("../Thumbnails.zig");
const ms = std.time.ns_per_ms;

/// The grid alone in a window 800 × 600, over a folder of `n` photos.
const Driver = struct {
    ui: bz_ui.Ui,
    lib: Library,
    th: Thumbnails,
    box: f32 = grid.default_box,
    reveal: bool = false,
    now: u64 = 0,
    options: grid.Options = .{},
    /// A bar's height above the grid.
    bar: f32 = 0,
    action: grid.Action = .none,
    /// The last action other than none.
    last: grid.Action = .none,

    fn run(d: *Driver) !void {
        var n: u32 = 0;
        while (d.ui.needsFrame(d.now)) : (n += 1) {
            if (n > 16) return error.NeverSettles;
            try d.ui.begin(d.now);
            try d.ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
            if (d.bar > 0) try d.ui.leaf(.none, .{ .width = .fill, .height = .px(d.bar) });
            d.action = try grid.grid(&d.ui, bz_ui.Id.from(.none, @src(), 0), &d.lib, &d.th, &d.box, &d.reveal, d.options);
            if (d.action != .none) d.last = d.action;
            d.ui.close();
            _ = try d.ui.end();
        }
    }

    fn send(d: *Driver, kinds: []const platform.event.Kind) !void {
        for (kinds) |k| {
            d.now += 10 * ms;
            try d.ui.feed(&.{.{ .time = d.now, .kind = k }});
            try d.run();
        }
    }

    fn press(d: *Driver, x: f32, y: f32, down: bool, mods: platform.Modifiers) !void {
        try d.send(&.{.{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = down, .mods = mods } }});
    }

    fn clickAt(d: *Driver, x: f32, y: f32, mods: platform.Modifiers) !void {
        try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = x, .y = y }, .mods = mods } }});
        try d.press(x, y, true, mods);
        try d.press(x, y, false, mods);
        d.now += 500 * ms;
    }

    /// The middle of the cell `i`, 4 a row.
    fn cellAt(d: *const Driver, i: usize) [2]f32 {
        const c: grid.Cell = .{ .box = d.box };
        const col: f32 = @floatFromInt(i % 4);
        const row: f32 = @floatFromInt(i / 4);
        return .{ col * (c.width() + grid.gap) + c.width() / 2, row * (c.height() + grid.gap) + c.height() / 2 };
    }

    fn click(d: *Driver, i: usize, mods: platform.Modifiers) !void {
        const p = d.cellAt(i);
        try d.clickAt(p[0], p[1], mods);
    }

    fn picked(d: *const Driver, want: []const usize) !void {
        for (0..d.lib.entries.items.len) |i| try std.testing.expectEqual(std.mem.indexOfScalar(usize, want, i) != null, d.lib.isPicked(i));
    }
};

test "the grid: clicks pick as a file manager, a rectangle on the empty space, Ctrl+wheel and a pinch size the cells" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    for (0..12) |i| {
        var name: [16]u8 = undefined;
        (try tmp.dir.createFile(io, try std.fmt.bufPrint(&name, "p{d:0>2}.orf", .{i}), .{})).close(io);
    }
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{
        .ui = .init(gpa, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(800, 600, .one), .{}),
        .lib = .init(gpa, io),
        .th = try .init(gpa, io, null),
    };
    defer d.ui.deinit();
    defer d.lib.deinit();
    defer d.th.deinit();
    try d.lib.open(root);
    try d.run();
    // 800 wide: 4 cells a row, 3 rows.
    try std.testing.expectEqual(@as(usize, 4), grid.columns(800 - 4, (grid.Cell{ .box = d.box }).width()));

    try d.click(3, .{});
    try d.picked(&.{3});
    try d.click(5, .{ .ctrl = true });
    try d.picked(&.{ 3, 5 });
    try d.click(7, .{ .shift = true });
    try d.picked(&.{ 5, 6, 7 });
    try d.click(6, .{ .ctrl = true });
    try d.picked(&.{ 5, 7 });

    // A click on the empty space under the cells picks nothing.
    try d.clickAt(400, 590, .{});
    try d.picked(&.{});

    // A rectangle from the empty space up into cell 5: columns 1-3 of rows 1 and 2.
    const c5 = d.cellAt(5);
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = 790, .y = 590 } } }});
    try d.press(790, 590, true, .{});
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = c5[0], .y = c5[1] } } }});
    try d.picked(&.{ 5, 6, 7, 9, 10, 11 });
    // Drawn while held.
    var band = false;
    for (d.ui.packet()) |cmd| switch (cmd) {
        .rect => |r| if (r.border == 0 and r.color & 0xff000000 == 0x33000000 and r.color & 0xffffff == d.ui.theme.accent & 0xffffff) {
            band = true;
        },
        else => {},
    };
    try std.testing.expect(band);
    try d.press(c5[0], c5[1], false, .{});
    try d.picked(&.{ 5, 6, 7, 9, 10, 11 });
    // With Ctrl, one more rectangle adds to it.
    d.now += 500 * ms;
    const c0 = d.cellAt(0);
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = 10, .y = 590 }, .mods = .{ .ctrl = true } } }});
    try d.press(10, 590, true, .{ .ctrl = true });
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = c0[0], .y = c0[1] + 200 }, .mods = .{ .ctrl = true } } }});
    try d.press(c0[0], c0[1] + 200, false, .{ .ctrl = true });
    try d.picked(&.{ 4, 5, 6, 7, 8, 9, 10, 11 });

    // Ctrl and a wheel notch up: larger cells; a pinch: larger still; never past the most.
    d.now += 500 * ms;
    try d.send(&.{.{ .scroll = .{ .pos = .{ .x = 400, .y = 300 }, .delta = .{ .x = 0, .y = -15 }, .steps = .{ .x = 0, .y = -1 }, .source = .wheel, .mods = .{ .ctrl = true } } }});
    try std.testing.expectEqual(grid.default_box + 16, d.box);
    try d.send(&.{.{ .zoom = .{ .pos = .{ .x = 400, .y = 300 }, .factor = 1.25 } }});
    try std.testing.expectEqual(@round((grid.default_box + 16) * 1.25), d.box);
    try d.send(&.{.{ .zoom = .{ .pos = .{ .x = 400, .y = 300 }, .factor = 4 } }});
    try std.testing.expectEqual(grid.max_box, d.box);
    // The wheel alone scrolls, the size stays.
    try d.send(&.{.{ .scroll = .{ .pos = .{ .x = 400, .y = 300 }, .delta = .{ .x = 0, .y = 15 }, .steps = .{ .x = 0, .y = 1 }, .source = .wheel } }});
    try std.testing.expectEqual(grid.max_box, d.box);
}

/// Outings of 5, 2 and 6 cells, 3 a row: rows 0-2, 3-4 | 5-6 | 7-9, 10-12.
fn outings() [3]Library.Section {
    return .{
        .{ .first = 0, .count = 5, .start = 3, .end = 3, .folder = "/a", .connected = true },
        .{ .first = 5, .count = 2, .start = 2, .end = 2, .folder = "/b", .connected = true },
        .{ .first = 7, .count = 6, .start = 1, .end = 1, .folder = "/c", .connected = false },
    };
}

test "layout: each outing begins a row of its own under its header" {
    const s = outings();
    const c: grid.Cell = .{ .box = 172 };
    const l: grid.Layout = .{ .sections = &s, .count = 13, .cols = 3, .cell = c, .header = grid.header_height };
    const rh = c.height() + grid.gap;
    try std.testing.expectEqual(@as(usize, 5), l.rowCount());
    try std.testing.expectApproxEqAbs(3 * grid.header_height + 5 * rh, l.total(), 0.01);
    // Cell 5 heads the second outing: its first column, under two headers and two rows.
    const r5 = l.cellRect(5);
    try std.testing.expectEqual(@as(f32, 0), r5.x);
    try std.testing.expectApproxEqAbs(2 * grid.header_height + 2 * rh, r5.y, 0.01);
    try std.testing.expectEqual(@as(usize, 1), l.spanOf(6));
    try std.testing.expectEqual(@as(usize, 2), l.spanOf(7));
    try std.testing.expectEqual(@as(usize, 1), l.spanOf(5));
    try std.testing.expectEqual(@as(usize, 0), l.spanOf(4));
    // A point on a header is its outing's first cell, at its top.
    const on_header = l.cellAt(.{ .x = 400, .y = l.spanTop(2) + 4 }).?;
    try std.testing.expectEqual(@as(usize, 7), on_header.i);
    try std.testing.expectEqual(@as(f32, 0), on_header.frac);
    const in_cell = l.cellAt(.{ .x = r5.x + 10, .y = r5.y + rh / 2 }).?;
    try std.testing.expectEqual(@as(usize, 5), in_cell.i);
    // Kept under the pointer: cell 5 at its new place, whatever the columns.
    const wide: grid.Layout = .{ .sections = &s, .count = 13, .cols = 6, .cell = c, .header = grid.header_height };
    const off = grid.keptOffsetIn(.{ .x = r5.x + 10, .y = r5.y + rh / 2 }, 0, l, wide);
    try std.testing.expectApproxEqAbs(wide.cellRect(5).y + rh / 2, off, 0.01);
}

test "layout: the keys cross outings by rows, keeping the column" {
    const s = outings();
    const l: grid.Layout = .{ .sections = &s, .count = 13, .cols = 3, .cell = .{ .box = 172 }, .header = grid.header_height };
    // Down from cell 2 (row 0, column 2): row 1 holds 3-4, its last.
    try std.testing.expectEqual(@as(?usize, 4), l.moved(2, .down, 2));
    // Down from 4: the next outing's row, column 1.
    try std.testing.expectEqual(@as(?usize, 6), l.moved(4, .down, 2));
    try std.testing.expectEqual(@as(?usize, 8), l.moved(6, .down, 2));
    // Up from 9 (column 2) into the short outing: its last.
    try std.testing.expectEqual(@as(?usize, 6), l.moved(9, .up, 2));
    try std.testing.expectEqual(@as(?usize, 3), l.moved(5, .up, 2));
    // Right runs on across outings.
    try std.testing.expectEqual(@as(?usize, 5), l.moved(4, .right, 2));
    // Pages: two rows.
    // Two rows down from cell 2: the short outing, its last.
    try std.testing.expectEqual(@as(?usize, 6), l.moved(2, .page_down, 2));
    try std.testing.expectEqual(@as(?usize, 12), l.moved(9, .page_down, 2));
    try std.testing.expectEqual(@as(?usize, 4), l.moved(8, .page_up, 2));
    try std.testing.expectEqual(@as(?usize, 12), l.moved(null, .end, 2));
}

test "the timeline's grid: headers above the outings, a click on a folder's name asks for it" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const library = @import("bz_library");
    var x: library.Index = try .init(gpa);
    defer x.deinit();
    const place = try x.addPlace("/photos", null);
    const day = 20_000 * std.time.s_per_day;
    for (0..6) |i| {
        var name: [32]u8 = undefined;
        const p = try std.fmt.bufPrint(&name, "{s}/p{d}.ORF", .{ if (i < 4) "Alpi" else "Lago", i });
        // Four in the morning, two in the evening.
        _ = try x.put(.{ .place = place, .path = p, .size = 1, .mtime = 0, .head = 0, .taken = day + @as(i64, if (i < 4) 9 else 18) * 3600 + @as(i64, @intCast(i)) });
    }
    var t = try library.timeline.build(gpa, &x);
    defer t.deinit(gpa);
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{
        .ui = .init(gpa, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(800, 600, .one), .{}),
        .lib = .init(gpa, io),
        .th = try .init(gpa, io, null),
    };
    defer d.ui.deinit();
    defer d.lib.deinit();
    defer d.th.deinit();
    try d.lib.showTimeline(&x, t, &.{"/photos"}, &.{true});
    var top: ?usize = null;
    d.options = .{ .today = library.timeline.dayOf(day) + 1, .top = &top };
    try d.run();
    try std.testing.expectEqual(@as(?usize, 0), top);
    // The evening's two first, under a header; the morning's four under another.
    const c: grid.Cell = .{ .box = d.box };
    const rh = c.height() + grid.gap;
    try d.clickAt(c.width() / 2, grid.header_height + c.height() / 2, .{});
    try d.picked(&.{0});
    try std.testing.expectEqualStrings("p4.ORF", d.lib.shownName(d.lib.entries.items[0]));
    try d.clickAt(c.width() / 2, 2 * grid.header_height + rh + c.height() / 2, .{});
    try d.picked(&.{2});
    try std.testing.expectEqualStrings("/photos/Alpi/p0.ORF", d.lib.entries.items[2].name);
    // "Yesterday" over both, and the folder's name.
    var yesterday = false;
    var folder = false;
    for (d.ui.packet()) |cmd| switch (cmd) {
        .text => |tx| {
            if (std.mem.eql(u8, tx.s, "Yesterday")) yesterday = true;
            if (std.mem.eql(u8, tx.s, "Alpi")) folder = true;
        },
        else => {},
    };
    try std.testing.expect(yesterday and folder);
    // The second header's folder name: right of the title, on its line.
    var at: ?bz_ui.Ui.Rect = null;
    for (d.ui.packet()) |cmd| switch (cmd) {
        .text => |tx| if (std.mem.eql(u8, tx.s, "Alpi")) {
            at = .{ .x = tx.x, .y = tx.y - tx.px / 3, .w = 10, .h = 4 };
        },
        else => {},
    };
    try d.clickAt(at.?.x + 4, at.?.y, .{});
    try std.testing.expect(d.last == .folder);
    try std.testing.expectEqual(@as(usize, 1), d.last.folder);
}

test "sharesDay: outings of one day are told apart" {
    const day: i64 = 20_000 * std.time.s_per_day;
    const s = [_]Library.Section{
        .{ .first = 0, .count = 1, .start = day + 80_000, .end = day + 80_000, .folder = "", .connected = true },
        .{ .first = 1, .count = 1, .start = day + 100, .end = day + 200, .folder = "", .connected = true },
        .{ .first = 2, .count = 1, .start = day - 100, .end = day - 100, .folder = "", .connected = true },
        .{ .first = 3, .count = 1, .start = @import("bz_library").Index.no_time, .end = @import("bz_library").Index.no_time, .folder = "", .connected = true },
    };
    try std.testing.expect(grid.sharesDay(&s, 0));
    try std.testing.expect(grid.sharesDay(&s, 1));
    try std.testing.expect(!grid.sharesDay(&s, 2));
}

test "place: rows of one height as wide as the view, in reading order, the last row as asked" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const shapes = [_]f32{ 1.5, 1.5, 0.75, 1.5, 1.5, 3, 1, 1.5, 0.75 };
    const c: grid.Cell = .{ .box = 172 };
    const width = 800;
    const p = try grid.place(arena.allocator(), .rows, &.{}, shapes.len, width, c, 0, &shapes);
    try std.testing.expect(p.rows.len >= 2);
    var next: usize = 0;
    for (p.rows, 0..) |row, k| {
        // Every cell once, in order.
        try std.testing.expectEqual(next, row.first);
        next += row.count;
        const first = p.rects[row.first];
        const last = p.rects[row.first + row.count - 1];
        for (row.first..row.first + row.count) |i| {
            try std.testing.expectEqual(first.y, p.rects[i].y);
            try std.testing.expectEqual(first.h, p.rects[i].h);
            if (i > row.first) try std.testing.expect(p.rects[i].x > p.rects[i - 1].x);
        }
        if (k + 1 < p.rows.len) {
            // Full rows reach the right edge and are no taller than asked.
            try std.testing.expectApproxEqAbs(@as(f32, width), last.x + last.w, 0.01);
            try std.testing.expect(first.h <= c.height());
        } else {
            try std.testing.expectEqual(c.height(), first.h);
            try std.testing.expect(last.x + last.w <= width);
        }
        // A picture keeps its shape (the last of a full row takes what is left).
        const pic = first.h - 2 * grid.pad - c.label();
        try std.testing.expectApproxEqAbs(shapes[row.first] * pic, first.w - 2 * grid.pad, 1.01);
    }
    try std.testing.expectEqual(shapes.len, next);
    const end = p.rects[shapes.len - 1];
    try std.testing.expectApproxEqAbs(end.y + end.h + grid.gap, p.tops[1], 0.01);
}

test "place: names off, the cells lose the name's room" {
    const shapes = [_]f32{ 1.5, 1.5, 1.5 };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const with = try grid.place(arena.allocator(), .rows, &.{}, 3, 2000, .{ .box = 172 }, 0, &shapes);
    const without = try grid.place(arena.allocator(), .rows, &.{}, 3, 2000, .{ .box = 172, .names = false }, 0, &shapes);
    try std.testing.expectEqual(with.rects[0].h - (grid.Cell{ .box = 172 }).label(), without.rects[0].h);
}

test "layout in rows: outings begin rows of their own; up and down go to the nearest across" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const s = outings();
    var shapes: [13]f32 = undefined;
    for (&shapes, 0..) |*v, i| v.* = if (i % 3 == 0) 0.75 else 1.5;
    const c: grid.Cell = .{ .box = 172 };
    var l: grid.Layout = .{ .sections = &s, .count = 13, .cols = 3, .cell = c, .header = grid.header_height };
    l.placed = try grid.place(a, .rows, &s, 13, 600, c, grid.header_height, &shapes);
    for (0..l.spans()) |k| {
        const first = l.span(k).first;
        try std.testing.expectEqual(l.firstRow(k), l.rowOf(first));
        try std.testing.expectApproxEqAbs(l.spanTop(k) + grid.header_height, l.cellRect(first).y, 0.01);
        try std.testing.expectEqual(@as(f32, 0), l.cellRect(first).x);
    }
    try std.testing.expectEqual(@as(usize, 2), l.spanAtY(l.spanTop(2) + 1));
    // A point on a header: its outing's first cell; in a cell: that one.
    try std.testing.expectEqual(@as(usize, 7), l.cellAt(.{ .x = 300, .y = l.spanTop(2) + 4 }).?.i);
    const r6 = l.cellRect(6);
    try std.testing.expectEqual(@as(usize, 6), l.cellAt(.{ .x = r6.x + 3, .y = r6.y + 3 }).?.i);
    // Down: into the next row, the cell whose middle is nearest across.
    for (0..13) |i| {
        const row = l.rowOf(i);
        const to = l.moved(i, .down, 1).?;
        if (row + 1 == l.rowCount()) {
            try std.testing.expectEqual(i, to);
            continue;
        }
        try std.testing.expectEqual(row + 1, l.rowOf(to));
        const mid = l.cellRect(i).x + l.cellRect(i).w / 2;
        const b = l.rowBounds(row + 1);
        for (b.first..b.first + b.count) |j| {
            const q = l.cellRect(j);
            const t = l.cellRect(to);
            try std.testing.expect(@abs(t.x + t.w / 2 - mid) <= @abs(q.x + q.w / 2 - mid));
        }
        try std.testing.expectEqual(row, l.rowOf(l.moved(to, .up, 1).?));
    }
    try std.testing.expectEqual(@as(?usize, 12), l.moved(null, .end, 2));
    try std.testing.expectEqual(@as(?usize, 0), l.moved(5, .home, 2));
}

test "layout in columns: each photo to the shortest column; up and down keep the column, across outings" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const c: grid.Cell = .{ .box = 172 };
    // Three columns.
    const width = 3 * c.width() + 2 * grid.gap + 10;
    const s = [_]@import("../Library.zig").Section{
        .{ .first = 0, .count = 5, .start = 3, .end = 3, .folder = "/a", .connected = true },
        .{ .first = 5, .count = 3, .start = 2, .end = 2, .folder = "/b", .connected = true },
    };
    const shapes = [_]f32{ 1, 2, 1, 1, 0.5, 1, 1, 1 };
    var l: grid.Layout = .{ .sections = &s, .count = 8, .cols = 3, .cell = c, .header = grid.header_height };
    l.placed = try grid.place(a, .columns, &s, 8, width, c, grid.header_height, &shapes);
    const p = l.placed.?;
    try std.testing.expectEqual(@as(usize, 3), p.cols);
    // 0, 1, 2 across; 3 under the wide 1 (the shortest); 4 under 0 or 2, the leftmost.
    try std.testing.expectEqualSlices(u16, &.{ 0, 1, 2, 1, 0, 0, 1, 2 }, p.col);
    try std.testing.expectApproxEqAbs(l.cellRect(1).y + l.cellRect(1).h + grid.gap, l.cellRect(3).y, 0.01);
    // The second outing under the first one's longest column.
    var bottom: f32 = 0;
    for (0..5) |i| bottom = @max(bottom, l.cellRect(i).y + l.cellRect(i).h + grid.gap);
    try std.testing.expectApproxEqAbs(bottom + grid.header_height, l.cellRect(5).y, 0.01);
    try std.testing.expectEqual(@as(usize, 0), l.rowCount());
    try std.testing.expectEqual(@as(?usize, 3), l.moved(1, .down, 1));
    try std.testing.expectEqual(@as(?usize, 1), l.moved(3, .up, 1));
    // Past the outing's end: the next one's in that column, and back.
    try std.testing.expectEqual(@as(?usize, 6), l.moved(3, .down, 1));
    try std.testing.expectEqual(@as(?usize, 3), l.moved(6, .up, 1));
    try std.testing.expectEqual(@as(?usize, 7), l.moved(2, .down, 1));
    try std.testing.expectEqual(@as(?usize, 2), l.moved(2, .up, 1));
    try std.testing.expectEqual(@as(?usize, 7), l.moved(7, .down, 1));
    try std.testing.expectEqual(@as(?usize, 2), l.moved(3, .left, 1));
    try std.testing.expectEqual(@as(?usize, 5), l.moved(0, .page_down, 2));
    const r3 = l.cellRect(3);
    try std.testing.expectEqual(@as(usize, 3), l.cellAt(.{ .x = r3.x + 5, .y = r3.y + 5 }).?.i);
}

test "fillUnknown: the shapes not known take the usual one" {
    var a = [_]f32{ std.math.nan(f32), 1.5, 0.75, 0.66, std.math.nan(f32) };
    grid.fillUnknown(&a);
    try std.testing.expectEqual(@as(f32, 0.66), a[0]);
    try std.testing.expectEqual(@as(f32, 0.66), a[4]);
    var b = [_]f32{ std.math.nan(f32), std.math.nan(f32) };
    grid.fillUnknown(&b);
    try std.testing.expectEqual(grid.default_aspect, b[0]);
    var c = [_]f32{ 1.5, 1.33, std.math.nan(f32) };
    grid.fillUnknown(&c);
    try std.testing.expectEqual(@as(f32, 1.33), c[2]);
}

test "inkOn: names light on the darkroom's grey and black, dark on white" {
    try std.testing.expectEqual(@as(u32, 0xfff2f2f2), grid.inkOn(0xff767676).text);
    try std.testing.expectEqual(@as(u32, 0xfff2f2f2), grid.inkOn(0xff000000).text);
    try std.testing.expectEqual(@as(u32, 0xff1a1a1a), grid.inkOn(0xffffffff).text);
}

test "the timeline in rows: the outing at the top keeps its header there; the photo under the pointer is said" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const library = @import("bz_library");
    var x: library.Index = try .init(gpa);
    defer x.deinit();
    const place = try x.addPlace("/photos", null);
    const day = 20_000 * std.time.s_per_day;
    for (0..40) |i| {
        var name: [32]u8 = undefined;
        const p = try std.fmt.bufPrint(&name, "{s}/p{d}.ORF", .{ if (i < 20) "Alpi" else "Lago", i });
        _ = try x.put(.{ .place = place, .path = p, .size = 1, .mtime = 0, .head = 0, .taken = day + @as(i64, if (i < 20) 9 else 18) * 3600 + @as(i64, @intCast(i)) });
    }
    var t = try library.timeline.build(gpa, &x);
    defer t.deinit(gpa);
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{
        .ui = .init(gpa, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(800, 600, .one), .{}),
        .lib = .init(gpa, io),
        .th = try .init(gpa, io, null),
    };
    defer d.ui.deinit();
    defer d.lib.deinit();
    defer d.th.deinit();
    try d.lib.showTimeline(&x, t, &.{"/photos"}, &.{true});
    var top: ?usize = null;
    var hovered: ?usize = null;
    d.options = .{ .today = library.timeline.dayOf(day) + 1, .top = &top, .view = .rows, .hovered = &hovered };
    try d.run();
    const headers = struct {
        fn atTop(ui: *bz_ui.Ui) usize {
            var n: usize = 0;
            for (ui.packet()) |cmd| switch (cmd) {
                .text => |tx| if (std.mem.eql(u8, tx.s, "Yesterday") and tx.y >= 0 and tx.y <= grid.header_height) {
                    n += 1;
                },
                else => {},
            };
            return n;
        }
    };
    try std.testing.expectEqual(@as(usize, 1), headers.atTop(&d.ui));
    // Scrolled down within the first outing: its header still at the top, drawn once there.
    for (0..4) |_| try d.send(&.{.{ .scroll = .{ .pos = .{ .x = 400, .y = 300 }, .delta = .{ .x = 0, .y = 60 }, .steps = .{ .x = 0, .y = 1 }, .source = .wheel } }});
    try std.testing.expectEqual(@as(?usize, 0), top);
    try std.testing.expectEqual(@as(usize, 1), headers.atTop(&d.ui));
    // Its link still answers there.
    var link: ?[2]f32 = null;
    for (d.ui.packet()) |cmd| switch (cmd) {
        .text => |tx| if (std.mem.eql(u8, tx.s, "Lago") and tx.y >= 0 and tx.y <= grid.header_height) {
            link = .{ tx.x + 4, tx.y - tx.px / 3 };
        },
        else => {},
    };
    try d.clickAt(link.?[0], link.?[1], .{});
    try std.testing.expect(d.last == .folder);
    try std.testing.expectEqual(@as(usize, 0), d.last.folder);
    // The pointer over a photo names it.
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = 60, .y = 300 }, .mods = .{} } }});
    try std.testing.expect(hovered != null);
    try std.testing.expect(!d.lib.entries.items[hovered.?].folder);
}

test "the outing at the top pushed up by the next stays within the grid, never over the bar above it" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const library = @import("bz_library");
    var x: library.Index = try .init(gpa);
    defer x.deinit();
    const place = try x.addPlace("/photos", null);
    const day = 20_000 * std.time.s_per_day;
    for (0..40) |i| {
        var name: [32]u8 = undefined;
        const p = try std.fmt.bufPrint(&name, "{s}/p{d}.ORF", .{ if (i < 20) "Alpi" else "Lago", i });
        _ = try x.put(.{ .place = place, .path = p, .size = 1, .mtime = 0, .head = 0, .taken = day + @as(i64, if (i < 20) 9 else 18) * 3600 + @as(i64, @intCast(i)) });
    }
    var t = try library.timeline.build(gpa, &x);
    defer t.deinit(gpa);
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{
        .ui = .init(gpa, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(800, 600, .one), .{}),
        .lib = .init(gpa, io),
        .th = try .init(gpa, io, null),
        .bar = 100,
    };
    defer d.ui.deinit();
    defer d.lib.deinit();
    defer d.th.deinit();
    try d.lib.showTimeline(&x, t, &.{"/photos"}, &.{true});
    var top: ?usize = null;
    d.options = .{ .today = library.timeline.dayOf(day) + 1, .top = &top, .view = .rows, .backdrop = 0xff777777 };
    try d.run();
    var pushed = false;
    var n: usize = 0;
    while (top == 0 and n < 400) : (n += 1) {
        try d.send(&.{.{ .scroll = .{ .pos = .{ .x = 400, .y = 300 }, .delta = .{ .x = 0, .y = 7 }, .source = .wheel } }});
        // Nothing is drawn above the grid but the bar: every other thing is cut at its top.
        var cut: std.ArrayList(i32) = .empty;
        defer cut.deinit(gpa);
        for (d.ui.packet()) |cmd| switch (cmd) {
            .push_clip => |c| try cut.append(gpa, c.y0),
            .pop_clip => _ = cut.pop(),
            .rect => |r| if (r.color == 0xff777777 and r.area.y0 < 100) {
                pushed = true;
                try std.testing.expect(cut.items.len > 0 and cut.items[cut.items.len - 1] >= 100);
            },
            .text => |tx| if (tx.y < 100) try std.testing.expect(cut.items.len > 0 and cut.items[cut.items.len - 1] >= 100),
            else => {},
        };
    }
    try std.testing.expect(pushed);
}

test "photos dragged onto a folder's cell go in it; Esc gives the drag up; the empty space has a menu" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "Alpi");
    for ([_][]const u8{ "a.orf", "b.orf" }) |n| (try tmp.dir.createFile(io, n, .{})).close(io);
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{
        .ui = .init(gpa, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(800, 600, .one), .{}),
        .lib = .init(gpa, io),
        .th = try .init(gpa, io, null),
    };
    defer d.ui.deinit();
    defer d.lib.deinit();
    defer d.th.deinit();
    try d.lib.open(root);
    var drag: grid.Drag = .{};
    d.options = .{ .drag = &drag };
    try d.run();
    const folder = d.cellAt(0);
    const a = d.cellAt(1);
    const b = d.cellAt(2);

    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = a[0], .y = a[1] } } }});
    try d.press(a[0], a[1], true, .{});
    try std.testing.expect(!drag.on());
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = b[0], .y = b[1] } } }});
    try std.testing.expect(drag.on() and drag.into == null);
    try std.testing.expectEqual(@as(?usize, 2), drag.over);
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = folder[0], .y = folder[1] } } }});
    try std.testing.expectEqual(@as(?usize, 0), drag.into);
    try std.testing.expect(drag.over == null);
    // Let go of: told once, with where.
    try d.ui.feed(&.{.{ .time = d.now, .kind = .{ .pointer_button = .{ .pos = .{ .x = folder[0], .y = folder[1] }, .button = .left, .pressed = false, .mods = .{} } } }});
    try d.ui.begin(d.now);
    try d.ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
    _ = try grid.grid(&d.ui, bz_ui.Id.from(.none, @src(), 0), &d.lib, &d.th, &d.box, &d.reveal, d.options);
    d.ui.close();
    _ = try d.ui.end();
    drag = .{};
    d.ui.requestFrame();
    try d.run();
    try d.picked(&.{1});

    // Given up while held: no drag again until the button is let go of.
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = a[0], .y = a[1] } } }});
    try d.press(a[0], a[1], true, .{});
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = b[0], .y = b[1] } } }});
    try std.testing.expect(drag.on());
    drag.off = true;
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = folder[0], .y = folder[1] } } }});
    try std.testing.expect(!drag.on() and drag.into == null);
    try d.press(folder[0], folder[1], false, .{});
    d.ui.requestFrame();
    try d.run();
    try std.testing.expect(!drag.off and drag.from == null and !drag.dropped);

    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = 400, .y = 590 } } }});
    try d.send(&.{.{ .pointer_button = .{ .pos = .{ .x = 400, .y = 590 }, .button = .right, .pressed = true, .mods = .{} } }});
    try std.testing.expect(d.last == .space_menu);
}

test "a drag goes on with its photo scrolled out of view, and ends where the button is let go of" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "Alpi");
    for (0..80) |i| {
        var name: [16]u8 = undefined;
        (try tmp.dir.createFile(io, try std.fmt.bufPrint(&name, "p{d:0>2}.orf", .{i}), .{})).close(io);
    }
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{
        .ui = .init(gpa, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(800, 600, .one), .{}),
        .lib = .init(gpa, io),
        .th = try .init(gpa, io, null),
        .bar = 100,
    };
    defer d.ui.deinit();
    defer d.lib.deinit();
    defer d.th.deinit();
    try d.lib.open(root);
    var drag: grid.Drag = .{};
    d.options = .{ .drag = &drag };
    try d.run();
    const folder = d.cellAt(0);
    const a = d.cellAt(1);

    // The folder's cell goes on under the bar: only what shows of it takes the photos.
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = a[0], .y = a[1] + 100 } } }});
    try d.press(a[0], a[1] + 100, true, .{});
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = a[0] - 20, .y = a[1] + 100 } } }});
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = folder[0], .y = folder[1] + 100 } } }});
    try std.testing.expectEqual(@as(?usize, 0), drag.into);
    try d.send(&.{.{ .scroll = .{ .pos = .{ .x = folder[0], .y = folder[1] + 100 }, .delta = .{ .x = 0, .y = 40 }, .source = .wheel } }});
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = folder[0], .y = 90 } } }});
    try std.testing.expect(drag.on() and drag.into == null and drag.over == null);

    // Far down, the photo it began on is not drawn: still held.
    for (0..6) |_| try d.send(&.{.{ .scroll = .{ .pos = .{ .x = 300, .y = 300 }, .delta = .{ .x = 0, .y = 300 }, .source = .wheel } }});
    try d.send(&.{.{ .pointer_motion = .{ .pos = .{ .x = folder[0], .y = 330 } } }});
    try std.testing.expect(drag.on());
    try std.testing.expect(drag.over == null or drag.over.? > 8);
    // Given up there, the next drag can begin.
    drag.off = true;
    try d.press(folder[0], 330, false, .{});
    d.ui.requestFrame();
    try d.run();
    try std.testing.expect(!drag.off and drag.from == null and !drag.dropped);
}
