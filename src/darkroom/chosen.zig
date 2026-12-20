//! The Library sidebar's chosen photo, under the list: five stars to click, its mark, its
//! shooting data, the galleries it is in, and an (i) for all of it.

const std = @import("std");
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const w = bz_ui.widgets;
const grid = @import("grid.zig");
const sources = @import("sources.zig");
const Rating = @import("bz_edit").Sidecar.Rating;

/// What the panel shows.
pub const Shown = struct {
    rating: Rating,
    /// Its name and shooting data.
    line: []const u8,
    /// Its disk not connected: no rating given.
    offline: bool,
    /// Marked (null: it cannot be, not in a place).
    marked: ?bool = null,
    /// The galleries it is in, named.
    also: []const u8 = "",
};

/// What was clicked.
pub const Given = union(enum) {
    rating: Rating,
    /// Its mark given or taken away.
    mark,
    /// Its Info asked for.
    info,
};

/// The panel, a line above it; what was clicked, if anything.
pub fn panel(ui: *Ui, id: Id, s: Shown) Ui.Error!?Given {
    const t = &ui.theme;
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
    try ui.open(id, .{ .width = .fill, .direction = .column, .gap = 8, .padding = .{ .left = 12, .right = 12, .top = 12, .bottom = 12 } });
    defer ui.close();
    var given: ?Given = null;
    try ui.open(.none, .{ .width = .fill, .direction = .row, .gap = grid.Stars.spacing, .align_y = .center });
    if (try grid.starRow(ui, Id.from(id, @src(), 0), s.rating, t.text_dim)) |r| if (!s.offline) {
        given = .{ .rating = r };
    };
    if (s.rating == .rejected) {
        try ui.leaf(.none, .{ .width = .px(6) });
        try ui.leaf(.none, .{ .width = .px(grid.Stars.side), .height = .px(grid.Stars.side), .paint = try ui.paintWith(grid.Stars, .{ .rating = s.rating, .color = t.text, .faint = t.text_dim }, grid.paintStars) });
        try ui.text(.none, .{ .str = .rating_rejected }, .{ .size = t.text_size, .color = t.text });
    }
    if (s.marked) |on| {
        try ui.leaf(.none, .{ .width = .px(6) });
        if (try w.iconButton(ui, Id.from(id, @src(), 0), if (on) sources.paintBookmarked else sources.paintBookmark, .{ .accent = on, .tip = .{ .str = if (on) .chosen_unmark_tip else .chosen_mark_tip } })) given = .mark;
    }
    try ui.leaf(.none, .{ .width = .fill });
    if (try w.iconButton(ui, Id.from(id, @src(), 0), grid.paintInfo, .{ .tip = .{ .str = .chosen_info_tip } })) given = .info;
    ui.close();
    try w.paragraph(ui, Id.from(id, @src(), 0), .{ .data = s.line }, .{ .size = t.text_size - 1, .color = t.text_dim }, .{});
    if (s.also.len > 0) try w.paragraph(ui, Id.from(id, @src(), 0), try ui.format(.chosen_also, &.{s.also}), .{ .size = t.text_size - 1, .color = t.text_dim }, .{});
    return given;
}
