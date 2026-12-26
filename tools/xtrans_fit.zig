//! Makes the filters of the X-Trans demosaic (`src/kernels/xtrans.bin`), and measures them.
//!
//! A photograph of a Bayer sensor, demosaiced and made smaller by a whole factor, gives a picture
//! whose three colours are known at every pixel. An X-Trans mosaic is taken from it; the filters
//! are the least squares fit of the truth from the mosaic, class by class, each pixel counting
//! by the inverse of its light (as the eye sees it, about), with a little noise allowed for (a
//! filter that would raise it costs more) and with flat colours held.
//!
//! Usage: xtrans-fit fit OUT FACTOR:FILE...   the table, from these photographs
//!        xtrans-fit check FACTOR:FILE...     PSNR and mean ΔE 2000 of the table built in, on
//!                                            photographs it was not made from; and of `rcd` on a
//!                                            Bayer mosaic of the same picture, to compare
//!        xtrans-fit denoise FACTOR:FILE...   the same with a sensor's noise added, before and
//!                                            after `denoise`, on both patterns
//!        xtrans-fit shift FACTOR:FILE...     the same with red and blue drawn larger and smaller, as
//!                                            a lens does, before and after `chromatic` undoes it
//! At most the middle 1800 × 1350 pixels of the smaller picture are used.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const xt = kernels.xtrans;
const Mosaic = kernels.Mosaic;
const Image = core.Image;

/// Pixels left out along each edge.
const margin = 16;
/// The noise allowed for: a share of a mosaic's mean square.
const noise = 3e-4;
/// The change to a neighbour (sRGB-encoded) from which a pixel counts as detail.
const detail_step = 0.04;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const fitting = args.len > 3 and std.mem.eql(u8, args[1], "fit");
    if (args.len > 2 and std.mem.eql(u8, args[1], "denoise")) return quieted(gpa, io, args[2..]);
    if (args.len > 2 and std.mem.eql(u8, args[1], "shift")) return realigned(gpa, io, args[2..]);
    if (!fitting and !(args.len > 2 and std.mem.eql(u8, args[1], "check"))) {
        std.debug.print("Usage: xtrans-fit fit OUT FACTOR:FILE... | check FACTOR:FILE... | denoise FACTOR:FILE... | shift FACTOR:FILE...\n", .{});
        return 2;
    }
    if (!fitting) return check(gpa, io, args[2..]);
    const truths = try arena.alloc(Image, args.len - 3);
    for (truths, args[3..]) |*t, a| t.* = try truthOf(gpa, io, a);
    defer for (truths) |*t| t.deinit(gpa);
    const table = try arena.create(xt.Table);
    @memset(table, 0);
    xt.fillSites(table);
    try fitLight(gpa, io, truths, table);
    try fitColours(gpa, io, truths, table);
    try fitHalf(gpa, io, truths, table);
    const bytes = try arena.alloc(u8, 2 * xt.fitted);
    for (table[0..xt.fitted], 0..) |v, k| std.mem.writeInt(i16, bytes[2 * k ..][0..2], @intFromFloat(v * xt.unit), .little);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = args[2], .data = bytes });
    return 0;
}

/// The picture `FACTOR:FILE` stands for, white balanced, in the camera's colours, 0 to 1.
fn truthOf(gpa: Allocator, io: std.Io, arg: []const u8) !Image {
    const colon = std.mem.findScalar(u8, arg, ':') orelse return error.NoFactor;
    const factor = try std.fmt.parseInt(u32, arg[0..colon], 10);
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, arg[colon + 1 ..], gpa, .limited64(core.limits.max_file_size));
    defer gpa.free(bytes);
    var image = try raw.load(gpa, io, .init(bytes), null);
    defer image.deinit(gpa);
    const w: u32 = @min(image.crop.width / factor, 1800);
    const h: u32 = @min(image.crop.height / factor, 1350);
    // A little below the middle: less sky.
    const area: core.Rect = .{ .x = image.crop.x + (image.crop.width - w * factor) / 2, .y = image.crop.y + (image.crop.height - h * factor) * 2 / 3, .width = w * factor, .height = h * factor };
    var mosaic = try kernels.normalize(gpa, io, image, area);
    defer mosaic.deinit(gpa);
    if (kernels.Multipliers.asShot(image.color)) |m| try m.apply(io, &mosaic);
    var full = try kernels.demosaic.rcd(gpa, io, mosaic);
    defer full.deinit(gpa);
    const out = try Image.init(gpa, w, h);
    var tones: [256]u32 = @splat(0);
    for (0..h) |y| for (out.row(@intCast(y)), 0..) |*o, x| {
        var s: core.Pixel = @splat(0);
        for (0..factor) |j| for (full.row(@intCast(y * factor + j))[x * factor ..][0..factor]) |q| {
            s += q;
        };
        const v: [4]f32 = s / core.simd.splat(@floatFromInt(factor * factor));
        o.* = v;
        tones[@intFromFloat(std.math.clamp(@max(v[0], v[1], v[2]) * 128, 0, 255))] += 1;
    };
    // As bright as it goes with 99.5 % of it within the range.
    var left: usize = @as(usize, w) * h / 200;
    var top: usize = 255;
    while (top > 0 and left > tones[top]) : (top -= 1) left -= tones[top];
    const gain = 0.95 * 128 / @as(f32, @floatFromInt(top + 1));
    for (out.pixels) |*p| p.* = core.simd.clamp(p.* * core.simd.splat(gain), 0, 1);
    return out;
}

/// The mosaic a sensor of pattern `cfa` records of `truth`.
fn mosaicOf(gpa: Allocator, truth: Image, cfa: raw.SensorImage.Cfa) !Mosaic {
    const samples = try gpa.alloc(f32, truth.pixels.len);
    for (samples, truth.pixels, 0..) |*o, p, i| {
        const v: [4]f32 = p;
        o.* = v[cfa.at(@intCast(i % truth.width), @intCast(i / truth.width))];
    }
    return .{ .width = truth.width, .height = truth.height, .samples = samples, .cfa = cfa };
}

/// The sums of a least squares fit of `outs` values from `n` samples.
fn Sums(comptime n: usize, comptime outs: usize) type {
    return struct {
        const Self = @This();
        const V = @Vector(n, f32);
        ata: [n][n]f32,
        atb: [outs][n]f32,
        count: f64,

        fn add(s: *Self, samples: [n]f32, want: [outs]f32, weight: f32) void {
            const v: V = samples;
            for (0..n) |i| s.ata[i] = @as(V, s.ata[i]) + v * @as(V, @splat(samples[i] * weight));
            for (0..outs) |k| s.atb[k] = @as(V, s.atb[k]) + v * @as(V, @splat(want[k] * weight));
            s.count += 1;
        }

        fn merge(s: *Self, o: *const Self) void {
            if (o.count == 0) return;
            for (0..n) |i| s.ata[i] = @as(V, s.ata[i]) + @as(V, o.ata[i]);
            for (0..outs) |k| s.atb[k] = @as(V, s.atb[k]) + @as(V, o.atb[k]);
            s.count += o.count;
        }

        /// The taps, those of each colour (`colors`) held to add up to `sums`, whole numbers of
        /// `1 / xt.unit`; `all` holds up a fit of few samples.
        fn solve(s: *const Self, all: *const Self, colors: [n]u8, sums: [outs][3]f32, exact: bool, out: *[outs][n]f32) void {
            const lean = 200 / @max(all.count, 1);
            var m: [n][n]f64 = undefined;
            var trace: f64 = 0;
            for (0..n) |i| {
                for (0..n) |j| m[i][j] = s.ata[i][j] + lean * all.ata[i][j];
                trace += m[i][i];
            }
            const mean = trace / n;
            const hold = 100 * mean;
            for (0..n) |i| {
                m[i][i] += noise * mean;
                for (0..n) |j| if (colors[i] == colors[j]) {
                    m[i][j] += hold;
                };
            }
            // Cholesky's factor.
            var l: [n][n]f64 = @splat(@splat(0));
            for (0..n) |i| for (0..i + 1) |j| {
                var v = m[i][j];
                for (0..j) |k| v -= l[i][k] * l[j][k];
                l[i][j] = if (i == j) @sqrt(@max(v, 1e-30)) else v / l[j][j];
            };
            for (out, 0..) |*o, k| {
                var y: [n]f64 = undefined;
                for (0..n) |i| {
                    var v = @as(f64, s.atb[k][i]) + lean * all.atb[k][i] + hold * sums[k][colors[i]];
                    for (0..i) |j| v -= l[i][j] * y[j];
                    y[i] = v / l[i][i];
                }
                var i: usize = n;
                while (i > 0) {
                    i -= 1;
                    for (i + 1..n) |j| y[i] -= l[j][i] * y[j];
                    y[i] /= l[i][i];
                }
                var units: [n]i32 = undefined;
                for (&units, y) |*u, v| u.* = @intFromFloat(@round(v * xt.unit));
                if (exact) for (0..3) |c| {
                    // What rounding left goes to the colour's largest tap.
                    var rest: i32 = @intFromFloat(@round(sums[k][c] * xt.unit));
                    var largest: ?usize = null;
                    for (units, 0..) |u, t| if (colors[t] == c) {
                        rest -= u;
                        if (largest == null or @abs(u) > @abs(units[largest.?])) largest = t;
                    };
                    units[largest.?] += rest;
                };
                for (o, units) |*q, u| q.* = @as(f32, @floatFromInt(@as(i16, @intCast(u)))) / xt.unit;
            }
        }
    };
}

/// Adds up `Job.site` over the pixels of every truth, on every core. `job` has `Total` (what is
/// summed), `prepare` (a truth's own data) and `site`.
fn gather(gpa: Allocator, io: std.Io, truths: []const Image, comptime Job: type, job: *const Job, totals: []Job.Total) !void {
    @memset(std.mem.sliceAsBytes(totals), 0);
    for (truths) |truth| {
        var mosaic = try mosaicOf(gpa, truth, xt.canon);
        defer mosaic.deinit(gpa);
        var data = try job.prepare(gpa, io, mosaic);
        defer data.deinit(gpa);
        const bands = 16;
        const own = try gpa.alloc(Job.Total, bands * totals.len);
        defer gpa.free(own);
        @memset(std.mem.sliceAsBytes(own), 0);
        const Ctx = struct {
            job: *const Job,
            data: *const Job.Data,
            mosaic: *const Mosaic,
            truth: Image,
            own: []Job.Total,
            each: usize,

            fn run(c: *const @This(), begin: usize, end: usize) void {
                for (begin..end) |b| {
                    const rows = c.truth.height - 2 * margin;
                    for (margin + b * rows / bands..margin + (b + 1) * rows / bands) |y| for (margin..c.truth.width - margin) |x| {
                        c.job.site(c.data, c.mosaic, c.truth, @intCast(x), @intCast(y), c.own[b * c.each ..][0..c.each]);
                    };
                }
            }
        };
        const ctx: Ctx = .{ .job = job, .data = &data, .mosaic = &mosaic, .truth = truth, .own = own, .each = totals.len };
        try core.parallel.forRange(io, bands, 1, &ctx, Ctx.run);
        for (0..bands) |b| for (totals, own[b * totals.len ..][0..totals.len]) |*t, *o| t.merge(o);
    }
}

fn lightOf(p: core.Pixel) f32 {
    const v: [4]f32 = p;
    return xt.lightOf(v[0], v[1], v[2]);
}

fn weightOf(p: core.Pixel) f32 {
    return 1 / (lightOf(p) + 0.02);
}

/// The sites about (x, y) as seen through `turn`.
fn around(m: *const Mosaic, x: i32, y: i32, t: xt.Turn) [xt.taps]f32 {
    var out: [xt.taps]f32 = undefined;
    for (&out, 0..) |*o, k| {
        const dx = @as(i32, @intCast(k % xt.side)) - xt.radius;
        const dy = @as(i32, @intCast(k / xt.side)) - xt.radius;
        o.* = m.samples[@as(usize, @intCast(y + t.c * dx + t.d * dy)) * m.width + @as(usize, @intCast(x + t.a * dx + t.b * dy))];
    }
    return out;
}

/// Every turn of every site.
const Turns = struct {
    all: [36][16]xt.Turn,
    n: [36]usize,

    fn init() Turns {
        var t: Turns = undefined;
        for (&t.all, &t.n, 0..) |*a, *n, k| n.* = xt.turnsOf(@intCast(k % 6), @intCast(k / 6), a);
        return t;
    }

    /// One of site (x, y)'s, taking turns.
    fn some(t: *const Turns, x: u32, y: u32) xt.Turn {
        const at = y % 6 * 6 + x % 6;
        return t.all[at][(x / 6 * 31 + y / 6 * 17) % t.n[at]];
    }
};

const Nothing = struct {
    fn deinit(_: *Nothing, _: Allocator) void {}
};

fn colorsOf(kind: u32) [xt.taps]u8 {
    var c: [xt.taps]u8 = undefined;
    for (&c, 0..) |*o, k| o.* = xt.tapColor(kind, k);
    return c;
}

fn fitLight(gpa: Allocator, io: std.Io, truths: []const Image, table: *xt.Table) !void {
    const Job = struct {
        const Total = Sums(xt.taps, 1);
        const Data = Nothing;
        turns: Turns,

        fn prepare(_: *const @This(), _: Allocator, _: std.Io, _: Mosaic) !Data {
            return .{};
        }

        fn site(j: *const @This(), _: *const Data, m: *const Mosaic, truth: Image, x: u32, y: u32, own: []Total) void {
            if ((x * 7 + y * 3) % 5 != 0) return;
            const p = truth.row(y)[x];
            own[xt.sites[y % 6 * 6 + x % 6].kind].add(around(m, @intCast(x), @intCast(y), j.turns.some(x, y)), .{lightOf(p)}, weightOf(p));
        }
    };
    const totals = try gpa.alloc(Job.Total, xt.kinds);
    defer gpa.free(totals);
    const job: Job = .{ .turns = .init() };
    try gather(gpa, io, truths, Job, &job, totals);
    for (totals, 0..) |*t, kind| {
        var out: [1][xt.taps]f32 = undefined;
        t.solve(t, colorsOf(@intCast(kind)), .{.{ 0.25, 0.5, 0.25 }}, false, &out);
        // The same seen from each of the site's turns: mirrored at the edge, the light is too.
        const at: usize = for (xt.sites, 0..) |s, k| {
            if (s.kind == kind) break k;
        } else unreachable;
        const base = job.turns.all[at][0];
        for (table[xt.At.light + kind * xt.taps ..][0..xt.taps], 0..) |*o, k| {
            const dx = @as(i32, @intCast(k % xt.side)) - xt.radius;
            const dy = @as(i32, @intCast(k / xt.side)) - xt.radius;
            const sx = base.a * dx + base.b * dy;
            const sy = base.c * dx + base.d * dy;
            var sum: f32 = 0;
            const n = job.turns.n[at];
            for (job.turns.all[at][0..n]) |q| {
                // The canonical offset that lies there by this turn (its inverse is its transpose).
                const cx = q.a * sx + q.c * sy;
                const cy = q.b * sx + q.d * sy;
                sum += out[0][@intCast((cy + xt.radius) * xt.side + cx + xt.radius)];
            }
            o.* = @round(sum / @as(f32, @floatFromInt(n)) * xt.unit) / xt.unit;
        }
    }
}

fn fitColours(gpa: Allocator, io: std.Io, truths: []const Image, table: *xt.Table) !void {
    const Job = struct {
        const Total = Sums(xt.taps, 2);
        const Data = struct {
            structure: [][4]f32,

            fn deinit(d: *Data, a: Allocator) void {
                a.free(d.structure);
            }
        };
        turns: Turns,
        table: *const xt.Table,

        /// Each site's structure, as the demosaic reads it.
        fn prepare(j: *const @This(), a: Allocator, i: std.Io, m: Mosaic) !Data {
            const light = try a.alloc(f32, m.samples.len);
            defer a.free(light);
            const Ctx = struct {
                m: *const Mosaic,
                table: *const xt.Table,
                light: []f32,
                out: [][4]f32,

                fn lights(c: *const @This(), begin: usize, end: usize) void {
                    for (begin..end) |y| for (0..c.m.width) |x| {
                        const o = &c.light[y * c.m.width + x];
                        o.* = 0;
                        if (x < 4 or y < 4 or x + 4 >= c.m.width or y + 4 >= c.m.height) continue;
                        const s = xt.sites[y % 6 * 6 + x % 6];
                        for (around(c.m, @intCast(x), @intCast(y), s.turn), c.table[xt.At.light + s.kind * xt.taps ..][0..xt.taps]) |v, k| o.* += v * k;
                    };
                }

                fn structures(c: *const @This(), begin: usize, end: usize) void {
                    const w = c.m.width;
                    for (begin..end) |y| for (0..w) |x| {
                        if (x < 8 or y < 8 or x + 8 >= w or y + 8 >= c.m.height) continue;
                        var sum: [4]f32 = @splat(0);
                        for (xt.window, 0..) |ky, dy| for (xt.window, 0..) |kx, dx| {
                            const p = (y + dy - 2) * w + x + dx - 2;
                            const gx = 0.5 * (c.light[p + 1] - c.light[p - 1]);
                            const gy = 0.5 * (c.light[p + w] - c.light[p - w]);
                            for (&sum, [4]f32{ gx * gx, gx * gy, gy * gy, c.light[p] }) |*q, v| q.* += kx * ky * v;
                        };
                        c.out[y * w + x] = sum;
                    };
                }
            };
            const out = try a.alloc([4]f32, m.samples.len);
            errdefer a.free(out);
            const ctx: Ctx = .{ .m = &m, .table = j.table, .light = light, .out = out };
            try core.parallel.forRange(i, m.height, 8, &ctx, Ctx.lights);
            try core.parallel.forRange(i, m.height, 8, &ctx, Ctx.structures);
            return .{ .structure = out };
        }

        fn site(j: *const @This(), d: *const Data, m: *const Mosaic, truth: Image, x: u32, y: u32, own: []Total) void {
            const at = y % 6 * 6 + x % 6;
            const kind = xt.sites[at].kind;
            const t = j.turns.some(x, y);
            const s = d.structure[@as(usize, y) * m.width + x];
            const class = xt.classOf(s[0], s[1], s[2], s[3], @floatFromInt(t.a), @floatFromInt(t.b), @floatFromInt(t.c), @floatFromInt(t.d));
            const p = truth.row(y)[x];
            const v: [4]f32 = p;
            const want: [2]f32 = if (kind == 2) .{ v[1], if (xt.canon.colors[at] == 0) v[2] else v[0] } else if (t.swap) .{ v[2], v[0] } else .{ v[0], v[2] };
            own[kind * xt.classes + class].add(around(m, @intCast(x), @intCast(y), t), want, weightOf(p));
        }
    };
    const totals = try gpa.alloc(Job.Total, xt.kinds * xt.classes);
    defer gpa.free(totals);
    try gather(gpa, io, truths, Job, &.{ .turns = .init(), .table = table }, totals);
    const all = try gpa.create(Job.Total);
    defer gpa.destroy(all);
    for (0..xt.kinds) |kind| {
        const of = totals[kind * xt.classes ..][0..xt.classes];
        all.* = std.mem.zeroes(Job.Total);
        for (of) |*t| all.merge(t);
        const colors = colorsOf(@intCast(kind));
        const own = colors[xt.taps / 2];
        var sums: [2][3]f32 = @splat(@splat(0));
        sums[0][if (kind == 2) 1 else 0] = 1;
        sums[1][if (kind == 2) 2 - own else 2] = 1;
        for (of, 0..) |*t, class| {
            var out: [2][xt.taps]f32 = undefined;
            t.solve(all, colors, sums, true, &out);
            const at = xt.At.colour(@intCast(kind), @intCast(class));
            for (out, 0..) |o, k| @memcpy(table[at + k * xt.taps ..][0..xt.taps], &o);
        }
    }
}

fn fitHalf(gpa: Allocator, io: std.Io, truths: []const Image, table: *xt.Table) !void {
    const Job = struct {
        const Total = Sums(xt.half_taps, 3);
        const Data = Nothing;

        fn prepare(_: *const @This(), _: Allocator, _: std.Io, _: Mosaic) !Data {
            return .{};
        }

        /// The cell whose first site is (x, y), wherever it falls.
        fn site(_: *const @This(), _: *const Data, m: *const Mosaic, truth: Image, x: u32, y: u32, own: []Total) void {
            var v: [xt.half_taps]f32 = undefined;
            for (&v, 0..) |*o, k| o.* = m.samples[@as(usize, y + k / xt.half_side - 2) * m.width + x + k % xt.half_side - 2];
            const p = (truth.row(y)[x] + truth.row(y)[x + 1] + truth.row(y + 1)[x] + truth.row(y + 1)[x + 1]) * core.simd.splat(0.25);
            const c: [4]f32 = p;
            const swap = (x % 6 / 3 + y % 6 / 3) % 2 == 1;
            own[y % 3 * 3 + x % 3].add(v, if (swap) .{ c[2], c[1], c[0] } else c[0..3].*, weightOf(p));
        }
    };
    const totals = try gpa.alloc(Job.Total, xt.half_phases);
    defer gpa.free(totals);
    try gather(gpa, io, truths, Job, &.{}, totals);
    for (totals, 0..) |*t, phase| {
        var colors: [xt.half_taps]u8 = undefined;
        for (&colors, 0..) |*o, k| o.* = xt.halfColor(phase, k);
        var out: [3][xt.half_taps]f32 = undefined;
        t.solve(t, colors, .{ .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 0, 0, 1 } }, true, &out);
        for (out, 0..) |o, k| @memcpy(table[xt.At.half + (phase * 3 + k) * xt.half_taps ..][0..xt.half_taps], &o);
    }
}

const Score = struct {
    /// Over every pixel, then over detail.
    psnr: [2]f64 = @splat(0),
    delta: [2]f64 = @splat(0),
};

fn check(gpa: Allocator, io: std.Io, files: []const [:0]const u8) !u8 {
    const names = [_][]const u8{ "xtrans", "bayer rcd", "half" };
    var mean: [names.len]Score = @splat(.{});
    for (files) |f| {
        var truth = try truthOf(gpa, io, f);
        defer truth.deinit(gpa);
        var m = try mosaicOf(gpa, truth, xt.canon);
        defer m.deinit(gpa);
        var b = try mosaicOf(gpa, truth, .bayer("RGGB"));
        defer b.deinit(gpa);
        var small = try Image.init(gpa, truth.width / 2, truth.height / 2);
        defer small.deinit(gpa);
        for (0..small.height) |y| for (small.row(@intCast(y)), 0..) |*o, x| {
            const top = truth.row(@intCast(2 * y))[2 * x ..];
            const bottom = truth.row(@intCast(2 * y + 1))[2 * x ..];
            o.* = (top[0] + top[1] + bottom[0] + bottom[1]) * core.simd.splat(0.25);
        };
        var half = try Image.init(gpa, truth.width / 2, truth.height / 2);
        defer half.deinit(gpa);
        try xt.halved(gpa, io, m, half);
        var ours = try xt.demosaic(gpa, io, m);
        defer ours.deinit(gpa);
        var rcd = try kernels.demosaic.rcd(gpa, io, b);
        defer rcd.deinit(gpa);
        const scores = [names.len]Score{ try score(gpa, io, truth, ours), try score(gpa, io, truth, rcd), try score(gpa, io, small, half) };
        std.debug.print("{d:.2} / {d:.2}  {s}\n", .{ scores[0].psnr[0], scores[1].psnr[0], std.fs.path.basename(f) });
        for (&mean, scores) |*t, s| for (0..2) |k| {
            t.psnr[k] += s.psnr[k] / @as(f64, @floatFromInt(files.len));
            t.delta[k] += s.delta[k] / @as(f64, @floatFromInt(files.len));
        };
    }
    for (mean, names) |s, n| std.debug.print("{s:<10} all {d:.2} dB ΔE {d:.3}   detail {d:.2} dB ΔE {d:.3}\n", .{ n, s.psnr[0], s.delta[0], s.psnr[1], s.delta[1] });
    return 0;
}

/// Red and blue moved by up to 2 sites, on both patterns: PSNR (all, detail) and ΔE of the
/// demosaiced picture as it is, corrected, and without any shift.
fn realigned(gpa: Allocator, io: std.Io, files: []const [:0]const u8) !u8 {
    const patterns = [_]raw.SensorImage.Cfa{ xt.canon, .bayer("RGGB") };
    var mean: [patterns.len][3]Score = @splat(@splat(.{}));
    const share = 1 / @as(f64, @floatFromInt(files.len));
    for (files) |f| {
        var truth = try truthOf(gpa, io, f);
        defer truth.deinit(gpa);
        const w: f32 = @floatFromInt(truth.width);
        const h: f32 = @floatFromInt(truth.height);
        const model: kernels.chromatic.Model = .{
            .red = .{ .a = 2, .b = -0.5 },
            .blue = .{ .a = -1.5 },
            .cx = 0.5 * w,
            .cy = 0.5 * h,
            .inv_norm = 2 / @sqrt(w * w + h * h),
        };
        var bent = try Image.init(gpa, truth.width, truth.height);
        defer bent.deinit(gpa);
        for (0..truth.height) |y| for (bent.row(@intCast(y)), 0..) |*o, x| {
            const u = (@as(f32, @floatFromInt(x)) - model.cx) * model.inv_norm;
            const v = (@as(f32, @floatFromInt(y)) - model.cy) * model.inv_norm;
            var p: [4]f32 = truth.row(@intCast(y))[x];
            inline for (.{ model.red, model.blue }, .{ 0, 2 }) |s, c| {
                const d = s.at(u, v);
                p[c] = between(truth, c, @as(f32, @floatFromInt(x)) - d[0], @as(f32, @floatFromInt(y)) - d[1]);
            }
            o.* = p;
        };
        for (patterns, &mean) |cfa, *of_pattern| for (of_pattern, 0..) |*o, k| {
            var m = try mosaicOf(gpa, if (k == 2) truth else bent, cfa);
            defer m.deinit(gpa);
            if (k == 1) try kernels.chromatic.apply(gpa, io, &m, model, 0, 0);
            var rgb = if (cfa.isBayer()) try kernels.demosaic.rcd(gpa, io, m) else try xt.demosaic(gpa, io, m);
            defer rgb.deinit(gpa);
            const s = try score(gpa, io, truth, rgb);
            for (0..2) |j| {
                o.psnr[j] += s.psnr[j] * share;
                o.delta[j] += s.delta[j] * share;
            }
        };
    }
    for ([_][]const u8{ "xtrans", "bayer" }, mean) |n, s| for ([_][]const u8{ "shifted", "corrected", "no shift" }, s) |what, q| {
        std.debug.print("{s:<7} {s:<10} all {d:.2} dB dE {d:.2}   detail {d:.2} dB dE {d:.2}\n", .{ n, what, q.psnr[0], q.delta[0], q.psnr[1], q.delta[1] });
    };
    return 0;
}

/// Channel `c` of `image` at (`x`, `y`), by the cubic through its four neighbours each way.
fn between(image: Image, c: usize, x: f32, y: f32) f32 {
    const wx = cubic(x - @floor(x));
    const wy = cubic(y - @floor(y));
    var sum: f32 = 0;
    for (wy, 0..) |b, j| for (wx, 0..) |a, i| {
        const sx = std.math.clamp(@floor(x) + @as(f32, @floatFromInt(i)) - 1, 0, @as(f32, @floatFromInt(image.width - 1)));
        const sy = std.math.clamp(@floor(y) + @as(f32, @floatFromInt(j)) - 1, 0, @as(f32, @floatFromInt(image.height - 1)));
        const p: [4]f32 = image.row(@intFromFloat(sy))[@intFromFloat(sx)];
        sum += a * b * p[c];
    };
    return std.math.clamp(sum, 0, 1);
}

fn cubic(t: f32) [4]f32 {
    return .{ 0.5 * t * (t * (2 - t) - 1), 0.5 * (t * t * (3 * t - 5) + 2), 0.5 * t * (t * (4 - 3 * t) + 1), 0.5 * t * t * (t - 1) };
}

/// Two sensors' noise, about ISO 1600 and 12800 on APS-C, on both patterns: PSNR (all, detail) and
/// ΔE of the demosaiced picture, noisy and denoised.
fn quieted(gpa: Allocator, io: std.Io, files: []const [:0]const u8) !u8 {
    const denoise = kernels.denoise;
    const models = [_]denoise.Model{ .{ .a = 4e-4, .b = 1e-6 }, .{ .a = 3.2e-3, .b = 3e-5 } };
    const balance: kernels.Multipliers = .{ .rgb = .{ 1.9, 1, 1.6 } };
    const patterns = [_]raw.SensorImage.Cfa{ xt.canon, .bayer("RGGB") };
    var mean: [models.len][patterns.len][2]Score = @splat(@splat(@splat(.{})));
    const share = 1 / @as(f64, @floatFromInt(files.len));
    for (files) |f| {
        var truth = try truthOf(gpa, io, f);
        defer truth.deinit(gpa);
        for (models, &mean) |model, *of_model| for (patterns, of_model) |cfa, *of_pattern| {
            var m = try mosaicOf(gpa, truth, cfa);
            defer m.deinit(gpa);
            var prng: std.Random.DefaultPrng = .init(7);
            const r = prng.random();
            for (m.samples, 0..) |*v, i| {
                const k = balance.rgb[cfa.at(@intCast(i % m.width), @intCast(i / m.width))];
                v.* += k * model.sigma(v.* / k) * r.floatNorm(f32);
            }
            for (of_pattern, 0..) |*o, after| {
                if (after == 1) try denoise.apply(gpa, io, &m, 0, 0, model, balance, .{}, false);
                var rgb = if (cfa.isBayer()) try kernels.demosaic.rcd(gpa, io, m) else try xt.demosaic(gpa, io, m);
                defer rgb.deinit(gpa);
                const s = try score(gpa, io, truth, rgb);
                for (0..2) |k| {
                    o.psnr[k] += s.psnr[k] * share;
                    o.delta[k] += s.delta[k] * share;
                }
            }
        };
    }
    for (models, mean) |model, of_model| {
        std.debug.print("noise a {e:.1} b {e:.1}\n", .{ model.a, model.b });
        for ([_][]const u8{ "xtrans", "bayer" }, of_model) |n, s| std.debug.print("  {s}  all {d:.2} -> {d:.2} dB, dE {d:.2} -> {d:.2}   detail {d:.2} -> {d:.2} dB, dE {d:.2} -> {d:.2}\n", .{ n, s[0].psnr[0], s[1].psnr[0], s[0].delta[0], s[1].delta[0], s[0].psnr[1], s[1].psnr[1], s[0].delta[1], s[1].delta[1] });
    }
    return 0;
}

fn score(gpa: Allocator, io: std.Io, truth: Image, got: Image) !Score {
    const Row = struct { squares: [2]f64 = @splat(0), delta: [2]f64 = @splat(0), count: [2]f64 = @splat(0) };
    const rows = try gpa.alloc(Row, truth.height);
    defer gpa.free(rows);
    @memset(rows, .{});
    const Ctx = struct {
        truth: Image,
        got: Image,
        rows: []Row,

        fn encoded(p: core.Pixel) [4]f32 {
            return core.transfer.srgbEncode(core.simd.clamp(p, 0, 1));
        }

        fn run(c: *const @This(), begin: usize, end: usize) void {
            const to_xyz = core.color.Primaries.srgb.rgbToXyz().?;
            const white = core.color.xyzOf(core.color.illuminant.d65, 1);
            for (begin..end) |y| {
                // One row in five tells as much.
                if (y % 5 != 0 or y < margin or y + margin >= c.truth.height) continue;
                const t = c.truth.row(@intCast(y));
                for (margin..c.truth.width - margin) |x| {
                    const a = encoded(t[x]);
                    const b = encoded(c.got.row(@intCast(y))[x]);
                    const n0 = encoded(t[x + 1]);
                    const n1 = encoded(c.truth.row(@intCast(y + 1))[x]);
                    var step: f32 = 0;
                    var squares: f64 = 0;
                    for (0..3) |k| {
                        step = @max(step, @abs(n0[k] - a[k]), @abs(n1[k] - a[k]));
                        squares += (@as(f64, a[k]) - b[k]) * (@as(f64, a[k]) - b[k]);
                    }
                    const p: [4]f32 = core.simd.clamp(t[x], 0, 1);
                    const q: [4]f32 = core.simd.clamp(c.got.row(@intCast(y))[x], 0, 1);
                    const delta = core.color.deltaE2000(core.color.xyzToLab(to_xyz.apply(.{ p[0], p[1], p[2] }), white), core.color.xyzToLab(to_xyz.apply(.{ q[0], q[1], q[2] }), white));
                    const r = &c.rows[y];
                    for (0..2) |set| {
                        if (set == 1 and !(step > detail_step)) continue;
                        r.squares[set] += squares;
                        r.delta[set] += delta;
                        r.count[set] += 1;
                    }
                }
            }
        }
    };
    const ctx: Ctx = .{ .truth = truth, .got = got, .rows = rows };
    try core.parallel.forRange(io, truth.height, 8, &ctx, Ctx.run);
    var out: Score = .{};
    for (0..2) |set| {
        var t: [3]f64 = @splat(0);
        for (rows) |r| {
            t[0] += r.squares[set];
            t[1] += r.delta[set];
            t[2] += r.count[set];
        }
        out.psnr[set] = -10 * std.math.log10(@max(t[0] / (3 * t[2]), 1e-20));
        out.delta[set] = t[1] / t[2];
    }
    return out;
}
