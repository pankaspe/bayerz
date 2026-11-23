//! RCD demosaicing on the GPU, in six passes over the whole picture (`Push.pass`), each one
//! pixel per invocation, reading the planes the passes before it wrote. The formulas are the
//! CPU kernel's, term for term; where it works in tiles with a mirrored halo, this reads the
//! planes through a mirrored coordinate, which is the same picture.

const k = @import("bz_kernels");
const common = @import("common.zig");

const eps = k.demosaic.eps;
const weight_floor = k.demosaic.weight_floor;

const cfa = common.storage(common.Floats, "cfa", 0);
const lpf = common.storage(common.Floats, "lpf", 1);
const dir = common.storage(common.Floats, "dir", 2);
const vertical = common.storage(common.Floats, "vertical", 3);
const green = common.storage(common.Floats, "green", 4);
const red = common.storage(common.Floats, "red", 5);
const blue = common.storage(common.Floats, "blue", 6);
const out = common.storage(common.Pixels, "out", 7);
const push = common.push(k.demosaic.Push);

const Size = struct { w: i32, h: i32 };

/// `i` mirrored into [0, n) about the first and last pixel (a pixel keeps its colour).
inline fn mirror(i: i32, n: i32) i32 {
    const period = 2 * (n - 1);
    const m = @mod(i, period);
    return if (m >= n) period - m else m;
}

inline fn index(s: Size, x: i32, y: i32) u32 {
    return @bitCast(mirror(y, s.h) * s.w + mirror(x, s.w));
}

inline fn colorAt(x: i32, y: i32) u32 {
    const site: u32 = @bitCast(((y & 1) * 2 + (x & 1)) * 8);
    return (push.colors >> @as(u5, @truncate(site))) & 0xff;
}

inline fn pos(v: f32) f32 {
    return @max(v, 0);
}

inline fn similarity(step: f32) f32 {
    return 1 / (weight_floor + step * step);
}

/// Squared differences along (dx, dy), as the CPU's `activity`.
inline fn activity(s: Size, x: i32, y: i32, dx: i32, dy: i32) f32 {
    const m3 = cfa.v[index(s, x - 3 * dx, y - 3 * dy)];
    const m2 = cfa.v[index(s, x - 2 * dx, y - 2 * dy)];
    const m1 = cfa.v[index(s, x - dx, y - dy)];
    const c = cfa.v[index(s, x, y)];
    const p1 = cfa.v[index(s, x + dx, y + dy)];
    const p2 = cfa.v[index(s, x + 2 * dx, y + 2 * dy)];
    const p3 = cfa.v[index(s, x + 3 * dx, y + 3 * dy)];
    const a = m3 - m1;
    const b = m2 - c;
    const d = m1 - p1;
    const e = c - p2;
    const f = p1 - p3;
    return a * a + 2 * (b * b + d * d + e * e) + f * f;
}

/// One cardinal estimate of the green at (x, y): the neighbour's green at the level of the
/// site, by the ratio of the low-passes.
inline fn estimate(s: Size, x: i32, y: i32, dx: i32, dy: i32) f32 {
    const l = lpf.v[index(s, x, y)];
    const far = lpf.v[index(s, x + 2 * dx, y + 2 * dy)];
    return cfa.v[index(s, x + dx, y + dy)] * (2 * l / (eps + l + far));
}

/// The change along (dx, dy) toward one side (`sign`), for weighting that side's estimate.
inline fn gradient(s: Size, x: i32, y: i32, sign: i32, dx: i32, dy: i32) f32 {
    const c = cfa.v[index(s, x, y)];
    const p1 = cfa.v[index(s, x + sign * dx, y + sign * dy)];
    const m1 = cfa.v[index(s, x - sign * dx, y - sign * dy)];
    const p2 = cfa.v[index(s, x + 2 * sign * dx, y + 2 * sign * dy)];
    const p3 = cfa.v[index(s, x + 3 * sign * dx, y + 3 * sign * dy)];
    const p4 = cfa.v[index(s, x + 4 * sign * dx, y + 4 * sign * dy)];
    return eps + @abs(p1 - m1) + @abs(c - p2) + @abs(p1 - p3) + @abs(p2 - p4);
}

inline fn passLowPass(s: Size, x: i32, y: i32) f32 {
    const n = pos(cfa.v[index(s, x, y - 1)]);
    const so = pos(cfa.v[index(s, x, y + 1)]);
    return 0.25 * pos(cfa.v[index(s, x, y)]) + 0.125 * (n + so + pos(cfa.v[index(s, x - 1, y)]) + pos(cfa.v[index(s, x + 1, y)])) +
        0.0625 * (pos(cfa.v[index(s, x - 1, y - 1)]) + pos(cfa.v[index(s, x + 1, y - 1)]) + pos(cfa.v[index(s, x - 1, y + 1)]) + pos(cfa.v[index(s, x + 1, y + 1)]));
}

inline fn passDirection(s: Size, x: i32, y: i32) f32 {
    const v = activity(s, x, y, 0, 1);
    const hz = activity(s, x, y, 1, 0);
    return (hz + eps * eps) / (v + hz + 2 * eps * eps);
}

inline fn passSmooth(s: Size, x: i32, y: i32) f32 {
    const own = dir.v[index(s, x, y)];
    const around = 0.25 * (dir.v[index(s, x - 1, y - 1)] + dir.v[index(s, x + 1, y - 1)] + dir.v[index(s, x - 1, y + 1)] + dir.v[index(s, x + 1, y + 1)]);
    return if (@abs(0.5 - own) >= @abs(0.5 - around)) own else around;
}

inline fn passGreen(s: Size, x: i32, y: i32) f32 {
    if (colorAt(x, y) == 1) return cfa.v[index(s, x, y)];
    const north = estimate(s, x, y, 0, -1);
    const south = estimate(s, x, y, 0, 1);
    const west = estimate(s, x, y, -1, 0);
    const east = estimate(s, x, y, 1, 0);
    const ng = gradient(s, x, y, -1, 0, 1);
    const sg = gradient(s, x, y, 1, 0, 1);
    const wg = gradient(s, x, y, -1, 1, 0);
    const eg = gradient(s, x, y, 1, 1, 0);
    const vert = (sg * north + ng * south) / (ng + sg);
    const horz = (eg * west + wg * east) / (wg + eg);
    const v = vertical.v[index(s, x, y)];
    const g = v * vert + (1 - v) * horz;
    const n = cfa.v[index(s, x, y - 1)];
    const so = cfa.v[index(s, x, y + 1)];
    const w = cfa.v[index(s, x - 1, y)];
    const e = cfa.v[index(s, x + 1, y)];
    const lo = @min(@min(n, so), @min(w, e));
    const hi = @max(@max(n, so), @max(w, e));
    return @max(lo, @min(g, hi));
}

/// The colour difference at a red or blue site from its four diagonal neighbours.
inline fn diagonal(s: Size, x: i32, y: i32) f32 {
    const g0 = green.v[index(s, x, y)];
    var num: f32 = 0;
    var den: f32 = 0;
    inline for (.{ .{ -1, -1 }, .{ 1, -1 }, .{ -1, 1 }, .{ 1, 1 } }) |o| {
        const at = index(s, x + o[0], y + o[1]);
        const w = similarity(green.v[at] - g0);
        num += w * (cfa.v[at] - green.v[at]);
        den += w;
    }
    return num / den;
}

/// The colour difference at a green site from its cardinal neighbours, in `plane`.
inline fn cardinal(comptime plane: *addrspace(.storage_buffer) common.Floats, s: Size, x: i32, y: i32) f32 {
    const g0 = green.v[index(s, x, y)];
    var num: f32 = 0;
    var den: f32 = 0;
    inline for (.{ .{ 0, -1 }, .{ 0, 1 }, .{ -1, 0 }, .{ 1, 0 } }) |o| {
        const at = index(s, x + o[0], y + o[1]);
        const w = similarity(green.v[at] - g0);
        num += w * (plane.v[at] - green.v[at]);
        den += w;
    }
    return num / den;
}

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (i >= push.width * push.height) return;
    // Bit casts, not `@intCast`: between the signed and unsigned 32-bit types the SPIR-V
    // backend of Zig 0.17.1 stores the unsigned value in the signed variable without
    // converting it. Every value here is below 2^31.
    const w: i32 = @bitCast(push.width);
    const h: i32 = @bitCast(push.height);
    const s: Size = .{ .w = w, .h = h };
    const x: i32 = @bitCast(i % push.width);
    const y: i32 = @bitCast(i / push.width);
    switch (push.pass) {
        0 => lpf.v[i] = passLowPass(s, x, y),
        1 => dir.v[i] = passDirection(s, x, y),
        2 => vertical.v[i] = passSmooth(s, x, y),
        3 => green.v[i] = passGreen(s, x, y),
        4 => switch (colorAt(x, y)) {
            0 => {
                red.v[i] = cfa.v[i];
                blue.v[i] = green.v[i] + diagonal(s, x, y);
            },
            2 => {
                blue.v[i] = cfa.v[i];
                red.v[i] = green.v[i] + diagonal(s, x, y);
            },
            else => {},
        },
        else => {
            const g = green.v[i];
            if (colorAt(x, y) == 1) {
                const r = g + cardinal(red, s, x, y);
                const b = g + cardinal(blue, s, x, y);
                out.v[i] = .{ r, g, b, 1 };
            } else {
                out.v[i] = .{ red.v[i], g, blue.v[i], 1 };
            }
        },
    }
}
