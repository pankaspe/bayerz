//! Purple fringes: the violet or magenta rim a lens leaves on dark edges against bright light
//! (branches against the sky), its blue and red focused a little behind or before the green.
//! Not a shift, so no realignment takes it out: the fringe's colour is taken out where it
//! is, a pixel greyed (its luminance kept) by how purple it is and how near a strong edge,
//! the contrast of its neighbourhood in stops. Purple elsewhere (a flower, a jacket in even
//! light) is kept, and so is the blue of a sky, which lies outside the fringe's hues.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bz_core");
const mask = @import("mask.zig");
const Allocator = std.mem.Allocator;

/// How strongly fringes are taken out.
pub const Level = enum(u8) {
    off,
    low,
    high,
};

/// Pixels read on each side, at most.
pub const reach = 4;

pub const Mode = enum(u32) {
    /// Each pixel's luminance, off zero, into the plane.
    luminance,
    /// The fringes greyed, in the picture.
    fix,
};

pub const Push = extern struct {
    count: u32,
    width: u32,
    height: u32,
    mode: u32,
    /// The neighbourhood's radius, in pixels.
    radius: u32,
    /// Contrast (in stops) from which a pixel counts as near an edge, and fully from `edge_full`.
    edge_from: f32,
    edge_full: f32,
    /// The fringe's hues: their centre and half width (degrees, 0 blue, 90 red), and how far
    /// beyond they fade.
    hue_centre: f32,
    hue_half: f32,
    hue_fade: f32,
    /// How much of a fringe's colour goes, 0 to 1.
    strength: f32,

    /// The passes for `level` on a `width × height` picture; `half` for one made of
    /// superpixels (half the size: a narrower neighbourhood). Null when there is nothing to do.
    pub fn init(level: Level, width: u32, height: u32, half: bool) ?Push {
        if (level == .off or width < 3 or height < 3) return null;
        const high = level == .high;
        const radius: u32 = if (high) reach else 3;
        return .{
            .count = width * height,
            .width = width,
            .height = height,
            .mode = 0,
            .radius = if (half) (radius + 1) / 2 else radius,
            .edge_from = if (high) 1.2 else 2,
            .edge_full = if (high) 2.5 else 3.5,
            .hue_centre = if (high) 40 else 37,
            .hue_half = if (high) 48 else 37,
            .hue_fade = 18,
            .strength = if (high) 1 else 0.8,
        };
    }

    pub fn with(p: Push, mode: Mode) Push {
        var out = p;
        out.mode = @backingInt(mode);
        return out;
    }
};

inline fn luminanceOf(v: core.Pixel) f32 {
    return 0.25 * v[0] + 0.5 * v[1] + 0.25 * v[2];
}

inline fn smooth(from: f32, full: f32, x: f32) f32 {
    const t = @min(@max((x - from) / (full - from), 0), 1);
    return t * t * (3 - 2 * t);
}

/// The smallest and the largest of `l` over columns `x0` to `x1`, rows `y0` to `y1`.
inline fn extremes(l: anytype, w: u32, x0: u32, x1: u32, y0: u32, y1: u32) [2]f32 {
    if (comptime !builtin.cpu.arch.isSpirV()) {
        // A whole neighbourhood's row is covered by two vectors, one on the other in part.
        switch (x1 - x0 + 1) {
            inline 5, 7, 9 => |n| return extremesOf(if (n == 9) 8 else 4, n, l.v, w, x0, y0, y1),
            else => {},
        }
    }
    var lo: f32 = std.math.inf(f32);
    var hi: f32 = -std.math.inf(f32);
    var y = y0;
    while (y <= y1) : (y += 1) {
        var x = x0;
        while (x <= x1) : (x += 1) {
            const s = l.v[y * w + x];
            lo = @min(lo, s);
            hi = @max(hi, s);
        }
    }
    return .{ lo, hi };
}

inline fn extremesOf(comptime lanes: comptime_int, comptime n: comptime_int, v: []const f32, w: u32, x0: u32, y0: u32, y1: u32) [2]f32 {
    const V = @Vector(lanes, f32);
    var lo: V = @splat(std.math.inf(f32));
    var hi: V = @splat(-std.math.inf(f32));
    var y = y0;
    while (y <= y1) : (y += 1) {
        const row = v[y * w + x0 ..][0..n];
        const a: V = row[0..lanes].*;
        const b: V = row[n - lanes ..][0..lanes].*;
        lo = @min(lo, @min(a, b));
        hi = @max(hi, @max(a, b));
    }
    return .{ @reduce(.Min, lo), @reduce(.Max, hi) };
}

/// Pixel `i` of the pass `p` (a pointer to a `Push`): `pic` the picture, `l` the plane of
/// luminances.
pub inline fn pixel(p: anytype, pic: anytype, l: anytype, i: u32) void {
    if (p.mode == @backingInt(Mode.luminance)) {
        l.v[i] = @max(luminanceOf(pic.v[i]), 1e-4);
        return;
    }
    const v = pic.v[i];
    const y = luminanceOf(v);
    if (!(y > 0)) return;
    // The hue and colourfulness, against green: blue at 0°, magenta at 45°, red at 90°.
    const u = (v[0] - v[1]) / y;
    const b = (v[2] - v[1]) / y;
    const chroma = @sqrt(u * u + b * b);
    if (!(chroma > 0.05)) return;
    const hue = mask.angle(u, b);
    var off = @abs(hue - p.hue_centre);
    if (off > 180) off = 360 - off;
    const in_hue = 1 - smooth(p.hue_half, p.hue_half + p.hue_fade, off);
    if (!(in_hue > 0)) return;
    const w = p.width;
    const h = p.height;
    const x: u32 = i % w;
    const row: u32 = i / w;
    const r = p.radius;
    const x0 = if (x >= r) x - r else 0;
    const x1 = if (x + r < w) x + r else w - 1;
    const y0 = if (row >= r) row - r else 0;
    const y1 = if (row + r < h) row + r else h - 1;
    const ends = extremes(l, w, x0, x1, y0, y1);
    // Within a stop: no edge at any level, and no logarithm to take.
    if (!(ends[1] > 2 * ends[0])) return;
    const stops = std.math.log2(ends[1]) - std.math.log2(ends[0]);
    const near = smooth(p.edge_from, p.edge_full, stops);
    const amount = p.strength * in_hue * near * smooth(0.05, 0.15, chroma);
    if (!(amount > 0)) return;
    const keep = 1 - amount;
    pic.v[i] = .{ y + (v[0] - y) * keep, y + (v[1] - y) * keep, y + (v[2] - y) * keep, v[3] };
}

const Pixels = struct { v: []core.Pixel };
const Plane = struct { v: []f32 };

/// Takes the purple fringes out of `image` (demosaiced or superpixels, linear, balanced) in
/// place, as `level` says; `half` for superpixels.
pub fn apply(gpa: Allocator, io: std.Io, image: core.Image, level: Level, half: bool) (Allocator.Error || error{Canceled})!void {
    const push = Push.init(level, @intCast(image.width), @intCast(image.height), half) orelse return;
    const l = try gpa.alloc(f32, image.pixels.len);
    defer gpa.free(l);
    const Ctx = struct {
        const Ctx = @This();

        push: Push,
        pic: Pixels,
        l: Plane,

        /// The pass known when compiling, so no pixel asks which it is.
        fn Rows(comptime mode: Mode) type {
            return struct {
                fn run(c: *const Ctx, begin: usize, end: usize) void {
                    const p = c.push.with(mode);
                    for (begin..end) |row| for (0..p.width) |col| pixel(&p, c.pic, c.l, @intCast(row * p.width + col));
                }
            };
        }
    };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), push.height, 16);
    inline for (.{ Mode.luminance, Mode.fix }) |mode| {
        var ctx: Ctx = .{ .push = push, .pic = .{ .v = image.pixels }, .l = .{ .v = l } };
        try core.parallel.forRange(io, push.height, grain, &ctx, Ctx.Rows(mode).run);
    }
}

test {
    _ = @import("tests/fringe_test.zig");
}
