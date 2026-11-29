//! The interface's font to look at: IBM Plex Sans at the sizes the interface will use, on a
//! dark and a light grey, blended in linear light (left) and on the encoded values (right),
//! kerned and not. `--png FILE` writes the sheet; without it, a Wayland window shows it at the
//! window's scale. `--seconds N` closes the window after N seconds.

const std = @import("std");
const font = @import("bz_font");
const codec = @import("bz_codec");
const platform = @import("bz_platform");

const sizes = [_]f32{ 11, 12, 13, 14, 16, 20, 28 };
const sample = "Esposizione +0,37 EV · Luce diurna 5500 K — più è già ÀÉÒ";
const menu = "File  Edit  Help    Darkroom    Exposure  Highlights  White balance";
const kerned = "AVATAR Wavy Toy LT “F.” 7,4 r.";

const Theme = struct { bg: u32, fg: u32, dim: u32 };
const dark: Theme = .{ .bg = 0x262626, .fg = 0xdcdcdc, .dim = 0x8a8a8a };
const light: Theme = .{ .bg = 0xd2d2d2, .fg = 0x1e1e1e, .dim = 0x6a6a6a };

const Blend = enum { linear, encoded };

const Faces = struct {
    regular: font.Font,
    semibold: font.Font,
};

const Canvas = struct {
    px: []u32,
    w: u32,
    h: u32,
    cache: *font.Cache,
    clip_x0: i32 = 0,
    clip_x1: i32 = 0,

    fn fill(c: Canvas, y0: u32, y1: u32, color: u32) void {
        for (@min(y0, c.h)..@min(y1, c.h)) |y| @memset(c.px[y * c.w ..][0..c.w], 0xff000000 | color);
    }

    /// One line, pen starting at `x` on baseline `y`; returns the pen's end.
    fn text(c: Canvas, f: *const font.Font, face: u8, px: f32, x: f32, y: i32, s: []const u8, color: u32, blend: Blend, kern: bool) f32 {
        var r = font.layout.run(f, px, s);
        var unkerned: f32 = 0;
        while (r.next()) |p| {
            const pen = x + if (kern) p.x else unkerned;
            unkerned += @as(f32, @floatFromInt(f.advance(p.glyph))) * r.scale;
            const snapped = font.Cache.snap(pen);
            const slot = c.cache.get(f, face, p.glyph, px, snapped.subpixel) catch |err| switch (err) {
                error.AtlasFull => blk: {
                    c.cache.reset();
                    break :blk c.cache.get(f, face, p.glyph, px, snapped.subpixel) catch continue;
                },
                error.OutOfMemory => continue,
            };
            c.blit(slot, snapped.pixel + slot.left, y + slot.top, color, blend);
        }
        return x + if (kern) r.pen else unkerned;
    }

    fn blit(c: Canvas, slot: font.Cache.Slot, x0: i32, y0: i32, color: u32, blend: Blend) void {
        for (0..slot.height) |row| {
            const y = y0 + @as(i32, @intCast(row));
            if (y < 0 or y >= c.h) continue;
            for (0..slot.width) |col| {
                const x = x0 + @as(i32, @intCast(col));
                if (x < c.clip_x0 or x >= c.clip_x1) continue;
                const a = c.cache.pixels[(@as(usize, slot.y) + row) * c.cache.width + slot.x + col];
                if (a == 0) continue;
                const at = @as(usize, @intCast(y)) * c.w + @as(usize, @intCast(x));
                c.px[at] = mix(c.px[at], color, a, blend);
            }
        }
    }
};

fn toLinear(v: u32) f32 {
    const e = @as(f32, @floatFromInt(v)) / 255;
    return if (e <= 0.04045) e / 12.92 else std.math.pow(f32, (e + 0.055) / 1.055, 2.4);
}

fn toEncoded(l: f32) u32 {
    const e = if (l <= 0.0031308) l * 12.92 else 1.055 * std.math.pow(f32, l, 1.0 / 2.4) - 0.055;
    return @intFromFloat(std.math.clamp(e, 0, 1) * 255 + 0.5);
}

fn mix(under: u32, over: u32, coverage: u8, blend: Blend) u32 {
    const a = @as(f32, @floatFromInt(coverage)) / 255;
    var out: u32 = 0xff000000;
    inline for (.{ 16, 8, 0 }) |shift| {
        const u = (under >> shift) & 0xff;
        const o = (over >> shift) & 0xff;
        const v = switch (blend) {
            .encoded => @as(u32, @intFromFloat(@as(f32, @floatFromInt(u)) * (1 - a) + @as(f32, @floatFromInt(o)) * a + 0.5)),
            .linear => toEncoded(toLinear(u) * (1 - a) + toLinear(o) * a),
        };
        out |= v << shift;
    }
    return out;
}

fn sheetHeight(scale: f32) u32 {
    var band: f32 = 40;
    for (sizes) |s| band += s * 1.5;
    band += 16 * 2.0 + 13 * 1.6 + 2 * 40 * 1.4 + 24;
    return @intFromFloat(@ceil(2 * band * scale));
}

fn draw(c: *Canvas, faces: *const Faces, scale: f32) void {
    @memset(c.px, 0xff000000);
    const band = c.h / 2;
    for ([_]Theme{ dark, light }, 0..) |theme, b| {
        const top: u32 = @intCast(b * band);
        c.fill(top, top + band, theme.bg);
        for ([_]Blend{ .linear, .encoded }, 0..) |blend, col| {
            const half = c.w / 2;
            c.clip_x0 = @intCast(col * half);
            c.clip_x1 = @intCast(col * half + half);
            const left: f32 = @as(f32, @floatFromInt(col * half)) + 16 * scale;
            var y: f32 = @as(f32, @floatFromInt(top)) + 26 * scale;
            const label = if (blend == .linear) "blended in linear light" else "blended on encoded values";
            _ = c.text(&faces.semibold, 1, 13 * scale, left, @intFromFloat(y), label, theme.dim, blend, true);
            y += 14 * scale;
            for (sizes) |s| {
                y += s * 1.5 * scale;
                var buf: [16]u8 = undefined;
                const tag = std.fmt.bufPrint(&buf, "{d}", .{s}) catch unreachable;
                _ = c.text(&faces.regular, 0, 11 * scale, left, @intFromFloat(y), tag, theme.dim, blend, true);
                _ = c.text(&faces.regular, 0, s * scale, left + 28 * scale, @intFromFloat(y), sample, theme.fg, blend, true);
            }
            y += 16 * 2.0 * scale;
            _ = c.text(&faces.semibold, 1, 16 * scale, left, @intFromFloat(y), "SemiBold 16 — Bayerz", theme.fg, blend, true);
            y += 13 * 1.6 * scale;
            _ = c.text(&faces.semibold, 1, 13 * scale, left, @intFromFloat(y), menu, theme.fg, blend, true);
            for ([_]bool{ true, false }) |kern| {
                y += 40 * 1.4 * scale;
                const end = c.text(&faces.regular, 0, 40 * scale, left, @intFromFloat(y), kerned, theme.fg, blend, kern);
                _ = c.text(&faces.regular, 0, 11 * scale, end + 10 * scale, @intFromFloat(y), if (kern) "kerned" else "not kerned", theme.dim, blend, true);
            }
        }
    }
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var png: ?[]const u8 = null;
    var seconds: ?u64 = null;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        if (std.mem.eql(u8, args[a], "--png") and a + 1 < args.len) {
            a += 1;
            png = args[a];
        } else if (std.mem.eql(u8, args[a], "--seconds") and a + 1 < args.len) {
            a += 1;
            seconds = try std.fmt.parseInt(u64, args[a], 10);
        } else {
            std.log.err("usage: font-demo [--png FILE] [--seconds N]", .{});
            return 2;
        }
    }
    const faces: Faces = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    var cache = try font.Cache.init(gpa, 1024, 1024);
    defer cache.deinit();
    var pixels: std.ArrayList(u32) = .empty;
    defer pixels.deinit(gpa);

    if (png) |path| {
        const w: u32 = 1640;
        const h = sheetHeight(1);
        try pixels.resize(gpa, @as(usize, w) * h);
        var c: Canvas = .{ .px = pixels.items, .w = w, .h = h, .cache = &cache };
        const start = std.Io.Clock.awake.now(io);
        draw(&c, &faces, 1);
        const took = start.durationTo(std.Io.Clock.awake.now(io));
        const rgb = try gpa.alloc(u8, @as(usize, w) * h * 3);
        defer gpa.free(rgb);
        for (pixels.items, 0..) |p, i| {
            rgb[3 * i] = @truncate(p >> 16);
            rgb[3 * i + 1] = @truncate(p >> 8);
            rgb[3 * i + 2] = @truncate(p);
        }
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try codec.png.encode(gpa, io, &out.writer, .{ .width = w, .height = h, .channels = .rgb, .samples = .{ .@"8" = rgb } }, .{ .color = .srgb });
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = out.written() });
        std.log.info("{s}: {d}×{d}, drawn in {d:.2} ms (glyphs drawn and cached on the way)", .{ path, w, h, @as(f64, @floatFromInt(took.nanoseconds)) / 1e6 });
        return 0;
    }

    const env: platform.wayland.Env = .{
        .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
    };
    const window = try platform.wayland.Window.open(gpa, env, .{ .title = "Bayerz — font demo" });
    defer window.deinit();
    const p = window.platform();
    const begin = p.now();
    var ready = true;
    var dirty = true;
    var buf: [32]platform.Event = undefined;
    while (true) {
        if (ready and dirty) {
            const g = p.windowGeometry();
            try pixels.resize(gpa, @as(usize, g.physical.w) * g.physical.h);
            var c: Canvas = .{ .px = pixels.items, .w = g.physical.w, .h = g.physical.h, .cache = &cache };
            draw(&c, &faces, g.scale.factor());
            try p.present(.{ .width = g.physical.w, .height = g.physical.h, .stride = g.physical.w, .pixels = pixels.items });
            ready = false;
            dirty = false;
        }
        const left: ?u64 = if (seconds) |s| (begin + s * std.time.ns_per_s) -| p.now() else null;
        if (left) |l| if (l == 0) break;
        const batch = try p.wait(&buf, left);
        for (batch.events) |e| switch (e.kind) {
            .frame_ready => ready = true,
            .resize, .scale => dirty = true,
            .close => return 0,
            .key => |k| if (k.key == .escape and k.action == .press) return 0,
            else => {},
        };
    }
    return 0;
}
