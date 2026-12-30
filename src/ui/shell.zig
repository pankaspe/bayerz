//! The window's shell, two low bars drawn by the UI, no menu bar. The title bar: the logo (a
//! click shows who we are beside it, another hides it), the dimmed context, the theme's
//! button (sun, half disc, moon: a click for the next), the gear and its menu, the window's buttons `─ □ ✕` (none when the system draws its own title bar); where it
//! holds nothing the window moves from it (`chrome` tells the platform where). The tab bar
//! under it: back and forward through the tabs seen, the Library (always first), then one
//! tab per photo and one for the settings (`settings.page`). The shortcuts and About are sheets over the workspace. The
//! shell keeps the theme, the bars and panels hidden by Tab,
//! the sidebar shown (Ctrl+B) and its width.

const std = @import("std");
const Allocator = std.mem.Allocator;
const platform = @import("bz_platform");
const Ui = @import("Ui.zig");
const widgets = @import("widgets.zig");
const canvas = @import("canvas.zig");
const scopes = @import("scopes.zig");
const logo = @import("logo.zig");
const icons = @import("icons.zig");
const tabs_mod = @import("tabs.zig");
const Id = Ui.Id;
const Label = Ui.Label;
const Rect = Ui.Rect;
const Point = Ui.Point;
const Painter = Ui.Painter;
const settings = @import("settings.zig");
const palette = @import("palette.zig");
const Sample = @import("sample.zig").Sample;
const strings = @import("strings.zig");
const Str = strings.Str;
const Theme = @import("theme.zig").Theme;

pub const Tabs = tabs_mod.Tabs;
pub const library = tabs_mod.library;
pub const Error = Ui.Error;

/// The title bar's height, logical pixels.
pub const title_height = 32;
/// The tab bar's.
pub const tab_height = 30;
/// Both: where the workspace starts.
pub const top_height = title_height + tab_height;
/// A window button's width (Windows' own measure).
pub const button_width = 46;
/// Close's hover and press: the system's red, the only red in the interface.
pub const close_hover: u32 = 0xffc42b1c;
pub const close_press: u32 = 0xffa52313;
/// A photo's tab: as wide as its name, within these.
pub const tab_min = 96;
pub const tab_max = 220;
/// The sidebar's width: within these, back to `sidebar_default` on a double click.
pub const sidebar_min = 240;
pub const sidebar_max = 560;
pub const sidebar_default = 320;
/// How long the name beside the logo takes to slide in or out.
pub const slide_ns = 160 * std.time.ns_per_ms;

/// What the program does for the shell; the sheets and the tabs' order it keeps itself.
pub const Command = union(enum) {
    quit,
    /// Ctrl+O or the gear menu's first item: the program shows the file dialog.
    open,
    documentation,
    check_updates,
    /// The program reads the report on the last crash, or on this session, and shows it.
    report,
    minimize,
    toggle_maximize,
    /// Ctrl+T or a double click on the tab bar's empty end: the program adds a tab.
    new_tab,
    /// This tab was closed (already gone from `tabs`): its photo can go.
    closed: u64,
    /// Ctrl+E or the gear menu: the program opens the export window for the photo shown, or
    /// for the Library's photos picked.
    export_photo,
    /// The exports' mark in the title bar clicked, or Ctrl+Shift+E: the program opens their
    /// panel under it (`exportRect`).
    export_queue,
};

/// The exports in the background, as the title bar shows them.
pub const Exporting = struct {
    /// Finished (written or failed) of `total`.
    done: u32,
    total: u32,
    failed: u32 = 0,
    /// Held by the person.
    held: bool = false,
    /// Waiting for the darkroom.
    waiting: bool = false,
};

pub const SheetKind = enum {
    shortcuts,
    about,
    licences,
    /// The program's own: it draws them.
    updates,
    report,
};

pub const Backend = enum { gpu, cpu };

/// A model of graphics card: its maker's number and its own (as `lspci -n` shows them).
pub const CardId = struct { vendor: u32, device: u32 };

/// A card of this machine that can develop.
pub const Card = struct { id: CardId, name: []const u8 };

/// What develops (Settings): the best card there is, none, or a card by name.
pub const Graphics = union(enum) { automatic, off, card: CardId };

/// Why the CPU develops.
pub const CpuWhy = enum {
    /// The settings turn the card off.
    off,
    /// The command line asked.
    asked,
    /// No card, or none that can.
    none,
    /// The card stopped while Bayerz ran.
    stopped,
    /// The card is in use, but not for this photo.
    too_large,

    pub fn tip(w: CpuWhy) Str {
        return switch (w) {
            .off => .tip_cpu_off,
            .asked => .tip_cpu_asked,
            .none => .tip_cpu_none,
            .stopped => .tip_cpu_stopped,
            .too_large => .tip_cpu_too_large,
        };
    }
};

/// The colour spaces a photo may be written in by default (Settings): `render --profile`'s
/// built-in words.
pub const ExportProfile = enum {
    srgb,
    display_p3,
    adobe_rgb,
    prophoto,
    rec2020,
    cmyk,

    pub fn name(p: ExportProfile) Str {
        return switch (p) {
            .srgb => .profile_srgb,
            .display_p3 => .profile_display_p3,
            .adobe_rgb => .profile_adobe_rgb,
            .prophoto => .profile_prophoto,
            .rec2020 => .profile_rec2020,
            .cmyk => .profile_cmyk,
        };
    }
};

/// The spaces round the photo Settings offers, logical pixels.
pub const margins = [_]f32{ 12, 24, 40 };
/// The assessment frame's widths Settings offers.
pub const frames = [_]f32{ 0.03, 0.06, 0.10 };
/// How large the interface is drawn, in percent of the screen's own scale.
pub const interface_sizes = [_]u32{ 90, 100, 110, 125, 150 };

/// Which side of the photo, and of the Library's grid, the sidebar is.
pub const Side = enum { right, left };

/// The Library's thumbnail widths, logical pixels.
pub const thumb_min = 96;
pub const thumb_max = 320;
pub const thumb_default = 172;

/// The darkroom filmstrip's picture height, logical pixels.
pub const strip_min = 40;
pub const strip_max = 200;
pub const strip_default = 54;

/// How the Library lays its photos out: cells of one size, rows of one height each (widths by
/// each photo's shape), or columns of one width.
pub const LibraryView = enum { grid, rows, columns };

/// The interface's language as Settings choose it: the system's, or one named.
pub const LanguageChoice = enum {
    automatic,
    english,
    italian,

    pub fn name(c: LanguageChoice) Str {
        return switch (c) {
            .automatic => .language_automatic,
            .english => .language_english,
            .italian => .language_italian,
        };
    }
};

/// A copy of the log saved where the person chooses, or its folder shown.
pub const LogAsk = enum { save, folder, report };

pub const LogSaid = enum {
    saved,
    failed,
    /// No log is kept (its folder cannot be written).
    none,
    /// The desktop has no dialog to choose a folder in.
    no_dialog,
    no_file_manager,

    pub fn text(s: LogSaid) Str {
        return switch (s) {
            .saved => .settings_log_saved,
            .failed => .settings_log_failed,
            .none => .settings_log_none,
            .no_dialog => .settings_log_no_dialog,
            .no_file_manager => .settings_log_no_manager,
        };
    }
};

/// The shell's state, kept by the program.
pub const Shell = struct {
    tabs: Tabs,
    /// Dimmed in the middle of the title bar (the folder).
    context: ?Label = null,
    /// Shown beside the logo and in About.
    version: []const u8 = "",
    backend: Backend = .gpu,
    /// The graphics card's name, in About.
    device: []const u8 = "",
    /// Why, while `backend` is the CPU.
    cpu_why: CpuWhy = .none,
    /// What develops from the next start (Settings), and what this start was asked.
    graphics: Graphics = .automatic,
    graphics_started: Graphics = .automatic,
    /// The cards to choose from (the program's); null: not looked for yet, `cards_ask` asks.
    cards: ?[]const Card = null,
    cards_ask: bool = false,
    sheet: ?SheetKind = null,
    /// A sheet of the program's own is open: Tab waits (the program sets it each frame).
    covered: bool = false,
    /// The commands' search (Ctrl+K).
    palette: palette.State = .{},
    /// The section the settings' tab shows.
    section: settings.Section = .look,
    /// The sample photo is shown in the assessment's frame.
    sample_frame: bool = false,
    /// The settings' sample photo, read when first shown.
    sample: ?Sample = null,
    /// Names every part of the shell.
    id: Id = .none,
    theme: Theme.Kind = .dark,
    /// Tab: every bar and panel hidden, the photo alone.
    hidden: bool = false,
    /// Ctrl+B. The program writes the sidebar (`showsSidebar`), its splitter sizing `sidebar_width`.
    sidebar: bool = true,
    sidebar_width: f32 = sidebar_default,
    /// Clipping marks on the photo as diagonal stripes (Settings).
    stripes: bool = false,
    /// The sidebar's modules open one at a time, the open one in focus (Settings).
    one_module: bool = true,
    /// The Library's thumbnails are the camera's previews, not Bayerz's own (Settings).
    camera_previews: bool = false,
    /// How wide the Library's thumbnails are, logical pixels (its bottom bar).
    thumb_size: f32 = thumb_default,
    /// How the Library lays its photos out, and whether it names them (its bottom bar).
    library_view: LibraryView = .rows,
    library_names: bool = true,
    /// The Library's filter bar shown.
    library_filters: bool = true,
    /// The darkroom's filmstrip shown (`F`, the arrow in the bar under the photo).
    filmstrip: bool = true,
    /// The navigator shown over a photo zoomed in (`N`, Settings).
    navigator: bool = true,
    /// How tall the filmstrip's pictures are, logical pixels (its top edge dragged).
    strip_size: f32 = strip_default,
    /// Things that move kept still: the Library's viewer opens without growing (Settings).
    reduce_motion: bool = false,
    /// One of `interface_sizes`.
    interface_size: u32 = 100,
    /// How close the sidebar's rows are, and the side it is on (Settings).
    density: Theme.Density = .normal,
    sidebar_side: Side = .right,
    /// The Library's Folders tab shows the pinned folders alone (its switch).
    pinned_only: bool = false,
    /// The log on this computer takes what the program does too, not errors alone (Settings).
    detailed_log: bool = false,
    /// What the settings asked of the log this frame (the program does it, and clears it).
    log_ask: ?LogAsk = null,
    /// The folder it is in.
    log_folder: []const u8 = "",
    /// What became of it, under its row; the copy's name, once saved.
    log_said: ?LogSaid = null,
    log_copy: [64]u8 = undefined,
    log_copy_len: usize = 0,
    /// The interface's language (Settings); automatic: `system_language`.
    language: LanguageChoice = .automatic,
    /// The language the environment asks for, read at start.
    system_language: strings.Language = .english,
    /// Air around the photo, logical pixels, and what lies behind it (Settings).
    margin: f32 = margins[1],
    backdrop: canvas.Backdrop = .grey,
    /// Colour assessment (every photo), and its white frame's width, a share of the canvas's
    /// shorter side (Settings).
    assess: bool = false,
    frame: f32 = frames[2],
    /// The scope atop the darkroom's sidebar.
    scope: scopes.Kind = .histogram,
    /// The space photos are written in unless an export says otherwise (Settings).
    export_profile: ExportProfile = .srgb,
    /// The exports in the background, while there are any (and a while after).
    exporting: ?Exporting = null,
    /// The Library has photos picked that Export would take.
    library_export: bool = false,
    /// What the Library shows can be searched (Ctrl+F).
    library_search: bool = true,

    pub fn init(gpa: Allocator) Shell {
        return .{ .tabs = .init(gpa) };
    }

    pub fn deinit(s: *Shell) void {
        if (s.sample) |*x| x.deinit(s.tabs.gpa);
        s.tabs.deinit();
    }

    /// The settings' tab opened, or shown again.
    pub fn openSettings(s: *Shell) Allocator.Error!void {
        try s.tabs.openSettings();
        s.sheet = null;
    }

    /// Whether the tab shown is the settings'.
    pub fn showsSettings(s: *const Shell) bool {
        return s.tabs.isSettings(s.tabs.active);
    }

    pub fn showsSidebar(s: *const Shell) bool {
        return s.sidebar and !s.hidden;
    }

    /// Where the workspace starts: under the bars, or at the top while they are hidden.
    pub fn top(s: *const Shell) f32 {
        return if (s.hidden) 0 else top_height;
    }

    /// The language the interface speaks now.
    pub fn languageNow(s: *const Shell) strings.Language {
        return switch (s.language) {
            .automatic => s.system_language,
            .english => .english,
            .italian => .italian,
        };
    }

    pub fn setTheme(s: *Shell, kind: Theme.Kind) void {
        s.theme = kind;
    }
};

fn part(s: *const Shell, src: std.builtin.SourceLocation, index: u64) Id {
    return Id.from(s.id, src, index);
}

fn logoId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn identityId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn gearId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn menuId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn exportId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn titleId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn tabBarId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn stripId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn emptyEndId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn sheetId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

const Nav = enum(u1) { back, forward };

fn navId(s: *const Shell, n: Nav) Id {
    return part(s, @src(), @backingInt(n));
}

/// A tab's box, by its key (the Library's is 0).
fn tabId(s: *const Shell, key: u64) Id {
    return part(s, @src(), key);
}

fn tabCloseId(s: *const Shell, key: u64) Id {
    return part(s, @src(), key);
}

const WindowButton = enum(u2) { minimize, maximize, close };

fn buttonId(s: *const Shell, b: WindowButton) Id {
    return part(s, @src(), @backingInt(b));
}

/// The name beside the logo: shown or not, and since when (it slides).
const Identity = struct { shown: bool = false, since: u64 = 0 };

/// The strip of photos' tabs: how far it is scrolled, and the tab it last kept in view.
const Strip = struct { offset: f32 = 0, kept: u64 = library };

/// Both bars, at the top of a column filling the window (none while hidden). Returns what
/// the program must do. Sets `ui.theme` from the shell's. Also takes the shell's keys (Ctrl+Q,
/// Ctrl+, `?`, the tabs' keys, Ctrl+B) unless something is being typed.
pub fn bar(ui: *Ui, s: *Shell) Error!?Command {
    std.debug.assert(s.id != .none);
    // What the commands' search chose in the last frame, before anything reads a key.
    const asked = try palette.run(ui, s);
    ui.theme = Theme.of(s.theme).spaced(s.density);
    var command: ?Command = null;
    if (!s.hidden) {
        if (try titleBar(ui, s)) |c| command = c;
        if (try tabBar(ui, s)) |c| command = c;
        // The gear's menu last, so that it floats over both bars.
        if (try gearMenu(ui, s)) |c| command = c;
    }
    if (try keys(ui, s)) |c| command = c;
    if (asked) |c| command = c;
    return command;
}

fn titleBar(ui: *Ui, s: *Shell) Error!?Command {
    const t = &ui.theme;
    var command: ?Command = null;
    const window = ui.window_state;

    try ui.open(titleId(s), .{
        .width = .fill,
        .height = .px(title_height),
        .fill = t.bar,
        .align_y = .center,
        .paint = try ui.paintWith(u32, t.divider, paintUnderline),
    });

    // The logo; a click shows our name, version and engine beside it, another hides them.
    const li = ui.interaction(logoId(s));
    const ident = try ui.state(Identity, logoId(s), .{});
    if (li.clicks > 0 and li.button == .left) ident.* = .{ .shown = !ident.shown, .since = ui.now };
    try ui.leaf(logoId(s), .{
        .width = .px(title_height + 8),
        .height = .fill,
        .hit = true,
        .fill = if (li.held) t.control_press else if (li.hovered) t.control_hover else 0,
        .paint = try ui.paintWith(u32, t.accent, paintLogo),
    });
    try identity(ui, s, ident);

    // The context, where the window is dragged from.
    try ui.open(.none, .{ .width = .fill, .height = .fill, .align_x = .center, .align_y = .center, .padding = .xy(12, 0), .clip = true });
    if (s.context) |c| try ui.text(.none, c, .{ .size = t.small_size, .color = t.text_dim });
    ui.close();

    if (s.exporting) |e| if (try exportMark(ui, s, e)) {
        command = .export_queue;
    };

    // The gear (its menu comes after the tab bar).
    const gi = ui.interaction(gearId(s));
    if (gi.clicks > 0) try widgets.openMenu(ui, menuId(s));
    try ui.leaf(gearId(s), .{
        .width = .px(title_height + 4),
        .height = .fill,
        .hit = true,
        .fill = if (gi.held) t.control_press else if (gi.hovered) t.control_hover else 0,
        .paint = try ui.paintWith(u32, if (gi.hovered) t.text else t.text_dim, paintGear),
    });
    try widgets.tooltip(ui, gearId(s), .{ .str = .tip_settings });

    // The window's buttons, unless the system draws its own.
    if (!window.system_bar) {
        try ui.leaf(.none, .{ .width = .px(1), .height = .px(title_height - 14), .fill = t.divider });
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
    return command;
}

/// The exports' mark: an arrow out of a tray, how far they are in words ("Exporting 12/40",
/// "Paused …", "Exported 40 · 2 failed") and as a line under them; true when clicked.
fn exportMark(ui: *Ui, s: *const Shell, e: Exporting) Error!bool {
    const t = &ui.theme;
    const id = exportId(s);
    const in = ui.interaction(id);
    const finished = e.done >= e.total;
    var buf: [2][16]u8 = undefined;
    const done = std.fmt.bufPrint(&buf[0], "{d}", .{@min(e.done, e.total)}) catch "";
    const total = std.fmt.bufPrint(&buf[1], "{d}", .{e.total}) catch "";
    const words = try ui.resolve(if (finished)
        try ui.format(.export_status_done, &.{try ui.print("{d}", .{e.total - @min(e.failed, e.total)})})
    else
        try ui.format(if (e.held) .export_status_held else if (e.waiting) .export_status_waiting else .export_status_running, &.{ done, total }));
    const line = if (e.failed > 0) try ui.print("{s} · {s}", .{ words, try ui.resolve(try ui.format(.export_status_failed, &.{try ui.print("{d}", .{e.failed})})) }) else words;
    const share: f32 = if (e.total == 0) 1 else @as(f32, @floatFromInt(@min(e.done, e.total))) / @as(f32, @floatFromInt(e.total));
    const color = if (in.hovered) t.text else t.text_dim;
    try ui.open(id, .{
        .height = .fill,
        .padding = .xy(10, 0),
        .gap = 6,
        .align_y = .center,
        .hit = true,
        .fill = if (in.held) t.control_press else if (in.hovered) t.control_hover else 0,
        .paint = try ui.paintWith(MarkPaint, .{ .share = share, .color = if (e.held or finished) t.text_dim else t.accent, .track = t.divider }, paintMarkLine),
    });
    try ui.leaf(.none, .{ .width = .px(14), .height = .px(14), .paint = try ui.paintWith(u32, color, paintExportIcon) });
    try ui.text(.none, .{ .data = line }, .{ .size = t.small_size, .color = color });
    ui.close();
    try widgets.tooltip(ui, id, try widgets.withKey(ui, .{ .str = .tip_export_status }, try ui.format(.shortcut_ctrl_shift, &.{"E"})));
    return in.clicks > 0 and in.button == .left;
}

const MarkPaint = struct { share: f32, color: u32, track: u32 };

/// A thin line at the bottom of the mark: the share done over the rest.
fn paintMarkLine(m: *const MarkPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const y = a.y + a.h - 3;
    const x = a.x + 8;
    const w = @max(a.w - 16, 0);
    try p.rect(.{ .x = x, .y = y, .w = w, .h = 2 }, m.track, 1, 0);
    if (m.share > 0) try p.rect(.{ .x = x, .y = y, .w = w * m.share, .h = 2 }, m.color, 1, 0);
}

/// An arrow up out of an open tray.
pub fn paintExportIcon(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    const c = color.*;
    const cx = a.x + a.w / 2;
    try p.line(.{ .x = cx, .y = a.y + 1.5 }, .{ .x = cx, .y = a.y + 9.5 }, 1.5, c);
    try p.line(.{ .x = cx - 3.5, .y = a.y + 5 }, .{ .x = cx, .y = a.y + 1.5 }, 1.5, c);
    try p.line(.{ .x = cx + 3.5, .y = a.y + 5 }, .{ .x = cx, .y = a.y + 1.5 }, 1.5, c);
    try p.line(.{ .x = a.x + 1.5, .y = a.y + 8 }, .{ .x = a.x + 1.5, .y = a.y + a.h - 1.5 }, 1.5, c);
    try p.line(.{ .x = a.x + 1.5, .y = a.y + a.h - 1.5 }, .{ .x = a.x + a.w - 1.5, .y = a.y + a.h - 1.5 }, 1.5, c);
    try p.line(.{ .x = a.x + a.w - 1.5, .y = a.y + a.h - 1.5 }, .{ .x = a.x + a.w - 1.5, .y = a.y + 8 }, 1.5, c);
}

/// "Bayerz 1.2.3 · GPU" beside the logo, sliding in from under it: its box grows from
/// nothing to the words' width (eased), the words cut by it.
fn identity(ui: *Ui, s: *const Shell, ident: *const Identity) Error!void {
    const t = &ui.theme;
    const elapsed = ui.now -| ident.since;
    const moving = ident.since != 0 and elapsed < slide_ns;
    if (!ident.shown and !moving) return;
    var k: f32 = if (moving) @as(f32, @floatFromInt(elapsed)) / slide_ns else 1;
    // Ease out: fast first, settling.
    k = 1 - (1 - k) * (1 - k) * (1 - k);
    if (!ident.shown) k = 1 - k;
    if (moving) ui.wakeAt(ui.now + 16 * std.time.ns_per_ms);

    const name: Ui.TextStyle = .{ .size = t.text_size, .weight = .semibold, .color = t.text };
    const detail_style: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    const detail = try ui.resolve(try ui.format(.identity_detail, &.{ s.version, ui.say(switch (s.backend) {
        .gpu => .backend_gpu,
        .cpu => .backend_cpu,
    }) }));
    const gap = 8;
    const full = ui.measure(ui.say(.app_name), name).x + gap + ui.measure(detail, detail_style).x + 4;
    try ui.open(identityId(s), .{ .width = .px(@round(full * k)), .height = .fill, .clip = true });
    try ui.open(.none, .{ .width = .px(full), .height = .fill, .align_y = .center, .gap = gap });
    try ui.text(.none, .{ .str = .app_name }, name);
    try ui.text(.none, .{ .data = detail }, detail_style);
    ui.close();
    ui.close();
}

fn gearMenu(ui: *Ui, s: *Shell) Error!?Command {
    var command: ?Command = null;
    const gi = ui.interaction(gearId(s));
    if (try widgets.menu(ui, menuId(s), .{
        .anchor = if (gi.rect) |r| .{ .rect = r } else .window,
        .at = .{ .end, .end },
        .pivot = .{ .end, .start },
        .offset = .{ .x = -4, .y = 2 },
    })) |opened| {
        var m = opened;
        defer m.end();
        if (try m.item(.{ .str = .menu_open }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"O"}) })) command = .open;
        const can_export = if (s.tabs.active == library) s.library_export else s.context != null and !s.showsSettings();
        if (try m.item(.{ .str = .menu_export }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"E"}), .enabled = can_export })) command = .export_photo;
        try m.separator();
        if (try m.item(.{ .str = .menu_settings }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{","}) })) try s.openSettings();
        if (try m.item(.{ .str = .menu_commands }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"K"}) })) s.palette.show();
        if (try m.item(.{ .str = .menu_shortcuts }, .{ .shortcut = .{ .str = .key_question } })) s.sheet = .shortcuts;
        if (try m.item(.{ .str = .menu_documentation }, .{})) command = .documentation;
        if (try m.item(.{ .str = .menu_check_updates }, .{})) command = .check_updates;
        if (try m.item(.{ .str = .menu_report }, .{})) command = .report;
        if (try m.item(.{ .str = .menu_about }, .{})) s.sheet = .about;
        try m.separator();
        if (try m.item(.{ .str = .menu_quit }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"Q"}) })) command = .quit;
    }
    return command;
}

/// The width of a photo's tab: its name, the space round it, the busy mark while its photo
/// is read, and the close button.
fn tabWidth(ui: *const Ui, tab: tabs_mod.Tab) f32 {
    const busy: f32 = if (tab.busy) busy_px + 6 else if (tab.kind == .settings) icons.gear_px + 6 else 0;
    const mark: f32 = if (tab.mark.short_len > 0) ui.measure(tab.mark.short(), .{ .size = ui.theme.small_size, .weight = if (tab.mark.computed) .semibold else .regular }).x + 2 * widgets.tag_pad + 6 else 0;
    const w = ui.measure(tabName(ui, tab), .{ .size = ui.theme.text_size }).x + 12 + busy + mark + 6 + 18 + 6;
    return std.math.clamp(@ceil(w), tab_min, tab_max);
}

/// The busy mark's side in a tab.
const busy_px = 12;

fn tabName(ui: *const Ui, tab: tabs_mod.Tab) []const u8 {
    if (tab.kind == .settings) return ui.say(.sheet_settings);
    return tab.name orelse ui.say(.tab_new);
}

fn tabBar(ui: *Ui, s: *Shell) Error!?Command {
    const t = &ui.theme;
    var command: ?Command = null;
    const tabs = &s.tabs;

    // What was done in the last frame's boxes, before they are written again.
    for ([_]Nav{ .back, .forward }) |n| {
        const in = ui.interaction(navId(s, n));
        if (in.clicks > 0 and in.button == .left) _ = switch (n) {
            .back => tabs.goBack(),
            .forward => tabs.goForward(),
        };
    }
    const lib = ui.interaction(tabId(s, library));
    if (lib.pressed and lib.button == .left) tabs.activate(library);
    var i: usize = 0;
    while (i < tabs.items.items.len) {
        const key = tabs.items.items[i].key;
        const in = ui.interaction(tabId(s, key));
        const x = ui.interaction(tabCloseId(s, key));
        const by_button = x.clicks > 0 and x.button == .left;
        const by_middle = (in.clicks > 0 or x.clicks > 0) and (in.button == .middle or x.button == .middle);
        if (by_button or by_middle) {
            _ = tabs.close(key);
            command = .{ .closed = key };
            ui.requestFrame();
            continue;
        }
        if (in.pressed and in.button == .left) tabs.activate(key);
        i += 1;
    }
    const end = ui.interaction(emptyEndId(s));
    if (end.clicks == 2 and end.button == .left) command = .new_tab;

    try ui.open(tabBarId(s), .{
        .width = .fill,
        .height = .px(tab_height),
        .fill = t.bar,
        .paint = try ui.paintWith(u32, t.divider, paintUnderline),
    });

    // Back and forward.
    for ([_]Nav{ .back, .forward }) |n| {
        const id = navId(s, n);
        const in = ui.interaction(id);
        const can = switch (n) {
            .back => tabs.canGoBack(),
            .forward => tabs.canGoForward(),
        };
        try ui.leaf(id, .{
            .width = .px(28),
            .height = .fill,
            .hit = can,
            .fill = if (can and in.held) t.control_press else if (can and in.hovered) t.control_hover else 0,
            .paint = try ui.paintWith(ChevronPaint, .{
                .left = n == .back,
                .color = if (!can) t.text_off else if (in.hovered) t.text else t.text_dim,
            }, paintChevron),
        });
    }
    try ui.leaf(.none, .{ .width = .px(4) });

    // The Library: its icon, in the accent as the one tab that never closes; its name too when
    // it is the tab shown.
    const lib_on = tabs.active == library;
    try ui.open(tabId(s, library), .{
        .height = .fill,
        .padding = .xy(14, 0),
        .gap = 8,
        .align_y = .center,
        .hit = true,
        .fill = if (lib_on) t.workspace else if (lib.hovered) t.panel else t.bar,
        .paint = try ui.paintWith(TabPaint, .{ .chosen = lib_on, .accent = t.accent, .divider = t.divider, .first = true }, paintTab),
    });
    try ui.leaf(.none, .{
        .width = .px(12),
        .height = .px(12),
        .paint = try ui.paintWith(u32, if (lib.hovered) t.accent_hover else t.accent, paintLibrary),
    });
    if (lib_on) try ui.text(.none, .{ .str = .mode_library }, .{ .size = t.text_size, .color = t.text });
    ui.close();

    // The photos' tabs, scrolled sideways when they do not fit.
    const strip_in = ui.interaction(stripId(s));
    const st = try ui.state(Strip, stripId(s), .{});
    var content: f32 = 0;
    var active_x: ?[2]f32 = null;
    for (tabs.items.items) |tab| {
        const w = tabWidth(ui, tab);
        if (tab.key == tabs.active) active_x = .{ content, content + w };
        content += w;
    }
    const view = if (strip_in.rect) |r| r.w else 0;
    const most = @max(content - view, 0);
    const by = strip_in.travel();
    var offset = st.offset + by.y + by.x;
    if (by.x + by.y != 0 and (offset <= 0 or offset >= most)) ui.endCoast(stripId(s));
    // A tab just made active is brought into view.
    if (tabs.active != st.kept) if (active_x) |ax| {
        if (ax[0] < offset) offset = ax[0];
        if (ax[1] > offset + view and view > 0) offset = ax[1] - view;
    };
    // Not measured yet (the first frame, or the bars just shown): kept for the next frame.
    if (strip_in.rect == null) {
        if (tabs.active != st.kept) ui.requestFrame();
    } else st.kept = tabs.active;
    offset = std.math.clamp(offset, 0, most);
    if (offset != st.offset) ui.requestFrame();
    st.offset = offset;

    try ui.open(stripId(s), .{ .width = .fill, .height = .fill, .clip = true, .scroll = .{ .x = offset }, .scrollable = true });
    for (tabs.items.items) |tab| try photoTab(ui, s, tab);
    // The empty end: a double click there opens a tab.
    try ui.leaf(emptyEndId(s), .{ .width = .fill, .height = .fill, .hit = true });
    if (offset > 0) try fade(ui, .start);
    if (offset < most) try fade(ui, .end);
    ui.close();

    ui.close();
    return command;
}

fn photoTab(ui: *Ui, s: *const Shell, tab: tabs_mod.Tab) Error!void {
    const t = &ui.theme;
    const id = tabId(s, tab.key);
    const close_id = tabCloseId(s, tab.key);
    const in = ui.interaction(id);
    const x = ui.interaction(close_id);
    const chosen = tab.key == s.tabs.active;
    const name = tabName(ui, tab);
    try ui.open(id, .{
        .width = .px(tabWidth(ui, tab)),
        .height = .fill,
        .padding = .{ .left = 12, .right = 6 },
        .gap = 6,
        .align_y = .center,
        .hit = true,
        .clip = true,
        .fill = if (chosen) t.workspace else if (in.hovered or x.hovered) t.panel else t.bar,
        .paint = try ui.paintWith(TabPaint, .{ .chosen = chosen, .accent = t.accent, .divider = t.divider, .first = false }, paintTab),
    });
    if (tab.busy) try widgets.busy(ui, busy_px);
    if (tab.kind == .settings) try ui.leaf(.none, .{ .width = .px(icons.gear_px), .height = .px(icons.gear_px), .paint = try ui.paintWith(u32, if (chosen or in.hovered or x.hovered) t.text else t.text_dim, paintGear) });
    if (tab.mark.short_len > 0) {
        try widgets.tag(ui, .{ .data = tab.mark.short() }, .{ .computed = tab.mark.computed, .dim = !chosen });
    }
    try ui.textIn(.none, .{ .data = name }, .{
        .size = t.text_size,
        .color = if (chosen or in.hovered or x.hovered) t.text else t.text_dim,
    }, .{ .width = .fill, .clip = true });
    const shown = chosen or in.hovered or x.hovered;
    try ui.leaf(close_id, .{
        .width = .px(18),
        .height = .px(18),
        .hit = true,
        .radius = t.radius_sm,
        .fill = if (x.held) t.control_press else if (x.hovered) t.control_hover else 0,
        .paint = if (shown) try ui.paintWith(widgets.CrossPaint, .{ .color = if (x.hovered) t.text else t.text_dim, .size = 8, .width = 1 }, widgets.paintCross) else null,
    });
    ui.close();
    if (tab.busy) {
        try widgets.tooltip(ui, id, try ui.format(.opening, &.{name}));
    } else if (tab.mark.long_len > 0) try widgets.tooltip(ui, id, try ui.format(.tip_tab_mode, &.{ name, tab.mark.long() }));
}

/// The strip's edge fading into the bar, over the tabs cut there.
fn fade(ui: *Ui, side: Ui.Align) Error!void {
    try ui.leaf(.none, .{
        .width = .px(24),
        .height = .px(tab_height - 1),
        .float = .{ .anchor = .parent, .at = .{ side, .start }, .pivot = .{ side, .start } },
        .paint = try ui.paintWith(FadePaint, .{ .color = ui.theme.bar, .from_left = side == .start }, paintFade),
    });
}

/// The shell's keys, when no one took the key or the text and nothing is being typed: Ctrl+Q,
/// Ctrl+O, Ctrl+E, Ctrl+Shift+E, Ctrl+, and `?`; Ctrl+T, Ctrl+W, Ctrl+Tab and Ctrl+Shift+Tab, Ctrl+1…9 (1 the Library, 9
/// the last), Alt+← and Alt+→ through the tabs seen; Ctrl+B the sidebar.
fn keys(ui: *Ui, s: *Shell) Error!?Command {
    const tabs = &s.tabs;
    if (ui.typing()) return null;
    if (ui.peekKey()) |k| if (k.action != .release) {
        const m = k.mods;
        var command: ?Command = null;
        var used = true;
        if (m.ctrl and !m.alt) switch (k.key) {
            .q => command = .quit,
            .o => command = .open,
            .e => if (!m.shift) {
                command = .export_photo;
            } else if (s.exporting != null) {
                command = .export_queue;
            } else {
                used = false;
            },
            .comma => try s.openSettings(),
            .t => command = .new_tab,
            .w => {
                const key = tabs.active;
                if (tabs.close(key)) command = .{ .closed = key };
            },
            .tab => tabs.cycle(if (m.shift) -1 else 1),
            .@"1", .@"2", .@"3", .@"4", .@"5", .@"6", .@"7", .@"8" => {
                const n = @backingInt(k.key) - @backingInt(platform.Key.@"1");
                if (tabs.keyAt(n)) |key| tabs.activate(key);
            },
            .@"9" => tabs.activate(tabs.keyAt(tabs.count() - 1).?),
            .b => s.sidebar = !s.sidebar,
            else => used = false,
        } else if (m.alt and !m.ctrl and !m.shift) switch (k.key) {
            .left => _ = tabs.goBack(),
            .right => _ = tabs.goForward(),
            else => used = false,
        } else used = false;
        if (used) {
            ui.consumeKey();
            ui.requestFrame();
            return command;
        }
    };
    if (ui.peekText()) |typed| if (std.mem.eql(u8, typed, "?")) {
        ui.consumeText();
        s.sheet = .shortcuts;
        ui.requestFrame();
    };
    return null;
}

/// The open sheet, over the workspace under the bars. Call it after the workspace: Tab left
/// by the controls (nothing typed, no menu or sheet open) hides or shows every bar and panel.
pub fn sheets(ui: *Ui, s: *Shell) Error!void {
    if (s.sheet == null and !s.covered and ui.popups == 0 and !ui.typing()) if (ui.peekKey()) |k| {
        const m = k.mods;
        if (k.key == .tab and !m.ctrl and !m.alt and !m.shift and !m.super) {
            ui.consumeKey();
            if (k.action == .press) {
                s.hidden = !s.hidden;
                ui.requestFrame();
            }
        }
    };
    const kind = s.sheet orelse return;
    if (kind == .updates or kind == .report) return;
    const l = ui.geometry.logical();
    const area: Rect = .{ .y = s.top(), .w = l.w, .h = @max(l.h - s.top(), 0) };
    const t = &ui.theme;
    var open = true;
    const title: Label = .{ .str = switch (kind) {
        .shortcuts => .sheet_shortcuts,
        .about => .sheet_about,
        .licences => .sheet_licences,
        .updates, .report => unreachable,
    } };
    const opened = try widgets.sheet(ui, sheetId(s), &open, title, .{ .area = area, .width = switch (kind) {
        .about => 400,
        .licences => 560,
        .shortcuts => 760,
        .updates, .report => unreachable,
    } });
    if (!open) s.sheet = null;
    const sh = opened orelse return;
    // After `end`, which may close it on Escape.
    defer if (!open) {
        s.sheet = null;
    };
    defer sh.end();
    const dim: Ui.TextStyle = .{ .size = t.text_size, .color = t.text_dim };
    switch (kind) {
        .shortcuts => try shortcuts(ui, s, area.h),
        .about => {
            try ui.open(.none, .{ .width = .fill, .direction = .column, .align_x = .center, .gap = 6, .padding = .{ .bottom = 4 } });
            try ui.leaf(.none, .{ .width = .px(72), .height = .px(72), .paint = try ui.paintWith(u32, t.accent, paintLogoFull) });
            try ui.leaf(.none, .{ .height = .px(4) });
            try ui.text(.none, .{ .str = .app_name }, .{ .size = 18, .weight = .semibold, .color = t.text });
            try ui.text(.none, .{ .str = .about_tagline }, dim);
            if (s.version.len > 0) try ui.text(.none, try ui.format(.about_version, &.{s.version}), dim);
            switch (s.backend) {
                .gpu => if (s.device.len > 0) try ui.text(.none, try ui.format(.about_graphics, &.{s.device}), dim),
                .cpu => try ui.text(.none, .{ .str = .about_cpu }, dim),
            }
            try ui.leaf(.none, .{ .height = .px(6) });
            try ui.text(.none, .{ .str = .about_license }, .{ .size = t.small_size, .color = t.text_dim });
            try ui.leaf(.none, .{ .height = .px(2) });
            if (try widgets.button(ui, licencesId(s), .{ .str = .about_licences }, .{})) {
                s.sheet = .licences;
                ui.requestFrame();
            }
            ui.close();
        },
        .licences => try licences(ui, s, area.h),
        .updates, .report => unreachable,
    }
}

fn licencesId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn licencesScrollId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

fn shortcutsScrollId(s: *const Shell) Id {
    return part(s, @src(), 0);
}

/// The shortcuts' list, what the sheet shows of it.
pub fn shortcutsRect(ui: *const Ui, s: *const Shell) ?Rect {
    return ui.interaction(shortcutsScrollId(s)).rect;
}

/// Bayerz's licence in two lines, then the font's licence as it travels with the font, line
/// by line (only the lines in view are written).
fn licences(ui: *Ui, s: *Shell, area_h: f32) Error!void {
    const t = &ui.theme;
    const dim: Ui.TextStyle = .{ .size = t.text_size, .color = t.text_dim };
    try ui.open(.none, .{ .direction = .column, .gap = 2 });
    try ui.text(.none, .{ .str = .licences_bayerz }, dim);
    try ui.text(.none, .{ .str = .licences_bayerz_text }, dim);
    ui.close();
    try ui.text(.none, .{ .str = .licences_font }, .{ .size = t.text_size, .color = t.text });
    const style: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    const row = @ceil(t.small_size * 1.5);
    // The sheet sits 48 below the bars' edge; its title, words and margins take about 200.
    const height = std.math.clamp(area_h - 48 - 200, 120, 520);
    const sc = try widgets.scroll(ui, licencesScrollId(s), .{ .height = .px(height) });
    const r = sc.rows(licence_lines.len, row);
    if (r.before > 0) try ui.leaf(.none, .{ .height = .px(r.before) });
    for (licence_lines[r.first..r.end]) |line| try ui.textIn(.none, .{ .data = line }, style, .{ .height = .px(row) });
    if (r.after > 0) try ui.leaf(.none, .{ .height = .px(r.after) });
    try sc.end();
}

/// The OFL's text cut into lines once, at compile time.
const licence_lines = blk: {
    @setEvalBranchQuota(100_000);
    const text = @import("bz_font").plex.licence;
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |_| count += 1;
    var lines: [count][]const u8 = undefined;
    it = std.mem.splitScalar(u8, text, '\n');
    var i: usize = 0;
    while (it.next()) |line| : (i += 1) lines[i] = std.mem.trimEnd(u8, line, " \r");
    const out = lines;
    break :blk &out;
};

pub fn themeName(kind: Theme.Kind) Str {
    return switch (kind) {
        .light => .theme_light,
        .medium => .theme_medium,
        .dark => .theme_dark,
    };
}

/// A key of the shortcuts sheet: alone, or inside a modifier pattern such as "Ctrl+{0}".
pub const SheetKey = struct {
    with: ?Str = null,
    key: union(enum) { str: Str, data: []const u8 },
};
/// Where a key does what its row says.
pub const Place = enum { library, viewer, photo, other };
pub const Places = std.enums.EnumSet(Place);
const in_library: Places = .initOne(.library);
const in_viewer: Places = .initOne(.viewer);
const in_photo: Places = .initOne(.photo);
const in_photos: Places = .initMany(&.{ .library, .viewer });

/// A key pressed with its modifiers.
pub const Chord = struct { key: platform.Key, mods: platform.Modifiers = .{} };

pub const SheetRow = struct {
    key: SheetKey,
    str: Str,
    /// The press the row stands for; null for what is not one press (a range of keys, a move
    /// among the controls): the commands' search leaves it out.
    press: ?Chord = null,
    in: Places = .full,
    need: palette.Need = .nothing,
    /// Its name in the commands' search, where `str` explains more than it names.
    name: ?Str = null,
};
pub const SheetGroup = struct { heading: Str, rows: []const SheetRow };

fn alone(k: []const u8) SheetKey {
    return .{ .key = .{ .data = k } };
}
fn named(k: Str) SheetKey {
    return .{ .key = .{ .str = k } };
}
fn ctrl(k: []const u8) SheetKey {
    return .{ .with = .shortcut_ctrl, .key = .{ .data = k } };
}
fn ctrlShift(k: []const u8) SheetKey {
    return .{ .with = .shortcut_ctrl_shift, .key = .{ .data = k } };
}

/// Every key, as `?` shows them: the window, its tabs and the Library in the first column, the
/// controls and the photo in the second. The wiki's shortcuts page is checked against it.
pub const sheet = [_]SheetGroup{
    .{ .heading = .group_window, .rows = &.{
        .{ .key = ctrl("O"), .str = .shortcut_open, .press = .{ .key = .o, .mods = .{ .ctrl = true } } },
        .{ .key = ctrl("T"), .str = .shortcut_new_tab, .press = .{ .key = .t, .mods = .{ .ctrl = true } } },
        .{ .key = ctrl("W"), .str = .shortcut_close_tab, .press = .{ .key = .w, .mods = .{ .ctrl = true } }, .need = .closable },
        .{ .key = .{ .with = .shortcut_ctrl, .key = .{ .str = .key_tab } }, .str = .shortcut_next_tab, .press = .{ .key = .tab, .mods = .{ .ctrl = true } }, .need = .tabs },
        .{ .key = .{ .with = .shortcut_ctrl_shift, .key = .{ .str = .key_tab } }, .str = .shortcut_previous_tab, .press = .{ .key = .tab, .mods = .{ .ctrl = true, .shift = true } }, .need = .tabs },
        .{ .key = .{ .with = .shortcut_ctrl, .key = .{ .str = .key_digits } }, .str = .shortcut_tab_n },
        .{ .key = .{ .with = .shortcut_alt, .key = .{ .str = .key_left } }, .str = .shortcut_back, .press = .{ .key = .left, .mods = .{ .alt = true } }, .need = .back },
        .{ .key = .{ .with = .shortcut_alt, .key = .{ .str = .key_right } }, .str = .shortcut_forward, .press = .{ .key = .right, .mods = .{ .alt = true } }, .need = .forward },
        .{ .key = ctrl(","), .str = .shortcut_settings, .press = .{ .key = .comma, .mods = .{ .ctrl = true } } },
        .{ .key = ctrl("K"), .str = .shortcut_commands },
        .{ .key = named(.key_question), .str = .shortcut_shortcuts },
        .{ .key = ctrl("Q"), .str = .shortcut_quit, .press = .{ .key = .q, .mods = .{ .ctrl = true } } },
    } },
    .{ .heading = .group_controls, .rows = &.{
        .{ .key = named(.key_tab), .str = .shortcut_hide_panels, .press = .{ .key = .tab }, .need = .not_comparing, .name = .command_hide_panels },
        .{ .key = ctrl("B"), .str = .shortcut_sidebar, .press = .{ .key = .b, .mods = .{ .ctrl = true } }, .in = in_photo },
        .{ .key = ctrl("G"), .str = .shortcut_group, .press = .{ .key = .g, .mods = .{ .ctrl = true } }, .in = in_photo, .need = .layer, .name = .command_group },
        .{ .key = alone("F2"), .str = .shortcut_rename, .press = .{ .key = .f2 }, .in = in_photo, .need = .named_layer },
        .{ .key = named(.key_up_down), .str = .shortcut_focus },
        .{ .key = named(.key_left_right), .str = .shortcut_change },
        .{ .key = named(.key_enter), .str = .shortcut_type },
        .{ .key = named(.key_tab), .str = .shortcut_next_field },
        .{ .key = named(.key_escape), .str = .shortcut_close },
    } },
    .{ .heading = .group_photo, .rows = &.{
        .{ .key = alone("Z"), .str = .shortcut_fit_or_100, .press = .{ .key = .z }, .in = in_photo },
        .{ .key = ctrl("0"), .str = .shortcut_fit, .press = .{ .key = .@"0", .mods = .{ .ctrl = true } }, .in = in_photo },
        .{ .key = ctrl("="), .str = .shortcut_zoom_in, .press = .{ .key = .equal, .mods = .{ .ctrl = true } }, .in = in_photo },
        .{ .key = ctrl("-"), .str = .shortcut_zoom_out, .press = .{ .key = .minus, .mods = .{ .ctrl = true } }, .in = in_photo },
        .{ .key = alone("J"), .str = .shortcut_highlights, .press = .{ .key = .j }, .in = in_photo },
        .{ .key = .{ .with = .shortcut_shift, .key = .{ .data = "J" } }, .str = .shortcut_shadows, .press = .{ .key = .j, .mods = .{ .shift = true } }, .in = in_photo },
        .{ .key = named(.key_backslash), .str = .shortcut_before, .press = .{ .key = .backslash }, .in = in_photo },
        .{ .key = alone("Y"), .str = .shortcut_compare, .press = .{ .key = .y }, .in = in_photo, .name = .command_compare },
        .{ .key = .{ .with = .shortcut_shift, .key = .{ .data = "Y" } }, .str = .shortcut_compare_back, .press = .{ .key = .y, .mods = .{ .shift = true } }, .in = in_photo, .name = .command_compare_back },
        .{ .key = alone("A"), .str = .shortcut_assess, .press = .{ .key = .a }, .in = in_photo },
        .{ .key = alone("F"), .str = .shortcut_filmstrip, .press = .{ .key = .f }, .in = in_photo, .name = .command_filmstrip },
        .{ .key = .{ .with = .shortcut_ctrl, .key = .{ .str = .key_up_down } }, .str = .shortcut_strip_size },
        .{ .key = alone("N"), .str = .shortcut_navigator, .press = .{ .key = .n }, .in = in_photo, .name = .command_navigator },
        .{ .key = named(.key_left_right), .str = .shortcut_photo_step },
        .{ .key = alone("M"), .str = .shortcut_mask, .press = .{ .key = .m }, .in = in_photo, .need = .mask, .name = .command_mask },
        .{ .key = alone("C"), .str = .shortcut_crop, .press = .{ .key = .c }, .in = in_photo },
        .{ .key = alone("R"), .str = .shortcut_straighten, .press = .{ .key = .r }, .in = in_photo, .name = .command_straighten },
        .{ .key = alone("G"), .str = .shortcut_graduated, .press = .{ .key = .g }, .in = in_photo, .need = .no_panel, .name = .command_graduated },
        .{ .key = .{ .with = .shortcut_shift, .key = .{ .data = "G" } }, .str = .shortcut_graduated_new, .press = .{ .key = .g, .mods = .{ .shift = true } }, .in = in_photo },
        .{ .key = alone("V"), .str = .shortcut_vignette, .press = .{ .key = .v }, .in = in_photo },
        .{ .key = .{ .with = .shortcut_shift, .key = .{ .data = "V" } }, .str = .shortcut_vignette_new, .press = .{ .key = .v, .mods = .{ .shift = true } }, .in = in_photo },
        .{ .key = alone("Q"), .str = .shortcut_retouch, .press = .{ .key = .q }, .in = in_photo, .name = .command_retouch },
        .{ .key = alone("E"), .str = .shortcut_shape_ellipse, .press = .{ .key = .e }, .in = in_photo, .need = .panel, .name = .tip_tool_shape_ellipse },
        .{ .key = alone("P"), .str = .shortcut_shape_path, .press = .{ .key = .p }, .in = in_photo, .need = .panel, .name = .command_shape_path },
        .{ .key = named(.key_delete), .str = .shortcut_shape_remove },
        .{ .key = alone("Esc"), .str = .shortcut_panel_close },
        .{ .key = ctrl("Z"), .str = .shortcut_undo, .press = .{ .key = .z, .mods = .{ .ctrl = true } }, .in = in_photo },
        .{ .key = ctrlShift("Z"), .str = .shortcut_redo, .press = .{ .key = .z, .mods = .{ .ctrl = true, .shift = true } }, .in = in_photo },
        .{ .key = ctrlShift("C"), .str = .shortcut_copy_edit, .press = .{ .key = .c, .mods = .{ .ctrl = true, .shift = true } }, .in = in_photo },
        .{ .key = ctrlShift("V"), .str = .shortcut_paste_edit, .press = .{ .key = .v, .mods = .{ .ctrl = true, .shift = true } }, .in = in_photo, .need = .copied },
        .{ .key = ctrl("E"), .str = .shortcut_export, .press = .{ .key = .e, .mods = .{ .ctrl = true } }, .in = in_photo },
    } },
    .{ .heading = .group_library, .rows = &.{
        .{ .key = named(.key_arrows), .str = .shortcut_choose },
        .{ .key = named(.key_home_end), .str = .shortcut_first_last },
        .{ .key = .{ .with = .shortcut_shift, .key = .{ .str = .key_arrows } }, .str = .shortcut_pick_range },
        .{ .key = .{ .with = .shortcut_ctrl, .key = .{ .str = .key_space } }, .str = .shortcut_pick_one },
        .{ .key = ctrl("F"), .str = .shortcut_search, .press = .{ .key = .f, .mods = .{ .ctrl = true } }, .in = in_library, .need = .searchable },
        .{ .key = ctrl("A"), .str = .shortcut_pick_all, .press = .{ .key = .a, .mods = .{ .ctrl = true } }, .in = in_library },
        .{ .key = alone("Esc"), .str = .shortcut_pick_none, .press = .{ .key = .escape }, .in = in_library, .need = .picked },
        .{ .key = named(.key_space), .str = .shortcut_view, .press = .{ .key = .space }, .in = in_library, .need = .one, .name = .command_view },
        .{ .key = named(.key_space), .str = .shortcut_compare_picked, .press = .{ .key = .space }, .in = in_library, .need = .several, .name = .command_compare_picked },
        .{ .key = alone("I"), .str = .shortcut_viewer_info, .press = .{ .key = .i }, .in = in_viewer, .name = .command_viewer_info },
        .{ .key = alone("Z"), .str = .shortcut_viewer_zoom, .press = .{ .key = .z }, .in = in_viewer },
        .{ .key = named(.key_enter), .str = .shortcut_open_chosen, .press = .{ .key = .enter }, .in = in_photos, .need = .chosen, .name = .command_open_chosen },
        .{ .key = named(.key_backspace), .str = .shortcut_up_folder, .press = .{ .key = .backspace }, .in = in_library, .need = .parent },
        .{ .key = alone("Ctrl+=  Ctrl+-"), .str = .shortcut_thumb_size },
        .{ .key = .{ .with = .shortcut_ctrl, .key = .{ .str = .key_wheel } }, .str = .shortcut_thumb_wheel },
        .{ .key = named(.key_left_right), .str = .shortcut_view_next },
        .{ .key = alone("1 … 5"), .str = .shortcut_rate },
        .{ .key = alone("0"), .str = .shortcut_rate_none, .press = .{ .key = .@"0" }, .in = in_photos, .need = .connected },
        .{ .key = alone("X"), .str = .shortcut_reject, .press = .{ .key = .x }, .in = in_photos, .need = .connected },
        .{ .key = alone("T"), .str = .shortcut_tags, .press = .{ .key = .t }, .in = in_photos, .need = .connected },
        .{ .key = alone("S"), .str = .shortcut_series, .press = .{ .key = .s }, .in = in_library, .need = .series },
        .{ .key = alone("M"), .str = .shortcut_mark, .press = .{ .key = .m }, .in = in_photos, .need = .chosen },
        .{ .key = alone("B"), .str = .shortcut_gallery_last, .press = .{ .key = .b }, .in = in_library, .need = .chosen },
        .{ .key = ctrl("E"), .str = .shortcut_export_picked, .press = .{ .key = .e, .mods = .{ .ctrl = true } }, .in = in_library, .need = .exportable },
        .{ .key = ctrlShift("E"), .str = .shortcut_export_panel, .press = .{ .key = .e, .mods = .{ .ctrl = true, .shift = true } }, .need = .exporting, .name = .command_export_panel },
        .{ .key = alone("F2"), .str = .shortcut_rename_photo, .press = .{ .key = .f2 }, .in = in_library, .need = .connected },
        .{ .key = ctrlShift("N"), .str = .shortcut_new_folder, .press = .{ .key = .n, .mods = .{ .ctrl = true, .shift = true } }, .in = in_library },
        .{ .key = named(.key_delete), .str = .shortcut_trash, .press = .{ .key = .delete }, .in = in_library, .need = .trashable, .name = .command_trash },
        .{ .key = .{ .with = .shortcut_shift, .key = .{ .str = .key_delete } }, .str = .shortcut_delete, .press = .{ .key = .delete, .mods = .{ .shift = true } }, .in = in_library, .need = .connected },
        .{ .key = alone("Menu"), .str = .shortcut_menu },
    } },
};

/// Every key, in two columns: the window, its tabs and the Library; the view and the photo.
fn shortcuts(ui: *Ui, s: *const Shell, area_h: f32) Error!void {
    // Under the sheet's title, 48 below the bars' edge; what does not fit scrolls.
    const sc = try widgets.scroll(ui, shortcutsScrollId(s), .{ .height = .{ .fit = .{ .max = @max(area_h - 48 - 90, 120) } }, .padding = .{ .right = 8 } });
    try ui.open(.none, .{ .width = .fill, .gap = 28 });
    // The window and the Library; the controls and the photo.
    for ([_][]const SheetGroup{ &.{ sheet[0], sheet[3] }, sheet[1..3] }) |groups| {
        try ui.open(.none, .{ .width = .fill, .direction = .column, .gap = 12 });
        for (groups) |g| try shortcutColumn(ui, g);
        ui.close();
    }
    ui.close();
    try sc.end();
}

pub fn sheetLabel(ui: *Ui, k: SheetKey) Error!Label {
    const with = k.with orelse return switch (k.key) {
        .str => |s| .{ .str = s },
        .data => |d| .{ .data = d },
    };
    return ui.format(with, &.{switch (k.key) {
        .str => |s| ui.say(s),
        .data => |d| d,
    }});
}

fn shortcutColumn(ui: *Ui, group: SheetGroup) Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .direction = .column });
    try ui.textIn(.none, .{ .str = group.heading }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim }, .{ .height = .px(t.row_height), .align_y = .center });
    for (group.rows) |r| {
        try ui.open(.none, .{ .width = .fill, .height = .px(t.row_height), .align_y = .center, .gap = 12 });
        try ui.textIn(.none, .{ .str = r.str }, .{ .size = t.text_size, .color = t.text }, .{ .width = .fill, .clip = true });
        try ui.textIn(.none, try sheetLabel(ui, r.key), .{ .size = t.small_size, .color = t.text }, .{
            .padding = .xy(8, 3),
            .fill = t.control,
            .radius = t.radius_sm,
        });
        ui.close();
    }
    ui.close();
}

/// Where the title bar is, for `Platform.setChrome`: its box, the parts that are the UI's
/// (logo, gear, window buttons) as holes, the maximise button on its own. From the frame
/// just ended. The tab bar is the UI's: it never moves the window.
pub fn chrome(ui: *const Ui, s: *const Shell) platform.Chrome {
    var c: platform.Chrome = .{};
    const r = ui.interaction(titleId(s)).rect orelse return c;
    c.bar = toPlatform(r);
    for ([_]Id{ logoId(s), exportId(s), gearId(s), buttonId(s, .minimize), buttonId(s, .close) }) |id| {
        if (ui.interaction(id).rect) |h| c.addHole(toPlatform(h));
    }
    if (ui.interaction(buttonId(s, .maximize)).rect) |m| c.maximize = toPlatform(m);
    // An open popup or sheet covers the bar: a press there closes it, the window stays.
    if (ui.popups > 0) c.addHole(c.bar.?);
    return c;
}

/// Boxes in the frame just ended (to script clicks on them).
pub fn gearRect(ui: *const Ui, s: *const Shell) ?Rect {
    return ui.interaction(gearId(s)).rect;
}

/// The exports' mark in the title bar, while shown.
pub fn exportRect(ui: *const Ui, s: *const Shell) ?Rect {
    return ui.interaction(exportId(s)).rect;
}

/// The About sheet's button that opens the licences.
pub fn licencesRect(ui: *const Ui, s: *const Shell) ?Rect {
    return ui.interaction(licencesId(s)).rect;
}

pub fn logoRect(ui: *const Ui, s: *const Shell) ?Rect {
    return ui.interaction(logoId(s)).rect;
}

/// A tab's box (`library` for the Library's).
pub fn tabRect(ui: *const Ui, s: *const Shell, key: u64) ?Rect {
    return ui.interaction(tabId(s, key)).rect;
}

pub fn tabCloseRect(ui: *const Ui, s: *const Shell, key: u64) ?Rect {
    return ui.interaction(tabCloseId(s, key)).rect;
}

pub fn navRect(ui: *const Ui, s: *const Shell, forward: bool) ?Rect {
    return ui.interaction(navId(s, if (forward) .forward else .back)).rect;
}

/// The tab bar's empty end, after the last tab.
pub fn emptyEndRect(ui: *const Ui, s: *const Shell) ?Rect {
    return ui.interaction(emptyEndId(s)).rect;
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

/// The gear at its own size, on whole pixels.
fn paintGear(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    const side: f32 = icons.gear_px;
    try p.shape(&icons.gear, @round(a.x + (a.w - side) / 2), @round(a.y + (a.h - side) / 2), side, color.*);
}

/// The Library: four photos in a grid, five pixels each, two apart.
fn paintLibrary(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    const x = @round(a.x);
    const y = @round(a.y);
    for ([_][2]f32{ .{ 0, 0 }, .{ 7, 0 }, .{ 0, 7 }, .{ 7, 7 } }) |o| {
        try p.rect(.{ .x = x + o[0], .y = y + o[1], .w = 5, .h = 5 }, color.*, 1, 0);
    }
}

const ChevronPaint = struct { left: bool, color: u32 };

/// `<` or `>`, eight pixels high, in two strokes.
fn paintChevron(v: *const ChevronPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const cx = @round(a.x + a.w / 2);
    const cy = @round(a.y + a.h / 2);
    const d: f32 = if (v.left) -1 else 1;
    const tip: Point = .{ .x = cx + d * 2.5, .y = cy };
    try p.line(.{ .x = cx - d * 1.5, .y = cy - 4 }, tip, 1.5, v.color);
    try p.line(tip, .{ .x = cx - d * 1.5, .y = cy + 4 }, 1.5, v.color);
}

const TabPaint = struct { chosen: bool, accent: u32, divider: u32, first: bool };

/// The tab shown: the accent along its top, open to the workspace below. The others: the
/// bar's line under them. A divider on each side.
fn paintTab(v: *const TabPaint, p: *Painter, a: Rect) Allocator.Error!void {
    if (v.chosen) {
        try p.rect(.{ .x = a.x, .y = a.y, .w = a.w, .h = 2 }, v.accent, 0, 0);
    } else {
        try p.rect(.{ .x = a.x, .y = a.y + a.h - 1, .w = a.w, .h = 1 }, v.divider, 0, 0);
    }
    if (v.first) try p.rect(.{ .x = a.x, .y = a.y, .w = 1, .h = a.h }, v.divider, 0, 0);
    try p.rect(.{ .x = a.x + a.w - 1, .y = a.y, .w = 1, .h = a.h }, v.divider, 0, 0);
}

const FadePaint = struct { color: u32, from_left: bool };

/// The bar's colour, opaque at the edge, gone 24 pixels in.
fn paintFade(v: *const FadePaint, p: *Painter, a: Rect) Allocator.Error!void {
    const steps = 8;
    const w = a.w / steps;
    for (0..steps) |i| {
        const k = 1 - @as(f32, @floatFromInt(i)) / steps;
        const alpha: u32 = @intFromFloat(@round(255 * k * k));
        const x = if (v.from_left) a.x + @as(f32, @floatFromInt(i)) * w else a.x + a.w - @as(f32, @floatFromInt(i + 1)) * w;
        try p.rect(.{ .x = x, .y = a.y, .w = w, .h = a.h }, (alpha << 24) | (v.color & 0xffffff), 0, 0);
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
