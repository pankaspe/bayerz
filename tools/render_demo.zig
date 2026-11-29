//! The renderer to look at and time: a mock of the darkroom (a top bar, a picture, a sidebar of
//! sliders, a histogram) drawn by `bz_render`, on the GPU into the presenter's buffers or on
//! the CPU. `--cpu` draws on the CPU; `--png FILE` writes one CPU frame and opens no window;
//! `--frames N` animates the sliders for N frames and prints what a frame cost;
//! `--light` uses a light grey.

const std = @import("std");
const font = @import("bz_font");
const codec = @import("bz_codec");
const platform = @import("bz_platform");
const gpu = @import("bz_gpu");
const present = @import("bz_present");
const render = @import("bz_render");
const Renderer = render.Renderer;

const usage = "usage: render-demo [--cpu] [--png FILE] [--frames N] [--light]";

const Theme = struct { bg: u32, bar: u32, panel: u32, edge: u32, track: u32, fill: u32, knob: u32, fg: u32, dim: u32 };
const dark: Theme = .{ .bg = 0x262626, .bar = 0xff1e1e1e, .panel = 0xff2d2d2d, .edge = 0xff3a3a3a, .track = 0xff404040, .fill = 0xff8a8a8a, .knob = 0xffdcdcdc, .fg = 0xffdcdcdc, .dim = 0xff8a8a8a };
const light: Theme = .{ .bg = 0xc8c8c8, .bar = 0xffb4b4b4, .panel = 0xffd2d2d2, .edge = 0xffa0a0a0, .track = 0xffb0b0b0, .fill = 0xff6a6a6a, .knob = 0xff1e1e1e, .fg = 0xff1e1e1e, .dim = 0xff5a5a5a };

const Faces = struct { regular: Renderer.Face, semibold: Renderer.Face };

const Slider = struct { name: []const u8, unit: []const u8, min: f32, max: f32, value: f32 };

var sliders = [_]Slider{
    .{ .name = "Exposure", .unit = " EV", .min = -3, .max = 3, .value = 0.37 },
    .{ .name = "Temperature", .unit = " K", .min = 2000, .max = 12000, .value = 5500 },
    .{ .name = "Tint", .unit = "", .min = -1, .max = 1, .value = 0.02 },
    .{ .name = "Highlights", .unit = "", .min = 0, .max = 1, .value = 0.5 },
    .{ .name = "Contrast", .unit = "", .min = 0, .max = 2, .value = 1.1 },
    .{ .name = "Capture sharpening", .unit = " px", .min = 0, .max = 2, .value = 0.8 },
};

/// A made-up picture: smooth colours with a few hard edges.
fn makePicture(gpa: std.mem.Allocator, w: u32, h: u32) ![]u32 {
    const px = try gpa.alloc(u32, @as(usize, w) * h);
    for (0..h) |y| for (0..w) |x| {
        const fx = @as(f32, @floatFromInt(x)) / @as(f32, @floatFromInt(w));
        const fy = @as(f32, @floatFromInt(y)) / @as(f32, @floatFromInt(h));
        const sky = fy < 0.55 + 0.08 * @sin(fx * 9);
        const r: f32 = if (sky) 90 + 120 * fy else 70 + 60 * fx;
        const g: f32 = if (sky) 140 + 80 * fy else 90 + 40 * @sin(fx * 30);
        const b: f32 = if (sky) 210 - 40 * fx else 50 + 20 * fy;
        px[y * w + x] = 0xff000000 | @as(u32, @intFromFloat(r)) << 16 | @as(u32, @intFromFloat(g)) << 8 | @as(u32, @intFromFloat(b));
    };
    return px;
}

fn draw(r: *Renderer, faces: Faces, picture: Renderer.Image, w: u32, h: u32, s: f32, t: Theme) !void {
    const fw: f32 = @floatFromInt(w);
    const fh: f32 = @floatFromInt(h);
    const bar = 32 * s;
    const side = 300 * s;
    // Top bar: the menu, the mode tab.
    try r.rect(.{ .x0 = 0, .y0 = 0, .x1 = fw, .y1 = bar }, .{ .color = t.bar });
    var x = 12 * s;
    for ([_][]const u8{ "File", "Edit", "Help" }) |item| x = try r.text(faces.regular, 13 * s, x, 21 * s, item, t.fg) + 18 * s;
    const tab_w = font.layout.width(faces.semibold.font, 13 * s, "Darkroom") + 24 * s;
    try r.rect(.{ .x0 = (fw - tab_w) / 2, .y0 = 5 * s, .x1 = (fw + tab_w) / 2, .y1 = bar - 5 * s }, .{ .color = t.track, .radius = 4 * s });
    _ = try r.text(faces.semibold, 13 * s, (fw - tab_w) / 2 + 12 * s, 21 * s, "Darkroom", t.fg);
    try r.line(0, bar - 0.5, fw, bar - 0.5, 1, t.edge);

    // The picture, centred in what is left, clipped to it.
    const cx1 = fw - side;
    try r.pushClip(.{ .x0 = 0, .y0 = @intFromFloat(bar), .x1 = @intFromFloat(cx1), .y1 = @intCast(h) });
    const px: i32 = @intFromFloat((cx1 - @as(f32, @floatFromInt(picture.width))) / 2);
    const py: i32 = @intFromFloat(bar + (fh - bar - @as(f32, @floatFromInt(picture.height))) / 2);
    try r.image(picture, null, px, py, picture.width, picture.height, 255);
    r.popClip();

    // Sidebar.
    try r.rect(.{ .x0 = cx1, .y0 = bar, .x1 = fw, .y1 = fh }, .{ .color = t.panel });
    try r.line(cx1 + 0.5, bar, cx1 + 0.5, fh, 1, t.edge);
    try r.pushClip(.{ .x0 = @intFromFloat(cx1), .y0 = @intFromFloat(bar), .x1 = @intCast(w), .y1 = @intCast(h) });
    defer r.popClip();
    const left = cx1 + 16 * s;
    const right = fw - 16 * s;
    var y = bar + 16 * s;
    // Histogram: bars and the curve over them.
    const hist_h = 90 * s;
    try r.rect(.{ .x0 = left, .y0 = y, .x1 = right, .y1 = y + hist_h }, .{ .color = t.bar, .radius = 4 * s });
    const bins = 64;
    const bw = (right - left) / bins;
    var prev: [2]f32 = .{ left, y + hist_h };
    for (0..bins) |i| {
        const fi: f32 = @floatFromInt(i);
        const v = 0.5 + 0.4 * @sin(fi * 0.21 + sliders[0].value) * @cos(fi * 0.05);
        const top = y + hist_h - v * hist_h * 0.9;
        try r.rect(.{ .x0 = left + fi * bw, .y0 = top, .x1 = left + (fi + 1) * bw, .y1 = y + hist_h }, .{ .color = 0x40808080 });
        const pt: [2]f32 = .{ left + (fi + 0.5) * bw, top };
        try r.line(prev[0], prev[1], pt[0], pt[1], 1.5 * s, 0xc0c8c8c8);
        prev = pt;
    }
    y += hist_h + 24 * s;
    _ = try r.text(faces.semibold, 14 * s, left, y, "Exposure and colour", t.fg);
    y += 10 * s;
    try r.line(left, y + 0.5, right, y + 0.5, 1, t.edge);
    y += 22 * s;
    for (&sliders) |*sl| {
        var buf: [32]u8 = undefined;
        const value = std.fmt.bufPrint(&buf, "{d:.2}{s}", .{ sl.value, sl.unit }) catch unreachable;
        _ = try r.text(faces.regular, 12 * s, left, y, sl.name, t.dim);
        const vw = font.layout.width(faces.regular.font, 12 * s, value);
        _ = try r.text(faces.regular, 12 * s, right - vw, y, value, t.fg);
        y += 10 * s;
        const k = (sl.value - sl.min) / (sl.max - sl.min);
        const kx = left + k * (right - left);
        try r.rect(.{ .x0 = left, .y0 = y, .x1 = right, .y1 = y + 4 * s }, .{ .color = t.track, .radius = 2 * s });
        try r.rect(.{ .x0 = left, .y0 = y, .x1 = kx, .y1 = y + 4 * s }, .{ .color = t.fill, .radius = 2 * s });
        try r.rect(.{ .x0 = kx - 6 * s, .y0 = y + 2 * s - 6 * s, .x1 = kx + 6 * s, .y1 = y + 2 * s + 6 * s }, .{ .color = t.knob, .radius = 6 * s });
        y += 30 * s;
    }
    // Buttons.
    const bw2 = (right - left - 8 * s) / 2;
    for ([_][]const u8{ "Reset", "Presets" }, 0..) |label, i| {
        const bx = left + @as(f32, @floatFromInt(i)) * (bw2 + 8 * s);
        try r.rect(.{ .x0 = bx, .y0 = y, .x1 = bx + bw2, .y1 = y + 28 * s }, .{ .color = t.edge, .radius = 5 * s, .border = 1 * s });
        const lw = font.layout.width(faces.regular.font, 13 * s, label);
        _ = try r.text(faces.regular, 13 * s, bx + (bw2 - lw) / 2, y + 19 * s, label, t.fg);
    }
    y += 40 * s;
    _ = try r.text(faces.regular, 11 * s, left, y, "Luce diurna 5500 K — più è già ÀÉÒ", t.dim);
}

fn animate(frame: u32) void {
    const f: f32 = @floatFromInt(frame);
    for (&sliders, 0..) |*sl, i| {
        const k = 0.5 + 0.45 * @sin(f * 0.03 + @as(f32, @floatFromInt(i)));
        sl.value = sl.min + k * (sl.max - sl.min);
    }
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var png: ?[]const u8 = null;
    var cpu = false;
    var frames: ?u32 = null;
    var theme = dark;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        if (std.mem.eql(u8, args[a], "--cpu")) {
            cpu = true;
        } else if (std.mem.eql(u8, args[a], "--light")) {
            theme = light;
        } else if (a + 1 < args.len and std.mem.eql(u8, args[a], "--png")) {
            a += 1;
            png = args[a];
        } else if (a + 1 < args.len and std.mem.eql(u8, args[a], "--frames")) {
            a += 1;
            frames = try std.fmt.parseInt(u32, args[a], 10);
        } else {
            std.log.err(usage, .{});
            return 2;
        }
    }
    const regular = try font.Font.init(font.plex.regular);
    const semibold = try font.Font.init(font.plex.semibold);
    const faces: Faces = .{ .regular = .{ .font = &regular, .id = 0 }, .semibold = .{ .font = &semibold, .id = 1 } };

    if (png) |path| {
        const w = 1280;
        const h = 800;
        var r = try Renderer.init(gpa, io, .{});
        defer r.deinit();
        const pic = try makePicture(gpa, 900, 600);
        defer gpa.free(pic);
        const picture = try r.addImage(900, 600, pic);
        const pixels = try gpa.alloc(u32, w * h);
        defer gpa.free(pixels);
        var took: [2]u64 = undefined;
        for (&took) |*t| {
            const start = std.Io.Clock.awake.now(io);
            r.begin(.{ .cpu = .{ .pixels = pixels, .width = w, .height = h, .stride = w } }, theme.bg);
            try draw(&r, faces, picture, w, h, 1, theme);
            try r.end();
            t.* = @intCast(start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds);
        }
        const rgb = try gpa.alloc(u8, w * h * 3);
        defer gpa.free(rgb);
        for (pixels, 0..) |p, i| {
            rgb[3 * i] = @truncate(p >> 16);
            rgb[3 * i + 1] = @truncate(p >> 8);
            rgb[3 * i + 2] = @truncate(p);
        }
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try codec.png.encode(gpa, io, &out.writer, .{ .width = w, .height = h, .channels = .rgb, .samples = .{ .@"8" = rgb } }, .{ .color = .srgb });
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = out.written() });
        std.log.info("{s}: {d}×{d}, {d} commands, {d} tile entries; CPU {d:.2} ms first frame (glyphs drawn), {d:.2} ms next", .{ path, w, h, r.stats.commands, r.stats.binned, ms(took[0]), ms(took[1]) });
        return 0;
    }

    const env: platform.wayland.Env = .{
        .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
    };
    var context: ?gpu.Context = if (cpu) null else try gpu.Context.init(gpa, .{ .validation = false });
    defer if (context) |*c| c.deinit();
    const window = try platform.wayland.Window.open(gpa, env, .{ .title = "Bayerz — render demo" });
    defer window.deinit();
    const p = window.platform();
    var r = if (context) |*c| try Renderer.initGpu(gpa, io, c, .{}) else try Renderer.init(gpa, io, .{});
    defer r.deinit();
    var presenter: ?present.Presenter = if (context) |*c| present.Presenter.init(c, p, .{ .wayland = window }, .{}) else null;
    defer if (presenter) |*pr| pr.deinit();
    const pic = try makePicture(gpa, 900, 600);
    defer gpa.free(pic);
    const picture = try r.addImage(900, 600, pic);
    var pixels: std.ArrayList(u32) = .empty;
    defer pixels.deinit(gpa);

    const Sample = struct { build: u64, gpu: u64 };
    var samples: std.ArrayList(Sample) = .empty;
    defer samples.deinit(gpa);
    var shown: u32 = 0;
    var ready = true;
    var dirty = true;
    var buf: [32]platform.Event = undefined;
    loop: while (true) {
        if (ready and (dirty or frames != null)) {
            const g = p.windowGeometry();
            const s = g.scale.factor();
            if (frames != null) animate(shown);
            const start = p.now();
            if (presenter) |*pr| {
                const t = pr.target() catch |err| switch (err) {
                    error.FrameNotReady => {
                        ready = false;
                        continue;
                    },
                    else => return err,
                };
                var rec = try context.?.record();
                errdefer rec.deinit();
                r.begin(.{ .gpu = .{ .recording = &rec, .buffer = t.buffer, .offset = t.offset, .stride = t.stride, .width = t.width, .height = t.height } }, theme.bg);
                try draw(&r, faces, picture, t.width, t.height, s, theme);
                try r.end();
                const built = p.now() - start;
                try pr.show(&rec);
                try samples.append(gpa, .{ .build = built, .gpu = pr.timing.gpu });
            } else {
                try pixels.resize(gpa, @as(usize, g.physical.w) * g.physical.h);
                r.begin(.{ .cpu = .{ .pixels = pixels.items, .width = g.physical.w, .height = g.physical.h, .stride = g.physical.w } }, theme.bg);
                try draw(&r, faces, picture, g.physical.w, g.physical.h, s, theme);
                try r.end();
                try samples.append(gpa, .{ .build = p.now() - start, .gpu = 0 });
                try p.present(.{ .width = g.physical.w, .height = g.physical.h, .stride = g.physical.w, .pixels = pixels.items });
            }
            shown += 1;
            ready = false;
            dirty = false;
            if (frames) |n| if (shown >= n) break;
        }
        const batch = try p.wait(&buf, null);
        for (batch.events) |e| switch (e.kind) {
            .frame_ready => ready = true,
            .resize, .scale => dirty = true,
            .close => break :loop,
            .key => |k| if (k.key == .escape and k.action == .press) break :loop,
            else => {},
        };
    }
    const g = p.windowGeometry();
    const path = if (presenter) |pr| @tagName(pr.mode) else "shm (CPU)";
    std.log.info("{s} ({s}), {d}×{d}: {d} frames, {d} commands, {d} tile entries, {d} parts", .{ if (cpu) "CPU" else context.?.deviceName(), path, g.physical.w, g.physical.h, shown, r.stats.commands, r.stats.binned, r.stats.batches });
    if (samples.items.len > 3) {
        const kept = samples.items[3..];
        inline for (.{ "build", "gpu" }) |field| {
            const list = try gpa.alloc(u64, kept.len);
            defer gpa.free(list);
            for (kept, list) |sm, *v| v.* = @field(sm, field);
            std.mem.sort(u64, list, {}, std.sort.asc(u64));
            std.log.info("{s:>6}: median {d:.3} ms, p95 {d:.3} ms", .{ field, ms(list[list.len / 2]), ms(list[list.len * 95 / 100]) });
        }
    }
    return 0;
}

fn ms(v: u64) f64 {
    return @as(f64, @floatFromInt(v)) / 1e6;
}
