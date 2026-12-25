//! Demosaicing of an X-Trans mosaic (Fujifilm's 6 × 6 pattern) into RGB, by linear filters
//! chosen site by site.
//!
//! A first filter reads the light of each site from the 9 × 9 around it. The structure of that
//! light (which way it changes most, by how much, how plainly) puts the site in a class, and each
//! class has its own filters for the two colours the site did not record. A third set makes the
//! half-size picture. The filters are the least squares fit, on photographs whose colours are
//! known, of what a site should have been (`tools/xtrans_fit.zig` makes the table): their taps
//! are held to give back any flat colour exactly.
//!
//! The pattern looks the same from many sites, turned or mirrored, red and blue exchanged or
//! not: only three kinds of site are left, and a filter is turned to where it is used.
//! Past the picture's edge the mosaic is mirrored about a line the pattern is symmetric about,
//! so a mirrored site keeps its colour.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const Mosaic = @import("prepare.zig").Mosaic;
const Image = core.Image;
const Pixel = core.Pixel;
const Cfa = raw.SensorImage.Cfa;

pub const Error = error{
    /// The pattern is not X-Trans, from any of its sites.
    NotXTrans,
    /// A side shorter than the pattern's.
    TooSmall,
    /// The output is not the size it should be.
    SizeMismatch,
    Canceled,
} || Image.InitError;

/// The pattern as the filters know it.
pub const canon: Cfa = .xtrans;

/// Sites on each side of a filter's own.
pub const radius = 4;
pub const side = 2 * radius + 1;
pub const taps = side * side;
/// The kinds of site: a green alone among the other colours, one of four greens, red or blue.
pub const kinds = 3;
/// The classes: directions, by how much the light changes, by how plainly it has one direction.
pub const angles = 8;
pub const strengths = 4;
pub const coherences = 3;
pub const classes = angles * strengths * coherences;
/// The half-size picture's filters: a square of this side about each cell of 2 × 2.
pub const half_side = 6;
pub const half_taps = half_side * half_side;
/// Its cells fall in nine ways on the pattern, red and blue exchanged or not.
pub const half_phases = 9;
/// Sites a result reads on each side, at most: the light around the site's structure.
pub const reach = radius + 3;

/// How the pattern lies about a site: the canonical offset (dx, dy) of its kind is
/// (a·dx + b·dy, c·dx + d·dy) from here, red and blue exchanged when `swap`.
pub const Turn = struct { a: i32, b: i32, c: i32, d: i32, swap: bool };
pub const Site = struct { kind: u32, turn: Turn };

const turns = [8][4]i32{ .{ 1, 0, 0, 1 }, .{ -1, 0, 0, 1 }, .{ 1, 0, 0, -1 }, .{ -1, 0, 0, -1 }, .{ 0, 1, 1, 0 }, .{ 0, -1, 1, 0 }, .{ 0, 1, -1, 0 }, .{ 0, -1, -1, 0 } };

fn canonAt(x: i32, y: i32) u8 {
    return canon.colors[@intCast(@mod(y, 6) * 6 + @mod(x, 6))];
}

fn kindOf(x: i32, y: i32) u32 {
    if (canonAt(x, y) != 1) return 2;
    return if (canonAt(x + 1, y) != 1 and canonAt(x - 1, y) != 1) 0 else 1;
}

/// Every way the pattern about site (x, y) of `canon` is that about the first site of its kind:
/// how many, in `out`.
pub fn turnsOf(x: i32, y: i32, out: *[16]Turn) usize {
    const kind = kindOf(x, y);
    const first: [2]i32 = for (0..36) |k| {
        const at = [2]i32{ @intCast(k % 6), @intCast(k / 6) };
        if (kindOf(at[0], at[1]) == kind) break at;
    } else unreachable;
    var n: usize = 0;
    for (turns) |t| for ([_]bool{ false, true }) |swap| {
        const same = for (0..49) |k| {
            const dx = @as(i32, @intCast(k % 7)) - 3;
            const dy = @as(i32, @intCast(k / 7)) - 3;
            const c = canonAt(x + t[0] * dx + t[1] * dy, y + t[2] * dx + t[3] * dy);
            if ((if (swap) 2 - c else c) != canonAt(first[0] + dx, first[1] + dy)) break false;
        } else true;
        if (!same) continue;
        out[n] = .{ .a = t[0], .b = t[1], .c = t[2], .d = t[3], .swap = swap };
        n += 1;
    };
    return n;
}

/// The sites of `canon`.
pub const sites: [36]Site = s: {
    @setEvalBranchQuota(1_000_000);
    var out: [36]Site = undefined;
    for (&out, 0..) |*o, k| {
        var all: [16]Turn = undefined;
        _ = turnsOf(k % 6, k / 6, &all);
        o.* = .{ .kind = kindOf(k % 6, k / 6), .turn = all[0] };
    }
    break :s out;
};

/// The colour of tap `k` of the filters of `kind`, on the canonical site.
pub fn tapColor(kind: u32, k: usize) u8 {
    for (sites, 0..) |s, at| if (s.kind == kind) {
        const dx = @as(i32, @intCast(k % side)) - radius;
        const dy = @as(i32, @intCast(k / side)) - radius;
        const c = canonAt(@as(i32, @intCast(at % 6)) + s.turn.a * dx + s.turn.b * dy, @as(i32, @intCast(at / 6)) + s.turn.c * dx + s.turn.d * dy);
        return if (s.turn.swap) 2 - c else c;
    };
    unreachable;
}

/// The colour of tap `k` of the half-size picture's filters of `phase`.
pub fn halfColor(phase: usize, k: usize) u8 {
    return canonAt(@intCast(phase % 3 + k % half_side + 6 - 2), @intCast(phase / 3 + k / half_side + 6 - 2));
}

/// Taps are kept as whole numbers of this fraction.
pub const unit = 1 << 14;

/// What the table holds, one after the other, and where each part begins.
pub const At = struct {
    /// The light: `taps` a kind.
    pub const light = 0;
    /// The two colours missing, `taps` each, by class, by kind: of the greens red and blue (as
    /// the canonical site sees them), of red and blue green and the other one.
    pub const colours = light + kinds * taps;
    /// The half-size picture: red, green and blue, `half_taps` each, by phase.
    pub const half = colours + kinds * classes * 2 * taps;
    /// How each site of `canon` lies (kind, a, b, c, d, swap), for the device.
    pub const lie = half + half_phases * 3 * half_taps;
    pub const len = lie + 36 * 6;

    pub inline fn colour(kind: u32, class: u32) u32 {
        return colours + (kind * classes + class) * 2 * taps;
    }
};

/// How many of the table's values are filters: what the file holds.
pub const fitted = At.lie;
pub const Table = [At.len]f32;

const file: *const [fitted * 2]u8 = @embedFile("xtrans.bin");

/// The table as both backends read it.
pub fn fill(t: *Table) void {
    for (t[0..fitted], 0..) |*o, k| o.* = @as(f32, @floatFromInt(std.mem.readInt(i16, file[2 * k ..][0..2], .little))) / unit;
    fillSites(t);
}

pub fn fillSites(t: *Table) void {
    for (sites, 0..) |s, k| {
        const v = [6]i32{ @intCast(s.kind), s.turn.a, s.turn.b, s.turn.c, s.turn.d, @intFromBool(s.turn.swap) };
        for (t[At.lie + 6 * k ..][0..6], v) |*o, x| o.* = @floatFromInt(x);
    }
}

/// What the GPU entry point receives as push constants; `pass` says which of its passes.
pub const Push = extern struct {
    width: u32,
    height: u32,
    /// Where the mosaic's first site lies in `canon`.
    phase_x: u32,
    phase_y: u32,
    /// The first line of symmetry each way, and how many sites from it to the last.
    first_x: i32,
    first_y: i32,
    span_x: i32,
    span_y: i32,
    pass: u32,

    /// The light; its changes; the classes; the colours.
    pub const passes = 4;
    /// The half-size picture, alone.
    pub const half_pass = 4;

    pub fn init(mosaic: Mosaic, pass: u32) error{ NotXTrans, TooSmall }!Push {
        const phase = mosaic.cfa.xtransPhase() orelse return error.NotXTrans;
        if (mosaic.width < 6 or mosaic.height < 6) return error.TooSmall;
        const x = lines(phase[0], mosaic.width);
        const y = lines(phase[1], mosaic.height);
        return .{ .width = mosaic.width, .height = mosaic.height, .phase_x = phase[0], .phase_y = phase[1], .first_x = x[0], .first_y = y[0], .span_x = x[1], .span_y = y[1], .pass = pass };
    }

    /// The invocations of its pass: a site each, or a pixel of the half-size picture.
    pub fn count(p: *const Push) u32 {
        return if (p.pass == half_pass) (p.width / 2) * (p.height / 2) else p.width * p.height;
    }
};

/// The pattern is symmetric about the greens that stand alone: every third line of sites.
/// The first of them along `n` sites, and how far the last is from it.
fn lines(phase: u32, n: u32) [2]i32 {
    const alone = comptime for (0..3) |k| {
        if (kindOf(k, 0) == 0 or kindOf(k, 1) == 0 or kindOf(k, 2) == 0) break k;
    };
    const first = (alone + 6 - phase) % 3;
    return .{ @intCast(first), @intCast((n - 1 - first) / 3 * 3) };
}

/// Coordinate `v` of `n`: itself inside, mirrored about the lines of symmetry outside.
pub inline fn fold(v: i32, n: i32, first: i32, span: i32) i32 {
    if (v >= 0 and v < n) return v;
    const m = @mod(v - first, 2 * span);
    return first + (if (m > span) 2 * span - m else m);
}

/// The light a pixel is classed by.
pub inline fn lightOf(r: f32, g: f32, b: f32) f32 {
    return 0.25 * r + 0.5 * g + 0.25 * b;
}

/// The window the structure is read in: its weights along each side.
pub const window = [5]f32{ 0.1, 0.24, 0.32, 0.24, 0.1 };

/// From how much the light changes along its strongest direction, over the light itself.
const strong = [strengths - 1]f32{ 0.02, 0.05, 0.12 };
/// From how much more than across it.
const plain = [coherences - 1]f32{ 0.35, 0.65 };
/// Below this share of white the light counts as this.
const dark = 0.02;

/// The class of a site whose surroundings' light is `light` and changes by `xx`, `xy`, `yy` (the
/// mean products of its slopes), seen from the canonical site of its kind.
pub inline fn classOf(xx: f32, xy: f32, yy: f32, light: f32, a: f32, b: f32, c: f32, d: f32) u32 {
    // The slopes turned to the canonical site's directions.
    const u = a * a * xx + 2 * a * c * xy + c * c * yy;
    const v = b * b * xx + 2 * b * d * xy + d * d * yy;
    const cross = 2 * (a * b * xx + (a * d + b * c) * xy + c * d * yy);
    const across = u - v;
    const root = @sqrt(across * across + cross * cross);
    const most = @sqrt(@max(0.5 * (u + v + root), 0));
    const least = @sqrt(@max(0.5 * (u + v - root), 0));
    const strength = most / (@max(light, 0) + dark);
    const share = (most - least) / (most + least + 1e-9);
    var s: u32 = 0;
    if (strength > strong[0]) s = 1;
    if (strength > strong[1]) s = 2;
    if (strength > strong[2]) s = 3;
    var p: u32 = 0;
    if (share > plain[0]) p = 1;
    if (share > plain[1]) p = 2;
    // The direction, doubled, in eighths of a turn: 0 across the columns, 4 across the rows.
    const eighth = 0.41421356; // the tangent of a sixteenth of a turn
    const ax = @abs(across);
    const ac = @abs(cross);
    var g: u32 = 0;
    if (ac <= eighth * ax) {
        g = if (across >= 0) 0 else 4;
    } else if (ax <= eighth * ac) {
        g = if (cross >= 0) 2 else 6;
    } else if (across >= 0) {
        g = if (cross >= 0) 1 else 7;
    } else {
        g = if (cross >= 0) 3 else 5;
    }
    return (s * coherences + p) * angles + g;
}

/// The pixel of a site that recorded `v` in colour `own`, its filters having given `first` and
/// `second`.
pub inline fn compose(kind: u32, own_red: bool, swap: bool, v: f32, first: f32, second: f32) Pixel {
    if (kind == 2) return if (own_red) .{ v, first, second, 1 } else .{ second, first, v, 1 };
    return if (swap) .{ second, v, first, 1 } else .{ first, v, second, 1 };
}

/// RGB from the mosaic, in a new image (alpha 1).
pub fn demosaic(gpa: Allocator, io: std.Io, mosaic: Mosaic) Error!Image {
    var out = try Image.init(gpa, mosaic.width, mosaic.height);
    errdefer out.deinit(gpa);
    const table = try gpa.create(Table);
    defer gpa.destroy(table);
    fill(table);
    try demosaicWith(default_tile, io, table, mosaic, out);
    return out;
}

/// Side of a tile, in sites.
const default_tile = 64;

/// `demosaic` with filters of `table`, in tiles of `tile` sites, which must not change the
/// result.
pub fn demosaicWith(comptime tile: usize, io: std.Io, table: *const Table, mosaic: Mosaic, out: Image) Error!void {
    const push = try Push.init(mosaic, 0);
    if (out.width != mosaic.width or out.height != mosaic.height) return error.SizeMismatch;
    const T = Tiler(tile);
    const across = std.math.divCeil(usize, mosaic.width, tile) catch unreachable;
    const down = std.math.divCeil(usize, mosaic.height, tile) catch unreachable;
    const ctx: T.Context = .{ .mosaic = &mosaic, .push = push, .table = table, .out = out, .across = across, .offsets = T.offsetsOf() };
    try core.parallel.forRange(io, across * down, 1, &ctx, struct {
        fn run(c: *const T.Context, begin: usize, end: usize) void {
            var s: T.Scratch = undefined;
            for (begin..end) |k| T.process(c, k % c.across * tile, k / c.across * tile, &s);
        }
    }.run);
}

fn Tiler(comptime tile: usize) type {
    return struct {
        /// The side of the working region: a tile and what its results read.
        const S = tile + 2 * reach;
        const Plane = [S * S]f32;

        const Scratch = struct {
            cfa: Plane,
            light: Plane,
            /// The products of the light's slopes, and the light.
            slopes: [S * S]@Vector(4, f32),
            /// `slopes` averaged along the rows.
            rows: [S * S]@Vector(4, f32),
        };

        const Context = struct {
            mosaic: *const Mosaic,
            push: Push,
            table: *const Table,
            out: Image,
            across: usize,
            /// Per site of the pattern, where each tap of its filters is read.
            offsets: [36][taps]i32,
        };

        fn offsetsOf() [36][taps]i32 {
            var out: [36][taps]i32 = undefined;
            for (&out, sites) |*o, s| for (o, 0..) |*v, k| {
                const dx = @as(i32, @intCast(k % side)) - radius;
                const dy = @as(i32, @intCast(k / side)) - radius;
                v.* = (s.turn.c * dx + s.turn.d * dy) * @as(i32, S) + s.turn.a * dx + s.turn.b * dy;
            };
            return out;
        }

        /// The sites about `p` as the filters of its kind take them.
        inline fn gather(cfa: *const Plane, p: usize, offsets: *const [taps]i32) [taps]f32 {
            var v: [taps]f32 = undefined;
            const base: isize = @intCast(p);
            for (&v, offsets) |*o, k| o.* = cfa[@intCast(base + k)];
            return v;
        }

        fn dot(v: *const [taps]f32, w: *const [taps]f32) f32 {
            const V = @Vector(16, f32);
            var sum: V = @splat(0);
            comptime var k: usize = 0;
            inline while (k + 16 <= taps) : (k += 16) sum += @as(V, v[k..][0..16].*) * @as(V, w[k..][0..16].*);
            var rest: f32 = 0;
            inline while (k < taps) : (k += 1) rest += v[k] * w[k];
            return @reduce(.Add, sum) + rest;
        }

        /// The part of a region that lies in the picture: columns x0..x1, rows y0..y1.
        const Inside = struct { x0: usize, y0: usize, x1: usize, y1: usize };

        /// The nearest value inside, for what lies outside, in a region of `rw × rh`.
        fn extend(comptime T: type, plane: *[S * S]T, in: Inside, rw: usize, rh: usize) void {
            if (in.x0 != 0 or in.x1 != rw) for (in.y0..in.y1) |j| {
                const row = plane[j * S ..][0..rw];
                @memset(row[0..in.x0], row[in.x0]);
                @memset(row[in.x1..], row[in.x1 - 1]);
            };
            for (0..in.y0) |j| @memcpy(plane[j * S ..][0..rw], plane[in.y0 * S ..][0..rw]);
            for (in.y1..rh) |j| @memcpy(plane[j * S ..][0..rw], plane[(in.y1 - 1) * S ..][0..rw]);
        }

        fn process(c: *const Context, x0: usize, y0: usize, s: *Scratch) void {
            const m = c.mosaic;
            const q = &c.push;
            const w: usize = @min(tile, m.width - x0);
            const h: usize = @min(tile, m.height - y0);
            const rw = w + 2 * reach;
            const rh = h + 2 * reach;
            const left = @as(i32, @intCast(x0)) - reach;
            const top = @as(i32, @intCast(y0)) - reach;

            for (0..rh) |j| {
                const sy: usize = @intCast(fold(top + @as(i32, @intCast(j)), @intCast(m.height), q.first_y, q.span_y));
                const src = m.samples[sy * m.width ..][0..m.width];
                const dst = s.cfa[j * S ..][0..rw];
                if (left >= 0 and @as(usize, @intCast(left)) + rw <= m.width) {
                    @memcpy(dst, src[@intCast(left)..][0..rw]);
                } else for (dst, 0..) |*d, i| {
                    d.* = src[@intCast(fold(left + @as(i32, @intCast(i)), @intCast(m.width), q.first_x, q.span_x))];
                }
            }
            // The place in the pattern of the region's first site.
            const px: usize = @intCast(@mod(left + @as(i32, @intCast(q.phase_x)), 6));
            const py: usize = @intCast(@mod(top + @as(i32, @intCast(q.phase_y)), 6));

            for (radius..rh - radius) |j| for (radius..rw - radius) |i| {
                const at = (py + j) % 6 * 6 + (px + i) % 6;
                const v = gather(&s.cfa, j * S + i, &c.offsets[at]);
                s.light[j * S + i] = dot(&v, c.table[At.light + sites[at].kind * taps ..][0..taps]);
            };
            // Past the picture's edge the light, then its slopes, are the nearest site's.
            const in: Inside = .{
                .x0 = @intCast(@max(-left, 0)),
                .y0 = @intCast(@max(-top, 0)),
                .x1 = @min(rw, @as(usize, @intCast(@as(i32, @intCast(m.width)) - left))),
                .y1 = @min(rh, @as(usize, @intCast(@as(i32, @intCast(m.height)) - top))),
            };
            extend(f32, &s.light, in, rw, rh);
            const inner = radius + 1;
            for (inner..rh - inner) |j| for (inner..rw - inner) |i| {
                const p = j * S + i;
                const gx = 0.5 * (s.light[p + 1] - s.light[p - 1]);
                const gy = 0.5 * (s.light[p + S] - s.light[p - S]);
                s.slopes[p] = .{ gx * gx, gx * gy, gy * gy, s.light[p] };
            };
            extend(@Vector(4, f32), &s.slopes, in, rw, rh);
            for (inner..rh - inner) |j| for (reach..rw - reach) |i| {
                var sum: @Vector(4, f32) = @splat(0);
                inline for (window, 0..) |k, n| sum += @as(@Vector(4, f32), @splat(k)) * s.slopes[j * S + i + n - 2];
                s.rows[j * S + i] = sum;
            };
            for (reach..rh - reach) |j| {
                const out = c.out.row(@intCast(y0 + j - reach))[x0..][0..w];
                for (out, reach..) |*o, i| {
                    const p = j * S + i;
                    var sum: @Vector(4, f32) = @splat(0);
                    inline for (window, 0..) |k, n| sum += @as(@Vector(4, f32), @splat(k)) * s.rows[p + n * S - 2 * S];
                    const at = (py + j) % 6 * 6 + (px + i) % 6;
                    const t = sites[at].turn;
                    const kind = sites[at].kind;
                    const class = classOf(sum[0], sum[1], sum[2], sum[3], @floatFromInt(t.a), @floatFromInt(t.b), @floatFromInt(t.c), @floatFromInt(t.d));
                    const filters = c.table[At.colour(kind, class)..][0 .. 2 * taps];
                    const v = gather(&s.cfa, p, &c.offsets[at]);
                    o.* = compose(kind, canon.colors[at] == 0, t.swap, s.cfa[p], dot(&v, filters[0..taps]), dot(&v, filters[taps..]));
                }
            }
        }
    };
}

/// Pixel (`x`, `y`) of the half-size picture: the colours of the 2 × 2 sites it covers, from
/// `half_taps` sites about them. `src.v[i]` is site `i` of the mosaic, `table.v[i]` the table's
/// value `i`; `p` points to a `Push`.
pub inline fn halfAt(src: anytype, table: anytype, p: anytype, x: u32, y: u32) Pixel {
    const px = (2 * x + p.phase_x) % 6;
    const py = (2 * y + p.phase_y) % 6;
    const swap = (px / 3 + py / 3) & 1 == 1;
    var at: u32 = At.half + ((py % 3) * 3 + px % 3) * 3 * half_taps;
    const w: i32 = @bitCast(p.width);
    const h: i32 = @bitCast(p.height);
    const left: i32 = @as(i32, @bitCast(2 * x)) - 2;
    const top: i32 = @as(i32, @bitCast(2 * y)) - 2;
    var r: f32 = 0;
    var g: f32 = 0;
    var b: f32 = 0;
    var j: i32 = 0;
    while (j < half_side) : (j += 1) {
        const row = fold(top + j, h, p.first_y, p.span_y) * w;
        var i: i32 = 0;
        while (i < half_side) : (i += 1) {
            const v = src.v[@as(u32, @bitCast(row + fold(left + i, w, p.first_x, p.span_x)))];
            r += v * table.v[at];
            g += v * table.v[at + half_taps];
            b += v * table.v[at + 2 * half_taps];
            at += 1;
        }
    }
    return if (swap) .{ b, g, r, 1 } else .{ r, g, b, 1 };
}

/// Half-size RGB, for thumbnails and views at half the size or less: `out` has the mosaic's
/// size halved, rounded down.
pub fn halved(gpa: Allocator, io: std.Io, mosaic: Mosaic, out: Image) Error!void {
    const table = try gpa.create(Table);
    defer gpa.destroy(table);
    fill(table);
    try halvedWith(io, table, mosaic, out);
}

pub fn halvedWith(io: std.Io, table: *const Table, mosaic: Mosaic, out: Image) Error!void {
    const push = try Push.init(mosaic, Push.half_pass);
    if (out.width != mosaic.width / 2 or out.height != mosaic.height / 2) return error.SizeMismatch;
    const Ctx = struct {
        push: Push,
        src: struct { v: []const f32 },
        table: struct { v: *const Table },
        out: Image,

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            for (begin..end) |y| for (c.out.row(@intCast(y)), 0..) |*o, x| {
                o.* = halfAt(c.src, c.table, &c.push, @intCast(x), @intCast(y));
            };
        }
    };
    const ctx: Ctx = .{ .push = push, .src = .{ .v = mosaic.samples }, .table = .{ .v = table }, .out = out };
    try core.parallel.forRange(io, out.height, core.parallel.suggestGrain(core.parallel.cpuCount(), out.height, 8), &ctx, Ctx.rows);
}

test {
    _ = @import("tests/xtrans_test.zig");
}
