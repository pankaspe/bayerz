//! The darkroom on one photo: `darkroom FILE`. The RAW is read by the sandboxed decoder, the
//! edit comes from its sidecar, and the photo is developed on the GPU at the size it takes on
//! screen, straight into the buffer the interface is drawn from (`--cpu`: all on the CPU).
//! Fit, 100 % (Z, a double click), the wheel and a pinch zoom, a drag pans; J shows the
//! clipped highlights, Shift+J the clipped shadows, \ the picture before the edit (held: a peek), Y both
//! split by a line you drag. The sidebar shows the histogram and the modules: every change is
//! developed as it is made and saved in the sidecar once made (a drag: when let go); the white
//! balance's picker takes a clicked or dragged area as neutral; the History tab lists the
//! changes (a click goes back), the snapshots and the variants, and chooses what "before" shows;
//! Ctrl+Z undoes, Ctrl+Shift+Z or Ctrl+Y redoes. Tab hides the bars, Ctrl+B the
//! sidebar. Each develop's time is
//! logged (`--timings`: its phases too). `--png OUT` writes one frame drawn on the CPU (fitted, split, the clipping shown)
//! and `--png-100 OUT` one at 100 %, instead of opening a window; `--history` opens the sidebar on
//! the History tab.

const std = @import("std");
const core = @import("bz_core");
const font = @import("bz_font");
const codec = @import("bz_codec");
const platform = @import("bz_platform");
const gpu = @import("bz_gpu");
const present = @import("bz_present");
const render = @import("bz_render");
const isolate = @import("bz_isolate");
const kernels = @import("bz_kernels");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const edit = @import("bz_edit");
const bz_ui = @import("bz_ui");
const darkroom = @import("bz_darkroom");
const Renderer = render.Renderer;
const Ui = bz_ui.Ui;
const w = bz_ui.widgets;
const cv = bz_ui.canvas;
const Developer = darkroom.Developer;
const Document = darkroom.Document;
const Sidebar = darkroom.sidebar.Sidebar;

const usage = "usage: darkroom FILE --helper DECODER [--cpu] [--timings] [--theme light|medium|dark] [--stripes] [--history] [--png OUT | --png-100 OUT]";

/// The photo and what is made of it.
const Photo = struct {
    name: []const u8,
    decoded: isolate.Isolation.Decoded,
    /// The edit, kept in the sidecar.
    doc: Document,
    /// What the edit's generation `plan_of` develops with.
    plan: modules.plan.Plan,
    plan_of: u64,
    /// What "before" is developed with when it is a snapshot or a variant, and its key
    /// (`Document.before_key`); the photo unedited needs no plan.
    before_plan: ?modules.plan.Plan = null,
    before_of: u64 = 0,
    /// Its white balance presets' lights, for the sidebar.
    lights: darkroom.sidebar.Lights,
    width: u32,
    height: u32,
};

const App = struct {
    shell: bz_ui.shell.Shell,
    canvas: cv.Canvas = .{},
    photo: *Photo,
    developer: *Developer,
    quit: bool = false,
    command: ?bz_ui.shell.Command = null,
    /// Logs each develop's time.
    verbose: bool = true,
    /// Logs each develop's phases too.
    timings: bool = false,
    last_viewport: [2]u32 = .{ 0, 0 },
    sidebar: Sidebar = .{},
    /// Of the edit's preview, once developed.
    histogram: ?darkroom.sidebar.Histogram = null,

    fn build(app: *App, ui: *Ui) !void {
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        defer ui.close();
        const sh = &app.shell;
        if (sh.id == .none) sh.id = ui.id(@src());
        sh.context = .{ .data = app.photo.name };
        if (try bz_ui.shell.bar(ui, sh)) |c| switch (c) {
            .quit => app.quit = true,
            // One photo here: no other tabs.
            .new_tab, .closed => {},
            else => app.command = c,
        };
        try ui.open(.none, .{ .width = .fill, .height = .fill });
        if (sh.tabs.active == bz_ui.shell.library) {
            try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = ui.theme.workspace, .align_x = .center, .align_y = .center });
            try ui.text(.none, .{ .str = .demo_library_soon }, .{ .size = ui.theme.text_size, .color = ui.theme.text_dim });
            ui.close();
        } else try app.room(ui);
        ui.close();
        try bz_ui.shell.sheets(ui, sh);
        if (ui.takeClose()) app.quit = true;
        if (app.canvas.picked) |pick| {
            app.canvas.picked = null;
            try app.pickWhite(pick);
        }
        // The edit's keys, the sidebar shown or not; then what the sidebar and they asked.
        app.sidebar.keys(ui);
        try app.sidebar.apply(&app.photo.doc);
        // A change made by a control let go goes to the history and the sidecar.
        if (!app.sidebar.held) try app.photo.doc.commit();
    }

    /// The white balance of the instance whose picker marked the photo, from the mark.
    fn pickWhite(app: *App, pick: cv.Pick) !void {
        const key = app.sidebar.picker orelse return;
        const wp = kernels.white_point;
        var area: [4]f64 = switch (pick) {
            .area => |a| a,
            .point => |p| wp.pointArea(std.math.clamp(p[0], wp.point_size / 2, 1 - wp.point_size / 2), std.math.clamp(p[1], wp.point_size / 2, 1 - wp.point_size / 2)),
        };
        // An area too thin to read is a point.
        if (area[2] < wp.point_size / 4 or area[3] < wp.point_size / 4) area = wp.pointArea(
            std.math.clamp(area[0] + area[2] / 2, wp.point_size / 2, 1 - wp.point_size / 2),
            std.math.clamp(area[1] + area[3] / 2, wp.point_size / 2, 1 - wp.point_size / 2),
        );
        const tt = wp.pickedLight(app.photo.decoded.image, area) catch |err| {
            app.sidebar.note = switch (err) {
                error.Unreadable, error.Outside => .pick_white_unreadable,
                error.NoCalibration, error.NoLight => .pick_white_failed,
            };
            return;
        };
        const p = modules.white_balance.pickedOf(tt.kelvin, tt.tint);
        var buf: [2][96]u8 = undefined;
        const doc = &app.photo.doc;
        const keys = [2][]const u8{
            try std.fmt.bufPrint(&buf[0], "{s}.temperature", .{key.slice()}),
            try std.fmt.bufPrint(&buf[1], "{s}.tint", .{key.slice()}),
        };
        const values = [2]f32{ p.temperature, p.tint };
        for (keys, values) |k, v| {
            var vb: [64]u8 = undefined;
            var wr: std.Io.Writer = .fixed(&vb);
            try pipe.param.writeFloat(&wr, v);
            doc.change(k, wr.buffered()) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return,
            };
        }
        app.sidebar.note = if (p.clamped) .pick_white_clamped else null;
        std.log.info("picked: {s} {d} K, tint {d}", .{ key.slice(), p.temperature, p.tint });
    }

    /// The develop options of the edit shown.
    fn options(app: *App) !kernels.develop.Options {
        const photo = app.photo;
        if (photo.plan_of != photo.doc.generation) {
            const fresh = try photo.doc.plan();
            photo.plan.deinit();
            photo.plan = fresh;
            photo.plan_of = photo.doc.generation;
        }
        return photo.plan.options;
    }

    /// The develop options of what "before" shows.
    fn beforeOptions(app: *App) !kernels.develop.Options {
        const photo = app.photo;
        const key = photo.doc.before_key;
        if (key == 0) return .{};
        if (photo.before_of != key) {
            const fresh = try photo.doc.beforePlan();
            if (photo.before_plan) |*p| p.deinit();
            photo.before_plan = fresh;
            photo.before_of = key;
        }
        return if (photo.before_plan) |p| p.options else .{};
    }

    /// What "before" is called on the photo: plain for the photo unedited.
    fn beforeLabel(app: *App, ui: *Ui) !?[]const u8 {
        const doc = &app.photo.doc;
        const name: []const u8 = switch (doc.compare) {
            .original => return null,
            .snapshot => |k| if (k < doc.sidecar.active().snapshots.items.len) try darkroom.history.snapshotName(ui, doc.sidecar.active(), k) else return null,
            .variant => |*n| n.slice(),
        };
        return try ui.resolve(try ui.format(.canvas_before_named, &.{name}));
    }
    fn room(app: *App, ui: *Ui) !void {
        const t = &ui.theme;
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        app.canvas.stripes = app.shell.stripes;
        app.canvas.before_label = try app.beforeLabel(ui);
        try cv.canvas(ui, ui.id(@src()), &app.canvas);
        if (!app.shell.hidden) try cv.bar(ui, ui.id(@src()), &app.canvas);
        ui.close();
        if (!app.shell.showsSidebar()) return;
        // The handle lies over the panel's edge: the panel's content starts at its line.
        const panel = ui.id(@src());
        const panel_h = if (ui.interaction(panel).rect) |r| r.h else blk: {
            ui.requestFrame();
            break :blk 0;
        };
        try ui.open(panel, .{ .width = .px(app.shell.sidebar_width), .height = .fill, .fill = t.panel, .direction = .column });
        _ = try w.splitter(ui, ui.id(@src()), &app.shell.sidebar_width, .{
            .min = bz_ui.shell.sidebar_min,
            .max = bz_ui.shell.sidebar_max,
            .default = bz_ui.shell.sidebar_default,
            .over = panel_h,
        });
        try darkroom.sidebar.sidebar(ui, ui.id(@src()), &app.sidebar, &app.photo.doc, &app.canvas, if (app.histogram) |*h| h else null);
        ui.close();
    }
};

/// What to develop next, if anything: the edit's view the user is looking at first, then its
/// preview, then the same two of the picture before (when shown). Stale sharp views go when
/// the canvas is fitted.
const Job = struct { slot: Developer.Slot, want: cv.Want };

fn next(app: *App, ui: *const Ui, now: u64) !?Job {
    const c = &app.canvas;
    if (c.viewport[0] == 0 or c.viewport[1] == 0) return null;
    // A resize (the window, the sidebar) settles first; nothing while anything is held but a
    // control of the sidebar, whose change the photo follows.
    if (!std.mem.eql(u32, &c.viewport, &app.last_viewport)) {
        app.last_viewport = c.viewport;
        c.quiet_from = @max(c.quiet_from, now + cv.settle_ns);
    }
    if (!c.settled(now) or (ui.active != .none and !app.sidebar.held)) return null;
    const generation = app.photo.doc.generation;
    const before_key = app.photo.doc.before_key;
    if (try app.developer.reserve(c.viewport[0], c.viewport[1])) {
        c.after = .{};
        c.before = .{};
    }
    const preview = c.previewWant() orelse return null;
    const sharp = c.sharpWant();
    if (sharp == null) {
        c.after.sharp = null;
        c.before.sharp = null;
    }
    const Need = struct {
        fn current(have: ?cv.Layer, want: cv.Want, shown: u64) bool {
            return if (have) |l| !l.want.eql(want) or l.edit != shown else true;
        }
    };
    const before = c.needsBefore();
    if (c.show_before) {
        if (sharp) |s| if (Need.current(c.before.sharp, s, before_key)) return .{ .slot = .before_sharp, .want = s };
        if (Need.current(c.before.preview, preview, before_key)) return .{ .slot = .before_preview, .want = preview };
    }
    if (sharp) |s| if (Need.current(c.after.sharp, s, generation)) return .{ .slot = .sharp, .want = s };
    if (Need.current(c.after.preview, preview, generation)) return .{ .slot = .preview, .want = preview };
    if (before) {
        if (sharp) |s| if (Need.current(c.before.sharp, s, before_key)) return .{ .slot = .before_sharp, .want = s };
        if (Need.current(c.before.preview, preview, before_key)) return .{ .slot = .before_preview, .want = preview };
    }
    return null;
}

fn run(app: *App, job: Job, io: std.Io) !void {
    const photo = app.photo;
    const start: std.Io.Timestamp = .now(io, .awake);
    var phases: core.Phases = .start(io);
    app.developer.phases = if (app.timings) &phases else null;
    defer app.developer.phases = null;
    const options = switch (job.slot) {
        .preview, .sharp => try app.options(),
        .before_preview, .before_sharp => try app.beforeOptions(),
    };
    var layer = try app.developer.develop(job.slot, photo.decoded.image, job.want, options);
    layer.edit = if (job.slot == .preview or job.slot == .sharp) photo.doc.generation else photo.doc.before_key;
    const c = &app.canvas;
    switch (job.slot) {
        .preview => {
            c.after.preview = layer;
            const reading = try app.developer.read(layer);
            c.shares = reading.shares;
            app.histogram = reading.histogram;
        },
        .sharp => c.after.sharp = layer,
        .before_preview => c.before.preview = layer,
        .before_sharp => c.before.sharp = layer,
    }
    if (app.verbose) {
        const ns = start.durationTo(.now(io, .awake)).nanoseconds;
        const r = job.want.region;
        std.log.info("{t}: {d}×{d} of {d},{d} {d}×{d} in {d:.1} ms", .{ job.slot, job.want.width, job.want.height, r.x, r.y, r.width, r.height, @as(f64, @floatFromInt(ns)) / 1e6 });
        if (app.timings) for (phases.list()) |e| std.log.info("  {s:<40} {d:>7.1} ms", .{ e.name, @as(f64, @floatFromInt(e.ns)) / 1e6 });
    }
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var file: ?[]const u8 = null;
    var helper: ?[]const u8 = null;
    var png: ?[]const u8 = null;
    var png_100 = false;
    var cpu = false;
    var timings = false;
    var stripes = false;
    var history_tab = false;
    var theme: bz_ui.Theme.Kind = .dark;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        const arg = args[a];
        if (std.mem.eql(u8, arg, "--cpu")) {
            cpu = true;
        } else if (std.mem.eql(u8, arg, "--timings")) {
            timings = true;
        } else if (std.mem.eql(u8, arg, "--stripes")) {
            stripes = true;
        } else if (std.mem.eql(u8, arg, "--history")) {
            history_tab = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--helper")) {
            a += 1;
            helper = args[a];
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--theme")) {
            a += 1;
            theme = std.meta.stringToEnum(bz_ui.Theme.Kind, args[a]) orelse return fail(usage);
        } else if (a + 1 < args.len and (std.mem.eql(u8, arg, "--png") or std.mem.eql(u8, arg, "--png-100"))) {
            png_100 = std.mem.eql(u8, arg, "--png-100");
            a += 1;
            png = args[a];
        } else if (file == null and arg.len > 0 and arg[0] != '-') {
            file = arg;
        } else return fail(usage);
    }
    const path = file orelse return fail(usage);
    const decoder = helper orelse return fail(usage);

    // The photo: read by the sandboxed decoder, the edit from its sidecar.
    var photo: Photo = blk: {
        const handle = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| {
            std.log.err("{s}: cannot open ({t})", .{ path, err });
            return 1;
        };
        defer handle.close(io);
        var pool = try isolate.Pool.init(gpa, io, .{ .argv = &.{ decoder, "--serve" }, .size = 1 });
        defer pool.deinit();
        var report: isolate.Pool.Report = .{};
        const decoded = pool.decode(gpa, handle, &report) catch |err| {
            std.log.err("{s}: cannot read ({t}: {s})", .{ path, err, report.diagnostic.reason });
            return 1;
        };
        _ = pool.stop();
        const image = decoded.image;
        const size = image.orientation.size(image.crop.width, image.crop.height);
        var doc = try Document.open(gpa, io, std.Io.Dir.cwd(), path);
        errdefer doc.deinit();
        if (doc.locked) |why| std.log.warn("{s}{s}: cannot be read ({s}); the edit is shown as it can be and not changed", .{ path, edit.extension, why });
        break :blk .{
            .name = std.fs.path.basename(path),
            .decoded = decoded,
            .plan = try doc.plan(),
            .plan_of = doc.generation,
            .doc = doc,
            .lights = try darkroom.sidebar.lightsOf(gpa, image),
            .width = size[0],
            .height = size[1],
        };
    };
    defer photo.doc.deinit();
    defer photo.plan.deinit();
    defer if (photo.before_plan) |*bp| bp.deinit();
    defer photo.decoded.deinit(gpa);

    const regular = try font.Font.init(font.plex.regular);
    const semibold = try font.Font.init(font.plex.semibold);
    const faces = [2]Renderer.Face{ .{ .font = &regular, .id = 0 }, .{ .font = &semibold, .id = 1 } };
    const fonts: Ui.Fonts = .{ .regular = &regular, .semibold = &semibold };

    if (png) |out| {
        var context: ?gpu.Context = if (cpu) null else try gpu.Context.init(gpa, .{ .validation = false });
        defer if (context) |*ctx| ctx.deinit();
        var developer = try Developer.init(gpa, io, if (context) |*ctx| ctx else null);
        defer developer.deinit();
        var app: App = .{ .shell = .init(gpa), .photo = &photo, .developer = &developer, .timings = timings, .sidebar = .{ .lights = photo.lights } };
        defer app.shell.deinit();
        app.shell.stripes = stripes;
        if (history_tab) app.sidebar.tab = 1;
        return writePng(gpa, io, fonts, faces, &app, theme, out, png_100);
    }

    var context: ?gpu.Context = if (cpu) null else try gpu.Context.init(gpa, .{ .validation = false });
    defer if (context) |*ctx| ctx.deinit();
    var developer = try Developer.init(gpa, io, if (context) |*ctx| ctx else null);
    defer developer.deinit();
    var app: App = .{ .shell = .init(gpa), .photo = &photo, .developer = &developer, .timings = timings, .sidebar = .{ .lights = photo.lights } };
    defer app.shell.deinit();
    app.shell.version = core.version;
    app.shell.backend = if (cpu) .cpu else .gpu;
    if (context) |*ctx| app.shell.device = ctx.deviceName();
    app.shell.setTheme(theme);
    app.shell.stripes = stripes;
    if (history_tab) app.sidebar.tab = 1;
    _ = try app.shell.tabs.add(photo.name);
    app.canvas.reset(photo.width, photo.height);

    const env: platform.wayland.Env = .{
        .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
    };
    var ui: Ui = .init(gpa, fonts, try .fromLogical(1280, 820, .one), .{});
    defer ui.deinit();
    const window = try platform.wayland.Window.open(gpa, env, .{ .title = photo.name, .width = 1280, .height = 820 });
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
    var buf: [64]platform.Event = undefined;
    while (!app.quit) {
        while (ui.needsFrame(p.now())) {
            try ui.begin(p.now());
            app.sidebar.held = false;
            try app.build(&ui);
            const out = try ui.end();
            p.setChrome(&bz_ui.shell.chrome(&ui, &app.shell));
            if (app.command) |c| {
                app.command = null;
                switch (c) {
                    .minimize => p.windowAction(.minimize),
                    .toggle_maximize => p.windowAction(.toggle_maximize),
                    .quit => app.quit = true,
                    else => std.log.info("{t}: not here yet", .{c}),
                }
            }
            if (out.changed) unshown = true;
            if (out.cursor != cursor) {
                cursor = out.cursor;
                p.setCursor(cursor);
            }
            if (app.quit) break;
        }
        if (unshown and ready) {
            r.setPhotos(developer.photos());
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
            unshown = false;
            ready = false;
        }
        if (app.quit) break;
        // A develop between frames: the screen first, then one view at a time, so input is
        // answered between them.
        var developing = false;
        if (!unshown) if (try next(&app, &ui, p.now())) |job| {
            run(&app, job, io) catch |err| {
                std.log.err("cannot develop ({t})", .{err});
                return 1;
            };
            ui.requestFrame();
            developing = true;
        };
        const timeout: ?u64 = if (developing) 0 else if (unshown and !ready) null else blk: {
            const t = ui.timeout(p.now());
            // Waiting for the view to settle.
            if (app.canvas.quiet_from > p.now()) break :blk @min(t orelse std.math.maxInt(u64), app.canvas.quiet_from - p.now());
            break :blk t;
        };
        const batch = try p.wait(&buf, timeout);
        for (batch.events) |e| if (e.kind == .frame_ready) {
            ready = true;
        };
        try ui.feed(batch.events);
    }
    return 0;
}

fn fail(comptime message: []const u8) u8 {
    std.log.err(message, .{});
    return 2;
}

/// One frame of the darkroom drawn on the CPU in a PNG, 1280 × 820: fitted with the split and the clipping
/// shown, or at 100 % around the centre.
fn writePng(gpa: std.mem.Allocator, io: std.Io, fonts: Ui.Fonts, faces: [2]Renderer.Face, app: *App, theme: bz_ui.Theme.Kind, path: []const u8, at_100: bool) !u8 {
    const width = 1280;
    const height = 820;
    app.shell.version = core.version;
    app.shell.backend = if (app.developer.device == null) .cpu else .gpu;
    app.shell.setTheme(theme);
    _ = try app.shell.tabs.add(app.photo.name);
    app.canvas.reset(app.photo.width, app.photo.height);
    var ui: Ui = .init(gpa, fonts, try .fromLogical(width, height, .one), .{});
    defer ui.deinit();
    var now: u64 = 0;
    try settle(&ui, app, now);
    if (at_100) {
        app.canvas.toggleZoom(.{ @as(f64, @floatFromInt(app.canvas.viewport[0])) / 2, @as(f64, @floatFromInt(app.canvas.viewport[1])) / 2 });
    } else {
        app.canvas.split = true;
        app.canvas.split_at = 0.4;
        app.canvas.highlights = true;
        app.canvas.shadows = true;
    }
    ui.requestFrame();
    try settle(&ui, app, now);
    var developed: u32 = 0;
    // Past the wait after the viewport is first seen.
    _ = try next(app, &ui, now);
    now += cv.settle_ns;
    while (try next(app, &ui, now)) |job| : (developed += 1) {
        try run(app, job, io);
        ui.requestFrame();
        now += 1;
        try settle(&ui, app, now);
    }
    var rr = try Renderer.init(gpa, io, .{});
    defer rr.deinit();
    // Drawn on the CPU: the GPU's photos are copied back first.
    var copy: []u32 = &.{};
    defer gpa.free(copy);
    if (app.developer.photos()) |photos| switch (photos) {
        .cpu => rr.setPhotos(photos),
        .gpu => |b| {
            copy = try gpa.alloc(u32, @intCast(b.size / 4));
            try app.developer.device.?.context.download(b, 0, std.mem.sliceAsBytes(copy));
            rr.setPhotos(.{ .cpu = copy });
        },
    };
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
    std.log.info("{s}: {d} develops", .{ path, developed });
    return 0;
}

fn settle(ui: *Ui, app: *App, now: u64) !void {
    var n: u32 = 0;
    while (ui.needsFrame(now) and n < 32) : (n += 1) {
        try ui.begin(now);
        app.sidebar.held = false;
        try app.build(ui);
        _ = try ui.end();
    }
}
