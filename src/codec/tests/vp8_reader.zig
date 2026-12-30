//! A reader of VP8 key frames for the tests, plain and written from the format's description
//! alone: the picture before the loop filter. Bytes our writer never makes are refused.

const std = @import("std");
const Allocator = std.mem.Allocator;
const tables = @import("../vp8_tables.zig");

pub const Error = error{ OutOfMemory, Invalid };

pub const Picture = struct {
    width: usize,
    height: usize,
    columns: usize,
    rows: usize,
    y: []u8,
    u: []u8,
    v: []u8,
    /// Macroblocks by what they are.
    by_blocks: usize = 0,
    empty: usize = 0,
    segments: [4]usize = @splat(0),
    indices: [4]u8 = @splat(0),
    partitions: usize = 1,
};

/// The coder's other side: a value compared with the split of a range, a bit at a time.
const Bits = struct {
    data: []const u8,
    at: usize = 0,
    value: u32 = 0,
    range: u32 = 255,
    count: u32 = 0,

    fn init(data: []const u8) Bits {
        var b: Bits = .{ .data = data };
        b.value = @as(u32, b.byte()) << 8;
        b.value |= b.byte();
        return b;
    }

    fn byte(b: *Bits) u8 {
        defer b.at += 1;
        return if (b.at < b.data.len) b.data[b.at] else 0;
    }

    fn read(b: *Bits, p: u8) u1 {
        const split = 1 + (((b.range - 1) * p) >> 8);
        var out: u1 = 0;
        if (b.value >= split << 8) {
            out = 1;
            b.range -= split;
            b.value -= split << 8;
        } else b.range = split;
        while (b.range < 128) {
            b.value <<= 1;
            b.range <<= 1;
            b.count += 1;
            if (b.count == 8) {
                b.count = 0;
                b.value |= b.byte();
            }
        }
        return out;
    }

    fn number(b: *Bits, n: usize) u32 {
        var v: u32 = 0;
        for (0..n) |_| v = v << 1 | b.read(128);
        return v;
    }

    fn signed(b: *Bits, n: usize) i32 {
        const v: i32 = @intCast(b.number(n));
        return if (b.read(128) == 1) -v else v;
    }

    /// Leaves are negative or zero, but at the root.
    fn tree(b: *Bits, t: []const i8, p: []const u8, from: usize) u8 {
        var i: i8 = @intCast(from);
        while (true) {
            i = t[@as(usize, @intCast(i)) + b.read(p[@intCast(i >> 1)])];
            if (i <= 0) return @intCast(-i);
        }
    }
};

const dc_mode = 0;
const v_mode = 1;
const h_mode = 2;
const tm_mode = 3;
const b_mode = 4;
const luma_tree = [_]i8{ -b_mode, 2, 4, 6, -dc_mode, -v_mode, -h_mode, -tm_mode };
const chroma_tree = [_]i8{ -dc_mode, 2, -v_mode, 4, -h_mode, -tm_mode };
const block_tree = [_]i8{ 0, 2, -1, 4, -2, 6, 8, 12, -3, 10, -5, -6, -4, 14, -7, 16, -8, -9 };
const token_tree = [_]i8{ -11, 2, 0, 4, -1, 6, 8, 12, -2, 10, -3, -4, 14, 16, -5, -6, 18, 20, -7, -8, -9, -10 };
const extra = [_][]const u8{ &.{159}, &.{ 165, 145 }, &.{ 173, 148, 140 }, &.{ 176, 155, 140, 135 }, &.{ 180, 157, 141, 134, 130 }, &.{ 254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129 } };
const extra_from = [_]i32{ 5, 7, 11, 19, 35, 67 };
const bands = [_]usize{ 0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7 };
const zigzag = [_]usize{ 0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15 };

const Context = struct { luma: [4]u8 = @splat(0), u: [2]u8 = @splat(0), v: [2]u8 = @splat(0), means: u8 = 0, modes: [4]u8 = @splat(0) };

/// Reads the coefficients of a block, in its own order, and says whether there were any.
fn block(b: *Bits, p: *const tables.Probabilities, kind: usize, context: u8, dc: i32, ac: i32, out: *[16]i32) bool {
    const first: usize = if (kind == 0) 1 else 0;
    var n = first;
    var c: usize = context;
    var from: usize = 0;
    while (n < 16) {
        const token = b.tree(&token_tree, &p[kind][bands[n]][c], from);
        if (token == 11) break;
        var v: i32 = token;
        if (token >= 5) {
            v = 0;
            for (extra[token - 5]) |q| v = v * 2 + b.read(q);
            v += extra_from[token - 5];
        }
        c = if (v == 0) 0 else if (v == 1) 1 else 2;
        from = if (v == 0) 2 else 0;
        if (v != 0 and b.read(128) == 1) v = -v;
        out[zigzag[n]] = v * (if (n == 0) dc else ac);
        n += 1;
    }
    return n > first;
}

fn inverseTransform(c: *const [16]i32) [16]i32 {
    var t: [16]i32 = undefined;
    for (0..4) |i| {
        const a = c[i] + c[8 + i];
        const b = c[i] - c[8 + i];
        const d = ((c[4 + i] * 35468) >> 16) - (c[12 + i] + ((c[12 + i] * 20091) >> 16));
        const e = c[4 + i] + ((c[4 + i] * 20091) >> 16) + ((c[12 + i] * 35468) >> 16);
        t[i] = a + e;
        t[12 + i] = a - e;
        t[4 + i] = b + d;
        t[8 + i] = b - d;
    }
    var o: [16]i32 = undefined;
    for (0..4) |i| {
        const r = t[i * 4 ..][0..4];
        const a = r[0] + r[2];
        const b = r[0] - r[2];
        const d = ((r[1] * 35468) >> 16) - (r[3] + ((r[3] * 20091) >> 16));
        const e = r[1] + ((r[1] * 20091) >> 16) + ((r[3] * 35468) >> 16);
        o[i * 4 ..][0..4].* = .{ (a + e + 4) >> 3, (b + d + 4) >> 3, (b - d + 4) >> 3, (a - e + 4) >> 3 };
    }
    return o;
}

fn inverseMeans(c: *const [16]i32) [16]i32 {
    var t: [16]i32 = undefined;
    for (0..4) |i| {
        const a = c[i] + c[12 + i];
        const b = c[4 + i] + c[8 + i];
        const d = c[4 + i] - c[8 + i];
        const e = c[i] - c[12 + i];
        t[i] = a + b;
        t[4 + i] = d + e;
        t[8 + i] = a - b;
        t[12 + i] = e - d;
    }
    var o: [16]i32 = undefined;
    for (0..4) |i| {
        const r = t[i * 4 ..][0..4];
        const a = r[0] + r[3];
        const b = r[1] + r[2];
        const d = r[1] - r[2];
        const e = r[0] - r[3];
        o[i * 4 ..][0..4].* = .{ (a + b + 3) >> 3, (d + e + 3) >> 3, (a - b + 3) >> 3, (e - d + 3) >> 3 };
    }
    return o;
}

fn clip(v: i32) u8 {
    return @intCast(std.math.clamp(v, 0, 255));
}

/// A plane with the pixels that stand for what is outside it.
const Plane = struct {
    px: []u8,
    stride: usize,

    fn get(p: Plane, x: isize, y: isize) i32 {
        if (y < 0) return 127;
        if (x < 0) return 129;
        return p.px[@as(usize, @intCast(y)) * p.stride + @as(usize, @intCast(x))];
    }

    fn set(p: Plane, x: isize, y: isize, v: i32) void {
        p.px[@as(usize, @intCast(y)) * p.stride + @as(usize, @intCast(x))] = clip(v);
    }

    fn whole(p: Plane, x0: isize, y0: isize, side: isize, mode: u8) void {
        var sum: i32 = 0;
        var n: i32 = 0;
        var i: isize = 0;
        while (i < side) : (i += 1) {
            if (y0 > 0) {
                sum += p.get(x0 + i, y0 - 1);
                n += 1;
            }
            if (x0 > 0) {
                sum += p.get(x0 - 1, y0 + i);
                n += 1;
            }
        }
        const mean = if (n == 0) 128 else @divFloor(sum + @divExact(n, 2), n);
        const corner = p.get(x0 - 1, y0 - 1);
        var y: isize = 0;
        while (y < side) : (y += 1) {
            var x: isize = 0;
            while (x < side) : (x += 1) {
                const top = p.get(x0 + x, y0 - 1);
                const left = p.get(x0 - 1, y0 + y);
                p.set(x0 + x, y0 + y, switch (mode) {
                    dc_mode => mean,
                    v_mode => top,
                    h_mode => left,
                    else => left + top - corner,
                });
            }
        }
    }

    fn add(p: Plane, x0: isize, y0: isize, c: *const [16]i32) void {
        const r = inverseTransform(c);
        for (r, 0..) |v, i| {
            const x = x0 + @as(isize, @intCast(i % 4));
            const y = y0 + @as(isize, @intCast(i / 4));
            p.set(x, y, p.get(x, y) + v);
        }
    }

    /// A 4 × 4 block, `a` its 8 pixels above.
    fn part(p: Plane, x0: isize, y0: isize, mode: u8, a: *const [8]i32) void {
        // Up the left side, the corner, along the top.
        var e: [13]i32 = undefined;
        for (0..4) |i| e[3 - i] = p.get(x0 - 1, y0 + @as(isize, @intCast(i)));
        e[4] = p.get(x0 - 1, y0 - 1);
        e[5..13].* = a.*;
        for (0..4) |r| for (0..4) |c| {
            const ri: i32 = @intCast(r);
            const ci: i32 = @intCast(c);
            const v: i32 = switch (mode) {
                0 => (e[0] + e[1] + e[2] + e[3] + a[0] + a[1] + a[2] + a[3] + 4) >> 3,
                1 => clip(e[3 - r] + a[c] - e[4]),
                2 => three(e[4 + c], e[5 + c], e[6 + c]),
                3 => three(e[4 - r], e[3 - r], if (r == 3) e[0] else e[2 - r]),
                4 => three(a[r + c], a[@min(7, r + c + 1)], a[@min(7, r + c + 2)]),
                5 => three(e[3 + c - r], e[4 + c - r], e[5 + c - r]),
                // Steps of two rows a column.
                6 => blk: {
                    const at = 2 * ci - ri;
                    if (at >= 0) {
                        const k: usize = @intCast(4 + (at >> 1));
                        break :blk if (at & 1 == 0) two(e[k], e[k + 1]) else three(e[k], e[k + 1], e[k + 2]);
                    }
                    const k: usize = @intCast(5 + at);
                    break :blk three(e[k - 1], e[k], e[k + 1]);
                },
                7 => blk: {
                    // The last two do not follow the pattern.
                    if (c == 3 and r == 2) break :blk three(a[4], a[5], a[6]);
                    if (c == 3 and r == 3) break :blk three(a[5], a[6], a[7]);
                    const k = c + r / 2;
                    break :blk if (r % 2 == 0) two(a[k], a[k + 1]) else three(a[k], a[k + 1], a[k + 2]);
                },
                8 => blk: {
                    const at = 2 * ri - ci;
                    if (at >= 0) {
                        const k: usize = @intCast(3 - (at >> 1));
                        break :blk if (at & 1 == 0) two(e[k], e[k + 1]) else three(e[k - 1], e[k], e[k + 1]);
                    }
                    const k: usize = @intCast(3 - at);
                    break :blk three(e[k - 1], e[k], e[k + 1]);
                },
                else => blk: {
                    const at = 2 * r + c;
                    if (at > 5) break :blk e[0];
                    if (at == 5) break :blk three(e[1], e[0], e[0]);
                    const k = 3 - at / 2;
                    break :blk if (at % 2 == 0) two(e[k], e[k - 1]) else three(e[k], e[k - 1], e[k - 2]);
                },
            };
            p.set(x0 + ci, y0 + ri, v);
        };
    }
};

fn two(a: i32, b: i32) i32 {
    return (a + b + 1) >> 1;
}

fn three(a: i32, b: i32, c: i32) i32 {
    return (a + 2 * b + c + 2) >> 2;
}

/// The frame in `data`; what is returned is in `arena`.
pub fn read(arena: Allocator, data: []const u8) Error!Picture {
    if (data.len < 10) return error.Invalid;
    const tag = std.mem.readInt(u24, data[0..3], .little);
    // A key frame, version 0, shown.
    if (tag & 0x1f != 0x10) return error.Invalid;
    if (!std.mem.eql(u8, data[3..6], &.{ 0x9d, 0x01, 0x2a })) return error.Invalid;
    const width: usize = std.mem.readInt(u16, data[6..8], .little);
    const height: usize = std.mem.readInt(u16, data[8..10], .little);
    if (width == 0 or height == 0 or width > 16383 or height > 16383) return error.Invalid;
    const columns = (width + 15) / 16;
    const rows = (height + 15) / 16;
    const modes_len: usize = tag >> 5;
    if (10 + modes_len > data.len) return error.Invalid;
    var b: Bits = .init(data[10..][0..modes_len]);
    var out: Picture = .{
        .width = width,
        .height = height,
        .columns = columns,
        .rows = rows,
        .y = try arena.alloc(u8, columns * rows * 256),
        .u = try arena.alloc(u8, columns * rows * 64),
        .v = try arena.alloc(u8, columns * rows * 64),
    };

    if (b.number(2) != 0) return error.Invalid;
    const segmented = b.number(1) == 1;
    var split: [3]u8 = @splat(255);
    var smoothed = false;
    if (segmented) {
        if (b.number(3) != 7) return error.Invalid;
        for (&out.indices) |*q| q.* = if (b.number(1) == 1) @intCast(@max(0, b.signed(7))) else 0;
        for (0..4) |_| if (b.number(1) == 1) {
            if (b.signed(6) > 0) smoothed = true;
        };
        for (&split) |*p| if (b.number(1) == 1) {
            p.* = @intCast(b.number(8));
        };
    }
    _ = b.number(1);
    // At 0 readers smooth nothing, whatever the segments ask.
    if (b.number(6) == 0 and smoothed) return error.Invalid;
    _ = b.number(3);
    if (b.number(1) != 0) return error.Invalid;
    out.partitions = @as(usize, 1) << @intCast(b.number(2));
    const index = b.number(7);
    if (!segmented) out.indices = @splat(@intCast(index));
    if (b.number(5) != 0) return error.Invalid;
    _ = b.number(1);
    var probabilities = tables.start;
    for (&probabilities, tables.update) |*pk, uk| for (pk, uk) |*pb, ub| for (pb, ub) |*pc, uc| for (pc, uc) |*p, u| if (b.read(u) == 1) {
        p.* = @intCast(b.number(8));
    };
    const skips = b.number(1) == 1;
    const full: u8 = if (skips) @intCast(b.number(8)) else 0;

    var parts: [8]Bits = undefined;
    var at = 10 + modes_len + 3 * (out.partitions - 1);
    if (at > data.len) return error.Invalid;
    for (parts[0..out.partitions], 0..) |*p, i| {
        const len = if (i + 1 < out.partitions) std.mem.readInt(u24, data[10 + modes_len + 3 * i ..][0..3], .little) else data.len - at;
        if (at + len > data.len) return error.Invalid;
        p.* = .init(data[at..][0..len]);
        at += len;
    }

    const above = try arena.alloc(Context, columns);
    @memset(above, .{});
    const y_plane: Plane = .{ .px = out.y, .stride = columns * 16 };
    const planes = [2]Plane{ .{ .px = out.u, .stride = columns * 8 }, .{ .px = out.v, .stride = columns * 8 } };
    for (0..rows) |row| {
        var left: Context = .{};
        const t = &parts[row % out.partitions];
        for (0..columns) |column| {
            const up = &above[column];
            var segment: usize = 0;
            if (segmented) segment = if (b.read(split[0]) == 0) b.read(split[1]) else 2 + @as(usize, b.read(split[2]));
            out.segments[segment] += 1;
            const empty = skips and b.read(full) == 1;
            const luma = b.tree(&luma_tree, &.{ 145, 156, 163, 128 }, 0);
            var modes: [16]u8 = undefined;
            if (luma == b_mode) {
                for (&modes, 0..) |*m, i| {
                    const a = if (i < 4) up.modes[i] else modes[i - 4];
                    const l = if (i % 4 == 0) left.modes[i / 4] else modes[i - 1];
                    m.* = b.tree(&block_tree, &tables.block_modes[a][l], 0);
                }
                out.by_blocks += 1;
            } else modes = @splat(switch (luma) {
                dc_mode => 0,
                v_mode => 2,
                h_mode => 3,
                else => 1,
            });
            for (0..4) |i| {
                up.modes[i] = modes[12 + i];
                left.modes[i] = modes[i * 4 + 3];
            }
            const chroma = b.tree(&chroma_tree, &.{ 142, 114, 183 }, 0);

            const q = out.indices[segment];
            const dc: i32 = tables.dc_step[q];
            const ac: i32 = tables.ac_step[q];
            var c: [24][16]i32 = @splat(@splat(0));
            if (empty) {
                out.empty += 1;
                for ([_]*Context{ up, &left }) |x| {
                    x.luma = @splat(0);
                    x.u = @splat(0);
                    x.v = @splat(0);
                    if (luma != b_mode) x.means = 0;
                }
            } else {
                if (luma != b_mode) {
                    var m: [16]i32 = @splat(0);
                    const some = block(t, &probabilities, 1, up.means + left.means, dc * 2, @max(8, @divFloor(ac * 155, 100)), &m);
                    up.means = @intFromBool(some);
                    left.means = @intFromBool(some);
                    for (inverseMeans(&m), 0..) |v, i| c[i][0] = v;
                }
                for (0..16) |i| {
                    const some = block(t, &probabilities, if (luma == b_mode) 3 else 0, up.luma[i % 4] + left.luma[i / 4], dc, ac, &c[i]);
                    up.luma[i % 4] = @intFromBool(some);
                    left.luma[i / 4] = @intFromBool(some);
                }
                for ([2]*[2]u8{ &up.u, &up.v }, [2]*[2]u8{ &left.u, &left.v }, 0..) |a, l, k| for (0..4) |i| {
                    const some = block(t, &probabilities, 2, a[i % 2] + l[i / 2], @min(dc, 132), ac, &c[16 + k * 4 + i]);
                    a[i % 2] = @intFromBool(some);
                    l[i / 2] = @intFromBool(some);
                };
            }

            const x0: isize = @intCast(column * 16);
            const y0: isize = @intCast(row * 16);
            if (luma == b_mode) {
                for (0..16) |i| {
                    const x = x0 + @as(isize, @intCast(i % 4 * 4));
                    const y = y0 + @as(isize, @intCast(i / 4 * 4));
                    var a: [8]i32 = undefined;
                    for (0..8) |k| {
                        const n: isize = @intCast(k);
                        // Right of the macroblock: the row above it, whichever row of blocks this is.
                        const beyond = i % 4 == 3 and k >= 4;
                        const last = beyond and column + 1 == columns;
                        a[k] = y_plane.get(if (last) x0 + 15 else x + n, if (beyond) y0 - 1 else y - 1);
                    }
                    y_plane.part(x, y, modes[i], &a);
                    y_plane.add(x, y, &c[i]);
                }
            } else {
                y_plane.whole(x0, y0, 16, luma);
                for (0..16) |i| y_plane.add(x0 + @as(isize, @intCast(i % 4 * 4)), y0 + @as(isize, @intCast(i / 4 * 4)), &c[i]);
            }
            for (planes, 0..) |p, k| {
                const cx = @divExact(x0, 2);
                const cy = @divExact(y0, 2);
                p.whole(cx, cy, 8, chroma);
                for (0..4) |i| p.add(cx + @as(isize, @intCast(i % 2 * 4)), cy + @as(isize, @intCast(i / 2 * 4)), &c[16 + k * 4 + i]);
            }
        }
    }
    return out;
}
