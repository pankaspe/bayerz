//! The sidebar's Info tab: what the file says about the photo (camera, lens, the shot) and
//! the file itself, a row each, in three groups.

const std = @import("std");
const bz_ui = @import("bz_ui");
const Facts = @import("bz_describe").Facts;
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.strings.Str;
const w = bz_ui.widgets;

/// What the tab shows of a photo.
pub const Info = struct {
    /// Null: the file's facts could not be read.
    facts: ?*const Facts,
    /// The file's name and its folder.
    name: []const u8,
    folder: []const u8,
    /// The photo upright, in pixels.
    width: u32,
    height: u32,
    /// The space photos are written in (Settings).
    export_profile: Str = .profile_srgb,
};

/// Width of a row's name.
const name_width = 104;

const Row = struct { Facts.Field, Str };

const camera = [_]Row{
    .{ .camera, .info_camera },
    .{ .camera_serial, .info_serial },
    .{ .lens, .info_lens },
    .{ .lens_serial, .info_lens_serial },
    .{ .software, .info_software },
};

const shot = [_]Row{
    .{ .taken, .info_taken },
    .{ .mode, .info_mode },
    .{ .series, .info_series },
    .{ .shutter, .info_shutter },
    .{ .aperture, .info_aperture },
    .{ .iso, .info_iso },
    .{ .bias, .info_bias },
    .{ .focal, .info_focal },
    .{ .program, .info_program },
    .{ .metering, .info_metering },
    .{ .flash, .info_flash },
    .{ .white_balance, .info_white_balance },
};

/// Every row's name, for the widest.
const names = blk: {
    var out: [camera.len + shot.len + 8]Str = undefined;
    for (camera ++ shot, 0..) |r, i| out[i] = r[1];
    const rest = [_]Str{ .info_camera_space, .info_working, .info_screen, .info_export, .info_name, .info_folder, .info_size, .info_megapixels };
    for (rest, camera.len + shot.len..) |n, i| out[i] = n;
    break :blk out;
};

/// The names' column: the widest name in the language, a gap after it; `name_width` at least.
fn nameWidth(ui: *const Ui) f32 {
    var most: f32 = name_width - 8;
    for (names) |n| most = @max(most, ui.measure(ui.say(n), .{ .size = ui.theme.small_size }).x);
    return @ceil(most) + 8;
}

pub fn tab(ui: *Ui, id: Id, info: Info) Ui.Error!void {
    const t = &ui.theme;
    const sc = try w.scroll(ui, Id.from(id, @src(), 0), .{ .padding = .{ .bottom = 12 } });
    const nw = nameWidth(ui);
    const mp = @as(f64, @floatFromInt(@as(u64, info.width) * info.height)) / 1e6;
    const megapixels = try ui.format(.export_megapixels, &.{try ui.number("{d:.1}", .{mp})});
    // With the shot, after how it was made; with the file when nothing is known of the shot.
    const with_shot = if (info.facts) |f| has(f, &shot) else false;
    if (info.facts) |f| {
        var any = false;
        inline for (.{ .{ Str.info_section_camera, &camera }, .{ Str.info_section_shot, &shot } }) |group| {
            if (has(f, group[1])) {
                any = true;
                try heading(ui, group[0]);
                for (group[1]) |r| {
                    if (r[0] == .shutter) try row(ui, nw, Id.from(id, @src(), 0), .info_megapixels, megapixels);
                    const v = f.get(r[0]) orelse continue;
                    const rid = Id.from(id, @src(), @backingInt(r[0]));
                    if (r[0] == .mode and f.badge != null) try tagRow(ui, nw, rid, r[1], f.badge.?, .{ .data = v }) else try row(ui, nw, rid, r[1], .{ .data = v });
                }
            }
        }
        if (!any) try note(ui, Id.from(id, @src(), 0), .{ .str = .info_nothing }, t.text_dim);
    } else try note(ui, Id.from(id, @src(), 0), .{ .str = .info_unread }, t.text_dim);
    try heading(ui, .info_section_colour);
    if (info.facts) |f| if (f.get(.color_space)) |v| try row(ui, nw, Id.from(id, @src(), 0), .info_camera_space, .{ .data = v });
    try row(ui, nw, Id.from(id, @src(), 0), .info_working, .{ .str = .info_working_value });
    try row(ui, nw, Id.from(id, @src(), 0), .info_screen, .{ .str = .profile_srgb });
    try row(ui, nw, Id.from(id, @src(), 0), .info_export, .{ .str = info.export_profile });
    try note(ui, Id.from(id, @src(), 0), .{ .str = .info_colour_note }, t.text_dim);
    try heading(ui, .info_section_file);
    try row(ui, nw, Id.from(id, @src(), 0), .info_name, .{ .data = info.name });
    try rowIn(ui, nw, Id.from(id, @src(), 0), .info_folder, .{ .data = info.folder }, true);
    try row(ui, nw, Id.from(id, @src(), 0), .info_size, try ui.format(.info_size_value, &.{
        try ui.print("{d}", .{info.width}), try ui.print("{d}", .{info.height}),
    }));
    if (!with_shot) try row(ui, nw, Id.from(id, @src(), 0), .info_megapixels, megapixels);
    try sc.end();
}

fn has(f: *const Facts, rows: []const Row) bool {
    for (rows) |r| if (f.get(r[0]) != null) return true;
    return false;
}

pub fn heading(ui: *Ui, label: Str) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 14, .bottom = 4 } });
    try ui.textIn(.none, .{ .str = label }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
}

/// A name and its value, the value wrapped under itself when long.
pub fn row(ui: *Ui, nw: f32, id: Id, name: Str, value: Ui.Label) Ui.Error!void {
    return rowIn(ui, nw, id, name, value, false);
}

/// `row`, the tag of how the camera made the photo before the value.
pub fn tagRow(ui: *Ui, nw: f32, id: Id, name: Str, badge: []const u8, value: Ui.Label) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .gap = 6, .align_y = .center, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 2, .bottom = 2 } });
    // The gap to the tag is the names' own.
    try ui.textIn(.none, .{ .str = name }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .px(nw - 6), .clip = true });
    try w.tag(ui, .{ .data = badge }, .{ .computed = true });
    try w.paragraph(ui, id, value, .{ .size = t.small_size, .color = t.text }, .{});
    ui.close();
}

/// `row`; a `path` wraps after its slashes too.
pub fn rowIn(ui: *Ui, nw: f32, id: Id, name: Str, value: Ui.Label, path: bool) Ui.Error!void {
    const t = &ui.theme;
    const style: Ui.TextStyle = .{ .size = t.small_size, .color = t.text };
    try ui.open(.none, .{ .width = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 3, .bottom = 3 } });
    try ui.textIn(.none, .{ .str = name }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .px(nw), .clip = true });
    if (path) try w.pathParagraph(ui, id, value, style, .{}) else try w.paragraph(ui, id, value, style, .{});
    ui.close();
}

pub fn note(ui: *Ui, id: Id, line: Ui.Label, color: u32) Ui.Error!void {
    try ui.open(.none, .{ .width = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 12 } });
    try w.paragraph(ui, id, line, .{ .size = ui.theme.small_size, .color = color }, .{});
    ui.close();
}
