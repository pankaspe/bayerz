//! How two developed pictures of one size differ: the CIEDE2000 difference of every pixel, the
//! pixels over a threshold and where they lie, and a picture of it all.

const std = @import("std");
const core = @import("bz_core");
const codec = @import("bz_codec");
const lab = @import("lab.zig");
const Allocator = std.mem.Allocator;
const Raster = codec.Raster;
const Rect = core.Rect;

pub const Options = struct {
    /// A pixel differs when its ΔE 2000 is over this.
    threshold: f32 = 2,
    /// Pixels not compared (in the pictures' coordinates).
    ignore: []const Rect = &.{},
};

/// Bins of the ΔE distribution, 0.01 wide; the last holds 100 and over.
const de_bins = 10001;

pub const Report = struct {
    /// Pixels compared (those not ignored).
    pixels: u64 = 0,
    mean: f64 = 0,
    median: f64 = 0,
    p95: f64 = 0,
    max: f64 = 0,
    /// Mean L* of the second picture minus the first's: positive when it is brighter.
    lightness: f64 = 0,
    /// Pixels whose ΔE is over the threshold.
    over: u64 = 0,
    /// The smallest rectangle holding them (empty when none).
    bounds: Rect = .{},

    pub fn share(r: Report) f64 {
        if (r.pixels == 0) return 0;
        return @as(f64, @floatFromInt(r.over)) / @as(f64, @floatFromInt(r.pixels));
    }
};

pub const Error = error{
    /// Not RGB, or not the same size.
    InvalidRaster,
    OutOfMemory,
    Canceled,
};

/// Compares `a` and `b`. When `heat` is given (8-bit RGB, `a`'s size, `width × height × 3`
/// samples) it receives a picture of the difference: the second picture in dim grey where the
/// two agree, and from yellow to red where they differ, the more the redder.
pub fn compare(gpa: Allocator, io: std.Io, a: Raster, b: Raster, options: Options, heat: ?[]u8) Error!Report {
    try a.validate();
    try b.validate();
    if (a.channels != .rgb or b.channels != .rgb or a.width != b.width or a.height != b.height) return error.InvalidRaster;
    const n = @as(usize, a.width) * a.height;
    if (heat) |h| if (h.len != n * 3) return error.InvalidRaster;
    var conv = try lab.Converter.init(gpa);
    defer conv.deinit(gpa);
    // Bands of whole rows, so each part knows the rows it saw.
    const rows_per = core.parallel.suggestGrain(core.parallel.cpuCount(), a.height, @max(1, (1 << 16) / a.width));
    const parts = try gpa.alloc(Part, std.math.divCeil(usize, a.height, rows_per) catch unreachable);
    defer gpa.free(parts);
    for (parts) |*p| p.* = .{};
    const ctx: Ctx = .{ .a = a, .b = b, .conv = &conv, .options = options, .rows_per = rows_per, .parts = parts, .heat = heat };
    try core.parallel.forRange(io, a.height, rows_per, &ctx, Ctx.run);

    var r: Report = .{};
    var hist: [de_bins]u64 = @splat(0);
    var sum: f64 = 0;
    var dl: f64 = 0;
    var x0: u32 = std.math.maxInt(u32);
    var y0: u32 = std.math.maxInt(u32);
    var x1: u32 = 0;
    var y1: u32 = 0;
    for (parts) |p| {
        r.pixels += p.pixels;
        r.over += p.over;
        r.max = @max(r.max, p.max);
        sum += p.sum;
        dl += p.dl;
        for (&hist, p.hist) |*h, c| h.* += c;
        if (p.over != 0) {
            x0 = @min(x0, p.x0);
            y0 = @min(y0, p.y0);
            x1 = @max(x1, p.x1);
            y1 = @max(y1, p.y1);
        }
    }
    if (r.pixels != 0) {
        const count: f64 = @floatFromInt(r.pixels);
        r.mean = sum / count;
        r.lightness = dl / count;
        r.median = percentile(&hist, r.pixels, 0.5, r.max);
        r.p95 = percentile(&hist, r.pixels, 0.95, r.max);
    }
    if (r.over != 0) r.bounds = .{ .x = x0, .y = y0, .width = x1 - x0 + 1, .height = y1 - y0 + 1 };
    return r;
}

/// The ΔE below which a share `q` of the pixels lie, to 0.01 (never over the largest seen).
fn percentile(hist: *const [de_bins]u64, n: u64, q: f64, max: f64) f64 {
    const want: u64 = @max(1, @as(u64, @intFromFloat(@ceil(q * @as(f64, @floatFromInt(n))))));
    var seen: u64 = 0;
    for (hist, 0..) |c, i| {
        seen += c;
        if (seen >= want) return @min(max, @as(f64, @floatFromInt(i)) / 100);
    }
    return max;
}

const Part = struct {
    pixels: u64 = 0,
    over: u64 = 0,
    sum: f64 = 0,
    dl: f64 = 0,
    max: f64 = 0,
    hist: [de_bins]u64 = @splat(0),
    x0: u32 = std.math.maxInt(u32),
    y0: u32 = std.math.maxInt(u32),
    x1: u32 = 0,
    y1: u32 = 0,
};

const Ctx = struct {
    a: Raster,
    b: Raster,
    conv: *const lab.Converter,
    options: Options,
    rows_per: usize,
    parts: []Part,
    heat: ?[]u8,

    fn run(c: *const Ctx, begin: usize, end: usize) void {
        const p = &c.parts[begin / c.rows_per];
        const threshold: f64 = c.options.threshold;
        for (begin..end) |row| {
            const y: u32 = @intCast(row);
            for (0..c.a.width) |col| {
                const x: u32 = @intCast(col);
                const i = row * c.a.width + col;
                const lb = c.conv.of(c.b, i);
                if (ignored(c.options.ignore, x, y)) {
                    if (c.heat) |h| paint(h[i * 3 ..][0..3], lb.l, null);
                    continue;
                }
                const la = c.conv.of(c.a, i);
                const de = core.color.deltaE2000(la, lb);
                p.pixels += 1;
                p.sum += de;
                p.dl += lb.l - la.l;
                p.max = @max(p.max, de);
                p.hist[@min(de_bins - 1, @as(usize, @intFromFloat(de * 100)))] += 1;
                const differs = de > threshold;
                if (differs) {
                    p.over += 1;
                    p.x0 = @min(p.x0, x);
                    p.y0 = @min(p.y0, y);
                    p.x1 = @max(p.x1, x);
                    p.y1 = @max(p.y1, y);
                }
                if (c.heat) |h| paint(h[i * 3 ..][0..3], lb.l, if (differs) (de - threshold) / (3 * @max(threshold, 0.5)) else null);
            }
        }
    }
};

fn ignored(rects: []const Rect, x: u32, y: u32) bool {
    for (rects) |r| {
        if (x >= r.x and y >= r.y and x < r.right() and y < r.bottom()) return true;
    }
    return false;
}

/// A pixel of the difference picture: grey from `l` (dimmed) when `amount` is null, else from
/// yellow (0) to red (1 and over), shaded by `l` so the picture stays readable.
fn paint(out: *[3]u8, l: f64, amount: ?f64) void {
    if (amount) |t| {
        const k = std.math.clamp(t, 0, 1);
        const shade = 0.45 + 0.55 * std.math.clamp(l, 0, 100) / 100;
        out.* = .{ @intFromFloat(@round(255 * shade)), @intFromFloat(@round(210 * (1 - k) * shade)), 0 };
    } else {
        const g: u8 = @intFromFloat(@round(std.math.clamp(l, 0, 100) * 0.9));
        out.* = .{ g, g, g };
    }
}
