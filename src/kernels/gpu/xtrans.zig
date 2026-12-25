//! X-Trans demosaicing on the GPU: the CPU's `xtrans`, in passes over the whole picture
//! (`Push.pass`), each reading the planes the passes before it wrote; and the half-size picture.

const k = @import("bz_kernels");
const common = @import("common.zig");
const xt = k.xtrans;

const cfa = common.storage(common.Floats, "cfa", 0);
const table = common.storage(common.Floats, "table", 1);
const light = common.storage(common.Floats, "light", 2);
const xx = common.storage(common.Floats, "xx", 3);
const xy = common.storage(common.Floats, "xy", 4);
const yy = common.storage(common.Floats, "yy", 5);
const class = common.storage(common.Floats, "class", 6);
const out = common.storage(common.Pixels, "out", 7);
const push = common.push(xt.Push);

/// Site (x, y); `edge` when it may lie past the picture's.
inline fn index(x: i32, y: i32, comptime edge: bool) u32 {
    const w: i32 = @bitCast(push.width);
    if (!edge) return @bitCast(y * w + x);
    const h: i32 = @bitCast(push.height);
    return @bitCast(xt.fold(y, h, push.first_y, push.span_y) * w + xt.fold(x, w, push.first_x, push.span_x));
}

/// The site of the picture nearest to (x, y).
inline fn nearest(x: i32, y: i32) u32 {
    const w: i32 = @bitCast(push.width);
    const h: i32 = @bitCast(push.height);
    const cx: i32 = if (x < 0) 0 else if (x >= w) w - 1 else x;
    const cy: i32 = if (y < 0) 0 else if (y >= h) h - 1 else y;
    return @bitCast(cy * w + cx);
}

/// Whether every site within `n` of (x, y) is in the picture.
inline fn inside(x: u32, y: u32, comptime n: u32) bool {
    return x >= n and y >= n and x + n < push.width and y + n < push.height;
}

/// Where a site lies in the pattern: its kind and its turn, as the table has them.
const Lie = struct { kind: u32, a: f32, b: f32, c: f32, d: f32, swap: bool, red: bool };

inline fn lieOf(x: u32, y: u32) Lie {
    const px = (x + push.phase_x) % 6;
    const py = (y + push.phase_y) % 6;
    const at = xt.At.lie + (py * 6 + px) * 6;
    const kind = table.v[at];
    var red = false;
    inline for (0..36) |s| {
        if (xt.canon.colors[s] == 0 and py * 6 + px == s) red = true;
    }
    return .{
        .kind = if (kind == 0) 0 else if (kind == 1) 1 else 2,
        .a = table.v[at + 1],
        .b = table.v[at + 2],
        .c = table.v[at + 3],
        .d = table.v[at + 4],
        .swap = table.v[at + 5] != 0,
        .red = red,
    };
}

/// A turn's value as a whole number: -1, 0 or 1.
inline fn whole(v: f32) i32 {
    return if (v > 0.5) 1 else if (v < -0.5) -1 else 0;
}

const Two = struct { first: f32, second: f32 };

/// The sites about (x, y) by the filters at `first` and `second` of the table.
inline fn filtered(x: i32, y: i32, l: Lie, first: u32, second: u32, comptime edge: bool) Two {
    const a = whole(l.a);
    const b = whole(l.b);
    const c = whole(l.c);
    const d = whole(l.d);
    var s0: f32 = 0;
    var s1: f32 = 0;
    var t: u32 = 0;
    var dy: i32 = -xt.radius;
    while (dy <= xt.radius) : (dy += 1) {
        var dx: i32 = -xt.radius;
        while (dx <= xt.radius) : (dx += 1) {
            const v = cfa.v[index(x + a * dx + b * dy, y + c * dx + d * dy, edge)];
            s0 += v * table.v[first + t];
            s1 += v * table.v[second + t];
            t += 1;
        }
    }
    return .{ .first = s0, .second = s1 };
}

const Structure = struct { xx: f32, xy: f32, yy: f32, light: f32 };

/// The slopes' products and the light about (x, y), averaged over the window.
inline fn structure(x: i32, y: i32, comptime edge: bool) Structure {
    var s: Structure = .{ .xx = 0, .xy = 0, .yy = 0, .light = 0 };
    inline for (xt.window, 0..) |wy, j| inline for (xt.window, 0..) |wx, n| {
        const sx = x + (@as(i32, n) - 2);
        const sy = y + (@as(i32, j) - 2);
        const at = if (edge) nearest(sx, sy) else index(sx, sy, false);
        const w = wx * wy;
        s.xx += w * xx.v[at];
        s.yy += w * yy.v[at];
        s.light += w * light.v[at];
        s.xy += w * xy.v[at];
    };
    return s;
}

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = common.invocation();
    if (push.pass == xt.Push.half_pass) {
        const width = push.width / 2;
        if (i >= width * (push.height / 2)) return;
        out.v[i] = xt.halfAt(cfa, table, push, i % width, i / width);
        return;
    }
    if (i >= push.width * push.height) return;
    const ux = i % push.width;
    const uy = i / push.width;
    const x: i32 = @bitCast(ux);
    const y: i32 = @bitCast(uy);
    switch (push.pass) {
        0 => {
            const l = lieOf(ux, uy);
            const at = xt.At.light + l.kind * xt.taps;
            light.v[i] = if (inside(ux, uy, xt.radius)) filtered(x, y, l, at, at, false).first else filtered(x, y, l, at, at, true).first;
        },
        1 => {
            const gx = 0.5 * (light.v[nearest(x + 1, y)] - light.v[nearest(x - 1, y)]);
            const gy = 0.5 * (light.v[nearest(x, y + 1)] - light.v[nearest(x, y - 1)]);
            xx.v[i] = gx * gx;
            xy.v[i] = gx * gy;
            yy.v[i] = gy * gy;
        },
        2 => {
            const m = if (inside(ux, uy, 2)) structure(x, y, false) else structure(x, y, true);
            const l = lieOf(ux, uy);
            class.v[i] = @floatFromInt(xt.classOf(m.xx, m.xy, m.yy, m.light, l.a, l.b, l.c, l.d));
        },
        else => {
            const l = lieOf(ux, uy);
            const at = xt.At.colour(l.kind, @intFromFloat(class.v[i]));
            const two = if (inside(ux, uy, xt.radius)) filtered(x, y, l, at, at + xt.taps, false) else filtered(x, y, l, at, at + xt.taps, true);
            out.v[i] = xt.compose(l.kind, l.red, l.swap, cfa.v[i], two.first, two.second);
        },
    }
}
