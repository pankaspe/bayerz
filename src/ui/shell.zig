//! The window's shell: one bar drawn by the UI, no menu bar. Left to right: the logo (About),
//! the `Library` | `Darkroom` tabs, the dimmed context in the middle (the photo, the folder),
//! the gear and its menu, and the window's buttons `─ □ ✕` (none when the system draws its
//! own title bar). Where the bar holds nothing the window moves from it (`chrome` tells the
//! platform where). The settings, the shortcuts and About are sheets over the workspace.

const std = @import("std");
const Allocator = std.mem.Allocator;
const platform = @import("bz_platform");
const Ui = @import("Ui.zig");
const widgets = @import("widgets.zig");
const logo = @import("logo.zig");
const Id = Ui.Id;
const Label = Ui.Label;
const Rect = Ui.Rect;
const Point = Ui.Point;
const Painter = Ui.Painter;
const Str = @import("strings.zig").Str;

pub const Error = Ui.Error;

/// The bar's height, logical pixels.
pub const bar_height = 36;
/// A window button's width (Windows' own measure).
pub const button_width = 46;
/// Close's hover and press: the system's red, the only red in the interface.
pub const close_hover: u32 = 0xffc42b1c;
pub const close_press: u32 = 0xffa52313;

pub const Mode = enum(u1) { library, darkroom };

/// What the program does for the shell; the sheets it opens itself.
pub const Command = enum {
    quit,
    documentation,
    check_updates,
    minimize,
    toggle_maximize,
};

pub const SheetKind = enum { settings, shortcuts, about };

/// The shell's state, kept by the program.
pub const Shell = struct {
    mode: Mode = .library,
    /// A photo is open in the darkroom; without one its tab is dimmed.
    photo_open: bool = false,
    /// Dimmed in the middle of the bar.
    context: ?Label = null,
    /// Shown in About.
    version: []const u8 = "",
    sheet: ?SheetKind = null,
    /// Names every part of the shell.
    id: Id = .none,
};

fn part(s: *const Shell, src: std.builtin.SourceLocation, index: u64) Id {
    return Id.from(s.id, src, index);
}

fn logoId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn tabsId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn gearId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn menuId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn barId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn sheetId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

const WindowButton = enum(u2) { minimize, maximize, close };

fn buttonId(s: *const Shell, b: WindowButton) Id {
    return part(s, @src(), @backingInt(b));
}

/// The bar, at the top of a column filling the window. Returns what the program must do.
/// Also takes the shell's keys: Ctrl+Q, Ctrl+, and `?`.
pub fn bar(ui: *Ui, s: *Shell) Error!?Command {
    std.debug.assert(s.id != .none);
    const t = &ui.theme;
    var command: ?Command = null;
    const window = ui.window_state;

    try ui.open(barId(s), .{
        .width = .fill,
        .height = .px(bar_height),
        .fill = t.bar,
        .align_y = .center,
        .paint = try ui.paintWith(u32, t.divider, paintUnderline),
    });

    // The logo: who we are; a click tells more.
    const li = ui.interaction(logoId(s));
    if (li.clicks > 0) s.sheet = .about;
    try ui.leaf(logoId(s), .{
        .width = .px(bar_height + 4),
        .height = .fill,
        .hit = true,
        .fill = if (li.hovered) t.panel else 0,
        .paint = try ui.paintWith(u32, t.accent, paintLogo),
    });

    // The tabs.
    var tab: usize = @backingInt(s.mode);
    _ = try widgets.tabs(ui, tabsId(s), &.{ .{ .str = .mode_library }, .{ .str = .mode_darkroom } }, &tab, .{
        .height = bar_height,
        .dimmed = if (s.photo_open) 0 else 0b10,
    });
    s.mode = @fromBackingInt(@intCast(tab));

    // The context, where the window is dragged from.
    try ui.open(.none, .{ .width = .fill, .height = .fill, .align_x = .center, .align_y = .center, .padding = .xy(12, 0), .clip = true });
    if (s.context) |c| try ui.text(.none, c, .{ .size = t.small_size, .color = t.text_dim });
    ui.close();

    // The gear and its menu.
    const gi = ui.interaction(gearId(s));
    if (gi.clicks > 0) try widgets.openMenu(ui, menuId(s));
    try ui.leaf(gearId(s), .{
        .width = .px(bar_height + 4),
        .height = .fill,
        .hit = true,
        .fill = if (gi.held) t.control_press else if (gi.hovered) t.control_hover else 0,
        .paint = try ui.paintWith(u32, if (gi.hovered) t.text else t.text_dim, paintGear),
    });
    if (try widgets.menu(ui, menuId(s), .{
        .anchor = if (gi.rect) |r| .{ .rect = r } else .window,
        .at = .{ .end, .end },
        .pivot = .{ .end, .start },
        .offset = .{ .x = -4, .y = 2 },
    })) |opened| {
        var m = opened;
        defer m.end();
        if (try m.item(.{ .str = .menu_settings }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{","}) })) s.sheet = .settings;
        if (try m.item(.{ .str = .menu_shortcuts }, .{ .shortcut = .{ .str = .key_question } })) s.sheet = .shortcuts;
        if (try m.item(.{ .str = .menu_documentation }, .{})) command = .documentation;
        if (try m.item(.{ .str = .menu_check_updates }, .{})) command = .check_updates;
        if (try m.item(.{ .str = .menu_about }, .{})) s.sheet = .about;
        try m.separator();
        if (try m.item(.{ .str = .menu_quit }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"Q"}) })) command = .quit;
    }

    // The window's buttons, unless the system draws its own.
    if (!window.system_bar) {
        try ui.leaf(.none, .{ .width = .px(1), .height = .px(bar_height - 16), .fill = t.divider });
        inline for ([_]WindowButton{ .minimize, .maximize, .close }) |b| {
            const id = buttonId(s, b);
            const in = ui.interaction(id);
            if (in.clicks > 0) command = switch (b) {
                .minimize => .minimize,
                .maximize => .toggle_maximize,
                .close => .quit,
            };
            const red = b == .close and (in.hovered or in.held);
            try ui.leaf(id, .{
                .width = .px(button_width),
                .height = .fill,
                .hit = true,
                .fill = if (b == .close) (if (in.held) close_press else if (in.hovered) close_hover else 0) else if (in.held) t.control_press else if (in.hovered) t.control_hover else 0,
                .paint = try ui.paintWith(ButtonPaint, .{
                    .which = b,
                    .restore = window.maximized,
                    .color = if (red) 0xffffffff else if (window.activated) t.text else t.text_dim,
                }, paintButton),
            });
        }
    }
    ui.close();

    if (try keys(ui, s)) |c| command = c;
    return command;
}

/// Ctrl+Q, Ctrl+, and `?`, when no one took the key or the text.
fn keys(ui: *Ui, s: *Shell) Error!?Command {
    if (ui.peekKey()) |k| if (k.action == .press and k.mods.ctrl and !k.mods.alt) switch (k.key) {
        .q => {
            ui.consumeKey();
            return .quit;
        },
        .comma => {
            ui.consumeKey();
            s.sheet = .settings;
            ui.requestFrame();
        },
        else => {},
    };
    if (ui.peekText()) |typed| if (std.mem.eql(u8, typed, "?")) {
        ui.consumeText();
        s.sheet = .shortcuts;
        ui.requestFrame();
    };
    return null;
}

/// The open sheet, over the workspace under the bar. Call it after the workspace.
pub fn sheets(ui: *Ui, s: *Shell) Error!void {
    const kind = s.sheet orelse return;
    const l = ui.geometry.logical();
    const area: Rect = .{ .y = bar_height, .w = l.w, .h = @max(l.h - bar_height, 0) };
    const t = &ui.theme;
    var open = true;
    const title: Label = .{ .str = switch (kind) {
        .settings => .sheet_settings,
        .shortcuts => .sheet_shortcuts,
        .about => .sheet_about,
    } };
    const opened = try widgets.sheet(ui, sheetId(s), &open, title, .{ .area = area, .width = if (kind == .about) 400 else 520 });
    if (!open) s.sheet = null;
    const sh = opened orelse return;
    defer sh.end();
    const body: Ui.TextStyle = .{ .size = t.text_size, .color = t.text };
    const dim: Ui.TextStyle = .{ .size = t.text_size, .color = t.text_dim };
    switch (kind) {
        .settings => try ui.text(.none, .{ .str = .settings_soon }, dim),
        .shortcuts => {
            const rows = [_]struct { key: Label, str: Str }{
                .{ .key = try ui.format(.shortcut_ctrl, &.{","}), .str = .shortcut_settings },
                .{ .key = .{ .str = .key_question }, .str = .shortcut_shortcuts },
                .{ .key = try ui.format(.shortcut_ctrl, &.{"Q"}), .str = .shortcut_quit },
                .{ .key = .{ .str = .key_escape }, .str = .shortcut_close },
                .{ .key = .{ .str = .key_tab }, .str = .shortcut_focus },
            };
            for (rows) |r| {
                try ui.open(.none, .{ .width = .fill, .height = .px(t.row_height), .align_y = .center, .gap = 12 });
                try ui.textIn(.none, .{ .str = r.str }, body, .{ .width = .fill });
                try ui.textIn(.none, r.key, .{ .size = t.small_size, .color = t.text }, .{
                    .padding = .xy(8, 3),
                    .fill = t.control,
                    .radius = t.radius_sm,
                });
                ui.close();
            }
        },
        .about => {
            try ui.open(.none, .{ .width = .fill, .direction = .column, .align_x = .center, .gap = 6, .padding = .{ .bottom = 4 } });
            try ui.leaf(.none, .{ .width = .px(72), .height = .px(72), .paint = try ui.paintWith(u32, t.accent, paintLogoFull) });
            try ui.leaf(.none, .{ .height = .px(4) });
            try ui.text(.none, .{ .str = .app_name }, .{ .size = 18, .weight = .semibold, .color = t.text });
            try ui.text(.none, .{ .str = .about_tagline }, dim);
            if (s.version.len > 0) try ui.text(.none, try ui.format(.about_version, &.{s.version}), dim);
            try ui.leaf(.none, .{ .height = .px(6) });
            try ui.text(.none, .{ .str = .about_license }, .{ .size = t.small_size, .color = t.text_dim });
            ui.close();
        },
    }
}

/// Where the bar is, for `Platform.setChrome`: its box, the parts that are the UI's (logo,
/// tabs, gear, window buttons) as holes, the maximise button on its own. From the frame just
/// ended.
pub fn chrome(ui: *const Ui, s: *const Shell) platform.Chrome {
    var c: platform.Chrome = .{};
    const r = ui.interaction(barId(s)).rect orelse return c;
    c.bar = toPlatform(r);
    for ([_]Id{ logoId(s), tabsId(s), gearId(s), buttonId(s, .minimize), buttonId(s, .close) }) |id| {
        if (ui.interaction(id).rect) |h| c.addHole(toPlatform(h));
    }
    if (ui.interaction(buttonId(s, .maximize)).rect) |m| c.maximize = toPlatform(m);
    // An open popup or sheet covers the bar: a press there closes it, the window stays.
    if (ui.popups > 0) c.addHole(c.bar.?);
    return c;
}

/// The gear's box in the frame just ended (to script a click on it).
pub fn gearRect(ui: *const Ui, s: *const Shell) ?Rect {
    return ui.interaction(gearId(s)).rect;
}

fn toPlatform(r: Rect) platform.Platform.Rect {
    return .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
}

fn paintUnderline(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x, .y = a.y + a.h - 1, .w = a.w, .h = 1 }, color.*, 0, 0);
}

/// The logo in the bar, its small drawing at its own size, on whole pixels, in the middle of
/// its box.
fn paintLogo(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    const side: f32 = logo.small_px;
    try p.shape(&logo.small, @round(a.x + (a.w - side) / 2), @round(a.y + (a.h - side) / 2), side, color.*);
}

fn paintLogoFull(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    try p.shape(&logo.shape, a.x, a.y, @min(a.w, a.h), color.*);
}

/// A gear: a ring with eight teeth and a hole, drawn with lines.
fn paintGear(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    const ring: f32 = 4.5;
    const w: f32 = 1.5;
    // The ring as sixteen short lines.
    const n = 16;
    for (0..n) |i| {
        const a0 = std.math.tau * @as(f32, @floatFromInt(i)) / n;
        const a1 = std.math.tau * @as(f32, @floatFromInt(i + 1)) / n;
        try p.line(.{ .x = cx + ring * @cos(a0), .y = cy + ring * @sin(a0) }, .{ .x = cx + ring * @cos(a1), .y = cy + ring * @sin(a1) }, w, color.*);
    }
    for (0..8) |i| {
        const ang = std.math.tau * @as(f32, @floatFromInt(i)) / 8 + std.math.pi / 8.0;
        const c = @cos(ang);
        const sn = @sin(ang);
        try p.line(.{ .x = cx + (ring + 0.5) * c, .y = cy + (ring + 0.5) * sn }, .{ .x = cx + (ring + 2.5) * c, .y = cy + (ring + 2.5) * sn }, 2.2, color.*);
    }
}

const ButtonPaint = struct { which: WindowButton, restore: bool, color: u32 };

/// `─ □ ✕` in 10 pixels, one pixel lines (restore: two squares).
fn paintButton(v: *const ButtonPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const cx = @round(a.x + a.w / 2);
    const cy = @round(a.y + a.h / 2);
    const h: f32 = 5;
    const c = v.color;
    switch (v.which) {
        .minimize => try p.rect(.{ .x = cx - h, .y = cy, .w = 2 * h, .h = 1 }, c, 0, 0),
        .maximize => if (v.restore) {
            try p.rect(.{ .x = cx - h, .y = cy - h + 2, .w = 2 * h - 2, .h = 2 * h - 2 }, c, 1, 1);
            try p.rect(.{ .x = cx - h + 2, .y = cy - h, .w = 2 * h - 2, .h = 1 }, c, 0, 0);
            try p.rect(.{ .x = cx + h - 1, .y = cy - h, .w = 1, .h = 2 * h - 2 }, c, 0, 0);
        } else try p.rect(.{ .x = cx - h, .y = cy - h, .w = 2 * h, .h = 2 * h }, c, 1, 1),
        .close => try widgets.paintCross(&.{ .color = c, .size = 2 * h, .width = 1 }, p, a),
    }
}
