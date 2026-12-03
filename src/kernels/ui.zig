//! The interface drawn into a frame: rectangles (rounded, filled or outlined), lines, glyphs
//! from a coverage atlas and images, each clipped to a box, blended in order over a background.
//! The frame is cut into tiles of 8 × 8 pixels; the CPU lists for each tile the commands that
//! touch it, and every pixel walks its tile's list. Colours are `0xAARRGGBB`, sRGB-encoded,
//! straight alpha, and blend on the encoded values in whole numbers: only coverage is worked
//! out in floats, so the device and the CPU differ by at most a step where an edge's coverage
//! rounds the other way.

const std = @import("std");
const core = @import("bz_core");
const display = @import("display.zig");

/// A tile's side in pixels: a tile is one workgroup of the GPU entry point.
pub const tile = 8;

comptime {
    std.debug.assert(tile * tile == @import("root.zig").workgroup);
}

/// The longest side of a frame: box coordinates are kept in 16 bits.
pub const max_side = 16384;

/// Words of one command in the command buffer.
pub const words = 12;

pub const Kind = enum(u32) {
    /// x0, y0, x1, y1 (f32), radius (f32), border (f32, 0: filled).
    rect,
    /// ax, ay, bx, by, width (f32): a segment with round ends.
    line,
    /// x, y (i32): the bitmap's top-left pixel; atlas x, y (u32).
    glyph,
    /// x, y (i32), width, height of the result; first source pixel, source row length,
    /// source width, height (u32): nearest pixel, so 1:1 is a copy and 2:1 doubles pixels.
    image,
    /// As `image`, from the photos (`display` words: drawn opaque); the colour's low bits ask
    /// for the clipping marks: `show_highlights`, `show_shadows`, `show_stripes`.
    photo,
};

/// A photo command's colour bits.
pub const show_highlights: u32 = 1;
pub const show_shadows: u32 = 2;
/// The marks as diagonal stripes over the photo, not whole pixels of colour: highlights rising
/// to the right, shadows falling, so the two read apart without their colours.
pub const show_stripes: u32 = 4;
/// A stripe and the gap after it, in pixels of the frame (a power of two).
pub const stripe_period: u32 = 8;

/// Whether (`x`, `y`) lies on a highlight stripe (`rising`) or a shadow stripe.
pub inline fn onStripe(x: u32, y: u32, rising: bool) bool {
    // Wrapping is harmless: 2^32 is a multiple of the period.
    const d = if (rising) x +% y else x -% y;
    return d & (stripe_period - 1) < stripe_period / 2;
}

/// Word positions in a command.
pub const at = struct {
    pub const kind = 0;
    /// x0 | y0 << 16: the first pixel the command may touch.
    pub const box0 = 1;
    /// x1 | y1 << 16: one past the last.
    pub const box1 = 2;
    pub const color = 3;
    /// The kind's own words start here.
    pub const args = 4;
};

/// What the GPU entry point receives as push constants; the CPU driver builds the same.
pub const Push = extern struct {
    width: u32,
    height: u32,
    /// The frame's first pixel in the target buffer, and its row length there.
    offset: u32,
    stride: u32,
    tiles_x: u32,
    /// Opaque `0xffRRGGBB`, where nothing else is drawn.
    background: u32,
    /// 1: start from what the target holds (a frame drawn in several batches).
    load: u32,
    atlas_width: u32,

    pub fn tilesY(p: Push) u32 {
        return (p.height + tile - 1) / tile;
    }
};

/// `x / 255` rounded, exact for 0 ≤ x ≤ 255²: no division on the device.
pub inline fn div255(x: u32) u32 {
    const t = x + 128;
    return (t + (t >> 8)) >> 8;
}

/// `color` over `under` where `coverage` (0-255) of the pixel is covered.
pub inline fn over(under: u32, color: u32, coverage: u32) u32 {
    const a = div255((color >> 24) * coverage);
    const b = 255 - a;
    const r = div255(((under >> 16) & 0xff) * b + ((color >> 16) & 0xff) * a);
    const g = div255(((under >> 8) & 0xff) * b + ((color >> 8) & 0xff) * a);
    const bl = div255((under & 0xff) * b + (color & 0xff) * a);
    return 0xff000000 | r << 16 | g << 8 | bl;
}

/// A coverage in [0, 1] as 0-255.
pub inline fn quantize(c: f32) u32 {
    return @intFromFloat(std.math.clamp(c, 0, 1) * 255 + 0.5);
}

/// The part of pixel column [p, p + 1) inside [lo, hi).
inline fn span(p: f32, lo: f32, hi: f32) f32 {
    return std.math.clamp(@min(p + 1, hi) - @max(p, lo), 0, 1);
}

/// How much of pixel (`px`, `py`) a rectangle covers: the exact area for square corners, a
/// signed distance from the pixel's centre for round ones.
pub inline fn rectCoverage(px: f32, py: f32, x0: f32, y0: f32, x1: f32, y1: f32, radius: f32) f32 {
    if (x1 <= x0 or y1 <= y0) return 0;
    if (radius <= 0) return span(px, x0, x1) * span(py, y0, y1);
    const hx = (x1 - x0) * 0.5;
    const hy = (y1 - y0) * 0.5;
    const r = @min(radius, @min(hx, hy));
    const qx = @abs(px + 0.5 - (x0 + hx)) - hx + r;
    const qy = @abs(py + 0.5 - (y0 + hy)) - hy + r;
    const ox = @max(qx, 0);
    const oy = @max(qy, 0);
    const d = @sqrt(ox * ox + oy * oy) + @min(@max(qx, qy), 0) - r;
    // Never more than the straight edges allow: a rectangle thinner than a pixel stays thin.
    return @min(std.math.clamp(0.5 - d, 0, 1), span(px, x0, x1) * span(py, y0, y1));
}

/// A rectangle's coverage, or its outline's `border` pixels wide (inside the rectangle).
pub inline fn rectShape(px: f32, py: f32, x0: f32, y0: f32, x1: f32, y1: f32, radius: f32, border: f32) f32 {
    const outer = rectCoverage(px, py, x0, y0, x1, y1, radius);
    if (border <= 0) return outer;
    const inner = rectCoverage(px, py, x0 + border, y0 + border, x1 - border, y1 - border, @max(radius - border, 0));
    return @max(outer - inner, 0);
}

/// How much of pixel (`px`, `py`) a segment of `width` with round ends covers. Thinner than a
/// pixel, it is drawn a pixel wide and that much fainter.
pub inline fn lineCoverage(px: f32, py: f32, ax: f32, ay: f32, bx: f32, by: f32, width: f32) f32 {
    const cx = px + 0.5 - ax;
    const cy = py + 0.5 - ay;
    const dx = bx - ax;
    const dy = by - ay;
    const len2 = dx * dx + dy * dy;
    const h = if (len2 > 0) std.math.clamp((cx * dx + cy * dy) * (1 / len2), 0, 1) else 0;
    const ex = cx - dx * h;
    const ey = cy - dy * h;
    const dist = @sqrt(ex * ex + ey * ey);
    const w = @max(width, 1);
    return std.math.clamp(0.5 - (dist - w * 0.5), 0, 1) * @min(@max(width, 0), 1);
}

inline fn f(cmds: anytype, i: u32) f32 {
    return @bitCast(cmds.v[i]);
}

inline fn int(cmds: anytype, i: u32) i32 {
    return @bitCast(cmds.v[i]);
}

/// Pixel (`x`, `y`) of the frame, in tile `t`, starting from `start`. `cmds.v`, `bins.v`,
/// `atlas.v`, `images.v` and `photos.v` are word arrays (slice wrappers on the CPU, storage buffers on the
/// GPU); `p` points at the push constants (read field by field). `bins.v` holds, per tile, the
/// first index of its list (one more entry closing the last), then the lists: indices of
/// commands, in drawing order.
pub inline fn pixel(p: anytype, cmds: anytype, bins: anytype, atlas: anytype, images: anytype, photos: anytype, x: u32, y: u32, t: u32, start: u32) u32 {
    var out = start;
    const atlas_width = p.atlas_width;
    const fx: f32 = @floatFromInt(x);
    const fy: f32 = @floatFromInt(y);
    var j = bins.v[t];
    const end = bins.v[t + 1];
    while (j < end) : (j += 1) {
        const c = bins.v[j] * words;
        const b0 = cmds.v[c + at.box0];
        const b1 = cmds.v[c + at.box1];
        if (x < (b0 & 0xffff) or y < (b0 >> 16) or x >= (b1 & 0xffff) or y >= (b1 >> 16)) continue;
        const color = cmds.v[c + at.color];
        const a = c + at.args;
        const kind = cmds.v[c + at.kind];
        if (kind == @backingInt(Kind.rect)) {
            const cov = rectShape(fx, fy, f(cmds, a), f(cmds, a + 1), f(cmds, a + 2), f(cmds, a + 3), f(cmds, a + 4), f(cmds, a + 5));
            out = over(out, color, quantize(cov));
        } else if (kind == @backingInt(Kind.line)) {
            const cov = lineCoverage(fx, fy, f(cmds, a), f(cmds, a + 1), f(cmds, a + 2), f(cmds, a + 3), f(cmds, a + 4));
            out = over(out, color, quantize(cov));
        } else if (kind == @backingInt(Kind.glyph)) {
            // Inside the box, so inside the bitmap: the differences are not negative.
            const gx: u32 = @bitCast(@as(i32, @bitCast(x)) - int(cmds, a));
            const gy: u32 = @bitCast(@as(i32, @bitCast(y)) - int(cmds, a + 1));
            const i = (cmds.v[a + 3] + gy) * atlas_width + cmds.v[a + 2] + gx;
            const cov = (atlas.v[i >> 2] >> @intCast((i & 3) * 8)) & 0xff;
            out = over(out, color, cov);
        } else {
            const dx: u32 = @bitCast(@as(i32, @bitCast(x)) - int(cmds, a));
            const dy: u32 = @bitCast(@as(i32, @bitCast(y)) - int(cmds, a + 1));
            const sx = dx * cmds.v[a + 6] / cmds.v[a + 2];
            const sy = dy * cmds.v[a + 7] / cmds.v[a + 3];
            const from = cmds.v[a + 4] + sy * cmds.v[a + 5] + sx;
            if (kind == @backingInt(Kind.image)) {
                const texel = images.v[from];
                // The command's alpha is the image's opacity.
                out = over(out, (texel & 0xffffff) | div255((texel >> 24) * (color >> 24)) << 24, 255);
            } else {
                const texel = photos.v[from];
                out = 0xff000000 | (texel & 0xffffff);
                const stripes = color & show_stripes != 0;
                if (color & show_shadows != 0 and texel & display.mark_shadow != 0 and (!stripes or onStripe(x, y, false)))
                    out = 0xff000000 | display.shadow_color;
                if (color & show_highlights != 0 and texel & display.mark_highlight != 0 and (!stripes or onStripe(x, y, true)))
                    out = 0xff000000 | display.highlight_color;
            }
        }
    }
    return out;
}

/// The frame on the CPU, every tile; `target` is the buffer `p.offset` and `p.stride` refer to.
pub fn draw(io: std.Io, target: []u32, p: Push, cmds: []const u32, bins: []const u32, atlas: []const u32, images: []const u32, photos: []const u32) error{Canceled}!void {
    if (p.width == 0 or p.height == 0) return;
    std.debug.assert(p.width <= max_side and p.height <= max_side);
    std.debug.assert(target.len >= p.offset + (p.height - 1) * p.stride + p.width);
    const ctx: Context = .{
        .target = target,
        .p = p,
        .cmds = .{ .v = cmds },
        .bins = .{ .v = bins },
        .atlas = .{ .v = atlas },
        .images = .{ .v = images },
        .photos = .{ .v = photos },
    };
    const rows = p.tilesY();
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), rows, 2);
    try core.parallel.forRange(io, rows, grain, &ctx, band);
}

const Words = struct { v: []const u32 };

const Context = struct {
    target: []u32,
    p: Push,
    cmds: Words,
    bins: Words,
    atlas: Words,
    images: Words,
    photos: Words,
};

fn band(ctx: *const Context, first: usize, last: usize) void {
    const p = &ctx.p;
    for (first..last) |ty| {
        for (0..p.tiles_x) |tx| {
            const t: u32 = @intCast(ty * p.tiles_x + tx);
            const y0 = ty * tile;
            const x0 = tx * tile;
            for (y0..@min(y0 + tile, p.height)) |y| {
                const row = ctx.target[p.offset + y * p.stride ..];
                for (x0..@min(x0 + tile, p.width)) |x| {
                    const start = if (p.load != 0) row[x] else p.background;
                    row[x] = pixel(p, ctx.cmds, ctx.bins, ctx.atlas, ctx.images, ctx.photos, @intCast(x), @intCast(y), t, start);
                }
            }
        }
    }
}
