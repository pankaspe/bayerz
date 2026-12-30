//! The Library sidebar's chosen photo, docked under the list: its name and an (i) for all of it,
//! the histogram of its thumbnail, five big stars to click, its mark, its shooting data in two
//! lines (camera and lens; the exposure), the galleries it is in, and its tags (`tagging`).

const std = @import("std");
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const w = bz_ui.widgets;
const scopes = bz_ui.scopes;
const grid = @import("grid.zig");
const sources = @import("sources.zig");
const tagging = @import("tagging.zig");
const Rating = @import("bz_edit").Sidecar.Rating;

/// The stars' size, bigger than the grid's.
pub const star_side = 22;
const histogram_height = 84;

/// What the panel shows.
pub const Shown = struct {
    name: []const u8,
    rating: Rating,
    /// Camera and lens; the exposure (either may be empty).
    gear: []const u8 = "",
    exposure: []const u8 = "",
    /// Its disk not connected: no rating given.
    offline: bool,
    /// Marked (null: it cannot be, not in a place).
    marked: ?bool = null,
    /// The galleries it is in, named.
    also: []const u8 = "",
    /// Its thumbnail's scopes; null: no thumbnail yet.
    scopes: ?*const scopes.Data = null,
    /// Its tags; null: they cannot be given (not read yet).
    tags: ?tagging.PanelOptions = null,
};

/// What was clicked.
pub const Given = union(enum) {
    rating: Rating,
    /// Its mark given or taken away.
    mark,
    /// Its Info asked for.
    info,
    /// Its tags changed, or why what was typed is none.
    tags: tagging.Change,
    problem: bz_ui.Str,
};

/// The panel, a line above it; what was clicked, if anything. `kind`: the scope shown, shared
/// with the Info tab.
pub fn panel(ui: *Ui, id: Id, s: Shown, kind: *scopes.Kind, tag_state: *tagging.State) Ui.Error!?Given {
    const t = &ui.theme;
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
    try ui.open(id, .{ .width = .fill, .direction = .column, .gap = 8, .padding = .{ .left = 12, .right = 12, .top = 10, .bottom = 12 } });
    defer ui.close();
    var given: ?Given = null;

    try ui.open(.none, .{ .width = .fill, .direction = .row, .align_y = .center, .gap = 6 });
    try ui.open(.none, .{ .width = .fill, .clip = true });
    try ui.text(.none, .{ .data = s.name }, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
    ui.close();
    if (try w.iconButton(ui, Id.from(id, @src(), 0), grid.paintInfo, .{ .tip = .{ .str = .chosen_info_tip } })) given = .info;
    ui.close();

    _ = try scopes.scope(ui, Id.from(id, @src(), 0), kind, s.scopes, .{ .height = histogram_height });

    try ui.open(.none, .{ .width = .fill, .direction = .row, .gap = 6, .align_y = .center });
    if (try grid.starRowSized(ui, Id.from(id, @src(), 0), s.rating, t.text_dim, star_side)) |r| if (!s.offline) {
        given = .{ .rating = r };
    };
    if (s.rating == .rejected) {
        try ui.leaf(.none, .{ .width = .px(4) });
        try ui.leaf(.none, .{ .width = .px(grid.Stars.side), .height = .px(grid.Stars.side), .paint = try ui.paintWith(grid.Stars, .{ .rating = s.rating, .color = t.text, .faint = t.text_dim }, grid.paintStars) });
        try ui.text(.none, .{ .str = .rating_rejected }, .{ .size = t.text_size, .color = t.text });
    }
    try ui.leaf(.none, .{ .width = .fill });
    if (s.marked) |on| {
        const mid = Id.from(id, @src(), 0);
        if (try w.iconButton(ui, mid, if (on) sources.paintBookmarked else sources.paintBookmark, .{ .accent = on, .tip = .{ .str = if (on) .chosen_unmark_tip else .chosen_mark_tip } })) given = .mark;
        // The word too: the mark is never told by its colour alone.
        try ui.text(.none, .{ .str = if (on) .chosen_marked else .chosen_mark }, .{ .size = t.small_size, .color = if (on) t.text else t.text_dim });
    }
    ui.close();

    const line: Ui.TextStyle = .{ .size = t.text_size - 1, .color = t.text_dim };
    if (s.gear.len > 0) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .data = s.gear }, line, .{});
    if (s.exposure.len > 0) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .data = s.exposure }, line, .{});
    if (s.also.len > 0) try w.paragraph(ui, Id.from(id, @src(), 0), try ui.format(.chosen_also, &.{s.also}), line, .{});
    if (s.tags) |o| {
        const got = try tagging.panel(ui, Id.from(id, @src(), 0), tag_state, o);
        if (got.change) |c| given = .{ .tags = c };
        if (got.problem) |p| given = .{ .problem = p };
    }
    return given;
}
