//! The tones of a developed picture (encoded RGB, as written): a histogram of each channel and
//! of lightness, the pixels clipped to white or black, and lightness statistics.

const std = @import("std");
const core = @import("bz_core");
const codec = @import("bz_codec");
const lab = @import("lab.zig");
const Allocator = std.mem.Allocator;
const Raster = codec.Raster;

pub const bins = 256;
/// A channel at or over this is near white, at or under `near_black` near black: 98 % and 2 % of
/// the scale. AgX approaches white without reaching it, so the very top value alone would
/// miss highlights that are white to the eye.
pub const near_white: u16 = 64224;
pub const near_black: u16 = 1311;
/// Finer bins of L* for its percentiles: 0.1 apart.
const fine_bins = 1001;

pub const Tones = struct {
    pixels: u64 = 0,
    /// Per channel R, G, B: pixels by encoded value (bin = value × 255, rounded down), and
    /// pixels by L* (bin = L* × 2.55, rounded).
    red: [bins]u64 = @splat(0),
    green: [bins]u64 = @splat(0),
    blue: [bins]u64 = @splat(0),
    lightness: [bins]u64 = @splat(0),
    /// Pixels with a channel near white (`near_white`), per channel and any; and with all three.
    highlights: [3]u64 = @splat(0),
    highlights_any: u64 = 0,
    white: u64 = 0,
    /// Likewise near black.
    shadows: [3]u64 = @splat(0),
    shadows_any: u64 = 0,
    black: u64 = 0,
    /// L*, 0 to 100.
    mean: f64 = 0,
    median: f64 = 0,
    p1: f64 = 0,
    p99: f64 = 0,

    pub fn share(t: Tones, count: u64) f64 {
        if (t.pixels == 0) return 0;
        return @as(f64, @floatFromInt(count)) / @as(f64, @floatFromInt(t.pixels));
    }
};

pub const Error = error{ InvalidRaster, OutOfMemory, Canceled };

/// The tones of `r`, which must be RGB.
pub fn measure(gpa: Allocator, io: std.Io, r: Raster) Error!Tones {
    try r.validate();
    if (r.channels != .rgb) return error.InvalidRaster;
    var conv = try lab.Converter.init(gpa);
    defer conv.deinit(gpa);
    const n = @as(usize, r.width) * r.height;
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), n, 1 << 16);
    const parts = try gpa.alloc(Part, std.math.divCeil(usize, n, grain) catch unreachable);
    defer gpa.free(parts);
    for (parts) |*p| p.* = .{};
    const ctx: Ctx = .{ .r = r, .conv = &conv, .grain = grain, .parts = parts };
    try core.parallel.forRange(io, n, grain, &ctx, Ctx.run);

    var t: Tones = .{ .pixels = n };
    var fine: [fine_bins]u64 = @splat(0);
    var sum: f64 = 0;
    for (parts) |p| {
        inline for (.{ "red", "green", "blue", "lightness", "highlights", "shadows" }) |f| {
            for (&@field(t, f), @field(p.tones, f)) |*a, b| a.* += b;
        }
        t.highlights_any += p.tones.highlights_any;
        t.white += p.tones.white;
        t.shadows_any += p.tones.shadows_any;
        t.black += p.tones.black;
        for (&fine, p.fine) |*a, b| a.* += b;
        sum += p.sum;
    }
    t.mean = sum / @as(f64, @floatFromInt(n));
    t.median = percentile(&fine, n, 0.5);
    t.p1 = percentile(&fine, n, 0.01);
    t.p99 = percentile(&fine, n, 0.99);
    return t;
}

/// The L* below which a share `q` of the pixels lie (to 0.1).
fn percentile(fine: *const [fine_bins]u64, n: usize, q: f64) f64 {
    const want: u64 = @intFromFloat(@ceil(q * @as(f64, @floatFromInt(n))));
    var seen: u64 = 0;
    for (fine, 0..) |c, i| {
        seen += c;
        if (seen >= @max(want, 1)) return @as(f64, @floatFromInt(i)) / 10;
    }
    return 100;
}

const Part = struct {
    tones: Tones = .{},
    fine: [fine_bins]u64 = @splat(0),
    sum: f64 = 0,
};

const Ctx = struct {
    r: Raster,
    conv: *const lab.Converter,
    grain: usize,
    parts: []Part,

    fn run(c: *const Ctx, begin: usize, end: usize) void {
        const p = &c.parts[begin / c.grain];
        for (begin..end) |i| {
            const s = lab.sample16(c.r, i);
            p.tones.red[s[0] >> 8] += 1;
            p.tones.green[s[1] >> 8] += 1;
            p.tones.blue[s[2] >> 8] += 1;
            var top: u8 = 0;
            var bottom: u8 = 0;
            inline for (0..3) |k| {
                const hi = s[k] >= near_white;
                const lo = s[k] <= near_black;
                p.tones.highlights[k] += @intFromBool(hi);
                p.tones.shadows[k] += @intFromBool(lo);
                top += @intFromBool(hi);
                bottom += @intFromBool(lo);
            }
            p.tones.highlights_any += @intFromBool(top != 0);
            p.tones.white += @intFromBool(top == 3);
            p.tones.shadows_any += @intFromBool(bottom != 0);
            p.tones.black += @intFromBool(bottom == 3);
            const l = std.math.clamp(c.conv.of(c.r, i).l, 0, 100);
            p.tones.lightness[@intFromFloat(@round(l * 2.55))] += 1;
            p.fine[@intFromFloat(@round(l * 10))] += 1;
            p.sum += l;
        }
    }
};
