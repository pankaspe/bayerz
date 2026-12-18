//! Retouching: spots covered with the picture from elsewhere, on the demosaiced picture (linear,
//! balanced, in the sensor's orientation, before the lens is corrected).
//!
//! A spot is a shape (a disc, or a closed line) fading out over its feather, and an offset to
//! its source. `clone` copies the source as it is. `heal` takes the source's texture and gives it
//! the light and colour around the spot: on a ring just outside it the difference between the
//! spot's surroundings and the source's is measured (in stops, per channel), and that difference
//! is spread inside as smoothly as it can be, a membrane through the ring (mean-value coordinates:
//! the solution of Laplace's equation for a polygon, closely, with no iterations, so every pixel
//! is computed on its own, the same on the CPU and the GPU). No edge shows, and the grain is the
//! source's own.
//!
//! Spots run in order, each on what the ones before it left. Each runs in three passes, the
//! GPU's dispatches: the differences on the ring, the spot filled into a scratch picture, the
//! scratch copied back (a spot may read its own area through its source).

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const Allocator = std.mem.Allocator;

pub const Mode = enum(u32) { heal, clone };

pub const Shape = union(enum) {
    /// `centre` in fractions of the picture's width and height, `radius` of its longer side.
    circle: struct { centre: [2]f32, radius: f32 },
    /// Full inside the closed line through `segments` (x0, y0, x1, y1 in fractions of the
    /// width and height, as `mask.flatten` makes them).
    path: []const Pixel,
};

/// A spot on the camera's picture (fractions as `Shape`'s).
pub const Spot = struct {
    shape: Shape,
    /// The offset to the source, in fractions of the picture's width and height.
    source: [2]f32,
    /// A fraction of the longer side.
    feather: f32,
    mode: Mode = .heal,
    opacity: f32 = 1,
};

/// Where an image lies on the camera's picture: image pixel (x, y) covers camera pixels from
/// `origin + step·(x, y)`, sides `step`.
pub const Frame = struct {
    /// The camera's picture's pixel (relative to its crop) at the image's top left corner.
    origin: [2]f32 = .{ 0, 0 },
    /// Camera pixels per image pixel: 1, or 2 for a picture of superpixels.
    step: f32 = 1,
    /// The camera's picture's size.
    size: [2]f32,

    fn long(f: Frame) f32 {
        return @max(f.size[0], f.size[1]);
    }

    /// A position given in fractions, in the image's continuous coordinates (pixel x's centre
    /// at x + 0.5).
    fn at(f: Frame, p: [2]f32) [2]f32 {
        return .{ (p[0] * f.size[0] - f.origin[0]) / f.step, (p[1] * f.size[1] - f.origin[1]) / f.step };
    }
};

pub const Pass = enum(u32) {
    /// The ring's differences, one invocation per point of the ring.
    differences,
    /// The spot into the scratch picture, one invocation per pixel of its box.
    fill,
    /// The scratch picture back into the picture.
    copy,
};

/// One spot's pass. Positions and lengths in the image's pixels.
pub const Push = extern struct {
    count: u32,
    pass: u32,
    width: u32,
    height: u32,
    /// The box the spot changes: its top left pixel and its size.
    box_x: u32,
    box_y: u32,
    box_width: u32,
    box_height: u32,
    /// The offset to the source, whole pixels (`i32` bits).
    dx: u32,
    dy: u32,
    /// 0 a disc (`cx`, `cy`, `radius`), 1 a path (`segments`).
    kind: u32,
    cx: f32,
    cy: f32,
    radius: f32,
    feather: f32,
    seg_first: u32,
    seg_count: u32,
    /// The ring, in `geometry` too: its points (x, y, 0, 0).
    ring_first: u32,
    ring_count: u32,
    /// Each ring point reads the mean of a square of this half side (in pixels).
    half_box: u32,
    /// 1 to heal, 0 to clone.
    heal: u32,
    opacity: f32,

    pub fn with(p: Push, pass: Pass) Push {
        var out = p;
        out.pass = @backingInt(pass);
        out.count = switch (pass) {
            .differences => p.ring_count,
            .fill, .copy => p.box_width * p.box_height,
        };
        return out;
    }
};

/// How many times a workgroup of pass `pass` of `p` costs one of a spot reading no path, ring
/// or box: the fill tests each segment of the path, and when healing walks the ring; the
/// differences read a square per ring point.
pub fn groupWeight(p: Push, pass: Pass) u32 {
    const per = 8; // loop steps worth a plain invocation, about
    const steps: u64 = switch (pass) {
        .differences => (2 * @as(u64, p.half_box) + 1) * (2 * @as(u64, p.half_box) + 1) * 2,
        .fill => p.seg_count + (if (p.heal == 1) @as(u64, p.ring_count) else 0),
        .copy => 0,
    };
    return @intCast(@min(1 + steps / per, std.math.maxInt(u16)));
}

/// The most points of a ring.
pub const max_ring = 128;
/// A ring point every this many pixels, about.
const ring_spacing = 3;
/// How far outside the feather the ring lies, in pixels.
const ring_gap = 2;
/// Added to the light before its logarithm: shadows' noise is not amplified.
const floor = 1.0 / 1024.0;

inline fn smooth(t: f32) f32 {
    const c = @min(@max(t, 0), 1);
    return c * c * (3 - 2 * c);
}

/// The spot's weight at (`x`, `y`) (the image's continuous coordinates): 1 inside, fading to 0
/// over the feather outside. `p` a pointer to a `Push`.
pub inline fn weight(p: anytype, geometry: anytype, x: f32, y: f32) f32 {
    var d: f32 = 0;
    if (p.kind == 0) {
        const ex = x - p.cx;
        const ey = y - p.cy;
        d = @sqrt(ex * ex + ey * ey) - p.radius;
        if (d <= 0) return 1;
    } else {
        var winding: i32 = 0;
        var near: f32 = std.math.inf(f32);
        var k: u32 = 0;
        while (k < p.seg_count) : (k += 1) {
            const sg = geometry.v[p.seg_first + k];
            const dx = sg[2] - sg[0];
            const dy = sg[3] - sg[1];
            const ux = x - sg[0];
            const vy = y - sg[1];
            const side = dx * vy - dy * ux;
            if (sg[1] <= y) {
                if (sg[3] > y and side > 0) winding += 1;
            } else if (sg[3] <= y and side < 0) winding -= 1;
            const len2 = dx * dx + dy * dy;
            const t = if (len2 > 0) @min(@max((ux * dx + vy * dy) / len2, 0), 1) else 0;
            const qx = ux - t * dx;
            const qy = vy - t * dy;
            near = @min(near, qx * qx + qy * qy);
        }
        if (winding != 0) return 1;
        d = @sqrt(near);
    }
    if (!(p.feather > 0)) return 0;
    return 1 - smooth(d / p.feather);
}

/// Pixel (`x`, `y`) of `pic`, the nearest within it.
inline fn read(pic: anytype, w: u32, h: u32, x: i32, y: i32) Pixel {
    var cx: i32 = x;
    var cy: i32 = y;
    if (cx < 0) cx = 0;
    if (cy < 0) cy = 0;
    const wi: i32 = @bitCast(w);
    const hi: i32 = @bitCast(h);
    if (cx > wi - 1) cx = wi - 1;
    if (cy > hi - 1) cy = hi - 1;
    const ux: u32 = @bitCast(cx);
    const uy: u32 = @bitCast(cy);
    return pic.v[uy * w + ux];
}

inline fn stops(v: f32) f32 {
    return std.math.log2(@max(v, 0) + floor);
}

/// The membrane at (`x`, `y`): the ring's differences spread inside it (mean-value
/// coordinates).
inline fn membrane(p: anytype, geometry: anytype, diffs: anytype, x: f32, y: f32) Pixel {
    const first = p.ring_first;
    const n = p.ring_count;
    const b0 = geometry.v[first];
    var px: f32 = b0[0] - x;
    var py: f32 = b0[1] - y;
    var pr: f32 = @sqrt(px * px + py * py);
    var pd: Pixel = diffs.v[first];
    if (pr < 1e-3) return pd;
    var num: Pixel = @splat(0);
    var den: f32 = 0;
    var k: u32 = 1;
    while (k <= n) : (k += 1) {
        const idx = if (k == n) first else first + k;
        const b = geometry.v[idx];
        const ex = b[0] - x;
        const ey = b[1] - y;
        const r = @sqrt(ex * ex + ey * ey);
        const d = diffs.v[idx];
        if (r < 1e-3) return d;
        const cross = px * ey - py * ex;
        const dot = px * ex + py * ey;
        const below = pr * r + dot;
        // tan(α/2) of the angle the edge spans seen from the point; none when the point lies
        // on the edge.
        if (below > 1e-6 * pr * r) {
            const t = cross / below;
            num += @as(Pixel, @splat(t / pr)) * pd + @as(Pixel, @splat(t / r)) * d;
            den += t / pr + t / r;
        }
        px = ex;
        py = ey;
        pr = r;
        pd = d;
    }
    if (!(@abs(den) > 1e-20)) return @splat(0);
    return num / @as(Pixel, @splat(den));
}

/// Invocation `i` of pass `p` (a pointer to a `Push`): `pic` the picture, `scratch` the spot's
/// box, `geometry` rings and segments, `diffs` the rings' differences.
pub inline fn pixel(p: anytype, pic: anytype, scratch: anytype, geometry: anytype, diffs: anytype, i: u32) void {
    const w = p.width;
    const h = p.height;
    const dx: i32 = @bitCast(p.dx);
    const dy: i32 = @bitCast(p.dy);
    if (p.pass == @backingInt(Pass.differences)) {
        const b = geometry.v[p.ring_first + i];
        const bx: i32 = @intFromFloat(@floor(b[0]));
        const by: i32 = @intFromFloat(@floor(b[1]));
        const hb: i32 = @bitCast(p.half_box);
        var sum: Pixel = @splat(0);
        var yy: i32 = -hb;
        while (yy <= hb) : (yy += 1) {
            var xx: i32 = -hb;
            while (xx <= hb) : (xx += 1) {
                const t = read(pic, w, h, bx + xx, by + yy);
                const s = read(pic, w, h, bx + xx + dx, by + yy + dy);
                sum += Pixel{ stops(t[0]) - stops(s[0]), stops(t[1]) - stops(s[1]), stops(t[2]) - stops(s[2]), 0 };
            }
        }
        const side: f32 = @floatFromInt(2 * hb + 1);
        diffs.v[p.ring_first + i] = sum / @as(Pixel, @splat(side * side));
        return;
    }
    const x = p.box_x + i % p.box_width;
    const y = p.box_y + i / p.box_width;
    if (p.pass == @backingInt(Pass.copy)) {
        pic.v[y * w + x] = scratch.v[i];
        return;
    }
    const t = pic.v[y * w + x];
    const fx = @as(f32, @floatFromInt(x)) + 0.5;
    const fy = @as(f32, @floatFromInt(y)) + 0.5;
    const amount = weight(p, geometry, fx, fy) * p.opacity;
    if (!(amount > 0)) {
        scratch.v[i] = t;
        return;
    }
    const xi: i32 = @bitCast(x);
    const yi: i32 = @bitCast(y);
    const s = read(pic, w, h, xi + dx, yi + dy);
    var to = s;
    if (p.heal == 1) {
        const m = membrane(p, geometry, diffs, fx, fy);
        to = .{
            std.math.exp2(stops(s[0]) + m[0]) - floor,
            std.math.exp2(stops(s[1]) + m[1]) - floor,
            std.math.exp2(stops(s[2]) + m[2]) - floor,
            s[3],
        };
    }
    scratch.v[i] = .{ t[0] + (to[0] - t[0]) * amount, t[1] + (to[1] - t[1]) * amount, t[2] + (to[2] - t[2]) * amount, t[3] };
}

// --- The spots laid on an image -------------------------------------------------------------

/// The spots of an image as passes: one `Push` per spot that touches it, the rings and
/// segments they read, and the largest box (the scratch picture's size).
pub const Layout = struct {
    pushes: []Push,
    geometry: []Pixel,
    /// Points of all the rings (the differences' size).
    rings: u32,
    /// The largest box, in pixels.
    scratch: u32,

    pub fn deinit(l: *Layout, gpa: Allocator) void {
        gpa.free(l.pushes);
        gpa.free(l.geometry);
        l.* = undefined;
    }
};

/// The spots of `spots` that touch a `width` × `height` image lying at `frame`, as passes.
pub fn layout(gpa: Allocator, spots: []const Spot, frame: Frame, width: u32, height: u32) Allocator.Error!Layout {
    var pushes: std.ArrayList(Push) = .empty;
    defer pushes.deinit(gpa);
    var rings: std.ArrayList(Pixel) = .empty;
    defer rings.deinit(gpa);
    var segments: std.ArrayList(Pixel) = .empty;
    defer segments.deinit(gpa);
    var scratch: u32 = 0;
    const long = frame.long();
    for (spots) |s| {
        const feather = s.feather * long / frame.step;
        var p: Push = .{
            .count = 0,
            .pass = 0,
            .width = width,
            .height = height,
            .box_x = 0,
            .box_y = 0,
            .box_width = 0,
            .box_height = 0,
            .dx = @bitCast(@as(i32, @intFromFloat(@round(std.math.clamp(s.source[0] * frame.size[0] / frame.step, -1e7, 1e7))))),
            .dy = @bitCast(@as(i32, @intFromFloat(@round(std.math.clamp(s.source[1] * frame.size[1] / frame.step, -1e7, 1e7))))),
            .kind = 0,
            .cx = 0,
            .cy = 0,
            .radius = 0,
            .feather = feather,
            .seg_first = 0,
            .seg_count = 0,
            .ring_first = 0,
            .ring_count = 0,
            .half_box = 1,
            .heal = @intFromBool(s.mode == .heal),
            .opacity = s.opacity,
        };
        // The shape's bounds, in the image's coordinates.
        var lo: [2]f32 = undefined;
        var hi: [2]f32 = undefined;
        switch (s.shape) {
            .circle => |c| {
                const at = frame.at(c.centre);
                p.cx = at[0];
                p.cy = at[1];
                p.radius = c.radius * long / frame.step;
                lo = .{ at[0] - p.radius, at[1] - p.radius };
                hi = .{ at[0] + p.radius, at[1] + p.radius };
            },
            .path => |segs| {
                p.kind = 1;
                lo = @splat(std.math.inf(f32));
                hi = @splat(-std.math.inf(f32));
                // Closed: every point starts a segment.
                for (segs) |sg| {
                    const a = frame.at(.{ sg[0], sg[1] });
                    for (0..2) |j| {
                        lo[j] = @min(lo[j], a[j]);
                        hi[j] = @max(hi[j], a[j]);
                    }
                }
            },
        }
        const margin = feather + 1;
        const fw: f32 = @floatFromInt(width);
        const fh: f32 = @floatFromInt(height);
        const x0 = std.math.clamp(@floor(lo[0] - margin), 0, fw);
        const y0 = std.math.clamp(@floor(lo[1] - margin), 0, fh);
        const x1 = std.math.clamp(@ceil(hi[0] + margin), 0, fw);
        const y1 = std.math.clamp(@ceil(hi[1] + margin), 0, fh);
        if (!(x1 > x0 and y1 > y0)) continue;
        p.box_x = @intFromFloat(x0);
        p.box_y = @intFromFloat(y0);
        p.box_width = @intFromFloat(x1 - x0);
        p.box_height = @intFromFloat(y1 - y0);
        scratch = @max(scratch, p.box_width * p.box_height);
        if (s.shape == .path) {
            p.seg_first = @intCast(segments.items.len);
            p.seg_count = @intCast(s.shape.path.len);
            for (s.shape.path) |sg| {
                const a = frame.at(.{ sg[0], sg[1] });
                const b = frame.at(.{ sg[2], sg[3] });
                try segments.append(gpa, .{ a[0], a[1], b[0], b[1] });
            }
        }
        if (s.mode == .heal) {
            p.ring_first = @intCast(rings.items.len);
            const spacing = try ring(gpa, &rings, p, segments.items);
            p.ring_count = @intCast(rings.items.len - p.ring_first);
            p.half_box = @intFromFloat(std.math.clamp(@round(spacing / 2), 1, 4));
        }
        try pushes.append(gpa, p);
    }
    // Rings first, then segments: the pushes' indices into the segments move by the rings.
    const geometry = try gpa.alloc(Pixel, rings.items.len + segments.items.len);
    errdefer gpa.free(geometry);
    @memcpy(geometry[0..rings.items.len], rings.items);
    @memcpy(geometry[rings.items.len..], segments.items);
    const out = try pushes.toOwnedSlice(gpa);
    for (out) |*p| p.seg_first += @intCast(rings.items.len);
    return .{ .pushes = out, .geometry = geometry, .rings = @intCast(rings.items.len), .scratch = scratch };
}

/// Appends spot `p`'s ring (its shape grown by the feather and a gap) to `out`; returns the
/// spacing of its points.
fn ring(gpa: Allocator, out: *std.ArrayList(Pixel), p: Push, segments: []const Pixel) Allocator.Error!f32 {
    const grow = p.feather + ring_gap;
    if (p.kind == 0) {
        const r = p.radius + grow;
        const n = ringPoints(2 * std.math.pi * r);
        for (0..n) |k| {
            const a = 2 * std.math.pi * @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(n));
            try out.append(gpa, .{ p.cx + r * @cos(a), p.cy + r * @sin(a), 0, 0 });
        }
        return 2 * std.math.pi * r / @as(f32, @floatFromInt(n));
    }
    const segs = segments[p.seg_first..][0..p.seg_count];
    var length: f32 = 0;
    var area: f32 = 0;
    for (segs) |sg| {
        length += @sqrt((sg[2] - sg[0]) * (sg[2] - sg[0]) + (sg[3] - sg[1]) * (sg[3] - sg[1]));
        area += sg[0] * sg[3] - sg[2] * sg[1];
    }
    const n = ringPoints(length + 2 * std.math.pi * grow);
    const spacing = length / @as(f32, @floatFromInt(n));
    // Outward is to the right of the line when it runs anticlockwise (rows going down).
    const out_sign: f32 = if (area > 0) -1 else 1;
    var seg: usize = 0;
    var along: f32 = 0;
    for (0..n) |k| {
        const want = spacing * @as(f32, @floatFromInt(k));
        // The segment holding the point `want` along the line.
        while (seg + 1 < segs.len) {
            const sg = segs[seg];
            const l = @sqrt((sg[2] - sg[0]) * (sg[2] - sg[0]) + (sg[3] - sg[1]) * (sg[3] - sg[1]));
            if (along + l > want) break;
            along += l;
            seg += 1;
        }
        const sg = segs[seg];
        const dx = sg[2] - sg[0];
        const dy = sg[3] - sg[1];
        const l = @sqrt(dx * dx + dy * dy);
        const t = if (l > 0) std.math.clamp((want - along) / l, 0, 1) else 0;
        const ux = if (l > 0) dx / l else 1;
        const uy = if (l > 0) dy / l else 0;
        // The normal, out of the shape.
        const nx = -uy * out_sign;
        const ny = ux * out_sign;
        try out.append(gpa, .{ sg[0] + t * dx + nx * grow, sg[1] + t * dy + ny * grow, 0, 0 });
    }
    return spacing;
}

fn ringPoints(length: f32) usize {
    return @intFromFloat(std.math.clamp(@ceil(length / ring_spacing), 12, max_ring));
}

const Pixels = struct { v: []Pixel };

/// Covers `spots` in `image` (lying at `frame` on the camera's picture), in place, in order.
pub fn apply(gpa: Allocator, io: std.Io, image: core.Image, spots: []const Spot, frame: Frame) (Allocator.Error || error{Canceled})!void {
    if (spots.len == 0) return;
    var l = try layout(gpa, spots, frame, image.width, image.height);
    defer l.deinit(gpa);
    if (l.pushes.len == 0) return;
    const scratch = try gpa.alloc(Pixel, l.scratch);
    defer gpa.free(scratch);
    const diffs = try gpa.alloc(Pixel, l.rings);
    defer gpa.free(diffs);
    const Ctx = struct {
        push: Push,
        pic: Pixels,
        scratch: Pixels,
        geometry: Pixels,
        diffs: Pixels,

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            const bw = c.push.box_width;
            for (begin..end) |row| for (0..bw) |col| pixel(&c.push, c.pic, c.scratch, c.geometry, c.diffs, @intCast(row * bw + col));
        }
    };
    const cpus = core.parallel.cpuCount();
    for (l.pushes) |p| {
        var ctx: Ctx = .{ .push = p.with(.differences), .pic = .{ .v = image.pixels }, .scratch = .{ .v = scratch }, .geometry = .{ .v = l.geometry }, .diffs = .{ .v = diffs } };
        for (0..p.ring_count) |i| pixel(&ctx.push, ctx.pic, ctx.scratch, ctx.geometry, ctx.diffs, @intCast(i));
        ctx.push = p.with(.fill);
        try core.parallel.forRange(io, p.box_height, core.parallel.suggestGrain(cpus, p.box_height, 8), &ctx, Ctx.rows);
        for (0..p.box_height) |row| {
            const at = (p.box_y + row) * p.width + p.box_x;
            @memcpy(image.pixels[at..][0..p.box_width], scratch[row * p.box_width ..][0..p.box_width]);
        }
    }
}

/// The part of the camera's picture (its pixels, relative to its crop; size `size`) that the
/// spots touching `area` read: their boxes, their sources and rings, and so on for the spots
/// those reach. Null when no spot touches `area`.
pub fn reach(spots: []const Spot, size: [2]f32, area: core.Rect) ?core.Rect {
    var lo: [2]f32 = .{ @floatFromInt(area.x), @floatFromInt(area.y) };
    var hi: [2]f32 = .{ lo[0] + @as(f32, @floatFromInt(area.width)), lo[1] + @as(f32, @floatFromInt(area.height)) };
    const long = @max(size[0], size[1]);
    var any = false;
    // A spot read through another's source needs that one's too: until nothing grows. A
    // round that grows takes in another spot, so one more than the spots settles any chain.
    var round: usize = 0;
    while (round <= spots.len) : (round += 1) {
        var grew = false;
        for (spots) |s| {
            const b = bounds(s, size);
            const pad = s.feather * long + ring_gap + 4 + 2;
            const t0: [2]f32 = .{ b[0] - pad, b[1] - pad };
            const t1: [2]f32 = .{ b[2] + pad, b[3] + pad };
            if (t1[0] <= lo[0] or t0[0] >= hi[0] or t1[1] <= lo[1] or t0[1] >= hi[1]) continue;
            any = true;
            const d: [2]f32 = .{ s.source[0] * size[0], s.source[1] * size[1] };
            for ([_][2]f32{ t0, t1, .{ t0[0] + d[0], t0[1] + d[1] }, .{ t1[0] + d[0], t1[1] + d[1] } }) |q| for (0..2) |j| {
                if (q[j] < lo[j]) {
                    lo[j] = q[j];
                    grew = true;
                }
                if (q[j] > hi[j]) {
                    hi[j] = q[j];
                    grew = true;
                }
            };
        }
        if (!grew) break;
    }
    if (!any) return null;
    const x0 = std.math.clamp(@floor(lo[0]), 0, size[0]);
    const y0 = std.math.clamp(@floor(lo[1]), 0, size[1]);
    const x1 = std.math.clamp(@ceil(hi[0]), 0, size[0]);
    const y1 = std.math.clamp(@ceil(hi[1]), 0, size[1]);
    return .{ .x = @intFromFloat(x0), .y = @intFromFloat(y0), .width = @intFromFloat(x1 - x0), .height = @intFromFloat(y1 - y0) };
}

/// The part of the camera's picture (size `size`) `findSource` searches for `spot`'s source:
/// the spot and the farthest place tried around it, within the picture. Null when empty.
pub fn searchArea(spot: Spot, size: [2]f32) ?core.Rect {
    const b = bounds(spot, size);
    const long = @max(size[0], size[1]);
    const feather = spot.feather * long;
    const own: f32 = switch (spot.shape) {
        .circle => |c| c.radius * long,
        .path => |segs| blk: {
            var area: f32 = 0;
            for (segs) |sg| area += (sg[0] * sg[3] - sg[2] * sg[1]) * size[0] * size[1];
            break :blk @sqrt(@abs(area) / 2 / std.math.pi);
        },
    };
    const pad = (own + feather) * distances[distances.len - 1] + feather + ring_gap + 8;
    const x0 = std.math.clamp(@floor(b[0] - pad), 0, size[0]);
    const y0 = std.math.clamp(@floor(b[1] - pad), 0, size[1]);
    const x1 = std.math.clamp(@ceil(b[2] + pad), 0, size[0]);
    const y1 = std.math.clamp(@ceil(b[3] + pad), 0, size[1]);
    if (!(x1 > x0 and y1 > y0)) return null;
    return .{ .x = @intFromFloat(x0), .y = @intFromFloat(y0), .width = @intFromFloat(x1 - x0), .height = @intFromFloat(y1 - y0) };
}

/// Spot `s`'s shape's bounds (x0, y0, x1, y1) in the camera's pixels.
fn bounds(s: Spot, size: [2]f32) [4]f32 {
    switch (s.shape) {
        .circle => |c| {
            const r = c.radius * @max(size[0], size[1]);
            const x = c.centre[0] * size[0];
            const y = c.centre[1] * size[1];
            return .{ x - r, y - r, x + r, y + r };
        },
        .path => |segs| {
            var b: [4]f32 = .{ std.math.inf(f32), std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };
            for (segs) |sg| {
                b[0] = @min(b[0], sg[0] * size[0]);
                b[1] = @min(b[1], sg[1] * size[1]);
                b[2] = @max(b[2], sg[0] * size[0]);
                b[3] = @max(b[3], sg[1] * size[1]);
            }
            return b;
        },
    }
}

// --- The source found --------------------------------------------------------------------

/// Directions tried around a spot.
const directions = 24;
/// Distances tried, in sizes of the spot.
const distances = [_]f32{ 2.1, 2.6, 3.3, 4.2, 5.4 };

/// Where `spot`'s source is best taken from in `image` (lying at `frame`): the place nearby
/// whose surroundings look most like the spot's, its area clear of the spot itself, within the
/// image. The offset in fractions of the picture's width and height; null when none fits.
pub fn findSource(gpa: Allocator, image: core.Image, frame: Frame, spot: Spot) Allocator.Error!?[2]f32 {
    var probe = spot;
    probe.source = .{ 0, 0 };
    probe.mode = .heal;
    var l = try layout(gpa, &.{probe}, frame, image.width, image.height);
    defer l.deinit(gpa);
    if (l.pushes.len == 0) return null;
    const p = l.pushes[0];
    const ring_pts = l.geometry[p.ring_first..][0..p.ring_count];
    // The spot's size: a disc's radius, a path's area as a disc's, with the feather.
    const size: f32 = blk: {
        if (p.kind == 0) break :blk p.radius + p.feather;
        var area: f32 = 0;
        for (l.geometry[p.seg_first..][0..p.seg_count]) |sg| area += sg[0] * sg[3] - sg[2] * sg[1];
        break :blk @sqrt(@abs(area) / 2 / std.math.pi) + p.feather;
    };
    const geo: Pixels = .{ .v = l.geometry };
    const pic: Pixels = .{ .v = image.pixels };
    const w = image.width;
    const h = image.height;
    const fw: f32 = @floatFromInt(w);
    const fh: f32 = @floatFromInt(h);
    const hb: i32 = @intCast(p.half_box);
    var best: ?[2]f32 = null;
    var best_score: f32 = std.math.inf(f32);
    for (distances) |k| for (0..directions) |j| {
        const a = 2 * std.math.pi * @as(f32, @floatFromInt(j)) / directions;
        const ox = @round(k * size * @cos(a));
        const oy = @round(k * size * @sin(a));
        // Its ring and its box within the image, its ring clear of the spot.
        const fits = for (ring_pts) |b| {
            const qx = b[0] + ox;
            const qy = b[1] + oy;
            if (qx < 0 or qy < 0 or qx >= fw or qy >= fh) break false;
            if (weight(&p, geo, qx, qy) > 0) break false;
        } else true;
        if (!fits) continue;
        const bx0: f32 = @floatFromInt(p.box_x);
        const by0: f32 = @floatFromInt(p.box_y);
        if (bx0 + ox < 0 or by0 + oy < 0 or bx0 + ox + @as(f32, @floatFromInt(p.box_width)) > fw or by0 + oy + @as(f32, @floatFromInt(p.box_height)) > fh) continue;
        // The source's area must not take in the spot: its points moved back by the offset
        // fall outside it.
        if (overlaps(&p, geo, ring_pts, ox, oy)) continue;
        var score: f32 = 0;
        for (ring_pts) |b| {
            const bx: i32 = @intFromFloat(@floor(b[0]));
            const by: i32 = @intFromFloat(@floor(b[1]));
            const dx: i32 = @intFromFloat(ox);
            const dy: i32 = @intFromFloat(oy);
            var t: Pixel = @splat(0);
            var s: Pixel = @splat(0);
            var yy: i32 = -hb;
            while (yy <= hb) : (yy += 1) {
                var xx: i32 = -hb;
                while (xx <= hb) : (xx += 1) {
                    const tv = read(pic, w, h, bx + xx, by + yy);
                    const sv = read(pic, w, h, bx + xx + dx, by + yy + dy);
                    t += Pixel{ stops(tv[0]), stops(tv[1]), stops(tv[2]), 0 };
                    s += Pixel{ stops(sv[0]), stops(sv[1]), stops(sv[2]), 0 };
                }
            }
            const e = t - s;
            const n: f32 = @floatFromInt((2 * hb + 1) * (2 * hb + 1));
            score += (e[0] * e[0] + e[1] * e[1] + e[2] * e[2]) / (n * n);
        }
        score = score / @as(f32, @floatFromInt(ring_pts.len)) * (1 + 0.05 * k);
        if (score < best_score) {
            best_score = score;
            best = .{ ox * frame.step / frame.size[0], oy * frame.step / frame.size[1] };
        }
    };
    return best;
}

/// Whether the spot moved by (`ox`, `oy`) covers any of the spot's own area: a grid of its box
/// (and its ring) tested.
fn overlaps(p: *const Push, geo: Pixels, ring_pts: []const Pixel, ox: f32, oy: f32) bool {
    for (ring_pts) |b| if (weight(p, geo, b[0] - ox, b[1] - oy) > 0) return true;
    const steps = 12;
    for (0..steps + 1) |j| for (0..steps + 1) |i| {
        const x = @as(f32, @floatFromInt(p.box_x)) + @as(f32, @floatFromInt(p.box_width)) * @as(f32, @floatFromInt(i)) / steps;
        const y = @as(f32, @floatFromInt(p.box_y)) + @as(f32, @floatFromInt(p.box_height)) * @as(f32, @floatFromInt(j)) / steps;
        if (weight(p, geo, x, y) > 0 and weight(p, geo, x + ox, y + oy) > 0) return true;
    };
    return false;
}

test {
    _ = @import("tests/retouch_test.zig");
}
