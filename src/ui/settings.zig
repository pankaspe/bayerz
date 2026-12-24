//! The settings' tab: the sections at the left, the rows of the one chosen, and, for what
//! changes how a photo is seen, a sample photo beside them (over them in a narrow window) that
//! follows each choice. Every change takes effect at once; the program keeps them.

const std = @import("std");
const Allocator = std.mem.Allocator;
const kernels = @import("bz_kernels");
const Ui = @import("Ui.zig");
const widgets = @import("widgets.zig");
const canvas = @import("canvas.zig");
const icons = @import("icons.zig");
const shell = @import("shell.zig");
const strings = @import("strings.zig");
const Sample = @import("sample.zig").Sample;
const Theme = @import("theme.zig").Theme;
const Id = Ui.Id;
const Label = Ui.Label;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const Shell = shell.Shell;
const Str = strings.Str;
const Error = Ui.Error;

pub const Section = enum {
    look,
    darkroom,
    library,
    exports,
    log,

    pub fn name(s: Section) Str {
        return switch (s) {
            .look => .settings_look,
            .darkroom => .settings_darkroom,
            .library => .mode_library,
            .exports => .settings_exports,
            .log => .settings_log,
        };
    }

    /// Whether its choices change how a photo is seen.
    fn sampled(s: Section) bool {
        return s == .look or s == .darkroom;
    }
};

/// The sections' column.
const list_width = 200;
/// The rows: no wider than this, the words and their control still read together.
const rows_max = 640;
/// A row's control.
const control_width = 270;
/// Rows narrower than this put the control under the words.
const stacked_under = 480;
/// The sample's column: its share of the window, within these; under `beside_from` pixels of
/// window it goes over the rows instead.
const sample_min = 320;
const sample_max = 456;
const beside_from = 1000;
const pad = 24;

fn part(s: *const Shell, src: std.builtin.SourceLocation, index: u64) Id {
    return Id.from(s.id, src, index);
}

/// The whole tab, filling the workspace.
pub fn page(ui: *Ui, s: *Shell) Error!void {
    const t = &ui.theme;
    const w = ui.geometry.logical().w;
    const beside = s.section.sampled() and w >= beside_from;
    const sample_width = std.math.clamp(@round(w * 0.356), sample_min, sample_max);

    try ui.open(.none, .{ .width = .fill, .height = .fill });
    defer ui.close();
    try sections(ui, s);
    try ui.leaf(.none, .{ .width = .px(1), .height = .fill, .fill = t.divider });

    try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = t.panel });
    const sc = try widgets.scroll(ui, scrollId(s), .{ .padding = .{ .left = pad, .right = pad, .top = 20, .bottom = pad } });
    // One section's place in its rows is not another's.
    const seen = try ui.state(Section, seenId(s), s.section);
    if (seen.* != s.section) {
        seen.* = s.section;
        try widgets.scrollSet(ui, scrollId(s), 0);
    }
    const room = w - list_width - 1 - (if (beside) sample_width + 1 else 0) - 2 * pad;
    try ui.open(.none, .{ .width = .px(@min(@max(room, 1), rows_max)), .direction = .column });
    try ui.text(.none, .{ .str = s.section.name() }, .{ .size = 17, .weight = .semibold, .color = t.text });
    try ui.leaf(.none, .{ .height = .px(12) });
    if (s.section.sampled() and !beside) {
        try sample(ui, s, @min(@max(room, 1), rows_max), 240);
        try ui.leaf(.none, .{ .height = .px(12) });
    }
    var rows: Rows = .{ .ui = ui, .s = s, .stacked = room < stacked_under };
    switch (s.section) {
        .look => try look(&rows),
        .darkroom => try darkroom(&rows),
        .library => try library(&rows),
        .exports => try exports(&rows),
        .log => try log(&rows),
    }
    ui.close();
    try sc.end();
    ui.close();

    if (beside) {
        try ui.leaf(.none, .{ .width = .px(1), .height = .fill, .fill = t.divider });
        try ui.open(.none, .{ .width = .px(sample_width), .height = .fill, .fill = t.module_body, .direction = .column, .padding = .all(20) });
        try sample(ui, s, sample_width - 40, 330);
        ui.close();
    }
}

fn scrollId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn seenId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn sectionId(s: *const Shell, k: Section) Id {
    return part(s, @src(), @backingInt(k));
}

/// A section's row (to script clicks on it).
pub fn sectionRect(ui: *const Ui, s: *const Shell, k: Section) ?Rect {
    return ui.interaction(sectionId(s, k)).rect;
}

fn sections(ui: *Ui, s: *Shell) Error!void {
    const t = &ui.theme;
    for (std.enums.values(Section)) |k| {
        const in = ui.interaction(sectionId(s, k));
        if (in.pressed and in.button == .left or widgets.activates(ui, sectionId(s, k))) s.section = k;
    }
    try ui.open(.none, .{ .width = .px(list_width), .height = .fill, .direction = .column, .fill = t.module_body, .padding = .{ .left = 8, .right = 8, .top = 16, .bottom = 12 }, .gap = 4 });
    for (std.enums.values(Section)) |k| {
        const id = sectionId(s, k);
        const in = ui.interaction(id);
        const on = s.section == k;
        const color = if (on or in.hovered) t.text else t.text_dim;
        try ui.open(id, .{
            .width = .fill,
            .height = .px(30),
            .padding = .{ .left = 14, .right = 8 },
            .gap = 10,
            .align_y = .center,
            .radius = t.radius,
            .fill = if (on) t.selection else if (in.held) t.control_press else if (in.hovered) t.control_hover else 0,
            .border = widgets.ring(in),
            .border_color = t.focus,
            .hit = true,
            .focusable = true,
            .paint = if (on) try ui.paintWith(u32, t.accent, paintChosen) else null,
        });
        try ui.leaf(.none, .{ .width = .px(16), .height = .px(16), .paint = try ui.paintWith(SectionPaint, .{ .section = k, .color = color }, paintSection) });
        try ui.textIn(.none, .{ .str = k.name() }, .{ .size = t.text_size, .weight = if (on) .semibold else .regular, .color = color }, .{ .width = .fill, .clip = true });
        ui.close();
    }
    try ui.leaf(.none, .{ .height = .fill });
    try widgets.paragraph(ui, part(s, @src(), 0), .{ .str = .settings_kept }, .{ .size = t.small_size, .color = t.text_dim }, .xy(8, 0));
    ui.close();
}

fn paintChosen(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x, .y = a.y + 6, .w = 3, .h = a.h - 12 }, color.*, 1.5, 0);
}

const SectionPaint = struct { section: Section, color: u32 };

fn paintSection(v: *const SectionPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const x = @round(a.x);
    const y = @round(a.y);
    const c = v.color;
    switch (v.section) {
        .look => try p.shape(&icons.half_disc, x + 1, y + 1, icons.icon_px, c),
        .darkroom => {
            // A photo: its frame, a mountain.
            try p.rect(.{ .x = x + 1, .y = y + 2, .w = 14, .h = 12 }, c, 1, 1.5);
            try p.line(.{ .x = x + 3, .y = y + 11.5 }, .{ .x = x + 6.5, .y = y + 7 }, 1.5, c);
            try p.line(.{ .x = x + 6.5, .y = y + 7 }, .{ .x = x + 9, .y = y + 10 }, 1.5, c);
            try p.line(.{ .x = x + 9, .y = y + 10 }, .{ .x = x + 10.5, .y = y + 8.5 }, 1.5, c);
            try p.line(.{ .x = x + 10.5, .y = y + 8.5 }, .{ .x = x + 13, .y = y + 11.5 }, 1.5, c);
        },
        .library => for ([_][2]f32{ .{ 2, 2 }, .{ 9, 2 }, .{ 2, 9 }, .{ 9, 9 } }) |o| {
            try p.rect(.{ .x = x + o[0], .y = y + o[1], .w = 5, .h = 5 }, c, 1, 0);
        },
        // Lines written one under the other.
        .log => for ([_]f32{ 14, 10, 14, 7 }, 0..) |length, i| {
            try p.rect(.{ .x = x + 1, .y = y + 2 + 3.5 * @as(f32, @floatFromInt(i)), .w = length, .h = 1.5 }, c, 0.5, 0);
        },
        .exports => try shell.paintExportIcon(&c, p, .{ .x = x + 1, .y = y + 1, .w = 14, .h = 14 }),
    }
}

// ---------------------------------------------------------------------------------------------
// The rows.

/// The rows of a section, one after another, a line between two.
const Rows = struct {
    ui: *Ui,
    s: *Shell,
    /// The control under the words, not beside them.
    stacked: bool,
    count: u32 = 0,

    /// The name and what it does; the control is written next, then `end`.
    fn begin(r: *Rows, name: Str, hint: ?Label) Error!void {
        const ui = r.ui;
        const t = &ui.theme;
        if (r.count > 0) try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
        r.count += 1;
        try ui.open(.none, .{ .width = .fill, .direction = if (r.stacked) .column else .row, .gap = if (r.stacked) 8 else 20, .padding = .xy(0, 12) });
        try ui.open(.none, .{ .width = .fill, .direction = .column, .gap = 3 });
        try ui.text(.none, .{ .str = name }, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
        if (hint) |h| try widgets.paragraph(ui, part(r.s, @src(), @backingInt(name)), h, .{ .size = t.small_size, .color = t.text_dim }, .{});
        ui.close();
    }

    fn end(r: *Rows) void {
        r.ui.close();
    }

    fn width(r: *const Rows) Ui.Size {
        return if (r.stacked) .fill else .px(control_width);
    }

    /// A few choices, all in sight; true when changed.
    fn choice(r: *Rows, name: Str, hint: ?Label, labels: []const Label, chosen: *usize) Error!bool {
        try r.begin(name, hint);
        defer r.end();
        const changed = try widgets.segmented(r.ui, controlId(r.s, name), labels, chosen, .{ .width = r.width() });
        if (changed) r.ui.requestFrame();
        return changed;
    }
};

/// A setting's control, by the setting's name.
fn controlId(s: *const Shell, name: Str) Id {
    return part(s, @src(), @backingInt(name));
}

fn look(r: *Rows) Error!void {
    const ui = r.ui;
    const s = r.s;
    var theme: usize = @backingInt(s.theme);
    const themes = [_]Label{ .{ .str = shell.themeName(.light) }, .{ .str = shell.themeName(.medium) }, .{ .str = shell.themeName(.dark) } };
    if (try r.choice(.settings_theme, null, &themes, &theme)) s.setTheme(@fromBackingInt(@intCast(theme)));

    var language: usize = @backingInt(s.language);
    var languages: [std.enums.values(shell.LanguageChoice).len]Label = undefined;
    for (std.enums.values(shell.LanguageChoice), &languages) |c, *n| n.* = .{ .str = c.name() };
    if (try r.choice(.settings_language, .{ .str = .settings_language_hint }, &languages, &language)) {
        s.language = @fromBackingInt(@intCast(language));
        ui.options.language = s.languageNow();
    }

    var size: usize = std.mem.indexOfScalar(u32, &shell.interface_sizes, s.interface_size) orelse 1;
    var sizes: [shell.interface_sizes.len]Label = undefined;
    for (shell.interface_sizes, &sizes) |v, *n| n.* = try ui.format(.value_percent, &.{try ui.print("{d}", .{v})});
    if (try r.choice(.settings_size, .{ .str = .settings_size_hint }, &sizes, &size)) s.interface_size = shell.interface_sizes[size];

    var density: usize = @backingInt(s.density);
    if (try r.choice(.settings_density, .{ .str = .settings_density_hint }, &.{ .{ .str = .density_normal }, .{ .str = .density_compact } }, &density)) s.density = @fromBackingInt(@intCast(density));

    var side: usize = @intFromBool(s.sidebar_side == .left);
    if (try r.choice(.settings_side, .{ .str = .settings_side_hint }, &.{ .{ .str = .side_right }, .{ .str = .side_left } }, &side)) s.sidebar_side = if (side == 1) .left else .right;

    var motion: usize = @intFromBool(s.reduce_motion);
    if (try r.choice(.settings_motion, .{ .str = .settings_motion_hint }, &.{ .{ .str = .motion_shown }, .{ .str = .motion_reduced } }, &motion)) s.reduce_motion = motion == 1;
}

fn darkroom(r: *Rows) Error!void {
    const ui = r.ui;
    const s = r.s;
    try r.begin(.settings_backdrop, .{ .str = .settings_backdrop_hint });
    try backdrops(ui, s, r.width());
    r.end();

    var margin = nearest(&shell.margins, s.margin);
    var margins: [shell.margins.len]Label = undefined;
    for (shell.margins, &margins) |m, *n| n.* = try ui.format(.unit_px, &.{try ui.print("{d:.0}", .{m})});
    if (try r.choice(.settings_margin, null, &margins, &margin)) s.margin = shell.margins[margin];

    var frame = nearest(&shell.frames, s.frame);
    var frames: [shell.frames.len]Label = undefined;
    for (shell.frames, &frames) |f, *n| n.* = try ui.format(.value_percent, &.{try ui.print("{d:.0}", .{f * 100})});
    if (try r.choice(.settings_frame, try ui.format(.settings_frame_hint, &.{"A"}), &frames, &frame)) {
        s.frame = shell.frames[frame];
        s.sample_frame = true;
    }

    var nav: usize = @intFromBool(!s.navigator);
    if (try r.choice(.settings_navigator, try ui.format(.settings_navigator_hint, &.{"N"}), &.{ .{ .str = .navigator_shown }, .{ .str = .navigator_hidden } }, &nav)) s.navigator = nav == 0;

    var marks: usize = @intFromBool(s.stripes);
    if (try r.choice(.settings_marks, .{ .str = .settings_marks_hint }, &.{ .{ .str = .marks_colour }, .{ .str = .marks_stripes } }, &marks)) s.stripes = marks == 1;

    var opening: usize = @intFromBool(!s.one_module);
    if (try r.choice(.settings_modules, .{ .str = .settings_modules_hint }, &.{ .{ .str = .modules_one }, .{ .str = .modules_many } }, &opening)) s.one_module = opening == 0;

    try graphics(r);
}

/// The card that develops: automatic, off, or one of the machine's; what is in use now under it.
fn graphics(r: *Rows) Error!void {
    const ui = r.ui;
    const s = r.s;
    const t = &ui.theme;
    if (s.cards == null) s.cards_ask = true;
    const cards = s.cards orelse &.{};
    var labels: std.ArrayList(Label) = .empty;
    const arena = ui.arena();
    try labels.appendSlice(arena, &.{ .{ .str = .card_automatic }, .{ .str = .card_off } });
    var chosen: usize = switch (s.graphics) {
        .automatic => 0,
        .off => 1,
        .card => labels.items.len + cards.len,
    };
    for (cards) |c| {
        if (std.meta.eql(s.graphics, .{ .card = c.id })) chosen = labels.items.len;
        try labels.append(arena, .{ .data = c.name });
    }
    // The card chosen, taken out of the machine since: still said.
    if (chosen == labels.items.len) {
        const id = s.graphics.card;
        try labels.append(arena, if (s.cards == null) .{ .data = "" } else try ui.format(.card_missing, &.{try ui.print("{x:0>4}:{x:0>4}", .{ id.vendor, id.device })}));
    }
    try r.begin(.settings_card, .{ .str = .settings_card_hint });
    defer r.end();
    try ui.open(.none, .{ .width = r.width(), .direction = .column, .gap = 6 });
    defer ui.close();
    if (try widgets.dropdown(ui, controlId(s, .settings_card), labels.items, &chosen, .{ .width = .fill })) {
        if (chosen == 0) {
            s.graphics = .automatic;
        } else if (chosen == 1) {
            s.graphics = .off;
        } else if (chosen - 2 < cards.len) s.graphics = .{ .card = cards[chosen - 2].id };
        ui.requestFrame();
    }
    const small: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    try widgets.paragraph(ui, part(s, @src(), 0), switch (s.backend) {
        .gpu => try ui.format(.card_in_use, &.{s.device}),
        .cpu => .{ .str = .card_cpu_in_use },
    }, small, .{});
    if (!std.meta.eql(s.graphics, s.graphics_started)) try widgets.paragraph(ui, part(s, @src(), 0), .{ .str = .card_next_start }, .{ .size = t.small_size, .color = t.text }, .{});
}

fn library(r: *Rows) Error!void {
    const s = r.s;
    var previews: usize = @intFromBool(s.camera_previews);
    if (try r.choice(.settings_thumbnails, .{ .str = .settings_thumbnails_hint }, &.{ .{ .str = .thumbnails_bayerz }, .{ .str = .thumbnails_camera } }, &previews)) s.camera_previews = previews == 1;
}

fn exports(r: *Rows) Error!void {
    const s = r.s;
    const ui = r.ui;
    var profile: usize = @backingInt(s.export_profile);
    var names: [std.enums.values(shell.ExportProfile).len]Label = undefined;
    for (std.enums.values(shell.ExportProfile), &names) |p, *n| n.* = .{ .str = p.name() };
    try r.begin(.settings_export_profile, .{ .str = .settings_export_profile_hint });
    defer r.end();
    if (try widgets.dropdown(ui, controlId(s, .settings_export_profile), &names, &profile, .{ .width = r.width() })) {
        s.export_profile = @fromBackingInt(@intCast(profile));
        ui.requestFrame();
    }
}

fn log(r: *Rows) Error!void {
    const s = r.s;
    const ui = r.ui;
    const t = &ui.theme;
    var detailed: usize = @intFromBool(s.detailed_log);
    if (try r.choice(.settings_log_takes, .{ .str = .settings_log_takes_hint }, &.{ .{ .str = .log_errors }, .{ .str = .log_detailed } }, &detailed)) s.detailed_log = detailed == 1;

    try r.begin(.settings_log_copy, .{ .str = .settings_log_copy_hint });
    defer r.end();
    try ui.open(.none, .{ .width = r.width(), .direction = .column, .gap = 8 });
    defer ui.close();
    if (try widgets.button(ui, controlId(s, .settings_log_save), .{ .str = .settings_log_save }, .{ .width = .fill })) s.log_ask = .save;
    if (try widgets.button(ui, controlId(s, .settings_log_folder), .{ .str = .settings_log_folder }, .{ .width = .fill })) s.log_ask = .folder;
    if (try widgets.button(ui, controlId(s, .menu_report), .{ .str = .menu_report }, .{ .width = .fill })) s.log_ask = .report;
    if (s.log_said) |said| {
        const words: Label = switch (said) {
            .saved => try ui.format(said.text(), &.{s.log_copy[0..s.log_copy_len]}),
            .no_dialog, .no_file_manager => try ui.format(said.text(), &.{s.log_folder}),
            .failed, .none => .{ .str = said.text() },
        };
        try widgets.paragraph(ui, part(s, @src(), 0), words, .{ .size = t.small_size, .color = t.text }, .{});
    }
}

/// The index of the value in `values` closest to `v`.
fn nearest(values: []const f32, v: f32) usize {
    var best: usize = 0;
    for (values, 0..) |x, i| if (@abs(x - v) < @abs(values[best] - v)) {
        best = i;
    };
    return best;
}

fn swatchId(s: *const Shell, i: usize) Id {
    return part(s, @src(), i);
}

/// What lies behind the photo, as its own colour with its name under it; ← → move while it has
/// the focus.
fn backdrops(ui: *Ui, s: *Shell, width: Ui.Size) Error!void {
    const t = &ui.theme;
    const id = controlId(s, .settings_backdrop);
    const all = std.enums.values(canvas.Backdrop);
    var sel: usize = @backingInt(s.backdrop);
    if (ui.keyFor(id)) |k| if (k.action != .release and (k.key == .left or k.key == .right)) {
        sel = if (k.key == .left) sel -| 1 else @min(sel + 1, all.len - 1);
        ui.consumeKey();
    };
    for (all, 0..) |_, i| if (ui.interaction(swatchId(s, i)).pressed) {
        sel = i;
    };
    if (sel != @backingInt(s.backdrop)) {
        s.backdrop = all[sel];
        // The frame lies on its own grey, whatever this one.
        s.sample_frame = false;
        ui.requestFrame();
    }
    try ui.open(id, .{
        .width = width,
        .padding = .all(3),
        .gap = 6,
        .radius = t.radius_sm,
        .border = widgets.ring(ui.interaction(id)),
        .border_color = t.focus,
        .focusable = true,
    });
    // All of one width, whatever their names'.
    const swatch: Ui.Size = if (width == .grow) .fill else .px(@divFloor(control_width - 6 - 6 * 3, 4));
    for (all, 0..) |b, i| {
        const on = i == sel;
        const in = ui.interaction(swatchId(s, i));
        try ui.open(swatchId(s, i), .{ .width = swatch, .direction = .column, .gap = 3, .hit = true });
        try ui.leaf(.none, .{
            .width = .fill,
            .height = .px(26),
            .radius = t.radius_sm,
            .fill = b.color(t.workspace),
            .border = if (on) 2 else 1,
            .border_color = if (on) t.accent else if (in.hovered) t.text else t.text_off,
        });
        try ui.textIn(.none, switch (b) {
            .grey => try ui.format(.value_percent, &.{"18"}),
            .theme => .{ .str = .backdrop_theme },
            .black => .{ .str = .backdrop_black },
            .white => .{ .str = .backdrop_white },
        }, .{ .size = t.small_size, .weight = if (on) .semibold else .regular, .color = if (on or in.hovered) t.text else t.text_dim, .alignment = .center }, .{ .width = .fill, .clip = true });
        ui.close();
    }
    ui.close();
}

// ---------------------------------------------------------------------------------------------
// The sample photo.

/// The sample `width` × `height` with its backdrop and margin, or in the assessment's white frame
/// on its grey, as the canvas shows a photo; what the marks mean under it.
fn sample(ui: *Ui, s: *Shell, width: f32, height: f32) Error!void {
    const t = &ui.theme;
    if (s.sample == null) s.sample = try Sample.init(s.tabs.gpa);
    // The margin at the sample's scale: as wide in it as in the window's canvas.
    const real = @max(ui.geometry.logical().w - s.sidebar_width, 1);
    try ui.leaf(sampleId(s), .{ .width = .px(width), .height = .px(height), .radius = t.radius, .fill = if (s.sample_frame) canvas.assess_grey else s.backdrop.color(t.workspace), .border = 1, .border_color = t.divider, .paint = try ui.paintWith(SamplePaint, .{
        .sample = &s.sample.?,
        .margin = s.margin * @min(width / real, 1),
        .frame = if (s.sample_frame) s.frame else 0,
        .stripes = s.stripes,
    }, paintSample) });
    try ui.leaf(.none, .{ .height = .px(12) });
    try ui.open(.none, .{ .width = .fill, .gap = 16 });
    for ([_]Str{ .settings_highlights, .settings_shadows }, [_]bool{ true, false }) |name, high| {
        try ui.open(.none, .{ .gap = 7, .align_y = .center });
        try ui.leaf(.none, .{ .width = .px(12), .height = .px(12), .paint = try ui.paintWith(MarkPaint, .{ .high = high, .stripes = s.stripes, .under = t.control }, paintMark) });
        try ui.text(.none, .{ .str = name }, .{ .size = t.small_size, .color = t.text_dim });
        ui.close();
    }
    ui.close();
    try ui.leaf(.none, .{ .height = .px(8) });
    _ = try widgets.toggle(ui, frameToggleId(s), &s.sample_frame, .{ .str = .settings_frame });
    try widgets.paragraph(ui, part(s, @src(), 0), .{ .str = .settings_sample_hint }, .{ .size = t.small_size, .color = t.text_dim }, .{ .top = 8 });
}

fn frameToggleId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn sampleId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

/// The sample photo's box, backdrop included (for tests).
pub fn sampleRect(ui: *const Ui, s: *const Shell) ?Rect {
    return ui.interaction(sampleId(s)).rect;
}

const SamplePaint = struct { sample: *const Sample, margin: f32, frame: f32, stripes: bool };

fn paintSample(v: *const SamplePaint, p: *Painter, a: Rect) Allocator.Error!void {
    const f = p.ui.geometry.scale.factor();
    const m = v.margin;
    const room_w = a.w - 2 * m;
    const room_h = a.h - 2 * m;
    const band = v.frame * @min(room_w, room_h);
    const aspect = @as(f32, @floatFromInt(v.sample.width)) / @as(f32, @floatFromInt(v.sample.height));
    const h = @min(room_h - 2 * band, (room_w - 2 * band) / aspect);
    const w: f32 = @round(h * aspect * f);
    const hh: f32 = @round(h * f);
    if (!(w >= 1 and hh >= 1)) return;
    const x = @round((a.x + (a.w - w / f) / 2) * f);
    const y = @round((a.y + (a.h - hh / f) / 2) * f);
    const b = @round(band * f);
    if (b > 0) try p.rect(.{ .x = (x - b) / f, .y = (y - b) / f, .w = (w + 2 * b) / f, .h = (hh + 2 * b) / f }, 0xffffffff, 0, 0);
    const pw: u32 = @intFromFloat(w);
    const ph: u32 = @intFromFloat(hh);
    const pixels = try p.ui.arena().alloc(u32, @as(usize, pw) * ph);
    v.sample.draw(pw, ph, v.stripes, pixels);
    try p.image(.{ .x = x / f, .y = y / f, .w = w / f, .h = hh / f }, pw, ph, pixels);
}

const MarkPaint = struct { high: bool, stripes: bool, under: u32 };

/// A mark as it lies on a photo: its colour, or its stripes.
fn paintMark(v: *const MarkPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const f = p.ui.geometry.scale.factor();
    const side: u32 = @intFromFloat(@max(@round(a.w * f), 1));
    const pixels = try p.ui.arena().alloc(u32, @as(usize, side) * side);
    const color = 0xff000000 | if (v.high) kernels.display.highlight_color else kernels.display.shadow_color;
    for (pixels, 0..) |*px, i| px.* = if (!v.stripes or kernels.ui.onStripe(@intCast(i % side), @intCast(i / side), v.high)) color else v.under;
    try p.image(a, side, side, pixels);
}
