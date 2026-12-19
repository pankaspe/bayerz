//! The Library sidebar's chosen photo, under the places or the timeline: five stars to click
//! and its shooting data.

const std = @import("std");
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const w = bz_ui.widgets;
const grid = @import("grid.zig");
const Rating = @import("bz_edit").Sidecar.Rating;

/// What the panel shows.
pub const Shown = struct {
    rating: Rating,
    /// Its name and shooting data.
    line: []const u8,
    /// Its disk not connected: no rating given.
    offline: bool,
};

/// The panel, a line above it; the rating its stars were clicked for, if they were.
pub fn panel(ui: *Ui, id: Id, s: Shown) Ui.Error!?Rating {
    const t = &ui.theme;
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
    try ui.open(id, .{ .width = .fill, .direction = .column, .gap = 8, .padding = .{ .left = 12, .right = 12, .top = 12, .bottom = 12 } });
    defer ui.close();
    var given: ?Rating = null;
    try ui.open(.none, .{ .direction = .row, .gap = grid.Stars.spacing, .align_y = .center });
    if (try grid.starRow(ui, Id.from(id, @src(), 0), s.rating, t.text_dim)) |r| if (!s.offline) {
        given = r;
    };
    if (s.rating == .rejected) {
        try ui.leaf(.none, .{ .width = .px(6) });
        try ui.leaf(.none, .{ .width = .px(grid.Stars.side), .height = .px(grid.Stars.side), .paint = try ui.paintWith(grid.Stars, .{ .rating = s.rating, .color = t.text, .faint = t.text_dim }, grid.paintStars) });
        try ui.text(.none, .{ .str = .rating_rejected }, .{ .size = t.text_size, .color = t.text });
    }
    ui.close();
    try w.paragraph(ui, Id.from(id, @src(), 0), .{ .data = s.line }, .{ .size = t.text_size - 1, .color = t.text_dim }, .{});
    return given;
}
