//! The window's shell and the widgets to try by hand: the title bar (the logo shows our name
//! beside it, the gear's menu, the window's buttons; drag the empty bar to move the window),
//! the tab bar (back and forward, the Library, the photos' tabs: Ctrl+T, Ctrl+W, Ctrl+Tab,
//! Ctrl+1…9, Alt+arrows, middle click closes, the wheel scrolls them), a photo's tab with a
//! canvas (a menu on the right click) and a sidebar sized by dragging its edge (histogram,
//! modules with sliders, a dropdown, switches, buttons in a scrolled column). Tab hides every
//! bar and panel, Ctrl+B the sidebar, Ctrl+Shift+L swaps the last two themes (Settings:
//! Ctrl+,). The Library lists sample names that open tabs. Frames are made only when
//! something happens. `--theme light|medium|dark` starts with it. `--cpu` draws on the CPU; `--png FILE`
//! writes one CPU frame of a photo's tab with the white balance list open, `--png-library
//! FILE` one of the Library with our name beside the logo and the gear's menu open,
//! `--png-empty FILE` an empty tab, `--png-about FILE` the About sheet, `--png-licences FILE` the licences, `--png-settings FILE` the settings; none opens a window.

const std = @import("std");
const font = @import("bz_font");
const codec = @import("bz_codec");
const platform = @import("bz_platform");
const gpu = @import("bz_gpu");
const present = @import("bz_present");
const render = @import("bz_render");
const bz_ui = @import("bz_ui");
const Renderer = render.Renderer;
const Ui = bz_ui.Ui;
const w = bz_ui.widgets;
const Str = bz_ui.Str;

const usage = "usage: ui-demo [--cpu] [--theme light|medium|dark] [--png FILE | --png-library FILE | --png-empty FILE | --png-about FILE | --png-licences FILE | --png-settings FILE]";
const version = @import("bz_core").version;
const sample_photos = [_][]const u8{ "_8310007.ORF", "_8310012.ORF", "_8310015.ORF", "_8310021.ORF", "_8310030.ORF", "_8310044.ORF", "_8310052.ORF", "P1010233.RW2" };
const sample_folder = "fotografia";

const bins = 128;

const App = struct {
    shell: bz_ui.shell.Shell,
    exposure_on: bool = true,
    exposure: f32 = 0.37,
    black: f32 = 0,
    wb_on: bool = true,
    preset: usize = 0,
    temperature: f32 = 5500,
    tint: f32 = 0,
    highlights_on: bool = true,
    reconstruct: bool = true,
    sharpen_on: bool = false,
    amount: f32 = 0.5,
    radius: f32 = 1,
    threshold: f32 = 0.1,
    copied: bool = false,
    chosen: ?Str = null,
    exports: u32 = 0,
    quit: bool = false,
    /// What the shell asked of the window.
    command: ?bz_ui.shell.Command = null,
    histogram: [3][bins]u32 = undefined,
    /// For the scripted frame.
    preset_id: bz_ui.Id = .none,

    fn init(gpa: std.mem.Allocator) App {
        var a: App = .{ .shell = .init(gpa) };
        a.shell.version = version;
        const centres = [3]f32{ 0.55, 0.45, 0.38 };
        for (&a.histogram, centres) |*ch, c| for (ch, 0..) |*v, i| {
            const x = @as(f32, @floatFromInt(i)) / bins;
            const d = (x - c) / 0.16;
            const e = (x - 0.12) / 0.05;
            v.* = @intFromFloat(9000 * @exp(-d * d) + 2500 * @exp(-e * e) + 40);
        };
        return a;
    }
};

const presets = [_]bz_ui.Label{
    .{ .str = .wb_as_shot },  .{ .str = .wb_daylight },    .{ .str = .wb_cloudy }, .{ .str = .wb_shade },
    .{ .str = .wb_tungsten }, .{ .str = .wb_fluorescent }, .{ .str = .wb_flash },  .{ .str = .wb_custom },
};

fn build(ui: *Ui, app: *App) !void {
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
    defer ui.close();

    const sh = &app.shell;
    if (sh.id == .none) sh.id = ui.id(@src());
    sh.context = .{ .data = sample_folder };
    if (try bz_ui.shell.bar(ui, sh)) |c| switch (c) {
        .quit => app.quit = true,
        .new_tab => _ = try sh.tabs.add(null),
        // The demo keeps nothing per tab.
        .closed => {},
        else => app.command = c,
    };

    try ui.open(.none, .{ .width = .fill, .height = .fill });
    const active = sh.tabs.active;
    if (active == bz_ui.shell.library)
        try library(ui, app)
    else if (sh.showsSettings())
        try bz_ui.settings.page(ui, sh)
    else if (sh.tabs.nameOf(active) == null)
        try emptyTab(ui, app)
    else
        try darkroom(ui, app);
    ui.close();
    try bz_ui.shell.sheets(ui, sh);

    if (ui.takeClose()) app.quit = true;
}

fn darkroom(ui: *Ui, app: *App) !void {
    const t = &ui.theme;
    const dim: bz_ui.TextStyle = .{ .size = t.text_size, .color = t.text_dim };
    // The canvas, where the photo will be.
    const canvas = ui.id(@src());
    try ui.open(canvas, .{ .width = .fill, .height = .fill, .fill = t.workspace, .hit = true, .direction = .column, .align_x = .center, .align_y = .center, .gap = 8 });
    try ui.text(.none, .{ .str = .demo_canvas_hint }, dim);
    if (app.chosen) |c| try ui.text(.none, try ui.format(.demo_chosen, &.{ui.say(c)}), dim);
    if (app.exports > 0) try ui.text(.none, try ui.format(.demo_clicked, &.{try ui.print("{d}", .{app.exports})}), dim);
    ui.close();
    if (try w.contextMenu(ui, canvas)) |opened| {
        var m = opened;
        defer m.end();
        if (try m.item(.{ .str = .action_copy_edit }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"C"}) })) {
            app.copied = true;
            app.chosen = .action_copy_edit;
        }
        if (try m.item(.{ .str = .action_paste_edit }, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"V"}), .enabled = app.copied })) app.chosen = .action_paste_edit;
        try m.separator();
        if (try m.item(.{ .str = .action_reset_edit }, .{})) app.chosen = .action_reset_edit;
    }
    if (!app.shell.showsSidebar()) return;
    _ = try w.splitter(ui, ui.id(@src()), &app.shell.sidebar_width, .{
        .min = bz_ui.shell.sidebar_min,
        .max = bz_ui.shell.sidebar_max,
        .default = bz_ui.shell.sidebar_default,
    });

    // The sidebar: the histogram, then the modules across its width.
    try ui.open(.none, .{ .width = .px(app.shell.sidebar_width), .height = .fill, .fill = t.panel, .direction = .column, .padding = .{ .top = 10, .bottom = 10 }, .gap = 8 });
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .xy(10 - w.splitter_width, 0) });
    const at = try w.histogram(ui, ui.id(@src()), &.{
        .{ .bins = &app.histogram[0], .color = 0x70e05050 },
        .{ .bins = &app.histogram[1], .color = 0x7050c050 },
        .{ .bins = &app.histogram[2], .color = 0x705080e0 },
    }, .{});
    try ui.textIn(.none, .{ .data = if (at) |f| try ui.print("{d:.0} %", .{f * 100}) else "" }, .{ .size = t.small_size, .color = t.text_dim }, .{ .height = .px(14), .width = .fill, .align_x = .end });
    ui.close();

    const sc = try w.scroll(ui, ui.id(@src()), .{});
    if (try w.module(ui, ui.id(@src()), .{ .str = .module_exposure }, .{ .enabled = &app.exposure_on, .first = true, .open = true })) |m| {
        defer m.end();
        _ = try w.slider(ui, ui.id(@src()), &app.exposure, .{ .min = -3, .max = 4, .default = 0.37, .origin = 0, .unit = "EV", .label = .{ .str = .param_exposure } });
        _ = try w.slider(ui, ui.id(@src()), &app.black, .{ .min = -0.1, .max = 0.1, .default = 0, .origin = 0, .precision = 3, .label = .{ .str = .param_black_level } });
    }
    if (try w.module(ui, ui.id(@src()), .{ .str = .module_white_balance }, .{ .enabled = &app.wb_on, .open = true })) |m| {
        defer m.end();
        app.preset_id = ui.id(@src());
        _ = try w.dropdown(ui, app.preset_id, &presets, &app.preset, .{});
        _ = try w.slider(ui, ui.id(@src()), &app.temperature, .{ .min = 2000, .max = 12000, .default = 5500, .precision = 0, .unit = "K", .step = 50, .label = .{ .str = .param_temperature } });
        _ = try w.slider(ui, ui.id(@src()), &app.tint, .{ .min = -1, .max = 1, .default = 0, .origin = 0, .label = .{ .str = .param_tint } });
    }
    if (try w.module(ui, ui.id(@src()), .{ .str = .module_highlights }, .{ .enabled = &app.highlights_on })) |m| {
        defer m.end();
        _ = try w.toggle(ui, ui.id(@src()), &app.reconstruct, .{ .str = .param_reconstruct });
    }
    if (try w.module(ui, ui.id(@src()), .{ .str = .module_sharpening }, .{ .enabled = &app.sharpen_on })) |m| {
        defer m.end();
        _ = try w.slider(ui, ui.id(@src()), &app.amount, .{ .default = 0.5, .label = .{ .str = .param_amount } });
        _ = try w.slider(ui, ui.id(@src()), &app.radius, .{ .min = 0.3, .max = 3, .default = 1, .unit = "px", .label = .{ .str = .param_radius } });
        _ = try w.slider(ui, ui.id(@src()), &app.threshold, .{ .max = 0.5, .default = 0.1, .precision = 3, .label = .{ .str = .param_threshold } });
    }
    try sc.end();

    try ui.open(.none, .{ .width = .fill, .gap = 8, .padding = .xy(10 - w.splitter_width, 0) });
    if (try w.button(ui, ui.id(@src()), .{ .str = .action_reset }, .{ .width = .fill })) {
        const fresh: App = .{ .shell = undefined };
        app.exposure = fresh.exposure;
        app.black = fresh.black;
        app.preset = fresh.preset;
        app.temperature = fresh.temperature;
        app.tint = fresh.tint;
    }
    if (try w.button(ui, ui.id(@src()), .{ .str = .action_export }, .{ .width = .fill, .kind = .primary })) app.exports += 1;
    ui.close();
    ui.close();
}

/// Shows `name` in its tab, opening one if none shows it; an empty tab shown takes it.
fn openPhoto(app: *App, name: []const u8) !void {
    const tabs = &app.shell.tabs;
    if (tabs.find(name)) |key| return tabs.activate(key);
    if (tabs.active != bz_ui.shell.library and tabs.nameOf(tabs.active) == null) return tabs.rename(tabs.active, name);
    _ = try tabs.add(name);
}

fn library(ui: *Ui, app: *App) !void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = t.workspace, .direction = .column, .align_x = .center, .align_y = .center, .gap = 6 });
    try ui.text(.none, .{ .str = .demo_library_soon }, .{ .size = t.text_size, .color = t.text_dim });
    try ui.leaf(.none, .{ .height = .px(6) });
    // Sample names: each opens a tab (or shows the one it has).
    for (sample_photos, 0..) |name, i| {
        if (try w.button(ui, ui.idIndex(@src(), i), .{ .data = name }, .{ .kind = .ghost })) try openPhoto(app, name);
    }
    ui.close();
    if (!app.shell.showsSidebar()) return;
    _ = try w.splitter(ui, ui.id(@src()), &app.shell.sidebar_width, .{
        .min = bz_ui.shell.sidebar_min,
        .max = bz_ui.shell.sidebar_max,
        .default = bz_ui.shell.sidebar_default,
    });
    try ui.open(.none, .{ .width = .px(app.shell.sidebar_width), .height = .fill, .fill = t.panel, .direction = .column, .padding = .{ .top = 10, .bottom = 10, .right = 10, .left = 10 - w.splitter_width }, .gap = 8 });
    _ = try w.button(ui, ui.id(@src()), .{ .str = .action_open_folder }, .{ .width = .fill });
    _ = try w.button(ui, ui.id(@src()), .{ .str = .action_new_collection }, .{ .width = .fill, .kind = .ghost });
    ui.close();
}

/// A tab waiting for a photo: open a file (the Library, for now) or one of the recent ones.
fn emptyTab(ui: *Ui, app: *App) !void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = t.workspace, .direction = .column, .align_x = .center, .align_y = .center, .gap = 8 });
    try ui.text(.none, .{ .str = .empty_tab_title }, .{ .size = 16, .weight = .semibold, .color = t.text });
    try ui.text(.none, .{ .str = .empty_tab_hint }, .{ .size = t.text_size, .color = t.text_dim });
    try ui.leaf(.none, .{ .height = .px(6) });
    if (try w.button(ui, ui.id(@src()), .{ .str = .action_open_file }, .{ .kind = .primary })) app.shell.tabs.activate(bz_ui.shell.library);
    try ui.leaf(.none, .{ .height = .px(14) });
    try ui.text(.none, .{ .str = .recent_files }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim });
    for (sample_photos[0..3], 0..) |name, i| {
        if (try w.button(ui, ui.idIndex(@src(), i), .{ .data = name }, .{ .kind = .ghost })) try openPhoto(app, name);
    }
    ui.close();
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var png: ?[]const u8 = null;
    var png_library = false;
    var png_about = false;
    var png_licences = false;
    var png_settings = false;
    var png_empty = false;
    var cpu = false;
    var theme: bz_ui.Theme.Kind = .dark;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        if (std.mem.eql(u8, args[a], "--cpu")) {
            cpu = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, args[a], "--theme")) {
            a += 1;
            theme = std.meta.stringToEnum(bz_ui.Theme.Kind, args[a]) orelse {
                std.log.err(usage, .{});
                return 2;
            };
        } else if (a + 1 < args.len and (std.mem.eql(u8, args[a], "--png") or std.mem.eql(u8, args[a], "--png-library") or std.mem.eql(u8, args[a], "--png-about") or std.mem.eql(u8, args[a], "--png-licences") or std.mem.eql(u8, args[a], "--png-settings") or std.mem.eql(u8, args[a], "--png-empty"))) {
            png_library = std.mem.eql(u8, args[a], "--png-library");
            png_about = std.mem.eql(u8, args[a], "--png-about");
            png_licences = std.mem.eql(u8, args[a], "--png-licences");
            png_settings = std.mem.eql(u8, args[a], "--png-settings");
            png_empty = std.mem.eql(u8, args[a], "--png-empty");
            a += 1;
            png = args[a];
        } else {
            std.log.err(usage, .{});
            return 2;
        }
    }
    const regular = try font.Font.init(font.plex.regular);
    const semibold = try font.Font.init(font.plex.semibold);
    const faces = [2]Renderer.Face{ .{ .font = &regular, .id = 0 }, .{ .font = &semibold, .id = 1 } };
    const fonts: Ui.Fonts = .{ .regular = &regular, .semibold = &semibold };
    var app: App = .init(gpa);
    defer app.shell.deinit();
    app.shell.backend = if (cpu) .cpu else .gpu;
    app.shell.setTheme(theme);
    if (png_about) app.shell.sheet = .about;
    if (png_licences) app.shell.sheet = .licences;

    if (png) |path| return writePng(gpa, io, fonts, faces, &app, path, if (png_library) .library else if (png_empty) .empty else if (png_settings) .settings else if (png_about or png_licences) .about else .photo);

    const env: platform.wayland.Env = .{
        .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
    };
    var context: ?gpu.Context = if (cpu) null else try gpu.Context.init(gpa, .{ .validation = false });
    defer if (context) |*ctx| ctx.deinit();
    if (context) |*ctx| app.shell.device = ctx.deviceName();
    var ui: Ui = .init(gpa, fonts, try .fromLogical(1100, 720, .one), .{});
    defer ui.deinit();
    const window = try platform.wayland.Window.open(gpa, env, .{ .title = ui.say(.demo_title) });
    defer window.deinit();
    const p = window.platform();
    ui.geometry = p.windowGeometry();
    ui.window_state = p.windowState();
    var r = if (context) |*ctx| try Renderer.initGpu(gpa, io, ctx, .{}) else try Renderer.init(gpa, io, .{});
    defer r.deinit();
    var presenter: ?present.Presenter = if (context) |*ctx| present.Presenter.init(ctx, p, .{ .wayland = window }, .{}) else null;
    defer if (presenter) |*pr| pr.deinit();
    var pixels: std.ArrayList(u32) = .empty;
    defer pixels.deinit(gpa);

    var ready = true;
    var unshown = false;
    var cursor: platform.Cursor = .default;
    var frames: u32 = 0;
    var shown: u32 = 0;
    var buf: [64]platform.Event = undefined;
    while (!app.quit) {
        while (ui.needsFrame(p.now())) {
            try ui.begin(p.now());
            try build(&ui, &app);
            const out = try ui.end();
            p.setChrome(&bz_ui.shell.chrome(&ui, &app.shell));
            if (app.command) |c| {
                app.command = null;
                switch (c) {
                    .minimize => p.windowAction(.minimize),
                    .toggle_maximize => p.windowAction(.toggle_maximize),
                    .quit => app.quit = true,
                    else => std.log.info("{t}: not in the demo", .{c}),
                }
            }
            frames += 1;
            if (out.changed) unshown = true;
            if (out.cursor != cursor) {
                cursor = out.cursor;
                p.setCursor(cursor);
            }
            if (app.quit) break;
        }
        if (unshown and ready) {
            if (presenter) |*pr| {
                const t = try pr.target();
                var rec = try context.?.record();
                errdefer rec.deinit();
                r.begin(.{ .gpu = .{ .recording = &rec, .buffer = t.buffer, .offset = t.offset, .stride = t.stride, .width = t.width, .height = t.height } }, ui.theme.workspace & 0xffffff);
                try bz_ui.draw.replay(ui.packet(), &r, faces);
                try r.end();
                try pr.show(&rec);
            } else {
                const g = ui.geometry.physical;
                try pixels.resize(gpa, @as(usize, g.w) * g.h);
                r.begin(.{ .cpu = .{ .pixels = pixels.items, .width = g.w, .height = g.h, .stride = g.w } }, ui.theme.workspace & 0xffffff);
                try bz_ui.draw.replay(ui.packet(), &r, faces);
                try r.end();
                try p.present(.{ .width = g.w, .height = g.h, .stride = g.w, .pixels = pixels.items });
            }
            shown += 1;
            unshown = false;
            ready = false;
        }
        if (app.quit) break;
        // Waiting for frame_ready while a frame is unshown; otherwise for whatever comes.
        const batch = try p.wait(&buf, if (unshown and !ready) null else ui.timeout(p.now()));
        for (batch.events) |e| if (e.kind == .frame_ready) {
            ready = true;
        };
        try ui.feed(batch.events);
    }
    std.log.info("{d} frames built, {d} shown", .{ frames, shown });
    return 0;
}

const View = enum { photo, library, empty, about, settings };

fn writePng(gpa: std.mem.Allocator, io: std.Io, fonts: Ui.Fonts, faces: [2]Renderer.Face, app: *App, path: []const u8, view: View) !u8 {
    const width = 1100;
    const height = 720;
    var ui: Ui = .init(gpa, fonts, try .fromLogical(width, height, .one), .{});
    defer ui.deinit();
    // Some tabs open: three photos and an empty one; the second photo shown.
    const tabs = &app.shell.tabs;
    _ = try tabs.add(sample_photos[0]);
    const shown = try tabs.add(sample_photos[1]);
    _ = try tabs.add(sample_photos[2]);
    const empty = try tabs.add(null);
    tabs.activate(switch (view) {
        .photo, .about => shown,
        .library => bz_ui.shell.library,
        .empty => empty,
        .settings => tabs.active,
    });
    if (view == .settings) try app.shell.openSettings();
    var now: u64 = 0;
    try settle(&ui, app, now);
    // The Library: our name beside the logo, slid in.
    if (view == .library) {
        now = try clickAt(&ui, app, bz_ui.shell.logoRect(&ui, &app.shell).?, now);
        now += bz_ui.shell.slide_ns;
        try settle(&ui, app, now);
    }
    // A photo: the white balance list opened, the pointer over its third row. The Library:
    // the gear's menu, the pointer over its second row.
    const target = switch (view) {
        .photo => ui.interaction(app.preset_id).rect,
        .library => bz_ui.shell.gearRect(&ui, &app.shell),
        .empty, .about, .settings => null,
    };
    var frames: u32 = 0;
    if (target) |r| {
        now = try clickAt(&ui, app, r, now);
        const x = r.x + r.w / 2;
        const y = r.y + r.h / 2;
        const hover: Ui.Point = if (view == .library) .{ .x = x - 60, .y = y + r.h / 2 + 2 + 8 + 4 + 26 + 13 } else .{ .x = x, .y = y + r.h + 4 + 4 + 2 * 26 + 10 };
        now += 1;
        try ui.feed(&.{.{ .time = now, .kind = .{ .pointer_motion = .{ .pos = .{ .x = hover.x, .y = hover.y } } } }});
        while (ui.needsFrame(now)) : (frames += 1) {
            try ui.begin(now);
            try build(&ui, app);
            _ = try ui.end();
        }
    }
    var rr = try Renderer.init(gpa, io, .{});
    defer rr.deinit();
    const pixels = try gpa.alloc(u32, width * height);
    defer gpa.free(pixels);
    rr.begin(.{ .cpu = .{ .pixels = pixels, .width = width, .height = height, .stride = width } }, ui.theme.workspace & 0xffffff);
    try bz_ui.draw.replay(ui.packet(), &rr, faces);
    try rr.end();
    const rgb = try gpa.alloc(u8, width * height * 3);
    defer gpa.free(rgb);
    for (pixels, 0..) |px, i| {
        rgb[3 * i] = @truncate(px >> 16);
        rgb[3 * i + 1] = @truncate(px >> 8);
        rgb[3 * i + 2] = @truncate(px);
    }
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try codec.png.encode(gpa, io, &out.writer, .{ .width = width, .height = height, .channels = .rgb, .samples = .{ .@"8" = rgb } }, .{ .color = .srgb });
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = out.written() });
    std.log.info("{s}: {d} frames after the first, {d} elements, {d} draws", .{ path, frames, ui.stats.elements, ui.stats.draws });
    return 0;
}

fn settle(ui: *Ui, app: *App, now: u64) !void {
    while (ui.needsFrame(now)) {
        try ui.begin(now);
        try build(ui, app);
        _ = try ui.end();
    }
}

/// A click in the middle of `r`, the frames after it made; returns the clock.
fn clickAt(ui: *Ui, app: *App, r: Ui.Rect, start: u64) !u64 {
    const x = r.x + r.w / 2;
    const y = r.y + r.h / 2;
    try ui.feed(&.{
        .{ .time = start + 1, .kind = .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } } },
        .{ .time = start + 2, .kind = .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = true } } },
        .{ .time = start + 3, .kind = .{ .pointer_button = .{ .pos = .{ .x = x, .y = y }, .button = .left, .pressed = false } } },
    });
    try settle(ui, app, start + 3);
    return start + 3;
}
