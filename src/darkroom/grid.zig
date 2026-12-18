//! The Library's grid: the folder's folders, then its photos, as cells in rows as wide as the
//! view allows; only the rows in view are written. A photo's cell shows its thumbnail fitted
//! in a box, with marks that are shapes (never a colour alone): an edited photo a mark of two
//! sliders, a camera's preview standing in a mark of a camera; a photo whose disk is not
//! connected is dimmed; a file that cannot be read shows a crossed-out frame. A double click (or Enter) opens a photo or goes into a folder.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const w = bz_ui.widgets;
const Library = @import("Library.zig");
const Thumbnails = @import("Thumbnails.zig");

/// A cell's sizes, logical pixels: the box the thumbnail is fitted in, the name under it.
pub const cell_width = 184;
pub const box_height = 138;
const pad = 6;
const name_height = 18;
pub const cell_height = pad + box_height + 4 + name_height + pad;
pub const gap = 8;

pub const Action = union(enum) {
    none,
    /// The photo at this index of the list opened.
    open: usize,
    /// Into the folder at this index of the list.
    into: usize,
};

/// How many cells fit across `width`.
pub fn columns(width: f32) usize {
    const n = @floor((width + gap) / (cell_width + gap));
    return if (n >= 1) @intFromFloat(n) else 1;
}

/// The folder's cells in a scrolled view; `th`'s folder holds the list's photos in order
/// (they follow its folders).
pub fn grid(ui: *Ui, id: Id, lib: *Library, th: *Thumbnails) Ui.Error!Action {
    var action: Action = .none;
    const entries = lib.entries.items;
    var folders: usize = 0;
    while (folders < entries.len and entries[folders].folder) folders += 1;
    const view_width = if (ui.interaction(id).rect) |r| r.w else cell_width;
    const cols = columns(view_width - 4);
    const rows_count = (entries.len + cols - 1) / cols;
    th.nextRound();
    const sc = try w.scroll(ui, id, .{ .padding = .{ .bottom = 12 } });
    const shown = sc.rows(rows_count, cell_height + gap);
    if (shown.before > 0) try ui.leaf(.none, .{ .width = .fill, .height = .px(shown.before) });
    const scale = ui.geometry.scale.factor();
    for (shown.first..shown.end) |row| {
        try ui.open(.none, .{ .direction = .row, .gap = gap, .padding = .{ .bottom = gap } });
        defer ui.close();
        for (row * cols..@min(entries.len, (row + 1) * cols)) |i| {
            const e = entries[i];
            const cid = Id.from(id, @src(), std.hash.Wyhash.hash(0, e.name));
            const entry = if (e.folder) null else th.drawn(i - folders);
            switch (try cell(ui, cid, th.gpa, lib, i, entry, th.camera_only, scale)) {
                .none => {},
                .clicked => lib.selected = i,
                .opened => {
                    lib.selected = i;
                    action = if (e.folder) .{ .into = i } else .{ .open = i };
                },
            }
        }
    }
    if (shown.after > 0) try ui.leaf(.none, .{ .width = .fill, .height = .px(shown.after) });
    try sc.end();
    return action;
}

const Pressed = enum { none, clicked, opened };

fn cell(ui: *Ui, id: Id, gpa: Allocator, lib: *const Library, i: usize, entry: ?*Thumbnails.Entry, camera_only: bool, scale: f32) Ui.Error!Pressed {
    const t = &ui.theme;
    const e = lib.entries.items[i];
    const in = ui.interaction(id);
    const over = if (in.rect) |r| (if (ui.pointerPos()) |p| r.contains(p) else false) else false;
    const keyed = w.activates(ui, id);
    const clicked = (in.clicks == 1 and in.button == .left) or keyed;
    const opened = (in.clicks == 2 and in.button == .left) or keyed;
    try ui.open(id, .{
        .width = .px(cell_width),
        .height = .px(cell_height),
        .direction = .column,
        .padding = .{ .left = pad, .right = pad, .top = pad, .bottom = pad },
        .gap = 4,
        .hit = true,
        .focusable = true,
        .clip = true,
        .radius = 4,
        .fill = if (lib.selected == i) t.selection else if (in.held) t.control_press else if (over) t.control_hover else 0,
        .border = w.ring(in),
        .border_color = t.focus,
    });
    const dim = lib.offline or (if (entry) |x| x.offline else false);
    var thumb: ThumbPaint = .{ .back = t.panel, .mark_back = 0xc0101010, .mark = 0xffeeeeee, .dim = dim, .folder = e.folder, .folder_color = t.text_dim };
    if (entry) |x| if (x.have) |h| {
        // Fitted in the box, at the screen's own pixels.
        const box_w = cell_width - 2 * pad;
        const f = @min(@as(f32, box_w) / @as(f32, @floatFromInt(h.width)), @as(f32, box_height) / @as(f32, @floatFromInt(h.height)));
        const lw = @max(1, @round(@as(f32, @floatFromInt(h.width)) * f));
        const lh = @max(1, @round(@as(f32, @floatFromInt(h.height)) * f));
        const pw: u32 = @intFromFloat(@max(1, @round(lw * scale)));
        const ph: u32 = @intFromFloat(@max(1, @round(lh * scale)));
        if (try x.at(gpa, pw, ph)) |words| {
            thumb.words = words;
            thumb.width = pw;
            thumb.height = ph;
            thumb.fit = .{ .x = (box_w - lw) / 2, .y = (box_height - lh) / 2, .w = lw, .h = lh };
        }
    };
    if (entry) |x| {
        thumb.edited = x.edited();
        thumb.provisional = x.provisional(camera_only);
        thumb.unreadable = x.unreadable(camera_only);
    }
    try ui.leaf(.none, .{ .width = .fill, .height = .px(box_height), .paint = try ui.paintWith(ThumbPaint, thumb, paintThumb) });
    const color = if (dim) t.text_dim else t.text;
    try ui.open(.none, .{ .width = .fill, .height = .px(name_height), .direction = .row, .gap = 2, .align_y = .center, .clip = true });
    try ui.text(.none, .{ .data = e.name }, .{ .size = t.text_size, .weight = if (e.folder) .semibold else .regular, .color = color });
    // A folder's photos as a small superscript count.
    if (e.count) |n| try ui.textIn(.none, .{ .data = try ui.print("{d}", .{n}) }, .{ .size = t.text_size - 3, .color = t.text_dim }, .{ .padding = .{ .bottom = 6 } });
    ui.close();
    ui.close();
    const tip: Ui.Label = if (entry) |x| blk: {
        if (x.unreadable(camera_only)) break :blk try ui.format(.thumb_tip_unreadable, &.{e.name});
        const prov = x.provisional(camera_only);
        if (x.edited() and prov) break :blk try ui.format(.thumb_tip_both, &.{e.name});
        if (x.edited()) break :blk try ui.format(.thumb_tip_edited, &.{e.name});
        if (prov) break :blk try ui.format(.thumb_tip_camera, &.{e.name});
        break :blk .{ .data = e.name };
    } else .{ .data = e.name };
    try w.tooltip(ui, id, tip);
    if (opened) return .opened;
    return if (clicked) .clicked else .none;
}

const ThumbPaint = struct {
    words: ?[]const u32 = null,
    width: u32 = 0,
    height: u32 = 0,
    /// Where the picture lies in the box.
    fit: Rect = .{},
    back: u32,
    mark_back: u32,
    mark: u32,
    dim: bool,
    folder: bool,
    folder_color: u32,
    edited: bool = false,
    provisional: bool = false,
    unreadable: bool = false,
};

fn paintThumb(v: *const ThumbPaint, p: *Painter, a: Rect) Allocator.Error!void {
    if (v.folder) return paintFolder(p, a, v.folder_color);
    const words = v.words orelse {
        // Not made yet: a quiet frame where it will be.
        const r: Rect = .{ .x = a.x + a.w * 0.08, .y = a.y + a.h * 0.08, .w = a.w * 0.84, .h = a.h * 0.84 };
        try p.rect(r, v.back, 3, 0);
        if (v.unreadable) try paintUnreadable(p, r, v.folder_color);
        return;
    };
    const r: Rect = .{ .x = a.x + v.fit.x, .y = a.y + v.fit.y, .w = v.fit.w, .h = v.fit.h };
    try p.image(r, v.width, v.height, words);
    if (v.dim) try p.rect(r, 0x99000000, 0, 0);
    if (v.edited) try paintEdited(p, .{ .x = r.x + r.w - 22, .y = r.y + 4, .w = 18, .h = 14 }, v.mark_back, v.mark);
    if (v.provisional) try paintCamera(p, .{ .x = r.x + 4, .y = r.y + r.h - 18, .w = 18, .h = 14 }, v.mark_back, v.mark);
}

/// Two sliders, their knobs at different places: the photo has an edit.
fn paintEdited(p: *Painter, r: Rect, back: u32, color: u32) Allocator.Error!void {
    try p.rect(r, back, 3, 0);
    const x0 = r.x + 4;
    const x1 = r.x + r.w - 4;
    for ([_]f32{ 0.35, 0.68 }, [_]f32{ 0.65, 0.3 }) |at, knob| {
        const y = r.y + r.h * at;
        try p.line(.{ .x = x0, .y = y }, .{ .x = x1, .y = y }, 1, color);
        const kx = x0 + (x1 - x0) * knob;
        try p.rect(.{ .x = kx - 1.5, .y = y - 2, .w = 3, .h = 4 }, color, 1, 0);
    }
}

/// A picture's frame crossed out: the file cannot be read.
fn paintUnreadable(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const s = @min(a.w, a.h) * 0.3;
    const r: Rect = .{ .x = a.x + (a.w - s) / 2, .y = a.y + (a.h - s) / 2, .w = s, .h = s };
    try p.rect(r, color, 3, 1.5);
    try p.line(.{ .x = r.x, .y = r.y + r.h }, .{ .x = r.x + r.w, .y = r.y }, 1.5, color);
}

/// A camera's outline: the camera's own preview stands in.
fn paintCamera(p: *Painter, r: Rect, back: u32, color: u32) Allocator.Error!void {
    try p.rect(r, back, 3, 0);
    const body: Rect = .{ .x = r.x + 3, .y = r.y + 4, .w = r.w - 6, .h = r.h - 7 };
    try p.rect(body, color, 1.5, 1);
    try p.rect(.{ .x = body.x + body.w * 0.3, .y = body.y - 2, .w = body.w * 0.35, .h = 2 }, color, 0.5, 0);
    const d = body.h * 0.6;
    try p.rect(.{ .x = body.x + (body.w - d) / 2, .y = body.y + (body.h - d) / 2, .w = d, .h = d }, color, d / 2, 1);
}

/// A folder: its tab and its body, outlined.
fn paintFolder(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const fw = @min(a.w * 0.5, 92);
    const fh = fw * 0.72;
    const x = a.x + (a.w - fw) / 2;
    const y = a.y + (a.h - fh) / 2;
    try p.rect(.{ .x = x, .y = y, .w = fw * 0.42, .h = fh * 0.22 }, color, 3, 1.5);
    try p.rect(.{ .x = x, .y = y + fh * 0.14, .w = fw, .h = fh * 0.86 }, color, 4, 1.5);
}
