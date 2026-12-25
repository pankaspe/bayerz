//! The darkroom's filmstrip: the Library's photos in a row under the photo, as the Library
//! lists them (filtered, a series closed to its cover), the photo shown outlined in the accent
//! and kept in view; the wheel scrolls it, a click asks for the photo clicked. Its top edge
//! dragged, Ctrl and the wheel over it, or Ctrl+Up/Down size its pictures.

const std = @import("std");
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const w = bz_ui.widgets;
const Thumbnails = @import("Thumbnails.zig");
const grid = @import("grid.zig");

const shell = bz_ui.shell;

/// The strip's height for pictures `pic` tall, logical pixels.
pub fn height(pic: f32) f32 {
    return pic + 2 * pad + 2 * margin;
}

/// The pictures' height from `pic` after `steps` wheel notches (or `delta` pixels of a smooth
/// scroll; up makes them taller), within the bounds.
pub fn sized(pic: f32, steps: f32, delta: f32) f32 {
    const to = if (steps != 0) pic - steps * 8 else pic - delta * 0.25;
    return std.math.clamp(@round(to), shell.strip_min, shell.strip_max);
}

/// The step Ctrl+Up/Down takes.
pub const key_step: f32 = 8;

const pad: f32 = 3;
const margin: f32 = 5;
const gap: f32 = 4;
const min_aspect: f32 = 0.5;
const max_aspect: f32 = 2.4;

/// Where the absolute `path` is among the photos, if it is.
pub fn indexOf(th: *const Thumbnails, path: []const u8) ?usize {
    for (th.strip.items, 0..) |e, i| if (std.mem.eql(u8, e.path, path)) return i;
    return null;
}

/// The photo before (`step` −1) or after (1) the one at `at`; none past the ends.
pub fn neighbour(count: usize, at: usize, step: i2) ?usize {
    if (at >= count) return null;
    if (step < 0) return if (at == 0) null else at - 1;
    return if (at + 1 < count) at + 1 else null;
}

/// A cell's width: its thumbnail's shape at pictures `pic_height` tall, the grid's frame
/// until one is known.
pub fn cellWidth(have: ?Thumbnails.Have, pic_height: f32) f32 {
    const aspect = if (have) |h| (if (h.height > 0) @as(f32, @floatFromInt(h.width)) / @as(f32, @floatFromInt(h.height)) else grid.default_aspect) else grid.default_aspect;
    return @round(pic_height * std.math.clamp(aspect, min_aspect, max_aspect)) + 2 * pad;
}

/// The offset that keeps `span` (start, end) in a view `view` wide, from `offset`: unchanged
/// when it is already in view, else centred.
pub fn keepInView(offset: f32, view: f32, span: [2]f32) f32 {
    if (span[0] >= offset and span[1] <= offset + view) return offset;
    return (span[0] + span[1]) / 2 - view / 2;
}

const State = struct {
    offset: f32 = 0,
    /// The photo last brought into view.
    kept: ?usize = null,
};

/// The strip under its handle, `shown` outlined, pictures `size.*` tall (changed by the
/// handle or Ctrl and the wheel); the photo clicked, by its place among the folder's.
pub fn strip(ui: *Ui, id: Id, th: *Thumbnails, shown: ?usize, camera_only: bool, size: *f32) Ui.Error!?usize {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const st = try ui.state(State, id, .{});
    const photos = th.strip.items;
    if (in.mods.ctrl and (in.scroll.y != 0 or in.steps.y != 0)) {
        size.* = sized(size.*, in.pushed_steps.y, in.pushed.y);
        ui.requestFrame();
    }
    try ui.open(.none, .{ .width = .fill, .direction = .column });
    if (try w.splitter(ui, Id.from(id, @src(), 0), size, .{ .min = shell.strip_min, .max = shell.strip_max, .default = shell.strip_default, .vertical = true, .fill = t.bar })) ui.requestFrame();
    const pic_height = std.math.clamp(@round(size.*), shell.strip_min, shell.strip_max);
    var content: f32 = margin;
    var span: ?[2]f32 = null;
    for (photos, 0..) |e, i| {
        const cw = cellWidth(e.have, pic_height);
        if (shown == i) span = .{ content, content + cw };
        content += cw + gap;
    }
    content += margin - gap;
    const view = if (in.rect) |r| r.w else 0;
    const most = @max(content - view, 0);
    const by = if (in.mods.ctrl) 0 else in.travel().y + in.travel().x;
    var offset = st.offset + by;
    if (by != 0 and (offset <= 0 or offset >= most)) ui.endCoast(id);
    if (shown != st.kept and view > 0) {
        if (span) |s| offset = keepInView(offset, view, s);
        st.kept = shown;
    }
    if (in.rect == null) ui.requestFrame();
    offset = std.math.clamp(offset, 0, most);
    if (offset != st.offset) ui.requestFrame();
    st.offset = offset;

    th.nextRound();
    const scale = ui.geometry.scale.factor();
    var clicked: ?usize = null;
    try ui.open(id, .{
        .width = .fill,
        .height = .px(height(pic_height)),
        .fill = t.bar,
        .clip = true,
        .scroll = .{ .x = offset },
        .scrollable = true,
        .padding = .xy(margin, margin),
        .gap = gap,
        .align_y = .center,
    });
    // Off screen: one spacer for each run of cells out of sight.
    var x: f32 = margin;
    var hidden: f32 = 0;
    for (photos, 0..) |e, i| {
        const cw = cellWidth(e.have, pic_height);
        defer x += cw + gap;
        // Not measured yet (the first frame): nothing drawn.
        if (view == 0 or x + cw < offset or x > offset + view) {
            hidden += cw + gap;
            continue;
        }
        if (hidden > 0) {
            try ui.leaf(.none, .{ .width = .px(hidden - gap) });
            hidden = 0;
        }
        if (try cell(ui, Id.from(id, @src(), i), th, i, cw, pic_height, shown == i, camera_only, scale)) clicked = i;
    }
    if (hidden > gap) try ui.leaf(.none, .{ .width = .px(hidden - gap) });
    ui.close();
    ui.close();
    return clicked;
}

fn cell(ui: *Ui, id: Id, th: *Thumbnails, i: usize, cw: f32, pic_height: f32, chosen: bool, camera_only: bool, scale: f32) Ui.Error!bool {
    const t = &ui.theme;
    const e = th.drawnInStrip(i);
    const in = ui.interaction(id);
    try ui.open(id, .{
        .width = .px(cw),
        .height = .px(pic_height + 2 * pad),
        .padding = .xy(pad, pad),
        .hit = true,
        .radius = 3,
        .fill = if (in.held) t.control_press else if (in.hovered) t.control_hover else 0,
        .border = if (chosen) 2 else 0,
        .border_color = t.accent,
    });
    const box: [2]f32 = .{ cw - 2 * pad, pic_height };
    var thumb: grid.ThumbPaint = .{ .back = 0x33000000, .mark_back = 0xc0101010, .mark = 0xffeeeeee, .stars = t.accent, .dim = e.offline, .folder = false, .folder_color = t.text_dim, .rating = e.shownRating(), .unreadable = e.unreadable(camera_only) };
    if (e.have) |h| {
        const f = @min(box[0] / @as(f32, @floatFromInt(h.width)), box[1] / @as(f32, @floatFromInt(h.height)));
        const lw = @max(1, @round(@as(f32, @floatFromInt(h.width)) * f));
        const lh = @max(1, @round(@as(f32, @floatFromInt(h.height)) * f));
        const pw: u32 = @intFromFloat(@max(1, @round(lw * scale)));
        const ph: u32 = @intFromFloat(@max(1, @round(lh * scale)));
        if (try e.at(th.gpa, pw, ph)) |words| {
            thumb.words = words;
            thumb.width = pw;
            thumb.height = ph;
            thumb.fit = .{ .x = (box[0] - lw) / 2, .y = (box[1] - lh) / 2, .w = lw, .h = lh };
        }
    }
    try ui.leaf(.none, .{ .width = .fill, .height = .fill, .paint = try ui.paintWith(grid.ThumbPaint, thumb, grid.paintThumb) });
    ui.close();
    try w.tooltip(ui, id, .{ .data = std.fs.path.basename(e.path) });
    return in.clicks >= 1 and in.button == .left and !chosen;
}

test {
    _ = @import("tests/filmstrip_test.zig");
}
