//! Boxes in rows and columns, measured from the leaves up and placed from the window down.
//! Each axis on its own: widths first (so heights may later depend on them), then heights.
//! A size is fixed, fits its content (within bounds), or grows into the space its parent
//! has left, shared by weight; growing boxes also shrink, down to their minimum, when the
//! content does not fit. A floating box leaves its parent's flow: it is sized like any other
//! (growing into the window), then pinned to an anchor and kept inside the window, turned to
//! the other side of the anchor when that side has more room. Logical pixels throughout.

const std = @import("std");

pub const inf = std.math.inf(f32);

pub const Range = struct { min: f32 = 0, max: f32 = inf };

pub const Grow = struct { weight: f32 = 1, min: f32 = 0, max: f32 = inf };

pub const Size = union(enum) {
    fixed: f32,
    fit: Range,
    grow: Grow,

    pub const fit_content: Size = .{ .fit = .{} };
    pub const fill: Size = .{ .grow = .{} };

    pub fn px(v: f32) Size {
        return .{ .fixed = v };
    }

    pub fn flex(weight: f32) Size {
        return .{ .grow = .{ .weight = weight } };
    }

    fn sanitized(s: Size) Size {
        return switch (s) {
            .fixed => |v| .{ .fixed = clean(v) },
            .fit => |r| .{ .fit = .{ .min = clean(r.min), .max = @max(clean(r.min), cleanMax(r.max)) } },
            .grow => |g| .{ .grow = .{
                .weight = if (std.math.isFinite(g.weight) and g.weight > 0) g.weight else 0,
                .min = clean(g.min),
                .max = @max(clean(g.min), cleanMax(g.max)),
            } },
        };
    }
};

/// A length the layout can use: finite, not negative, not absurd.
pub fn clean(v: f32) f32 {
    if (!std.math.isFinite(v)) return 0;
    return std.math.clamp(v, 0, 1e6);
}

fn cleanMax(v: f32) f32 {
    if (std.math.isNan(v)) return inf;
    return @max(v, 0);
}

pub const Direction = enum(u1) { row, column };

pub const Align = enum(u2) { start, center, end };

pub const Insets = struct {
    left: f32 = 0,
    top: f32 = 0,
    right: f32 = 0,
    bottom: f32 = 0,

    pub fn all(v: f32) Insets {
        return .{ .left = v, .top = v, .right = v, .bottom = v };
    }

    pub fn xy(x: f32, y: f32) Insets {
        return .{ .left = x, .top = y, .right = x, .bottom = y };
    }

    fn start(i: Insets, axis: u1) f32 {
        return if (axis == 0) i.left else i.top;
    }

    fn sum(i: Insets, axis: u1) f32 {
        return if (axis == 0) i.left + i.right else i.top + i.bottom;
    }

    fn sanitized(i: Insets) Insets {
        return .{ .left = clean(i.left), .top = clean(i.top), .right = clean(i.right), .bottom = clean(i.bottom) };
    }
};

pub const Point = struct { x: f32 = 0, y: f32 = 0 };

pub const Rect = struct {
    x: f32 = 0,
    y: f32 = 0,
    w: f32 = 0,
    h: f32 = 0,

    pub fn contains(r: Rect, p: Point) bool {
        return p.x >= r.x and p.y >= r.y and p.x < r.x + r.w and p.y < r.y + r.h;
    }

    pub fn intersect(a: Rect, b: Rect) Rect {
        const x0 = @max(a.x, b.x);
        const y0 = @max(a.y, b.y);
        const x1 = @min(a.x + a.w, b.x + b.w);
        const y1 = @min(a.y + a.h, b.y + b.h);
        return .{ .x = x0, .y = y0, .w = @max(x1 - x0, 0), .h = @max(y1 - y0, 0) };
    }

    pub fn isEmpty(r: Rect) bool {
        return r.w <= 0 or r.h <= 0;
    }
};

pub const none: u32 = std.math.maxInt(u32);

/// What a floating box is pinned to.
pub const Anchor = union(enum) {
    /// The box of the element it is written in.
    parent,
    window,
    rect: Rect,
    point: Point,
};

/// A box out of its parent's flow, over everything before it: the anchor's point `at` (across,
/// down) meets the box's own point `pivot`, moved by `offset`.
pub const Float = struct {
    anchor: Anchor = .parent,
    at: [2]Align = .{ .start, .end },
    pivot: [2]Align = .{ .start, .start },
    offset: Point = .{},
    /// Cut by what cuts the element it is written in, and under every float that is not: a
    /// mark on a scrolled cell. Else (a menu, a tooltip) it is over the whole window.
    within: bool = false,

    fn sanitized(f: Float) Float {
        var out = f;
        out.offset = cleanPoint(f.offset);
        switch (f.anchor) {
            .rect => |r| {
                const o = cleanPoint(.{ .x = r.x, .y = r.y });
                out.anchor = .{ .rect = .{ .x = o.x, .y = o.y, .w = clean(r.w), .h = clean(r.h) } };
            },
            .point => |q| out.anchor = .{ .point = cleanPoint(q) },
            .parent, .window => {},
        }
        return out;
    }
};

fn cleanPoint(p: Point) Point {
    const c = struct {
        fn f(v: f32) f32 {
            return if (std.math.isFinite(v)) std.math.clamp(v, -1e6, 1e6) else 0;
        }
    };
    return .{ .x = c.f(p.x), .y = c.f(p.y) };
}

pub const Node = struct {
    parent: u32 = none,
    first: u32 = none,
    last: u32 = none,
    next: u32 = none,
    /// One past the last node of this one's subtree (nodes are in pre-order).
    end: u32 = 0,
    size: [2]Size = .{ .fit_content, .fit_content },
    direction: Direction = .row,
    /// The children from the far end back (a row from right to left).
    reversed: bool = false,
    padding: Insets = .{},
    gap: f32 = 0,
    /// Where children sit when they leave space: across (x) and down (y).
    alignment: [2]Align = .{ .start, .start },
    /// A leaf's own size (text).
    content: [2]f32 = .{ 0, 0 },
    /// Children moved back by this much (a scrolled view).
    offset: Point = .{},
    /// Out of the parent's flow (not among its children).
    float: ?Float = null,
    // Results.
    extent: [2]f32 = .{ 0, 0 },
    rect: Rect = .{},

    pub fn sanitize(n: *Node) void {
        n.size = .{ n.size[0].sanitized(), n.size[1].sanitized() };
        n.padding = n.padding.sanitized();
        n.gap = clean(n.gap);
        n.content = .{ clean(n.content[0]), clean(n.content[1]) };
        n.offset = cleanPoint(n.offset);
        if (n.float) |f| n.float = f.sanitized();
    }
};

/// Sizes and places every node; `nodes[0]` is the window, `window` its size.
pub fn solve(nodes: []Node, window: [2]f32) void {
    if (nodes.len == 0) return;
    nodes[0].size = .{ .{ .fixed = window[0] }, .{ .fixed = window[1] } };
    inline for (.{ 0, 1 }) |axis| {
        measure(nodes, axis);
        distribute(nodes, axis);
    }
    place(nodes);
}

fn mainAxis(n: *const Node) u1 {
    return @backingInt(n.direction);
}

fn children(n: *const Node, nodes: []Node) Children {
    return .{ .nodes = nodes, .at = n.first };
}

const Children = struct {
    nodes: []Node,
    at: u32,

    fn next(c: *Children) ?*Node {
        if (c.at == none) return null;
        const n = &c.nodes[c.at];
        c.at = n.next;
        return n;
    }
};

/// From the leaves up: what each node would like along `axis`.
fn measure(nodes: []Node, comptime axis: u1) void {
    var i = nodes.len;
    while (i > 0) {
        i -= 1;
        const n = &nodes[i];
        var content: f32 = 0;
        if (n.first == none) {
            content = n.content[axis];
        } else {
            const along = mainAxis(n) == axis;
            var count: f32 = 0;
            var it = children(n, nodes);
            while (it.next()) |c| {
                content = if (along) content + c.extent[axis] else @max(content, c.extent[axis]);
                count += 1;
            }
            if (along) content += n.gap * (count - 1);
        }
        content += n.padding.sum(axis);
        n.extent[axis] = switch (n.size[axis]) {
            .fixed => |v| v,
            .fit => |r| std.math.clamp(content, r.min, r.max),
            .grow => |g| std.math.clamp(content, g.min, g.max),
        };
    }
}

/// From the window down: each parent shares its space among its children along `axis`.
fn distribute(nodes: []Node, comptime axis: u1) void {
    nodes[0].extent[axis] = nodes[0].size[axis].fixed;
    for (nodes[1..]) |*n| if (n.float != null) switch (n.size[axis]) {
        .grow => |g| n.extent[axis] = std.math.clamp(nodes[0].extent[axis], g.min, g.max),
        else => {},
    };
    for (nodes) |*n| {
        if (n.first == none) continue;
        const inner = @max(n.extent[axis] - n.padding.sum(axis), 0);
        if (mainAxis(n) != axis) {
            var it = children(n, nodes);
            while (it.next()) |c| switch (c.size[axis]) {
                .grow => |g| c.extent[axis] = std.math.clamp(inner, g.min, g.max),
                else => {},
            };
            continue;
        }
        var used: f32 = 0;
        var count: f32 = 0;
        var it = children(n, nodes);
        while (it.next()) |c| {
            used += c.extent[axis];
            count += 1;
        }
        share(nodes, n, axis, inner - used - n.gap * (count - 1));
    }
}

/// Gives `free` (or takes it back, when negative) to the growing children by weight, each
/// held within its bounds; what one cannot take goes round to the others.
fn share(nodes: []Node, parent: *const Node, comptime axis: u1, total: f32) void {
    var free = total;
    var rounds: u32 = 0;
    while (@abs(free) > 1e-4 and rounds < 64) : (rounds += 1) {
        var weight: f32 = 0;
        var it = children(parent, nodes);
        while (it.next()) |c| if (open(c, axis, free)) {
            weight += c.size[axis].grow.weight;
        };
        if (weight <= 0) return;
        var moved: f32 = 0;
        it = children(parent, nodes);
        while (it.next()) |c| if (open(c, axis, free)) {
            const g = c.size[axis].grow;
            const want = c.extent[axis] + free * g.weight / weight;
            const got = std.math.clamp(want, g.min, g.max);
            moved += got - c.extent[axis];
            c.extent[axis] = got;
        };
        free -= moved;
        if (@abs(moved) < 1e-6) return;
    }
}

fn open(c: *const Node, comptime axis: u1, free: f32) bool {
    return switch (c.size[axis]) {
        .grow => |g| g.weight > 0 and (if (free > 0) c.extent[axis] < g.max else c.extent[axis] > g.min),
        else => false,
    };
}

/// From the window down: where each child goes in its parent.
fn place(nodes: []Node) void {
    nodes[0].rect = .{ .w = nodes[0].extent[0], .h = nodes[0].extent[1] };
    for (nodes, 0..) |*n, i| {
        n.rect.w = n.extent[0];
        n.rect.h = n.extent[1];
        if (i > 0) if (n.float) |f| pin(nodes, n, f);
        if (n.first == none) continue;
        const main = mainAxis(n);
        const origin: [2]f32 = .{ n.rect.x + n.padding.left - n.offset.x, n.rect.y + n.padding.top - n.offset.y };
        const inner: [2]f32 = .{ @max(n.extent[0] - n.padding.sum(0), 0), @max(n.extent[1] - n.padding.sum(1), 0) };
        var used: f32 = 0;
        var count: f32 = 0;
        var it = children(n, nodes);
        while (it.next()) |c| {
            used += c.extent[main];
            count += 1;
        }
        used += n.gap * (count - 1);
        var pen = origin[main] + lead(n.alignment[main], inner[main] - used);
        const cross = 1 - main;
        it = children(n, nodes);
        while (it.next()) |c| {
            var pos: [2]f32 = undefined;
            pos[main] = if (n.reversed) 2 * origin[main] + inner[main] - pen - c.extent[main] else pen;
            pos[cross] = origin[cross] + lead(n.alignment[cross], inner[cross] - c.extent[cross]);
            c.rect.x = pos[0];
            c.rect.y = pos[1];
            pen += c.extent[main] + n.gap;
        }
    }
}

/// Puts a floating box at its anchor, inside the window.
fn pin(nodes: []const Node, n: *Node, f: Float) void {
    const win = nodes[0].rect;
    const a: Rect = switch (f.anchor) {
        .parent => nodes[n.parent].rect,
        .window => win,
        .rect => |r| r,
        .point => |p| .{ .x = p.x, .y = p.y },
    };
    const start: [2]f32 = .{ a.x, a.y };
    const len: [2]f32 = .{ a.w, a.h };
    const size: [2]f32 = .{ n.rect.w, n.rect.h };
    const limit: [2]f32 = .{ win.w, win.h };
    const off: [2]f32 = .{ f.offset.x, f.offset.y };
    var pos: [2]f32 = undefined;
    inline for (0..2) |axis| {
        var p = start[axis] + part(f.at[axis], len[axis]) - part(f.pivot[axis], size[axis]) + off[axis];
        const over = overflow(p, size[axis], limit[axis]);
        if (over > 0) {
            const q = start[axis] + part(flip(f.at[axis]), len[axis]) - part(flip(f.pivot[axis]), size[axis]) - off[axis];
            if (overflow(q, size[axis], limit[axis]) < over) p = q;
        }
        pos[axis] = std.math.clamp(p, 0, @max(limit[axis] - size[axis], 0));
    }
    n.rect.x = pos[0];
    n.rect.y = pos[1];
}

fn part(a: Align, len: f32) f32 {
    return switch (a) {
        .start => 0,
        .center => len / 2,
        .end => len,
    };
}

fn flip(a: Align) Align {
    return switch (a) {
        .start => .end,
        .center => .center,
        .end => .start,
    };
}

fn overflow(p: f32, size: f32, limit: f32) f32 {
    return @max(-p, 0) + @max(p + size - limit, 0);
}

fn lead(a: Align, free: f32) f32 {
    if (free <= 0) return 0;
    return switch (a) {
        .start => 0,
        .center => free / 2,
        .end => free,
    };
}
