//! The Library sidebar's Info tab: the chosen photo's stars, the scopes of its thumbnail, its
//! shooting data as the index has it, and where its file is (folder, place, disk, whether the
//! disk is connected).

const std = @import("std");
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const w = bz_ui.widgets;
const scopes = bz_ui.scopes;
const modes = @import("bz_raw").modes;
const describe = @import("bz_describe");
const thumbs = @import("bz_library").thumbs;
const Rating = @import("bz_edit").Sidecar.Rating;
const grid = @import("grid.zig");
const info = @import("info.zig");
const shot = @import("shot.zig");
const days = @import("days.zig");

/// Where the file lives.
pub const Where = struct {
    /// The place's name; null: in no place.
    place: ?[]const u8 = null,
    /// Its disk's UUID, when known.
    disk: ?[]const u8 = null,
    connected: bool = true,
};

/// What the tab shows of a photo.
pub const Shown = struct {
    name: []const u8,
    /// The name of the JPEG of the same shot, one photo with it.
    jpeg: ?[]const u8 = null,
    folder: []const u8,
    rating: Rating = .none,
    edited: bool = false,
    /// `core.tags`.
    tags: []const u8 = "",
    shot: shot.Shot = .{},
    /// Seconds by the camera's clock.
    taken: ?i64 = null,
    mode: modes.Mode = .{},
    bytes: ?u64 = null,
    where: Where = .{},
    /// What the scopes were counted from; null: no thumbnail yet.
    source: ?thumbs.Kind = null,
};

/// Rows' names, for the widest.
const names = [_]Str{
    .info_taken,   .info_camera,    .info_serial, .info_lens,   .info_focal,   .info_aperture,
    .info_shutter, .info_iso,       .info_mode,   .info_series, .info_name,    .info_jpeg,
    .info_folder,  .info_file_size, .info_place,  .info_disk,   .info_disk_id, .info_edit,
    .info_tags,
};

fn nameWidth(ui: *const Ui) f32 {
    var most: f32 = 88;
    for (names) |n| most = @max(most, ui.measure(ui.say(n), .{ .size = ui.theme.small_size }).x);
    return @ceil(most) + 8;
}

/// The tab of `s`, or of nothing when null; the rating its stars were clicked for, if they
/// were (never on a disk not connected).
pub fn tab(ui: *Ui, id: Id, s: ?Shown, kind: *scopes.Kind, data: ?*const scopes.Data) Ui.Error!?Rating {
    const t = &ui.theme;
    const sc = try w.scroll(ui, Id.from(id, @src(), 0), .{ .padding = .{ .bottom = 12 } });
    const p = s orelse {
        try info.note(ui, Id.from(id, @src(), 0), .{ .str = .library_info_none }, t.text_dim);
        try sc.end();
        return null;
    };
    var given: ?Rating = null;
    // Stars, then the scopes.
    try ui.open(.none, .{ .width = .fill, .direction = .column, .gap = 6, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10 } });
    try ui.open(.none, .{ .direction = .row, .gap = grid.Stars.spacing, .align_y = .center });
    if (try grid.starRow(ui, Id.from(id, @src(), 0), p.rating, t.text_dim)) |r| if (p.where.connected) {
        given = r;
    };
    if (p.rating == .rejected) {
        try ui.leaf(.none, .{ .width = .px(6) });
        try ui.leaf(.none, .{ .width = .px(grid.Stars.side), .height = .px(grid.Stars.side), .paint = try ui.paintWith(grid.Stars, .{ .rating = p.rating, .color = t.text, .faint = t.text_dim }, grid.paintStars) });
        try ui.text(.none, .{ .str = .rating_rejected }, .{ .size = t.text_size, .color = t.text });
    }
    ui.close();
    _ = try scopes.scope(ui, Id.from(id, @src(), 0), kind, data, .{ .height = 110 });
    const whence: Str = if (data == null) .library_info_waiting else switch (p.source orelse .render) {
        .render => .library_info_render,
        .camera => .library_info_preview,
    };
    try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = whence }, .{ .size = t.small_size, .color = t.text_dim }, .{});
    ui.close();

    const nw = nameWidth(ui);
    const dec = ui.options.language.decimal();
    const a = ui.arena();
    // The shot, as the index has it.
    const x = p.shot;
    const known = p.taken != null or x.camera.len > 0 or x.lens.len > 0 or x.focal > 0 or x.aperture > 0 or x.exposure > 0 or x.iso > 0 or p.mode.any();
    try info.heading(ui, .info_section_shot);
    if (!known) try info.note(ui, Id.from(id, @src(), 0), .{ .str = if (p.where.place == null) .library_info_unindexed else .info_nothing }, t.text_dim);
    if (p.taken) |secs| {
        const day = @divFloor(secs, std.time.s_per_day);
        const date = try ui.resolve(try days.date(ui, day, true));
        try info.row(ui, nw, Id.from(id, @src(), 0), .info_taken, .{ .data = try ui.print("{s}, {s}", .{ date, try days.hours(ui, secs, secs) }) });
    }
    if (x.camera.len > 0) try info.row(ui, nw, Id.from(id, @src(), 0), .info_camera, .{ .data = x.camera });
    if (x.lens.len > 0) try info.row(ui, nw, Id.from(id, @src(), 0), .info_lens, .{ .data = x.lens });
    if (x.focal > 0) try info.row(ui, nw, Id.from(id, @src(), 0), .info_focal, .{ .data = try written(a, "", x.focal, " mm", dec) });
    if (x.aperture > 0) try info.row(ui, nw, Id.from(id, @src(), 0), .info_aperture, .{ .data = try written(a, "f/", x.aperture, "", dec) });
    if (x.exposure > 0 and std.math.isFinite(x.exposure)) {
        var out: std.Io.Writer.Allocating = .init(a);
        shot.seconds(&out.writer, x.exposure, dec) catch return error.OutOfMemory;
        try info.row(ui, nw, Id.from(id, @src(), 0), .info_shutter, .{ .data = out.written() });
    }
    if (x.iso > 0) try info.row(ui, nw, Id.from(id, @src(), 0), .info_iso, .{ .data = try ui.print("{d}", .{x.iso}) });
    if (p.mode.stack) |st| try info.tagRow(ui, nw, Id.from(id, @src(), 0), .info_mode, try ui.print("{f}", .{describe.Badge{ .m = .{ .stack = st } }}), .{ .data = try ui.print("{f}", .{describe.StackText{ .s = st }}) });
    if (p.mode.series) |se| try info.row(ui, nw, Id.from(id, @src(), 0), .info_series, .{ .data = try ui.print("{f}", .{describe.SeriesText{ .s = se }}) });

    // The file.
    try info.heading(ui, .info_section_file);
    try info.row(ui, nw, Id.from(id, @src(), 0), .info_name, .{ .data = p.name });
    if (p.jpeg) |j| try info.row(ui, nw, Id.from(id, @src(), 0), .info_jpeg, .{ .data = j });
    try info.rowIn(ui, nw, Id.from(id, @src(), 0), .info_folder, .{ .data = p.folder }, true);
    if (p.bytes) |b| {
        const mb = @as(f64, @floatFromInt(b)) / 1e6;
        try info.row(ui, nw, Id.from(id, @src(), 0), .info_file_size, try ui.format(.export_bytes_mb, &.{try ui.number("{d:.1}", .{mb})}));
    }
    try info.row(ui, nw, Id.from(id, @src(), 0), .info_edit, .{ .str = if (p.edited) .info_edited else .info_not_edited });
    if (p.tags.len > 0) {
        const line = try std.mem.replaceOwned(u8, a, p.tags, "\n", ", ");
        try info.row(ui, nw, Id.from(id, @src(), 0), .info_tags, .{ .data = line });
    }
    try info.row(ui, nw, Id.from(id, @src(), 0), .info_place, if (p.where.place) |n| .{ .data = n } else .{ .str = .info_no_place });
    if (p.where.place != null) {
        try info.row(ui, nw, Id.from(id, @src(), 0), .info_disk, .{ .str = if (p.where.connected) .info_disk_connected else .places_not_connected });
        if (p.where.disk) |u| try info.row(ui, nw, Id.from(id, @src(), 0), .info_disk_id, .{ .data = try shortId(ui, u) });
    }
    try sc.end();
    return given;
}

/// `before`, a number held in tenths, `after`.
fn written(a: std.mem.Allocator, before: []const u8, v: u32, after: []const u8, decimal: u8) Ui.Error![]const u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    out.writer.writeAll(before) catch return error.OutOfMemory;
    shot.tenths(&out.writer, v, decimal) catch return error.OutOfMemory;
    out.writer.writeAll(after) catch return error.OutOfMemory;
    return out.written();
}

/// A disk's UUID short enough for its row: a long one's first eight characters and "…".
pub fn shortId(ui: *Ui, uuid: []const u8) Ui.Error![]const u8 {
    if (uuid.len <= 13) return uuid;
    return ui.print("{s}…", .{uuid[0..8]});
}
