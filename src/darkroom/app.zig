//! The darkroom program (`bayerz darkroom [FILE...]`): photos in tabs, each read by the
//! sandboxed decoder, its edit from its sidecar, developed on the GPU at the size it takes on
//! screen, straight into the buffer the interface is drawn from (`--cpu`: all on the CPU).
//! Ctrl+O (or the gear menu) shows the desktop's own file dialog, through its portal; a
//! desktop without one gets the Library, a list of the folder's RAW photos and folders: a
//! double click opens a photo in a tab (or shows its tab), a folder goes in.
//! On a photo: fit, 100 % (Z, a double click), the wheel and a pinch zoom, a drag pans; J
//! shows the clipped highlights, Shift+J the clipped shadows, \ the picture before the edit
//! (held: a peek), Y before and after: split by a line you drag (down the photo, then across
//! it), then two photos at the same zoom (one above the other when landscape), then off. The
//! sidebar shows a scope (histogram, waveform, RGB parade or vectorscope, picked in its
//! corner) and the modules: every change is developed as it is made and saved in the sidecar once made (a
//! drag: when let go); the white balance's picker takes a clicked or dragged area as neutral;
//! the History tab lists the changes (a click goes back), the snapshots and the variants, and
//! chooses what "before" shows; Ctrl+Z undoes, Ctrl+Shift+Z or Ctrl+Y redoes; Ctrl+Shift+C
//! copies the photo's edit and Ctrl+Shift+V pastes it on the photo shown. Tab hides the
//! bars, Ctrl+B the sidebar. `--timings` logs each develop and its phases, how soon a click is shown and any part of the window's turn over 10 ms. `--png OUT` writes
//! one frame drawn on the CPU (fitted, split down the photo or `--compare
//! vertical|horizontal|side_by_side`, the clipping shown, the scope `--scope KIND`),
//! `--png-plain OUT` fitted
//! and nothing more, `--png-100 OUT` one at
//! 100 %, `--png-library OUT` the Library once its thumbnails are made, `--png-viewer OUT` its first photo large (with `--info` its Info beside it), `--png-compare OUT` its first four photos compared, `--png-menu OUT` its first photos' menu, `--png-rename OUT` the rename sheet, `--png-tags OUT` its first four photos' tags, `--png-commands OUT` the commands' search (`--find TEXT` typed in it), `--png-history OUT` the photo as it was two changes ago, the pointer on that row, `--png-filmstrip OUT` the first photo over the filmstrip, `--png-opening OUT` the last file's tab while it is
//! read, `--png-cold OUT` the first file's tab from its thumbnail once every photo was shown
//! and let go (then it is read again and developed, timed), instead of opening a window;
//! `--history` opens the sidebar on the History tab, `--info` on the Info tab (the Library's too); `--tour MS` shows each photo's tab in
//! turn, twice, `MS` apart, then ends (to time a switch); `--drag MS` zooms the first photo to
//! 100 % and moves its exposure (`--drag-sweep KEY=FROM..TO` another value) as a slider held,
//! a step every `MS`, then lets go and ends, logging how soon each step was shown (to time a
//! held slider). The photo has air round it
//! (`--margin PX`, Settings), a backdrop of 18 % grey in every theme unless Settings choose
//! another (`--backdrop grey|theme|black|white`); A or the bar's button shows the colour
//! assessment (`--assess`): the photo in a white frame (`--frame PCT` of the shorter side) on
//! 18 % grey.
//! Photos are read one at a time on a thread of their own, each tab there at once with a
//! busy mark; views are developed on another, so the window always answers. Only the photo
//! shown and the last few seen keep their RAW in memory (`--memory MIB` all of them together,
//! 1024 by default); the others keep their edit and a thumbnail, shown at once when their tab
//! is, while the RAW is read again.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bz_core");
const font = @import("bz_font");
const codec = @import("bz_codec");
const platform = @import("bz_platform");
const gpu = @import("bz_gpu");
const present = @import("bz_present");
const render = @import("bz_render");
const isolate = @import("bz_isolate");
const Facts = @import("bz_describe").Facts;
const kernels = @import("bz_kernels");
const raw = @import("bz_raw");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const edit = @import("bz_edit");
const ModulePresets = edit.ModulePresets;
const bz_ui = @import("bz_ui");
const palette = bz_ui.palette;
const module_words = @import("words.zig");
const Developer = @import("Developer.zig");
const Document = @import("Document.zig");
const sidebar_mod = @import("sidebar.zig");
const retouch_ui = @import("retouch.zig");
const history = @import("history.zig");
const Library = @import("Library.zig");
const Places = @import("Places.zig");
const PairTimes = @import("PairTimes.zig");
const Thumbnails = @import("Thumbnails.zig");
const grid_view = @import("grid.zig");
const shot = @import("shot.zig");
const own_presets_ui = @import("own_presets.zig");
const updating = @import("updating.zig");
const crash_report = @import("crash_report.zig");
const unsupported = @import("unsupported.zig");
const chosen_panel = @import("chosen.zig");
const photo_info = @import("photo_info.zig");
const Viewer = @import("viewer.zig");
const days = @import("days.zig");
const filing = @import("filing.zig");
const rating = @import("rating.zig");
const tagging = @import("tagging.zig");
const filterbar = @import("filterbar.zig");
const sources_list = @import("sources.zig");
const filmstrip = @import("filmstrip.zig");
const crumbs = @import("crumbs.zig");
const Rating = edit.Sidecar.Rating;
const lib_files = bz_library.files;
const bz_library = @import("bz_library");
const Lane = @import("Lane.zig").Lane;
const tiers = @import("tiers.zig");
const settings = @import("settings.zig");
const exporting_ui = @import("exporting.zig");
const Exports = @import("Exports.zig");
const logging = @import("logging.zig");
const log_copy = @import("log_copy.zig");
const detail = logging.detail;
const bz_export = @import("bz_export");
const bz_dist = @import("bz_dist");
const Allocator = std.mem.Allocator;
const Renderer = render.Renderer;
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const w = bz_ui.widgets;
const cv = bz_ui.canvas;
const Sidebar = sidebar_mod.Sidebar;
const Thumbs = sidebar_mod.Thumbs;
const LookThumbs = sidebar_mod.LookThumbs;
const Grading = modules.colour_grading;
const dbus = platform.dbus;

/// What the bar calls the mask of instance `key`: its label, else its name.
fn maskName(doc: *const Document, key: sidebar_mod.Key) []const u8 {
    const k = modules.Edit.parseKey(key.slice(), null) catch return key.slice();
    const inst = doc.edit.find(k.module, k.instance) orelse return key.slice();
    return if (inst.label.len != 0) inst.label else inst.name;
}

pub const usage = "[FILE...] [--cpu] [--timings] [--memory MIB] [--language auto|en|it] [--theme light|medium|dark] [--library-view grid|rows|columns] [--no-names] [--zoom] [--section look|darkroom|library|exports|log] [--folders tree|pinned] [--filter LINE] [--stripes] [--assess] [--frame PCT] [--margin PX] [--interface-size PCT] [--density normal|compact] [--sidebar-side right|left] [--filmstrip-size PX] [--backdrop grey|theme|black|white] [--history | --info | --masks] [--compare vertical|horizontal|side_by_side] [--scope histogram|waveform|parade|vectorscope] [--mask INSTANCE] [--open INSTANCE[,INSTANCE] [--shape N] [--panel]] [--tool crop|straighten|retouch] [--export] [--place FOLDER] [--timeline] [--tour MS] [--drag MS [--drag-sweep KEY=FROM..TO]] [--png[-plain|-100|-library|-viewer|-compare|-menu|-rename|-tags|-settings|-opening|-cold|-filmstrip|-exports|-export-batch|-commands|-history|-updates|-report] OUT] [--find TEXT]";

/// What the program needs from its environment.
pub const Env = struct {
    wayland_display: ?[]const u8 = null,
    xdg_runtime_dir: ?[]const u8 = null,
    dbus_session_bus_address: ?[]const u8 = null,
    home: ?[]const u8 = null,
    /// Bayerz's own folder (`$XDG_CONFIG_HOME/bayerz`, else `~/.config/bayerz`), absolute;
    /// null: settings are not kept.
    config_dir: ?[]const u8 = null,
    /// Bayerz's data folder (`$XDG_DATA_HOME/bayerz`, else `~/.local/share/bayerz`), absolute;
    /// null: the Library's index is not kept.
    data_dir: ?[]const u8 = null,
    /// Bayerz's cache folder (`$XDG_CACHE_HOME/bayerz`, else `~/.cache/bayerz`), absolute;
    /// null: thumbnails are not kept.
    cache_dir: ?[]const u8 = null,
    /// Bayerz's state folder (`$XDG_STATE_HOME/bayerz`, else `~/.local/state/bayerz`), absolute;
    /// null: no log is kept.
    state_dir: ?[]const u8 = null,
    /// The user's name, left out of a copy of the log.
    user: ?[]const u8 = null,
    /// The language the locale asks for (`LC_ALL`, `LC_MESSAGES`, `LANG`, `LANGUAGE`).
    language: Language = .english,
    /// What an update needs.
    update: bz_dist.update.Source = .{},
};

/// A photo open in a tab, and what is made of it.
/// Where a photo's camera colours can be read.
const Camera = union(enum) {
    none,
    /// The camera's JPEG beside the RAW: its path (owned).
    file: []u8,
    /// The largest JPEG inside the RAW.
    embedded,

    /// The smallest embedded JPEG worth measuring: its longer side.
    const min_side = 1024;

    fn deinit(c: *Camera, gpa: Allocator) void {
        if (c.* == .file) gpa.free(c.file);
        c.* = .none;
    }
};

const Photo = struct {
    gpa: Allocator,
    /// Absolute.
    path: []const u8,
    name: []const u8,
    /// The RAW; null while the photo is cold (let go to save memory, read again when shown).
    decoded: ?isolate.Isolation.Decoded,
    /// The edit, kept in the sidecar.
    doc: Document,
    width: u32,
    height: u32,
    canvas: cv.Canvas = .{},
    sidebar: Sidebar,
    /// Of the edit's preview, once developed (owned).
    scopes: ?*bz_ui.scopes.Data = null,
    /// The last preview of the edit made small, shown at once when the tab is.
    thumb: ?Developer.Thumb = null,
    /// What the masks' thumbnails are read on, kept between readings (touched by the
    /// developing lane only while it reads them; goes with the RAW).
    thumb_base: ?kernels.develop.ThumbBase = null,
    /// What the file says about the shot; null when it could not be read. Kept while cold.
    facts: ?Facts = null,
    /// The point of the history on the canvas (`lookAt`): the words over it, its key.
    peek_words: std.ArrayList(u8) = .empty,
    peek_key: ?u64 = null,
    /// When it was last shown, as the program counts (0: never).
    seen: u64 = 0,
    /// When it was last shown, and whether its RAW had to be read again (`--timings`).
    shown_at: ?std.Io.Timestamp = null,
    shown_cold: bool = false,
    /// Where the camera's own colours can be read, for a grading's Match.
    camera: Camera = .none,
    /// The camera's picture as spots are placed on it (kept while cold).
    sensor_shape: kernels.develop.Placing.Shape = .{},

    /// Reads the RAW at `path` (resolved) through the pool, and what the file says about the
    /// shot into `facts` when given. On the opening lane.
    fn read(gpa: Allocator, io: std.Io, pool: *isolate.Pool, path: []const u8, report: *isolate.Pool.Report, facts: ?*?Facts, camera: ?*Camera) !isolate.Isolation.Decoded {
        const handle = try std.Io.Dir.cwd().openFile(io, path, .{});
        defer handle.close(io);
        if (facts) |f| f.* = try factsOf(gpa, pool, handle, path);
        errdefer if (facts) |f| if (f.*) |*x| x.deinit();
        if (camera) |c| c.* = try cameraOf(gpa, io, pool, handle, path);
        errdefer if (camera) |c| c.deinit(gpa);
        const decoded = try pool.decode(gpa, handle, report);
        _ = pool.stop();
        return decoded;
    }

    /// Where the camera's own colours can be read: its JPEG beside the RAW (same name), else
    /// the largest JPEG inside the RAW when it is large enough to measure.
    fn cameraOf(gpa: Allocator, io: std.Io, pool: *isolate.Pool, handle: std.Io.File, path: []const u8) Allocator.Error!Camera {
        const stem = path[0 .. path.len - std.fs.path.extension(path).len];
        for ([_][]const u8{ ".JPG", ".jpg", ".JPEG", ".jpeg" }) |ext| {
            const candidate = try std.mem.concat(gpa, u8, &.{ stem, ext });
            if (std.Io.Dir.cwd().access(io, candidate, .{})) |_| return .{ .file = candidate } else |_| gpa.free(candidate);
        }
        var report: isolate.Pool.Report = .{};
        const p = (pool.preview(gpa, handle, &report) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .none,
        }) orelse return .none;
        return if (@max(p.width, p.height) >= Camera.min_side) .embedded else .none;
    }

    /// The file's facts through the pool; null, said in the log, when they cannot be had.
    fn factsOf(gpa: Allocator, pool: *isolate.Pool, handle: std.Io.File, path: []const u8) Allocator.Error!?Facts {
        var report: isolate.Pool.Report = .{};
        var doc = pool.describe(gpa, handle, .{ .json = true }, &report) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                std.log.warn("{s}: what the file says about the shot cannot be read ({t})", .{ path, err });
                return null;
            },
        };
        defer doc.deinit(gpa);
        return Facts.read(gpa, doc.bytes) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidDocument => {
                std.log.warn("{s}: what the file says about the shot cannot be read (not a summary)", .{path});
                return null;
            },
        };
    }

    /// Reads the RAW at `path` (any form) through the pool, its edit from its sidecar.
    /// On a decoder's failure, `report` says why. On the opening lane.
    fn load(gpa: Allocator, io: std.Io, pool: *isolate.Pool, path_in: []const u8, report: *isolate.Pool.Report) !*Photo {
        const path = try std.Io.Dir.cwd().realPathFileAlloc(io, path_in, gpa);
        defer gpa.free(path);
        var facts: ?Facts = null;
        var camera: Camera = .none;
        var decoded = try read(gpa, io, pool, path, report, &facts, &camera);
        errdefer decoded.deinit(gpa);
        errdefer if (facts) |*f| f.deinit();
        errdefer camera.deinit(gpa);
        const p = try gpa.create(Photo);
        errdefer gpa.destroy(p);
        const owned = try gpa.dupe(u8, path);
        errdefer gpa.free(owned);
        var doc = try Document.open(gpa, io, std.Io.Dir.cwd(), owned);
        errdefer doc.deinit();
        if (doc.locked) |why| std.log.warn("{s}{s}: cannot be read ({s}); the edit is shown as it can be and not changed", .{ owned, edit.extension, why });
        const image = decoded.image;
        const size = image.orientation.size(image.crop.width, image.crop.height);
        p.* = .{
            .gpa = gpa,
            .path = owned,
            .name = std.fs.path.basename(owned),
            .decoded = decoded,
            .doc = doc,
            .width = size[0],
            .height = size[1],
            .sidebar = .{ .lights = try sidebar_mod.lightsOf(gpa, image), .camera_ev = sidebar_mod.cameraEv(image), .lens = image.lens, .shaded = image.shading.any(), .holds = .of(image), .photo = size },
            .facts = facts,
            .camera = camera,
            .sensor_shape = .of(image),
        };
        p.canvas.reset(p.width, p.height);
        return p;
    }

    fn destroy(p: *Photo) void {
        const gpa = p.gpa;
        p.doc.deinit();
        p.letGo();
        p.sidebar.looks.deinit(gpa);
        p.peek_words.deinit(gpa);
        if (p.thumb) |*t| t.deinit(gpa);
        if (p.scopes) |sc| gpa.destroy(sc);
        if (p.facts) |*f| f.deinit();
        p.camera.deinit(gpa);
        gpa.free(p.path);
        gpa.destroy(p);
    }

    /// Frees the RAW: the photo is cold.
    fn letGo(p: *Photo) void {
        if (p.decoded) |*d| d.deinit(p.gpa);
        p.decoded = null;
        if (p.thumb_base) |*b| b.deinit(p.gpa);
        p.thumb_base = null;
    }

    /// What its RAW takes in memory.
    fn bytes(p: *const Photo) u64 {
        const d = p.decoded orelse return 0;
        return switch (d.memory) {
            inline else => |m| m.len,
        };
    }

    fn placing(p: *const Photo) kernels.develop.Placing {
        return .from(p.sensor_shape, modules.lens.useOf(&p.doc.edit));
    }

    /// Point `at` of the camera's picture on the picture shown (fractions).
    fn sensorToShown(p: *const Photo, pl: kernels.develop.Placing, at: [2]f64) [2]f64 {
        return p.toShown(pl.upright(at));
    }

    /// Point `at` of the picture shown on the camera's picture (fractions).
    fn shownToSensor(p: *const Photo, pl: kernels.develop.Placing, at: [2]f64) [2]f64 {
        return pl.sensor(p.toPhoto(at));
    }

    /// The camera's picture, pixels.
    fn sensorSize(p: *const Photo) [2]f64 {
        return .{ @floatFromInt(@max(p.sensor_shape.width, 1)), @floatFromInt(@max(p.sensor_shape.height, 1)) };
    }

    /// Spot `sp`'s outline on the camera's picture (fractions), in `arena`.
    fn spotOutline(p: *const Photo, arena: Allocator, sp: pipe.retouch.Spot) ![][2]f64 {
        switch (sp.shape) {
            .circle => |c| {
                const size = p.sensorSize();
                const long = @max(size[0], size[1]);
                const out = try arena.alloc([2]f64, 48);
                for (out, 0..) |*q, k| {
                    const a = 2 * std.math.pi * @as(f64, @floatFromInt(k)) / 48.0;
                    q.* = .{ c.centre[0] + c.radius * long / size[0] * @cos(a), c.centre[1] + c.radius * long / size[1] * @sin(a) };
                }
                return out;
            },
            .path => {
                const ks = try modules.plan.kernelSpots(arena, &.{sp});
                const segs = ks[0].shape.path;
                // At most 256 points: enough to see its shape.
                const stride = @max(1, segs.len / 256);
                const out = try arena.alloc([2]f64, (segs.len + stride - 1) / stride);
                for (out, 0..) |*q, k| q.* = .{ segs[k * stride][0], segs[k * stride][1] };
                return out;
            },
        }
    }

    /// The spot's middle on the camera's picture: a disc's centre, a path's nodes' average.
    fn spotMiddle(sp: pipe.retouch.Spot) [2]f64 {
        switch (sp.shape) {
            .circle => |c| return .{ c.centre[0], c.centre[1] },
            .path => |nodes| {
                var sum: [2]f64 = .{ 0, 0 };
                for (nodes) |n| sum = .{ sum[0] + n.at[0], sum[1] + n.at[1] };
                const n: f64 = @floatFromInt(@max(nodes.len, 1));
                return .{ sum[0] / n, sum[1] / n };
            },
        }
    }

    /// Retouching's spots as marks over the picture shown, in `arena`.
    fn spotMarks(p: *const Photo, arena: Allocator) ![]cv.SpotMark {
        const spots = retouch_ui.spotsOf(&p.doc);
        const pl = p.placing();
        const out = try arena.alloc(cv.SpotMark, spots.len);
        for (spots, out, 0..) |sp, *m, i| {
            const pts = try p.spotOutline(arena, sp);
            const shown = try arena.alloc([2]f64, pts.len);
            const source = try arena.alloc([2]f64, pts.len);
            for (pts, shown, source) |q, *a, *b| {
                a.* = p.sensorToShown(pl, q);
                b.* = p.sensorToShown(pl, .{ q[0] + sp.source[0], q[1] + sp.source[1] });
            }
            m.* = .{ .outline = shown, .source = source, .chosen = p.sidebar.spot == i };
        }
        return out;
    }

    /// What a press, a drag or the wheel on the photo did to the spots (`f`: physical pixels
    /// per logical one).
    fn spotEvent(p: *Photo, arena: Allocator, ev: cv.SpotEvent, f: f64) !void {
        const s = &p.sidebar;
        const spots = retouch_ui.spotsOf(&p.doc);
        const pl = p.placing();
        const round = struct {
            fn of(v: f64) f32 {
                return @floatCast(@round(v * 1e6) / 1e6);
            }
        }.of;
        switch (ev) {
            .pick => |i| {
                s.spot = i;
                if (i < spots.len) if (spots[i].shape == .circle) {
                    s.spot_radius = spots[i].shape.circle.radius;
                };
            },
            .moved => |m| {
                if (m.index >= spots.len) return;
                var sp = spots[m.index];
                const mid = spotMiddle(sp);
                const from = if (m.part == .spot) mid else .{ mid[0] + sp.source[0], mid[1] + sp.source[1] };
                const at = p.sensorToShown(pl, from);
                const to = p.shownToSensor(pl, .{ at[0] + m.by[0], at[1] + m.by[1] });
                const d = [2]f64{ to[0] - from[0], to[1] - from[1] };
                if (m.part == .spot) {
                    switch (sp.shape) {
                        .circle => |*c| c.centre = .{ round(std.math.clamp(c.centre[0] + d[0], 0, 1)), round(std.math.clamp(c.centre[1] + d[1], 0, 1)) },
                        .path => |nodes| {
                            const moved = try arena.dupe(pipe.mask.Node, nodes);
                            for (moved) |*n| n.at = .{ round(std.math.clamp(n.at[0] + d[0], 0, 1)), round(std.math.clamp(n.at[1] + d[1], 0, 1)) };
                            sp.shape = .{ .path = moved };
                        },
                    }
                    // The source stays where it was on the photo.
                    sp.source = .{ round(std.math.clamp(sp.source[0] - d[0], -1, 1)), round(std.math.clamp(sp.source[1] - d[1], -1, 1)) };
                } else sp.source = .{ round(std.math.clamp(sp.source[0] + d[0], -1, 1)), round(std.math.clamp(sp.source[1] + d[1], -1, 1)) };
                s.spot = m.index;
                try p.setSpot(m.index, sp);
            },
            .resize => |r| {
                if (r.index >= spots.len) return;
                var sp = spots[r.index];
                const k: f64 = std.math.pow(f64, 1.15, r.steps);
                switch (sp.shape) {
                    .circle => |*c| {
                        c.radius = round(std.math.clamp(c.radius * k, 0.0005, pipe.retouch.max_radius));
                        s.spot_radius = c.radius;
                    },
                    .path => |nodes| {
                        const mid = spotMiddle(sp);
                        const scaled = try arena.dupe(pipe.mask.Node, nodes);
                        for (scaled) |*n| n.* = .{
                            .at = .{ round(std.math.clamp(mid[0] + (n.at[0] - mid[0]) * k, 0, 1)), round(std.math.clamp(mid[1] + (n.at[1] - mid[1]) * k, 0, 1)) },
                            .in = .{ round(n.in[0] * k), round(n.in[1] * k) },
                            .out = .{ round(n.out[0] * k), round(n.out[1] * k) },
                        };
                        sp.shape = .{ .path = scaled };
                    },
                }
                s.spot = r.index;
                try p.setSpot(r.index, sp);
            },
            .place => |at| {
                if (s.spot_busy or s.spot_pending != null) return;
                const c = p.shownToSensor(pl, at);
                s.spot_pending = .{ .circle = .{ .centre = .{ round(std.math.clamp(c[0], 0, 1)), round(std.math.clamp(c[1], 0, 1)) }, .radius = s.spot_radius }, .mode = s.spot_mode };
            },
            .drawn => {
                defer p.canvas.trail_len = 0;
                if (s.spot_busy or s.spot_pending != null) return;
                var buf: [cv.max_path_nodes]bz_ui.path.Node = undefined;
                const nodes = p.canvas.drawnNodes(f, &buf);
                if (nodes.len < 3) return;
                var pending: retouch_ui.Pending = .{ .mode = s.spot_mode, .len = @intCast(nodes.len) };
                for (nodes, pending.nodes[0..nodes.len]) |n, *o| {
                    const a = p.shownToSensor(pl, n.at);
                    const i = p.shownToSensor(pl, .{ n.at[0] + n.in[0], n.at[1] + n.in[1] });
                    const u = p.shownToSensor(pl, .{ n.at[0] + n.out[0], n.at[1] + n.out[1] });
                    const at: [2]f32 = .{ round(std.math.clamp(a[0], 0, 1)), round(std.math.clamp(a[1], 0, 1)) };
                    o.* = .{ .at = at, .in = .{ round(i[0] - a[0]), round(i[1] - a[1]) }, .out = .{ round(u[0] - a[0]), round(u[1] - a[1]) } };
                    // A corner stays one.
                    if (n.isCorner()) {
                        o.in = .{ 0, 0 };
                        o.out = .{ 0, 0 };
                    }
                }
                s.spot_pending = pending;
            },
        }
    }

    /// Spot `index` becomes `sp` (one entry); an edit that cannot change is left as it is.
    fn setSpot(p: *Photo, index: usize, sp: pipe.retouch.Spot) !void {
        p.doc.setSpot(index, sp) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {},
        };
    }

    /// The source found for the spot waiting (or one beside it): the spot added, chosen.
    fn sourceFound(p: *Photo, t: *const Developing) !void {
        const s = &p.sidebar;
        s.spot_busy = false;
        const found = t.found;
        s.spot_note = if (found == null) .retouch_no_source else null;
        const src = if (found) |q| [2]f32{ @floatCast(@round(q[0] * 1e6) / 1e6), @floatCast(@round(q[1] * 1e6) / 1e6) } else t.pending.fallback(p.sensorSize());
        const n = retouch_ui.spotsOf(&p.doc).len;
        if (n >= pipe.retouch.max_spots) {
            s.spot_note = .retouch_too_many;
            return;
        }
        p.doc.setSpot(n, t.pending.spot(src)) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return,
        };
        s.spot = n;
    }

    /// What the photo shows of itself: the edit's crop, fitted; with the crop tool on, all of
    /// it turned.
    fn shownCrop(p: *const Photo) kernels.crop.Crop {
        return p.sidebar.shownCrop(&p.doc).fitted(p.width, p.height);
    }

    /// The size of the picture shown (upright pixels).
    fn shownSize(p: *const Photo) [2]u32 {
        return p.shownCrop().size(p.width, p.height);
    }

    /// Point `at` of the picture shown (fractions) on the whole upright photo (fractions).
    fn toPhoto(p: *const Photo, at: [2]f64) [2]f64 {
        const c = p.shownCrop();
        if (c.isWhole()) return at;
        const sz = c.size(p.width, p.height);
        const q = c.toPicture(p.width, p.height, .{ at[0] * @as(f64, @floatFromInt(sz[0])), at[1] * @as(f64, @floatFromInt(sz[1])) });
        return .{ q[0] / @as(f64, @floatFromInt(p.width)), q[1] / @as(f64, @floatFromInt(p.height)) };
    }

    /// Point `at` of the whole upright photo (fractions) on the picture shown (fractions).
    fn toShown(p: *const Photo, at: [2]f64) [2]f64 {
        const c = p.shownCrop();
        if (c.isWhole()) return at;
        const sz = c.size(p.width, p.height);
        const q = c.fromPicture(p.width, p.height, .{ at[0] * @as(f64, @floatFromInt(p.width)), at[1] * @as(f64, @floatFromInt(p.height)) });
        return .{ q[0] / @as(f64, @floatFromInt(sz[0])), q[1] / @as(f64, @floatFromInt(sz[1])) };
    }

    /// A mark on the picture shown, on the whole photo (an area: the box that holds it, within
    /// the photo).
    fn pickOnPhoto(p: *const Photo, pick: cv.Pick) cv.Pick {
        switch (pick) {
            .point => |at| return .{ .point = p.toPhoto(at) },
            .area => |a| {
                var lo = [2]f64{ 1, 1 };
                var hi = [2]f64{ 0, 0 };
                for ([_][2]f64{ .{ a[0], a[1] }, .{ a[0] + a[2], a[1] }, .{ a[0], a[1] + a[3] }, .{ a[0] + a[2], a[1] + a[3] } }) |q| {
                    const r = p.toPhoto(q);
                    lo = .{ @min(lo[0], r[0]), @min(lo[1], r[1]) };
                    hi = .{ @max(hi[0], r[0]), @max(hi[1], r[1]) };
                }
                lo = .{ std.math.clamp(lo[0], 0, 1), std.math.clamp(lo[1], 0, 1) };
                hi = .{ std.math.clamp(hi[0], lo[0], 1), std.math.clamp(hi[1], lo[1], 1) };
                return .{ .area = .{ lo[0], lo[1], hi[0] - lo[0], hi[1] - lo[1] } };
            },
        }
    }

    /// A line guide between the whole photo and the picture shown (`to_shown`, or back):
    /// its centre moved, turned with the picture, its band of the shown picture's longer side.
    fn lineBetween(p: *const Photo, l: cv.Line, to_shown: bool) cv.Line {
        const c = p.shownCrop();
        if (c.isWhole()) return l;
        const sz = c.size(p.width, p.height);
        const whole: f64 = @floatFromInt(@max(p.width, p.height));
        const shown: f64 = @floatFromInt(@max(sz[0], sz[1]));
        var out = l;
        if (to_shown) {
            out.centre = p.toShown(l.centre);
            out.angle = l.angle + c.angle;
            out.band = l.band * whole / shown;
        } else {
            out.centre = p.toPhoto(l.centre);
            out.angle = l.angle - c.angle;
            if (out.angle > 180) out.angle -= 360;
            if (out.angle <= -180) out.angle += 360;
            out.band = l.band * shown / whole;
        }
        return out;
    }

    /// An oval guide (a mask's ellipse) between the whole photo and the picture shown
    /// (`to_shown`, or back): its centre moved, turned with the picture, its axes over the
    /// other picture's sides.
    fn ovalBetween(p: *const Photo, o: cv.Oval, to_shown: bool) cv.Oval {
        const c = p.shownCrop();
        if (c.isWhole()) return o;
        const sz = c.size(p.width, p.height);
        const wd: f64 = @floatFromInt(@max(p.width, 1));
        const ht: f64 = @floatFromInt(@max(p.height, 1));
        const sw: f64 = @floatFromInt(@max(sz[0], 1));
        const sh: f64 = @floatFromInt(@max(sz[1], 1));
        var out = o;
        if (to_shown) {
            out.centre = p.toShown(o.centre);
            out.angle = o.angle + c.angle;
            out.axes = .{ o.axes[0] * wd / sw, o.axes[1] * ht / sh };
        } else {
            out.centre = p.toPhoto(o.centre);
            out.angle = o.angle - c.angle;
            out.axes = .{ o.axes[0] * sw / wd, o.axes[1] * sh / ht };
        }
        if (out.angle > 180) out.angle -= 360;
        if (out.angle <= -180) out.angle += 360;
        return out;
    }

    /// A path guide (a mask's) between the whole photo and the picture shown (`to_shown`, or
    /// back): each node and handle's tip moved, so it turns with the picture.
    fn pathBetween(p: *const Photo, g: cv.PathGuide, to_shown: bool) cv.PathGuide {
        if (p.shownCrop().isWhole()) return g;
        var out = g;
        const map = struct {
            fn at(ph: *const Photo, q: [2]f64, shown: bool) [2]f64 {
                return if (shown) ph.toShown(q) else ph.toPhoto(q);
            }
        }.at;
        for (g.nodes[0..g.len], out.nodes[0..g.len]) |n, *o| {
            const a = map(p, n.at, to_shown);
            const i = map(p, .{ n.at[0] + n.in[0], n.at[1] + n.in[1] }, to_shown);
            const u = map(p, .{ n.at[0] + n.out[0], n.at[1] + n.out[1] }, to_shown);
            o.* = .{ .at = a, .in = .{ i[0] - a[0], i[1] - a[1] }, .out = .{ u[0] - a[0], u[1] - a[1] } };
            // A corner stays one.
            if (n.isCorner()) {
                o.in = .{ 0, 0 };
                o.out = .{ 0, 0 };
            }
        }
        return out;
    }

    /// The white balance of the instance whose picker marked the photo, from the mark.
    fn pickWhite(photo: *Photo, pick: cv.Pick) !void {
        const key = photo.sidebar.picker orelse return;
        const decoded = photo.decoded orelse return;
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
        const tt = wp.pickedLight(decoded.image, area, modules.lens.useOf(&photo.doc.edit)) catch |err| {
            photo.sidebar.note = switch (err) {
                error.Unreadable, error.Outside => .pick_white_unreadable,
                error.NoCalibration, error.NoLight => .pick_white_failed,
            };
            return;
        };
        const p = modules.white_balance.pickedOf(tt.kelvin, tt.tint);
        var buf: [2][96]u8 = undefined;
        const keys = [2][]const u8{
            try std.fmt.bufPrint(&buf[0], "{s}.temperature", .{key.slice()}),
            try std.fmt.bufPrint(&buf[1], "{s}.tint", .{key.slice()}),
        };
        const values = [2]f32{ p.temperature, p.tint };
        for (keys, values) |k, v| {
            var vb: [64]u8 = undefined;
            var wr: std.Io.Writer = .fixed(&vb);
            try pipe.param.writeFloat(&wr, v);
            photo.doc.change(k, wr.buffered()) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return,
            };
        }
        photo.sidebar.note = if (p.clamped) .pick_white_clamped else null;
        std.log.info("picked: {s} {d} K, tint {d}", .{ key.slice(), p.temperature, p.tint });
    }

    /// The mask of the instance whose mask picker marked the photo, its ranges read from the
    /// marked area as that mask reads the picture (developed up to it, on this thread).
    fn pickMask(photo: *Photo, io: std.Io, pick: cv.Pick) !void {
        const key = photo.sidebar.mask_picker orelse return;
        const decoded = photo.decoded orelse return;
        const image = decoded.image;
        const wp = kernels.white_point;
        var area: [4]f64 = switch (pick) {
            .area => |a| a,
            .point => |pt| wp.pointArea(std.math.clamp(pt[0], wp.point_size / 2, 1 - wp.point_size / 2), std.math.clamp(pt[1], wp.point_size / 2, 1 - wp.point_size / 2)),
        };
        if (area[2] < wp.point_size / 4 or area[3] < wp.point_size / 4) area = wp.pointArea(
            std.math.clamp(area[0] + area[2] / 2, wp.point_size / 2, 1 - wp.point_size / 2),
            std.math.clamp(area[1] + area[3] / 2, wp.point_size / 2, 1 - wp.point_size / 2),
        );
        const sample = sidebar_mod.sampleArea(photo.gpa, io, image, &photo.doc, key.slice(), area) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => null,
        } orelse {
            photo.sidebar.mask_note = .mask_pick_failed;
            return;
        };
        const k = modules.Edit.parseKey(key.slice(), null) catch return;
        const inst = photo.doc.edit.find(k.module, k.instance) orelse return;
        const now = sidebar_mod.Parametric.of(inst.*) orelse sidebar_mod.Parametric{ .refine = inst.refine, .opacity = inst.opacity };
        const m = now.fromSample(sample);
        var parts: [sidebar_mod.Parametric.max_parts]pipe.mask.Component = undefined;
        photo.doc.changeMask(key.slice(), m.components(&parts), m.refine, m.opacity) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return,
        };
        photo.sidebar.mask_note = null;
        std.log.info("mask picked: {s} L {d:.0}-{d:.0}, chroma {d:.0}-{d:.0}", .{ key.slice(), sample.lightness[0], sample.lightness[1], sample.chroma[0], sample.chroma[1] });
    }

    /// A press on the photo while an equalizer adjusts on it: the colour under it read as that
    /// equalizer reads the picture, and the node of its chosen curve at that colour taken (a
    /// free one placed there) for the drag that follows.
    fn adjustColour(photo: *Photo, io: std.Io, at: [2]f64) !void {
        const s = &photo.sidebar;
        const key = s.ceq_adjuster orelse return;
        const decoded = photo.decoded orelse return;
        const wp = kernels.white_point;
        const area = wp.pointArea(std.math.clamp(at[0], wp.point_size / 2, 1 - wp.point_size / 2), std.math.clamp(at[1], wp.point_size / 2, 1 - wp.point_size / 2));
        s.ceq_drag = null;
        const sample = sidebar_mod.sampleArea(photo.gpa, io, decoded.image, &photo.doc, key.slice(), area) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => null,
        } orelse {
            s.ceq_note = .ceq_adjust_failed;
            return;
        };
        const span = sample.hue orelse {
            s.ceq_note = .ceq_grey;
            return;
        };
        const h = @mod((span[0] + span[1]) / 2, 360);
        const k = modules.Edit.parseKey(key.slice(), null) catch return;
        const inst = photo.doc.edit.find(k.module, k.instance) orelse return;
        const E = modules.colour_equalizer;
        const p = switch (inst.params) {
            .colour_equalizer => |q| q,
            else => return,
        };
        const curve: E.Curve = @fromBackingInt(@intCast(@min(s.ceq_curve, 2)));
        const n = sidebar_mod.ceqNodeFor(p, curve, h) orelse return;
        const was = E.node(p, curve, n);
        const used = E.used(p, curve, n);
        s.ceq_drag = .{ .key = key, .curve = curve, .node = n, .at = if (used) was.at else @round(h), .width = was.width, .start = if (used) was.value else 0 };
        s.ceq_node = n;
        s.ceq_marker = h;
        s.ceq_note = null;
    }

    /// A press on the photo while a colour grading grades on it: the brightness under it read
    /// as that grading reads the picture, its zone chosen, the drag that follows set up.
    fn gradeAt(photo: *Photo, io: std.Io, at: [2]f64) !void {
        const s = &photo.sidebar;
        const key = s.cg_grader orelse return;
        const decoded = photo.decoded orelse return;
        const wp = kernels.white_point;
        const area = wp.pointArea(std.math.clamp(at[0], wp.point_size / 2, 1 - wp.point_size / 2), std.math.clamp(at[1], wp.point_size / 2, 1 - wp.point_size / 2));
        s.cg_drag = null;
        const sample = sidebar_mod.sampleArea(photo.gpa, io, decoded.image, &photo.doc, key.slice(), area) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => null,
        } orelse {
            s.cg_note = .cg_grade_failed;
            return;
        };
        const k = modules.Edit.parseKey(key.slice(), null) catch return;
        const inst = photo.doc.edit.find(k.module, k.instance) orelse return;
        const p = switch (inst.params) {
            .colour_grading => |q| q,
            else => return,
        };
        const G = modules.colour_grading;
        const zone = G.zoneAt(p, (sample.lightness[0] + sample.lightness[1]) / 2);
        const v = G.zone(p, zone);
        s.cg_zone = @backingInt(zone);
        s.cg_drag = .{ .key = key, .zone = zone, .saturation = v.saturation, .brilliance = v.brilliance };
        s.cg_note = null;
    }

    /// The masked denoises' shares read (`Kind.shares`) for the edit's generation `t.edit`.
    fn sharesRead(photo: *Photo, t: *const Developing) !void {
        t.shares catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                std.log.err("masked denoise shares: {t}", .{err});
                // Not asked again for this generation; nothing said.
                photo.sidebar.shares = .{ .generation = t.edit };
                return;
            },
        };
        const plan = &t.plan.?;
        const sh = &photo.sidebar.shares;
        sh.rename(plan.denoised_names);
        @memcpy(sh.values[0..sh.len], t.share_values[0..sh.len]);
        sh.key = plan.options.making().key();
        sh.generation = t.edit;
    }

    /// The masks' thumbnails read (`Kind.thumbs`) for the edit's generation `t.edit`.
    fn thumbsRead(photo: *Photo, t: *const Developing) !void {
        const job = t.thumbs.?;
        const th = &photo.sidebar.thumbs;
        job.result catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                std.log.err("mask thumbnails: {t}", .{err});
                // Not asked again for this generation; the soft discs stay.
                th.generation = t.edit;
                return;
            },
        };
        th.len = job.n;
        th.size = job.size;
        @memcpy(th.keys[0..job.n], job.keys[0..job.n]);
        @memcpy(th.sums[0..job.n], job.sums[0..job.n]);
        @memcpy(th.values[0..job.n], job.values[0..job.n]);
        th.generation = t.edit;
    }

    /// A black and white's looks read (`Kind.looks`): kept for its layer, or, failed, not asked
    /// again for this edit.
    fn looksRead(photo: *Photo, t: *const Developing) !void {
        const lt = &photo.sidebar.looks;
        lt.deinit(photo.gpa);
        lt.key = .{};
        // A job that found no layer: nothing more to read until the edit changes.
        const job = t.looks orelse return;
        lt.key = job.key;
        lt.sum = job.sum;
        job.result catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                std.log.err("black and white looks: {t}", .{err});
                return;
            },
        };
        lt.size = job.size;
        lt.pixels = job.pixels;
        job.pixels = &.{};
    }

    /// A press on the photo while a black and white adjusts on it: the colour under it read as
    /// that layer reads the picture, the two colours nearest its hue taken for the drag.
    fn bwAt(photo: *Photo, io: std.Io, at: [2]f64) !void {
        const s = &photo.sidebar;
        const key = s.bw_adjuster orelse return;
        const decoded = photo.decoded orelse return;
        const wp = kernels.white_point;
        const area = wp.pointArea(std.math.clamp(at[0], wp.point_size / 2, 1 - wp.point_size / 2), std.math.clamp(at[1], wp.point_size / 2, 1 - wp.point_size / 2));
        s.bw_drag = null;
        const sample = sidebar_mod.sampleArea(photo.gpa, io, decoded.image, &photo.doc, key.slice(), area) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => null,
        } orelse {
            s.bw_note = .bw_adjust_failed;
            return;
        };
        const span = sample.hue orelse {
            s.bw_note = .bw_grey;
            return;
        };
        const h = @mod((span[0] + span[1]) / 2, 360);
        const k = modules.Edit.parseKey(key.slice(), null) catch return;
        const inst = photo.doc.edit.find(k.module, k.instance) orelse return;
        const p = switch (inst.params) {
            .black_white => |q| q,
            else => return,
        };
        const B = modules.black_white;
        const near = B.nearest(h);
        const top = @max(near[0].share, near[1].share);
        s.bw_drag = .{
            .key = key,
            .colours = .{ near[0].colour, near[1].colour },
            .weights = .{ near[0].share / top, near[1].share / top },
            .start = .{ B.colour(p, near[0].colour), B.colour(p, near[1].colour) },
        };
        s.bw_colour = @backingInt(if (near[0].share >= near[1].share) near[0].colour else near[1].colour);
        s.bw_note = null;
    }

    /// AgX's white and black found for instance `key` (`Kind.range`), into the edit.
    fn rangeFound(photo: *Photo, key: sidebar_mod.Key, outcome: Developer.Error!kernels.agx.Range) !void {
        const found = outcome catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                std.log.err("auto range: {s}: {t}", .{ key.slice(), err });
                photo.sidebar.range_note = .agx_auto_range_failed;
                return;
            },
        };
        photo.sidebar.range_note = null;
        const r = modules.agx.rangeOf(found);
        var buf: [2][96]u8 = undefined;
        const keys = [2][]const u8{
            try std.fmt.bufPrint(&buf[0], "{s}.white", .{key.slice()}),
            try std.fmt.bufPrint(&buf[1], "{s}.black", .{key.slice()}),
        };
        for (keys, [2]f32{ r.white, r.black }) |k, v| {
            var vb: [64]u8 = undefined;
            var wr: std.Io.Writer = .fixed(&vb);
            try pipe.param.writeFloat(&wr, v);
            photo.doc.change(k, wr.buffered()) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return,
            };
        }
        std.log.info("auto range: {s} white {d} EV, black {d} EV", .{ key.slice(), r.white, r.black });
        if (!photo.sidebar.held) try photo.doc.commit();
    }

    /// A grading matched (`Kind.match`): its parameters into the edit, as one entry.
    fn matchDone(photo: *Photo, job: *const MatchJob) !void {
        const s = &photo.sidebar;
        s.match_busy = null;
        s.match_note_key = job.key;
        const p = job.result catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                std.log.err("match: {s}: {t}", .{ job.key.slice(), err });
                s.match_note = if (err == error.CameraUnreadable) .cg_match_camera_failed else .cg_match_failed;
                return;
            },
        };
        const name = if (job.from == .camera) "match_camera" else "match_photo";
        photo.doc.changeParams(job.key.slice(), name, .{ .colour_grading = p }) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                s.match_note = .cg_match_failed;
                return;
            },
        };
        s.match_note = null;
        std.log.info("match: {s} from {t}: {d:.4} before, {d:.4} after", .{ job.key.slice(), job.from, job.before, job.after });
    }

    /// What "before" is called on the photo: plain for the photo unedited.
    /// The point the History tab asked in the last frame, looked at on the canvas: what is
    /// shown stays until its picture is there, so nothing blinks from row to row.
    fn lookAt(photo: *Photo, ui: *Ui) !void {
        const st = &photo.sidebar.history;
        const doc = &photo.doc;
        const c = &photo.canvas;
        // Said again by the tab while it is there.
        const asked = st.peek;
        st.peek = null;
        try doc.setPeek(asked);
        c.peeking = doc.peek_edit != null;
        if (!c.peeking) {
            // Gone to the point that was looked at: its picture stays until the edit's own.
            if (photo.peek_key) |k| if (k == doc.edit.hash() | 1 and c.before.preview != null) {
                c.after = c.before;
            };
            photo.peek_key = null;
            c.peek = null;
            return;
        }
        const layer = if (c.sharpWant() != null) c.before.sharp else c.before.preview;
        if (layer) |l| if (l.edit == doc.before_key and photo.peek_key != l.edit) {
            photo.peek_key = l.edit;
            photo.peek_words.clearRetainingCapacity();
            const name = try history.peekName(ui, doc, doc.peek.?);
            try photo.peek_words.appendSlice(photo.gpa, try ui.resolve(try ui.format(.canvas_peek, &.{name})));
        };
        c.peek = if (photo.peek_key != null) photo.peek_words.items else null;
    }

    fn beforeLabel(photo: *Photo, ui: *Ui) !?[]const u8 {
        const doc = &photo.doc;
        const name: []const u8 = switch (doc.compare) {
            .original => return null,
            .snapshot => |k| if (k < doc.sidecar.active().snapshots.items.len) try history.snapshotName(ui, doc.sidecar.active(), k) else return null,
            .variant => |*n| n.slice(),
        };
        return try ui.resolve(try ui.format(.canvas_before_named, &.{name}));
    }
};

/// A photo read on the opening lane.
const Opening = struct {
    gpa: Allocator,
    io: std.Io,
    pool: *isolate.Pool,
    /// Its tab.
    key: u64,
    /// As asked for (owned).
    path: []u8,
    /// The RAW only, of a photo open but cold (`path` resolved).
    reread: bool = false,
    timings: bool = false,
    /// The words of why it failed.
    language: Language = .english,
    outcome: union(enum) {
        photo: *Photo,
        decoded: isolate.Isolation.Decoded,
        /// Why it cannot be opened (owned).
        failed: unsupported.Failure,
        out_of_memory,
    } = .out_of_memory,

    pub fn run(t: *Opening) void {
        const start: std.Io.Timestamp = .now(t.io, .awake);
        var report: isolate.Pool.Report = .{};
        if (t.reread) {
            t.outcome = .{ .decoded = Photo.read(t.gpa, t.io, t.pool, t.path, &report, null, null) catch |err| return t.failed(err, &report) };
            if (t.timings) detail.info("{s}: read again in {d:.0} ms", .{ std.fs.path.basename(t.path), @as(f64, @floatFromInt(start.durationTo(.now(t.io, .awake)).nanoseconds)) / 1e6 });
            return;
        }
        const photo = Photo.load(t.gpa, t.io, t.pool, t.path, &report) catch |err| return t.failed(err, &report);
        t.outcome = .{ .photo = photo };
        if (t.timings) detail.info("{s}: read in {d:.0} ms", .{ photo.name, @as(f64, @floatFromInt(start.durationTo(.now(t.io, .awake)).nanoseconds)) / 1e6 });
    }

    fn failed(t: *Opening, err: anyerror, report: *const isolate.Pool.Report) void {
        if (err == error.OutOfMemory) {
            t.outcome = .out_of_memory;
            return;
        }
        const reason = report.diagnostic.reason;
        std.log.err("{s}: cannot open ({t}{s}{s})", .{ t.path, err, if (reason.len > 0) ": " else "", reason });
        const missing = err == error.Unsupported and raw.hasRawExtension(t.path);
        var buf: [256]u8 = undefined;
        // The values with it too: they go in the report.
        const said = if (missing) std.fmt.bufPrint(&buf, "{f}", .{report.diagnostic}) catch reason else reason;
        const why = if (reason.len > 0) said else plainWhy(t.language, @errorName(err));
        t.outcome = if (t.failure(why, missing)) |f| .{ .failed = f } else |_| .out_of_memory;
    }

    /// `missing`: a RAW of a kind not read yet, the camera asked of the file.
    fn failure(t: *Opening, why: []const u8, missing: bool) Allocator.Error!unsupported.Failure {
        if (!missing) return .init(t.gpa, why, null);
        const handle = std.Io.Dir.cwd().openFile(t.io, t.path, .{}) catch return .init(t.gpa, why, null);
        defer handle.close(t.io);
        var facts = try Photo.factsOf(t.gpa, t.pool, handle, t.path);
        defer if (facts) |*f| f.deinit();
        return .init(t.gpa, why, .{
            .kind = .format,
            .format = std.fs.path.extension(t.path)[1..],
            .camera = if (facts) |*f| f.get(.camera) orelse "" else "",
        });
    }

    /// Frees the path, and the outcome unless it was taken (set to `.out_of_memory`).
    fn deinit(t: *Opening) void {
        t.gpa.free(t.path);
        switch (t.outcome) {
            .photo => |p| p.destroy(),
            .decoded => |*d| d.deinit(t.gpa),
            .failed => |*f| f.deinit(t.gpa),
            .out_of_memory => {},
        }
    }
};

/// Which of the canvas's four views; or AgX's range read from the photo, or how much of it each
/// masked denoise takes.
pub const Kind = enum { preview, sharp, before_preview, before_sharp, range, shares, thumbs, looks, match, source, exported };

/// A black and white layer's looks as small pictures of the photo: the edit with the layer set
/// to each look in turn; then what was read.
const LookJob = struct {
    gpa: Allocator,
    key: sidebar_mod.Key,
    sum: u64,
    size: [2]u32,
    /// The edit the plans were made from (their masks point into it).
    edit: modules.Edit,
    plans: [LookThumbs.count]modules.plan.Plan = undefined,
    made: usize = 0,
    /// `count` pictures of `size` (owned until taken).
    pixels: []u32 = &.{},
    result: Developer.Error!void = error.Canceled,

    /// The job for layer `key` of `photo`'s edit as it is now (owned: `destroy`); null when the
    /// edit has no such layer.
    fn make(photo: *Photo, key: sidebar_mod.Key) !?*LookJob {
        const gpa = photo.gpa;
        const e = &photo.doc.edit;
        const k = modules.Edit.parseKey(key.slice(), null) catch return null;
        const inst = e.find(k.module, k.instance) orelse return null;
        if (inst.id() != .black_white) return null;
        const at = for (e.instances.items, 0..) |*i, n| {
            if (i == inst) break n;
        } else return null;
        var copy = try e.clone(gpa);
        errdefer copy.deinit(gpa);
        const job = try gpa.create(LookJob);
        job.* = .{ .gpa = gpa, .key = key, .sum = sidebar_mod.lookSum(e, at), .size = kernels.develop.coverSize(photo.decoded.?.image, LookThumbs.box), .edit = copy };
        errdefer {
            for (job.plans[0..job.made]) |*q| q.deinit();
            gpa.free(job.pixels);
            gpa.destroy(job);
        }
        const area = @as(usize, job.size[0]) * job.size[1];
        job.pixels = try gpa.alloc(u32, LookThumbs.count * area);
        const mine = job.edit.find(k.module, k.instance).?;
        for (modules.black_white.looks) |l| {
            mine.params = .{ .black_white = l.params };
            mine.enabled = true;
            job.plans[job.made] = try modules.plan.make(gpa, &job.edit);
            job.made += 1;
        }
        return job;
    }

    /// Each look developed small into the spare slot (one base for all) and read back.
    fn run(job: *LookJob, d: *Developer, slot: Developer.Slot, image: raw.SensorImage) void {
        job.result = job.read(d, slot, image);
    }

    fn read(job: *LookJob, d: *Developer, slot: Developer.Slot, image: raw.SensorImage) Developer.Error!void {
        const up = image.orientation.size(image.crop.width, image.crop.height);
        const want: cv.Want = .{ .region = .{ .width = up[0], .height = up[1] }, .width = job.size[0], .height = job.size[1] };
        const area = @as(usize, job.size[0]) * job.size[1];
        for (job.plans[0..job.made], 0..) |*p, k| {
            // The whole photo, as the look would make it.
            p.options.crop = .whole;
            const layer = try d.develop(slot, image, want, p.options);
            const words_ = try d.colours(layer);
            defer job.gpa.free(words_);
            for (job.pixels[k * area ..][0..area], words_) |*o, wd| o.* = wd | 0xff000000;
        }
    }

    fn destroy(job: *LookJob) void {
        for (job.plans[0..job.made]) |*p| p.deinit();
        job.gpa.free(job.pixels);
        job.edit.deinit(job.gpa);
        job.gpa.destroy(job);
    }
};

/// The masks' thumbnails to read: each layer's key, what its mask reads (`thumbSum`) and the
/// plan showing it; then what was read.
const ThumbJob = struct {
    /// What it was made with (the photo may be gone when it is freed).
    gpa: Allocator,
    n: usize = 0,
    keys: [Thumbs.max]sidebar_mod.Key = undefined,
    sums: [Thumbs.max]u64 = undefined,
    plans: [Thumbs.max]modules.plan.Plan = undefined,
    size: [2]u32,
    values: [Thumbs.max][Thumbs.area]u8 = undefined,
    result: kernels.develop.Error!void = error.Canceled,

    /// The job for `photo`'s edit as it is now (owned: `destroy`).
    fn make(photo: *Photo) !*ThumbJob {
        const gpa = photo.gpa;
        const job = try gpa.create(ThumbJob);
        job.* = .{ .gpa = gpa, .size = kernels.develop.thumbSize(photo.decoded.?.image, Thumbs.box) };
        errdefer job.destroy();
        const e = &photo.doc.edit;
        var at: [Thumbs.max]usize = undefined;
        const layers = sidebar_mod.thumbed(e, &at);
        for (layers) |i| {
            const inst = e.instances.items[i];
            job.plans[job.n] = try modules.plan.makeShowing(gpa, e, .{ .module = inst.id(), .name = inst.name });
            job.keys[job.n] = .of(inst);
            job.sums[job.n] = sidebar_mod.thumbSum(e, i);
            job.n += 1;
        }
        // The named masks no layer is made of: each shown by an instance made of it alone.
        var named_at: [Thumbs.max]usize = undefined;
        const named = sidebar_mod.namedThumbed(e, layers.len, &named_at);
        if (named.len != 0 and e.find(.exposure, sidebar_mod.thumb_instance) == null) {
            var with = try e.clone(gpa);
            defer with.deinit(gpa);
            const key = "exposure:" ++ sidebar_mod.thumb_instance;
            for (named) |mi| {
                const name = e.masks.items[mi].name;
                with.setInstanceMask(gpa, key, &.{.{ .op = .add, .source = .{ .named = name } }}, .{}, 1, null) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => continue,
                };
                job.plans[job.n] = try modules.plan.makeShowing(gpa, &with, .{ .module = .exposure, .name = sidebar_mod.thumb_instance });
                job.keys[job.n] = sidebar_mod.namedThumbKey(name);
                job.sums[job.n] = sidebar_mod.namedThumbSum(e, name);
                job.n += 1;
            }
        }
        return job;
    }

    fn run(job: *ThumbJob, gpa: Allocator, io: std.Io, photo: *Photo) void {
        var shows: [Thumbs.max]kernels.develop.Options = undefined;
        var outs: [Thumbs.max][]u8 = undefined;
        const area = @as(usize, job.size[0]) * job.size[1];
        for (job.plans[0..job.n], shows[0..job.n], outs[0..job.n], job.values[0..job.n]) |*p, *o, *d, *v| {
            o.* = p.options;
            d.* = v[0..area];
        }
        job.result = kernels.develop.maskThumbs(gpa, io, photo.decoded.?.image, job.size, shows[0..job.n], outs[0..job.n], &photo.thumb_base);
    }

    fn destroy(job: *ThumbJob) void {
        for (job.plans[0..job.n]) |*p| p.deinit();
        job.gpa.destroy(job);
    }
};

/// A colour grading matched to another picture's colours (`kernels.colour_match`): the photo
/// developed small without the grading and measured, a first guess, then a few rounds of
/// developing with the guess and correcting it by what it gave. On the developing lane.
const MatchJob = struct {
    gpa: Allocator,
    io: std.Io,
    /// Reads the camera's JPEG (the opening lane has its own pool).
    pool: *isolate.Pool,
    key: sidebar_mod.Key,
    from: Grading.Match,
    /// What the camera's colours are read from (owned): its JPEG, or the RAW.
    file: ?[]u8 = null,
    /// The other photo as shown (owned).
    words: ?[]u32 = null,
    /// The space the camera's pictures are in (the other photo's is sRGB, as shown).
    space: kernels.colour_match.Space = .srgb,
    /// The edit as shown when asked (owned), changed here to measure.
    edit: modules.Edit,
    result: Error!Grading.Params = error.Canceled,
    /// How far from the reference the photo was, and is once matched (`colour_match.distance`).
    before: f32 = 0,
    after: f32 = 0,

    const Error = Developer.Error || modules.plan.Error || error{ CameraUnreadable, NoInstance };
    /// The longer side the photo is developed at to be measured.
    const side = 400;
    /// Developed with a guess and corrected.
    const rounds = 3;

    fn destroy(job: *MatchJob) void {
        if (job.file) |f| job.gpa.free(f);
        if (job.words) |w_| job.gpa.free(w_);
        job.edit.deinit(job.gpa);
        job.gpa.destroy(job);
    }

    fn run(job: *MatchJob, d: *Developer, slot: Developer.Slot, image: raw.SensorImage) void {
        job.result = job.match(d, slot, image);
    }

    fn match(job: *MatchJob, d: *Developer, slot: Developer.Slot, image: raw.SensorImage) Error!Grading.Params {
        const gpa = job.gpa;
        const M = kernels.colour_match;
        const k = modules.Edit.parseKey(job.key.slice(), null) catch return error.NoInstance;
        const inst = job.edit.find(.colour_grading, k.instance) orelse return error.NoInstance;
        const p0 = switch (inst.params) {
            .colour_grading => |q| q,
            else => return error.NoInstance,
        };
        // Fitted on the whole photo, whatever its mask: what the grading does where it acts.
        const mask = inst.mask;
        const opacity = inst.opacity;
        defer {
            inst.mask = mask;
            inst.opacity = opacity;
        }
        inst.mask = &.{};
        inst.opacity = 1;
        const fades = Grading.settingsOf(p0).fades();
        const reference = job.words orelse try job.camera();
        defer if (job.words == null) gpa.free(reference);
        inst.enabled = false;
        const before = try job.develop(d, slot, image);
        defer gpa.free(before);
        // The camera's JPEG and the RAW are one scene with other tones: zones by rank.
        const space: M.Space = if (job.words == null) job.space else .srgb;
        const remap: ?M.Remap = if (job.from == .camera) .of(before, reference, space) else null;
        const ref = M.measure(reference, space, fades, if (remap) |*r| r else null);
        const start = M.measure(before, .srgb, fades, null);
        job.before = M.distance(start, ref);
        var fit = M.first(start, ref);
        var best = fit;
        var best_distance = std.math.inf(f32);
        inst.enabled = true;
        for (0..rounds) |_| {
            inst.params = .{ .colour_grading = Grading.matched(p0, fit, job.from) };
            const words_ = try job.develop(d, slot, image);
            defer gpa.free(words_);
            const got = M.measure(words_, .srgb, fades, null);
            const dist = M.distance(got, ref);
            if (dist < best_distance) {
                best = fit;
                best_distance = dist;
            }
            fit = M.refine(fit, got, ref);
        }
        job.after = best_distance;
        return Grading.matched(p0, best, job.from);
    }

    /// The camera's JPEG read small, as words (owned).
    fn camera(job: *MatchJob) Error![]u32 {
        const gpa = job.gpa;
        const handle = std.Io.Dir.cwd().openFile(job.io, job.file.?, .{}) catch return error.CameraUnreadable;
        defer handle.close(job.io);
        var report: isolate.Pool.Report = .{};
        var small = job.pool.small(gpa, handle, &report) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                std.log.err("match: {s}: the camera's JPEG cannot be read ({t}{s}{s})", .{ job.file.?, err, if (report.diagnostic.reason.len > 0) ": " else "", report.diagnostic.reason });
                return error.CameraUnreadable;
            },
        };
        defer small.deinit(gpa);
        _ = job.pool.stop();
        const out = try gpa.alloc(u32, @as(usize, small.width) * small.height);
        kernels.colour_match.wordsOf(small.pixels, out);
        return out;
    }

    /// The photo developed small with `edit`, as shown (owned).
    fn develop(job: *MatchJob, d: *Developer, slot: Developer.Slot, image: raw.SensorImage) Error![]u32 {
        const up = image.orientation.size(image.crop.width, image.crop.height);
        const long = @max(up[0], up[1], 1);
        const scale = @min(1, @as(f64, side) / @as(f64, @floatFromInt(long)));
        const want: cv.Want = .{
            .region = .{ .width = up[0], .height = up[1] },
            .width = @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(up[0])) * scale)))),
            .height = @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(up[1])) * scale)))),
        };
        var plan = try modules.plan.make(job.gpa, &job.edit);
        defer plan.deinit();
        // Measured on the whole photo, as the camera's JPEG is.
        plan.options.crop = .whole;
        const layer = try d.develop(slot, image, want, plan.options);
        return d.colours(layer);
    }
};

pub const ExportJob = exporting_ui.Job;

/// One view developed on the developing lane, into a slot nothing on screen reads.
const Developing = struct {
    developer: *Developer,
    io: std.Io,
    photo: *Photo,
    key: u64,
    kind: Kind,
    slot: Developer.Slot,
    want: cv.Want,
    /// What it is developed with (owned); null: the photo unedited.
    plan: ?modules.plan.Plan,
    /// The edit's generation, or the key of what "before" is.
    edit: u64,
    /// The part of the photo the canvas shows (the plan's own, when there is a plan).
    crop: kernels.crop.Crop = .{},
    timings: bool = false,
    layer: Developer.Error!cv.Layer = error.Canceled,
    /// Of a preview of the edit.
    reading: ?Developer.Reading = null,
    /// Of a preview with a mask shown and nothing read yet: the picture developed plain
    /// first, for the scopes and the shares.
    read_plain: bool = false,
    /// Of a range: the AgX instance whose "Auto range" was pressed, and what was found.
    instance: sidebar_mod.Key = .{},
    range: Developer.Error!kernels.agx.Range = error.Canceled,
    /// Of shares: one per masked denoise of `plan`, at most `Shares.max`.
    shares: Developer.Error!void = error.Canceled,
    share_values: [sidebar_mod.Shares.max]f32 = undefined,
    /// Of thumbnails (owned).
    thumbs: ?*ThumbJob = null,
    /// Of a black and white's looks (owned).
    looks: ?*LookJob = null,
    /// Of a match (owned).
    match: ?*MatchJob = null,
    /// Of an export (owned).
    exported: ?*ExportJob = null,
    /// Of a source: the spot it is looked for, and what was found (null: nothing).
    pending: retouch_ui.Pending = .{},
    found: ?[2]f64 = null,

    pub fn run(t: *Developing) void {
        const io = t.io;
        const start: std.Io.Timestamp = .now(io, .awake);
        if (t.kind == .thumbs) {
            t.thumbs.?.run(t.developer.gpa, io, t.photo);
            if (t.timings) detail.info("thumbs: {d} read in {d:.1} ms", .{ t.thumbs.?.n, @as(f64, @floatFromInt(start.durationTo(.now(io, .awake)).nanoseconds)) / 1e6 });
            return;
        }
        if (t.kind == .looks) {
            t.looks.?.run(t.developer, t.slot, t.photo.decoded.?.image);
            if (t.timings) detail.info("looks: read in {d:.1} ms", .{@as(f64, @floatFromInt(start.durationTo(.now(io, .awake)).nanoseconds)) / 1e6});
            return;
        }
        if (t.kind == .exported) {
            var phases: core.Phases = .start(io);
            t.developer.phases = if (t.timings) &phases else null;
            defer t.developer.phases = null;
            t.exported.?.run(t.developer, t.photo.decoded.?.image);
            if (t.timings) {
                detail.info("export: {s} in {d:.1} ms", .{ t.exported.?.name, @as(f64, @floatFromInt(start.durationTo(.now(io, .awake)).nanoseconds)) / 1e6 });
                for (phases.list()) |e| detail.info("  {s:<40} {d:>7.1} ms", .{ e.name, @as(f64, @floatFromInt(e.ns)) / 1e6 });
            }
            return;
        }
        if (t.kind == .match) {
            t.match.?.run(t.developer, t.slot, t.photo.decoded.?.image);
            if (t.timings) detail.info("match: in {d:.1} ms", .{@as(f64, @floatFromInt(start.durationTo(.now(io, .awake)).nanoseconds)) / 1e6});
            return;
        }
        if (t.kind == .source) {
            var arena: std.heap.ArenaAllocator = .init(t.developer.gpa);
            defer arena.deinit();
            const spot = t.pending.spot(.{ 0, 0 });
            const ks = modules.plan.kernelSpots(arena.allocator(), &.{spot}) catch return;
            const found = kernels.develop.findSource(t.developer.gpa, io, t.photo.decoded.?.image, t.plan.?.options.making(), ks[0]) catch |err| blk: {
                std.log.warn("retouch: no source read ({t})", .{err});
                break :blk null;
            };
            if (found) |q| t.found = .{ q[0], q[1] };
            if (t.timings) detail.info("source: found in {d:.1} ms", .{@as(f64, @floatFromInt(start.durationTo(.now(io, .awake)).nanoseconds)) / 1e6});
            return;
        }
        if (t.kind == .shares) {
            var made = t.plan.?.options.making();
            made.masked = made.masked[0..@min(made.masked.len, sidebar_mod.Shares.max)];
            t.shares = kernels.develop.maskedShares(t.developer.gpa, io, t.photo.decoded.?.image, made, shares_side, t.share_values[0..made.masked.len]);
            if (t.timings) detail.info("shares: read in {d:.1} ms", .{@as(f64, @floatFromInt(start.durationTo(.now(io, .awake)).nanoseconds)) / 1e6});
            return;
        }
        var phases: core.Phases = .start(io);
        t.developer.phases = if (t.timings) &phases else null;
        defer t.developer.phases = null;
        if (t.kind == .range) {
            t.range = t.developer.autoRange(t.photo.decoded.?.image, t.plan.?.options);
            if (t.timings) {
                detail.info("range: read in {d:.1} ms", .{@as(f64, @floatFromInt(start.durationTo(.now(io, .awake)).nanoseconds)) / 1e6});
                for (phases.list()) |e| detail.info("  {s:<40} {d:>7.1} ms", .{ e.name, @as(f64, @floatFromInt(e.ns)) / 1e6 });
            }
            return;
        }
        // The photo stays warm while this runs (`App.service`).
        const options: kernels.develop.Options = if (t.plan) |p| p.options else .{ .crop = t.crop };
        if (t.read_plain) {
            var plain = options;
            plain.show_mask = false;
            const l = t.developer.develop(t.slot, t.photo.decoded.?.image, t.want, plain) catch |err| {
                t.layer = err;
                return;
            };
            t.reading = t.developer.read(l) catch |err| {
                t.layer = err;
                return;
            };
        }
        t.layer = t.developer.develop(t.slot, t.photo.decoded.?.image, t.want, options);
        const layer = t.layer catch return;
        if (readsPicture(t.kind, options)) t.reading = t.developer.read(layer) catch |err| {
            t.layer = err;
            return;
        };
        if (t.timings) {
            const ns = start.durationTo(.now(io, .awake)).nanoseconds;
            const r = t.want.region;
            detail.info("{t}: {d}×{d} of {d},{d} {d}×{d} in {d:.1} ms", .{ t.kind, t.want.width, t.want.height, r.x, r.y, r.width, r.height, @as(f64, @floatFromInt(ns)) / 1e6 });
            for (phases.list()) |e| detail.info("  {s:<40} {d:>7.1} ms", .{ e.name, @as(f64, @floatFromInt(e.ns)) / 1e6 });
            if (t.developer.device) |d| {
                const y = d.context.locks.frame.takeYielded();
                if (y > 0) detail.info("  {s:<40} {d:>7.1} ms", .{ "gpu: left to frames", @as(f64, @floatFromInt(y)) / 1e6 });
            }
        }
    }

    fn deinit(t: *Developing) void {
        if (t.plan) |*p| p.deinit();
        if (t.thumbs) |j| j.destroy();
        if (t.looks) |j| j.destroy();
        if (t.match) |j| j.destroy();
        if (t.exported) |j| j.destroy();
        if (t.reading) |*r| r.deinit(t.developer.gpa);
    }
};

/// An error's name in words, for the ones a person meets.
/// Why, in `l`'s words when the error is a common one, else its name.
fn plainWhy(l: Language, name: []const u8) []const u8 {
    const plain = [_]struct { []const u8, Str }{
        .{ "FileNotFound", .why_no_such_file },
        .{ "AccessDenied", .why_denied },
        .{ "PermissionDenied", .why_denied },
        .{ "IsDir", .why_is_folder },
        .{ "NotDir", .why_no_folder },
        .{ "NoSpaceLeft", .why_full },
        .{ "ReadOnlyFileSystem", .why_read_only },
        .{ "NoCalibration", .why_no_colours },
        .{ "NotMosaic", .why_not_mosaic },
        .{ "NotBayer", .why_not_bayer },
        .{ "SideTooLong", .why_side_too_long },
    };
    for (plain) |p| if (std.mem.eql(u8, p[0], name)) return bz_ui.strings.get(l, p[1]);
    return name;
}

const Language = bz_ui.strings.Language;

/// Every RAW extension, those not read yet too: opened, they say what is missing.
const raw_globs = globs: {
    var out: [2 * raw.file_extensions.len][]const u8 = undefined;
    for (raw.file_extensions, 0..) |ext, i| {
        var upper: [ext.len]u8 = undefined;
        _ = std.ascii.upperString(&upper, ext);
        out[2 * i] = "*." ++ ext;
        out[2 * i + 1] = "*." ++ upper;
    }
    break :globs out;
};

/// A photo asked for, and the tab waiting for it; or only the RAW of a cold photo shown.
const Pending = struct { key: u64, path: []u8, reread: bool = false };

const App = struct {
    gpa: Allocator,
    io: std.Io,
    env: Env,
    shell: bz_ui.shell.Shell,
    developer: *Developer,
    pool: *isolate.Pool,
    /// Reads cameras' JPEGs for the developing lane.
    camera_pool: *isolate.Pool,
    /// Each photo's tab key → the photo.
    photos: std.AutoArrayHashMapUnmanaged(u64, *Photo) = .empty,
    /// Photos to read, in the order asked (the tab shown goes first), one at a time on
    /// `opening`; each tab shows a busy mark meanwhile.
    pending: std.ArrayList(Pending) = .empty,
    opening: Lane(Opening),
    /// Why a tab's photo could not be opened (owned), by its key.
    failures: std.AutoArrayHashMapUnmanaged(u64, unsupported.Failure) = .empty,
    developing: Lane(Developing),
    /// Photos whose tab closed while a develop of theirs ran: freed when it ends.
    retired: std.ArrayList(*Photo) = .empty,
    /// The last address asked of the portal: it may drop a request whose caller has gone while
    /// the user is still choosing the program.
    browsing: ?dbus.Connection = null,
    /// A develop failed: the program ends.
    develop_failed: ?anyerror = null,
    library: Library,
    /// The Library's index, kept up to date in the background.
    places: *Places,
    /// The place shown open in the Library's sidebar (its folders listed).
    place_open: ?u16 = null,
    /// The folder (hashed) the Folders tree was last opened to.
    tree_shown: u64 = 0,
    /// The Library's sidebar shows the chosen photo's Info (the grid keeps what it shows).
    library_info: bool = false,
    /// The galleries, and the Library's sidebar list.
    sources: sources_list.State,
    /// Photos dragged from the Library's grid.
    photo_drag: grid_view.Drag = .{},
    /// The gallery (0: the marked photos) under the pointer while photos are dragged.
    drop_on: ?sources_list.Drop = null,
    /// The folder of `drop_on`, absolute.
    drop_path: std.ArrayList(u8) = .empty,
    /// Photos let go of on a folder, to move or copy between frames.
    dropped_files: ?struct { kind: filing.Kind, paths: []const []const u8, folder: []const u8 } = null,
    /// The menu open is the folder's own, not a cell's.
    menu_space: bool = false,
    /// A month the sidebar asked for, brought to the top once the timeline is listed.
    timeline_month: ?i64 = null,
    /// Photos of the gallery shown that the index does not find.
    gallery_missing: usize = 0,
    /// The galleries' generation the gallery shown was listed at.
    gallery_seen: u64 = 0,
    /// The index's photos by fingerprint, for its generation `moved_of`: a gallery's photo
    /// found again after it moved.
    moved: std.AutoHashMapUnmanaged(Fingerprint, u32) = .empty,
    moved_of: u64 = 0,
    /// The folder dialog asks for a place, not where to copy or move.
    place_dialog: bool = false,
    /// The folder dialog asked for a folder to show.
    browse_dialog: bool = false,
    /// The folder dialog asked where to save a copy of the log.
    log_dialog: bool = false,
    /// What the detailed log last said is in use.
    in_use: InUse = .{},
    /// The Info tab's scope and its counts (owned), of the thumbnail `library_scope_of` and
    /// `library_scope_words` name.
    library_scope: bz_ui.scopes.Kind = .histogram,
    library_scope_data: ?*bz_ui.scopes.Data = null,
    library_scope_of: u64 = 0,
    library_scope_words: usize = 0,
    library_scope_kind: bz_library.thumbs.Kind = .render,
    /// The outing the timeline's sidebar asked for, brought to the grid's top.
    timeline_scroll: ?usize = null,
    /// The outing at the top of the timeline's grid, as last written.
    timeline_top: ?usize = null,
    /// The Library's thumbnails, made in the background.
    thumbnails: *Thumbnails,
    /// The listing of the Library the thumbnails follow (`Library.listing`).
    thumbs_listed: u64 = 0,
    /// The Library was the tab shown at the last pass.
    was_library: bool = false,
    /// The Library shows its chosen photo large (Space).
    viewing: bool = false,
    /// The viewer closed during a frame: its stand-in let go of between frames, as that frame
    /// may still paint it.
    viewer_closed: bool = false,
    viewer: Viewer,
    /// The photos compared (entries of the Library's list, in its order); fewer than two: the
    /// chosen photo shown alone.
    compared: std.ArrayList(usize) = .empty,
    /// Of `compared`: the one the keys act on.
    compare_focus: usize = 0,
    /// The Library's chosen cell to be brought into view.
    grid_reveal: bool = false,
    /// The Library's grid, as last written.
    grid_id: bz_ui.Id = .none,
    /// The Library's entry under the pointer, as last written.
    grid_hovered: ?usize = null,
    /// The Library's filter bar: the filter, its counts, the filters saved.
    filters: filterbar.State,
    /// A line for the Library and empty tabs (a photo that could not be opened), owned.
    notice: ?[]u8 = null,
    quit: bool = false,
    command: ?bz_ui.shell.Command = null,
    /// Logs each develop and its phases.
    timings: bool = false,
    last_viewport: [2]u32 = .{ 0, 0 },
    /// How `--png` shows before and after.
    png_compare: cv.Compare = .vertical,
    /// `--png-viewer`/`--png-compare` at 1:1 (`--zoom`).
    png_zoom: bool = false,
    /// `--section`: the settings' section their PNG shows.
    png_section: ?bz_ui.settings.Section = null,
    /// What `--png-commands` looks for.
    png_find: []const u8 = "",
    /// Whose views the developer's slots hold.
    developed: ?u64 = null,
    /// Asked this frame, done between frames: the file dialog, paths to open, tabs closed, a
    /// folder of the Library to go in.
    wants_dialog: bool = false,
    to_open: std.ArrayList([]u8) = .empty,
    closed: std.ArrayList(u64) = .empty,
    library_go: ?Library.Go = null,
    /// `library_go`'s folder, when it names one (owned).
    library_to: ?[]u8 = null,
    /// A folder to add as a place (owned), asked this frame.
    place_add: ?[]u8 = null,
    /// A place to take out, asked this frame.
    place_remove: ?u16 = null,
    /// The Library's file operations (copy, move, trash, delete), one request at a time.
    filing: Lane(filing.Task),
    /// When the photos outside every place were taken, and the list last asked about.
    pair_times: PairTimes,
    pairs_asked: ?@FieldType(Library, "full_listing") = null,
    /// The request that waits for the ratings asked before it.
    filing_next: ?filing.Task = null,
    /// The photos' ratings written into their sidecars.
    rating: Lane(rating.Task),
    /// The tags' box and the chosen photo's line.
    tagging: tagging.State = .{},
    /// Every tag of the index (`knownTags`), for its generation `known_of`.
    known_tags: std.ArrayList([]const u8) = .empty,
    known_of: u64 = 0,
    /// Ratings asked and not yet given to the lane, oldest first (owned).
    rating_queue: std.ArrayList(rating.Item) = .empty,
    /// What the user asked of the selected photos this frame, done between frames.
    file_ask: ?FileAsk = null,
    /// A copy or move waiting for the folder dialog: what, and the photos (owned).
    file_waiting: ?Waiting = null,
    /// What the open file dialog is for.
    dialog_for: enum { open, folder } = .open,
    /// The rename sheet, while it is open.
    renaming: ?Renaming = null,
    /// The photos a permanent delete asks to confirm (owned), its sheet open meanwhile.
    deleting: ?[]const []const u8 = null,
    /// The JPEGs deleted with them.
    deleting_jpegs: u32 = 0,
    /// The folder the trash is asked for.
    trashing: ?Trashing = null,
    /// The delete sheet's Cancel to be given the focus.
    deleting_focus: bool = false,
    /// The photos' menu: where it opens.
    menu_at: Ui.Point = .{ .x = 0, .y = 0 },
    /// The file dialog, while it is open.
    dialog: ?*dbus.Dialog = null,
    /// Woken when the dialog closes.
    window: ?platform.Platform = null,
    /// The tab the last frame showed.
    built_tab: ?u64 = null,
    /// The title shown, by the tab it names.
    titled: ?u64 = null,
    /// The sidebar tab photos open on (`Sidebar.tab`).
    start_tab: usize = 0,
    /// `--mask KEY`: that instance's mask shown over each photo opened.
    start_mask: ?[]const u8 = null,
    /// `--match KEY`: that colour grading matched to the camera in each photo opened (added
    /// over the whole photo when the edit has none).
    start_match: ?[]const u8 = null,
    /// `--open KEY[,KEY]`: that instance in focus in each photo opened, the second beside it.
    start_open: ?[]const u8 = null,
    /// `--shape N`: shape N of the first instance opened edited on the photo.
    start_shape: ?u8 = null,
    /// `--panel`: the mask panel opened on the first instance opened.
    start_panel: bool = false,
    /// `--tool crop|straighten|retouch`: that tool taken up on each photo opened.
    start_tool: ?Sidebar.CropMode = null,
    start_retouch: bool = false,
    /// How many photos keep their RAW, and how much they may take.
    limits: tiers.Limits = .{},
    /// Counts the photos shown, for which were seen last.
    seen: u64 = 0,
    /// The tab whose showing was counted last.
    counted: ?u64 = null,
    /// The photo whose RAW and views the GPU keeps (its pipeline's caches).
    gpu_holds: ?u64 = null,
    /// The edit copied (Ctrl+Shift+C), to paste on any photo.
    clip: sidebar_mod.Clipboard = null,
    /// `--drag MS`: a slider held, timed.
    drag: ?Drag = null,
    /// The export window (Ctrl+E), its recipe and the presets saved.
    export_window: exporting_ui.Window = .{},
    /// The person's own presets of the modules.
    own_presets: own_presets_ui.State = .{},
    /// Exports asked, waiting for the developing lane (owned), first asked first.
    exports: std.ArrayList(*ExportJob) = .empty,
    /// What the bar under the photo says of the exports: the one running, or the last done
    /// until `until` (0: while running). Owned.
    export_line: ?struct { text: []u8, until: u64 } = null,
    /// `--export`: the window opened on the first photo.
    start_export: bool = false,
    /// The Library's exports, in the background.
    export_queue: *Exports,
    /// The machine's graphics cards (owned) and how the settings show them, once looked for.
    cards: []gpu.Context.Card = &.{},
    cards_shown: []bz_ui.shell.Card = &.{},
    /// The export window was opened for the Library's photos picked.
    export_library: bool = false,
    /// The exports' mark stays in the title bar until then, once they are all done.
    export_shown_until: u64 = 0,
    /// The exports' panel is to open under their mark.
    export_panel: bool = false,
    /// A quit asked while photos wait to be exported: its sheet, or quitting once they are done.
    quit_ask: ?enum { asking, waiting } = null,
    /// The updates' sheet and its lane.
    updates: updating.State,
    /// What the last crash left, and its sheet.
    report: crash_report.State,
    /// The version installed is to start once this one has quit.
    restart: bool = false,

    fn deinit(app: *App) void {
        app.stopThreads();
        app.pair_times.deinit();
        app.updates.deinit();
        app.report.deinit();
        app.gpa.free(app.cards_shown);
        app.gpa.free(app.cards);
        if (comptime builtin.os.tag == .linux) if (app.browsing) |*c| c.deinit();
        for (app.retired.items) |p| p.destroy();
        app.retired.deinit(app.gpa);
        for (app.pending.items) |p| app.gpa.free(p.path);
        app.pending.deinit(app.gpa);
        for (app.failures.values()) |*f| f.deinit(app.gpa);
        app.failures.deinit(app.gpa);
        for (app.photos.values()) |p| p.destroy();
        app.photos.deinit(app.gpa);
        for (app.to_open.items) |p| app.gpa.free(p);
        app.to_open.deinit(app.gpa);
        app.closed.deinit(app.gpa);
        for (app.rating_queue.items) |it| rating.freeItem(app.gpa, it);
        app.tagging.deinit(app.gpa);
        app.known_tags.deinit(app.gpa);
        app.rating_queue.deinit(app.gpa);
        app.library.deinit();
        app.filters.deinit();
        app.sources.deinit();
        app.moved.deinit(app.gpa);
        if (app.library_scope_data) |d| app.gpa.destroy(d);
        app.viewer.deinit();
        app.compared.deinit(app.gpa);
        if (app.library_to) |x| app.gpa.free(x);
        if (app.place_add) |x| app.gpa.free(x);
        if (app.file_waiting) |x| freePaths(app.gpa, x.paths);
        if (app.renaming) |*r| r.deinit(app.gpa);
        if (app.deleting) |x| freePaths(app.gpa, x);
        app.dropTrashing();
        app.dropDropped();
        app.drop_path.deinit(app.gpa);
        if (app.notice) |n| app.gpa.free(n);
        if (app.clip) |*c| c.deinit(app.gpa);
        for (app.exports.items) |j| j.destroy();
        app.exports.deinit(app.gpa);
        if (app.export_line) |l| app.gpa.free(l.text);
        app.export_window.deinit(app.gpa);
        app.own_presets.deinit(app.gpa);
        app.shell.deinit();
    }

    /// The export window opened on the Library's photos picked.
    fn openLibraryExport(app: *App) void {
        const picked = app.library.pickedCount();
        if (app.library.offline or picked.photos == 0) return;
        if (picked.exportable() == 0) return app.say_notice(if (picked.pictures > 0) .picture_not_exported else .unread_not_done);
        app.export_library = true;
        app.export_window.open = true;
    }

    /// What the export window says of the Library's photos picked: the first's name and folder,
    /// their count, no size (each has its own).
    fn libraryExportPhoto(app: *App, a: Allocator, paths: []const []const u8) exporting_ui.Photo {
        const first = if (paths.len > 0) paths[0] else "/";
        const file = std.fs.path.basename(first);
        const ext = std.fs.path.extension(file);
        _ = a;
        return .{
            .file = file,
            .fields = .{ .name = file[0 .. file.len - ext.len] },
            .folder = std.fs.path.dirname(first) orelse "/",
            .home = if (app.env.home) |h| (if (h.len > 0 and h[0] == '/') h else null) else null,
            .size = .{ 0, 0 },
            .settings_space = std.meta.stringToEnum(bz_export.Space, @tagName(app.shell.export_profile)).?,
            .count = @intCast(paths.len),
            .sized = false,
        };
    }

    /// The Library's photos picked queued for export with the window's recipe.
    fn queueLibraryExport(app: *App, paths: []const []const u8, facts: exporting_ui.Photo) !void {
        const r = app.export_window.recipe;
        const n = try app.export_queue.add(r, r.space orelse facts.settings_space, paths);
        app.export_shown_until = 0;
        app.savePresets();
        if (n == 0) return;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const l = app.language();
        const text = if (n == 1)
            bz_ui.strings.format(arena.allocator(), l, .export_queued_one, &.{std.fs.path.basename(paths[0])})
        else
            bz_ui.strings.format(arena.allocator(), l, .export_queued, &.{try std.fmt.allocPrint(arena.allocator(), "{d}", .{n})});
        app.setNotice("{s}", .{text catch return});
    }

    /// What the title bar shows of the exports, if anything.
    fn exportStatus(app: *App, now: u64) ?bz_ui.shell.Exporting {
        const xq = app.export_queue;
        if (xq.asked == 0) return null;
        const st: bz_ui.shell.Exporting = .{
            .done = xq.finished,
            .total = xq.asked,
            .failed = xq.failed,
            .held = xq.held,
            .waiting = xq.paused and xq.running() == null,
        };
        if (!xq.idle()) return st;
        // All done: shown a while, or until the failures are cleared.
        if (xq.failed > 0 or now < app.export_shown_until) return st;
        xq.forgetCounts();
        return null;
    }

    /// The photo the exports finished: said, and the end of them all.
    fn exportFinished(app: *App, now: u64) !void {
        const xq = app.export_queue;
        if (!xq.idle()) return;
        app.export_shown_until = now + export_shown_ns;
        if (app.quit_ask == .waiting) app.quit = true;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const l = app.language();
        const written = xq.finished -| xq.failed;
        const text = if (xq.failed == 0)
            bz_ui.strings.format(a, l, .export_all_done, &.{ try std.fmt.allocPrint(a, "{d}", .{written}), if (xq.last_file) |f| std.fs.path.dirname(f) orelse f else "" })
        else
            bz_ui.strings.format(a, l, .export_all_done_failed, &.{ try std.fmt.allocPrint(a, "{d}", .{written}), try std.fmt.allocPrint(a, "{d}", .{xq.finished}), try std.fmt.allocPrint(a, "{d}", .{xq.failed}) });
        app.setNotice("{s}", .{text catch return});
    }

    /// Why a photo was not exported, in words.
    fn exportWhy(app: *const App, ui: *Ui, why: Exports.Why) ![]const u8 {
        const l = app.language();
        return switch (why) {
            .missing => |err| plainWhy(l, @errorName(err)),
            .unreadable => ui.say(.export_why_unreadable),
            .bad_name => ui.say(.export_why_name),
            .develop => |err| plainWhy(l, @errorName(err)),
            .write => |f| ui.print("{s} ({s})", .{ @tagName(f.step), plainWhy(l, @errorName(f.err)) }),
        };
    }

    fn exportMenuId(app: *const App) Id {
        return Id.from(app.shell.id, @src(), 0);
    }

    /// The exports' panel under their mark in the title bar: how far they are, pause, cancel,
    /// the folder, what failed.
    fn exportPanel(app: *App, ui: *Ui) !void {
        const id = app.exportMenuId();
        if (app.export_panel) {
            app.export_panel = false;
            try w.openMenu(ui, id);
        }
        const anchor = bz_ui.shell.exportRect(ui, &app.shell);
        var m = (try w.menu(ui, id, .{
            .anchor = if (anchor) |r| .{ .rect = r } else .window,
            .at = .{ .end, .end },
            .pivot = .{ .end, .start },
            .offset = .{ .x = 0, .y = 2 },
        })) orelse return;
        defer m.end();
        const t = &ui.theme;
        const xq = app.export_queue;
        const dim: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
        const line: Ui.TextStyle = .{ .size = t.text_size, .color = t.text };
        const pad: Ui.Insets = .xy(8, 3);
        if (xq.running()) |r| try ui.textIn(.none, try ui.format(.export_panel_now, &.{std.fs.path.basename(r)}), line, .{ .width = .fill, .padding = pad, .clip = true });
        const waiting = xq.queue.count();
        if (waiting > 0) try ui.textIn(.none, try ui.format(.export_panel_left, &.{try ui.print("{d}", .{waiting})}), dim, .{ .width = .fill, .padding = pad });
        if (xq.paused and xq.running() == null and waiting > 0 and !xq.held) try ui.textIn(.none, .{ .str = .export_panel_darkroom }, dim, .{ .width = .fill, .padding = pad });
        if (xq.last_file) |f| try ui.textIn(.none, try ui.format(.export_panel_to, &.{std.fs.path.dirname(f) orelse f}), dim, .{ .width = .fill, .padding = pad, .clip = true });
        try m.separator();
        const busy = !xq.idle();
        if (try m.item(.{ .str = if (xq.held) .export_resume else .export_pause }, .{ .enabled = busy })) xq.held = !xq.held;
        if (try m.item(.{ .str = .export_cancel_rest }, .{ .enabled = waiting > 0 })) {
            xq.cancel();
            if (app.quit_ask == .waiting and xq.idle()) app.quit = true;
        }
        if (try m.item(.{ .str = .export_open_folder }, .{ .enabled = xq.last_file != null })) try app.showInFileManager(ui, &.{xq.last_file.?});
        if (xq.failed > 0) {
            try m.separator();
            try ui.textIn(.none, .{ .str = .export_failures }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim }, .{ .width = .fill, .padding = pad });
            const shown = @min(xq.failures.items.len, 8);
            for (xq.failures.items[0..shown]) |f| try ui.textIn(.none, try ui.format(.export_failure_row, &.{ std.fs.path.basename(f.path), try app.exportWhy(ui, f.why) }), line, .{ .width = .fill, .padding = pad, .clip = true });
            if (xq.failed > shown) try ui.textIn(.none, try ui.format(.export_failures_more, &.{try ui.print("{d}", .{xq.failed - shown})}), dim, .{ .width = .fill, .padding = pad });
            if (try m.item(.{ .str = .export_clear }, .{ .enabled = !busy })) xq.forgetCounts();
        }
    }

    /// The sheet a quit opens while photos wait to be exported.
    fn quitSheet(app: *App, ui: *Ui, area: Ui.Rect) !void {
        if (app.quit_ask != .asking) return;
        const xq = app.export_queue;
        var shown = true;
        const id = ui.id(@src());
        const left = xq.queue.count() + @intFromBool(xq.running() != null);
        if (try w.sheet(ui, id, &shown, .{ .str = .quit_exports_title }, .{ .area = area, .width = 480 })) |sh| {
            try w.paragraph(ui, Id.from(id, @src(), 0), try ui.format(.quit_exports_note, &.{try ui.print("{d}", .{left})}), .{ .size = ui.theme.text_size, .color = ui.theme.text }, .{});
            try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
            try ui.leaf(.none, .{ .width = .fill });
            const stay = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .quit_stay }, .{});
            const now = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .quit_now }, .{});
            const wait_id = Id.from(id, @src(), 0);
            const wait = try w.button(ui, wait_id, .{ .str = .quit_wait }, .{ .kind = .primary });
            ui.close();
            sh.end();
            if (stay) {
                app.quit_ask = null;
                app.restart = false;
            }
            if (now) {
                app.quit_ask = null;
                app.quit = true;
            }
            if (wait) {
                app.quit_ask = .waiting;
                xq.held = false;
                app.say_notice(.quit_waiting);
                // The last one finished while the sheet was open.
                if (xq.idle()) app.quit = true;
            }
            ui.requestFrame();
        }
        if (!shown and app.quit_ask == .asking) {
            app.quit_ask = null;
            app.restart = false;
        }
    }

    /// A quit asked, to start again or not: asked again first while photos wait to be exported.
    fn askQuit(app: *App, again: bool) void {
        app.restart = again;
        // Asked again (the sheet open, or waiting): quit now.
        if (app.export_queue.idle() or app.quit_ask != null) {
            app.quit = true;
            return;
        }
        app.quit_ask = .asking;
    }

    /// `url` opened in the browser; false when the desktop cannot.
    fn browse(app: *App, url: []const u8) bool {
        const socket = dbus.address.session(app.env.dbus_session_bus_address, app.env.xdg_runtime_dir) catch return false;
        const asked = dbus.open_uri.open(app.gpa, socket, url) catch |err| {
            std.log.warn("browser: {t}", .{err});
            return false;
        };
        const connection = asked.connection orelse return false;
        if (app.browsing) |*c| c.deinit();
        app.browsing = connection;
        return true;
    }

    /// The report read from the log and shown.
    fn openReport(app: *App, ui: *Ui) !void {
        app.report.offering = false;
        app.shell.log_said = null;
        app.shell.sheet = .report;
        ui.requestFrame();
        const l = logging.current() orelse return;
        app.report.open(app.io, l.dir, app.env.home, app.env.user, logging.processId()) catch |err| {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            std.log.warn("the log cannot be read ({t})", .{err});
        };
    }

    /// The report's sheet, while it is open.
    fn reportSheet(app: *App, ui: *Ui) !void {
        const sh = &app.shell;
        if (sh.sheet != .report) return;
        const l = ui.geometry.logical();
        var open_now = true;
        const saved: ?Ui.Label = if (sh.log_said) |said| switch (said) {
            .saved => try ui.format(said.text(), &.{sh.log_copy[0..sh.log_copy_len]}),
            .no_dialog, .no_file_manager => try ui.format(said.text(), &.{sh.log_folder}),
            .failed, .none => .{ .str = said.text() },
        } else null;
        const asked = try crash_report.sheet(ui, &app.report, ui.id(@src()), &open_now, saved, .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) });
        if (asked != .none) {
            sh.log_said = null;
            app.report.said = null;
            app.report.settled();
            ui.requestFrame();
        }
        switch (asked) {
            .none => {},
            .save => app.startLogDialog(),
            .copy => app.report.said = if (app.toClipboard(try app.report.text(ui.arena()))) .copied else .no_clipboard,
            .github => if (app.report.report) |*r| {
                const url = try r.url(ui.arena(), app.report.typed());
                app.report.said = if (app.browse(url)) .opened else if (app.toClipboard(url)) .not_opened else .no_clipboard;
            },
        }
        if (!open_now) {
            sh.sheet = null;
            sh.log_said = null;
            ui.requestFrame();
        }
    }

    fn toClipboard(app: *App, text: []const u8) bool {
        const p = app.window orelse return false;
        p.setClipboard(text) catch return false;
        return true;
    }

    /// Bayerz's documentation, of this version, in the browser; else its address in the
    /// clipboard.
    fn openDocumentation(app: *App) void {
        const url = "https://github.com/pankaspe/bayerz/blob/v" ++ core.version ++ "/wiki/README.md";
        if (app.browse(url)) return;
        const p = app.window orelse return;
        p.setClipboard(url) catch return app.say_notice(.file_no_clipboard);
        app.say_notice(.docs_not_opened);
    }

    /// The updates' sheet, while it is open.
    fn updatesSheet(app: *App, ui: *Ui) !void {
        const sh = &app.shell;
        if (sh.sheet != .updates) return;
        const l = ui.geometry.logical();
        var open_now = true;
        const asked = try updating.sheet(ui, &app.updates, ui.id(@src()), &open_now, .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) });
        if (asked == .restart) {
            open_now = false;
            app.askQuit(true);
        }
        if (!open_now) {
            sh.sheet = null;
            ui.requestFrame();
        }
    }

    /// The command that starts the version installed, with the photos in the tabs (`arena`).
    fn restartCommand(app: *const App, arena: Allocator) ![]const []const u8 {
        const loc = app.env.update.location() orelse return error.NotManaged;
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(arena, &.{ try std.fs.path.join(arena, &.{ loc.root, "current", "bayerz" }), "darkroom" });
        for (1..app.shell.tabs.count()) |at| {
            const key = app.shell.tabs.keyAt(at) orelse break;
            const path = if (app.photos.get(key)) |p| p.path else for (app.pending.items) |p| {
                if (p.key == key) break p.path;
            } else continue;
            // As the new program will find it, whatever this one was given.
            try argv.append(arena, std.Io.Dir.cwd().realPathFileAlloc(app.io, path, arena) catch continue);
        }
        return argv.items;
    }

    /// The export window opened on the photo shown.
    fn openExport(app: *App) void {
        if (app.active() == null) return;
        app.export_library = false;
        app.export_window.open = true;
    }

    /// What the export window needs to know of `p`.
    fn exportPhoto(app: *const App, p: *const Photo) exporting_ui.Photo {
        const ext = std.fs.path.extension(p.name);
        const sc = &p.doc.sidecar;
        const crop = modules.crop.of(&p.doc.edit).fitted(p.width, p.height);
        return .{
            .file = p.name,
            .fields = .{
                .name = p.name[0 .. p.name.len - ext.len],
                .variant = if (sc.current < sc.variants.items.len) sc.variants.items[sc.current].name else "",
                .taken = if (p.facts) |*f| f.taken_exif else "",
            },
            .folder = std.fs.path.dirname(p.path) orelse "/",
            .home = if (app.env.home) |h| (if (h.len > 0 and h[0] == '/') h else null) else null,
            .size = crop.size(p.width, p.height),
            .settings_space = std.meta.stringToEnum(bz_export.Space, @tagName(app.shell.export_profile)).?,
        };
    }

    /// An export of `photo` with the window's recipe, queued for the developing lane.
    fn queueExport(app: *App, photo: *Photo, facts: exporting_ui.Photo, now: u64) !void {
        const gpa = app.gpa;
        const r = app.export_window.recipe;
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const where = switch (try exporting_ui.target(arena.allocator(), &r, facts, facts.settings_space)) {
            .path => |x| x,
            else => return,
        };
        const job = try gpa.create(ExportJob);
        errdefer gpa.destroy(job);
        var e = try photo.doc.edit.clone(gpa);
        errdefer e.deinit(gpa);
        const folder = try gpa.dupe(u8, where.folder);
        errdefer gpa.free(folder);
        const name = try gpa.dupe(u8, where.name);
        errdefer gpa.free(name);
        const summary: ?[]u8 = if (photo.facts) |*f| (if (f.summary.len > 0) try gpa.dupe(u8, f.summary) else null) else null;
        errdefer if (summary) |m| gpa.free(m);
        job.* = .{
            .gpa = gpa,
            .io = app.io,
            .key = app.shell.tabs.active,
            .recipe = r,
            .space = r.space orelse facts.settings_space,
            .edit = e,
            .folder = folder,
            .name = name,
            .summary = summary,
        };
        try app.exports.append(gpa, job);
        try app.exportLine(.export_running, &.{name}, 0, now);
        // The recipe is kept for the next run.
        app.savePresets();
    }

    /// `XDG_PICTURES_DIR` from `user-dirs.dirs`, in the configuration folder `dir` is in.
    fn loadPicturesFolder(app: *App, dir: []const u8) void {
        const config_home = std.fs.path.dirname(dir) orelse return;
        const path = std.fs.path.join(app.gpa, &.{ config_home, "user-dirs.dirs" }) catch return;
        defer app.gpa.free(path);
        const bytes = std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(64 * 1024)) catch return;
        defer app.gpa.free(bytes);
        if (bz_export.user_dirs.pictures(bytes)) |t| app.export_window.pictures = t;
    }

    /// The presets saved and the recipe last used, written to Bayerz's folder.
    fn savePresets(app: *App) void {
        const dir = app.env.config_dir orelse return;
        if (dir.len == 0 or dir[0] != '/') return;
        const path = std.fs.path.join(app.gpa, &.{ dir, bz_export.presets.file_name }) catch return;
        defer app.gpa.free(path);
        bz_export.presets.save(app.gpa, app.io, std.Io.Dir.cwd(), path, app.export_window.saved.items, app.export_window.recipe) catch |err|
            std.log.warn("{s}: the export presets cannot be saved ({t})", .{ path, err });
    }

    /// The presets saved and the recipe last used, read from Bayerz's folder; the pictures
    /// folder from `user-dirs.dirs` beside it.
    fn loadPresets(app: *App) !void {
        const dir = app.env.config_dir orelse return;
        if (dir.len == 0 or dir[0] != '/') return;
        app.loadPicturesFolder(dir);
        const path = try std.fs.path.join(app.gpa, &.{ dir, bz_export.presets.file_name });
        defer app.gpa.free(path);
        switch (try bz_export.presets.load(app.gpa, app.io, std.Io.Dir.cwd(), path)) {
            .none => {},
            .failed => |f| std.log.warn("{s}: {s} ({t}); the export presets start afresh", .{ path, f.why.reason, f.err }),
            .read => |read| {
                var r = read;
                defer r.deinit(app.gpa);
                if (r.refused) |why| std.log.warn("{s}: a preset left out ({s})", .{ path, why.reason });
                const win = &app.export_window;
                try win.saved.appendSlice(app.gpa, r.presets);
                if (r.last) |l| win.recipe = l;
                win.chosen = null;
                win.match();
            },
        }
    }

    /// Where the modules' presets are kept (owned); null with no folder for them.
    fn ownPresetsPath(app: *App) Allocator.Error!?[]u8 {
        const dir = app.env.config_dir orelse return null;
        if (dir.len == 0 or dir[0] != '/') return null;
        return try std.fs.path.join(app.gpa, &.{ dir, ModulePresets.file_name });
    }

    /// The modules' presets read from Bayerz's folder; none when they cannot be.
    fn loadOwnPresets(app: *App) Allocator.Error!void {
        const path = try app.ownPresetsPath() orelse return;
        defer app.gpa.free(path);
        var why: core.Diagnostic = .{ .reason = "" };
        app.own_presets.list = ModulePresets.load(app.gpa, app.io, std.Io.Dir.cwd(), path, &why) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return std.log.warn("{s}: {s} ({t}); the modules' presets are not shown", .{ path, why.reason, err }),
        };
        if (app.own_presets.list.refused) |r| std.log.warn("{s}: a preset left out ({s}); mend or delete the file to save others", .{ path, r.reason });
    }

    /// The change a sheet asked of the modules' presets in the last frame, written: before this
    /// one is built, as the last one's words are the list's.
    fn writeOwnPresets(app: *App, ui: *Ui) Allocator.Error!void {
        if (app.own_presets.ask == null) return;
        ui.requestFrame();
        const path = try app.ownPresetsPath() orelse {
            std.log.warn("no folder for the modules' presets (set HOME or XDG_CONFIG_HOME)", .{});
            return app.own_presets.done(.own_presets_failed);
        };
        defer app.gpa.free(path);
        try app.own_presets.save(app.gpa, app.io, std.Io.Dir.cwd(), path);
    }

    /// The line the bar shows of the exports, `s` filled with `args`, until `until` (0: until
    /// the next).
    fn exportLine(app: *App, s: Str, args: []const []const u8, until: u64, now: u64) !void {
        _ = now;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const text = bz_ui.strings.format(arena.allocator(), app.language(), s, args) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.BadTemplate => unreachable,
        };
        const owned = try app.gpa.dupe(u8, text);
        if (app.export_line) |l| app.gpa.free(l.text);
        app.export_line = .{ .text = owned, .until = until };
    }

    /// An export done: said in the bar for a while.
    fn exportDone(app: *App, job: *const ExportJob) !void {
        const now = if (app.window) |p| p.now() else 0;
        var buf: [3][32]u8 = undefined;
        if (job.result) |_| {
            const mb = @as(f64, @floatFromInt(job.bytes)) / 1e6;
            const size = if (mb >= 1) std.fmt.bufPrint(&buf[2], "{d:.1} MB", .{mb}) catch "" else std.fmt.bufPrint(&buf[2], "{d} KB", .{(job.bytes + 999) / 1000}) catch "";
            Ui.localDecimal(@constCast(size), app.language());
            try app.exportLine(.export_done, &.{
                job.name,
                std.fmt.bufPrint(&buf[0], "{d}", .{job.size[0]}) catch "",
                std.fmt.bufPrint(&buf[1], "{d}", .{job.size[1]}) catch "",
                size,
            }, now + export_shown_ns, now);
            std.log.info("exported {s}/{s} ({d} × {d}, {d} bytes)", .{ job.folder, job.name, job.size[0], job.size[1], job.bytes });
        } else |err| {
            var why_buf: [160]u8 = undefined;
            const why = if (err == error.Failed)
                std.fmt.bufPrint(&why_buf, "{s}: {s} ({s})", .{ job.folder, @tagName(job.why.step), plainWhy(app.language(), @errorName(job.why.err)) }) catch "?"
            else
                plainWhy(app.language(), @errorName(err));
            try app.exportLine(.export_failed, &.{ job.name, why }, now + 3 * export_shown_ns, now);
            std.log.err("export of {s}/{s} failed: {s}", .{ job.folder, job.name, why });
        }
    }

    /// What the bar under the photo says of the exports now, if anything.
    fn exportCaption(app: *App, ui: *Ui) ?[]const u8 {
        const l = app.export_line orelse return null;
        if (l.until != 0 and ui.now >= l.until) {
            app.gpa.free(l.text);
            app.export_line = null;
            return null;
        }
        if (l.until != 0) ui.wakeAt(l.until);
        return l.text;
    }

    fn active(app: *const App) ?*Photo {
        return app.photos.get(app.shell.tabs.active);
    }

    /// The tab's name: its photo's, or the one being read.
    fn activeName(app: *const App) ?[]const u8 {
        const tabs = &app.shell.tabs;
        if (tabs.active == bz_ui.shell.library) return null;
        return tabs.nameOf(tabs.active);
    }

    /// The absolute path of the photo the tab shown holds, read or being read.
    fn activePath(app: *App) ?[]const u8 {
        const key = app.shell.tabs.active;
        if (key == bz_ui.shell.library) return null;
        if (app.photos.get(key)) |p| return p.path;
        for (app.pending.items) |p| if (p.key == key) return p.path;
        if (app.opening.current()) |t| if (t.key == key) return t.path;
        return null;
    }

    /// The Library's photo `i` in the darkroom: its own tab shown when it has one, else in
    /// the tab shown, in place of the photo there (whose edit and history are in its sidecar).
    fn showLibraryPhoto(app: *App, i: usize) !void {
        const th = app.thumbnails;
        if (i >= th.strip.items.len) return;
        const tabs = &app.shell.tabs;
        const old = tabs.active;
        const n = tabs.count();
        try app.open(th.strip.items[i].path);
        if (old == bz_ui.shell.library or tabs.count() == n) return;
        // An export asked of it is still to do: its tab stays.
        if (exportWaits(app.exports.items, old)) return;
        // Its thumbnail made again with the edit it was left with.
        if (app.photos.get(old)) |p| th.changed(p.path);
        _ = tabs.close(old);
        try app.closed.append(app.gpa, old);
    }

    /// The Library's photo before (`step` −1) or after (1) the one shown, if any.
    fn stepPhoto(app: *App, step: i2) !void {
        const path = app.activePath() orelse return;
        const at = filmstrip.indexOf(app.thumbnails, path) orelse return;
        const to = filmstrip.neighbour(app.thumbnails.strip.items.len, at, step) orelse return;
        try app.showLibraryPhoto(to);
    }

    /// A sheet lies over what is shown: the keys of what is under it wait.
    fn covered(app: *const App) bool {
        if (app.shell.sheet != null or app.export_window.open or app.quit_ask == .asking) return true;
        if (app.shell.tabs.active != bz_ui.shell.library) return app.own_presets.open();
        return app.renaming != null or app.deleting != null or app.trashing != null or app.filters.naming != null or app.sources.naming != null or app.tagging.box != null;
    }

    /// A photo's tab: N shows or hides the navigator, F the filmstrip, ← → the Library's photo before or after,
    /// unless something took them (a control in focus moves its value).
    fn photoKeys(app: *App, ui: *Ui) !void {
        if (app.shell.tabs.active == bz_ui.shell.library or app.shell.showsSettings() or app.covered() or ui.typing()) return;
        const k = ui.peekKey() orelse return;
        if (k.action == .release or k.mods.alt or k.mods.shift or k.mods.super) return;
        if (k.mods.ctrl) {
            // Ctrl+Up/Down: the filmstrip's pictures taller or shorter.
            if (k.key != .up and k.key != .down) return;
            if (!app.shell.filmstrip) return;
            const step: f32 = if (k.key == .up) filmstrip.key_step else -filmstrip.key_step;
            app.shell.strip_size = std.math.clamp(@round(app.shell.strip_size + step), bz_ui.shell.strip_min, bz_ui.shell.strip_max);
            ui.consumeKey();
            ui.requestFrame();
            return;
        }
        switch (k.key) {
            .f => if (k.action == .press) {
                app.shell.filmstrip = !app.shell.filmstrip;
            },
            .n => if (k.action == .press) {
                app.shell.navigator = !app.shell.navigator;
            },
            .left, .right => try app.stepPhoto(if (k.key == .left) -1 else 1),
            else => return,
        }
        ui.consumeKey();
        ui.requestFrame();
    }

    /// The language the interface speaks now.
    fn language(app: *const App) Language {
        return app.shell.languageNow();
    }

    /// A word in the interface's language, outside a frame.
    fn say(app: *const App, s: Str) []const u8 {
        return bz_ui.strings.get(app.language(), s);
    }

    fn setNotice(app: *App, comptime fmt: []const u8, args: anytype) void {
        if (app.notice) |n| app.gpa.free(n);
        app.notice = std.fmt.allocPrint(app.gpa, fmt, args) catch null;
    }

    fn say_notice(app: *App, s: Str) void {
        app.setNotice("{s}", .{app.say(s)});
    }

    /// `path` to open between frames (copied).
    fn queueOpen(app: *App, path: []const u8) !void {
        const owned = try app.gpa.dupe(u8, path);
        errdefer app.gpa.free(owned);
        try app.to_open.append(app.gpa, owned);
    }

    /// Gives `path` a tab at once, its photo to be read on the opening lane; or shows the tab
    /// already showing (or reading) it. An empty tab shown takes it.
    fn open(app: *App, path: []const u8) !void {
        const tabs = &app.shell.tabs;
        // A path that cannot be resolved is still tried: its tab says why it failed.
        const real = std.Io.Dir.cwd().realPathFileAlloc(app.io, path, app.gpa) catch null;
        defer if (real) |r| app.gpa.free(r);
        // Moved or thrown away now: an edit of it would stay behind.
        if (app.leaving(path) or (real != null and app.leaving(real.?))) return app.say_notice(.filing_busy);
        if (real) |r| {
            for (app.photos.keys(), app.photos.values()) |k, p| if (std.mem.eql(u8, p.path, r)) return tabs.activate(k);
            for (app.pending.items) |p| if (std.mem.eql(u8, p.path, r)) return tabs.activate(p.key);
            if (app.opening.current()) |t| if (tabs.isOpen(t.key) and std.mem.eql(u8, t.path, r)) return tabs.activate(t.key);
        }
        const owned = try app.gpa.dupe(u8, if (real) |r| r else path);
        errdefer app.gpa.free(owned);
        const name = std.fs.path.basename(owned);
        const key = if (app.isEmpty(tabs.active)) blk: {
            try tabs.rename(tabs.active, name);
            break :blk tabs.active;
        } else try tabs.add(name);
        try app.pending.append(app.gpa, .{ .key = key, .path = owned });
        tabs.setBusy(key, true);
        if (app.notice) |n| app.gpa.free(n);
        app.notice = null;
    }

    /// A photo's tab that holds nothing yet: no photo, none being read, no failure.
    fn isEmpty(app: *const App, key: u64) bool {
        const tabs = &app.shell.tabs;
        return key != bz_ui.shell.library and !tabs.isSettings(key) and tabs.indexOf(key) != null and tabs.nameOf(key) == null and
            app.photos.get(key) == null and app.failures.get(key) == null and !tabs.isBusy(key);
    }

    /// The next photo to read: the tab shown's if it waits, else the first asked for.
    fn nextOpening(app: *App) ?Pending {
        if (app.pending.items.len == 0) return null;
        var at: usize = 0;
        for (app.pending.items, 0..) |p, i| if (p.key == app.shell.tabs.active) {
            at = i;
        };
        return app.pending.orderedRemove(at);
    }

    fn openingTask(app: *App, p: Pending) Opening {
        return .{ .gpa = app.gpa, .io = app.io, .pool = app.pool, .key = p.key, .path = p.path, .reread = p.reread, .timings = app.timings, .language = app.language() };
    }

    /// A photo read (or not): into its tab, if the tab is still open.
    fn arrived(app: *App, done: Opening) !void {
        var t = done;
        defer t.deinit();
        const tabs = &app.shell.tabs;
        if (t.outcome == .out_of_memory) return error.OutOfMemory;
        if (!tabs.isOpen(t.key)) return;
        tabs.setBusy(t.key, false);
        switch (t.outcome) {
            .decoded => |d| {
                const p = app.photos.get(t.key) orelse return;
                if (p.decoded != null) return;
                p.decoded = d;
            },
            .photo => |p| {
                try app.photos.ensureUnusedCapacity(app.gpa, 1);
                try tabs.rename(t.key, p.name);
                if (p.facts) |*f| if (f.badge) |b| {
                    var buf: [128]u8 = undefined;
                    var line: std.Io.Writer = .fixed(&buf);
                    f.modeLine(&line) catch {};
                    var mark: bz_ui.tabs.Mark = .init(b, line.buffered());
                    mark.computed = f.shooting.stack != null;
                    tabs.setMark(t.key, mark);
                };
                app.photos.putAssumeCapacity(t.key, p);
                p.sidebar.tab = app.start_tab;
                if (app.start_mask) |k| if (k.len <= sidebar_mod.Key.max) {
                    var key: sidebar_mod.Key = .{};
                    @memcpy(key.buf[0..k.len], k);
                    key.len = @intCast(k.len);
                    p.sidebar.mask_key = key;
                    p.sidebar.show_mask = true;
                    p.doc.showMask(k) catch {};
                };
                if (app.start_match) |k| if (k.len <= sidebar_mod.Key.max) {
                    var key: sidebar_mod.Key = .{};
                    @memcpy(key.buf[0..k.len], k);
                    key.len = @intCast(k.len);
                    const parsed = modules.Edit.parseKey(k, null) catch null;
                    if (parsed) |q| if (q.module == .colour_grading) {
                        if (p.doc.edit.find(q.module, q.instance) == null) p.sidebar.mask = .{ .key = key, .mask = sidebar_mod.Start.empty.mask(), .record = true };
                        p.sidebar.match = .{ .key = key, .from = .camera };
                    };
                };
                if (app.start_tool) |mode| p.sidebar.cropping = mode;
                if (app.start_retouch) p.sidebar.retouching = true;
                if (app.start_open) |list| {
                    var it = std.mem.splitScalar(u8, list, ',');
                    var ask: bz_ui.widgets.Fold = .toggle;
                    while (it.next()) |k| if (k.len <= sidebar_mod.Key.max) {
                        var key: sidebar_mod.Key = .{};
                        @memcpy(key.buf[0..k.len], k);
                        key.len = @intCast(k.len);
                        if (ask == .toggle) if (app.start_shape) |n| {
                            p.sidebar.shape = .{ .key = key, .index = n };
                            p.sidebar.mask_open_next = key;
                            p.sidebar.mask_open = key;
                            p.sidebar.openPanel(key);
                        };
                        if (ask == .toggle and app.start_panel) p.sidebar.openPanel(key);
                        p.sidebar.fold(key, ask, false);
                        ask = .beside;
                    };
                }
                // Its tab already shown: seen now.
                if (t.key == tabs.active) app.counted = null;
            },
            .failed => |why| {
                try app.failures.ensureUnusedCapacity(app.gpa, 1);
                try app.roomToRetire();
                // A cold photo's RAW gone meanwhile: its tab says why.
                if (app.photos.fetchSwapRemove(t.key)) |kv| app.retire(kv.value);
                app.failures.putAssumeCapacity(t.key, why);
            },
            .out_of_memory => unreachable,
        }
        t.outcome = .out_of_memory;
        // The window's title follows the tab's name.
        app.titled = null;
    }

    /// Reads every photo asked for now, on this thread (pictures written to files).
    fn openAll(app: *App) !void {
        while (app.nextOpening()) |p| {
            var t = app.openingTask(p);
            t.run();
            try app.arrived(t);
        }
    }

    /// The desktop's file dialog, on its thread; none to be had → the Library.
    fn startDialog(app: *App) void {
        if (app.dialog != null) return app.say_notice(.open_busy);
        const socket = dbus.address.session(app.env.dbus_session_bus_address, app.env.xdg_runtime_dir) catch return app.noDialog();
        app.dialog_for = .open;
        const folder = if (app.active()) |p| std.fs.path.dirname(p.path) else app.library.folder;
        const filters = [_]platform.chooser.Filter{
            .{ .name = app.say(.open_filter_raw), .globs = &raw_globs },
            .{ .name = app.say(.open_filter_all), .globs = &.{"*"} },
        };
        app.dialog = dbus.Dialog.start(app.gpa, socket, .{
            .title = app.say(.open_title),
            .accept_label = app.say(.open_accept),
            .multiple = true,
            .filters = &filters,
            .folder = folder,
        }, app.window) catch |err| {
            std.log.warn("file dialog: {t}", .{err});
            return app.noDialog();
        };
    }

    /// Ends the dialog and the lanes, which wake the window: before the window goes. Again
    /// later, nothing.
    fn stopThreads(app: *App) void {
        app.updates.stop();
        if (app.filing_next) |*t| t.deinit();
        app.filing_next = null;
        if (app.filing.current()) |t| t.stopSoon();
        if (app.filing.stop()) |t| {
            var left = t;
            left.deinit();
        }
        // Every rating asked is written before the window goes.
        if (app.rating.stop()) |t| {
            var left = t;
            left.run();
            left.deinit();
        }
        if (app.rating_queue.items.len > 0) {
            var left: rating.Task = .{ .gpa = app.gpa, .io = app.io, .items = app.rating_queue.toOwnedSlice(app.gpa) catch &.{} };
            left.run();
            left.deinit();
        }
        app.places.stop();
        app.pair_times.stop();
        app.thumbnails.stop();
        app.export_queue.stop();
        if (app.dialog) |d| d.finish();
        app.dialog = null;
        if (app.developing.stop()) |t| {
            var left = t;
            left.deinit();
        }
        if (app.opening.stop()) |t| {
            var left = t;
            left.deinit();
        }
        app.sources.storeLast(app.io);
    }

    fn noDialog(app: *App) void {
        app.say_notice(.library_no_dialog);
        app.shell.tabs.activate(bz_ui.shell.library);
    }

    /// Frees `photo`, out of the map, once no develop of it runs. `app.retired` has room for it
    /// (`roomToRetire`, asked while the photo is still in the map).
    fn retire(app: *App, photo: *Photo) void {
        // Its edit may have changed: its thumbnail is looked at again (the Library is shown
        // next, and this photo is no longer among the open ones then).
        app.thumbnails.changed(photo.path);
        if (app.developing.current()) |t| if (t.photo == photo) return app.retired.appendAssumeCapacity(photo);
        photo.destroy();
    }

    /// `photo` (tab `key`) failed to develop with `err`: its tab shows why instead of the photo.
    fn cannotDevelop(app: *App, key: u64, photo: *Photo, err: anyerror) !void {
        std.log.err("{s}: cannot develop ({t})", .{ photo.path, err });
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const words = bz_ui.strings.format(arena.allocator(), app.language(), .develop_cannot, &.{plainWhy(app.language(), @errorName(err))}) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.BadTemplate => unreachable,
        };
        var why: unsupported.Failure = try .init(app.gpa, words, if (unsupported.missingOf(err)) |kind| .{
            .kind = kind,
            .format = std.mem.trimStart(u8, std.fs.path.extension(photo.path), "."),
            .camera = if (photo.facts) |*f| f.get(.camera) orelse "" else "",
        } else null);
        errdefer why.deinit(app.gpa);
        try app.failures.ensureUnusedCapacity(app.gpa, 1);
        try app.roomToRetire();
        const kv = app.photos.fetchSwapRemove(key) orelse return why.deinit(app.gpa);
        if (app.developed == key) app.developed = null;
        app.retire(kv.value);
        if (app.failures.fetchSwapRemove(key)) |old| {
            var f = old.value;
            f.deinit(app.gpa);
        }
        app.failures.putAssumeCapacity(key, why);
        app.titled = null;
    }

    fn roomToRetire(app: *App) Allocator.Error!void {
        return app.retired.ensureUnusedCapacity(app.gpa, 1);
    }

    /// The photo whose develop is running, if any.
    fn developingPhoto(app: *App) ?*Photo {
        const t = app.developing.current() orelse return null;
        return t.photo;
    }

    /// The tab shown counted as seen; a cold photo shown has its RAW read again (first in
    /// line), the photos past the limits let theirs go, and the GPU keeps no photo but one
    /// still warm. True when a tab's busy mark changed.
    fn tier(app: *App) !bool {
        const tabs = &app.shell.tabs;
        var changed = false;
        if (app.counted != tabs.active) {
            app.counted = tabs.active;
            if (app.photos.get(tabs.active)) |p| {
                app.seen += 1;
                p.seen = app.seen;
            }
        }
        if (app.active()) |p| if (p.decoded == null and !app.reading(tabs.active)) {
            const path = try app.gpa.dupe(u8, p.path);
            errdefer app.gpa.free(path);
            try app.pending.append(app.gpa, .{ .key = tabs.active, .path = path, .reread = true });
            tabs.setBusy(tabs.active, true);
            changed = true;
        };
        // The next export's photo read again too, if it went cold before it was pinned.
        if (app.exports.items.len > 0) {
            const key = app.exports.items[0].key;
            if (app.photos.get(key)) |p| if (p.decoded == null and !app.reading(key)) {
                const path = try app.gpa.dupe(u8, p.path);
                errdefer app.gpa.free(path);
                try app.pending.append(app.gpa, .{ .key = key, .path = path, .reread = true });
                tabs.setBusy(key, true);
                changed = true;
            };
        }
        const photos = app.photos.values();
        const entries = try app.gpa.alloc(tiers.Entry, photos.len);
        defer app.gpa.free(entries);
        const cold = try app.gpa.alloc(bool, photos.len);
        defer app.gpa.free(cold);
        const busy = app.developingPhoto();
        for (photos, app.photos.keys(), entries) |p, k, *e| e.* = .{ .seen = p.seen, .bytes = p.bytes(), .active = k == tabs.active, .pinned = p == busy or exportWaits(app.exports.items, k) };
        tiers.demote(entries, app.limits, cold);
        for (photos, cold) |p, c| if (c) {
            if (app.timings) detail.info("{s}: cold (its RAW let go)", .{p.name});
            p.letGo();
        };
        // The GPU's copies of a photo closed or cold go too, once no develop reads them.
        if (app.gpu_holds) |k| if (!app.developing.busy()) {
            const warm = if (app.photos.get(k)) |p| p.decoded != null else false;
            if (!warm) {
                app.developer.forget();
                app.gpu_holds = null;
            }
        };
        return changed;
    }

    /// Whether the RAW of the tab `key` is waiting to be read, or being read.
    fn reading(app: *App, key: u64) bool {
        for (app.pending.items) |p| if (p.key == key) return true;
        if (app.opening.current()) |t| if (t.key == key) return true;
        return false;
    }

    /// Something to do between frames before waiting: a tab to close, a photo asked for, the
    /// dialog, a folder to go in, another tab shown.
    fn queued(app: *const App) bool {
        return app.closed.items.len > 0 or app.to_open.items.len > 0 or app.wants_dialog or app.library_go != null or
            app.place_add != null or app.place_remove != null or app.file_ask != null or app.dropped_files != null or
            app.counted != app.shell.tabs.active;
    }

    /// What the frame asked: tabs closed, the dialog, paths to open, the Library's folder;
    /// and what the lanes finished. True when something changed.
    /// What was the tab `key`'s, its tab closed: its photo, its failure, its opening.
    fn letTabGo(app: *App, key: u64) !void {
        try app.roomToRetire();
        if (app.photos.fetchSwapRemove(key)) |kv| app.retire(kv.value);
        if (app.failures.fetchSwapRemove(key)) |kv| {
            var f = kv.value;
            f.deinit(app.gpa);
        }
        var i: usize = 0;
        while (i < app.pending.items.len) {
            if (app.pending.items[i].key == key) {
                app.gpa.free(app.pending.orderedRemove(i).path);
            } else i += 1;
        }
        if (app.developed == key) app.developed = null;
    }

    fn service(app: *App) !bool {
        var changed = false;
        if (app.viewer_closed) {
            app.viewer_closed = false;
            if (!app.viewing) app.viewer.letGo();
        }
        for (app.closed.items) |key| {
            try app.letTabGo(key);
            changed = true;
        }
        app.closed.clearRetainingCapacity();
        if (app.opening.take()) |t| {
            try app.arrived(t);
            changed = true;
        }
        if (app.developing.take()) |t| {
            try landed(app, t);
            changed = true;
        }
        if (app.dialog) |d| if (d.take()) |result| {
            d.finish();
            app.dialog = null;
            changed = true;
            if (result) |outcome| {
                var o = outcome;
                defer o.deinit(app.gpa);
                if (app.dialog_for == .folder) {
                    switch (o) {
                        .chosen => |paths| if (paths.len > 0) try app.folderChosen(paths[0]) else app.dropWaiting(),
                        .cancelled => app.dropWaiting(),
                        .no_portal => {
                            app.dropWaiting();
                            app.say_notice(.library_no_dialog);
                        },
                    }
                } else switch (o) {
                    .chosen => |paths| for (paths) |p| try app.queueOpen(p),
                    .cancelled => {},
                    .no_portal => app.noDialog(),
                }
            } else |err| {
                std.log.warn("file dialog: {t}", .{err});
                if (app.dialog_for == .folder) {
                    app.dropWaiting();
                    app.say_notice(.library_no_dialog);
                } else app.noDialog();
            }
        };
        if (app.updates.step()) |done| {
            // Said in the sheet; with it closed, in the bar.
            if (done != .nothing and app.shell.sheet != .updates) if (app.updates.waiting()) |next_one| {
                var arena: std.heap.ArenaAllocator = .init(app.gpa);
                defer arena.deinit();
                const words = bz_ui.strings.format(arena.allocator(), app.language(), .update_installed_notice, &.{next_one}) catch |e| switch (e) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.BadTemplate => unreachable,
                };
                app.setNotice("{s}", .{words});
            };
            changed = true;
        }
        if (app.filing.take()) |t| {
            var done = t;
            defer done.deinit();
            try app.filed(&done);
            changed = true;
        }
        if (app.rating.take()) |t| {
            var done = t;
            defer done.deinit();
            app.rated(&done);
            changed = true;
        }
        if (app.rating_queue.items.len > 0 and !app.rating.busy()) {
            const items = try app.rating_queue.toOwnedSlice(app.gpa);
            app.rating.give(.{ .gpa = app.gpa, .io = app.io, .items = items });
        }
        if (app.filing_next) |t| if (!app.ratingsPending()) {
            app.filing_next = null;
            app.filing.give(t);
        };
        if (app.file_ask) |ask| {
            app.file_ask = null;
            try app.fileAsked(ask);
            changed = true;
        }
        if (app.dropped_files) |x| {
            if (app.filingBusy() or app.file_waiting != null) app.say_notice(.filing_busy) else try app.startFiling(x.kind, x.paths, x.folder);
            app.dropDropped();
            changed = true;
        }
        {
            // The darkroom first: no export begun while it develops or reads a photo.
            const xq = app.export_queue;
            xq.paused = app.developing.busy() or app.opening.busy() or app.pending.items.len > 0 or app.exports.items.len > 0;
            if (try xq.step()) {
                try app.exportFinished(if (app.window) |p| p.now() else 0);
                changed = true;
            }
        }
        if (app.wants_dialog) {
            app.wants_dialog = false;
            app.startDialog();
            changed = true;
        }
        if (app.to_open.items.len > 0) {
            const paths = try app.to_open.toOwnedSlice(app.gpa);
            defer {
                for (paths) |p| app.gpa.free(p);
                app.gpa.free(paths);
            }
            for (paths) |p| try app.open(p);
            changed = true;
        }
        if (app.library_go) |go| {
            app.library_go = null;
            defer if (app.library_to) |x| {
                app.gpa.free(x);
                app.library_to = null;
            };
            const start: std.Io.Timestamp = .now(app.io, .awake);
            if (go == .timeline) {
                try app.refreshTimeline();
                app.grid_reveal = true;
            } else if (go == .gallery) {
                try app.refreshGallery(go.gallery);
                app.grid_reveal = true;
            } else {
                try app.library.go(go);
                try app.refreshListing();
            }
            if (app.timings) detail.info("library: {s} listed in {d:.1} ms ({d} entries)", .{ app.library.folder, @as(f64, @floatFromInt(start.durationTo(.now(app.io, .awake)).nanoseconds)) / 1e6, app.library.entries.items.len });
            changed = true;
        }
        if (app.place_add) |folder| {
            app.place_add = null;
            defer app.gpa.free(folder);
            switch (try app.places.add(folder)) {
                .added, .already => |i| app.place_open = i,
                .refused => |err| app.say_notice(if (err == error.HoldsAPlace) .places_holds else .places_refused),
            }
            try app.refreshListing();
            changed = true;
        }
        if (app.place_remove) |i| {
            app.place_remove = null;
            try app.places.remove(i);
            app.place_open = null;
            try app.refreshListing();
            changed = true;
        }
        if (try app.pair_times.step()) changed = true;
        if (try app.places.step()) {
            try app.refreshListing();
            changed = true;
        }
        if (try app.serviceThumbnails()) changed = true;
        if (app.library.gallery) |g| if (app.gallery_seen != app.sources.set.generation) {
            try app.refreshGallery(g);
            changed = true;
        };
        if (!app.sources.store(app.io)) app.say_notice(.galleries_refused);
        if (try app.tier()) changed = true;
        if (!app.opening.busy()) if (app.nextOpening()) |p| app.opening.give(app.openingTask(p));
        return changed;
    }

    /// The machine's graphics cards, for the settings to offer. None found: an empty list.
    fn findCards(app: *App) Allocator.Error!void {
        if (app.shell.cards != null) return;
        const all = (if (app.developer.device) |d| d.context.cards(app.gpa) else gpu.Context.listCards(app.gpa)) catch |err| {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            app.shell.cards = &.{};
            return;
        };
        app.cards = all;
        var shown: std.ArrayList(bz_ui.shell.Card) = .empty;
        errdefer shown.deinit(app.gpa);
        for (app.cards) |*c| if (!c.software) try shown.append(app.gpa, .{ .id = .{ .vendor = c.id.vendor, .device = c.id.device }, .name = c.name() });
        app.cards_shown = try shown.toOwnedSlice(app.gpa);
        app.shell.cards = app.cards_shown;
    }

    fn build(app: *App, ui: *Ui) !void {
        try app.writeOwnPresets(ui);
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        defer ui.close();
        const sh = &app.shell;
        if (sh.id == .none) sh.id = ui.id(@src());
        ui.options.language = sh.languageNow();
        sh.context = if (sh.showsSettings()) .{ .str = .sheet_settings } else if (app.activeName()) |n| .{ .data = n } else if (sh.tabs.active == bz_ui.shell.library) (if (app.library.timeline) .{ .str = .timeline_all } else .{ .data = app.library.folder }) else null;
        sh.exporting = app.exportStatus(ui.now);
        if (sh.exporting != null and app.export_shown_until > ui.now) ui.wakeAt(app.export_shown_until);
        sh.library_search = app.filters.available;
        sh.library_export = sh.tabs.active == bz_ui.shell.library and !app.library.offline and app.library.pickedCount().exportable() > 0;
        if (try bz_ui.shell.bar(ui, sh)) |c| switch (c) {
            .quit => app.askQuit(false),
            .open => app.wants_dialog = true,
            .new_tab => _ = try sh.tabs.add(null),
            .closed => |key| try app.closed.append(app.gpa, key),
            .export_photo => if (sh.tabs.active == bz_ui.shell.library) app.openLibraryExport() else app.openExport(),
            .export_queue => app.export_panel = true,
            .check_updates => {
                sh.sheet = .updates;
                app.updates.look();
                ui.requestFrame();
            },
            .report => try app.openReport(ui),
            else => app.command = c,
        };
        if (app.report.offering and !sh.hidden) {
            if (!app.report.noted) {
                app.report.noted = true;
                logging.say(crash_report.offered, .{});
            }
            switch (try crash_report.strip(ui, ui.id(@src()))) {
                .none => {},
                .see => try app.openReport(ui),
                .dismiss => {
                    app.report.settled();
                    ui.requestFrame();
                },
            }
        }
        try ui.open(.none, .{ .width = .fill, .height = .fill, .reversed = sh.sidebar_side == .left });
        // The bar may have switched tabs. Another photo is shown as it stands: its modules do not
        // unfold from the last one's.
        if (app.built_tab != sh.tabs.active) ui.cut();
        app.built_tab = sh.tabs.active;
        if (sh.tabs.active == bz_ui.shell.library) {
            try app.libraryView(ui);
        } else if (sh.showsSettings()) {
            try bz_ui.settings.page(ui, sh);
            if (sh.cards_ask) {
                sh.cards_ask = false;
                try app.findCards();
                ui.requestFrame();
            }
            if (sh.log_ask) |ask| {
                sh.log_ask = null;
                sh.log_said = null;
                switch (ask) {
                    .save => app.startLogDialog(),
                    .folder => try app.showLog(ui),
                    .report => try app.openReport(ui),
                }
                ui.requestFrame();
            }
        } else if (app.active()) |p| {
            app.claim(sh.tabs.active, p);
            try app.room(ui, p);
        } else if (sh.tabs.isBusy(sh.tabs.active)) {
            try app.openingView(ui, sh.tabs.nameOf(sh.tabs.active) orelse "");
        } else if (app.failures.getPtr(sh.tabs.active)) |why| {
            try app.failedView(ui, sh.tabs.nameOf(sh.tabs.active) orelse "", why);
        } else try app.emptyTab(ui);
        ui.close();
        sh.covered = app.covered();
        try bz_ui.shell.sheets(ui, sh);
        try app.updatesSheet(ui);
        try app.reportSheet(ui);
        if (sh.sheet == null and sh.tabs.active == bz_ui.shell.library) {
            const l = ui.geometry.logical();
            try app.fileSheets(ui, .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) });
            try app.tagsBox(ui, .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) });
            try filterbar.saveSheet(ui, &app.filters, app.io, .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) });
            if (try sources_list.nameSheet(ui, &app.sources, .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) })) |name| try app.galleryNamed(ui, name);
        }
        if (sh.sheet == null and sh.tabs.active == bz_ui.shell.library and app.export_library and app.export_window.open) {
            const l = ui.geometry.logical();
            const area: bz_ui.Ui.Rect = .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) };
            const paths = try Library.developed(ui.arena(), try app.library.pickedFrames(ui.arena()));
            const facts = app.libraryExportPhoto(ui.arena(), paths);
            switch (try exporting_ui.window(ui, ui.id(@src()), &app.export_window, facts, area)) {
                .none => {},
                .run => try app.queueLibraryExport(paths, facts),
                .save_presets => app.savePresets(),
            }
        }
        if (sh.sheet == null and app.quit_ask == .asking) {
            const l = ui.geometry.logical();
            try app.quitSheet(ui, .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) });
        }
        if (sh.sheet == null and !app.export_library) if (app.active()) |photo| {
            const l = ui.geometry.logical();
            const area: bz_ui.Ui.Rect = .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) };
            const facts = app.exportPhoto(photo);
            switch (try exporting_ui.window(ui, ui.id(@src()), &app.export_window, facts, area)) {
                .none => {},
                .run => try app.queueExport(photo, facts, ui.now),
                .save_presets => app.savePresets(),
            }
        };
        if (sh.sheet == null and app.active() != null) {
            const l = ui.geometry.logical();
            try own_presets_ui.sheets(ui, &app.own_presets, .{ .y = sh.top(), .w = l.w, .h = @max(l.h - sh.top(), 0) });
        }
        // Last, so that it floats over everything.
        if (sh.exporting != null) try app.exportPanel(ui);
        try app.commands(ui);
        if (ui.takeClose()) app.askQuit(false);
        const p = app.active() orelse return app.photoKeys(ui);
        if (p.canvas.picked) |shown| {
            p.canvas.picked = null;
            const pick = p.pickOnPhoto(shown);
            if (p.sidebar.mask_picker != null) try p.pickMask(app.io, pick) else try p.pickWhite(pick);
        }
        if (p.canvas.adjust_at) |shown| {
            p.canvas.adjust_at = null;
            const at = p.toPhoto(shown);
            if (p.sidebar.cg_grader != null) try p.gradeAt(app.io, at) else if (p.sidebar.bw_adjuster != null) try p.bwAt(app.io, at) else try p.adjustColour(app.io, at);
            ui.requestFrame();
        }
        // The edit's keys, the sidebar shown or not, unless a sheet is over it; then what the
        // sidebar and they asked.
        if (!app.covered()) p.sidebar.keys(ui);
        try app.photoKeys(ui);
        try p.sidebar.apply(ui, &p.doc, &app.clip);
        p.canvas.masking = p.doc.maskShown() != null;
        // A change made by a control let go goes to the history and the sidecar.
        if (!p.sidebar.held) try p.doc.commit();
    }

    /// What the commands' search offers besides the keys, on a photo.
    const Own = union(enum) { go: modules.Id, layer: modules.Id, tab: usize };

    /// The commands' search (Ctrl+K) over whatever is shown, and its own commands done.
    fn commands(app: *App, ui: *Ui) !void {
        palette.toggle(ui, &app.shell);
        const a = ui.arena();
        var ctx: palette.Context = .{};
        var own: std.ArrayList(Own) = .empty;
        var extras: std.ArrayList(palette.Extra) = .empty;
        const photo = app.active();
        if (!app.shell.palette.open) {
            // Only its key is looked at.
        } else if (app.shell.tabs.active == bz_ui.shell.library) {
            const lib = &app.library;
            ctx.place = if (app.viewing) .viewer else .library;
            ctx.comparing = app.viewing and app.compared.items.len >= 2;
            ctx.connected = !lib.offline;
            ctx.picked = lib.pickedCount().photos;
            ctx.chosen = ctx.picked > 0 or app.viewing;
            if (lib.selected) |i| if (i < lib.entries.items.len) {
                ctx.series = lib.entries.items[i].stack.count >= 2;
            };
            ctx.gallery = lib.gallery != null;
            ctx.parent = lib.parent() != null;
        } else if (photo) |p| {
            const s = &p.sidebar;
            const layer = s.keyLayer();
            ctx.place = .photo;
            ctx.layer = layer.groups;
            ctx.named_layer = layer.renames;
            ctx.mask = s.mask_key != null;
            ctx.panel = s.maskBar() != null;
            ctx.copied = app.clip != null;
            const why: ?Str = if (p.doc.locked != null) .command_why_locked else null;
            for (std.enums.values(modules.Id)) |id| if (sidebar_mod.inDevelop(id) or sidebar_mod.inSensor(id)) {
                try own.append(a, .{ .go = id });
                try extras.append(a, .{ .name = module_words.module(id), .group = .command_develop });
            };
            for (std.enums.values(modules.Id)) |id| if (sidebar_mod.groupable(id)) {
                try own.append(a, .{ .layer = id });
                try extras.append(a, .{ .name = module_words.module(id), .group = .command_new_layer, .why = why });
            };
            for ([_]Str{ .sidebar_modules, .sidebar_history, .sidebar_info, .sidebar_masks }, 0..) |name, i| {
                try own.append(a, .{ .tab = i });
                try extras.append(a, .{ .name = name, .group = .command_sidebar });
            }
        }
        ctx.extras = extras.items;
        const i = try palette.show(ui, &app.shell, ctx) orelse return;
        const p = photo orelse return;
        app.shell.hidden = false;
        app.shell.sidebar = true;
        switch (own.items[i]) {
            .go => |id| p.sidebar.goTo(id),
            .layer => |id| p.sidebar.addLayer(&p.doc, id),
            .tab => |n| p.sidebar.tab = n,
        }
    }

    /// The developer's slots for `photo`: views left from when it was last shown lie in slots
    /// another photo has written since, so they go before anything is drawn.
    fn claim(app: *App, key: u64, photo: *Photo) void {
        if (app.developed == key) return;
        photo.canvas.after = .{};
        photo.canvas.before = .{};
        app.developed = key;
        // Timed until its preview lands.
        photo.shown_at = .now(app.io, .awake);
        photo.shown_cold = photo.decoded == null;
        app.showThumb(photo);
    }

    /// The photo's thumbnail as its preview until one is developed, in a slot no develop
    /// writes.
    fn showThumb(app: *App, photo: *Photo) void {
        const thumb = photo.thumb orelse return;
        if (thumb.words.len > app.developer.slot_words) return;
        const running: ?Developer.Slot = if (app.developing.current()) |t| t.slot else null;
        const slot = app.developer.spare(&.{}, running);
        var layer = app.developer.show(slot, thumb) catch |err| {
            std.log.warn("{s}: thumbnail not shown ({t})", .{ photo.name, err });
            return;
        };
        // Of no edit: a preview takes its place.
        layer.edit = std.math.maxInt(u64);
        photo.canvas.after.preview = layer;
    }

    /// What `photo`'s gradings can be matched to: its camera's colours, and the other photos
    /// open that have been shown (their picture is measured).
    fn matchSources(app: *App, photo: *Photo) void {
        const s = &photo.sidebar;
        s.match_camera = photo.camera != .none;
        s.match_photos_len = 0;
        for (app.photos.keys(), app.photos.values()) |k, p| {
            if (p == photo or p.thumb == null) continue;
            if (s.match_photos_len == Sidebar.max_match_photos) break;
            s.match_photos[s.match_photos_len] = .{ .tab = k, .name = p.name };
            s.match_photos_len += 1;
        }
    }

    /// Whether a match asked on `photo` can be measured now; one that cannot is dropped, said.
    fn matchWanted(app: *App, photo: *Photo) bool {
        const s = &photo.sidebar;
        const ask = s.match orelse return false;
        const ok = switch (ask.from) {
            .camera => photo.camera != .none,
            .photo => |tab| if (app.photos.get(tab)) |p| p.thumb != null else false,
        };
        if (!ok) {
            s.match = null;
            s.match_note_key = ask.key;
            s.match_note = if (ask.from == .camera) .cg_match_camera_failed else .cg_match_photo_gone;
        }
        return ok;
    }

    /// The match `photo`'s sidebar asked for, taken from it.
    fn matchJob(app: *App, photo: *Photo) !*MatchJob {
        const s = &photo.sidebar;
        const ask = s.match.?;
        const gpa = photo.gpa;
        var edit_ = try photo.doc.edit.clone(gpa);
        errdefer edit_.deinit(gpa);
        const job = try gpa.create(MatchJob);
        errdefer gpa.destroy(job);
        job.* = .{ .gpa = gpa, .io = app.io, .pool = app.camera_pool, .key = ask.key, .from = if (ask.from == .camera) .camera else .photo, .edit = edit_ };
        switch (ask.from) {
            .camera => {
                job.file = try gpa.dupe(u8, switch (photo.camera) {
                    .file => |f| f,
                    else => photo.path,
                });
                // The JPEG beside the RAW was made with the same setting as its preview.
                job.space = .ofExif(if (photo.facts) |*f| f.color_space else null);
            },
            .photo => |tab| job.words = try gpa.dupe(u32, app.photos.get(tab).?.thumb.?.words),
        }
        s.match = null;
        s.match_busy = ask.key;
        s.match_note_key = null;
        return job;
    }

    fn room(app: *App, ui: *Ui, photo: *Photo) !void {
        const t = &ui.theme;
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        photo.canvas.stripes = app.shell.stripes;
        photo.canvas.margin = app.shell.margin;
        photo.canvas.backdrop = app.shell.backdrop;
        photo.canvas.assess = app.shell.assess;
        photo.canvas.frame = app.shell.frame;
        photo.canvas.before_label = try photo.beforeLabel(ui);
        try photo.lookAt(ui);
        // The tab gone (another chosen, the sidebar hidden): a frame without the point.
        defer if (photo.canvas.peeking and photo.sidebar.history.peek == null) ui.requestFrame();
        if (photo.canvas.cpu_pressed) {
            // Where the card is chosen.
            photo.canvas.cpu_pressed = false;
            app.shell.section = .darkroom;
            try app.shell.openSettings();
            ui.requestFrame();
        }
        photo.canvas.cpu_tip = if (cpuWhy(&app.shell, &photo.canvas)) |why| .{ .str = why.tip() } else null;
        photo.canvas.filmstrip = if (app.thumbnails.strip.items.len > 0) app.shell.filmstrip else null;
        photo.sidebar.beginFrame();
        // The mask panel pushes the photo, unless that leaves it too little room: then it lies
        // over it.
        const panel_over = ui.geometry.logical().w - app.shell.sidebar_width - sidebar_mod.panel_width < sidebar_mod.panel_photo_min;
        // The picture shown: cropped, or whole and turned while the crop tool is on.
        const shown = photo.shownSize();
        photo.canvas.resize(shown[0], shown[1]);
        // The tool's guide as the edit holds it; while dragged, as the drag left it. A line
        // lies on the whole photo: on the picture shown here.
        // A mask's shape lies on the whole photo too (a vignette's oval on the picture shown).
        const shaping = photo.sidebar.shapeOn(&photo.doc) != null;
        if (photo.canvas.guide_drag == null) photo.canvas.guide = if (photo.sidebar.guideOf(&photo.doc, shown)) |g| switch (g) {
            .line => |l| .{ .line = photo.lineBetween(l, true) },
            .oval => |o| if (shaping) .{ .oval = photo.ovalBetween(o, true) } else g,
            .path => |pg| .{ .path = photo.pathBetween(pg, true) },
            else => g,
        } else null;
        // The open mask's other shapes, as pins a press picks.
        var pin_shape: [cv.max_pins]u8 = undefined;
        var pins: [cv.max_pins][2]f64 = undefined;
        const pin_count = if (photo.sidebar.cropping == null) photo.sidebar.shapePins(&photo.doc, &pins, &pin_shape) else 0;
        for (pins[0..pin_count], 0..) |q, i| photo.canvas.pins[i] = photo.toShown(q);
        photo.canvas.pin_count = @intCast(pin_count);
        // Retouching: the spots over the photo.
        photo.canvas.retouching = photo.sidebar.retouching and photo.sidebar.cropping == null and photo.sidebar.maskBar() == null;
        photo.canvas.spots = if (photo.canvas.retouching) try photo.spotMarks(ui.arena()) else &.{};
        const canvas_id = ui.id(@src());
        photo.canvas.covered = app.covered();
        try cv.canvas(ui, canvas_id, &photo.canvas);
        if (photo.canvas.spot_event) |ev| {
            photo.canvas.spot_event = null;
            try photo.spotEvent(ui.arena(), ev, ui.geometry.scale.factor());
            ui.requestFrame();
        }
        if (photo.canvas.pin_pressed) |i| if (i < pin_count) {
            photo.sidebar.shape_ask = .{ .select = pin_shape[i] };
        };
        if (photo.canvas.guide_moved) |g| switch (g) {
            .crop => |k| photo.sidebar.moveCrop(&photo.doc, k, if (photo.canvas.guide_start) |st| (if (st == .crop) st.crop else null) else null, photo.canvas.guide_drag != null),
            .line => |l| photo.sidebar.moveGuide(&photo.doc, .{ .line = photo.lineBetween(l, false) }, photo.canvas.guide_drag != null),
            .oval => |o| photo.sidebar.moveGuide(&photo.doc, .{ .oval = if (shaping) photo.ovalBetween(o, false) else o }, photo.canvas.guide_drag != null),
            .path => |pg| photo.sidebar.moveGuide(&photo.doc, .{ .path = photo.pathBetween(pg, false) }, photo.canvas.guide_drag != null),
        };
        if (app.shell.navigator) {
            if (photo.thumb) |th| if (ui.interaction(canvas_id).rect) |r|
                try bz_ui.navigator.navigator(ui, ui.id(@src()), &photo.canvas, .{ .words = th.words, .width = th.width, .height = th.height }, photo.canvas.inner(r));
        } else bz_ui.navigator.letGo(ui, &photo.canvas);
        if (ui.interaction(canvas_id).rect) |r| try sidebar_mod.toolStrip(ui, ui.id(@src()), &photo.sidebar, &photo.doc, r);
        const panel_id = ui.id(@src());
        if (panel_over and app.shell.showsSidebar()) {
            const room_h = if (ui.interaction(canvas_id).rect) |r| r.h else 0;
            try sidebar_mod.maskPanel(ui, panel_id, &photo.sidebar, &photo.doc, &photo.canvas, true, app.shell.sidebar_side == .left, room_h);
        }
        if (!app.shell.hidden) if (photo.sidebar.maskBar()) |mk| {
            // A mask panel open: the bar draws its shapes.
            const at = photo.sidebar.shapeOn(&photo.doc);
            const kind: ?sidebar_mod.Parametric.Shape.Kind = if (at) |on| on.mask.shapes[on.index].form else null;
            const tools = [_]cv.Tool{
                .{ .paint = cv.paintGradientShape, .tip = try w.withKey(ui, .{ .str = .tip_tool_shape_gradient }, .{ .data = "G" }), .on = kind == .gradient },
                .{ .paint = cv.paintEllipseShape, .tip = try w.withKey(ui, .{ .str = .tip_tool_shape_ellipse }, .{ .data = "E" }), .on = kind == .ellipse },
                .{ .paint = cv.paintPathShape, .tip = try w.withKey(ui, .{ .str = .tip_tool_shape_path }, .{ .data = "P" }), .on = kind == .path or photo.sidebar.drawing != null },
            };
            // The shape edited says whether it adds; else the next one drawn.
            const subtracting = if (at) |on| on.mask.shapes[on.index].subtract else photo.sidebar.shape_subtract;
            var sub: usize = @intFromBool(subtracting);
            const choices = [_]Ui.Label{ .{ .str = .shape_add }, .{ .str = .shape_subtract } };
            const name = maskName(&photo.doc, mk);
            const mode: cv.BarMode = .{ .label = try ui.format(.canvas_mask_mode, &.{name}), .choices = &choices, .selected = &sub, .choices_tip = .{ .str = .tip_shape_op_bar } };
            // The room the shapes' controls need: no caption, but an export is still said.
            if (try cv.bar(ui, ui.id(@src()), &photo.canvas, app.exportCaption(ui) orelse "", &tools, mode)) |i| {
                const k: sidebar_mod.Parametric.Shape.Kind = switch (i) {
                    0 => .gradient,
                    1 => .ellipse,
                    else => .path,
                };
                const on = kind == k or (k == .path and photo.sidebar.drawing != null);
                photo.sidebar.shape_ask = if (on) .done else .{ .add = k };
            }
            if (sub != @intFromBool(subtracting)) photo.sidebar.shape_ask = .{ .subtract = sub == 1 };
        } else {
            const on = if (photo.sidebar.cropping != null) null else photo.sidebar.toolModule(&photo.doc);
            const tools = [_]cv.Tool{
                .{ .paint = cv.paintCrop, .tip = try w.withKey(ui, .{ .str = .tip_tool_crop }, .{ .data = "C" }), .on = photo.sidebar.cropping == .frame },
                .{ .paint = cv.paintStraighten, .tip = try w.withKey(ui, .{ .str = .tip_tool_straighten }, .{ .data = "R" }), .on = photo.sidebar.cropping == .level },
                .{ .paint = cv.paintGraduated, .tip = try w.withKey(ui, .{ .str = .tip_tool_graduated }, .{ .data = "G" }), .on = on == .graduated_density },
                .{ .paint = cv.paintVignette, .tip = try w.withKey(ui, .{ .str = .tip_tool_vignette }, .{ .data = "V" }), .on = on == .vignette },
                .{ .paint = cv.paintRetouch, .tip = try w.withKey(ui, .{ .str = .tip_tool_retouch }, .{ .data = "Q" }), .on = photo.sidebar.retouching },
            };
            if (try cv.bar(ui, ui.id(@src()), &photo.canvas, app.exportCaption(ui) orelse "", &tools, null)) |i| switch (i) {
                0 => photo.sidebar.tool_ask = .{ .toggle = .crop },
                1 => photo.sidebar.tool_ask = .level,
                4 => photo.sidebar.tool_ask = .retouch,
                else => {
                    const m: modules.Id = if (i == 2) .graduated_density else .vignette;
                    photo.sidebar.tool_ask = if (ui.mods.shift) .{ .new = m } else .{ .toggle = m };
                },
            };
        };
        // Assessment is for every photo: switched on one, it stays on the next.
        app.shell.assess = photo.canvas.assess;
        if (photo.canvas.filmstrip) |on| app.shell.filmstrip = on;
        if (app.shell.filmstrip and !app.shell.hidden and app.thumbnails.strip.items.len > 0) {
            const at = filmstrip.indexOf(app.thumbnails, photo.path);
            if (try filmstrip.strip(ui, ui.id(@src()), app.thumbnails, at, app.shell.camera_previews, &app.shell.strip_size)) |i| try app.showLibraryPhoto(i);
        }
        ui.close();
        if (!panel_over and app.shell.showsSidebar()) try sidebar_mod.maskPanel(ui, panel_id, &photo.sidebar, &photo.doc, &photo.canvas, false, app.shell.sidebar_side == .left, 0);
        if (!app.shell.showsSidebar()) {
            // No mask panel in sight: no shapes on the photo.
            photo.sidebar.mask_open_next = null;
            if (photo.sidebar.closeMasks()) ui.requestFrame();
            return;
        }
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
            .panel_after = app.shell.sidebar_side == .right,
            .over = panel_h,
        });
        photo.sidebar.accordion = app.shell.one_module;
        photo.sidebar.own = &app.own_presets;
        app.matchSources(photo);
        try sidebar_mod.sidebar(ui, ui.id(@src()), &photo.sidebar, &photo.doc, &app.clip, &photo.canvas, .{ .kind = &app.shell.scope, .data = photo.scopes }, .{
            .facts = if (photo.facts) |*f| f else null,
            .name = photo.name,
            .folder = std.fs.path.dirname(photo.path) orelse "",
            .width = photo.width,
            .height = photo.height,
            .export_profile = app.shell.export_profile.name(),
        });
        ui.close();
        if (photo.sidebar.closeMasks()) ui.requestFrame();
    }

    /// A tab whose photo is being read: the busy mark, larger, and what is under way.
    fn openingView(app: *App, ui: *Ui, name: []const u8) !void {
        _ = app;
        const t = &ui.theme;
        try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = t.workspace, .direction = .column, .align_x = .center, .align_y = .center, .gap = 12 });
        defer ui.close();
        try w.busy(ui, 24);
        try ui.text(.none, try ui.format(.opening, &.{name}), .{ .size = t.text_size, .color = t.text_dim });
    }

    /// A tab whose photo could not be opened: why, what to do, and how to open another.
    fn failedView(app: *App, ui: *Ui, name: []const u8, why: *unsupported.Failure) !void {
        switch (try unsupported.view(ui, ui.id(@src()), name, why)) {
            .none => {},
            .open => app.wants_dialog = true,
            .report, .samples => |asked| {
                const url = if (asked == .samples) unsupported.samples else try why.missing.?.url(ui.arena(), why.words);
                why.said = if (app.browse(url)) (if (asked == .samples) null else .opened) else if (app.toClipboard(url)) (if (asked == .samples) .page_not_opened else .not_opened) else .no_clipboard;
                ui.requestFrame();
            },
        }
    }

    /// A tab with no photo yet: how to open one.
    fn emptyTab(app: *App, ui: *Ui) !void {
        const t = &ui.theme;
        try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = t.workspace, .direction = .column, .align_x = .center, .align_y = .center, .gap = 8 });
        defer ui.close();
        try ui.text(.none, .{ .str = .empty_tab_title }, .{ .size = 16, .weight = .semibold, .color = t.text });
        try ui.text(.none, .{ .str = .empty_tab_hint }, .{ .size = t.text_size, .color = t.text_dim });
        if (app.notice) |n| try ui.text(.none, .{ .data = n }, .{ .size = t.text_size, .color = t.text });
        try ui.leaf(.none, .{ .height = .px(4) });
        if (try w.button(ui, ui.id(@src()), .{ .str = .open_button }, .{ .kind = .primary })) app.wants_dialog = true;
    }

    /// The thumbnails following the Library's folder and the edits made meanwhile; their lane
    /// given work unless the darkroom is working. True when one changed.
    fn serviceThumbnails(app: *App) !bool {
        const th = app.thumbnails;
        const lib = &app.library;
        if (app.thumbs_listed != lib.listing) {
            app.thumbs_listed = lib.listing;
            const start: std.Io.Timestamp = .now(app.io, .awake);
            try app.listThumbnails();
            if (app.timings) detail.info("thumbnails: {d} photos given in {d:.1} ms", .{ app.thumbnails.folder.items.len, @as(f64, @floatFromInt(start.durationTo(.now(app.io, .awake)).nanoseconds)) / 1e6 });
            // The viewer follows the photos it showed only while the list stays the same.
            if (app.viewing) app.endViewing(false) else if (app.viewer.ghosting()) app.finishViewing();
        }
        // Back in the Library: the photos open may have been edited.
        const on = app.shell.tabs.active == bz_ui.shell.library;
        if (on and !app.was_library) for (app.photos.values()) |p| th.changed(p.path);
        app.was_library = on;
        th.camera_only = app.shell.camera_previews;
        th.paused = app.developing.busy() or app.opening.busy() or app.pending.items.len > 0 or app.exports.items.len > 0;
        return th.step();
    }

    /// The Library's photos given to the thumbnails, with what the index knows of each.
    fn listThumbnails(app: *App) !void {
        const lib = &app.library;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const at = app.placeOfFolder(lib.folder);
        var shown: std.ArrayList(Thumbnails.Shown) = .empty;
        for (lib.entries.items, 0..) |e, i| {
            if (e.folder) continue;
            var hint: ?Thumbnails.Hint = null;
            if (lib.byPath()) {
                if (e.photo) |k| if (k < app.places.index.photos.items.len) {
                    const ph = app.places.index.photos.items[k];
                    hint = .{ .size = ph.size, .head = ph.head };
                };
            } else if (at) |x| {
                const rel = if (x.inside.len == 0) e.name else try std.fs.path.join(a, &.{ x.inside, e.name });
                if (app.places.index.find(x.place, rel)) |k| {
                    const ph = app.places.index.photos.items[k];
                    hint = .{ .size = ph.size, .head = ph.head };
                }
            }
            try shown.append(a, .{ .path = try lib.pathOf(a, i), .hint = hint });
        }
        try app.thumbnails.show(shown.items);
    }

    /// The place holding `folder`, by where its folder is now or, for a disk not connected,
    /// where it was; and `folder` inside it.
    fn placeOfFolder(app: *const App, folder: []const u8) ?struct { place: u16, inside: []const u8, connected: bool } {
        const ps = app.places;
        for (ps.index.places.items, 0..) |p, i| {
            const k: u16 = @intCast(i);
            const root = if (k < ps.where.items.len) (ps.where.items[k] orelse p.root) else p.root;
            if (bz_library.Index.within(root, folder)) |inside| return .{ .place = k, .inside = inside, .connected = ps.connected(k) };
        }
        return null;
    }

    /// The Library's list brought in line with the index: folders counted, a folder of a disk
    /// not connected listed from the index.
    fn refreshListing(app: *App) !void {
        const lib = &app.library;
        try app.places.index.pairUp();
        if (lib.gallery) |g| return app.refreshGallery(g);
        if (lib.timeline) return app.refreshTimeline();
        if (lib.folder.len == 0) return;
        const at = app.placeOfFolder(lib.folder) orelse return;
        app.place_open = at.place;
        if (at.connected and !lib.offline) {
            lib.countFolders(&app.places.index, at.place, at.inside);
            return;
        }
        if (at.connected) {
            // Connected again: from the disk.
            const folder = try app.gpa.dupe(u8, lib.folder);
            defer app.gpa.free(folder);
            try lib.open(folder);
            const again = app.placeOfFolder(lib.folder) orelse return;
            lib.countFolders(&app.places.index, again.place, again.inside);
            return;
        }
        const chosen = if (lib.selected) |i| try app.gpa.dupe(u8, lib.entries.items[i].name) else null;
        defer if (chosen) |c| app.gpa.free(c);
        const inside = try app.gpa.dupe(u8, at.inside);
        defer app.gpa.free(inside);
        try lib.openFromIndex(lib.folder, &app.places.index, at.place, inside);
        if (chosen) |c| for (lib.entries.items, 0..) |e, i| if (std.mem.eql(u8, e.name, c)) {
            lib.choose(i);
        };
    }

    /// The timeline listed from the index as it is now (nothing changes when it lists the same).
    fn refreshTimeline(app: *App) !void {
        const ps = app.places;
        const start: std.Io.Timestamp = .now(app.io, .awake);
        var t = try bz_library.timeline.build(app.gpa, &ps.index);
        defer t.deinit(app.gpa);
        const n = ps.index.places.items.len;
        const roots = try app.gpa.alloc([]const u8, n);
        defer app.gpa.free(roots);
        const connected = try app.gpa.alloc(bool, n);
        defer app.gpa.free(connected);
        for (ps.index.places.items, roots, connected, 0..) |p, *r, *c, i| {
            const k: u16 = @intCast(i);
            r.* = if (k < ps.where.items.len) (ps.where.items[k] orelse p.root) else p.root;
            c.* = ps.connected(k);
        }
        const was = app.library.listing;
        try app.library.showTimeline(&ps.index, t, roots, connected);
        if (app.timings and app.library.listing != was) detail.info("library: timeline of {d} photos in {d} outings listed in {d:.1} ms", .{ t.order.len, t.outings.len, @as(f64, @floatFromInt(start.durationTo(.now(app.io, .awake)).nanoseconds)) / 1e6 });
        // A month asked for: its newest outing at the top.
        if (app.timeline_month) |key| {
            app.timeline_month = null;
            for (app.library.sections.items, 0..) |s, k| if (if (key == undated_month) !s.dated() else s.dated() and monthKey(s.start) == key) {
                app.timeline_scroll = k;
                break;
            };
        }
    }

    /// Gallery `g` listed in its order (gone: the timeline), each photo found in the index by
    /// its path, else by its fingerprint (moved: the gallery follows it); those found nowhere
    /// counted in `gallery_missing`.
    fn refreshGallery(app: *App, g: usize) !void {
        const set = &app.sources.set;
        app.gallery_seen = set.generation;
        if (g >= set.list.items.len) return app.refreshTimeline();
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const refs = set.list.items[g].refs.items;
        var paths: std.ArrayList([]const u8) = .empty;
        var photos: std.ArrayList(?u32) = .empty;
        try paths.ensureTotalCapacity(a, refs.len);
        try photos.ensureTotalCapacity(a, refs.len);
        var missing: usize = 0;
        var twice: std.ArrayList(usize) = .empty;
        for (refs, 0..) |r, k| {
            if (try app.indexOf(a, r.path)) |n| {
                paths.appendAssumeCapacity(r.path);
                photos.appendAssumeCapacity(n);
            } else if (try app.movedPhoto(r)) |n| {
                const now = try app.photoPath(a, n);
                app.sources.unsaved = true;
                if (!try set.repath(app.gpa, g, k, now)) {
                    // The same photo, already in the gallery where it is now.
                    try twice.append(a, k);
                    continue;
                }
                paths.appendAssumeCapacity(now);
                photos.appendAssumeCapacity(n);
            } else missing += 1;
        }
        // Listed first: the paths listed are the gallery's own.
        defer while (twice.pop()) |k| {
            set.drop(app.gpa, g, k);
            app.gallery_seen = set.generation;
        };
        // Moved photos changed the galleries: not to be listed again for that.
        app.gallery_seen = set.generation;
        app.gallery_missing = missing;
        try app.library.showGallery(g, paths.items, photos.items);
    }

    /// The folder of place `k` now (where its disk is mounted), else where it was added.
    fn placeRoot(app: *const App, k: u16) []const u8 {
        const ps = app.places;
        const p = ps.index.places.items[k];
        return if (k < ps.where.items.len) (ps.where.items[k] orelse p.root) else p.root;
    }

    /// The index's photo at `path` (absolute), if it has one.
    fn indexOf(app: *const App, a: Allocator, path: []const u8) !?u32 {
        _ = a;
        const x = &app.places.index;
        for (x.places.items, 0..) |_, i| {
            const k: u16 = @intCast(i);
            const inside = bz_library.Index.within(app.placeRoot(k), path) orelse continue;
            return x.find(k, inside);
        }
        return null;
    }

    /// The index's photo `n`'s absolute path, in `a`.
    fn photoPath(app: *const App, a: Allocator, n: u32) ![]const u8 {
        const ph = app.places.index.photos.items[n];
        return std.fs.path.join(a, &.{ app.placeRoot(ph.place), ph.path });
    }

    /// The index's photo with the fingerprint of `r`, if one has it.
    fn movedPhoto(app: *App, r: bz_library.galleries.Ref) !?u32 {
        const x = &app.places.index;
        if (app.moved_of != x.generation +% 1) {
            app.moved_of = x.generation +% 1;
            app.moved.clearRetainingCapacity();
            try app.moved.ensureTotalCapacity(app.gpa, @intCast(x.photos.items.len));
            for (x.photos.items, 0..) |p, n| app.moved.putAssumeCapacity(.{ .size = p.size, .head = p.head, .taken = p.taken, .serial = p.serial }, @intCast(n));
        }
        const serial: u32 = if (r.serial.len == 0) 0 else x.string_ids.get(r.serial) orelse return null;
        return app.moved.get(.{ .size = r.size, .head = r.head, .taken = r.taken, .serial = serial });
    }

    /// What a gallery keeps of the photos at `paths`; those not in the index left out
    /// (`left_out` counts them).
    fn refsOf(app: *App, a: Allocator, paths: []const []const u8, left_out: *usize) ![]bz_library.galleries.Ref {
        const x = &app.places.index;
        var out: std.ArrayList(bz_library.galleries.Ref) = .empty;
        for (paths) |path| {
            const n = (try app.indexOf(a, path)) orelse {
                left_out.* += 1;
                continue;
            };
            const p = x.photos.items[n];
            try out.append(a, .{ .path = path, .size = p.size, .head = p.head, .taken = p.taken, .serial = x.string(p.serial) });
        }
        return out.items;
    }

    /// The photos at `paths` put in gallery `g` (0: marked), told in the notice line.
    fn addToGallery(app: *App, g: usize, asked: []const []const u8) !void {
        if (asked.len == 0) return;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const paths = try Library.readable(a, asked);
        if (paths.len == 0) return app.say_notice(.unread_not_done);
        var left_out: usize = 0;
        const refs = try app.refsOf(a, paths, &left_out);
        const st = &app.sources;
        if (g >= st.set.list.items.len) return;
        const n = try st.set.add(app.gpa, g, refs);
        if (n > 0) st.unsaved = true;
        if (g > 0) st.last = g;
        if (left_out > 0) return app.say_notice(.gallery_not_indexed);
        if (g > 0) app.setNotice("{s}", .{try bz_ui.strings.format(a, app.language(), .gallery_added, &.{ try std.fmt.allocPrint(a, "{d}", .{n}), st.set.list.items[g].name })});
    }

    /// M: the photos picked marked, or the mark taken away when all of them have it.
    fn toggleMarks(app: *App, asked: []const []const u8) !void {
        const st = &app.sources;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const paths = try Library.readable(arena.allocator(), asked);
        if (paths.len == 0 and asked.len > 0) return app.say_notice(.unread_not_done);
        var all = paths.len > 0;
        for (paths) |p| if (!st.set.isMarked(p)) {
            all = false;
        };
        if (all) {
            if (st.set.take(app.gpa, 0, paths) > 0) st.unsaved = true;
        } else try app.addToGallery(0, paths);
    }

    /// B: the photos picked put in the last gallery used, else in a new one named first.
    fn addToLast(app: *App, paths: []const []const u8) !void {
        if (paths.len == 0) return;
        for (paths) |p| {
            if (!Library.isUnread(p)) break;
        } else return app.say_notice(.unread_not_done);
        const st = &app.sources;
        if (st.last) |g| if (g > 0 and g < st.set.list.items.len) return app.addToGallery(g, paths);
        st.naming = .{ .add_picked = true };
    }

    /// The list as the window will show it once everything is read, waited for (for a picture).
    fn settlePairs(app: *App, pool: *isolate.Pool) !void {
        try app.pair_times.start(.{ .pool = pool });
        try app.applyFilter();
        while (app.pair_times.busy()) {
            if (!try app.pair_times.step()) try std.Io.sleep(app.io, .fromMilliseconds(2), .awake);
        }
        _ = try app.pair_times.step();
        try app.applyFilter();
    }

    /// `taken` filled for the photos listed that no place holds, from what was read of them; those
    /// that share a name, RAW and JPEG, are asked for when the list is new. `placed`: the folder
    /// shown is a place's, whose scan says it all.
    fn outsideTimes(app: *App, a: Allocator, placed: bool, taken: []?i64) !void {
        const lib = &app.library;
        const full = lib.full.items;
        const ask = app.pairs_asked != lib.full_listing;
        app.pairs_asked = lib.full_listing;
        if (placed) return;
        const files = try a.alloc(bz_library.pairs.File, full.len);
        for (files, full) |*f, e| f.* = if (e.folder) .{} else .{ .path = e.name };
        const jpeg = try a.alloc(?u32, full.len);
        try bz_library.pairs.byName(a, files, jpeg);
        var wanted: std.ArrayList([]const u8) = .empty;
        for (jpeg, 0..) |j, i| if (j) |k| for ([_]usize{ i, k }) |n| {
            // Of a gallery or the timeline, those the index has.
            if (lib.byPath() and full[n].photo != null) continue;
            const path = try lib.fullPath(a, n);
            taken[n] = app.pair_times.taken(path);
            if (ask) try wanted.append(a, path);
        };
        if (ask) try app.pair_times.ask(wanted.items);
    }

    /// The Library's list narrowed by the filter bar's filter, and the bar's counts made, when
    /// the list, the index or the filter changed since. A folder outside every place has no
    /// facts to filter by: shown whole.
    fn applyFilter(app: *App) !void {
        const lib = &app.library;
        const fb = &app.filters;
        const x = &app.places.index;
        const at = if (lib.byPath()) null else app.placeOfFolder(lib.folder);
        fb.available = lib.byPath() or at != null;
        var h: std.hash.Wyhash = .init(fb.hash());
        h.update(std.mem.asBytes(&lib.full_listing));
        h.update(std.mem.asBytes(&x.generation));
        h.update(std.mem.asBytes(&fb.available));
        h.update(std.mem.asBytes(&app.pair_times.generation));
        h.update(std.mem.asBytes(&lib.opened_generation));
        const key = h.final() | 1;
        if (key == fb.key) return;
        fb.key = key;
        _ = fb.arena.reset(.retain_capacity);
        fb.counts = .{};
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        // Each photo in the index, and when it was taken: a RAW and its JPEG are one.
        const numbers = try a.alloc(?u32, lib.full.items.len);
        const taken = try a.alloc(?i64, lib.full.items.len);
        @memset(numbers, null);
        @memset(taken, null);
        if (fb.available) for (lib.full.items, numbers, taken) |e, *n, *t| {
            if (e.folder) continue;
            const found: ?u32 = if (lib.byPath()) e.photo else blk: {
                const pl = at.?;
                break :blk x.find(pl.place, if (pl.inside.len == 0) e.name else try std.fs.path.join(a, &.{ pl.inside, e.name }));
            };
            const k = found orelse continue;
            if (k >= x.photos.items.len) continue;
            n.* = k;
            const when = x.photos.items[k].taken;
            if (when != bz_library.Index.no_time) t.* = when;
        };
        try app.outsideTimes(a, at != null, taken);
        try lib.setPairs(taken);
        if (!fb.available) return lib.narrow(null);
        // The photos' facts (folders always shown, never counted).
        var facts: std.ArrayList(bz_library.filter.Facts) = .empty;
        var which: std.ArrayList(usize) = .empty;
        try facts.ensureTotalCapacity(a, lib.full.items.len);
        try which.ensureTotalCapacity(a, lib.full.items.len);
        // Each photo's series, from the index (a folder in none).
        const shots = try a.alloc(raw.modes.Shot, lib.full.items.len);
        const stars = try a.alloc(u8, lib.full.items.len);
        // The files not read yet that the filter hides.
        const unread = try a.alloc(bool, lib.full.items.len);
        @memset(unread, false);
        @memset(shots, .{ .series = null });
        @memset(stars, 0);
        for (lib.full.items, 0..) |e, i| {
            // A RAW's JPEG is not another photo.
            if (e.folder or e.follows) continue;
            const name = lib.shownName(e);
            // Nothing is known of it but its name.
            if (!e.shows()) {
                unread[i] = !try bz_library.filter.passesByName(a, &fb.filter, name);
                continue;
            }
            var f: bz_library.filter.Facts = .{ .name = name };
            if (numbers[i]) |n| {
                const p = x.photos.items[n];
                f = .of(x, p, name);
                shots[i] = .{
                    // The camera's JPEG of a frame is not another frame.
                    .series = if (Library.isPicture(name)) null else p.mode.series,
                    .camera = try std.fmt.allocPrint(a, "{d}/{d}", .{ p.camera, p.serial }),
                    .time = taken[i],
                    .exposure_s = p.exposure,
                };
                stars[i] = p.stars();
            }
            f.jpeg = e.jpeg != null;
            facts.appendAssumeCapacity(f);
            which.appendAssumeCapacity(i);
        }
        // A gallery keeps the order given: no stacks.
        if (lib.gallery != null) @memset(shots, .{ .series = null });
        try lib.setSeries(shots, stars);
        const kept = try a.alloc(bool, facts.items.len);
        fb.counts = try bz_library.filter.apply(fb.arena.allocator(), &fb.filter, facts.items, kept);
        if (fb.filter.empty()) return lib.narrow(null);
        const keep = try a.alloc(bool, lib.full.items.len);
        for (keep, unread) |*k, hidden| k.* = !hidden;
        for (which.items, kept) |i, k| keep[i] = k;
        try lib.narrow(keep);
    }

    /// The index told at once of a rating given in the Library, or of new tags (the sidecar
    /// follows on its lane): the filters count them now.
    fn markSaid(app: *App, path: []const u8, r: ?Rating, set: ?[]const u8) !void {
        const ps = app.places;
        const Index = bz_library.Index;
        for (ps.index.places.items, 0..) |p, i| {
            const k: u16 = @intCast(i);
            const root = if (k < ps.where.items.len) (ps.where.items[k] orelse p.root) else p.root;
            const inside = Index.within(root, path) orelse continue;
            const n = ps.index.find(k, inside) orelse return;
            const ph = ps.index.photos.items[n];
            // Its sidecar's time stays as last read: the next scan reads it again once written.
            const time = if (ph.sidecar == Index.sidecar_unread) Index.no_sidecar else ph.sidecar;
            try ps.index.setMarks(n, .{
                .sidecar = time,
                .rating = if (r) |x| @backingInt(x) else ph.rating,
                .edited = ph.edited,
                .tags = set orelse ps.index.string(ph.tags),
            });
            ps.unsaved = true;
            return;
        }
    }

    /// What the index says of the photo `path`'s sidecar is not so: read again now.
    fn forget(app: *App, path: []const u8) void {
        const n = (app.indexOf(app.gpa, path) catch return) orelse return;
        const ph = &app.places.index.photos.items[n];
        if (ph.sidecar != bz_library.Index.sidecar_unread) ph.sidecar = bz_library.Index.sidecar_stale;
        app.places.unsaved = true;
        // Out of memory: the next scan does it.
        app.places.rescan(ph.place) catch {};
    }

    /// Goes to `folder` (copied) in the Library, between frames.
    fn libraryTo(app: *App, folder: []const u8) !void {
        if (app.library_to) |x| app.gpa.free(x);
        app.library_to = try app.gpa.dupe(u8, folder);
        app.library_go = .{ .to = app.library_to.? };
    }

    /// The user's pictures folder (`XDG_PICTURES_DIR`, else `~/Pictures`), absolute, in the
    /// frame's arena; null when there is none to offer (no home, the folder missing, or
    /// already a place).
    fn picturesFolder(app: *App, ui: *Ui) !?[]const u8 {
        const home = app.env.home orelse return null;
        if (home.len == 0 or home[0] != '/') return null;
        const a = ui.arena();
        var named: []const u8 = bz_export.user_dirs.fallback;
        if (app.env.config_dir) |c| if (std.fs.path.dirname(c)) |config_home| {
            const file = try std.fs.path.join(a, &.{ config_home, "user-dirs.dirs" });
            if (std.Io.Dir.cwd().readFileAlloc(app.io, file, a, .limited(64 << 10))) |bytes| {
                if (bz_export.user_dirs.pictures(bytes)) |t| named = try a.dupe(u8, t.slice());
            } else |_| {}
        };
        const folder = if (std.mem.startsWith(u8, named, "~/")) try std.fs.path.join(a, &.{ home, named[2..] }) else named;
        if (!isFolder(app.io, folder)) return null;
        if (app.places.index.placeOf(folder) != null) return null;
        return folder;
    }

    /// The Library's sidebar: where photos come from (`sources`) and the chosen photo under
    /// it; or the chosen photo's Info, a row back to the list above it.
    fn placesPanel(app: *App, ui: *Ui) !void {
        const t = &ui.theme;
        const panel = ui.id(@src());
        const panel_h = if (ui.interaction(panel).rect) |r| r.h else blk: {
            ui.requestFrame();
            break :blk 0;
        };
        try ui.open(panel, .{ .width = .px(app.shell.sidebar_width), .height = .fill, .fill = t.panel, .direction = .column });
        defer ui.close();
        _ = try w.splitter(ui, ui.id(@src()), &app.shell.sidebar_width, .{
            .min = bz_ui.shell.sidebar_min,
            .max = bz_ui.shell.sidebar_max,
            .default = bz_ui.shell.sidebar_default,
            .panel_after = app.shell.sidebar_side == .right,
            .over = panel_h,
        });
        if (app.library_info) {
            const back = ui.id(@src());
            const r = try w.listRow(ui, back, .{ .height = 36, .padding = .{ .left = 10, .right = 12 } });
            if (r.clicked) app.library_info = false;
            try ui.leaf(.none, .{ .width = .px(14), .height = .fill, .paint = try ui.paintWith(u32, t.text_dim, paintBack) });
            try ui.text(.none, .{ .str = .info_back }, .{ .size = t.text_size, .color = t.text });
            r.end();
            try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
            return app.infoTab(ui);
        }
        const model = try app.sourcesModel(ui);
        const asked = try sources_list.list(ui, ui.id(@src()), &app.sources, model, &app.drop_on);
        // Kept as a path: the tree's rows may change before the photos are let go of.
        if (app.drop_on) |on| if (on == .folder) {
            app.drop_path.clearRetainingCapacity();
            try app.drop_path.appendSlice(app.gpa, try app.treePath(ui.arena(), on.folder));
        };
        try app.sourceAction(asked);
        try app.chosenPanel(ui);
    }

    /// What the sidebar's list shows: counts, places, saved filters, what the grid shows.
    fn sourcesModel(app: *App, ui: *Ui) !sources_list.Model {
        const ps = app.places;
        const st = &app.sources;
        try st.count(&ps.index);
        const a = ui.arena();
        const places = try a.alloc(sources_list.Place, ps.index.places.items.len);
        const progress = ps.progress();
        for (ps.index.places.items, places, 0..) |p, *out, i| {
            const k: u16 = @intCast(i);
            const name = std.fs.path.basename(p.root);
            out.* = .{
                .name = if (name.len > 0) name else p.root,
                .root = app.placeRoot(k),
                .count = if (i < st.place_counts.len) st.place_counts[i] else 0,
                .connected = ps.connected(k),
            };
            if (progress) |pr| if (pr.place == k and pr.of > 0) {
                out.reading = .{ pr.done, pr.of };
            };
        }
        try ps.index.pairUp();
        const saved = app.filters.saved.items.items;
        const smart = try a.alloc([]const u8, saved.len);
        for (saved, smart) |x, *out| out.* = x.name;
        const lib = &app.library;
        var m: sources_list.Model = .{ .on = .other, .all = ps.index.photoCount(), .places = places, .smart = smart, .dragging = app.photo_drag.on() };
        if (lib.gallery) |g| {
            m.on = if (g == 0) .marked else .{ .gallery = g };
        } else if (lib.timeline) {
            m.on = .all;
            for (0..saved.len) |i| if (try app.filters.isUsed(a, i)) {
                m.on = .{ .smart = i };
                break;
            };
            if (app.timeline_top) |k| if (k < lib.sections.items.len and lib.sections.items[k].dated()) {
                m.month = monthKey(lib.sections.items[k].start);
            };
        } else if (app.placeOfFolder(lib.folder)) |pl| {
            m.on = .{ .place = pl.place };
            m.inside = pl.inside;
            // A folder newly shown: the folders holding it opened in the tree.
            const shown = std.hash.Wyhash.hash(1, lib.folder);
            if (app.tree_shown != shown) {
                app.tree_shown = shown;
                try st.reveal(&ps.index, pl.place, pl.inside);
            }
        }
        st.setPinnedOnly(app.shell.pinned_only);
        const dirs = try a.alloc([]const []const u8, ps.dirs.items.len);
        for (ps.dirs.items, dirs) |d, *out| out.* = d.list;
        try st.tree(&ps.index, .{ .dirs = dirs, .generation = ps.dirs_generation });
        return m;
    }

    /// The folder `at` of the tree, absolute.
    fn treePath(app: *const App, a: Allocator, at: sources_list.At) ![]const u8 {
        const root = app.placeRoot(at.place);
        return if (at.inside.len == 0) a.dupe(u8, root) else std.fs.path.join(a, &.{ root, at.inside });
    }

    /// What the sidebar's list was asked.
    fn sourceAction(app: *App, act: sources_list.Action) !void {
        const lib = &app.library;
        const st = &app.sources;
        switch (act) {
            .none => {},
            .all => {
                // From a saved filter: every photo again.
                if (lib.timeline and app.filters.filter.active() > 0) {
                    for (0..app.filters.saved.items.items.len) |i| if (try app.filters.isUsed(app.gpa, i)) {
                        app.filters.clear();
                        break;
                    };
                }
                app.timeline_scroll = 0;
                app.library_go = .timeline;
            },
            .marked => app.library_go = .{ .gallery = 0 },
            .month => |key| {
                app.timeline_month = key;
                app.library_go = .timeline;
            },
            .undated => {
                app.timeline_month = undated_month;
                app.library_go = .timeline;
            },
            .place => |k| {
                app.place_open = k;
                try app.libraryTo(app.placeRoot(k));
            },
            .folder => |f| if (f.place < app.places.index.places.items.len) {
                app.place_open = f.place;
                const root = app.placeRoot(f.place);
                const folder = try std.fs.path.join(app.gpa, &.{ root, f.inside });
                defer app.gpa.free(folder);
                try app.libraryTo(folder);
            },
            .folder_new, .folder_rename, .folder_trash => |f| if (f.place < app.places.index.places.items.len) {
                const folder = try app.treePath(app.gpa, f);
                defer app.gpa.free(folder);
                switch (act) {
                    .folder_new => try app.startNewFolder(folder),
                    .folder_rename => try app.startFolderRename(folder),
                    else => try app.askTrashFolder(folder),
                }
            },
            .pinned_only => |on| app.shell.pinned_only = on,
            .place_add => app.startPlaceDialog(),
            .place_remove => |k| app.place_remove = k,
            .gallery => |g| app.library_go = .{ .gallery = g },
            .gallery_new => st.naming = .{},
            .gallery_rename => |g| if (g > 0 and g < st.set.list.items.len) {
                var n: sources_list.Naming = .{ .rename = g };
                n.edit.set(st.set.list.items[g].name);
                st.naming = n;
            },
            .gallery_remove => |g| {
                st.removed(g);
                if (lib.gallery) |shown| {
                    if (shown == g) app.library_go = .timeline else if (shown > g) lib.gallery = shown - 1;
                }
            },
            .smart => |i| {
                try app.filters.use(i);
                if (!lib.timeline) app.library_go = .timeline;
            },
            .smart_remove => |i| app.filters.remove(app.io, i),
        }
    }

    /// The name typed in the galleries' sheet: a gallery made (the photos picked put in it
    /// when asked) or renamed; refused, why said in the sheet.
    fn galleryNamed(app: *App, ui: *Ui, name: []const u8) !void {
        const st = &app.sources;
        const n = if (st.naming) |*x| x else return;
        const refused: ?Str = blk: {
            if (n.rename) |g| {
                st.set.rename(app.gpa, g, name) catch |err| break :blk try whyNotNamed(err);
                break :blk null;
            }
            const g = st.set.create(app.gpa, name) catch |err| break :blk try whyNotNamed(err);
            st.last = g;
            if (n.add_picked) try app.addToGallery(g, try app.library.pickedFrames(ui.arena()));
            break :blk null;
        };
        if (refused) |why| {
            n.problem = why;
            n.focus = true;
            return;
        }
        st.unsaved = true;
        st.naming = null;
    }

    /// The Info tab: the chosen photo's stars, scopes, shooting data and where its file is.
    fn infoTab(app: *App, ui: *Ui) !void {
        const lib = &app.library;
        const i = lib.selected orelse return app.infoOf(ui, null, null);
        if (i >= lib.entries.items.len or lib.entries.items[i].folder) return app.infoOf(ui, null, null);
        const path = try lib.pathOf(ui.arena(), i);
        var s = try app.shownOf(ui, i);
        const counted = try app.libraryScopes(path) != null;
        if (counted) s.source = app.library_scope_kind;
        try app.infoOf(ui, s, if (counted) path else null);
    }

    /// The scopes of the thumbnail of `path`, counted again only for another thumbnail; null:
    /// no thumbnail yet.
    fn libraryScopes(app: *App, path: []const u8) !?*const bz_ui.scopes.Data {
        const of = std.hash.Wyhash.hash(0, path);
        if (app.thumbnails.entries.get(path)) |e| if (e.words) |words| if (e.have) |h| if (words.len == @as(usize, h.width) * h.height and h.width < 1 << 16) {
            const id = @intFromPtr(words.ptr) ^ words.len;
            if (of != app.library_scope_of or id != app.library_scope_words or app.library_scope_data == null) {
                const d = app.library_scope_data orelse try app.gpa.create(bz_ui.scopes.Data);
                app.library_scope_data = d;
                d.count(words, h.width, h.height);
                app.library_scope_of = of;
                app.library_scope_words = id;
                app.library_scope_kind = h.kind;
            }
        };
        return if (app.library_scope_data != null and app.library_scope_of == of) app.library_scope_data else null;
    }

    /// What the Info of the entry `i` (a photo) shows, as the index has it; what its scopes
    /// are counted from is left to the caller.
    fn shownOf(app: *App, ui: *Ui, i: usize) !photo_info.Shown {
        const lib = &app.library;
        const path = try lib.pathOf(ui.arena(), i);
        const entry = app.thumbnails.entries.get(path);
        var s: photo_info.Shown = .{
            .name = lib.shownName(lib.entries.items[i]),
            .jpeg = lib.jpegName(lib.entries.items[i]),
            .folder = std.fs.path.dirname(path) orelse path,
            .rating = if (entry) |x| x.shownRating() else .none,
            .edited = if (entry) |x| x.edited() else false,
            .tags = try app.tagsOf(ui.arena(), path),
        };
        const x = &app.places.index;
        var place: ?u16 = null;
        if (try app.indexPhoto(ui, i)) |k| {
            const ph = x.photos.items[k];
            s.shot = .{ .camera = x.string(ph.camera), .lens = x.string(ph.lens), .focal = ph.focal, .aperture = ph.aperture, .exposure = ph.exposure, .iso = ph.iso };
            if (ph.taken != bz_library.Index.no_time) s.taken = ph.taken;
            s.mode = ph.mode;
            s.bytes = ph.size;
            if (entry == null) {
                s.rating = std.enums.fromInt(Rating, ph.rating) orelse .none;
                s.edited = ph.edited;
            }
            place = ph.place;
        } else if (!lib.timeline) if (app.placeOfFolder(lib.folder)) |pl| {
            place = pl.place;
        };
        if (place) |k| if (k < x.places.items.len) {
            const root = x.places.items[k].root;
            const name = std.fs.path.basename(root);
            s.where = .{
                .place = if (name.len > 0) name else root,
                .disk = if (x.places.items[k].disk) |d| d.uuid else null,
                .connected = app.places.connected(k),
            };
        };
        if (lib.offline) s.where.connected = false;
        return s;
    }

    /// The Info tab of `s` (`path` its file: its stars given there).
    fn infoOf(app: *App, ui: *Ui, s: ?photo_info.Shown, path: ?[]const u8) !void {
        const data: ?*const bz_ui.scopes.Data = if (path != null) app.library_scope_data else null;
        if (try photo_info.tab(ui, ui.id(@src()), s, &app.library_scope, data)) |given| {
            const p = if (s) |x| (if (path) |q| q else try std.fs.path.join(ui.arena(), &.{ x.folder, x.name })) else return;
            try app.rate(&.{p}, .{ .set = given });
            ui.requestFrame();
        }
    }

    /// The folder's list, and the places beside it; the viewer over them.
    fn libraryView(app: *App, ui: *Ui) !void {
        const area_id = ui.id(@src());
        try ui.open(area_id, .{ .width = .fill, .height = .fill, .direction = .row, .reversed = app.shell.sidebar_side == .left, .fill = if (app.viewing) ui.theme.workspace else 0 });
        // Under the viewer only while it moves (it grows out of a cell): once open, nothing of
        // the Library is made under it, the grid's thumbnails asking nothing of the lane the
        // viewer's pictures are made on.
        if (!app.viewing or app.viewer.motion != null) {
            try app.libraryList(ui);
            if (app.shell.showsSidebar()) try app.placesPanel(ui);
        }
        ui.close();
        const area = ui.interaction(area_id).rect;
        if (app.viewing) {
            try app.viewerFrame(ui, area);
        } else if (app.viewer.ghosting()) {
            var ats: [Viewer.per_page]usize = undefined;
            var cells: [Viewer.per_page]?Ui.Rect = undefined;
            const back = app.viewer.ghostEntries(&ats);
            for (back, 0..) |i, k| cells[k] = app.cellOf(ui, i);
            if (!try app.viewer.ghost(ui, ui.id(@src()), area, cells[0..back.len])) app.finishViewing();
        }
        try app.libraryKeys(ui);
    }

    /// The grid's cell of the entry `i` in the last frame, when it had one.
    fn cellOf(app: *App, ui: *Ui, i: usize) ?Ui.Rect {
        const lib = &app.library;
        if (i >= lib.entries.items.len) return null;
        return ui.interaction(grid_view.cellId(app.grid_id, lib.entries.items[i].name)).rect;
    }

    /// The viewer over the Library's box `area`: the photos compared, else the chosen one.
    fn viewerFrame(app: *App, ui: *Ui, area: ?Ui.Rect) !void {
        const lib = &app.library;
        const a = ui.arena();
        const many = app.compared.items.len >= 2;
        const ats: []const usize = if (many) app.compared.items else &.{app.viewed() orelse return app.stopViewing()};
        for (ats) |i| if (i >= lib.entries.items.len or lib.entries.items[i].folder) return app.stopViewing();
        const focus = if (many) @min(app.compare_focus, ats.len - 1) else 0;
        const photos = try a.alloc(Viewer.Photo, ats.len);
        for (ats, photos) |i, *ph| ph.* = try app.viewerPhoto(ui, i);
        var o: Viewer.Options = .{ .area = area, .photos = photos, .focus = focus, .offline = lib.offline, .still = app.shell.reduce_motion };
        if (!many) {
            const at = ats[0];
            const near = Viewer.neighbours(lib, at);
            o.previous = near.previous != null;
            o.next = near.next != null;
            var after: std.ArrayList([]const u8) = .empty;
            for ([_]?usize{ near.next, near.previous }) |x| if (x) |i| try after.append(a, try lib.pathOf(a, i));
            o.neighbours = after.items;
            o.position = Viewer.position(lib, at);
        }
        if (app.viewer.info) {
            var s = try app.shownOf(ui, ats[focus]);
            s.source = if (app.thumbnails.large(photos[focus].path) != null) .render else if (app.thumbnails.entries.get(photos[focus].path)) |e| (if (e.have) |h| h.kind else null) else null;
            o.info = s;
        }
        switch (try app.viewer.view(ui, ui.id(@src()), app.thumbnails, o)) {
            .none => {},
            .previous => app.view(false),
            .next => app.view(true),
            .close => app.stopViewing(),
            .focus => |k| app.focusCompared(k),
            .open => |k| if (!Library.isPicture(photos[k].path)) try app.queueOpen(photos[k].path),
            .rate => |r| if (!lib.offline) {
                try app.rate(&.{photos[r.index].path}, .{ .set = r.rating });
                // Shown fixed at once, not at the pointer's next move.
                ui.requestFrame();
            },
            .mark => |k| try app.toggleMarks(&.{photos[k].path}),
        }
    }

    /// What the viewer shows of the entry `i` (a photo).
    fn viewerPhoto(app: *App, ui: *Ui, i: usize) !Viewer.Photo {
        const lib = &app.library;
        const path = try lib.pathOf(ui.arena(), i);
        const th = app.thumbnails;
        var ph: Viewer.Photo = .{ .at = i, .path = path, .name = lib.shownName(lib.entries.items[i]), .jpeg = lib.entries.items[i].jpeg != null, .marked = app.sources.set.isMarked(path), .cell = app.cellOf(ui, i) };
        const entry = th.entries.get(path);
        if (entry) |e| ph.rating = e.shownRating();
        const folders = lib.folders();
        if (i >= folders) if (th.drawn(i - folders)) |d| if (d.words) |words| if (d.have) |h| {
            ph.thumb = .{ .words = words, .width = h.width, .height = h.height };
        };
        const x = &app.places.index;
        if (try app.indexPhoto(ui, i)) |k| {
            const p = x.photos.items[k];
            ph.shot = .{ .camera = x.string(p.camera), .lens = x.string(p.lens), .focal = p.focal, .aperture = p.aperture, .exposure = p.exposure, .iso = p.iso };
            if (p.taken != bz_library.Index.no_time) ph.taken = p.taken;
            if (entry == null) ph.rating = std.enums.fromInt(Rating, p.rating) orelse .none;
        }
        return ph;
    }

    /// The photo the viewer shows, if it still is one of the list's.
    fn viewed(app: *App) ?usize {
        const lib = &app.library;
        const at = lib.selected orelse return null;
        if (at >= lib.entries.items.len or !lib.entries.items[at].shows()) return null;
        return at;
    }

    /// The photo the viewer's keys act on: the one in the accent of those compared, else the
    /// one shown.
    fn viewerFocus(app: *App) ?usize {
        if (app.compared.items.len >= 2) return app.compared.items[@min(app.compare_focus, app.compared.items.len - 1)];
        return app.viewed();
    }

    /// The viewer to the photo after (or before) the one shown.
    fn view(app: *App, forward: bool) void {
        const at = app.viewed() orelse return;
        const near = Viewer.neighbours(&app.library, at);
        if (if (forward) near.next else near.previous) |i| app.library.choose(i);
    }

    /// Space: the photos picked compared when two or more are, else the chosen one shown.
    fn startViewing(app: *App) !void {
        const lib = &app.library;
        app.compared.clearRetainingCapacity();
        app.compare_focus = 0;
        var it = lib.picked.iterator(.{});
        while (it.next()) |i| {
            if (i >= lib.entries.items.len) break;
            if (lib.entries.items[i].shows()) try app.compared.append(app.gpa, i);
        }
        if (app.compared.items.len >= 2) {
            const chosen = lib.selected orelse app.compared.items[0];
            app.compare_focus = std.mem.indexOfScalar(usize, app.compared.items, chosen) orelse 0;
            app.focusCompared(app.compare_focus);
        } else {
            app.compared.clearRetainingCapacity();
            if (app.viewed() == null) return;
        }
        // A closing still on its way is done at once.
        if (app.viewer.ghosting()) app.finishViewing();
        app.viewing = true;
        app.viewer_closed = false;
        app.viewer.opened(app.shell.reduce_motion);
    }

    /// Of the photos compared, the `k`th the one the keys act on (and the Library's chosen).
    fn focusCompared(app: *App, k: usize) void {
        if (k >= app.compared.items.len) return;
        app.compare_focus = k;
        app.library.moveTo(app.compared.items[k]);
    }

    /// Of the photos compared, the next (or the one before) the one the keys act on.
    fn stepCompared(app: *App, forward: bool) void {
        const n = app.compared.items.len;
        if (n < 2) return;
        const k = @min(app.compare_focus, n - 1);
        app.focusCompared(if (forward) (k + 1) % n else (k + n - 1) % n);
    }

    /// Delete while comparing: the photo in the accent taken out of the compare (its file
    /// stays); one left is shown alone.
    fn dropCompared(app: *App) void {
        const n = app.compared.items.len;
        if (n < 2) return;
        const k = @min(app.compare_focus, n - 1);
        _ = app.compared.orderedRemove(k);
        if (app.compared.items.len == 1) {
            app.library.moveTo(app.compared.items[0]);
            app.compared.clearRetainingCapacity();
            return;
        }
        app.focusCompared(@min(k, app.compared.items.len - 1));
    }

    /// Called while a frame is built: the viewer goes back into the cells (unless the settings
    /// reduce the animations); what it painted is let go of between frames once it is gone.
    fn stopViewing(app: *App) void {
        app.endViewing(true);
    }

    fn endViewing(app: *App, animated: bool) void {
        app.viewing = false;
        app.grid_reveal = true;
        app.compared.clearRetainingCapacity();
        if (animated and app.viewer.closing(app.shell.reduce_motion)) return;
        app.finishViewing();
    }

    /// The viewer gone: what it painted let go of between frames, nothing large kept.
    fn finishViewing(app: *App) void {
        app.viewer.motion = null;
        app.viewer_closed = true;
        app.thumbnails.letGoLarges();
    }

    // --- The Library's file operations.

    /// What the user asked of the selected photos, between frames.
    fn fileAsked(app: *App, ask: FileAsk) !void {
        if (ask == .rename) return app.renameNow();
        if (ask == .folder_trash) return app.trashFolderNow();
        if (app.filingBusy() or app.file_waiting != null) {
            if (ask == .delete) app.dropDeleting();
            return app.say_notice(.filing_busy);
        }
        if (ask == .delete) {
            const paths = app.deleting orelse return;
            // More goes than the sheet said (their times were read meanwhile): said first.
            const jpegs = try app.countJpegs(paths);
            if (jpegs > app.deleting_jpegs) {
                app.deleting_jpegs = jpegs;
                app.deleting_focus = true;
                return;
            }
            app.deleting = null;
            defer freePaths(app.gpa, paths);
            return app.startFiling(.delete, paths, null);
        }
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const paths = try app.library.pickedFrames(arena.allocator());
        if (paths.len == 0) return app.say_notice(.filing_none);
        switch (ask) {
            .trash => try app.startFiling(.trash, paths, null),
            .copy, .move => {
                app.file_waiting = .{ .kind = if (ask == .copy) .copy else .move, .paths = try dupePaths(app.gpa, paths) };
                app.startFolderDialog(ask == .copy);
            },
            .delete, .rename, .folder_trash => unreachable,
        }
    }

    /// The file lane has something to do, or to begin.
    fn filingBusy(app: *App) bool {
        return app.filing_next != null or app.filing.busy();
    }

    /// Ratings not yet in their sidecars.
    fn ratingsPending(app: *App) bool {
        return app.rating_queue.items.len > 0 or app.rating.busy();
    }

    /// Whether the photo `path` is being moved, trashed or deleted.
    fn leaving(app: *App, path: []const u8) bool {
        const t: *const filing.Task = if (app.filing_next) |*x| x else app.filing.current() orelse return false;
        if (t.kind == .copy) return false;
        for (t.paths) |p| if (std.mem.eql(u8, p, path)) return true;
        return false;
    }

    /// Whether a tab shows the photo `path`, or is about to.
    fn hasTab(app: *App, path: []const u8) bool {
        if (app.shell.tabs.count() == 0) return false;
        const real = std.Io.Dir.cwd().realPathFileAlloc(app.io, path, app.gpa) catch return false;
        defer app.gpa.free(real);
        for (app.photos.values()) |p| if (std.mem.eql(u8, p.path, real)) return true;
        for (app.pending.items) |p| if (std.mem.eql(u8, p.path, real)) return true;
        if (app.opening.current()) |t| if (std.mem.eql(u8, t.path, real)) return true;
        return false;
    }

    /// The JPEGs that go with the photos `paths` (one each, in `a`), as the disk has them now.
    fn jpegsOf(app: *App, a: Allocator, paths: []const []const u8) ![]const ?[]const u8 {
        const Times = struct {
            app: *App,
            pub fn taken(t: @This(), path: []const u8) ?i64 {
                const pl = t.app.placeOfFolder(path) orelse return t.app.pair_times.takenNow(path);
                const x = &t.app.places.index;
                const ph = x.photos.items[x.find(pl.place, pl.inside) orelse return null];
                // Another file by that name since the scan: not known.
                if (ph.taken == bz_library.Index.no_time or !PairTimes.unchanged(t.app.io, path, ph.size, ph.mtime)) return null;
                return ph.taken;
            }
        };
        return bz_library.pairs.onDisk(a, app.io, paths, Times{ .app = app });
    }

    /// How many of the photos `paths` take a JPEG with them.
    fn countJpegs(app: *App, paths: []const []const u8) !u32 {
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        var n: u32 = 0;
        for (try app.jpegsOf(arena.allocator(), paths)) |j| n += @intFromBool(j != null);
        return n;
    }

    /// Hands the photos `paths` to the file lane, once the ratings asked are in their sidecars;
    /// the tabs showing any of them close first (but for a copy).
    fn startFiling(app: *App, kind: filing.Kind, paths: []const []const u8, folder: ?[]const u8) !void {
        if (app.filingBusy()) return app.say_notice(.filing_busy);
        if (kind != .copy) try app.closeTabsOf(paths);
        var home_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const trash = app.trashes(&home_buf);
        const now = std.Io.Timestamp.now(app.io, .real).toSeconds();
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const jpegs = try app.jpegsOf(arena.allocator(), paths);
        var given = try filing.Task.init(app.gpa, app.io, kind, paths, jpegs, folder, trash, filing.localDate(now));
        given.shared.wake = app.window;
        if (app.ratingsPending()) app.filing_next = given else app.filing.give(given);
    }

    /// The folder dialog's answer for the copy or move waiting.
    fn folderChosen(app: *App, folder: []const u8) !void {
        if (app.browse_dialog) {
            app.browse_dialog = false;
            return app.libraryTo(folder);
        }
        if (app.log_dialog) {
            app.log_dialog = false;
            return app.saveLog(folder);
        }
        if (app.place_dialog) {
            app.place_dialog = false;
            if (app.place_add) |x| app.gpa.free(x);
            app.place_add = try app.gpa.dupe(u8, folder);
            return;
        }
        const waiting = app.file_waiting orelse return;
        app.file_waiting = null;
        defer freePaths(app.gpa, waiting.paths);
        try app.startFiling(waiting.kind, waiting.paths, folder);
    }

    fn dropWaiting(app: *App) void {
        if (app.file_waiting) |x| freePaths(app.gpa, x.paths);
        app.file_waiting = null;
        app.place_dialog = false;
        app.browse_dialog = false;
        app.log_dialog = false;
    }

    fn dropDropped(app: *App) void {
        if (app.dropped_files) |x| {
            freePaths(app.gpa, x.paths);
            app.gpa.free(x.folder);
        }
        app.dropped_files = null;
    }

    fn dropTrashing(app: *App) void {
        if (app.trashing) |x| app.gpa.free(x.path);
        app.trashing = null;
    }

    fn dropDeleting(app: *App) void {
        if (app.deleting) |x| freePaths(app.gpa, x);
        app.deleting = null;
    }

    /// The desktop's dialog, asked for a folder to add as a place.
    fn startPlaceDialog(app: *App) void {
        app.place_dialog = true;
        app.startFolderDialogFor(.place);
    }

    /// The desktop's dialog, asked for a folder to show in the Library.
    fn startBrowseDialog(app: *App) void {
        app.browse_dialog = true;
        app.startFolderDialogFor(.browse);
    }

    /// The desktop's dialog, asked where to save a copy of the log.
    fn startLogDialog(app: *App) void {
        if (logging.current() == null) {
            app.shell.log_said = .none;
            return;
        }
        // Another dialog is open already: that one's answer first.
        if (app.dialog != null) return;
        app.log_dialog = true;
        app.startFolderDialogFor(.log);
        if (app.dialog == null) app.shell.log_said = .no_dialog;
    }

    /// The copy of the log saved in `folder`, and what is said of it under its row.
    fn saveLog(app: *App, folder: []const u8) !void {
        const sh = &app.shell;
        const l = logging.current() orelse {
            sh.log_said = .none;
            return;
        };
        const name = log_copy.save(app.gpa, app.io, l.dir, folder, app.env.home, app.env.user, if (sh.sheet == .report) app.report.typed() else "", std.Io.Clock.real.now(app.io).toMilliseconds(), &sh.log_copy) catch |err| {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            std.log.warn("{s}: the log's copy not saved ({t})", .{ folder, err });
            sh.log_said = .failed;
            return;
        };
        sh.log_copy_len = name.len;
        sh.log_said = .saved;
    }

    /// The log shown chosen in the desktop's file manager.
    fn showLog(app: *App, ui: *Ui) !void {
        const dir = app.env.state_dir orelse {
            app.shell.log_said = .none;
            return;
        };
        if (logging.current() == null) {
            app.shell.log_said = .none;
            return;
        }
        if (!try app.shownInFileManager(ui, &.{try std.fs.path.join(ui.arena(), &.{ dir, logging.file_name })})) app.shell.log_said = .no_file_manager;
    }

    /// The desktop's dialog, asked for a folder to copy (or move) the photos waiting to.
    fn startFolderDialog(app: *App, copy: bool) void {
        app.startFolderDialogFor(if (copy) .copy else .move);
    }

    fn startFolderDialogFor(app: *App, purpose: enum { copy, move, place, browse, log }) void {
        if (app.dialog != null) {
            app.dropWaiting();
            return app.say_notice(.open_busy);
        }
        const socket = dbus.address.session(app.env.dbus_session_bus_address, app.env.xdg_runtime_dir) catch {
            app.dropWaiting();
            return app.say_notice(.library_no_dialog);
        };
        app.dialog_for = .folder;
        app.dialog = dbus.Dialog.start(app.gpa, socket, .{
            .title = app.say(switch (purpose) {
                .place => .sources_place_add,
                .browse => .library_open_folder,
                .copy => .folder_copy_title,
                .move => .folder_move_title,
                .log => .settings_log_save,
            }),
            .accept_label = app.say(switch (purpose) {
                .place => .places_add_this,
                .browse => .library_open_folder_accept,
                .copy => .folder_copy_accept,
                .move => .folder_move_accept,
                .log => .settings_log_save_accept,
            }),
            .directory = true,
            .folder = if (purpose == .log) app.env.home orelse app.library.folder else app.library.folder,
        }, app.window) catch |err| {
            std.log.warn("folder dialog: {t}", .{err});
            app.dropWaiting();
            return app.say_notice(.library_no_dialog);
        };
    }

    /// The file lane gave a task back: what was done told, the folder listed again.
    fn filed(app: *App, t: *const filing.Task) !void {
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const text = try filing.reportText(arena.allocator(), app.language(), t.kind, t.report(), if (t.folder) |f| std.fs.path.basename(f) else "");
        app.setNotice("{s}", .{text});
        try app.library.relist(null);
        try app.refreshListing();
    }

    /// Closes the tabs showing (or opening) any of the photos `paths`.
    fn closeTabsOf(app: *App, paths: []const []const u8) !void {
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        // Tabs keep their photos' real paths.
        var real: std.StringHashMapUnmanaged(void) = .empty;
        for (paths) |p| try real.put(a, std.Io.Dir.cwd().realPathFileAlloc(app.io, p, a) catch p, {});
        var keys: std.ArrayList(u64) = .empty;
        for (app.photos.keys(), app.photos.values()) |k, p| if (real.contains(p.path)) try keys.append(a, k);
        for (app.pending.items) |p| if (real.contains(p.path)) try keys.append(a, p.key);
        if (app.opening.current()) |t| if (real.contains(t.path)) try keys.append(a, t.key);
        for (keys.items) |k| {
            _ = app.shell.tabs.close(k);
            try app.letTabGo(k);
        }
    }

    /// Closes the tabs of every photo in the folder `folder` (absolute) and below.
    fn closeTabsIn(app: *App, folder: []const u8) !void {
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const real = std.Io.Dir.cwd().realPathFileAlloc(app.io, folder, a) catch folder;
        const within = bz_library.Index.within;
        var paths: std.ArrayList([]const u8) = .empty;
        for (app.photos.values()) |p| if (within(real, p.path) != null) try paths.append(a, try a.dupe(u8, p.path));
        for (app.pending.items) |p| if (within(real, p.path) != null) try paths.append(a, try a.dupe(u8, p.path));
        if (app.opening.current()) |t| if (within(real, t.path) != null) try paths.append(a, try a.dupe(u8, t.path));
        try app.closeTabsOf(paths.items);
    }

    /// Whether a photo in `folder` is being exported, or waits to be.
    fn exportsIn(app: *App, folder: []const u8) !bool {
        const xq = app.export_queue;
        const within = bz_library.Index.within;
        // The darkroom's exports are by the real path, the Library's by the one it is reached by.
        const real = std.Io.Dir.cwd().realPathFileAlloc(app.io, folder, app.gpa) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => null,
        };
        defer if (real) |r| app.gpa.free(r);
        for ([_][]const u8{ folder, real orelse folder }) |f| {
            if (xq.running()) |r| if (within(f, r) != null) return true;
            for (xq.queue.batches.items) |*b| for (b.left()) |p| if (within(f, p) != null) return true;
        }
        return false;
    }

    /// The sheet naming a folder to make in `parent`.
    fn startNewFolder(app: *App, parent: []const u8) !void {
        const folder = try app.gpa.dupe(u8, parent);
        errdefer app.gpa.free(folder);
        const old = try app.gpa.dupe(u8, "");
        if (app.renaming) |*r| r.deinit(app.gpa);
        app.renaming = .{ .folder = folder, .old = old, .what = .new_folder };
    }

    /// Ctrl+Shift+N: a folder made in the one the grid shows.
    fn newFolderHere(app: *App) !void {
        const lib = &app.library;
        if (lib.byPath() or lib.offline or lib.folder.len == 0) return app.say_notice(.folder_where);
        try app.startNewFolder(lib.folder);
    }

    /// The rename sheet for the folder `path`.
    fn startFolderRename(app: *App, path: []const u8) !void {
        const folder = try app.gpa.dupe(u8, std.fs.path.dirname(path) orelse return);
        errdefer app.gpa.free(folder);
        const old = try app.gpa.dupe(u8, std.fs.path.basename(path));
        if (app.renaming) |*r| r.deinit(app.gpa);
        app.renaming = .{ .folder = folder, .old = old, .what = .folder };
        app.renaming.?.edit.set(old);
    }

    /// The folder `path` to the trash: at once when nothing is in it, else a sheet says what is.
    fn askTrashFolder(app: *App, path: []const u8) !void {
        for (0..app.places.index.places.items.len) |i| if (bz_library.Index.within(path, app.placeRoot(@intCast(i))) != null) return app.say_notice(.folder_pinned);
        const inside = try lib_files.countInside(app.gpa, app.io, path, 20_000);
        app.dropTrashing();
        app.trashing = .{ .path = try app.gpa.dupe(u8, path), .inside = inside };
        if (inside.empty()) app.file_ask = .folder_trash;
    }

    fn trashFolderNow(app: *App) !void {
        const x = app.trashing orelse return;
        app.trashing = null;
        defer app.gpa.free(x.path);
        if (app.ratingsPending() or app.filingBusy()) return app.say_notice(.filing_busy);
        if (try app.exportsIn(x.path)) return app.say_notice(.folder_exporting);
        try app.closeTabsIn(x.path);
        var home_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const now = std.Io.Timestamp.now(app.io, .real).toSeconds();
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const name = std.fs.path.basename(x.path);
        const l = app.language();
        const said = if (lib_files.folderToTrash(app.gpa, app.io, app.trashes(&home_buf), x.path, filing.localDate(now)))
            bz_ui.strings.format(arena.allocator(), l, .folder_trashed, &.{name})
        else |err| failed: {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            std.log.warn("{s}: folder not trashed ({t})", .{ x.path, err });
            break :failed bz_ui.strings.format(arena.allocator(), l, .folder_trash_failed, &.{ name, filing.why(l, err) });
        };
        app.setNotice("{s}", .{said catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.BadTemplate => unreachable,
        }});
        const parent = std.fs.path.dirname(x.path) orelse "/";
        try app.folderChanged(parent);
        // Shown, or one inside it: the folder it was in.
        if (!app.library.byPath() and bz_library.Index.within(x.path, app.library.folder) != null and !isFolder(app.io, app.library.folder)) return app.libraryTo(parent);
        try app.library.relist(null);
        try app.refreshListing();
    }

    /// Something in the folder `folder` was made, renamed or taken away: its place read again.
    fn folderChanged(app: *App, folder: []const u8) !void {
        if (app.placeOfFolder(folder)) |pl| try app.places.rescan(pl.place);
    }

    /// The trashes to use: the home's, else each disk's own. `buf` holds the home's path.
    fn trashes(app: *const App, buf: []u8) lib_files.Trash {
        // Without a data folder, only the disks' own trashes.
        return .{
            .home = if (app.env.data_dir) |d| (if (std.fs.path.dirname(d)) |share| std.fmt.bufPrint(buf, "{s}/Trash", .{share}) catch "" else "") else "",
            .uid = std.os.linux.getuid(),
        };
    }

    /// F2: the rename sheet, for the one photo picked, or the folder chosen.
    fn startRename(app: *App) !void {
        const lib = &app.library;
        const n = lib.pickedCount();
        const i = lib.selected orelse return;
        if (try app.chosenFolder(app.gpa)) |path| {
            defer app.gpa.free(path);
            return app.startFolderRename(path);
        }
        if (n.photos != 1 or n.folders != 0 or !lib.isPicked(i) or lib.entries.items[i].folder or lib.offline) return app.say_notice(.file_only_one);
        const path = try lib.pathOf(app.gpa, i);
        defer if (!lib.byPath()) app.gpa.free(path);
        const name = std.fs.path.basename(path);
        const folder = try app.gpa.dupe(u8, std.fs.path.dirname(path) orelse "/");
        errdefer app.gpa.free(folder);
        const old = try app.gpa.dupe(u8, name);
        errdefer app.gpa.free(old);
        if (app.renaming) |*r| r.deinit(app.gpa);
        app.renaming = .{ .folder = folder, .old = old };
        const ext = std.fs.path.extension(name);
        app.renaming.?.edit.set(name[0 .. name.len - ext.len]);
    }

    /// The rename sheet's name taken: the photo and its sidecar renamed (its tab closed
    /// first), or the sheet says why not.
    fn renameNow(app: *App) !void {
        const r = if (app.renaming) |*x| x else return;
        r.problem = null;
        // Ratings being written, or files moved: the name changes once they are done.
        if (app.ratingsPending() or app.filingBusy()) {
            r.problem = .filing_busy;
            return;
        }
        if (r.what != .photo) return app.nameFolderNow(r);
        var buf: [lib_files.max_name]u8 = undefined;
        const new = lib_files.renamed(&buf, r.old, r.edit.slice()) orelse {
            r.problem = .rename_invalid;
            return;
        };
        if (!std.mem.eql(u8, new, r.old)) {
            const old_path = try std.fs.path.join(app.gpa, &.{ r.folder, r.old });
            defer app.gpa.free(old_path);
            const new_path = try std.fs.path.join(app.gpa, &.{ r.folder, new });
            defer app.gpa.free(new_path);
            if (std.Io.Dir.cwd().statFile(app.io, new_path, .{ .follow_symlinks = false })) |_| {
                r.problem = .rename_taken;
                return;
            } else |_| {}
            try app.closeTabsOf(&.{old_path});
            var arena: std.heap.ArenaAllocator = .init(app.gpa);
            defer arena.deinit();
            const jpeg = (try app.jpegsOf(arena.allocator(), &.{old_path}))[0];
            (if (jpeg) |j| lib_files.renamePair(app.io, r.folder, r.old, new, j) else lib_files.rename(app.io, r.folder, r.old, new)) catch |err| {
                r.problem = if (err == error.PathAlreadyExists) .rename_taken else .rename_failed;
                r.failure = err;
                return;
            };
            if (!app.library.timeline and std.mem.eql(u8, app.library.folder, r.folder)) {
                try app.library.relist(new);
                app.grid_reveal = true;
            }
        }
        r.deinit(app.gpa);
        app.renaming = null;
    }

    /// The sheet's name taken for a folder: made, or renamed with all that is in it.
    fn nameFolderNow(app: *App, r: *Renaming) !void {
        const new = std.mem.trim(u8, r.edit.slice(), " ");
        if (!lib_files.validName(new)) {
            r.problem = .folder_invalid;
            return;
        }
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const name = try a.dupe(u8, new);
        const to = try std.fs.path.join(a, &.{ r.folder, name });
        if (r.what == .new_folder) {
            lib_files.makeFolder(app.io, r.folder, name) catch |err| {
                r.problem = if (err == error.PathAlreadyExists) .folder_taken else .folder_make_failed;
                r.failure = err;
                return;
            };
        } else if (!std.mem.eql(u8, name, r.old)) {
            const from = try std.fs.path.join(a, &.{ r.folder, r.old });
            if (try app.exportsIn(from)) {
                r.problem = .folder_exporting;
                return;
            }
            try app.closeTabsIn(from);
            // What the tree had open of it, by where its place was.
            const was = app.placeOfFolder(from);
            const was_root = if (was) |x| try a.dupe(u8, app.places.index.places.items[x.place].root) else "";
            const was_inside = if (was) |x| try a.dupe(u8, x.inside) else "";
            lib_files.renameFolder(app.io, r.folder, r.old, name) catch |err| {
                r.problem = if (err == error.PathAlreadyExists) .folder_taken else .rename_failed;
                r.failure = err;
                return;
            };
            try app.places.folderRenamed(from, to);
            if (was) |x| if (app.placeOfFolder(to)) |now| {
                try app.sources.folderRenamed(was_root, was_inside, app.places.index.places.items[x.place].root, now.inside);
            };
            // Shown, or one inside it: the same folder by its new name.
            if (!app.library.byPath()) if (bz_library.Index.within(from, app.library.folder)) |rest| {
                try app.libraryTo(if (rest.len == 0) to else try std.fs.path.join(a, &.{ to, rest }));
            };
        }
        try app.folderChanged(r.folder);
        if (app.placeOfFolder(to)) |pl| try app.sources.reveal(&app.places.index, pl.place, pl.inside);
        if (!app.library.byPath() and std.mem.eql(u8, app.library.folder, r.folder)) {
            try app.library.relist(name);
            try app.refreshListing();
            app.grid_reveal = true;
        }
        r.deinit(app.gpa);
        app.renaming = null;
    }

    /// The folder chosen in the grid, alone (absolute, in `a`); null when it is a photo, or
    /// more are picked.
    fn chosenFolder(app: *const App, a: Allocator) !?[]const u8 {
        const lib = &app.library;
        const n = lib.pickedCount();
        const i = lib.selected orelse return null;
        if (lib.byPath() or lib.offline or i >= lib.entries.items.len or !lib.entries.items[i].folder) return null;
        if (n.photos != 0 or n.folders > 1) return null;
        return try std.fs.path.join(a, &.{ lib.folder, lib.entries.items[i].name });
    }

    /// Shift+Delete: the sheet that asks before the photos picked are deleted for good.
    fn askDelete(app: *App) !void {
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const paths = try app.library.pickedFrames(arena.allocator());
        if (paths.len == 0) return app.say_notice(.filing_none);
        app.dropDeleting();
        app.deleting = try dupePaths(app.gpa, paths);
        app.deleting_jpegs = try app.countJpegs(paths);
        app.deleting_focus = true;
    }

    /// The photos `paths` shown chosen in the desktop's file manager.
    fn showInFileManager(app: *App, ui: *Ui, paths: []const []const u8) !void {
        if (!try app.shownInFileManager(ui, paths)) app.say_notice(.file_shown_none);
    }

    /// Asks the file manager to show `paths`; false: none did.
    fn shownInFileManager(app: *App, ui: *Ui, paths: []const []const u8) !bool {
        const a = ui.arena();
        const uris = try a.alloc([]const u8, paths.len);
        for (uris, paths) |*u, p| {
            var out: std.Io.Writer.Allocating = .init(a);
            out.writer.writeAll("file://") catch return error.OutOfMemory;
            lib_files.percentEncode(&out.writer, p) catch return error.OutOfMemory;
            u.* = out.written();
        }
        const socket = dbus.address.session(app.env.dbus_session_bus_address, app.env.xdg_runtime_dir) catch return false;
        const shown = dbus.file_manager.showItems(app.gpa, socket, uris) catch |err| {
            std.log.warn("file manager: {t}", .{err});
            return false;
        };
        return shown != .none;
    }

    /// The paths of `paths`, a line each, to the clipboard.
    fn copyPaths(app: *App, ui: *Ui, paths: []const []const u8) !void {
        const text = try std.mem.join(ui.arena(), "\n", paths);
        const p = app.window orelse return app.say_notice(.file_no_clipboard);
        p.setClipboard(text) catch return app.say_notice(.file_no_clipboard);
        app.say_notice(.file_path_copied);
    }

    /// A rating key over photos `paths` (absolute): each shown rated at once, its sidecar
    /// written on the rating lane.
    fn rate(app: *App, asked: []const []const u8, key: rating.Key) !void {
        if (asked.len == 0) return;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const paths = try Library.readable(arena.allocator(), asked);
        if (paths.len == 0) return app.say_notice(.unread_not_done);
        try app.rating_queue.ensureUnusedCapacity(app.gpa, paths.len);
        // X over several photos rejects them all unless all were rejected.
        const was: Rating = if (app.allRejected(paths)) .rejected else .none;
        // One open in a tab is written here, not beside an edit; after those already asked.
        const pending = app.ratingsPending();
        for (paths) |path| {
            if (app.leaving(path)) {
                app.say_notice(.filing_busy);
                continue;
            }
            const entry = app.thumbnails.entries.get(path);
            const r = rating.apply(key, was);
            if (entry) |e| e.wanted = r;
            try app.markSaid(path, r, null);
            const item: rating.Item = .{ .path = try app.gpa.dupe(u8, path), .rating = r };
            try app.sendSaid(item, pending);
        }
    }

    /// `item` (taken) on its way to its sidecar, room for it already in the queue: at once when
    /// its photo is in a tab and none is `pending`, else on the lane.
    fn sendSaid(app: *App, item: rating.Item, pending: bool) !void {
        if (pending or !app.hasTab(item.path)) return app.rating_queue.appendAssumeCapacity(item);
        const one = app.gpa.alloc(rating.Item, 1) catch |err| {
            rating.freeItem(app.gpa, item);
            return err;
        };
        one[0] = item;
        var t: rating.Task = .{ .gpa = app.gpa, .io = app.io, .items = one };
        defer t.deinit();
        t.run();
        app.rated(&t);
    }

    /// The tags of the photo `path` as they are shown: its sidecar's as last read, or as the
    /// index has them, with the changes still to write.
    fn tagsOf(app: *App, a: std.mem.Allocator, path: []const u8) ![]const u8 {
        const writing = if (app.rating.current()) |t| t.items else &.{};
        const now = try rating.tagsAfter(a, try app.tagsRead(a, path), path, writing);
        return rating.tagsAfter(a, now, path, app.rating_queue.items);
    }

    fn tagsRead(app: *const App, a: std.mem.Allocator, path: []const u8) ![]const u8 {
        if (app.thumbnails.entries.get(path)) |e| if (e.looked and !e.offline) return e.tags;
        const n = try app.indexOf(a, path) orelse return "";
        const x = &app.places.index;
        return x.string(x.photos.items[n].tags);
    }

    /// Every tag the index knows, none twice, spelled as first met; made again when the index
    /// changed.
    fn knownTags(app: *App) ![]const []const u8 {
        const x = &app.places.index;
        if (app.known_of == x.generation +% 1) return app.known_tags.items;
        app.known_tags.clearRetainingCapacity();
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        // Many photos share one text of tags: each looked at once.
        var sets: std.AutoHashMapUnmanaged(u32, void) = .empty;
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (x.photos.items) |p| {
            if (p.tags == 0 or (try sets.getOrPut(a, p.tags)).found_existing) continue;
            var it = core.tags.iterate(x.string(p.tags));
            while (it.next()) |tag| {
                if ((try seen.getOrPut(a, try core.tags.fold(a, tag))).found_existing) continue;
                try app.known_tags.append(app.gpa, tag);
            }
        }
        app.known_of = x.generation +% 1;
        return app.known_tags.items;
    }

    /// The tags' box opened over `asked` (absolute paths).
    fn openTags(app: *App, a: std.mem.Allocator, asked: []const []const u8) !void {
        const paths = try Library.readable(a, asked);
        if (paths.len == 0) return if (asked.len > 0) app.say_notice(.unread_not_done);
        var had: []const u8 = "";
        // Too many together: the first ones, the rest in their place among the others.
        for (paths) |p| had = core.tags.change(a, had, try app.tagsOf(a, p), "") catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.TooManyTags => break,
        };
        try app.tagging.open(app.gpa, paths, had);
    }

    /// The tags of `c` given to the photos `paths` (absolute) and taken from them: shown at
    /// once, their sidecars written on the ratings' lane.
    fn retag(app: *App, paths: []const []const u8, c: tagging.Change) !void {
        try app.rating_queue.ensureUnusedCapacity(app.gpa, paths.len);
        const pending = app.ratingsPending();
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        for (paths) |path| {
            if (app.leaving(path)) {
                app.say_notice(.filing_busy);
                continue;
            }
            const was = try app.tagsOf(a, path);
            const now = core.tags.change(a, was, c.add, c.remove) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.TooManyTags => {
                    const l = app.language();
                    app.setNotice("{s}", .{try bz_ui.strings.format(a, l, .tags_failed, &.{app.say(.why_too_many_tags)})});
                    continue;
                },
            };
            if (std.mem.eql(u8, was, now)) continue;
            if (app.thumbnails.entries.get(path)) |e| {
                const kept = try app.gpa.dupe(u8, now);
                app.gpa.free(e.tags);
                e.tags = kept;
            }
            try app.markSaid(path, null, now);
            const item: rating.Item = blk: {
                const p = try app.gpa.dupe(u8, path);
                errdefer app.gpa.free(p);
                const add = try app.gpa.dupe(u8, c.add);
                errdefer app.gpa.free(add);
                break :blk .{ .path = p, .add = add, .remove = try app.gpa.dupe(u8, c.remove) };
            };
            try app.sendSaid(item, pending);
        }
    }

    /// The tags' box, while it is open.
    fn tagsBox(app: *App, ui: *Ui, area: Ui.Rect) !void {
        const b = if (app.tagging.box) |*x| x else return;
        const a = ui.arena();
        const of = try a.alloc([]const u8, b.paths.len);
        for (b.paths, of) |p, *set| set.* = try app.tagsOf(a, p);
        // The box may close with its last change: its paths kept.
        const paths = try a.alloc([]const u8, b.paths.len);
        for (b.paths, paths) |p, *out| out.* = try a.dupe(u8, p);
        if (try tagging.box(ui, &app.tagging, app.gpa, .{ .area = area, .known = try app.knownTags(), .of = of })) |c| {
            try app.retag(paths, c);
            ui.requestFrame();
        }
    }

    fn allRejected(app: *const App, paths: []const []const u8) bool {
        for (paths) |path| {
            const e = app.thumbnails.entries.get(path) orelse return false;
            if (e.shownRating() != .rejected) return false;
        }
        return true;
    }

    /// The rating lane gave its photos back, rated or with new tags: each read again, a failure
    /// told.
    fn rated(app: *App, t: *const rating.Task) void {
        var failed: u32 = 0;
        var why: anyerror = error.Unexpected;
        var tagged = false;
        for (t.items) |it| {
            if (it.failed) |err| {
                failed += 1;
                why = err;
                tagged = it.rating == null;
                // The index took them at once: its sidecar read again.
                app.forget(it.path);
            }
            const e = app.thumbnails.entries.get(it.path) orelse continue;
            // A later rating of it still to write keeps showing.
            const later = for (app.rating_queue.items) |q| {
                if (q.rating != null and std.mem.eql(u8, q.path, it.path)) break true;
            } else false;
            if (it.rating != null and !later) e.wanted = null;
            app.thumbnails.changed(it.path);
        }
        if (failed == 0) return;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const l = app.language();
        const reason = rating.why(l, why);
        const text = if (failed == 1)
            bz_ui.strings.format(arena.allocator(), l, if (tagged) .tags_failed else .rating_failed, &.{reason})
        else
            bz_ui.strings.format(arena.allocator(), l, if (tagged) .tags_failed_n else .rating_failed_n, &.{ std.fmt.allocPrint(arena.allocator(), "{d}", .{failed}) catch "", reason });
        app.setNotice("{s}", .{text catch return});
    }

    /// The Menu key (or Shift+F10): the menu at the chosen cell.
    fn menuAtChosen(app: *App, ui: *Ui) !void {
        const lib = &app.library;
        const i = lib.selected orelse return;
        if (i >= lib.entries.items.len) return;
        const r = ui.interaction(grid_view.cellId(app.grid_id, lib.entries.items[i].name)).rect orelse return;
        if (!lib.isPicked(i)) lib.choose(i);
        app.menu_at = .{ .x = r.x + r.w / 2, .y = r.y + r.h / 2 };
        app.menu_space = false;
        try w.openMenu(ui, app.menuId());
    }

    /// The photos waiting to be exported or being exported, by absolute path (in the frame's
    /// arena); null when none.
    fn waitingPaths(app: *App, ui: *Ui) !?*const std.StringHashMapUnmanaged(void) {
        const xq = app.export_queue;
        if (xq.idle()) return null;
        const a = ui.arena();
        const set = try a.create(std.StringHashMapUnmanaged(void));
        set.* = .empty;
        if (xq.running()) |r| try set.put(a, r, {});
        for (xq.queue.batches.items) |*b| for (b.left()) |p| try set.put(a, p, {});
        return set;
    }

    /// The photos' menu (a right click on a cell, or the Menu key), written every frame.
    fn menuId(app: *const App) Id {
        return Id.from(app.grid_id, @src(), 0);
    }

    fn photoMenu(app: *App, ui: *Ui) !void {
        var m = (try w.menu(ui, app.menuId(), .{ .anchor = .{ .point = app.menu_at }, .at = .{ .start, .start }, .offset = .{ .x = 2, .y = 2 } })) orelse return;
        defer m.end();
        const lib = &app.library;
        const n = lib.pickedCount();
        const a = ui.arena();
        const busy = app.filingBusy() or app.file_waiting != null;
        if (app.menu_space) {
            const can = !lib.byPath() and !lib.offline and lib.folder.len > 0;
            if (try m.item(.{ .str = .folder_new }, .{ .shortcut = try ui.format(.shortcut_ctrl_shift, &.{"N"}), .enabled = can, .tip = if (can) null else .{ .str = .folder_where } })) try app.newFolderHere();
            return;
        }
        if (n.photos == 0) {
            // A folder.
            const i = lib.selected orelse return;
            if (i >= lib.entries.items.len or !lib.entries.items[i].folder) return;
            const path = try std.fs.path.join(a, &.{ lib.folder, lib.entries.items[i].name });
            if (try m.item(.{ .str = .file_open_folder }, .{ .shortcut = .{ .str = .key_enter } })) app.library_go = .{ .into = i };
            if (try m.item(.{ .str = .file_show }, .{})) try app.showInFileManager(ui, &.{path});
            if (try m.item(.{ .str = .file_copy_path }, .{})) try app.copyPaths(ui, &.{path});
            try m.separator();
            const here = !lib.offline and n.folders <= 1;
            if (try m.item(.{ .str = .file_rename }, .{ .shortcut = .{ .data = "F2" }, .enabled = here })) try app.startFolderRename(path);
            if (try m.item(.{ .str = .file_trash }, .{ .shortcut = .{ .str = .key_delete }, .enabled = here })) try app.askTrashFolder(path);
            return;
        }
        const paths = try lib.pickedFrames(a);
        const readable = n.readable() > 0;
        const open_label: Ui.Label = if (paths.len > 1) try ui.format(.file_open_n, &.{try ui.print("{d}", .{paths.len})}) else .{ .str = .file_open };
        if (try m.item(open_label, .{ .shortcut = .{ .str = .key_enter } })) {
            try app.openPaths(paths);
        }
        // The chosen photo's series opened in the list, or closed.
        if (lib.selected) |i| if (i < lib.entries.items.len and lib.entries.items[i].stack.count > 1) {
            const st = lib.entries.items[i].stack;
            if (try m.item(.{ .str = if (st.open) .series_close else .series_open }, .{ .shortcut = .{ .data = "S" } })) _ = try lib.toggleSeries(i);
        };
        if (try m.item(.{ .str = .file_show }, .{})) try app.showInFileManager(ui, paths);
        if (try m.item(.{ .str = .file_copy_path }, .{})) try app.copyPaths(ui, paths);
        try m.separator();
        const exported = (try Library.developed(a, paths)).len;
        const export_label: Ui.Label = if (exported > 1) try ui.format(.export_n, &.{try ui.print("{d}", .{exported})}) else .{ .str = .menu_export };
        if (try m.item(export_label, .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"E"}), .enabled = !lib.offline and exported > 0 })) app.openLibraryExport();
        try m.separator();
        // Marks and galleries.
        const st = &app.sources;
        var all_marked = true;
        for (paths) |p| if (!st.set.isMarked(p)) {
            all_marked = false;
        };
        if (try m.item(.{ .str = if (all_marked) .gallery_unmark else .gallery_mark }, .{ .shortcut = .{ .data = "M" }, .enabled = readable })) try app.toggleMarks(paths);
        if (try m.item(.{ .str = .menu_tags }, .{ .shortcut = .{ .data = "T" }, .enabled = readable and !lib.offline })) try app.openTags(a, paths);
        const last: ?usize = if (st.last) |g| (if (g > 0 and g < st.set.list.items.len) g else null) else null;
        if (last) |g| if (try m.item(try ui.format(.gallery_add_to, &.{st.set.list.items[g].name}), .{ .shortcut = .{ .data = "B" }, .enabled = readable })) try app.addToGallery(g, paths);
        if (try m.item(.{ .str = .gallery_add_new }, .{ .shortcut = if (last == null) .{ .data = "B" } else null, .enabled = readable })) st.naming = .{ .add_picked = true };
        if (lib.gallery) |g| if (try m.item(.{ .str = if (g == 0) .gallery_unmark else .gallery_take_out }, .{ .shortcut = .{ .str = .key_delete } })) {
            if (st.set.take(app.gpa, g, paths) > 0) st.unsaved = true;
        };
        try m.separator();
        const one = n.photos == 1 and n.folders == 0 and !lib.offline;
        if (try m.item(.{ .str = .file_rename }, .{ .shortcut = .{ .data = "F2" }, .enabled = one, .tip = if (one) null else .{ .str = .file_only_one } })) try app.startRename();
        const can = !busy and !lib.offline;
        if (try m.item(.{ .str = .file_copy_to }, .{ .enabled = can })) app.file_ask = .copy;
        if (try m.item(.{ .str = .file_move_to }, .{ .enabled = can })) app.file_ask = .move;
        try m.separator();
        if (try m.item(.{ .str = .file_trash }, .{ .shortcut = if (lib.gallery == null) .{ .str = .key_delete } else null, .enabled = can })) app.file_ask = .trash;

        if (try m.item(.{ .str = .file_delete }, .{ .shortcut = try ui.format(.shortcut_shift, &.{ui.say(.key_delete)}), .enabled = can })) try app.askDelete();
    }

    /// The rename and delete sheets over the Library, when open.
    fn fileSheets(app: *App, ui: *Ui, area: Ui.Rect) !void {
        const t = &ui.theme;
        if (app.renaming) |*r| {
            var shown = true;
            const id = ui.id(@src());
            const title: Str = switch (r.what) {
                .photo => .rename_title,
                .folder => .folder_rename_title,
                .new_folder => .folder_new_title,
            };
            const note: ?Ui.Label = switch (r.what) {
                .photo => .{ .str = .rename_note },
                .folder => null,
                .new_folder => try ui.format(.folder_new_in, &.{std.fs.path.basename(r.folder)}),
            };
            if (try w.sheet(ui, id, &shown, .{ .str = title }, .{ .area = area, .width = 480, .note = note })) |sh| {
                // Escape gives up; the field left for anything else takes the focus back.
                const escape = if (ui.peekKey()) |k| k.key == .escape and k.action == .press else false;
                try ui.open(.none, .{ .width = .fill, .gap = 6, .align_y = .center });
                const fid = Id.from(id, @src(), 0);
                if (r.focus) {
                    ui.setFocus(fid);
                    r.focus = false;
                }
                const done = try w.textField(ui, fid, &r.edit, .{ .accept = fileChar });
                if (r.what == .photo) try ui.text(.none, .{ .data = std.fs.path.extension(r.old) }, .{ .size = t.text_size, .color = t.text_dim });
                ui.close();
                if (r.problem) |pr| {
                    const label: Ui.Label = if (pr == .rename_failed or pr == .folder_make_failed) try ui.format(pr, &.{filing.why(app.language(), r.failure)}) else .{ .str = pr };
                    try ui.text(.none, label, .{ .size = t.text_size, .color = t.text });
                }
                try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
                try ui.leaf(.none, .{ .width = .fill });
                const cancel = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .rename_cancel }, .{});
                const go = try w.button(ui, Id.from(id, @src(), 0), .{ .str = if (r.what == .new_folder) .folder_new_do else .rename_do }, .{ .kind = .primary });
                ui.close();
                sh.end();
                if (go or (done orelse false)) {
                    app.file_ask = .rename;
                    r.focus = true;
                } else if (cancel or escape) {
                    shown = false;
                } else if (done != null) r.focus = true;
            }
            if (!shown) {
                r.deinit(app.gpa);
                app.renaming = null;
            }
        }
        if (app.trashing) |*x| if (app.file_ask != .folder_trash) {
            var shown = true;
            const id = ui.id(@src());
            if (try w.sheet(ui, id, &shown, .{ .str = .folder_trash_title }, .{ .area = area, .width = 480 })) |sh| {
                const what = try app.insideText(ui, x.inside);
                try w.paragraph(ui, Id.from(id, @src(), 0), try ui.format(.folder_trash_ask, &.{ std.fs.path.basename(x.path), what }), .{ .size = t.text_size, .color = t.text }, .{});
                try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
                try ui.leaf(.none, .{ .width = .fill });
                const cid = Id.from(id, @src(), 0);
                // Enter keeps the folder: Cancel has the focus first.
                if (x.focus) {
                    ui.setFocus(cid);
                    x.focus = false;
                }
                const cancel = try w.button(ui, cid, .{ .str = .delete_cancel }, .{});
                const go = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .file_trash }, .{ .kind = .primary });
                ui.close();
                sh.end();
                if (go) app.file_ask = .folder_trash else if (cancel) shown = false;
            }
            if (!shown) app.dropTrashing();
        };
        if (app.deleting) |paths| if (app.file_ask != .delete) {
            var shown = true;
            const id = ui.id(@src());
            if (try w.sheet(ui, id, &shown, .{ .str = .delete_title }, .{ .area = area, .width = 480 })) |sh| {
                const what = if (paths.len == 1) std.fs.path.basename(paths[0]) else try filing.photos(ui.arena(), app.language(), @intCast(paths.len));
                try w.paragraph(ui, Id.from(id, @src(), 0), try ui.format(if (paths.len == 1) .delete_one else .delete_many, &.{what}), .{ .size = t.text_size, .color = t.text }, .{});
                if (app.deleting_jpegs > 0) {
                    const with: Ui.Label = if (app.deleting_jpegs == 1) .{ .str = .delete_jpeg } else try ui.format(.delete_jpegs, &.{try ui.print("{d}", .{app.deleting_jpegs})});
                    try w.paragraph(ui, Id.from(id, @src(), 0), with, .{ .size = t.text_size, .color = t.text }, .{});
                }
                try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
                try ui.leaf(.none, .{ .width = .fill });
                const cid = Id.from(id, @src(), 0);
                // Enter keeps the photos: Cancel has the focus first.
                if (app.deleting_focus) {
                    ui.setFocus(cid);
                    app.deleting_focus = false;
                }
                const cancel = try w.button(ui, cid, .{ .str = .delete_cancel }, .{});
                const go = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .delete_do }, .{ .kind = .primary });
                ui.close();
                sh.end();
                if (go) app.file_ask = .delete else if (cancel) shown = false;
            }
            if (!shown) app.dropDeleting();
        };
    }

    /// What a folder holds, in words: "12 photos, 3 other files, 2 folders".
    fn insideText(app: *App, ui: *Ui, n: lib_files.Inside) ![]const u8 {
        const a = ui.arena();
        var parts: std.ArrayList([]const u8) = .empty;
        if (n.photos > 0) try parts.append(a, try filing.photos(a, app.language(), n.photos));
        if (n.others == 1) try parts.append(a, ui.say(.folder_other_file)) else if (n.others > 1) try parts.append(a, try ui.resolve(try ui.format(.folder_other_files, &.{try ui.print("{d}", .{n.others})})));
        if (n.folders == 1) try parts.append(a, ui.say(.library_one_folder)) else if (n.folders > 1) try parts.append(a, try ui.resolve(try ui.format(.library_folders, &.{try ui.print("{d}", .{n.folders})})));
        if (n.more) try parts.append(a, ui.say(.folder_more));
        return std.mem.join(a, ", ", parts.items);
    }

    /// Under the grid while the file lane works: how far, and a button to stop.
    fn filingLine(app: *App, ui: *Ui) !void {
        const running = app.filing.current() orelse return;
        const t = &ui.theme;
        const done = running.progress();
        const of: u32 = @intCast(running.paths.len);
        const s: Str = switch (running.kind) {
            .copy => .filing_copying,
            .move => .filing_moving,
            .trash => .filing_trashing,
            .delete => .filing_deleting,
        };
        try ui.text(.none, try ui.format(s, &.{ try ui.print("{d}", .{@min(done + 1, of)}), try ui.print("{d}", .{of}) }), .{ .size = t.text_size, .color = t.text });
        const share: f32 = if (of > 0) @as(f32, @floatFromInt(done)) / @as(f32, @floatFromInt(of)) else 0;
        try ui.leaf(.none, .{ .width = .px(80), .height = .px(4), .paint = try ui.paintWith(ProgressPaint, .{ .share = share, .back = t.control, .fill = t.accent }, paintProgress) });
        const sid = ui.id(@src());
        if (try w.button(ui, sid, .{ .str = .filing_stop }, .{ .kind = .ghost })) running.stopSoon();
        try w.tooltip(ui, sid, .{ .str = .filing_stop_tip });
    }

    /// The Library's keys when nothing else took them: the arrows, Home, End, Page Up and Page
    /// Down choose (with Shift a range, with Ctrl the keys move alone and Ctrl+Space picks);
    /// Ctrl+A picks all, Esc none; Space shows the chosen photo large (the photos picked
    /// compared, two or more) and back; Enter opens it (or goes into the folder), or every photo
    /// picked; Backspace goes up; Ctrl+= and Ctrl+- size the thumbnails; 1 to 5 rate the photos
    /// picked, 0 takes the rating away, X rejects, T opens their tags. Viewing: ← and → the photo before and after
    /// (comparing, Tab too: the next one compared), Home and End the first and last, Esc back,
    /// I its Info, Z 1:1, Delete out of the compare, the rating keys and M on the photo shown.
    fn libraryKeys(app: *App, ui: *Ui) !void {
        if (app.covered() or app.quit_ask != null or ui.popups > 0 or ui.typing()) return;
        const k = ui.peekKey() orelse return;
        if (k.action == .release or k.mods.alt or k.mods.super) return;
        const lib = &app.library;
        const press = k.action == .press;
        if (app.viewing) {
            const many = app.compared.items.len >= 2;
            if (k.mods.ctrl) {
                if (!k.mods.shift and sizeKey(k.key) != null) ui.consumeKey();
                return;
            }
            if (k.mods.shift and k.key != .tab) return;
            switch (k.key) {
                .left, .up => if (many) app.stepCompared(false) else app.view(false),
                .right, .down => if (many) app.stepCompared(true) else app.view(true),
                .tab => if (many) {
                    if (press) app.stepCompared(!k.mods.shift);
                } else return,
                .home, .end => if (!many) if (Viewer.end(lib, k.key == .end)) |i| {
                    lib.choose(i);
                },
                .space => if (press) app.stopViewing(),
                // The Info column first, then the photo.
                .escape => if (press) {
                    if (app.viewer.info) app.viewer.info = false else app.stopViewing();
                },
                .enter, .keypad_enter => if (press) if (app.viewerFocus()) |at| {
                    const path = try lib.pathOf(ui.arena(), at);
                    // Opened already: nothing to develop in it.
                    if (!Library.isPicture(path)) try app.queueOpen(path) else if (!many) app.stopViewing();
                },
                .m => if (press) if (app.viewerFocus()) |at| try app.toggleMarks(&.{try lib.pathOf(ui.arena(), at)}),
                .t => if (press and !lib.offline) if (app.viewerFocus()) |at| try app.openTags(ui.arena(), &.{try lib.pathOf(ui.arena(), at)}),
                .i => if (press) {
                    app.viewer.info = !app.viewer.info;
                },
                .z => if (press) {
                    app.viewer.zoom.on = !app.viewer.zoom.on;
                },
                // Comparing, Delete only takes the photo out of the compare.
                .delete => if (many and press) app.dropCompared() else if (!many) return,
                else => {
                    const rk = rating.ofKey(k.key) orelse return;
                    if (press and !lib.offline) if (app.viewerFocus()) |at| try app.rate(&.{try lib.pathOf(ui.arena(), at)}, rk);
                },
            }
            ui.consumeKey();
            ui.requestFrame();
            return;
        }
        if (k.mods.ctrl and !k.mods.shift) if (sizeKey(k.key)) |grow| {
            ui.consumeKey();
            app.shell.thumb_size = std.math.clamp(app.shell.thumb_size + grow * 24, bz_ui.shell.thumb_min, bz_ui.shell.thumb_max);
            app.grid_reveal = true;
            ui.requestFrame();
            return;
        };
        const c: grid_view.Cell = .{ .box = app.shell.thumb_size, .names = app.shell.library_names };
        const shape = try grid_view.layout(ui, app.grid_id, lib, app.thumbnails, c, app.shell.library_view);
        if (shape.layout.moved(lib.selected, k.key, shape.page)) |to| {
            if (k.mods.shift) lib.extend(to, k.mods.ctrl) else if (k.mods.ctrl) lib.moveTo(to) else lib.choose(to);
            app.grid_reveal = true;
            ui.setFocus(grid_view.cellId(app.grid_id, lib.entries.items[to].name));
        } else if (k.mods.ctrl) switch (k.key) {
            .a => if (press and !k.mods.shift) lib.pickAll(),
            .n => if (press and k.mods.shift) try app.newFolderHere(),
            .f => if (press and !k.mods.shift and app.filters.available) {
                app.filters.focus_search = true;
            },
            .space => if (press and !k.mods.shift) if (lib.selected) |i| lib.toggle(i),
            else => return,
        } else if (k.mods.shift) switch (k.key) {
            .delete => if (press and !lib.offline) {
                // A folder only ever goes to the trash.
                if (try app.chosenFolder(ui.arena())) |path| try app.askTrashFolder(path) else try app.askDelete();
            },
            .f10 => if (press) try app.menuAtChosen(ui),
            else => return,
        } else switch (k.key) {
            .f2 => if (press) try app.startRename(),
            // In a gallery, Delete takes the photos out of it; their files stay.
            .delete => if (press) {
                if (lib.gallery) |g| {
                    if (app.sources.set.take(app.gpa, g, try lib.pickedFrames(ui.arena())) > 0) app.sources.unsaved = true;
                } else if (try app.chosenFolder(ui.arena())) |path| {
                    try app.askTrashFolder(path);
                } else if (!lib.offline) app.file_ask = .trash;
            },
            .m => if (press) try app.toggleMarks(try lib.pickedFrames(ui.arena())),
            .t => if (press and !lib.offline) try app.openTags(ui.arena(), try lib.pickedFrames(ui.arena())),
            .b => if (press) try app.addToLast(try lib.pickedFrames(ui.arena())),
            .menu => if (press) try app.menuAtChosen(ui),
            .space => if (press) try app.startViewing(),
            .escape => if (press and app.photo_drag.on()) {
                app.photo_drag.off = true;
            } else if (press and lib.picked.count() > 0) lib.clearPicks() else return,
            .s => if (press) if (lib.selected) |i| {
                if (!try lib.toggleSeries(i)) return;
            },
            .enter, .keypad_enter => if (press) try app.openPicked(ui),
            .backspace => if (press and lib.parent() != null) {
                app.library_go = .up;
            },
            else => {
                const rk = rating.ofKey(k.key) orelse return;
                if (press and !lib.offline) try app.rate(try lib.pickedPhotos(ui.arena()), rk);
            },
        }
        ui.consumeKey();
        ui.requestFrame();
    }

    /// Enter in the Library: every photo picked opened in tabs when more than one entry is
    /// picked, else the chosen one opened (or its folder gone into).
    fn openPicked(app: *App, ui: *Ui) !void {
        const lib = &app.library;
        const n = lib.pickedCount();
        if (n.photos + n.folders > 1) {
            return app.openPaths(try lib.pickedFrames(ui.arena()));
        }
        const i = lib.selected orelse return;
        if (i >= lib.entries.items.len) return;
        if (lib.entries.items[i].folder) app.library_go = .{ .into = i } else try app.openFrames(ui, i);
    }

    /// The photo at `i` opened in a tab, or every frame of the closed series it is the cover of.
    fn openFrames(app: *App, ui: *Ui, i: usize) !void {
        var paths: std.ArrayList([]const u8) = .empty;
        try app.library.framesOf(ui.arena(), i, &paths);
        try app.openPaths(paths.items);
    }

    /// Photos of the Library opened: the RAWs in tabs; pictures alone, which are not developed,
    /// in the viewer.
    fn openPaths(app: *App, paths: []const []const u8) !void {
        var tabs: usize = 0;
        for (paths) |p| if (!Library.isPicture(p)) {
            try app.queueOpen(p);
            tabs += 1;
        };
        if (tabs == 0 and paths.len > 0) try app.startViewing();
    }

    /// The folder's RAW photos and folders: a double click (or Enter) opens a photo or goes in.
    fn libraryList(app: *App, ui: *Ui) !void {
        const t = &ui.theme;
        const lib = &app.library;
        try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = t.workspace, .direction = .column });
        defer ui.close();
        try app.libraryHeader(ui);
        if (app.shell.library_filters) {
            if (try filterbar.bar(ui, &app.filters, .{ .io = app.io, .today = days.today(app.io) })) ui.requestFrame();
            try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
        }
        // Not while viewing: a photo rated there stays, whatever the filter.
        if (!app.viewing) try app.applyFilter();
        // Narrowed now: the thumbnails follow before the cells are drawn.
        if (app.thumbs_listed != lib.listing) {
            app.thumbs_listed = lib.listing;
            try app.listThumbnails();
        }
        const line: Ui.TextStyle = .{ .size = t.text_size, .color = t.text_dim };
        // Folders left, but no photo the filter lets through.
        const filtered_out = lib.narrowed and lib.entries.items.len == lib.folders();
        if (app.notice != null or lib.offline or lib.failure != null or lib.entries.items.len == 0 or filtered_out) {
            try ui.open(.none, .{ .width = .fill, .direction = .column, .gap = 4, .padding = .{ .left = 16, .right = 16, .bottom = 8 } });
            if (app.notice) |n| try ui.text(.none, .{ .data = n }, .{ .size = t.text_size, .color = t.text });
            if (lib.offline) try ui.text(.none, .{ .str = .library_offline }, line);
            if (lib.failure) |err| {
                try ui.text(.none, try ui.format(.library_unreadable, &.{@errorName(err)}), line);
            } else if (lib.entries.items.len == 0 or filtered_out) {
                const why: Str = if (lib.narrowed) .library_filtered_empty else if (lib.gallery) |g| (if (g == 0) .marked_empty else .gallery_empty) else if (lib.timeline) .timeline_empty else .library_empty;
                try w.paragraph(ui, ui.id(@src()), .{ .str = why }, line, .{});
            }
            ui.close();
        }

        const backdrop = app.shell.backdrop.color(t.workspace);
        try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = backdrop, .direction = .column, .padding = .{ .left = 16, .right = 6, .top = 8 } });
        app.grid_id = ui.id(@src());
        switch (try grid_view.grid(ui, app.grid_id, lib, app.thumbnails, &app.shell.thumb_size, &app.grid_reveal, .{
            .today = days.today(app.io),
            .scroll_to = &app.timeline_scroll,
            .top = &app.timeline_top,
            .view = app.shell.library_view,
            .names = app.shell.library_names,
            .backdrop = backdrop,
            .hovered = &app.grid_hovered,
            .drag = &app.photo_drag,
            .marked = try app.sources.markedPaths(),
            .waiting = try app.waitingPaths(ui),
            .reorder = lib.gallery != null and !lib.narrowed,
        })) {
            .none => {},
            .folder => |k| if (k < lib.sections.items.len) {
                try app.libraryTo(lib.sections.items[k].folder);
            },
            .into => |i| app.library_go = .{ .into = i },
            .open => |i| try app.openFrames(ui, i),
            .rate => |x| if (!lib.offline and x.i < lib.entries.items.len) {
                try app.rate(&.{try lib.pathOf(ui.arena(), x.i)}, .{ .set = x.rating });
                ui.requestFrame();
            },
            .menu => {
                app.menu_at = ui.pointerPos() orelse app.menu_at;
                app.menu_space = false;
                try w.openMenu(ui, app.menuId());
            },
            .space_menu => {
                app.menu_at = ui.pointerPos() orelse app.menu_at;
                app.menu_space = true;
                try w.openMenu(ui, app.menuId());
            },
        }
        ui.close();
        try app.dropped(ui);
        try app.photoMenu(ui);
        try app.libraryBar(ui);
    }

    /// Photos dragged from the grid: how many and what would be done, by the pointer; let go of
    /// on a gallery's row they go in it, on a folder (the tree's, or a cell) they are moved
    /// there, copied with Ctrl; on the gallery shown's photos they move there.
    fn dropped(app: *App, ui: *Ui) !void {
        const lib = &app.library;
        const dg = &app.photo_drag;
        if (!dg.on()) return;
        const a = ui.arena();
        const paths = try lib.pickedFrames(a);
        const copy = ui.mods.ctrl;
        const folder: ?[]const u8 = if (lib.offline) null else if (app.drop_on) |on| (if (on == .folder) app.drop_path.items else null) else if (dg.into) |i| (if (!lib.byPath() and i < lib.entries.items.len) try std.fs.path.join(a, &.{ lib.folder, lib.entries.items[i].name }) else null) else null;
        // Those already there stay.
        var going: std.ArrayList([]const u8) = .empty;
        if (folder) |f| for (paths) |p| if (!std.mem.eql(u8, std.fs.path.dirname(p) orelse "", f)) try going.append(a, p);
        if (!dg.dropped) {
            const t = &ui.theme;
            const p = ui.pointerPos() orelse return;
            try ui.open(.none, .{
                .padding = .xy(8, 4),
                .radius = t.radius_sm,
                .fill = t.accent,
                .float = .{ .anchor = .{ .point = .{ .x = p.x + 14, .y = p.y + 10 } }, .at = .{ .start, .start }, .pivot = .{ .start, .start } },
            });
            const says: Ui.Label = if (folder) |f| blk: {
                const name = std.fs.path.basename(f);
                if (going.items.len == 0) break :blk try ui.format(.drag_there, &.{name});
                break :blk try ui.format(if (copy) .drag_copy else .drag_move, &.{ try filing.photos(a, app.language(), @intCast(going.items.len)), name });
            } else .{ .data = try filing.photos(a, app.language(), @intCast(paths.len)) };
            try ui.text(.none, says, .{ .size = t.text_size, .weight = .semibold, .color = t.on_accent });
            ui.close();
            ui.requestFrame();
            return;
        }
        if (folder) |f| {
            app.drop_on = null;
            if (going.items.len > 0) {
                app.dropDropped();
                const to = try app.gpa.dupe(u8, f);
                errdefer app.gpa.free(to);
                app.dropped_files = .{ .kind = if (copy) .copy else .move, .paths = try dupePaths(app.gpa, going.items), .folder = to };
            }
        } else if (app.drop_on) |on| {
            app.drop_on = null;
            if (on == .gallery) try app.addToGallery(on.gallery, paths);
        } else if (lib.gallery) |g| if (!lib.narrowed) if (dg.over) |i| if (i < lib.entries.items.len) {
            const before: ?[]const u8 = if (!dg.after) lib.entries.items[i].name else if (i + 1 < lib.entries.items.len) lib.entries.items[i + 1].name else null;
            try app.sources.set.move(app.gpa, g, paths, before);
            app.sources.unsaved = true;
        };
        dg.* = .{};
    }

    /// Above the grid, one line: what is shown (the timeline, or the folder and where it is),
    /// the help behind an (i), Up and "Add as place" for a folder, "Open photos…" at the right.
    fn libraryHeader(app: *App, ui: *Ui) !void {
        const t = &ui.theme;
        const lib = &app.library;
        const header = ui.id(@src());
        const width = if (ui.interaction(header).rect) |r| r.w else 0;
        try ui.builtFor(header, width);
        try ui.open(header, .{ .width = .fill, .height = .px(44), .direction = .row, .gap = 10, .align_y = .center, .padding = .{ .left = 16, .right = 16 }, .clip = true });
        defer ui.close();
        const dim: Ui.TextStyle = .{ .size = t.text_size, .color = t.text_dim };
        const add_shown = !lib.byPath() and app.placeOfFolder(lib.folder) == null and lib.folder.len > 0 and !lib.offline;
        const narrowing = app.filters.filter.active();
        const note: ?Ui.Label = if (narrowing == 0 or !app.filters.available) null else if (narrowing == 1) .{ .str = .filters_one_active } else try ui.format(.filters_active, &.{try ui.print("{d}", .{narrowing})});
        const words = width == 0 or app.headerWords(ui, width, add_shown, if (note) |n| try ui.resolve(n) else null) >= path_least;
        // What is shown has the room the buttons leave.
        const place_id = ui.id(@src());
        const free = if (ui.interaction(place_id).rect) |r| r.w else 0;
        try ui.builtFor(place_id, free);
        try ui.open(place_id, .{ .width = .fill, .height = .fill, .gap = 10, .align_y = .center, .clip = true });
        if (lib.gallery) |g| {
            const set = &app.sources.set;
            const name = if (g == 0) ui.say(.sources_marked) else if (g < set.list.items.len) set.list.items[g].name else "";
            try ui.leaf(.none, .{ .width = .px(18), .height = .px(18), .paint = try ui.paintWith(GalleryIcon, .{ .marked = g == 0, .color = t.text_dim }, paintGalleryIcon) });
            try ui.open(.none, .{ .direction = .row, .gap = 2 });
            try ui.text(.none, .{ .data = name }, .{ .size = t.text_size + 1, .weight = .semibold, .color = t.text });
            try ui.text(.none, .{ .data = try ui.print("{d}", .{lib.photosShown()}) }, .{ .size = t.small_size - 1, .color = t.text_dim });
            ui.close();
            if (app.gallery_missing > 0) try ui.text(.none, try ui.format(.gallery_missing, &.{try ui.print("{d}", .{app.gallery_missing})}), dim);
        } else if (lib.timeline) {
            try ui.text(.none, .{ .str = .timeline_all }, .{ .size = t.text_size + 1, .weight = .semibold, .color = t.text });
            const n = lib.sections.items.len;
            if (n > 0) try ui.text(.none, if (n == 1) .{ .str = .timeline_one_outing } else try ui.format(.timeline_outings, &.{try ui.print("{d}", .{n})}), dim);
        } else try app.folderCrumbs(ui, free, words);
        const help = ui.id(@src());
        _ = try w.iconButton(ui, help, grid_view.paintInfo, .{ .tip = .{ .str = if (lib.gallery) |g| (if (g == 0) .sources_marked_tip else .sources_gallery_tip) else if (lib.timeline) .timeline_hint else .library_hint } });
        ui.close();
        const open_folder = ui.id(@src());
        if (if (words) try w.button(ui, open_folder, .{ .str = .library_open_folder }, .{ .icon = grid_view.paintFolderOpen }) else try w.iconButton(ui, open_folder, grid_view.paintFolderOpen, .{})) app.startBrowseDialog();
        try w.tooltip(ui, open_folder, .{ .str = .library_open_folder_tip });
        if (add_shown) {
            const add = ui.id(@src());
            if (if (words) try w.button(ui, add, .{ .str = .places_add_this }, .{ .icon = w.paintPin }) else try w.iconButton(ui, add, w.paintPin, .{})) {
                if (app.place_add) |x| app.gpa.free(x);
                app.place_add = try app.gpa.dupe(u8, lib.folder);
            }
            try w.tooltip(ui, add, .{ .str = .places_add_this_tip });
        }
        // The filters: the words typed, how many narrow, the bar shown or hidden, all let go
        // when hidden.
        if (app.filters.available) try filterbar.search(ui, &app.filters, search_width);
        if (note) |n| {
            try ui.text(.none, n, dim);
            if (!app.shell.library_filters) {
                const clear = ui.id(@src());
                if (try w.button(ui, clear, .{ .str = .filters_clear }, .{ .kind = .ghost })) app.filters.clear();
                try w.tooltip(ui, clear, .{ .str = .filters_clear_tip });
            }
        }
        // A gallery's photos copied, all of those shown.
        if (lib.gallery != null and lib.entries.items.len > 0) {
            const copy = ui.id(@src());
            if (try w.button(ui, copy, .{ .str = .file_copy_to }, .{ .enabled = !app.filingBusy() and app.file_waiting == null })) {
                const all = try ui.arena().alloc([]const u8, lib.entries.items.len);
                for (lib.entries.items, all) |e, *p| p.* = e.name;
                app.file_waiting = .{ .kind = .copy, .paths = try dupePaths(app.gpa, all) };
                app.startFolderDialog(true);
            }
        }
        _ = try w.switchButton(ui, ui.id(@src()), &app.shell.library_filters, filterbar.paintFunnel, .{ .str = .library_filters }, .{ .words = words, .tip = .{ .str = .filters_toggle_tip } });
        _ = try w.switchButton(ui, ui.id(@src()), &app.shell.sidebar, if (app.shell.sidebar_side == .left) grid_view.paintSidebarLeft else grid_view.paintSidebar, .{ .str = .library_sidebar }, .{ .words = words, .tip = try w.withKey(ui, .{ .str = .shortcut_sidebar }, try ui.format(.shortcut_ctrl, &.{"B"})) });
    }

    /// What the header's buttons, with their words, leave of its `width` to the path: under
    /// `path_least` the buttons are their icons alone.
    fn headerWords(app: *App, ui: *Ui, width: f32, add: bool, note: ?[]const u8) f32 {
        const t = &ui.theme;
        var need: f32 = 32 + 10 * 4;
        // Each button's words, its icon and margins.
        const says = [_]Str{ .library_up, .library_open_folder, .library_filters, .library_sidebar, .places_add_this, .file_copy_to };
        const shown = [_]bool{ !app.library.byPath(), true, true, true, add, app.library.gallery != null };
        for (says, shown) |x, on| if (on) {
            need += ui.measure(ui.say(x), .{ .size = t.text_size, .weight = .semibold }).x + 50;
        };
        if (app.filters.available) need += search_width + 10;
        if (note) |n| need += ui.measure(n, .{ .size = t.text_size }).x + 10;
        return width - need;
    }

    const search_width = 200;
    const path_least = 170;

    /// The folder shown as links: ↑ to the folder above, then each folder of its path (from
    /// the folder of Folders holding it, a disk before it), the last one in bold. In less than
    /// their width of the header's `free` room the first folders give way.
    fn folderCrumbs(app: *App, ui: *Ui, free: f32, words: bool) !void {
        const t = &ui.theme;
        const lib = &app.library;
        const up = ui.id(@src());
        const tip = try w.withKey(ui, .{ .str = .library_up_tip }, .{ .str = .key_backspace });
        if (words) {
            if (try w.button(ui, up, .{ .str = .library_up }, .{ .icon = grid_view.paintUp, .enabled = lib.parent() != null })) app.library_go = .up;
            try w.tooltip(ui, up, tip);
        } else if (try w.iconButton(ui, up, grid_view.paintUp, .{ .enabled = lib.parent() != null, .tip = tip })) app.library_go = .up;
        const pl = app.placeOfFolder(lib.folder);
        const root: ?[]const u8 = if (pl) |x| app.placeRoot(x.place) else null;
        var parts = try crumbs.of(ui.arena(), lib.folder, root);
        if (parts.len > 0) {
            const link = 22;
            const widths = try ui.arena().alloc(f32, parts.len);
            for (parts, widths, 0..) |c, *x, i| x.* = if (i + 1 == parts.len)
                ui.measure(c.name, .{ .size = t.text_size + 1, .weight = .semibold }).x + 8
            else
                ui.measure(if (c.name.len == 0) "…" else c.name, .{ .size = t.text_size }).x + link;
            // Beside them: ↑, the (i) and the gaps to them, a disk.
            const button = if (ui.interaction(up).rect) |r| r.w else 0;
            const beside = button + 24 + 20 + (if (pl != null) @as(f32, 20) else 0);
            parts = crumbs.fit(parts, widths, ui.measure("…", .{ .size = t.text_size }).x + link, 14, free - beside);
        }
        try ui.open(.none, .{ .direction = .row, .gap = 2, .align_y = .center, .clip = true });
        defer ui.close();
        if (pl) |x| try ui.leaf(.none, .{ .width = .px(18), .height = .px(18), .paint = try ui.paintWith(GalleryIcon, .{ .disk = true, .off = !x.connected, .color = t.text_dim }, paintGalleryIcon) });
        if (parts.len == 0) {
            try ui.text(.none, .{ .data = lib.folder }, .{ .size = t.text_size + 1, .weight = .semibold, .color = t.text });
            return;
        }
        for (parts, 0..) |c, i| {
            if (i + 1 == parts.len) {
                const last = Id.from(ui.id(@src()), @src(), 0);
                try ui.textIn(last, .{ .data = c.name }, .{ .size = t.text_size + 1, .weight = .semibold, .color = t.text }, .{ .padding = .xy(4, 0), .hit = true });
                try w.tooltip(ui, last, .{ .data = lib.folder });
                break;
            }
            const cid = Id.from(ui.id(@src()), @src(), i);
            if (try w.button(ui, cid, .{ .data = if (c.name.len == 0) "…" else c.name }, .{ .kind = .ghost })) try app.libraryTo(c.path);
            try w.tooltip(ui, cid, try ui.format(.library_go_to, &.{c.path}));
            try ui.leaf(.none, .{ .width = .px(10), .height = .px(14), .paint = try ui.paintWith(u32, t.text_off, paintCrumbSep) });
        }
    }

    /// Under the grid, as the darkroom's bar: the layouts, the names, what the folder holds
    /// and how much is picked at the left; the photo under the pointer (else the chosen one)
    /// and its shooting data in the middle; work going on and the thumbnails' size at the
    /// right.
    fn libraryBar(app: *App, ui: *Ui) !void {
        const t = &ui.theme;
        const lib = &app.library;
        const small: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
        try ui.open(.none, .{ .width = .fill, .height = .px(cv.bar_height), .fill = t.bar, .direction = .row, .align_y = .center, .padding = .xy(6, 0), .gap = 2 });
        defer ui.close();
        const views = [_]struct { v: bz_ui.shell.LibraryView, paint: w.IconPaintFn, tip: Str }{
            .{ .v = .grid, .paint = grid_view.paintViewGrid, .tip = .library_view_grid },
            .{ .v = .rows, .paint = grid_view.paintViewRows, .tip = .library_view_rows },
            .{ .v = .columns, .paint = grid_view.paintViewColumns, .tip = .library_view_columns },
        };
        for (views, 0..) |x, k| {
            var on = app.shell.library_view == x.v;
            if (try w.iconSwitch(ui, Id.from(ui.id(@src()), @src(), k), &on, x.paint, .{ .tip = .{ .str = x.tip } })) {
                app.shell.library_view = x.v;
                app.grid_reveal = true;
            }
        }
        _ = try w.iconSwitch(ui, ui.id(@src()), &app.shell.library_names, grid_view.paintNames, .{ .tip = .{ .str = .library_names_tip } });
        try ui.leaf(.none, .{ .width = .px(10) });
        const folders = lib.folders();
        const photos = lib.photosShown();
        var said: std.ArrayList(u8) = .empty;
        const a = ui.arena();
        if (lib.narrowed) {
            const all = lib.photosListed();
            try said.appendSlice(a, try ui.resolve(try ui.format(.library_photos_of, &.{ try ui.print("{d}", .{photos}), try ui.print("{d}", .{all}) })));
        } else try said.appendSlice(a, (try ui.resolve(if (photos == 1) .{ .str = .library_one_photo } else try ui.format(.library_photos, &.{try ui.print("{d}", .{photos})}))));
        if (folders > 0) try said.print(a, " · {s}", .{try ui.resolve(if (folders == 1) .{ .str = .library_one_folder } else try ui.format(.library_folders, &.{try ui.print("{d}", .{folders})}))});
        const picked = lib.pickedCount();
        const n = picked.photos + picked.folders;
        if (n > 0) try said.print(a, " · {s}", .{try ui.resolve(if (n == 1) .{ .str = .library_one_picked } else try ui.format(.library_picked, &.{try ui.print("{d}", .{n})}))});
        try ui.text(.none, .{ .data = said.items }, small);
        if (lib.unread.total() > 0) {
            const unread = ui.id(@src());
            const count = try ui.resolve(try ui.format(.library_unread, &.{try ui.print("{d}", .{lib.unread.total()})}));
            try ui.textIn(unread, .{ .data = try ui.print(" · {s}", .{count}) }, small, .{ .hit = true });
            try w.tooltip(ui, unread, try ui.format(.library_unread_tip, &.{try lib.unread.words(ui.arena())}));
        }
        // The photo in the middle of the room left, clipped when the bar is narrow.
        try ui.open(.none, .{ .width = .fill, .height = .fill, .align_x = .center, .align_y = .center, .clip = true, .padding = .xy(12, 0) });
        if (try app.shotLine(ui, app.grid_hovered orelse lib.selected)) |shown| {
            try ui.text(.none, .{ .data = shown }, .{ .size = t.small_size, .color = t.text });
        }
        ui.close();
        try app.filingLine(ui);
        const pr = app.thumbnails.progress();
        if (pr.done < pr.of) {
            const making = ui.id(@src());
            const share: f32 = @as(f32, @floatFromInt(pr.done)) / @as(f32, @floatFromInt(pr.of));
            try ui.leaf(making, .{ .width = .px(60), .height = .px(4), .hit = true, .paint = try ui.paintWith(ProgressPaint, .{ .share = share, .back = t.control, .fill = t.accent }, paintProgress) });
            try w.tooltip(ui, making, try ui.format(.library_making, &.{ try ui.print("{d}", .{pr.done}), try ui.print("{d}", .{pr.of}) }));
            try ui.leaf(.none, .{ .width = .px(10) });
        }
        const size = ui.id(@src());
        try ui.open(.none, .{ .width = .px(120), .align_y = .center });
        var v = app.shell.thumb_size;
        if (try w.slider(ui, size, &v, .{ .min = bz_ui.shell.thumb_min, .max = bz_ui.shell.thumb_max, .default = bz_ui.shell.thumb_default, .step = 8, .precision = 0, .label = .{ .str = .library_size }, .unit = "px", .compact = true })) app.shell.thumb_size = @round(v);
        ui.close();
        try w.tooltip(ui, size, .{ .str = .library_size_tip });
        try ui.textIn(.none, .{ .data = try ui.print("{d:.0}", .{app.shell.thumb_size}) }, small, .{ .width = .px(30), .align_x = .end });
    }

    /// The chosen photo under the sidebar's list: its stars and shooting data.
    fn chosenPanel(app: *App, ui: *Ui) !void {
        const lib = &app.library;
        const i = lib.selected orelse return;
        if (i >= lib.entries.items.len or lib.entries.items[i].folder) return;
        const path = try lib.pathOf(ui.arena(), i);
        var info_of = try app.shownOf(ui, i);
        // The camera by its model alone, as the filters name it.
        if (try app.indexPhoto(ui, i)) |k| {
            const model = app.places.index.string(app.places.index.photos.items[k].model);
            if (model.len > 0) info_of.shot.camera = model;
        }
        const a = ui.arena();
        const dec = ui.options.language.decimal();
        var gear: std.Io.Writer.Allocating = .init(a);
        var first = true;
        shot.gear(&gear.writer, info_of.shot, &first) catch return error.OutOfMemory;
        var exposure: std.Io.Writer.Allocating = .init(a);
        first = true;
        shot.exposure(&exposure.writer, info_of.shot, dec, &first) catch return error.OutOfMemory;
        var shown: chosen_panel.Shown = .{
            .name = lib.shownName(lib.entries.items[i]),
            .rating = info_of.rating,
            .gear = gear.written(),
            .exposure = exposure.written(),
            .offline = lib.offline,
            .scopes = try app.libraryScopes(path),
        };
        if (!Library.isUnread(path)) shown.tags = .{ .path = path, .set = info_of.tags, .known = try app.knownTags(), .offline = lib.offline };
        const set = &app.sources.set;
        if (try app.indexOf(ui.arena(), path) != null) shown.marked = set.isMarked(path);
        var also: std.Io.Writer.Allocating = .init(ui.arena());
        for (try set.holding(ui.arena(), path, lib.gallery)) |g| {
            if (also.written().len > 0) also.writer.writeAll(", ") catch return error.OutOfMemory;
            also.writer.writeAll(set.list.items[g].name) catch return error.OutOfMemory;
        }
        shown.also = also.written();
        if (try chosen_panel.panel(ui, ui.id(@src()), shown, &app.library_scope, &app.tagging)) |given| {
            switch (given) {
                .tags => |c| try app.retag(&.{path}, c),
                .problem => |why| app.say_notice(why),
                .rating => |r| try app.rate(&.{path}, .{ .set = r }),
                .mark => try app.toggleMarks(&.{path}),
                .info => app.library_info = true,
            }
            ui.requestFrame();
        }
    }

    /// The index's photo of the Library's entry `i` (a photo), if the index has it.
    fn indexPhoto(app: *App, ui: *Ui, i: usize) !?u32 {
        const lib = &app.library;
        const e = lib.entries.items[i];
        const x = &app.places.index;
        const k: ?u32 = if (lib.byPath()) e.photo else if (app.placeOfFolder(lib.folder)) |pl| blk: {
            const rel = if (pl.inside.len == 0) e.name else try std.fs.path.join(ui.arena(), &.{ pl.inside, e.name });
            break :blk x.find(pl.place, rel);
        } else null;
        const n = k orelse return null;
        return if (n < x.photos.items.len) n else null;
    }

    /// The entry `at`'s name and shooting data, as the index has them; null: no photo.
    fn shotLine(app: *App, ui: *Ui, at: ?usize) !?[]const u8 {
        const lib = &app.library;
        const i = at orelse return null;
        if (i >= lib.entries.items.len or lib.entries.items[i].folder) return null;
        const e = lib.entries.items[i];
        const x = &app.places.index;
        var s: shot.Shot = .{};
        if (try app.indexPhoto(ui, i)) |n| {
            const ph = x.photos.items[n];
            s = .{ .camera = x.string(ph.camera), .lens = x.string(ph.lens), .focal = ph.focal, .aperture = ph.aperture, .exposure = ph.exposure, .iso = ph.iso };
        }
        var out: std.Io.Writer.Allocating = .init(ui.arena());
        shot.line(&out.writer, lib.shownName(e), s, ui.options.language.decimal()) catch return error.OutOfMemory;
        return out.written();
    }
};

/// A month of the timeline as one number: year × 12 + month - 1, by the camera's clock.
fn monthKey(taken: i64) i64 {
    const c = bz_library.timeline.civil(bz_library.timeline.dayOf(taken));
    return @as(i64, c.year) * 12 + c.month - 1;
}

/// A chevron pointing left: back.
fn paintBack(color: *const u32, p: *Ui.Painter, a: Ui.Rect) std.mem.Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx + 2, .y = cy - 4 }, .{ .x = cx - 2, .y = cy }, 1.5, color.*);
    try p.line(.{ .x = cx - 2, .y = cy }, .{ .x = cx + 2, .y = cy + 4 }, 1.5, color.*);
}

const GalleryIcon = struct { marked: bool = false, disk: bool = false, off: bool = false, color: u32 };

fn paintGalleryIcon(v: *const GalleryIcon, p: *Ui.Painter, a: Ui.Rect) std.mem.Allocator.Error!void {
    if (v.disk) return if (v.off) sources_list.paintDiskOff(p, a, v.color) else sources_list.paintDisk(p, a, v.color);
    if (v.marked) try sources_list.paintBookmark(p, a, v.color) else try sources_list.paintGallery(p, a, v.color);
}

/// A small chevron between the folders of a path.
fn paintCrumbSep(color: *const u32, p: *Ui.Painter, a: Ui.Rect) std.mem.Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx - 1.5, .y = cy - 3.5 }, .{ .x = cx + 2, .y = cy }, 1.2, color.*);
    try p.line(.{ .x = cx + 2, .y = cy }, .{ .x = cx - 1.5, .y = cy + 3.5 }, 1.2, color.*);
}

/// `timeline_month` for the photos with no date.
const undated_month = std.math.minInt(i64);

/// What stays of a file when it moves, as the index keeps it.
const Fingerprint = struct { size: u64, head: u64, taken: i64, serial: u32 };

/// Why a gallery's name was refused.
fn whyNotNamed(err: (std.mem.Allocator.Error || bz_library.galleries.Set.NameError)) std.mem.Allocator.Error!Str {
    return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.NameTaken => .sources_name_taken,
        error.Full => .sources_full,
        error.InvalidName => .sources_name_invalid,
    };
}

/// What the user asks of the Library's selected photos.
const FileAsk = enum { copy, move, trash, delete, rename, folder_trash };

/// A folder the trash is asked for, and what is in it.
const Trashing = struct {
    /// Owned.
    path: []const u8,
    inside: lib_files.Inside,
    /// Cancel to be given the focus.
    focus: bool = true,
};

/// A copy or move waiting for its folder.
const Waiting = struct {
    kind: filing.Kind,
    /// Absolute, owned.
    paths: []const []const u8,
};

/// The rename sheet: the photo, and the name typed (without its extension, kept); or a folder,
/// one to make included (`old` empty).
const Renaming = struct {
    what: enum { photo, folder, new_folder } = .photo,
    /// Owned.
    folder: []const u8,
    old: []const u8,
    edit: w.Edit = .{ .limit = 200 },
    /// The field to be given the focus.
    focus: bool = true,
    /// Why the name typed was not taken.
    problem: ?Str = null,
    failure: ?anyerror = null,

    fn deinit(r: *Renaming, gpa: Allocator) void {
        gpa.free(r.folder);
        gpa.free(r.old);
        r.* = undefined;
    }
};

fn freePaths(gpa: Allocator, paths: []const []const u8) void {
    for (paths) |p| gpa.free(p);
    gpa.free(paths);
}

fn dupePaths(gpa: Allocator, paths: []const []const u8) Allocator.Error![]const []const u8 {
    const out = try gpa.alloc([]const u8, paths.len);
    var made: usize = 0;
    errdefer {
        for (out[0..made]) |p| gpa.free(p);
        gpa.free(out);
    }
    for (paths) |p| {
        out[made] = try gpa.dupe(u8, p);
        made += 1;
    }
    return out;
}

/// What a file's name takes: any printable character but '/' (and `"` and `\`, as a label).
fn fileChar(c: u21) ?u21 {
    return if (c == '/') null else w.labelChar(c);
}

/// The keys that size the thumbnails with Ctrl: + (the `=` key on many layouts) and -.
fn sizeKey(key: platform.Key) ?f32 {
    return switch (key) {
        .equal, .keypad_add => 1,
        .minus, .keypad_subtract => -1,
        else => null,
    };
}

const ProgressPaint = struct { share: f32, back: u32, fill: u32 };

fn paintProgress(v: *const ProgressPaint, p: *Ui.Painter, a: Ui.Rect) std.mem.Allocator.Error!void {
    try p.rect(a, v.back, 2, 0);
    try p.rect(.{ .x = a.x, .y = a.y, .w = a.w * std.math.clamp(v.share, 0, 1), .h = a.h }, v.fill, 2, 0);
}

/// What to develop next, if anything: the edit's view the user is looking at first, then its
/// preview, then the same two of the picture before (when shown). Stale sharp views go when
/// the canvas is fitted.
const Job = struct { photo: *Photo, key: u64, kind: Kind, want: cv.Want };

/// The longer side of the picture masked denoises' shares are read on.
const shares_side = 384;

/// Whether `photo`'s masked denoises need their shares read for the edit's `generation`: they
/// do when what their masks read changed. Brings the shares up to date otherwise.
fn sharesWanted(photo: *Photo, generation: u64) !bool {
    const sh = &photo.sidebar.shares;
    if (sh.generation == generation) return false;
    // The whole edit, whatever mask is shown.
    var plan = try modules.plan.make(photo.gpa, &photo.doc.edit);
    defer plan.deinit();
    if (plan.options.denoised.len == 0) {
        sh.* = .{ .generation = generation };
        return false;
    }
    const key = plan.options.making().key();
    if (sh.key) |k| if (k.eql(key) and sh.len == @min(plan.denoised_names.len, sidebar_mod.Shares.max)) {
        // The same masks: only the names may have moved.
        sh.rename(plan.denoised_names);
        sh.generation = generation;
        return false;
    };
    return true;
}

/// Whether the black and white layer shown open needs its looks read for the edit as it is.
fn looksWanted(photo: *Photo) bool {
    const s = &photo.sidebar;
    const key = s.bw_wanted orelse return false;
    const e = &photo.doc.edit;
    const k = modules.Edit.parseKey(key.slice(), null) catch return false;
    const inst = e.find(k.module, k.instance) orelse return false;
    for (e.instances.items, 0..) |*i, n| if (i == inst) {
        return !(s.looks.key.eql(key) and s.looks.sum == sidebar_mod.lookSum(e, n));
    };
    return false;
}

/// Whether `photo`'s masked layers need their thumbnails read for the edit's `generation`: one
/// of them has none for what its mask reads now.
fn thumbsWanted(photo: *Photo, generation: u64) bool {
    const th = &photo.sidebar.thumbs;
    if (th.generation == generation) return false;
    const e = &photo.doc.edit;
    var at: [Thumbs.max]usize = undefined;
    const layers = sidebar_mod.thumbed(e, &at);
    for (layers) |i| {
        if (th.of(.of(e.instances.items[i]), sidebar_mod.thumbSum(e, i)) == null) return true;
    }
    var named_at: [Thumbs.max]usize = undefined;
    if (e.find(.exposure, sidebar_mod.thumb_instance) == null) for (sidebar_mod.namedThumbed(e, layers.len, &named_at)) |mi| {
        const name = e.masks.items[mi].name;
        if (th.of(sidebar_mod.namedThumbKey(name), sidebar_mod.namedThumbSum(e, name)) == null) return true;
    };
    th.generation = generation;
    return false;
}

fn next(app: *App, ui: *const Ui, now: u64) !?Job {
    const photo = app.active() orelse return null;
    const key = app.shell.tabs.active;
    const c = &photo.canvas;
    if (c.viewport[0] == 0 or c.viewport[1] == 0) return null;
    // A resize (the window, the sidebar) settles first; nothing while anything is held but a
    // control of the sidebar, whose change the photo follows.
    if (!std.mem.eql(u32, &c.viewport, &app.last_viewport)) {
        app.last_viewport = c.viewport;
        c.quiet_from = @max(c.quiet_from, now + cv.settle_ns);
    }
    if (!c.settled(now) or (ui.active != .none and !photo.sidebar.held)) return null;
    app.claim(key, photo);
    const generation = photo.doc.generation;
    const before_key = photo.doc.before_key;
    if (try app.developer.reserve(c.viewport[0], c.viewport[1])) {
        c.after = .{};
        c.before = .{};
        app.showThumb(photo);
    }
    c.max_pixels = app.developer.slot_words;
    // A cold photo waits for its RAW.
    if (photo.decoded == null) return null;
    // The crop may have changed since the canvas was drawn: its views are of what is shown now.
    const kept = photo.shownSize();
    c.resize(kept[0], kept[1]);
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
    if (c.show_before or c.peeking) {
        if (sharp) |s| if (Need.current(c.before.sharp, s, before_key)) return .{ .photo = photo, .key = key, .kind = .before_sharp, .want = s };
        if (Need.current(c.before.preview, preview, before_key)) return .{ .photo = photo, .key = key, .kind = .before_preview, .want = preview };
    }
    // "Auto range" first: the views follow the range it sets.
    if (photo.sidebar.auto_range != null) return .{ .photo = photo, .key = key, .kind = .range, .want = preview };
    // A spot placed: its source found before the views follow.
    if (photo.sidebar.spot_pending != null and !photo.sidebar.spot_busy) return .{ .photo = photo, .key = key, .kind = .source, .want = preview };
    if (app.matchWanted(photo)) return .{ .photo = photo, .key = key, .kind = .match, .want = preview };
    if (sharp) |s| if (Need.current(c.after.sharp, s, generation)) return .{ .photo = photo, .key = key, .kind = .sharp, .want = s };
    if (Need.current(c.after.preview, preview, generation)) return .{ .photo = photo, .key = key, .kind = .preview, .want = preview };
    if (before) {
        if (sharp) |s| if (Need.current(c.before.sharp, s, before_key)) return .{ .photo = photo, .key = key, .kind = .before_sharp, .want = s };
        if (Need.current(c.before.preview, preview, before_key)) return .{ .photo = photo, .key = key, .kind = .before_preview, .want = preview };
    }
    if (try sharesWanted(photo, generation)) return .{ .photo = photo, .key = key, .kind = .shares, .want = preview };
    if (thumbsWanted(photo, generation)) return .{ .photo = photo, .key = key, .kind = .thumbs, .want = preview };
    if (looksWanted(photo)) return .{ .photo = photo, .key = key, .kind = .looks, .want = preview };
    return null;
}

/// `next`, the GPU's copies of another photo let go first (only the photo shown is kept there).
fn nextJob(app: *App, ui: *const Ui, now: u64) !?Job {
    const job = try nextExport(app) orelse try next(app, ui, now) orelse return null;
    if (app.gpu_holds != job.key) {
        if (app.gpu_holds != null) app.developer.forget();
        app.gpu_holds = job.key;
    }
    return job;
}

/// Whether an export of the tab `key` waits in `exports`: its photo keeps its RAW till then.
pub fn exportWaits(exports: []const *const ExportJob, key: u64) bool {
    for (exports) |e| if (e.key == key) return true;
    return false;
}

/// The export asked first, once its photo has its RAW; one whose tab closed is dropped.
fn nextExport(app: *App) !?Job {
    while (app.exports.items.len > 0) {
        const e = app.exports.items[0];
        const photo = app.photos.get(e.key) orelse {
            _ = app.exports.orderedRemove(0);
            e.destroy();
            continue;
        };
        if (photo.decoded == null) return null;
        return .{ .photo = photo, .key = e.key, .kind = .exported, .want = .{ .region = .{}, .width = 0, .height = 0 } };
    }
    return null;
}

/// The task that develops `job`, into a slot none of the canvas's views lies in.
fn task(app: *App, job: Job) !Developing {
    const photo = job.photo;
    const c = &photo.canvas;
    if (job.kind == .exported) return .{
        .developer = app.developer,
        .io = app.io,
        .photo = photo,
        .key = job.key,
        .kind = .exported,
        .slot = app.developer.spare(&.{ c.after.preview, c.after.sharp, c.before.preview, c.before.sharp }, null),
        .want = job.want,
        .plan = null,
        .edit = 0,
        .timings = app.timings,
        .exported = app.exports.orderedRemove(0),
    };
    const after = job.kind == .preview or job.kind == .sharp;
    // The range and the shares are read from the whole edit, whatever mask is shown.
    var plan = if (job.kind == .thumbs or job.kind == .looks) null else if (job.kind == .range or job.kind == .shares or job.kind == .source) try modules.plan.make(photo.gpa, &photo.doc.edit) else if (after) try photo.doc.plan() else try photo.doc.beforePlan();
    errdefer if (plan) |p| {
        var q = p;
        q.deinit();
    };
    // Every view of the canvas, "before" too, is of the picture shown; the range is read on
    // what the edit keeps.
    if (plan) |*p| if (job.kind != .range and job.kind != .match) {
        p.options.crop = photo.sidebar.shownCrop(&photo.doc);
    };
    const thumbs = if (job.kind == .thumbs) try ThumbJob.make(photo) else null;
    errdefer if (thumbs) |j| j.destroy();
    const looks = if (job.kind == .looks) try LookJob.make(photo, photo.sidebar.bw_wanted.?) else null;
    errdefer if (looks) |j| j.destroy();
    const instance = if (job.kind == .range) photo.sidebar.auto_range.? else sidebar_mod.Key{};
    if (job.kind == .range) photo.sidebar.auto_range = null;
    const match = if (job.kind == .match) try app.matchJob(photo) else null;
    errdefer if (match) |j| j.destroy();
    var pending: retouch_ui.Pending = .{};
    if (job.kind == .source) {
        pending = photo.sidebar.spot_pending.?;
        photo.sidebar.spot_pending = null;
        photo.sidebar.spot_busy = true;
    }
    return .{
        .developer = app.developer,
        .io = app.io,
        .photo = photo,
        .key = job.key,
        .kind = job.kind,
        .slot = app.developer.spare(&.{ c.after.preview, c.after.sharp, c.before.preview, c.before.sharp }, null),
        .want = job.want,
        .plan = plan,
        .edit = if (after or job.kind == .shares or job.kind == .thumbs) photo.doc.generation else photo.doc.before_key,
        .crop = photo.sidebar.shownCrop(&photo.doc),
        .thumbs = thumbs,
        .looks = looks,
        .match = match,
        .timings = app.timings,
        .instance = instance,
        .pending = pending,
        .read_plain = if (plan) |p| readsPlainFirst(job.kind, p.options, photo.scopes != null) else false,
    };
}

/// A develop done: its view onto the canvas, unless the canvas moved on. A preview always
/// lands (a newer edit's comes next); a sharp view the view has left is dropped.
/// Whether a develop of `kind` is read for the scopes, the shares near white and black and the
/// tab's thumbnail: a preview, unless a mask is shown over it (what is shown then is not the
/// picture; the last reading stays).
pub fn readsPicture(kind: Kind, options: kernels.develop.Options) bool {
    return kind == .preview and !options.show_mask;
}

/// Why the CPU develops the photo on `c`; null when the graphics card does.
pub fn cpuWhy(sh: *const bz_ui.shell.Shell, c: *const cv.Canvas) ?bz_ui.shell.CpuWhy {
    if (sh.backend == .cpu) return sh.cpu_why;
    const shown = c.after.sharp orelse c.after.preview orelse return null;
    return if (shown.cpu) .too_large else null;
}

/// Whether a develop of `kind` is first made plain to be read: a preview with a mask shown when
/// the photo has nothing read yet (a view that starts in the mask).
pub fn readsPlainFirst(kind: Kind, options: kernels.develop.Options, read_before: bool) bool {
    return kind == .preview and options.show_mask and !read_before;
}

fn landed(app: *App, done: Developing) !void {
    var t = done;
    defer t.deinit();
    if (t.kind == .exported) try app.exportDone(t.exported.?);
    for (app.retired.items, 0..) |p, i| if (p == t.photo) {
        _ = app.retired.swapRemove(i);
        p.destroy();
        return;
    };
    if (t.kind == .exported) return;
    if (t.kind == .range) return t.photo.rangeFound(t.instance, t.range);
    if (t.kind == .shares) return t.photo.sharesRead(&t);
    if (t.kind == .thumbs) return t.photo.thumbsRead(&t);
    if (t.kind == .looks) return t.photo.looksRead(&t);
    if (t.kind == .match) return t.photo.matchDone(t.match.?);
    if (t.kind == .source) return t.photo.sourceFound(&t);
    var layer = t.layer catch |err| switch (err) {
        error.OutOfMemory, error.DeviceLost => return err,
        // Asked again when the edit changes.
        error.Canceled => return,
        // This photo alone cannot be developed: its tab says why, the others go on.
        else => return app.cannotDevelop(t.key, t.photo, err),
    };
    // The photo's thumbnail, from its newest preview, even when another photo is shown now.
    if (t.reading) |*r| if (r.thumb) |th| {
        if (t.photo.thumb) |*old| old.deinit(t.photo.gpa);
        t.photo.thumb = th;
        r.thumb = null;
    };
    if (app.developed != t.key) return;
    layer.edit = t.edit;
    if (app.drag) |*d| d.landed(app.io, t.kind, t.edit);
    const c = &t.photo.canvas;
    const current = c.sharpWant();
    switch (t.kind) {
        .preview => {
            c.after.preview = layer;
            if (t.reading) |*r| {
                c.shares = r.shares;
                if (r.scopes) |sc| {
                    if (t.photo.scopes) |old| t.photo.gpa.destroy(old);
                    t.photo.scopes = sc;
                    r.scopes = null;
                }
            }
            if (t.photo.shown_at) |at| {
                t.photo.shown_at = null;
                if (app.timings) detail.info("{s}: shown from {s} in {d:.0} ms", .{ t.photo.name, if (t.photo.shown_cold) "cold" else "warm", @as(f64, @floatFromInt(at.durationTo(.now(app.io, .awake)).nanoseconds)) / 1e6 });
            }
        },
        .before_preview => c.before.preview = layer,
        .range, .shares, .thumbs, .looks, .match, .source, .exported => unreachable,
        .sharp, .before_sharp => {
            const still = if (current) |s| s.eql(t.want) else false;
            if (!still) return;
            if (t.kind == .sharp) c.after.sharp = layer else c.before.sharp = layer;
        },
    }
}

/// The drag's next step, when due; true when the edit changed.
fn dragStep(app: *App, d: *Drag, now: u64) !bool {
    if (d.done or d.released != null) return false;
    const photo = app.active() orelse return false;
    const c = &photo.canvas;
    if (d.at == null) {
        // Shown: zoomed to 100 % at the centre, then the steps.
        if (photo.shown_at != null or c.after.preview == null or c.viewport[0] == 0) return false;
        c.toggleZoom(.{ @as(f64, @floatFromInt(c.viewport[0])) / 2, @as(f64, @floatFromInt(c.viewport[1])) / 2 });
        d.at = now + cv.settle_ns + 500 * std.time.ns_per_ms;
        return true;
    }
    if (now < d.at.?) return false;
    if (d.step == Drag.steps) {
        // Let go.
        d.report();
        try photo.doc.commit();
        d.at = null;
        if (c.after.sharp) |l| if (l.edit == d.last()) {
            std.log.info("drag: let go → sharp view already shown", .{});
            d.done = true;
            return true;
        };
        // A crop of another shape shows the photo fitted again: no sharp view to wait for.
        if (c.sharpWant() == null) {
            std.log.info("drag: let go → fitted, no sharp view", .{});
            d.done = true;
            return true;
        }
        d.released = .now(app.io, .awake);
        return true;
    }
    var buf: [32]u8 = undefined;
    photo.doc.set(d.key, d.value(d.step, &buf)) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => {
            std.log.err("drag: exposure not set ({t})", .{err});
            d.done = true;
            return false;
        },
    };
    d.gens[d.step] = photo.doc.generation;
    d.made[d.step] = .now(app.io, .awake);
    d.step += 1;
    d.at = now + d.every;
    return true;
}

/// Develops `job` on this thread (pictures written to files).
fn developNow(app: *App, job: Job) !void {
    var t = try task(app, job);
    t.run();
    try landed(app, t);
}

const Png = enum { fitted, plain, at_100, library, viewer, compare, opening, cold, menu, rename, tags, settings, filmstrip, exports, export_batch, commands, history, updates, report };

/// `--drag MS`: once the first photo's preview is shown, it is zoomed to 100 % and its
/// exposure moved as by a slider held, a step every `every` ns, then let go; each step is
/// timed until a view of it, or of a later step, lands, and the let-go until the sharp view
/// does.
const Drag = struct {
    every: u64,
    /// What is moved, from and to (`--drag-sweep KEY=FROM..TO`).
    key: []const u8 = "exposure.ev",
    from: f64 = 0.3,
    to: f64 = 0.6,
    /// When the next step is made; null until the photo is shown.
    at: ?u64 = null,
    step: u32 = 0,
    /// Each step's generation and when it was made; its time until shown (ns), once it is.
    gens: [steps]u64 = @splat(0),
    made: [steps]std.Io.Timestamp = undefined,
    shown: [steps]?u64 = @splat(null),
    /// Let go: waiting for the sharp view of the last step.
    released: ?std.Io.Timestamp = null,
    done: bool = false,

    const steps = 40;

    /// The value at step `i`: from `to` down to `from` and back.
    fn value(d: *const Drag, i: u32, buf: []u8) []const u8 {
        const x: f64 = @as(f64, @floatFromInt(i % 20)) / 20.0;
        return std.fmt.bufPrint(buf, "{d:.3}", .{d.from + (d.to - d.from) * 2 * @abs(x - 0.5)}) catch unreachable;
    }

    /// `KEY=FROM..TO`.
    fn sweep(d: *Drag, text: []const u8) error{Invalid}!void {
        const eq = std.mem.indexOfScalar(u8, text, '=') orelse return error.Invalid;
        const dots = std.mem.indexOf(u8, text[eq..], "..") orelse return error.Invalid;
        d.key = text[0..eq];
        d.from = std.fmt.parseFloat(f64, text[eq + 1 .. eq + dots]) catch return error.Invalid;
        d.to = std.fmt.parseFloat(f64, text[eq + dots + 2 ..]) catch return error.Invalid;
    }

    fn last(d: *const Drag) u64 {
        return if (d.step == 0) 0 else d.gens[d.step - 1];
    }

    fn landed(d: *Drag, io: std.Io, kind: Kind, of: u64) void {
        if (kind != .preview and kind != .sharp) return;
        const now: std.Io.Timestamp = .now(io, .awake);
        for (d.gens[0..d.step], d.made[0..d.step], d.shown[0..d.step]) |g, m, *s| if (s.* == null and g <= of) {
            s.* = @intCast(m.durationTo(now).nanoseconds);
        };
        if (kind == .sharp) if (d.released) |r| if (of == d.last()) {
            std.log.info("drag: let go → sharp view in {d:.1} ms", .{ms(r.durationTo(now).nanoseconds)});
            d.released = null;
            d.done = true;
        };
    }

    fn report(d: *const Drag) void {
        var list: [steps]u64 = undefined;
        var n: usize = 0;
        for (d.shown[0..d.step]) |s| if (s) |v| {
            list[n] = v;
            n += 1;
        };
        if (n == 0) return std.log.info("drag: none of {d} steps shown", .{d.step});
        std.mem.sort(u64, list[0..n], {}, std.sort.asc(u64));
        std.log.info("drag: {d} steps, change → shown median {d:.1} ms, max {d:.1} ms", .{ d.step, ms(list[n / 2]), ms(list[n - 1]) });
    }

    fn ms(ns: anytype) f64 {
        return @as(f64, @floatFromInt(ns)) / 1e6;
    }
};

/// Bayerz in the desktop's menu, for an install that has never been there (one updated from a
/// version before the menu's entry) or whose entry is an older version's.
fn inMenu(gpa: Allocator, io: std.Io, source: bz_dist.update.Source) void {
    const place: bz_dist.launcher.Place = .{ .location = source.location() orelse return, .data_home = source.data_home orelse return };
    const did = bz_dist.launcher.put(gpa, io, place, .start) catch |err| {
        // A version gone back from, still open: the current one's entry stays.
        if (err != error.NotCurrent) std.log.info("applications menu: entry not written ({t})", .{err});
        return;
    };
    if (!did.written) return;
    logging.say("applications menu: entry written", .{});
    if (source.refresh_menu) bz_dist.launcher.refresh(gpa, io, place);
}

/// Runs the darkroom with `args` (after the command's name); `decoder` is `bayerz-decode`.
/// Returns the exit code: 2 for arguments not understood.
pub fn main(gpa: Allocator, io: std.Io, env: Env, decoder: []const u8, args: []const []const u8) !u8 {
    const Run = struct {
        gpa: Allocator,
        io: std.Io,
        env: Env,
        decoder: []const u8,
        args: []const []const u8,
        arena: Allocator,
        restart: *?[]const []const u8,
        fn go(r: @This(), cpu: bool) !u8 {
            return session(r.gpa, r.io, r.env, r.decoder, r.args, cpu, r.arena, r.restart);
        }
    };
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var restart: ?[]const []const u8 = null;
    const code = fallBack(Run{ .gpa = gpa, .io = io, .env = env, .decoder = decoder, .args = args, .arena = arena.allocator(), .restart = &restart }, Run.go) catch |err| {
        logging.end("{t}", .{err});
        return err;
    };
    if (restart) |argv| {
        // Everything of this one is closed and saved: the version installed takes its place.
        logging.say("session ended: closed to start again", .{});
        const err = std.process.replace(io, .{ .argv = argv });
        std.log.err("{s}: cannot start ({t}); start Bayerz by hand", .{ argv[0], err });
        logging.end("not started again ({t})", .{err});
        return 1;
    }
    logging.end("closed ({d})", .{code});
    return code;
}

/// `run(ctx, false)`, and when the device was lost (a driver's watchdog, a crash: everything
/// made on it gone) `run(ctx, true)`: the edits are on disk, the same photos again on the CPU.
pub fn fallBack(ctx: anytype, comptime run: anytype) @typeInfo(@TypeOf(run)).@"fn".return_type.? {
    return run(ctx, false) catch |err| switch (err) {
        // Said in the window's bar (`gpu_lost`) and on the terminal.
        error.DeviceLost => {
            if (!@import("builtin").is_test) std.log.warn("the GPU stopped (DeviceLost); developing on the CPU", .{});
            return run(ctx, true);
        },
        else => err,
    };
}

/// The graphics card the settings ask for, or the best one when it is not there. A processor
/// posing as a card is none: the CPU's own path does the same work without the detour.
fn openCard(gpa: Allocator, graphics: bz_ui.shell.Graphics) gpu.Context.Error!gpu.Context {
    const wanted: ?gpu.Context.CardId = switch (graphics) {
        .automatic, .off => null,
        .card => |c| .{ .vendor = c.vendor, .device = c.device },
    };
    var ctx = try gpu.Context.init(gpa, .{ .validation = false, .card = wanted });
    errdefer ctx.deinit();
    if (ctx.card().software) return error.NoDevice;
    if (wanted) |id| if (!std.meta.eql(id, ctx.card().id)) std.log.warn("the graphics card chosen in the settings ({x:0>4}:{x:0>4}) is not here; using {s}", .{ id.vendor, id.device, ctx.deviceName() });
    return ctx;
}

/// The darkroom with `args`; on the CPU when `fell_back` (after the GPU was lost), saying so.
/// `restart`: the command to run next (in `restart_arena`), when it ends to start again.
fn session(gpa: Allocator, io: std.Io, env: Env, decoder: []const u8, args: []const []const u8, fell_back: bool, restart_arena: Allocator, restart: *?[]const []const u8) !u8 {
    // An update made meanwhile leaves this version's folder: its decoder is started from there.
    const occupied = bz_dist.install.occupy(io, env.update.exe);
    defer if (occupied) |x| x.close(io);
    var files: std.ArrayList([]const u8) = .empty;
    defer files.deinit(gpa);
    var png: ?[]const u8 = null;
    var png_kind: Png = .fitted;
    var find: []const u8 = "";
    var cpu = fell_back;
    var timings = false;
    var stripes = false;
    var margin: ?f32 = null;
    var strip_size: ?f32 = null;
    var interface_size: ?u32 = null;
    var density: ?bz_ui.Theme.Density = null;
    var side: ?bz_ui.shell.Side = null;
    var frame: ?f32 = null;
    var assess = false;
    var backdrop: ?cv.Backdrop = null;
    var start_tab: usize = 0;
    var start_mask: ?[]const u8 = null;
    var start_open: ?[]const u8 = null;
    var start_shape: ?u8 = null;
    var start_panel = false;
    var start_export = false;
    var place: ?[]const u8 = null;
    var start_timeline = false;
    var start_tool: ?Sidebar.CropMode = null;
    var start_retouch = false;
    var start_match: ?[]const u8 = null;
    var compare: ?cv.Compare = null;
    var scope: ?bz_ui.scopes.Kind = null;
    var memory: u64 = (tiers.Limits{}).budget;
    var tour: ?u64 = null;
    var drag: ?u64 = null;
    var sweep: ?[]const u8 = null;
    var theme: ?bz_ui.Theme.Kind = null;
    var library_view: ?bz_ui.shell.LibraryView = null;
    var filter_line: ?[]const u8 = null;
    var no_names = false;
    var zoom = false;
    var section: ?bz_ui.settings.Section = null;
    var pinned_only: ?bool = null;
    var language: ?bz_ui.shell.LanguageChoice = null;
    var a: usize = 0;
    while (a < args.len) : (a += 1) {
        const arg = args[a];
        if (std.mem.eql(u8, arg, "--cpu")) {
            cpu = true;
        } else if (std.mem.eql(u8, arg, "--timings")) {
            timings = true;
        } else if (std.mem.eql(u8, arg, "--stripes")) {
            stripes = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--margin")) {
            a += 1;
            margin = @floatFromInt(std.fmt.parseInt(u8, args[a], 10) catch return fail());
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--interface-size")) {
            a += 1;
            const v = std.fmt.parseInt(u32, args[a], 10) catch return fail();
            if (std.mem.indexOfScalar(u32, &bz_ui.shell.interface_sizes, v) == null) return fail();
            interface_size = v;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--density")) {
            a += 1;
            density = std.meta.stringToEnum(bz_ui.Theme.Density, args[a]) orelse return fail();
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--sidebar-side")) {
            a += 1;
            side = std.meta.stringToEnum(bz_ui.shell.Side, args[a]) orelse return fail();
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--filmstrip-size")) {
            a += 1;
            const v = std.fmt.parseInt(u16, args[a], 10) catch return fail();
            if (v < bz_ui.shell.strip_min or v > bz_ui.shell.strip_max) return fail();
            strip_size = @floatFromInt(v);
        } else if (std.mem.eql(u8, arg, "--assess")) {
            assess = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--frame")) {
            a += 1;
            const pct = std.fmt.parseInt(u8, args[a], 10) catch return fail();
            if (pct < 1 or pct > 20) return fail();
            frame = @as(f32, @floatFromInt(pct)) / 100;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--backdrop")) {
            a += 1;
            backdrop = std.meta.stringToEnum(cv.Backdrop, args[a]) orelse return fail();
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--compare")) {
            a += 1;
            compare = std.meta.stringToEnum(cv.Compare, args[a]) orelse return fail();
            if (compare == .off) return fail();
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--scope")) {
            a += 1;
            scope = std.meta.stringToEnum(bz_ui.scopes.Kind, args[a]) orelse return fail();
        } else if (std.mem.eql(u8, arg, "--history")) {
            start_tab = 1;
        } else if (std.mem.eql(u8, arg, "--info")) {
            start_tab = 2;
        } else if (std.mem.eql(u8, arg, "--masks")) {
            start_tab = 3;
        } else if (std.mem.eql(u8, arg, "--panel")) {
            start_panel = true;
        } else if (std.mem.eql(u8, arg, "--timeline")) {
            start_timeline = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--place")) {
            a += 1;
            place = args[a];
        } else if (std.mem.eql(u8, arg, "--export")) {
            start_export = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--mask")) {
            a += 1;
            start_mask = args[a];
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--match")) {
            a += 1;
            start_match = args[a];
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--open")) {
            a += 1;
            start_open = args[a];
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--shape")) {
            a += 1;
            start_shape = std.fmt.parseInt(u8, args[a], 10) catch return fail();
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--tool")) {
            a += 1;
            if (std.mem.eql(u8, args[a], "retouch")) {
                start_retouch = true;
            } else start_tool = if (std.mem.eql(u8, args[a], "crop")) .frame else if (std.mem.eql(u8, args[a], "straighten")) .level else return fail();
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--tour")) {
            a += 1;
            tour = @as(u64, std.fmt.parseInt(u32, args[a], 10) catch return fail()) * std.time.ns_per_ms;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--drag")) {
            a += 1;
            drag = @as(u64, std.fmt.parseInt(u32, args[a], 10) catch return fail()) * std.time.ns_per_ms;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--drag-sweep")) {
            a += 1;
            sweep = args[a];
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--memory")) {
            a += 1;
            const mib = std.fmt.parseInt(u32, args[a], 10) catch return fail();
            memory = @as(u64, mib) << 20;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--language")) {
            a += 1;
            language = if (std.mem.eql(u8, args[a], "auto")) .automatic else if (std.mem.eql(u8, args[a], "en")) .english else if (std.mem.eql(u8, args[a], "it")) .italian else return fail();
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--filter")) {
            a += 1;
            filter_line = args[a];
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--library-view")) {
            a += 1;
            library_view = std.meta.stringToEnum(bz_ui.shell.LibraryView, args[a]) orelse return fail();
        } else if (std.mem.eql(u8, arg, "--no-names")) {
            no_names = true;
        } else if (std.mem.eql(u8, arg, "--zoom")) {
            zoom = true;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--section")) {
            a += 1;
            section = std.meta.stringToEnum(bz_ui.settings.Section, args[a]) orelse return fail();
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--find")) {
            a += 1;
            find = args[a];
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--folders")) {
            a += 1;
            pinned_only = (std.meta.stringToEnum(settings.Folders, args[a]) orelse return fail()) == .pinned;
        } else if (a + 1 < args.len and std.mem.eql(u8, arg, "--theme")) {
            a += 1;
            theme = std.meta.stringToEnum(bz_ui.Theme.Kind, args[a]) orelse return fail();
        } else if (a + 1 < args.len and std.mem.startsWith(u8, arg, "--png")) {
            png_kind = if (std.mem.eql(u8, arg, "--png")) .fitted else if (std.mem.eql(u8, arg, "--png-plain")) .plain else if (std.mem.eql(u8, arg, "--png-100")) .at_100 else if (std.mem.eql(u8, arg, "--png-library")) .library else if (std.mem.eql(u8, arg, "--png-viewer")) .viewer else if (std.mem.eql(u8, arg, "--png-compare")) .compare else if (std.mem.eql(u8, arg, "--png-opening")) .opening else if (std.mem.eql(u8, arg, "--png-cold")) .cold else if (std.mem.eql(u8, arg, "--png-menu")) .menu else if (std.mem.eql(u8, arg, "--png-rename")) .rename else if (std.mem.eql(u8, arg, "--png-tags")) .tags else if (std.mem.eql(u8, arg, "--png-settings")) .settings else if (std.mem.eql(u8, arg, "--png-filmstrip")) .filmstrip else if (std.mem.eql(u8, arg, "--png-exports")) .exports else if (std.mem.eql(u8, arg, "--png-commands")) .commands else if (std.mem.eql(u8, arg, "--png-history")) .history else if (std.mem.eql(u8, arg, "--png-updates")) .updates else if (std.mem.eql(u8, arg, "--png-report")) .report else if (std.mem.eql(u8, arg, "--png-export-batch")) .export_batch else return fail();
            a += 1;
            png = args[a];
        } else if (arg.len > 0 and arg[0] != '-') {
            try files.append(gpa, arg);
        } else return fail();
    }
    if (png != null and png_kind != .library and png_kind != .menu and png_kind != .rename and png_kind != .tags and png_kind != .viewer and png_kind != .compare and png_kind != .settings and png_kind != .exports and png_kind != .export_batch and png_kind != .updates and png_kind != .report and files.items.len == 0) return fail();

    logging.showDetail(timings);
    // A window's session, not a picture written for a test.
    if (png == null) if (env.state_dir) |dir| logging.begin(io, dir);
    if (png == null) inMenu(gpa, io, env.update);

    var pool = try isolate.Pool.init(gpa, io, .{ .argv = &.{ decoder, "--serve" }, .size = 1 });
    defer pool.deinit();
    var camera_pool = try isolate.Pool.init(gpa, io, .{ .argv = &.{ decoder, "--serve" }, .size = 1 });
    defer camera_pool.deinit();

    // The Library's own helper: scans never wait for a photo being opened, nor make it wait.
    var library_pool = try isolate.Pool.init(gpa, io, .{ .argv = &.{ decoder, "--serve" }, .size = 1 });
    defer library_pool.deinit();
    // A picture written for a test keeps no index.
    var places = try Places.init(gpa, io, if (png == null) env.data_dir else null);
    defer places.deinit();
    // The thumbnails' helpers: several RAWs decoded at once.
    var thumb_pool = try isolate.Pool.init(gpa, io, .{ .argv = &.{ decoder, "--serve" }, .size = Thumbnails.chunk });
    defer thumb_pool.deinit();
    if (place) |f| {
        const real = std.Io.Dir.cwd().realPathFileAlloc(io, f, gpa) catch return fail();
        defer gpa.free(real);
        switch (try places.add(real)) {
            .added, .already => {},
            .refused => return fail(),
        }
        // For a picture, the place read in full first, here.
        if (png != null) {
            try places.start(.{ .pool = &library_pool });
            while (places.busy()) {
                _ = try places.step();
                try std.Io.sleep(io, .fromMilliseconds(2), .awake);
            }
        }
    }

    // The settings kept between runs (not for a PNG: those show the defaults): read before the
    // graphics card they choose.
    var keeper: ?Keeper = null;
    defer if (keeper) |*k| k.deinit(gpa);
    if (png == null) if (env.config_dir) |dir| if (dir.len > 0 and dir[0] == '/') {
        keeper = try Keeper.open(gpa, io, dir);
    };
    const graphics: bz_ui.shell.Graphics = if (keeper) |k| k.keeper.file.graphics else .automatic;
    var cpu_why: ?bz_ui.shell.CpuWhy = if (fell_back) .stopped else if (cpu) .asked else if (graphics == .off) .off else null;
    var context: ?gpu.Context = if (cpu_why != null) null else openCard(gpa, graphics) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => none: {
            std.log.warn("no graphics card to use ({t}); developing on the CPU", .{err});
            cpu_why = .none;
            break :none null;
        },
    };
    defer if (context) |*ctx| ctx.deinit();
    var developer = try Developer.init(gpa, io, if (context) |*ctx| ctx else null);
    defer developer.deinit();
    // After the context: its developer goes before the context does.
    const thumb_dir = if (png == null) (if (env.cache_dir) |c| try std.fs.path.join(gpa, &.{ c, "thumbs" }) else null) else null;
    defer if (thumb_dir) |d| gpa.free(d);
    var thumbnails = try Thumbnails.init(gpa, io, thumb_dir);
    defer thumbnails.deinit();
    // The exports' own helper, and the queue a quit left (not for a picture).
    var export_pool = try isolate.Pool.init(gpa, io, .{ .argv = &.{ decoder, "--serve" }, .size = 1 });
    defer export_pool.deinit();
    var exports = try Exports.init(gpa, io, if (png == null) env.data_dir else null, if (env.home) |h| (if (h.len > 0 and h[0] == '/') h else null) else null);
    defer exports.deinit();

    var app: App = .{
        .gpa = gpa,
        .io = io,
        .env = env,
        .shell = .init(gpa),
        .developer = &developer,
        .pool = &pool,
        .camera_pool = &camera_pool,
        .library = .init(gpa, io),
        .filters = try .init(gpa, io, if (png == null) env.data_dir else null),
        .sources = try .init(gpa, io, if (png == null) env.data_dir else null),
        .viewer = .init(gpa),
        .places = &places,
        .thumbnails = &thumbnails,
        .export_queue = &exports,
        .timings = timings,
        .start_tab = start_tab,
        .start_mask = start_mask,
        .start_open = start_open,
        .start_shape = start_shape,
        .start_panel = start_panel,
        .start_tool = start_tool,
        .start_retouch = start_retouch,
        .start_match = start_match,
        .limits = .{ .budget = memory },
        .opening = .{ .io = io },
        .developing = .{ .io = io },
        .filing = .{ .io = io },
        .pair_times = .init(gpa, io),
        .rating = .{ .io = io },
        .updates = .init(gpa, io, env.update, core.version),
        .report = .{ .gpa = gpa },
        .drag = if (drag) |every| .{ .every = every } else null,
    };
    defer app.deinit();
    if (sweep) |sw| if (app.drag) |*d| d.sweep(sw) catch return fail();
    // A folder given opens in the Library rather than as a photo; the first one is shown.
    var folder_given: ?[]const u8 = null;
    {
        var i: usize = 0;
        while (i < files.items.len) {
            if (isFolder(io, files.items[i])) {
                const f = files.orderedRemove(i);
                if (folder_given == null) folder_given = f;
            } else i += 1;
        }
    }
    // The Library starts in the folder given, else the first photo's folder, else where the
    // program was started (the home folder when that is the root, as from a desktop's
    // launcher).
    if (folder_given == null) folder_given = place;
    if (folder_given) |f| {
        const real = try std.Io.Dir.cwd().realPathFileAlloc(io, f, gpa);
        defer gpa.free(real);
        try app.library.open(real);
    } else {
        const real = if (files.items.len > 0) std.Io.Dir.cwd().realPathFileAlloc(io, files.items[0], gpa) catch null else null;
        defer if (real) |x| gpa.free(x);
        const cwd = try std.process.currentPathAlloc(io, gpa);
        defer gpa.free(cwd);
        const home = if (env.home) |h| (if (h.len > 0 and h[0] == '/') h else null) else null;
        const folder = if (real) |x| std.fs.path.dirname(x) orelse "/" else if (std.mem.eql(u8, cwd, "/")) home orelse cwd else cwd;
        try app.library.open(folder);
    }
    if (start_timeline) try app.refreshTimeline();
    app.shell.version = core.version;
    app.shell.log_folder = env.state_dir orelse "";
    app.shell.backend = if (context == null) .cpu else .gpu;
    if (cpu_why) |why| app.shell.cpu_why = why;
    if (context) |*ctx| app.shell.device = ctx.deviceName();
    if (context == null) logging.say("developing on the processor", .{}) else logging.say("graphics card: {s}", .{app.shell.device});
    // The settings kept, then the command's options over them, for this run.
    if (keeper) |*k| k.keeper.file.apply(&app.shell);
    app.shell.graphics_started = graphics;
    // A PNG speaks English unless asked otherwise, whatever the locale.
    if (png == null) app.shell.system_language = env.language;
    if (language) |l| app.shell.language = l;
    if (theme) |t| app.shell.setTheme(t);
    if (library_view) |v| app.shell.library_view = v;
    if (no_names) app.shell.library_names = false;
    app.png_zoom = zoom;
    app.png_section = section;
    app.png_find = find;
    if (pinned_only) |on| app.shell.pinned_only = on;
    if (filter_line) |line| {
        const f = try bz_library.filter.read(gpa, line);
        app.filters.filter.deinit(gpa);
        app.filters.filter = f;
        app.filters.search.set(f.text.items);
    }
    if (stripes) app.shell.stripes = true;
    if (margin) |m| app.shell.margin = m;
    if (strip_size) |v| app.shell.strip_size = v;
    if (interface_size) |v| app.shell.interface_size = v;
    if (density) |v| app.shell.density = v;
    if (side) |v| app.shell.sidebar_side = v;
    if (frame) |fr| app.shell.frame = fr;
    if (backdrop) |b| app.shell.backdrop = b;
    app.shell.assess = assess;
    if (compare) |m| app.png_compare = m;
    if (scope) |k| app.shell.scope = k;
    if (scope) |k| app.library_scope = k;
    // The Library opens on its sidebar's Info tab.
    app.library_info = start_tab == 2;
    if (keeper) |*k| k.keeper.start = .of(&app.shell);
    // The presets too, the exports' and the modules' (not for a PNG).
    if (png == null) {
        try app.loadPresets();
        try app.loadOwnPresets();
    }
    app.export_window.open = start_export and files.items.len > 0;
    if (fell_back) app.say_notice(.gpu_lost);
    if (logging.current()) |l| app.report.look(io, l.dir);
    // Each file has its tab at once; the photos are read after, one at a time.
    for (files.items) |f| try app.open(f);
    // The first photo's tab shown, else the Library.
    app.shell.tabs.activate(app.shell.tabs.keyAt(1) orelse bz_ui.shell.library);

    const regular = try font.Font.init(font.plex.regular);
    const semibold = try font.Font.init(font.plex.semibold);
    const faces = [2]Renderer.Face{ .{ .font = &regular, .id = 0 }, .{ .font = &semibold, .id = 1 } };
    const fonts: Ui.Fonts = .{ .regular = &regular, .semibold = &semibold };

    try app.refreshListing();
    if (png) |out| {
        if (png_kind == .opening) {
            // All read but the last, whose tab is shown while it is being read.
            while (app.pending.items.len > 1) {
                var t = app.openingTask(app.pending.orderedRemove(0));
                t.run();
                try app.arrived(t);
            }
            // A folder only (the Library): no tab being read.
            if (app.pending.items.len == 0) return 1;
            app.shell.tabs.activate(app.pending.items[0].key);
            return writePng(gpa, io, fonts, faces, &app, out, png_kind);
        }
        try app.openAll();
        if (png_kind == .library or png_kind == .viewer or png_kind == .compare or png_kind == .menu or png_kind == .rename or png_kind == .tags or png_kind == .settings or png_kind == .exports or png_kind == .export_batch or png_kind == .updates or png_kind == .report or (png_kind == .commands and app.photos.count() == 0)) {
            app.shell.tabs.activate(bz_ui.shell.library);
            // The thumbnails all made first, here.
            try thumbnails.start(.{ .pool = &thumb_pool }, if (context) |*ctx| ctx else null);
            // The list as the window will show it: filtered, its series stacked.
            try app.settlePairs(&library_pool);
            _ = try app.serviceThumbnails();
            if (png_kind == .viewer or png_kind == .compare) {
                const first = Viewer.end(&app.library, false) orelse return 1;
                app.library.choose(first);
                // Compared: the first four photos picked.
                if (png_kind == .compare) app.library.extend(@min(first + 3, app.library.entries.items.len - 1), false);
                app.library.selected = first;
                try app.startViewing();
                app.viewer.motion = null;
                app.viewer.info = start_tab == 2;
                if (!app.viewing) return 1;
            }
            // The first photo chosen, its shooting data in the bar.
            if (png_kind == .library or png_kind == .commands) if (Viewer.end(&app.library, false)) |i| app.library.choose(i);
            while (thumbnails.busy()) {
                if (!try thumbnails.step()) try std.Io.sleep(io, .fromMilliseconds(2), .awake);
            }
        } else if (app.photos.count() == 0 and !(png_kind == .plain and app.failures.count() > 0)) return 1;
        if (png_kind == .filmstrip) {
            // The Library's thumbnails made first, for the strip under the photo.
            app.shell.filmstrip = true;
            try thumbnails.start(.{ .pool = &thumb_pool }, if (context) |*ctx| ctx else null);
            try app.settlePairs(&library_pool);
            _ = try app.serviceThumbnails();
            while (thumbnails.busy()) {
                if (!try thumbnails.step()) try std.Io.sleep(io, .fromMilliseconds(2), .awake);
            }
        }
        return writePng(gpa, io, fonts, faces, &app, out, png_kind);
    }
    try app.opening.start();
    try app.developing.start();
    try app.filing.start();
    try app.pair_times.start(.{ .pool = &library_pool });
    try app.rating.start();
    try app.updates.lane.start();
    if (png == null) try places.start(.{ .pool = &library_pool });
    try thumbnails.start(.{ .pool = &thumb_pool }, if (context) |*ctx| ctx else null);
    try exports.start(.{ .pool = &export_pool }, if (context) |*ctx| ctx else null);

    const wayland_env: platform.wayland.Env = .{ .wayland_display = env.wayland_display, .xdg_runtime_dir = env.xdg_runtime_dir };
    var ui: Ui = .init(gpa, fonts, try .fromLogical(1280, 820, .one), .{});
    defer ui.deinit();
    const window = try platform.wayland.Window.open(gpa, wayland_env, .{ .title = "Bayerz", .width = 1280, .height = 820 });
    defer window.deinit();
    // The threads that wake the window end before it does.
    defer app.stopThreads();
    var zoom_layer: platform.Zoom = .{ .under = window.platform(), .percent = app.shell.interface_size };
    const p = zoom_layer.platform();
    app.window = p;
    app.opening.setWake(p);
    app.developing.setWake(p);
    app.filing.setWake(p);
    app.pair_times.lane.setWake(p);
    app.rating.setWake(p);
    app.updates.lane.setWake(p);
    places.lane.setWake(p);
    places.watching.setWake(p);
    thumbnails.lane.setWake(p);
    exports.lane.setWake(p);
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
    var tour_at: ?u64 = if (tour) |t| p.now() + t else null;
    var tour_step: usize = 0;
    var click: Click = .{};
    while (!app.quit) {
        if (tour_at) |at| if (p.now() >= at) {
            const photos = app.shell.tabs.count() - 1;
            tour_step += 1;
            if (photos == 0 or tour_step > 2 * photos) break;
            app.shell.tabs.activate(app.shell.tabs.keyAt(1 + tour_step % photos).?);
            ui.requestFrame();
            if (app.timings) click.released(p.now(), ready);
            tour_at = p.now() + tour.?;
        };
        if (app.drag) |*d| {
            if (try dragStep(&app, d, p.now())) ui.requestFrame();
            if (d.done) break;
        }
        if (zoom_layer.percent != app.shell.interface_size) {
            // The pointer stays where it is on the screen.
            const before = ui.geometry.scale.factor();
            zoom_layer.percent = app.shell.interface_size;
            ui.geometry = p.windowGeometry();
            const moved = before / ui.geometry.scale.factor();
            if (ui.pointer) |*at| at.* = .{ .x = at.x * moved, .y = at.y * moved };
            ui.requestFrame();
        }
        logging.setDetailed(app.shell.detailed_log);
        app.timings = timings or app.shell.detailed_log and logging.current() != null;
        var turn = p.now();
        const served = app.service() catch |err| switch (err) {
            error.OutOfMemory, error.DeviceLost => return err,
            else => {
                std.log.err("cannot develop ({t})", .{err});
                return 1;
            },
        };
        lap(app.timings, p, &turn, "service");
        if (served) ui.requestFrame();
        // A few frames per turn at most: something asking for frames for ever still lets the
        // window read its events and show what it drew.
        var frames: usize = 0;
        ui.turn();
        while (frames < max_frames_per_turn and ui.needsFrame(p.now())) : (frames += 1) {
            ui.animate = !app.shell.reduce_motion;
            try ui.begin(p.now());
            if (app.active()) |ph| ph.sidebar.held = if (app.drag) |d| d.at != null and d.released == null and !d.done else false;
            try app.build(&ui);
            const out = try ui.end();
            p.setChrome(&bz_ui.shell.chrome(&ui, &app.shell));
            if (app.command) |c| {
                app.command = null;
                switch (c) {
                    .minimize => p.windowAction(.minimize),
                    .toggle_maximize => p.windowAction(.toggle_maximize),
                    .quit => app.quit = true,
                    .documentation => app.openDocumentation(),
                    // Done as they are asked, in `build`.
                    .open, .check_updates, .report, .new_tab, .closed, .export_photo, .export_queue => {},
                }
            }
            if (out.changed) unshown = true;
            if (out.cursor != cursor) {
                cursor = out.cursor;
                p.setCursor(cursor);
            }
            if (app.titled != app.shell.tabs.active) {
                app.titled = app.shell.tabs.active;
                p.setTitle(app.activeName() orelse "Bayerz") catch {};
            }
            if (keeper) |*k| if (ui.active == .none) k.keep(io, &app.shell);
            if (app.quit) break;
            // A tab closed or a photo asked for: done before the next frame.
            if (app.queued()) break;
        }
        if (app.timings) app.in_use.note(&app);
        lap(app.timings, p, &turn, "build");
        if (app.timings) click.built(unshown, app.queued());
        if (unshown and ready) {
            r.setPhotos(developer.photos());
            if (presenter) |*pr| {
                // The developing lane's batches wait while the frame is made.
                context.?.locks.frame.begin();
                defer context.?.locks.frame.end();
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
            if (app.timings) click.shown(p.now(), if (presenter) |*pr| pr.timing else .{});
        }
        if (app.quit) break;
        lap(app.timings, p, &turn, "present");
        if (app.queued()) continue;
        // One view at a time on the developing lane, which wakes the window when done.
        if (!app.developing.busy()) if (try nextJob(&app, &ui, p.now())) |job| app.developing.give(try task(&app, job));
        lap(app.timings, p, &turn, "next job");
        const timeout: ?u64 = if (unshown and !ready) null else blk: {
            const t = ui.timeout(p.now());
            // Waiting for the view to settle.
            const q = if (app.active()) |ph| ph.canvas.quiet_from else 0;
            const tick = if (q > p.now()) @min(t orelse std.math.maxInt(u64), q - p.now()) else t;
            const drag_at = if (app.drag) |d| d.at else null;
            const at = tour_at orelse drag_at orelse break :blk tick;
            break :blk @min(tick orelse std.math.maxInt(u64), at -| p.now());
        };
        const batch = try p.wait(&buf, timeout);
        for (batch.events) |e| switch (e.kind) {
            .frame_ready => {
                ready = true;
                if (app.timings) click.frameReady(e.time, unshown);
            },
            .pointer_button => |b| if (app.timings and !b.pressed) click.released(e.time, ready),
            else => {},
        };
        turn = p.now();
        try ui.feed(batch.events);
        lap(app.timings, p, &turn, "feed");
    }
    if (keeper) |*k| k.keep(io, &app.shell);
    if (app.restart) restart.* = app.restartCommand(restart_arena) catch |err| blk: {
        std.log.warn("cannot start again ({t})", .{err});
        break :blk null;
    };
    return 0;
}

/// The detailed log's lines on what is used: written when it changes.
const InUse = struct {
    const Place = enum { library, viewer, settings, photo, opening };

    place: ?Place = null,
    exporting: bool = false,
    module: ?sidebar_mod.Key = null,
    tool: ?sidebar_mod.Key = null,
    panel: ?sidebar_mod.Key = null,
    crop: ?Sidebar.CropMode = null,
    retouching: bool = false,

    fn note(u: *InUse, app: *App) void {
        const sh = &app.shell;
        const place: Place = if (sh.tabs.active == bz_ui.shell.library) (if (app.viewing) .viewer else .library) else if (sh.showsSettings()) .settings else if (app.active() != null) .photo else .opening;
        if (u.place != place) {
            detail.info("use: {t}", .{place});
            u.place = place;
        }
        if (u.exporting != app.export_window.open) {
            u.exporting = app.export_window.open;
            detail.info("use: export window {s}", .{if (u.exporting) "opened" else "closed"});
        }
        const photo = app.active() orelse return;
        const s = &photo.sidebar;
        key("module", &u.module, s.focus);
        key("tool", &u.tool, s.tool);
        key("mask panel", &u.panel, s.panel);
        if (u.crop != s.cropping) {
            u.crop = s.cropping;
            if (u.crop) |m| detail.info("use: crop ({t})", .{m}) else detail.info("use: crop closed", .{});
        }
        if (u.retouching != s.retouching) {
            u.retouching = s.retouching;
            detail.info("use: retouching {s}", .{if (u.retouching) "on" else "off"});
        }
    }

    fn key(what: []const u8, was: *?sidebar_mod.Key, is: ?sidebar_mod.Key) void {
        const same = if (was.*) |a| (if (is) |b| a.eql(b) else false) else is == null;
        if (same) return;
        was.* = is;
        if (is) |k| detail.info("use: {s} {s}", .{ what, k.slice() }) else detail.info("use: {s} closed", .{what});
    }
};

/// How long the bar says an export is done.
const export_shown_ns = 8 * std.time.ns_per_s;

/// The most frames built in one turn of the window before its events are read again.
const max_frames_per_turn = 16;

/// `--timings`: a part of the window's turn over 10 ms, logged (it delays what is shown).
fn lap(on: bool, p: platform.Platform, t: *u64, what: []const u8) void {
    const n = p.now();
    if (on and n - t.* > 10 * std.time.ns_per_ms) detail.info("slow turn: {s} {d:.1} ms", .{ what, Drag.ms(n - t.*) });
    t.* = n;
}

/// `--timings`: how soon a click's frame is handed to the compositor and then shown, with
/// what it waited for (the compositor's frame, the buffer, the GPU).
const Click = struct {
    at: ?u64 = null,
    /// Ready for a frame when the click came, or when it became so.
    ready_at: ?u64 = null,
    /// The frame handed over; waiting for the compositor to show it.
    handed: ?u64 = null,

    fn released(c: *Click, time: u64, ready: bool) void {
        c.* = .{ .at = time, .ready_at = if (ready) time else null };
    }

    /// Frames were built after the click: none changed and nothing waits to be done, so what
    /// is shown next is not the click's (a tooltip, a thumbnail made meanwhile).
    fn built(c: *Click, unshown: bool, pending: bool) void {
        if (c.at == null or c.handed != null or unshown or pending) return;
        detail.info("click: nothing to show", .{});
        c.* = .{};
    }

    fn frameReady(c: *Click, time: u64, unshown: bool) void {
        if (c.handed) |h| {
            const at = c.at.?;
            detail.info("click: shown by the compositor {d:.1} ms after the click ({d:.1} after handed over)", .{ Drag.ms(time - at), Drag.ms(time - h) });
            c.* = .{};
            return;
        }
        if (c.at != null and c.ready_at == null and unshown) c.ready_at = time;
    }

    fn shown(c: *Click, now: u64, t: present.Presenter.Timing) void {
        const at = c.at orelse return;
        if (c.handed != null) return;
        c.handed = now;
        const waited = if (c.ready_at) |r| r - at else 0;
        detail.info("click: frame handed over in {d:.1} ms (waited for the compositor's frame {d:.1}, buffer {d:.1}, gpu {d:.1}, commit {d:.1})", .{ Drag.ms(now - at), Drag.ms(waited), Drag.ms(t.wait), Drag.ms(t.gpu), Drag.ms(t.present) });
    }
};

/// The settings file of a window: read once, written when a setting changes, and when that
/// fails said once.
const Keeper = struct {
    path: []const u8,
    keeper: settings.Keeper,
    said: bool = false,

    fn open(gpa: Allocator, io: std.Io, dir: []const u8) !Keeper {
        const path = try std.fs.path.join(gpa, &.{ dir, settings.file_name });
        errdefer gpa.free(path);
        var file: settings.Settings = .{};
        var frozen = false;
        switch (try settings.load(gpa, io, std.Io.Dir.cwd(), path)) {
            .none => {},
            .read => |r| {
                file = r.read.settings;
                if (r.read.refused) |why| std.log.warn("{s}, line {d}: {s}; that setting left at its default", .{ path, r.line, why.reason });
                if (r.read.newer) {
                    frozen = true;
                    std.log.warn("{s}: written by a newer Bayerz; what this one knows is used, the file is not written over", .{path});
                }
            },
            .failed => |f| if (!settings.replaceable(f.err)) {
                frozen = true;
                std.log.warn("{s}: {s} ({t}); the default settings, the file not written over", .{ path, f.why.reason, f.err });
            } else if (f.line > 0)
                std.log.warn("{s}, line {d}: {s} ({t}); the default settings, the file replaced when one is changed", .{ path, f.line, f.why.reason, f.err })
            else
                std.log.warn("{s}: {s} ({t}); the default settings, the file replaced when one is changed", .{ path, f.why.reason, f.err }),
        }
        var k: settings.Keeper = .init(file, file);
        k.frozen = frozen;
        return .{ .path = path, .keeper = k };
    }

    fn deinit(k: *Keeper, gpa: Allocator) void {
        gpa.free(k.path);
    }

    /// Writes the settings when the window's differ from the file's.
    fn keep(k: *Keeper, io: std.Io, shell: *const bz_ui.shell.Shell) void {
        const due = k.keeper.due(.of(shell)) orelse return;
        // Tried once per change: a folder that refuses is not asked again on every frame.
        k.keeper.written(due);
        settings.save(io, std.Io.Dir.cwd(), k.path, due) catch |err| {
            if (!k.said) std.log.warn("{s}: cannot save the settings ({t})", .{ k.path, err });
            k.said = true;
        };
    }
};

fn fail() u8 {
    std.log.err("usage: bayerz darkroom " ++ usage, .{});
    return 2;
}

/// Whether `path` names a folder (a link to one included).
pub fn isFolder(io: std.Io, path: []const u8) bool {
    const st = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    return st.kind == .directory;
}

/// One frame of the darkroom drawn on the CPU in a PNG, 1280 × 820: fitted with before and after and
/// the clipping shown, at 100 % around the centre, or the Library.
fn writePng(gpa: Allocator, io: std.Io, fonts: Ui.Fonts, faces: [2]Renderer.Face, app: *App, path: []const u8, kind: Png) !u8 {
    const width = 1280;
    const height = 820;
    var ui: Ui = .init(gpa, fonts, platform.Zoom.zoomed(try .fromLogical(width, height, .one), app.shell.interface_size), .{});
    defer ui.deinit();
    var now: u64 = 0;
    try settle(&ui, app, now);
    if (app.active()) |photo| {
        const c = &photo.canvas;
        if (kind == .history) photo.sidebar.tab = 1;
        switch (kind) {
            .at_100 => c.toggleZoom(.{ @as(f64, @floatFromInt(c.viewport[0])) / 2, @as(f64, @floatFromInt(c.viewport[1])) / 2 }),
            .fitted => {
                c.compare = app.png_compare;
                c.split_at = 0.4;
                c.highlights = true;
                c.shadows = true;
            },
            .plain, .library, .viewer, .compare, .opening, .cold, .menu, .rename, .tags, .settings, .filmstrip, .exports, .export_batch, .commands, .history, .updates, .report => {},
        }
    }
    ui.requestFrame();
    try settle(&ui, app, now);
    if (kind == .menu or kind == .rename or kind == .tags) {
        // The first photo chosen (the next two picked too for the menu), then its menu or
        // the rename sheet.
        const lib = &app.library;
        const first = Viewer.end(lib, false) orelse return 1;
        lib.choose(first);
        if (kind == .tags) {
            lib.extend(@min(first + 3, lib.entries.items.len - 1), false);
            lib.selected = first;
            try app.openTags(ui.arena(), try lib.pickedFrames(ui.arena()));
        } else if (kind == .menu) {
            lib.extend(@min(first + 2, lib.entries.items.len - 1), false);
            lib.selected = first;
            try app.menuAtChosen(&ui);
        } else try app.startRename();
        ui.requestFrame();
        try settle(&ui, app, now);
        ui.requestFrame();
        try settle(&ui, app, now);
    }
    if (kind == .exports or kind == .export_batch) {
        // Exports as they would stand part way: 12 of 40 finished, 2 of them failed; their
        // panel open. Or the export window on three photos picked.
        const lib = &app.library;
        const first = Viewer.end(lib, false) orelse return 1;
        lib.choose(first);
        lib.extend(@min(first + 2, lib.entries.items.len - 1), false);
        lib.selected = first;
        if (kind == .exports) {
            const xq = app.export_queue;
            const a = ui.arena();
            var fake: [28][]const u8 = undefined;
            for (&fake, 0..) |*f, i| f.* = try std.fmt.allocPrint(a, "/photos/2026-12-20/P12200{d:0>3}.ORF", .{i + 13});
            _ = try xq.add(.{}, .srgb, try lib.pickedFrames(a));
            _ = try xq.add(.{}, .srgb, fake[3..]);
            xq.asked = 40;
            xq.finished = 12;
            xq.failed = 2;
            for ([_][]const u8{ "/photos/P1220004.ORF", "/photos/P1220009.ORF" }, [_]Exports.Why{ .unreadable, .{ .missing = error.FileNotFound } }) |p, why|
                try xq.failures.append(gpa, .{ .path = try gpa.dupe(u8, p), .why = why });
            xq.last_file = try gpa.dupe(u8, "/home/me/Pictures/export/P1220012.jpg");
            app.export_panel = true;
        } else app.openLibraryExport();
        ui.requestFrame();
        try settle(&ui, app, now);
        ui.requestFrame();
        try settle(&ui, app, now);
    }
    if (kind == .commands) {
        app.shell.palette.show();
        app.shell.palette.edit.set(app.png_find);
        app.shell.palette.edit.all = false;
        ui.requestFrame();
        try settle(&ui, app, now);
        ui.requestFrame();
        try settle(&ui, app, now);
    }
    if (kind == .updates) {
        // A version after this one, what is new in it.
        const next_one: bz_dist.release.Version = .{ .major = 9, .minor = 0, .patch = 0 };
        const u = &app.updates;
        u.latest = .{ .sums_text = try gpa.dupe(u8, ""), .archive = .{ .version = next_one, .name = "", .digest = @splat(0) }, .order = .gt };
        u.news = try updating.News.read(gpa, updating.sample, u.version, next_one);
        u.installed = .{};
        for ([_][]const u8{ u.version, "0.13.0" }, [_][]u8{ &u.installed.?.current_buf, &u.installed.?.previous_buf }, [_]*usize{ &u.installed.?.current_len, &u.installed.?.previous_len }) |v, b, n| {
            @memcpy(b[0..v.len], v);
            n.* = v.len;
        }
        u.source.exe = "/bayerz/versions/" ++ core.version ++ "/bayerz";
        app.shell.sheet = .updates;
        ui.requestFrame();
        try settle(&ui, app, now);
        ui.requestFrame();
        try settle(&ui, app, now);
    }
    if (kind == .report) {
        // Offered under the bars, then the report itself over it.
        app.report.offering = true;
        app.report.noted = true;
        try app.report.take(crash_report.sample, "/home/ada", "ada", .crash);
        app.shell.sheet = .report;
        ui.requestFrame();
        try settle(&ui, app, now);
        ui.requestFrame();
        try settle(&ui, app, now);
    }
    if (kind == .settings) {
        try app.shell.openSettings();
        if (app.png_section) |x| app.shell.section = x;
        ui.requestFrame();
        try settle(&ui, app, now);
        ui.requestFrame();
        try settle(&ui, app, now);
    }
    if (kind == .viewer or kind == .compare) {
        // The photos made at the view's size; then, with `--zoom`, looked at a while (their
        // 1:1 pictures made ahead) and at 1:1 around the middle.
        for (0..@as(usize, if (app.png_zoom) 3 else 1)) |round| {
            if (round > 0) {
                if (round == 1) now += std.time.ns_per_s else app.viewer.zoom = .{ .on = true };
                std.log.info("viewer: {s}", .{if (round == 1) "looked at a second" else "1:1 asked"});
                ui.requestFrame();
                try settle(&ui, app, now);
            }
            while (app.thumbnails.busy()) {
                if (!try app.thumbnails.step()) try std.Io.sleep(io, .fromMilliseconds(2), .awake);
            }
            ui.requestFrame();
            try settle(&ui, app, now);
        }
    }
    var developed: u32 = 0;
    if (kind == .cold) {
        // Each photo shown and developed in turn (a thumbnail each), then all let go: the
        // first shown again, from its thumbnail.
        const keys = try gpa.dupe(u64, app.photos.keys());
        defer gpa.free(keys);
        for (keys) |k| {
            app.shell.tabs.activate(k);
            developed += try developAll(&ui, app, &now);
        }
        app.limits.warm = 0;
        app.shell.tabs.activate(bz_ui.shell.library);
        _ = try app.tier();
        app.shell.tabs.activate(keys[0]);
        ui.requestFrame();
        try settle(&ui, app, now);
    } else developed += try developAll(&ui, app, &now);
    if (kind == .history) {
        // The pointer rests on the third row under the changes' heading.
        const heading = ui.say(.history_changes);
        for (ui.packet()) |d| if (d == .text and std.mem.eql(u8, d.text.s, heading)) {
            const f = ui.geometry.scale.factor();
            const x = d.text.x / f + 40;
            const y = d.text.y / f + 78;
            try ui.feed(&.{.{ .time = now, .kind = .{ .pointer_motion = .{ .pos = .{ .x = x, .y = y } } } }});
            break;
        };
        try settle(&ui, app, now);
        now += std.time.ns_per_s;
        developed += try developAll(&ui, app, &now);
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
    if (kind == .cold) {
        // Shown from cold: read again, then its preview.
        const start: std.Io.Timestamp = .now(io, .awake);
        _ = try app.tier();
        try app.openAll();
        const read_ns = start.durationTo(.now(io, .awake)).nanoseconds;
        const more = try developAll(&ui, app, &now);
        const ns = start.durationTo(.now(io, .awake)).nanoseconds;
        if (app.active() == null or app.active().?.decoded == null or more == 0) return 1;
        std.log.info("cold → shown: {d:.0} ms (read {d:.0} ms, {d} develops)", .{ @as(f64, @floatFromInt(ns)) / 1e6, @as(f64, @floatFromInt(read_ns)) / 1e6, more });
    }
    return 0;
}

/// Develops what the photo shown asks for, on this thread; how many views.
fn developAll(ui: *Ui, app: *App, now: *u64) !u32 {
    var developed: u32 = 0;
    ui.requestFrame();
    try settle(ui, app, now.*);
    // Past the wait after the viewport is first seen.
    _ = try next(app, ui, now.*);
    now.* += cv.settle_ns;
    while (try nextJob(app, ui, now.*)) |job| : (developed += 1) {
        try developNow(app, job);
        ui.requestFrame();
        now.* += 1;
        try settle(ui, app, now.*);
    }
    return developed;
}

fn settle(ui: *Ui, app: *App, now: u64) !void {
    var n: u32 = 0;
    while (ui.needsFrame(now) and n < 32) : (n += 1) {
        try ui.begin(now);
        if (app.active()) |p| p.sidebar.held = false;
        try app.build(ui);
        _ = try ui.end();
    }
}
