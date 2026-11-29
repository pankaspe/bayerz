//! The immediate-mode core to try by hand: a top bar, boxes to click, focus with Tab, a box to
//! drag, a list to scroll, a sidebar that keeps its width while the rest grows. Frames are made
//! only when something happens. `--cpu` draws on the CPU; `--png FILE` writes one CPU frame
//! after a scripted click and opens no window.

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

const usage = "usage: ui-demo [--cpu] [--png FILE]";

const c = struct {
    const bg: u32 = 0x262626;
    const bar: u32 = 0xff1e1e1e;
    const panel: u32 = 0xff2d2d2d;
    const edge: u32 = 0xff3a3a3a;
    const box: u32 = 0xff404040;
    const hover: u32 = 0xff4c4c4c;
    const held: u32 = 0xff5a5a5a;
    const focus: u32 = 0xffb0b0b0;
    const fg: u32 = 0xffdcdcdc;
    const dim: u32 = 0xff8a8a8a;
};

const App = struct {
    clicks: u32 = 0,
    value: f32 = 0.5,
    quit: bool = false,
};

fn boxColor(in: bz_ui.Interaction) u32 {
    if (in.held) return c.held;
    if (in.hovered) return c.hover;
    return c.box;
}

fn build(ui: *Ui, app: *App) !void {
    const small: bz_ui.TextStyle = .{ .size = 12, .color = c.dim };
    const normal: bz_ui.TextStyle = .{ .size = 13, .color = c.fg };
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
    defer ui.close();

    // Top bar: menu, the mode in the middle.
    try ui.open(.none, .{ .width = .fill, .height = .px(32), .fill = c.bar, .padding = .xy(12, 0), .gap = 18, .align_y = .center });
    for ([_]bz_ui.Str{ .menu_file, .menu_edit, .menu_help }) |s| try ui.text(.none, .{ .str = s }, normal);
    try ui.leaf(.none, .{ .width = .fill });
    try ui.textIn(.none, .{ .str = .mode_darkroom }, .{ .weight = .semibold, .size = 13 }, .{ .padding = .xy(12, 4), .fill = c.box, .radius = 4 });
    try ui.leaf(.none, .{ .width = .fill });
    ui.close();
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = c.edge });

    try ui.open(.none, .{ .width = .fill, .height = .fill });
    defer ui.close();
    // The canvas: boxes in rows that share the width.
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column, .padding = .all(16), .gap = 8 });
    try ui.text(.none, .{ .str = .demo_hint }, small);
    for (0..4) |row| {
        try ui.open(ui.idIndex(@src(), row), .{ .width = .fill, .height = .fill, .gap = 8 });
        for (0..4) |col| {
            const id = ui.idIndex(@src(), col);
            const in = ui.interaction(id);
            if (in.clicks > 0) app.clicks += 1;
            if (ui.keyFor(id)) |k| if (k.key == .enter and k.action == .press) {
                ui.consumeKey();
                app.clicks += 1;
            };
            try ui.open(id, .{
                .width = .flex(@floatFromInt(1 + col % 2)),
                .height = .fill,
                .fill = boxColor(in),
                .radius = 4,
                .border = if (in.focused) 2 else 0,
                .border_color = c.focus,
                .hit = true,
                .focusable = true,
                .cursor = .pointer,
                .align_x = .center,
                .align_y = .center,
            });
            try ui.text(.none, try ui.format(.demo_row, &.{try ui.print("{d}.{d}", .{ row + 1, col + 1 })}), small);
            ui.close();
        }
        ui.close();
    }
    ui.close();
    try ui.leaf(.none, .{ .width = .px(1), .height = .fill, .fill = c.edge });

    // The sidebar.
    try ui.open(.none, .{ .width = .px(300), .height = .fill, .fill = c.panel, .direction = .column, .padding = .all(16), .gap = 10 });
    try ui.text(.none, .{ .str = .demo_panel }, .{ .weight = .semibold, .size = 14 });
    try ui.text(.none, try ui.format(.demo_clicked, &.{try ui.print("{d}", .{app.clicks})}), normal);
    // A bar dragged left and right; a double click puts it back.
    const drag_id = ui.id(@src());
    const drag = ui.interaction(drag_id);
    if (drag.held) if (drag.rect) |r| {
        app.value = std.math.clamp(app.value + drag.drag.x / @max(r.w, 1) * (if (drag.mods.shift) @as(f32, 0.1) else 1), 0, 1);
    };
    if (drag.clicks == 2) app.value = 0.5;
    try ui.leaf(drag_id, .{ .width = .fill, .height = .px(20), .fill = boxColor(drag), .radius = 3, .hit = true, .cursor = .resize_ew, .paint = try ui.paintWith(f32, app.value, paintValue) });
    try ui.text(.none, .{ .data = try ui.print("{d:.3}", .{app.value}) }, small);
    // A list scrolled by the wheel.
    const list_id = ui.id(@src());
    const offset = try ui.state(f32, list_id, 0);
    offset.* = std.math.clamp(offset.* + ui.interaction(list_id).scroll.y, 0, 20 * 26 - 160);
    try ui.open(list_id, .{ .width = .fill, .height = .px(160), .direction = .column, .clip = true, .scrollable = true, .scroll = .{ .y = offset.* }, .fill = c.bar, .radius = 3, .padding = .xy(8, 4), .gap = 4 });
    for (0..20) |i| try ui.textIn(.none, try ui.format(.demo_row, &.{try ui.print("{d}", .{i + 1})}), small, .{ .height = .px(22), .width = .fill, .align_y = .center });
    ui.close();
    const reset_id = ui.id(@src());
    const reset = ui.interaction(reset_id);
    if (reset.clicks > 0) app.clicks = 0;
    try ui.textIn(reset_id, .{ .str = .demo_reset }, normal, .{ .padding = .xy(16, 6), .fill = boxColor(reset), .radius = 4, .hit = true, .focusable = true, .border = if (reset.focus_visible) 2 else 0, .border_color = c.focus });
    try ui.leaf(.none, .{ .height = .fill });
    try ui.textIn(.none, .{ .str = .demo_wide }, small, .{ .width = .fill, .padding = .all(6), .fill = c.box, .radius = 3 });
    ui.close();

    if (ui.peekKey()) |k| if (k.key == .escape) {
        ui.consumeKey();
        app.quit = true;
    };
    if (ui.takeClose()) app.quit = true;
}

fn paintValue(value: *const f32, p: *Ui.Painter, area: Ui.Rect) std.mem.Allocator.Error!void {
    const x = area.x + area.w * value.*;
    try p.rect(.{ .x = area.x, .y = area.y, .w = x - area.x, .h = area.h }, 0xff8a8a8a, 3, 0);
    try p.line(.{ .x = x, .y = area.y + 2 }, .{ .x = x, .y = area.y + area.h - 2 }, 2, 0xffdcdcdc);
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var png: ?[]const u8 = null;
    var cpu = false;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        if (std.mem.eql(u8, args[a], "--cpu")) {
            cpu = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, args[a], "--png")) {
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
    var app: App = .{};

    if (png) |path| return writePng(gpa, io, fonts, faces, &app, path);

    const env: platform.wayland.Env = .{
        .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
    };
    var context: ?gpu.Context = if (cpu) null else try gpu.Context.init(gpa, .{ .validation = false });
    defer if (context) |*ctx| ctx.deinit();
    var ui: Ui = .init(gpa, fonts, try .fromLogical(1100, 720, .one), .{});
    defer ui.deinit();
    const window = try platform.wayland.Window.open(gpa, env, .{ .title = ui.say(.demo_title) });
    defer window.deinit();
    const p = window.platform();
    ui.geometry = p.windowGeometry();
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
                r.begin(.{ .gpu = .{ .recording = &rec, .buffer = t.buffer, .offset = t.offset, .stride = t.stride, .width = t.width, .height = t.height } }, c.bg);
                try bz_ui.draw.replay(ui.packet(), &r, faces);
                try r.end();
                try pr.show(&rec);
            } else {
                const g = ui.geometry.physical;
                try pixels.resize(gpa, @as(usize, g.w) * g.h);
                r.begin(.{ .cpu = .{ .pixels = pixels.items, .width = g.w, .height = g.h, .stride = g.w } }, c.bg);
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

fn writePng(gpa: std.mem.Allocator, io: std.Io, fonts: Ui.Fonts, faces: [2]Renderer.Face, app: *App, path: []const u8) !u8 {
    const w = 1100;
    const h = 720;
    var ui: Ui = .init(gpa, fonts, try .fromLogical(w, h, .one), .{});
    defer ui.deinit();
    // One frame first, so the events find the boxes.
    try ui.begin(0);
    try build(&ui, app);
    _ = try ui.end();
    // A click on the first box, the pointer left over the second, Tab twice.
    try ui.feed(&.{
        .{ .time = 0, .kind = .{ .pointer_motion = .{ .pos = .{ .x = 60, .y = 110 } } } },
        .{ .time = 1, .kind = .{ .pointer_button = .{ .pos = .{ .x = 60, .y = 110 }, .button = .left, .pressed = true } } },
        .{ .time = 2, .kind = .{ .pointer_button = .{ .pos = .{ .x = 60, .y = 110 }, .button = .left, .pressed = false } } },
        .{ .time = 3, .kind = .{ .pointer_motion = .{ .pos = .{ .x = 250, .y = 110 } } } },
        .{ .time = 4, .kind = .{ .key = .{ .key = .tab, .action = .press } } },
        .{ .time = 5, .kind = .{ .key = .{ .key = .tab, .action = .press } } },
        .{ .time = 6, .kind = .{ .scroll = .{ .pos = .{ .x = 950, .y = 200 }, .delta = .{ .x = 0, .y = 30 }, .source = .wheel } } },
    });
    var frames: u32 = 0;
    while (ui.needsFrame(10)) : (frames += 1) {
        try ui.begin(10);
        try build(&ui, app);
        _ = try ui.end();
    }
    var r = try Renderer.init(gpa, io, .{});
    defer r.deinit();
    const pixels = try gpa.alloc(u32, w * h);
    defer gpa.free(pixels);
    r.begin(.{ .cpu = .{ .pixels = pixels, .width = w, .height = h, .stride = w } }, c.bg);
    try bz_ui.draw.replay(ui.packet(), &r, faces);
    try r.end();
    const rgb = try gpa.alloc(u8, w * h * 3);
    defer gpa.free(rgb);
    for (pixels, 0..) |px, i| {
        rgb[3 * i] = @truncate(px >> 16);
        rgb[3 * i + 1] = @truncate(px >> 8);
        rgb[3 * i + 2] = @truncate(px);
    }
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try codec.png.encode(gpa, io, &out.writer, .{ .width = w, .height = h, .channels = .rgb, .samples = .{ .@"8" = rgb } }, .{ .color = .srgb });
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = out.written() });
    std.log.info("{s}: {d} frames after the first, {d} elements, {d} draws, {d} clicks", .{ path, frames, ui.stats.elements, ui.stats.draws, app.clicks });
    return 0;
}
