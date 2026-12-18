//! DNG opcode lists: what a file asks to be done to its picture at three points of its
//! development. List 1 on the samples as stored, list 2 on them once linear (black 0, white 1),
//! list 3 on the demosaiced picture. Read without allocating (views of the file, big-endian
//! whatever the file's order); a list is checked whole before any of it is used.
//!
//! `applyRaw` makes lists 1 and 2 on the samples. `optics` turns list 3 into what the lens
//! correction makes: the distortion and radial falloff (`SensorImage.Lens`) and the gain maps
//! (`SensorImage.Shading`). Opcodes not made here are skipped.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const SensorImage = @import("SensorImage.zig");

/// The opcodes of DNG 1.6.
pub const Id = enum(u32) {
    warp_rectilinear = 1,
    warp_fisheye = 2,
    fix_vignette_radial = 3,
    fix_bad_pixels_constant = 4,
    fix_bad_pixels_list = 5,
    trim_bounds = 6,
    map_table = 7,
    map_polynomial = 8,
    gain_map = 9,
    delta_per_row = 10,
    delta_per_column = 11,
    scale_per_row = 12,
    scale_per_column = 13,
    warp_rectilinear2 = 14,
    _,
};

/// Most opcodes in one list.
pub const max_opcodes = 4096;
/// Largest MapPolynomial degree.
pub const max_degree = 8;

/// The pixels an opcode works on: rows `top`..`bottom` and columns `left`..`right` of its
/// stage's picture (ends excluded), every `row_pitch`-th row and `column_pitch`-th column from
/// the first, planes `plane`..`plane + planes`.
pub const Area = struct {
    top: u32,
    left: u32,
    bottom: u32,
    right: u32,
    plane: u32,
    planes: u32,
    row_pitch: u32,
    column_pitch: u32,

    /// Whether it holds every pixel of a `width` × `height` picture.
    pub fn whole(a: Area, width: u32, height: u32) bool {
        return a.top == 0 and a.left == 0 and a.bottom >= height and a.right >= width and a.row_pitch == 1 and a.column_pitch == 1;
    }

    /// Whether plane `p` is one it works on.
    pub fn has(a: Area, p: u32) bool {
        return p >= a.plane and p - a.plane < a.planes;
    }
};

/// A gain per point of a grid laid over the whole picture (not the area), in fractions of its
/// height and width; read bilinearly, the edge points held beyond the grid.
pub const GainMap = struct {
    area: Area,
    points_v: u32,
    points_h: u32,
    spacing_v: f64,
    spacing_h: f64,
    origin_v: f64,
    origin_h: f64,
    map_planes: u32,
    /// `points_v * points_h * map_planes` f32, row by row, a point's planes together.
    gains: []const u8,

    fn point(m: GainMap, v: usize, h: usize, plane: usize) f64 {
        const k = (v * m.points_h + h) * m.map_planes + plane;
        return readF32(m.gains[k * 4 ..][0..4]);
    }

    /// The gain of plane `plane` (from the area's first) at (`v`, `h`), fractions of the
    /// picture's height and width.
    pub fn at(m: GainMap, v: f64, h: f64, plane: u32) f64 {
        const p = @min(plane, m.map_planes - 1);
        const row = axis(v, m.origin_v, m.spacing_v, m.points_v);
        const col = axis(h, m.origin_h, m.spacing_h, m.points_h);
        const top = m.point(row.i, col.i, p) * (1 - col.t) + m.point(row.i, col.j, p) * col.t;
        const bottom = m.point(row.j, col.i, p) * (1 - col.t) + m.point(row.j, col.j, p) * col.t;
        return top * (1 - row.t) + bottom * row.t;
    }

    const Axis = struct { i: usize, j: usize, t: f64 };

    fn axis(x: f64, origin: f64, spacing: f64, points: u32) Axis {
        if (points == 1) return .{ .i = 0, .j = 0, .t = 0 };
        const f = (x - origin) / spacing;
        const last: f64 = @floatFromInt(points - 1);
        if (!(f > 0)) return .{ .i = 0, .j = 0, .t = 0 };
        if (f >= last) return .{ .i = points - 1, .j = points - 1, .t = 0 };
        const i: usize = @intFromFloat(@floor(f));
        return .{ .i = i, .j = i + 1, .t = f - @floor(f) };
    }

    /// Whether every gain is 1: nothing to do.
    pub fn neutral(m: GainMap) bool {
        var k: usize = 0;
        while (k < m.gains.len) : (k += 4) if (readF32(m.gains[k..][0..4]) != 1) return false;
        return true;
    }
};

/// One value per row (or column) of the area, by pitch.
pub const PerLine = struct {
    area: Area,
    /// f32 each.
    values: []const u8,

    pub fn get(l: PerLine, k: usize) f64 {
        return readF32(l.values[k * 4 ..][0..4]);
    }
};

/// The radial lens model of WarpRectilinear for one plane: a point of the corrected picture at
/// radius r (from the centre, in distances to the farthest corner) is read at radius
/// r·(kr0 + kr1·r² + kr2·r⁴ + kr3·r⁶), plus the tangential terms `kt`.
pub const Warp = struct {
    planes: u32,
    /// Per plane: kr0..kr3, kt0, kt1.
    coefficients: [4][6]f64,
    /// The optical centre, fractions of the picture's width and height.
    cx: f64,
    cy: f64,
};

/// FixVignetteRadial: gain = 1 + k0·r² + k1·r⁴ + … + k4·r¹⁰, r from the centre in distances to
/// the farthest corner.
pub const Vignette = struct {
    k: [5]f64,
    cx: f64,
    cy: f64,
};

pub const BadPixels = struct {
    bayer_phase: u32,
    /// (row, column) u32 pairs.
    points: []const u8,
    /// (top, left, bottom, right) u32 each.
    rects: []const u8,

    pub fn pointCount(b: BadPixels) usize {
        return b.points.len / 8;
    }

    pub fn rectCount(b: BadPixels) usize {
        return b.rects.len / 16;
    }
};

pub const Opcode = union(enum) {
    warp_rectilinear: Warp,
    fix_vignette_radial: Vignette,
    fix_bad_pixels_constant: struct { constant: u32, bayer_phase: u32 },
    fix_bad_pixels_list: BadPixels,
    map_table: struct { area: Area, table: []const u8 },
    map_polynomial: struct { area: Area, degree: u32, coefficients: [max_degree + 1]f64 },
    gain_map: GainMap,
    delta_per_row: PerLine,
    delta_per_column: PerLine,
    scale_per_row: PerLine,
    scale_per_column: PerLine,
    /// Read but not made here (TrimBounds, the fisheye and second rectilinear warps, unknown).
    other: Id,
};

pub const Item = struct {
    op: Opcode,
    /// The file allows a reader to skip it.
    optional: bool,
};

pub const Error = error{InvalidData};

/// The opcodes of a list, in order.
pub const Iterator = struct {
    data: []const u8,
    at: usize = 4,
    left: u32,

    pub fn init(data: []const u8) Error!Iterator {
        if (data.len < 4) return error.InvalidData;
        const n = readU32(data[0..4]);
        if (n > max_opcodes or n > (data.len - 4) / 16) return error.InvalidData;
        return .{ .data = data, .left = n };
    }

    pub fn next(it: *Iterator) Error!?Item {
        if (it.left == 0) {
            if (it.at != it.data.len) return error.InvalidData;
            return null;
        }
        it.left -= 1;
        if (it.data.len - it.at < 16) return error.InvalidData;
        const head = it.data[it.at..][0..16];
        const id: Id = @fromBackingInt(@intCast(readU32(head[0..4])));
        const flags = readU32(head[8..12]);
        const size = readU32(head[12..16]);
        it.at += 16;
        if (size > it.data.len - it.at) return error.InvalidData;
        const params = it.data[it.at..][0..size];
        it.at += size;
        return .{ .op = try parse(id, params), .optional = flags & 1 != 0 };
    }
};

/// Whether `data` is a whole, well-formed list.
pub fn check(data: []const u8) bool {
    var it = Iterator.init(data) catch return false;
    while (it.next() catch return false) |_| {}
    return true;
}

fn parse(id: Id, p: []const u8) Error!Opcode {
    var r: Reader = .{ .data = p };
    const op: Opcode = switch (id) {
        .warp_rectilinear => blk: {
            const planes = try r.int();
            if (planes < 1 or planes > 4) return error.InvalidData;
            var w: Warp = .{ .planes = planes, .coefficients = @splat(@splat(0)), .cx = 0, .cy = 0 };
            for (w.coefficients[0..planes]) |*plane| for (plane) |*c| {
                c.* = try r.finite();
            };
            w.cx = try r.finite();
            w.cy = try r.finite();
            break :blk .{ .warp_rectilinear = w };
        },
        .fix_vignette_radial => blk: {
            var v: Vignette = .{ .k = undefined, .cx = 0, .cy = 0 };
            for (&v.k) |*k| k.* = try r.finite();
            v.cx = try r.finite();
            v.cy = try r.finite();
            break :blk .{ .fix_vignette_radial = v };
        },
        .fix_bad_pixels_constant => .{ .fix_bad_pixels_constant = .{ .constant = try r.int(), .bayer_phase = try r.int() } },
        .fix_bad_pixels_list => blk: {
            const phase = try r.int();
            const points = try r.int();
            const rects = try r.int();
            break :blk .{ .fix_bad_pixels_list = .{
                .bayer_phase = phase,
                .points = try r.bytes(@as(u64, points) * 8),
                .rects = try r.bytes(@as(u64, rects) * 16),
            } };
        },
        .map_table => blk: {
            const area = try r.area();
            const n = try r.int();
            if (n < 1 or n > 65536) return error.InvalidData;
            break :blk .{ .map_table = .{ .area = area, .table = try r.bytes(@as(u64, n) * 2) } };
        },
        .map_polynomial => blk: {
            const area = try r.area();
            const degree = try r.int();
            if (degree > max_degree) return error.InvalidData;
            var c: [max_degree + 1]f64 = @splat(0);
            for (c[0 .. degree + 1]) |*x| x.* = try r.finite();
            break :blk .{ .map_polynomial = .{ .area = area, .degree = degree, .coefficients = c } };
        },
        .gain_map => blk: {
            var m: GainMap = undefined;
            m.area = try r.area();
            m.points_v = try r.int();
            m.points_h = try r.int();
            m.spacing_v = try r.finite();
            m.spacing_h = try r.finite();
            m.origin_v = try r.finite();
            m.origin_h = try r.finite();
            m.map_planes = try r.int();
            if (m.points_v < 1 or m.points_h < 1 or m.map_planes < 1) return error.InvalidData;
            if ((m.points_v > 1 and !(m.spacing_v > 0)) or (m.points_h > 1 and !(m.spacing_h > 0))) return error.InvalidData;
            const n = @as(u64, m.points_v) *| m.points_h *| m.map_planes;
            m.gains = try r.bytes(n *| 4);
            var k: usize = 0;
            while (k < m.gains.len) : (k += 4) if (!std.math.isFinite(readF32(m.gains[k..][0..4]))) return error.InvalidData;
            break :blk .{ .gain_map = m };
        },
        inline .delta_per_row, .delta_per_column, .scale_per_row, .scale_per_column => |tag| blk: {
            const area = try r.area();
            const n = try r.int();
            const values = try r.bytes(@as(u64, n) * 4);
            const lines = if (tag == .delta_per_row or tag == .scale_per_row)
                lineCount(area.top, area.bottom, area.row_pitch)
            else
                lineCount(area.left, area.right, area.column_pitch);
            if (n != lines) return error.InvalidData;
            var k: usize = 0;
            while (k < values.len) : (k += 4) if (!std.math.isFinite(readF32(values[k..][0..4]))) return error.InvalidData;
            break :blk @unionInit(Opcode, @tagName(tag), .{ .area = area, .values = values });
        },
        else => {
            r.at = p.len; // its parameters are its own
            return .{ .other = id };
        },
    };
    if (r.at != p.len) return error.InvalidData;
    return op;
}

/// Rows (or columns) `begin`..`end` by `pitch`.
fn lineCount(begin: u32, end: u32, pitch: u32) u64 {
    return std.math.divCeil(u64, end - begin, pitch) catch unreachable;
}

const Reader = struct {
    data: []const u8,
    at: usize = 0,

    fn bytes(r: *Reader, n: u64) Error![]const u8 {
        if (n > r.data.len - r.at) return error.InvalidData;
        const out = r.data[r.at..][0..@intCast(n)];
        r.at += @intCast(n);
        return out;
    }

    fn int(r: *Reader) Error!u32 {
        return readU32((try r.bytes(4))[0..4]);
    }

    fn finite(r: *Reader) Error!f64 {
        const v: f64 = @bitCast(std.mem.readInt(u64, (try r.bytes(8))[0..8], .big));
        if (!std.math.isFinite(v)) return error.InvalidData;
        return v;
    }

    fn area(r: *Reader) Error!Area {
        const a: Area = .{
            .top = try r.int(),
            .left = try r.int(),
            .bottom = try r.int(),
            .right = try r.int(),
            .plane = try r.int(),
            .planes = try r.int(),
            .row_pitch = try r.int(),
            .column_pitch = try r.int(),
        };
        if (a.top > a.bottom or a.left > a.right or a.planes < 1 or a.row_pitch < 1 or a.column_pitch < 1) return error.InvalidData;
        return a;
    }
};

fn readU32(b: *const [4]u8) u32 {
    return std.mem.readInt(u32, b, .big);
}

fn readF32(b: *const [4]u8) f64 {
    return @as(f32, @bitCast(std.mem.readInt(u32, b, .big)));
}

// --- Lists 1 and 2: on the samples ---

/// The samples a raw list works on: a picture of `width` × `height` within `pixels` (rows of
/// `stride` sites, `channels` values each) from (`x`, `y`); list 2's picture is the active area.
pub const Samples = struct {
    pixels: []u16,
    stride: u32,
    channels: u8,
    x: u32 = 0,
    y: u32 = 0,
    width: u32,
    height: u32,
    /// Over the whole of `pixels`, from its first site; null for linear raw.
    cfa: ?SensorImage.Cfa,
    /// What a value of the picture's means (list 2); null: the value itself over 65535 (list 1).
    levels: ?Levels = null,

    fn index(s: Samples, x: u32, y: u32, c: u32) usize {
        return ((@as(usize, s.y + y) * s.stride) + s.x + x) * s.channels + c;
    }

    /// The black and white of (`x`, `y`) channel `c`.
    fn range(s: Samples, x: u32, y: u32, c: u32) [2]f64 {
        const l = s.levels orelse return .{ 0, 65535 };
        return .{ l.black(l.context, x, y, c), l.white[@min(c, 3)] };
    }
};

/// A picture's levels: the black of each site (from the active area's corner) and the white of
/// each channel.
pub const Levels = struct {
    context: *const anyopaque,
    black: *const fn (*const anyopaque, x: u32, y: u32, c: u32) f64,
    white: [4]f64,
};

/// Makes list `data` (1 or 2, checked by `check`) on `s`. Allocates only the map of bad pixels.
pub fn applyRaw(gpa: Allocator, io: std.Io, data: []const u8, s: Samples) (Allocator.Error || error{Canceled})!void {
    var it = Iterator.init(data) catch unreachable;
    while (it.next() catch unreachable) |item| switch (item.op) {
        .fix_bad_pixels_constant => |b| try fixBad(gpa, s, .{ .constant = b.constant }),
        .fix_bad_pixels_list => |b| try fixBad(gpa, s, .{ .list = b }),
        .gain_map => |m| if (!m.neutral()) try perPixel(io, s, m.area, item.op),
        .map_table => |m| try perPixel(io, s, m.area, item.op),
        .map_polynomial => |m| try perPixel(io, s, m.area, item.op),
        .delta_per_row, .delta_per_column, .scale_per_row, .scale_per_column => |l| try perPixel(io, s, l.area, item.op),
        .warp_rectilinear, .fix_vignette_radial, .other => {},
    };
}

/// What a raw list's opcode does to one value (fractions of black to white), at (`x`, `y`)
/// of the stage's picture (`size`: its width and height), plane `c`.
fn mapValue(op: Opcode, n: f64, x: u32, y: u32, c: u32, size: [2]f64) f64 {
    return switch (op) {
        .gain_map => |m| n * m.at(
            (@as(f64, @floatFromInt(y)) + 0.5) / size[1],
            (@as(f64, @floatFromInt(x)) + 0.5) / size[0],
            c - m.area.plane,
        ),
        .map_table => |t| blk: {
            const count = t.table.len / 2;
            const i: usize = @intFromFloat(std.math.clamp(@round(n * 65535), 0, @as(f64, @floatFromInt(count - 1))));
            break :blk @as(f64, @floatFromInt(std.mem.readInt(u16, t.table[i * 2 ..][0..2], .big))) / 65535;
        },
        .map_polynomial => |p| blk: {
            var v: f64 = 0;
            var k = p.degree + 1;
            while (k > 0) : (k -= 1) v = v * n + p.coefficients[k - 1];
            break :blk v;
        },
        .delta_per_row => |l| n + l.get((y - l.area.top) / l.area.row_pitch),
        .delta_per_column => |l| n + l.get((x - l.area.left) / l.area.column_pitch),
        .scale_per_row => |l| n * l.get((y - l.area.top) / l.area.row_pitch),
        .scale_per_column => |l| n * l.get((x - l.area.left) / l.area.column_pitch),
        else => n,
    };
}

/// `op` on every value of `area` (within the picture), rows in parallel.
fn perPixel(io: std.Io, s: Samples, area: Area, op: Opcode) error{Canceled}!void {
    const bottom = @min(area.bottom, s.height);
    const right = @min(area.right, s.width);
    if (area.top >= bottom or area.left >= right or area.plane >= s.channels) return;
    const rows = std.math.divCeil(u32, bottom - area.top, area.row_pitch) catch unreachable;
    const columns = std.math.divCeil(u32, right - area.left, area.column_pitch) catch unreachable;
    const Job = struct {
        s: Samples,
        area: Area,
        columns: u32,
        op: Opcode,

        fn run(j: *const @This(), begin: usize, end: usize) void {
            const a = j.area;
            const last = @min(a.plane +| a.planes, j.s.channels);
            for (begin..end) |k| {
                const y = a.top + @as(u32, @intCast(k)) * a.row_pitch;
                for (0..j.columns) |col| {
                    const x = a.left + @as(u32, @intCast(col)) * a.column_pitch;
                    for (a.plane..last) |c32| {
                        const c: u32 = @intCast(c32);
                        const i = j.s.index(x, y, c);
                        const lv = j.s.range(x, y, c);
                        const span = lv[1] - lv[0];
                        if (!(span > 0)) continue;
                        const n = (@as(f64, @floatFromInt(j.s.pixels[i])) - lv[0]) / span;
                        const size = [2]f64{ @floatFromInt(j.s.width), @floatFromInt(j.s.height) };
                        const out = lv[0] + @min(mapValue(j.op, n, x, y, c, size), 1) * span;
                        j.s.pixels[i] = @intFromFloat(std.math.clamp(@round(out), 0, 65535));
                    }
                }
            }
        }
    };
    const job: Job = .{ .s = s, .area = area, .columns = columns, .op = op };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), rows, 16);
    try core.parallel.forRange(io, rows, grain, &job, Job.run);
}

const Bad = union(enum) { constant: u32, list: BadPixels };

/// Each site of `s` storing `constant` replaced as a bad pixel is: Panasonic's dead sites
/// store 0.
pub fn fixConstant(gpa: Allocator, s: Samples, constant: u32) Allocator.Error!void {
    std.debug.assert(s.levels == null);
    try fixBad(gpa, s, .{ .constant = constant });
}

/// Each bad site replaced by the mean of the good ones of its colour (its channel for linear
/// raw) within two sites; left as it is when it has none.
fn fixBad(gpa: Allocator, s: Samples, bad: Bad) Allocator.Error!void {
    const w = s.width;
    const h = s.height;
    var marks = try std.DynamicBitSetUnmanaged.initEmpty(gpa, @as(usize, w) * h);
    defer marks.deinit(gpa);
    var any = false;
    switch (bad) {
        .constant => |v| for (0..h) |y| {
            if (s.levels == null) {
                // The stored values themselves: a plain scan of the row.
                const row = s.pixels[s.index(0, @intCast(y), 0)..][0 .. @as(usize, w) * s.channels];
                var at: usize = 0;
                while (std.mem.indexOfScalarPos(u16, row, at, std.math.cast(u16, v) orelse break)) |i| : (at = i + 1) {
                    if (i % s.channels != 0) continue;
                    marks.set(y * w + i / s.channels);
                    any = true;
                }
                continue;
            }
            for (0..w) |x| {
                const i = s.index(@intCast(x), @intCast(y), 0);
                const stored = s.pixels[i];
                // List 2 compares the linear value at 16 bits (list 1 the stored one, above).
                const lv = s.range(@intCast(x), @intCast(y), 0);
                if (!(lv[1] > lv[0])) continue;
                const value: f64 = @round((@as(f64, @floatFromInt(stored)) - lv[0]) / (lv[1] - lv[0]) * 65535);
                if (value == @as(f64, @floatFromInt(v))) {
                    marks.set(y * w + x);
                    any = true;
                }
            }
        },
        .list => |b| {
            for (0..b.pointCount()) |k| {
                const y = readU32(b.points[k * 8 ..][0..4]);
                const x = readU32(b.points[k * 8 + 4 ..][0..4]);
                if (x < w and y < h) {
                    marks.set(@as(usize, y) * w + x);
                    any = true;
                }
            }
            for (0..b.rectCount()) |k| {
                const r = b.rects[k * 16 ..][0..16];
                const top = readU32(r[0..4]);
                const left = readU32(r[4..8]);
                const bottom = @min(readU32(r[8..12]), h);
                const right = @min(readU32(r[12..16]), w);
                var y = top;
                while (y < bottom) : (y += 1) {
                    var x = left;
                    while (x < right) : (x += 1) {
                        marks.set(@as(usize, y) * w + x);
                        any = true;
                    }
                }
            }
        },
    }
    if (!any) return;
    var iter = marks.iterator(.{});
    while (iter.next()) |k| {
        const x: u32 = @intCast(k % w);
        const y: u32 = @intCast(k / w);
        for (0..s.channels) |c32| {
            const c: u32 = @intCast(c32);
            var sum: u64 = 0;
            var n: u32 = 0;
            const colour = if (s.cfa) |p| p.at(s.x + x, s.y + y) else 0;
            var dy: i32 = -2;
            while (dy <= 2) : (dy += 1) {
                var dx: i32 = -2;
                while (dx <= 2) : (dx += 1) {
                    const nx = @as(i64, x) + dx;
                    const ny = @as(i64, y) + dy;
                    if ((dx == 0 and dy == 0) or nx < 0 or ny < 0 or nx >= w or ny >= h) continue;
                    const ux: u32 = @intCast(nx);
                    const uy: u32 = @intCast(ny);
                    if (marks.isSet(@as(usize, uy) * w + ux)) continue;
                    if (s.cfa) |p| {
                        if (p.at(s.x + ux, s.y + uy) != colour) continue;
                    } else if (@abs(dx) > 1 or @abs(dy) > 1) continue;
                    sum += s.pixels[s.index(ux, uy, c)];
                    n += 1;
                }
            }
            if (n != 0) s.pixels[s.index(x, y, c)] = @intCast((sum + n / 2) / n);
        }
    }
}

// --- List 3: the lens correction ---

/// What list 3 asks of the developed picture, as the lens correction makes it.
pub const Optics = struct {
    lens: SensorImage.Lens = .{},
    /// Owned by the caller when not empty.
    shading: SensorImage.Shading = .{},
};

/// Nodes along each side of the shading grid made of gain maps.
pub const shading_side = SensorImage.Shading.max_side;

/// List 3 (`data`, checked by `check`) of a picture whose demosaiced area is `active` and
/// whose crop is `crop` (sensor sites): its rectilinear warp (the green plane's radial terms)
/// and radial falloff as `lens`, its gain maps over the whole picture as `shading`. What
/// cannot be made so is left out.
pub fn optics(gpa: Allocator, data: []const u8, active: core.Rect, crop: core.Rect) Allocator.Error!Optics {
    var out: Optics = .{};
    const g = Geometry.init(active, crop);
    var centre: ?[2]f64 = null;
    var maps: std.ArrayList(GainMap) = .empty;
    defer maps.deinit(gpa);
    var it = Iterator.init(data) catch unreachable;
    while (it.next() catch unreachable) |item| switch (item.op) {
        .warp_rectilinear => |w| {
            if (out.lens.distortion != null) continue;
            const c = g.centre(w.cx, w.cy) orelse continue;
            if (centre) |old| if (!near(old, c)) continue;
            const k = w.coefficients[@min(1, w.planes - 1)];
            const a = g.ratio(c);
            const s = k[0];
            const d = [4]f64{ k[1] * a * a / (s * s * s), k[2] * std.math.pow(f64, a, 4) / std.math.pow(f64, s, 5), k[3] * std.math.pow(f64, a, 6) / std.math.pow(f64, s, 7), s };
            const lens: SensorImage.Lens = .{ .distortion = .{ @floatCast(d[0]), @floatCast(d[1]), @floatCast(d[2]), @floatCast(d[3]) }, .centre = g.offset(c) };
            if (!lens.valid()) continue;
            out.lens.distortion = lens.distortion;
            out.lens.centre = lens.centre;
            centre = c;
        },
        .fix_vignette_radial => |v| {
            if (out.lens.vignetting != null) continue;
            const c = g.centre(v.cx, v.cy) orelse continue;
            if (centre) |old| if (!near(old, c)) continue;
            const a = g.ratio(c);
            var gains: [SensorImage.Lens.knots]f32 = undefined;
            for (&gains, 0..) |*o, i| {
                const r = @as(f64, @floatFromInt(i)) / (SensorImage.Lens.knots - 1) * a;
                const t = r * r;
                o.* = @floatCast(1 + t * (v.k[0] + t * (v.k[1] + t * (v.k[2] + t * (v.k[3] + t * v.k[4])))));
            }
            const lens: SensorImage.Lens = .{ .vignetting = gains, .centre = g.offset(c) };
            if (!lens.valid()) continue;
            out.lens.vignetting = gains;
            out.lens.centre = lens.centre;
            centre = c;
        },
        .gain_map => |m| if (m.area.whole(active.width, active.height) and m.area.plane < 3 and !m.neutral()) try maps.append(gpa, m),
        else => {},
    };
    if (maps.items.len != 0) out.shading = try shadingOf(gpa, maps.items, active, crop);
    return out;
}

fn near(a: [2]f64, b: [2]f64) bool {
    return @abs(a[0] - b[0]) < 0.5 and @abs(a[1] - b[1]) < 0.5;
}

/// From the demosaiced picture's terms to the crop's.
const Geometry = struct {
    width: f64,
    height: f64,
    /// The crop within the demosaiced picture.
    x: f64,
    y: f64,
    crop_width: f64,
    crop_height: f64,

    fn init(active: core.Rect, crop: core.Rect) Geometry {
        return .{
            .width = @floatFromInt(active.width),
            .height = @floatFromInt(active.height),
            .x = @floatFromInt(crop.x -| active.x),
            .y = @floatFromInt(crop.y -| active.y),
            .crop_width = @floatFromInt(crop.width),
            .crop_height = @floatFromInt(crop.height),
        };
    }

    /// The centre at fractions (`cx`, `cy`) of the picture, in its pixels; null when it is
    /// farther from the crop's centre than a lens model allows.
    fn centre(g: Geometry, cx: f64, cy: f64) ?[2]f64 {
        const c = [2]f64{ cx * g.width, cy * g.height };
        const o = g.offset(c);
        for (o) |v| if (!(@abs(v) <= SensorImage.Lens.max_centre)) return null;
        return c;
    }

    /// `c`'s offset from the crop's centre, in fractions of the crop.
    fn offset(g: Geometry, c: [2]f64) [2]f32 {
        return .{
            @floatCast((c[0] - g.x - g.crop_width / 2) / g.crop_width),
            @floatCast((c[1] - g.y - g.crop_height / 2) / g.crop_height),
        };
    }

    /// The crop's unit radius (its farthest corner from `c`) over the picture's.
    fn ratio(g: Geometry, c: [2]f64) f64 {
        const crop = farthest(c, g.x, g.y, g.x + g.crop_width, g.y + g.crop_height);
        const whole = farthest(c, 0, 0, g.width, g.height);
        return crop / whole;
    }

    fn farthest(c: [2]f64, left: f64, top: f64, right: f64, bottom: f64) f64 {
        const dx = @max(@abs(c[0] - left), @abs(c[0] - right));
        const dy = @max(@abs(c[1] - top), @abs(c[1] - bottom));
        return @sqrt(dx * dx + dy * dy);
    }
};

/// The product of `maps` on a grid over the crop, red, green and blue.
fn shadingOf(gpa: Allocator, maps: []const GainMap, active: core.Rect, crop: core.Rect) Allocator.Error!SensorImage.Shading {
    const g = Geometry.init(active, crop);
    const side = shading_side;
    const gains = try gpa.alloc(f32, side * side * 3);
    const last: f64 = side - 1;
    for (0..side) |j| for (0..side) |i| {
        const px = g.x + @as(f64, @floatFromInt(i)) / last * g.crop_width;
        const py = g.y + @as(f64, @floatFromInt(j)) / last * g.crop_height;
        for (0..3) |p| {
            var gain: f64 = 1;
            for (maps) |m| if (m.area.has(@intCast(p))) {
                gain *= m.at(py / g.height, px / g.width, @intCast(p - m.area.plane));
            };
            const s = SensorImage.Shading;
            gains[(j * side + i) * 3 + p] = @floatCast(std.math.clamp(gain, s.min_gain, s.max_gain));
        }
    };
    return .{ .columns = side, .rows = side, .planes = 3, .gains = gains };
}

test {
    _ = @import("tests/dng_opcodes_test.zig");
}
