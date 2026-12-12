//! Closed paths of cubic curves as the canvas draws and edits them, in pixels of the picture:
//! a freehand line fitted with smooth nodes, a node put on a curve, a node made a corner or
//! smooth, the curve's points, whether a point is inside.

const std = @import("std");

/// A point of a path and its handles, as offsets from it: the curve leaves along `out` and
/// arrives along `in`. Both 0: a corner.
pub const Node = struct {
    at: [2]f64,
    in: [2]f64 = .{ 0, 0 },
    out: [2]f64 = .{ 0, 0 },

    pub fn isCorner(n: Node) bool {
        return n.in[0] == 0 and n.in[1] == 0 and n.out[0] == 0 and n.out[1] == 0;
    }
};

/// The point of curve `k` (from node `k` to the next) at `t` in [0, 1].
pub fn point(nodes: []const Node, k: usize, t: f64) [2]f64 {
    const a = nodes[k];
    const b = nodes[(k + 1) % nodes.len];
    const p1 = add(a.at, a.out);
    const p2 = add(b.at, b.in);
    const u = 1 - t;
    const b0 = u * u * u;
    const b1 = 3 * u * u * t;
    const b2 = 3 * u * t * t;
    const b3 = t * t * t;
    return .{ b0 * a.at[0] + b1 * p1[0] + b2 * p2[0] + b3 * b.at[0], b0 * a.at[1] + b1 * p1[1] + b2 * p2[1] + b3 * b.at[1] };
}

/// Points along a curve when it is drawn or searched.
pub const samples = 24;

/// Where the path is nearest `p`: the curve, where along it, how far.
pub const Near = struct { curve: usize, t: f64, distance: f64 };

pub fn nearest(nodes: []const Node, p: [2]f64) ?Near {
    if (nodes.len < 2) return null;
    var best: Near = .{ .curve = 0, .t = 0, .distance = std.math.inf(f64) };
    for (0..nodes.len) |k| {
        var prev = nodes[k].at;
        for (1..samples + 1) |j| {
            const t1 = @as(f64, @floatFromInt(j)) / samples;
            const next = point(nodes, k, t1);
            // Nearest on this piece, as a straight line.
            const d = sub(next, prev);
            const len2 = dot(d, d);
            const s = if (len2 > 0) std.math.clamp(dot(sub(p, prev), d) / len2, 0, 1) else 0;
            const q = add(prev, scale(d, s));
            const dist = length(sub(p, q));
            if (dist < best.distance) best = .{ .curve = k, .t = (@as(f64, @floatFromInt(j - 1)) + s) / samples, .distance = dist };
            prev = next;
        }
    }
    return best;
}

/// Whether `p` is inside the closed path (any loop: a winding number not 0).
pub fn contains(nodes: []const Node, p: [2]f64) bool {
    if (nodes.len < 3) return false;
    var winding: i32 = 0;
    for (0..nodes.len) |k| {
        var prev = nodes[k].at;
        for (1..samples + 1) |j| {
            const next = point(nodes, k, @as(f64, @floatFromInt(j)) / samples);
            const side = (next[0] - prev[0]) * (p[1] - prev[1]) - (next[1] - prev[1]) * (p[0] - prev[0]);
            if (prev[1] <= p[1]) {
                if (next[1] > p[1] and side > 0) winding += 1;
            } else if (next[1] <= p[1] and side < 0) winding -= 1;
            prev = next;
        }
    }
    return winding != 0;
}

/// A node put on curve `k` at `t`, the curve's shape kept (`nodes` has room for one more:
/// `len` + 1 ≤ its length). A straight curve gets a corner.
pub fn split(nodes: []Node, len: usize, k: usize, t: f64) void {
    std.debug.assert(len < nodes.len and k < len);
    const a = &nodes[k];
    const next = (k + 1) % len;
    const b = nodes[next];
    var made: Node = undefined;
    var b_in = b.in;
    if (a.out[0] == 0 and a.out[1] == 0 and b.in[0] == 0 and b.in[1] == 0) {
        made = .{ .at = lerp(a.at, b.at, t) };
    } else {
        // De Casteljau: the curve cut in two at t.
        const p0 = a.at;
        const p1 = add(a.at, a.out);
        const p2 = add(b.at, b.in);
        const p3 = b.at;
        const q0 = lerp(p0, p1, t);
        const q1 = lerp(p1, p2, t);
        const q2 = lerp(p2, p3, t);
        const r0 = lerp(q0, q1, t);
        const r1 = lerp(q1, q2, t);
        const s = lerp(r0, r1, t);
        a.out = sub(q0, p0);
        made = .{ .at = s, .in = sub(r0, s), .out = sub(r1, s) };
        b_in = sub(q2, p3);
    }
    // Room after k.
    var i = len;
    while (i > k + 1) : (i -= 1) nodes[i] = nodes[i - 1];
    nodes[k + 1] = made;
    // The node after the new one (moved up by one, or the first when k was the last).
    const after = if (next == 0) 0 else next + 1;
    nodes[after].in = b_in;
}

/// Node `i` made smooth (handles along the line from its neighbours, a third of the way to
/// each) or a corner.
pub fn setSmooth(nodes: []Node, i: usize, smooth: bool) void {
    const n = &nodes[i];
    if (!smooth) {
        n.in = .{ 0, 0 };
        n.out = .{ 0, 0 };
        return;
    }
    const prev = nodes[(i + nodes.len - 1) % nodes.len].at;
    const next = nodes[(i + 1) % nodes.len].at;
    const d = sub(next, prev);
    const l = length(d);
    if (!(l > 0)) return;
    const dir = scale(d, 1 / l);
    n.out = scale(dir, length(sub(next, n.at)) / 3);
    n.in = scale(dir, -length(sub(n.at, prev)) / 3);
}

/// A freehand closed line `points` as at most `max` nodes into `out` (smooth, or corners where
/// the line turns sharply), within about `tolerance` of it; the count made (0: too little to
/// make a path of).
pub fn fit(points: []const [2]f64, tolerance: f64, out: []Node) usize {
    if (points.len < 3 or out.len < 3) return 0;
    var keep: [max_fit]bool = undefined;
    const n = @min(points.len, max_fit);
    const pts = points[0..n];
    var eps = @max(tolerance, 1e-6);
    var count: usize = 0;
    var tries: usize = 0;
    while (tries < 40) : (tries += 1) {
        @memset(keep[0..n], false);
        simplifyClosed(pts, eps, keep[0..n]);
        count = 0;
        for (keep[0..n]) |k| count += @intFromBool(k);
        if (count <= out.len) break;
        eps *= 1.4;
    }
    if (count < 3 or count > out.len) return 0;
    var len: usize = 0;
    for (pts, keep[0..n]) |p, k| if (k) {
        out[len] = .{ .at = p };
        len += 1;
    };
    // Smooth everywhere but where the line turns by more than this.
    const sharp = std.math.degreesToRadians(75.0);
    for (0..len) |i| {
        const prev = out[(i + len - 1) % len].at;
        const next = out[(i + 1) % len].at;
        const din = sub(out[i].at, prev);
        const dout = sub(next, out[i].at);
        const turn = std.math.acos(std.math.clamp(dot(din, dout) / @max(length(din) * length(dout), 1e-12), -1, 1));
        if (turn > sharp) continue;
        const d = sub(next, prev);
        const l = length(d);
        if (!(l > 0)) continue;
        const dir = scale(d, 1 / l);
        out[i].out = scale(dir, length(dout) / 3);
        out[i].in = scale(dir, -length(din) / 3);
    }
    return len;
}

/// The most points `fit` reads (a longer line is cut short).
pub const max_fit = 4096;

/// Ramer-Douglas-Peucker on a closed line: the first point and the farthest from it kept, then
/// each half simplified.
fn simplifyClosed(pts: []const [2]f64, eps: f64, keep: []bool) void {
    var far: usize = 0;
    var most: f64 = -1;
    for (pts, 0..) |p, i| {
        const d = length(sub(p, pts[0]));
        if (d > most) {
            most = d;
            far = i;
        }
    }
    keep[0] = true;
    if (far == 0) return;
    keep[far] = true;
    simplify(pts, 0, far, eps, keep);
    simplifyBack(pts, far, eps, keep);
}

/// Simplifies `pts[a..b]` (both kept).
fn simplify(pts: []const [2]f64, a: usize, b: usize, eps: f64, keep: []bool) void {
    if (b <= a + 1) return;
    var worst: usize = a;
    var most: f64 = -1;
    for (a + 1..b) |i| {
        const d = segmentDistance(pts[i], pts[a], pts[b]);
        if (d > most) {
            most = d;
            worst = i;
        }
    }
    if (most <= eps) return;
    keep[worst] = true;
    simplify(pts, a, worst, eps, keep);
    simplify(pts, worst, b, eps, keep);
}

/// Simplifies the run from `far` round to the first point.
fn simplifyBack(pts: []const [2]f64, far: usize, eps: f64, keep: []bool) void {
    var worst: usize = far;
    var most: f64 = -1;
    for (far + 1..pts.len) |i| {
        const d = segmentDistance(pts[i], pts[far], pts[0]);
        if (d > most) {
            most = d;
            worst = i;
        }
    }
    if (worst == far or most <= eps) return;
    keep[worst] = true;
    simplify(pts, far, worst, eps, keep);
    simplifyBack(pts, worst, eps, keep);
}

fn segmentDistance(p: [2]f64, a: [2]f64, b: [2]f64) f64 {
    const d = sub(b, a);
    const len2 = dot(d, d);
    const s = if (len2 > 0) std.math.clamp(dot(sub(p, a), d) / len2, 0, 1) else 0;
    return length(sub(p, add(a, scale(d, s))));
}

fn add(a: [2]f64, b: [2]f64) [2]f64 {
    return .{ a[0] + b[0], a[1] + b[1] };
}
fn sub(a: [2]f64, b: [2]f64) [2]f64 {
    return .{ a[0] - b[0], a[1] - b[1] };
}
fn scale(a: [2]f64, k: f64) [2]f64 {
    return .{ a[0] * k, a[1] * k };
}
fn dot(a: [2]f64, b: [2]f64) f64 {
    return a[0] * b[0] + a[1] * b[1];
}
fn length(a: [2]f64) f64 {
    return @sqrt(dot(a, a));
}
fn lerp(a: [2]f64, b: [2]f64, t: f64) [2]f64 {
    return .{ a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t };
}
