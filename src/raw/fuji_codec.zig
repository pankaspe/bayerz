//! Fujifilm's compression, the sensor data of most RAFs since 2016: Bayer and X-Trans, lossless or
//! with loss. The picture is cut in strips 768 photosites wide, each compressed by itself. In a
//! strip, six rows at a time, the samples of each colour are gathered in lines (three of red, six of
//! green, three of blue) and told by their difference from a guess made on their neighbours, in
//! adaptive Rice codes. With loss the differences are counted in steps, larger or smaller by row.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Msb = @import("bit_reader.zig").Msb;
const Cfa = @import("SensorImage.zig").Cfa;

/// Why the sensor data could not be decoded.
pub const Error = error{ Unsupported, InvalidData, Canceled } || Allocator.Error;

/// Photosites across a strip.
pub const strip_width = 768;
/// Rows coded together.
pub const group = 6;
pub const header_size = 16;
/// Samples of one colour in a strip's row, at most (X-Trans: two photosites out of three are green,
/// the other colours have as many places, some only guessed).
const max_line = strip_width * 2 / 3;

/// What the header of the data says.
pub const Layout = struct {
    width: u32,
    height: u32,
    bits: u5,
    lossless: bool,
    xtrans: bool,

    pub fn parse(h: *const [header_size]u8, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!Layout {
        if (!isCompressed(h)) return unsupported(diag, "raf compression not known", std.mem.readInt(u16, h[0..2], .big));
        const lossless = h[2];
        const kind = h[3];
        const bits = h[4];
        const height = std.mem.readInt(u16, h[5..7], .big);
        const rounded = std.mem.readInt(u16, h[7..9], .big);
        const width = std.mem.readInt(u16, h[9..11], .big);
        const across = std.mem.readInt(u16, h[11..13], .big);
        const strips_ = h[13];
        const groups_ = std.mem.readInt(u16, h[14..16], .big);
        if (lossless > 1) return unsupported(diag, "raf compression not known", lossless);
        if (kind != 0 and kind != 16) return unsupported(diag, "raf colour filter pattern not known", kind);
        if (bits != 12 and bits != 14 and bits != 16) return unsupported(diag, "raf bit depth not known", bits);
        if (across != strip_width) return unsupported(diag, "raf with strips of another width", across);
        if (width == 0 or width % 24 != 0 or height == 0 or height % group != 0 or
            @as(u64, width) * height > limits.max_pixels) return invalid(diag, "raf size not possible", width);
        const l: Layout = .{ .width = width, .height = height, .bits = @intCast(bits), .lossless = lossless == 1, .xtrans = kind == 16 };
        if (rounded != l.strips() * strip_width or strips_ != l.strips() or groups_ != l.groups()) return invalid(diag, "raf header does not add up", rounded);
        return l;
    }

    pub fn strips(l: Layout) usize {
        return (l.width + strip_width - 1) / strip_width;
    }

    pub fn groups(l: Layout) usize {
        return l.height / group;
    }

    /// Bytes of a strip's steps, one per group of rows (with loss only).
    fn stepBytes(l: Layout) usize {
        return if (l.lossless) 0 else std.mem.alignForward(usize, l.groups(), 16);
    }
};

/// Whether sensor data that begins with `h` is compressed.
pub fn isCompressed(h: *const [header_size]u8) bool {
    return h[0] == 'I' and h[1] == 'S';
}

/// Decodes `data` (what follows the header) into `out`, the strips concurrently. `cfa` is the
/// pattern from the sensor's corner, X-Trans or Bayer as the layout says.
pub fn decode(gpa: Allocator, io: std.Io, layout: Layout, cfa: Cfa, data: []const u8, out: []u16, diag: ?*Diagnostic) Error!void {
    std.debug.assert(out.len == @as(usize, layout.width) * layout.height);
    if (if (layout.xtrans) !isXTrans(cfa) else !cfa.isBayer()) return invalid(diag, "raf colour filter pattern is not its compression's", null);
    const n = layout.strips();
    const sizes = std.mem.alignForward(usize, 4 * n, 16);
    const steps = layout.stepBytes();
    if (data.len < sizes + n * steps) return invalid(diag, "raf data ends in its tables", data.len);

    const strips = try gpa.alloc(Strip, n);
    defer gpa.free(strips);
    var at = sizes + n * steps;
    for (strips, 0..) |*s, i| {
        const size = std.mem.readInt(u32, data[4 * i ..][0..4], .big);
        // The last one may be told longer than the file.
        const left = data.len - at;
        if (size > left and i + 1 != n) return invalid(diag, "raf strip outside its data", i);
        s.* = .{ .index = i, .data = data[at..][0..@min(size, left)], .steps = data[sizes + i * steps ..][0..steps] };
        at += s.data.len;
    }
    const levels = try gpa.alloc(i8, n * levelCount(layout.bits));
    defer gpa.free(levels);
    var shared: Shared = .{ .layout = layout, .cfa = cfa, .strips = strips, .levels = levels, .out = out };
    try core.parallel.forRange(io, n, 1, &shared, Shared.run);
    if (shared.failed.load(.monotonic)) return invalid(diag, "corrupt raf data", null);
}

/// Whether `c` can be read as X-Trans: 6 × 6, and in every row the green, red and blue photosites at
/// places the compression keeps apart.
pub fn isXTrans(c: Cfa) bool {
    if (c.width != 6 or c.height != 6) return false;
    var counts: [3]u8 = @splat(0);
    for (c.colors[0..36]) |v| {
        if (v > 2) return false;
        counts[v] += 1;
    }
    return counts[0] == 8 and counts[1] == 20 and counts[2] == 8;
}

const Shared = struct {
    layout: Layout,
    cfa: Cfa,
    strips: []const Strip,
    levels: []i8,
    out: []u16,
    failed: std.atomic.Value(bool) = .init(false),

    fn run(s: *Shared, begin: usize, end: usize) void {
        const n = levelCount(s.layout.bits);
        for (s.strips[begin..end]) |strip| {
            const levels = s.levels[strip.index * n ..][0..n];
            const done = switch (s.layout.xtrans) {
                inline else => |xtrans| switch (s.layout.lossless) {
                    inline else => |lossless| Decoder(xtrans, lossless).strip(s.layout, s.cfa, strip, levels, s.out),
                },
            };
            done catch return s.failed.store(true, .monotonic);
        }
    }
};

const Strip = struct {
    index: usize,
    data: []const u8,
    steps: []const u8,
};

const Corrupt = error{Corrupt};

/// How often a difference that size came up in one context, to choose the length of the next code.
const Context = struct {
    sum: u32,
    count: u32 = 1,

    /// The bits of a code after its zeros: the least that brings `count` up to `sum`.
    inline fn length(c: Context) u5 {
        if (c.sum <= c.count) return 0;
        const n: u5 = @intCast(@clz(c.count) - @clz(c.sum));
        return @min(15, n + @intFromBool(c.count << n < c.sum));
    }

    inline fn add(c: *Context, size: u32) void {
        c.sum += size;
        if (c.count == 64) {
            c.sum >>= 1;
            c.count = 32;
        }
        c.count += 1;
    }
};

/// The contexts of one of the three pairs of rows, for the even or for the odd places.
const Contexts = struct {
    main: [41]Context,
    /// Where the neighbours are almost equal, with loss: finer steps.
    fine: [3][5]Context,
};

/// How differences are counted: in steps of `2 * half + 1`.
const Scale = struct {
    half: i32,
    /// Different values a difference may have, in steps.
    total: i32,
    /// Bits of a value written as it is.
    plain: u5,

    fn of(half: u8, top: i32) Scale {
        const h: i32 = half;
        const total = @divTrunc(top + 2 * h, 2 * h + 1) + 1;
        return .{ .half = h, .total = total, .plain = @intCast(32 - @clz(@as(u32, @intCast(total - 1)))) };
    }

    fn start(s: Scale) Context {
        return .{ .sum = @intCast(@max(2, (s.total + 0x20) >> 6)) };
    }
};

fn levelCount(bits: u5) usize {
    return (@as(usize, 2) << bits) - 1;
}

/// Gives each difference between neighbours, from -top to top, its level, from -4 to 4.
fn fillLevels(levels: []i8, half: u8) void {
    const top = levels.len / 2;
    const h: usize = half;
    // A bound past the top falls back on the one before.
    var bounds = [3]usize{ 3 * h + 0x12, 5 * h + 0x43, 7 * h + 0x114 };
    if (bounds[0] > top) bounds[0] = h + 1;
    for (bounds[1..], 0..) |*b, i| if (b.* > top) {
        b.* = bounds[i];
    };
    const from = [5]usize{ h + 1, bounds[0], bounds[1], bounds[2], top + 1 };
    @memset(levels[top - h .. top + h + 1], 0);
    for (0..4) |i| if (from[i] < from[i + 1]) {
        const level: i8 = @intCast(i + 1);
        @memset(levels[top + from[i] .. top + from[i + 1]], level);
        @memset(levels[top + 1 - from[i + 1] .. top + 1 - from[i]], -level);
    };
}

/// The lines of a strip: two from the group before, then the group's, per colour; each with a place
/// more at both ends.
const Line = enum(u8) { r0, r1, r2, r3, r4, g0, g1, g2, g3, g4, g5, g6, g7, b0, b1, b2, b3, b4 };
const line_count = @typeInfo(Line).@"enum".field_names.len;

/// Which even places of a line are only guessed (X-Trans has no photosite there).
const Guessed = enum { none, all, first, second };

const Half = struct { line: Line, guessed: Guessed = .none };

/// The pairs of lines, in the order they are coded: one of green with one of red or blue.
const xtrans_pairs = [group][2]Half{
    .{ .{ .line = .r2, .guessed = .all }, .{ .line = .g2 } },
    .{ .{ .line = .g3 }, .{ .line = .b2, .guessed = .all } },
    .{ .{ .line = .r3, .guessed = .first }, .{ .line = .g4, .guessed = .all } },
    .{ .{ .line = .g5 }, .{ .line = .b3, .guessed = .second } },
    .{ .{ .line = .r4, .guessed = .second }, .{ .line = .g6 } },
    .{ .{ .line = .g7, .guessed = .all }, .{ .line = .b4, .guessed = .first } },
};
const bayer_pairs = pairs: {
    var p = xtrans_pairs;
    for (&p) |*pair| for (pair) |*half| {
        half.guessed = .none;
    };
    break :pairs p;
};

fn Decoder(comptime xtrans: bool, comptime lossless: bool) type {
    return struct {
        const Self = @This();
        const width = if (xtrans) max_line else strip_width / 2;
        const pairs = if (xtrans) xtrans_pairs else bayer_pairs;
        const Samples = [width + 2]u16;

        reader: Msb,
        top: i32,
        /// Zeros before a value written as it is.
        zeros: u32,
        scale: Scale,
        fine: [3]Scale,
        levels: []const i8,
        lines: [line_count]Samples = @splat(@splat(0)),
        /// By the pair's place among three, then even places and odd.
        contexts: [3][2]Contexts,

        fn strip(l: Layout, cfa: Cfa, s: Strip, levels: []i8, out: []u16) Corrupt!void {
            const top = (@as(i32, 1) << l.bits) - 1;
            var d: Self = .{
                .reader = .init(s.data),
                .top = top,
                .zeros = 4 * @as(u32, l.bits),
                .scale = undefined,
                .fine = .{ .of(0, top), .of(1, top), .of(2, top) },
                .levels = levels,
                .contexts = undefined,
            };
            for (&d.contexts) |*pair| for (pair) |*c| for (&c.fine, d.fine) |*contexts, scale| {
                contexts.* = @splat(scale.start());
            };
            if (lossless) d.setStep(levels, 0);
            const left = s.index * strip_width;
            const across = @min(strip_width, l.width - left);
            for (0..l.groups()) |g| {
                if (!lossless and (g == 0 or s.steps[g] != d.scale.half)) d.setStep(levels, s.steps[g]);
                inline for (pairs, 0..) |pair, k| try d.codePair(pair, k % 3);
                if (d.reader.overrun()) return error.Corrupt;
                for (0..group) |y| d.write(cfa, y, out[(g * group + y) * l.width ..][left..][0..across]);
                inline for (.{ .{ Line.r0, Line.r3 }, .{ .r1, .r4 }, .{ .g0, .g6 }, .{ .g1, .g7 }, .{ .b0, .b3 }, .{ .b1, .b4 } }) |m| {
                    d.line(m[0]).* = d.line(m[1]).*;
                }
            }
        }

        inline fn line(d: *Self, l: Line) *Samples {
            return &d.lines[@backingInt(l)];
        }

        fn setStep(d: *Self, levels: []i8, half: u8) void {
            fillLevels(levels, half);
            d.scale = .of(half, d.top);
            for (&d.contexts) |*pair| for (pair) |*c| {
                c.main = @splat(d.scale.start());
            };
        }

        /// Row `y` of the group, from the lines of its colours.
        fn write(d: *Self, cfa: Cfa, y: usize, out: []u16) void {
            const of = [3]*const Samples{
                &d.lines[@backingInt(Line.r2) + y / 2],
                &d.lines[@backingInt(Line.g2) + y],
                &d.lines[@backingInt(Line.b2) + y / 2],
            };
            const period = if (xtrans) 6 else 2;
            const step = if (xtrans) 4 else 1;
            const places = if (xtrans) [6]usize{ 0, 1, 1, 2, 3, 3 } else [2]usize{ 0, 0 };
            for (places, 0..) |place, x| {
                const from = of[cfa.at(@intCast(x), @intCast(y))];
                var at = 1 + place;
                var o = x;
                while (o < out.len) : (o += period) {
                    out[o] = from[at];
                    at += step;
                }
            }
        }

        /// Decodes two lines together: the even places run five ahead of the odd ones, that are
        /// guessed also from the places after them.
        fn codePair(d: *Self, comptime pair: [2]Half, comptime k: usize) Corrupt!void {
            var r = d.reader;
            defer d.reader = r;
            inline for (pair) |half| {
                const now = d.line(half.line);
                const up = &d.lines[@backingInt(half.line) - 1];
                now[0] = up[1];
                now[width + 1] = up[width];
            }
            var even: usize = 0;
            var odd: usize = 1;
            while (odd < width) {
                if (even < width) {
                    inline for (pair) |half| try d.evenPlace(&r, half, k, even);
                    even += 2;
                }
                if (even > 8) {
                    inline for (pair) |half| try d.oddPlace(&r, half.line, k, odd);
                    odd += 2;
                }
            }
        }

        inline fn evenPlace(d: *Self, r: *Msb, comptime half: Half, comptime k: usize, x: usize) Corrupt!void {
            const n = @backingInt(half.line);
            const up = &d.lines[n - 1];
            const b: i32 = up[x + 1];
            const c: i32 = up[x];
            const e: i32 = up[x + 2];
            const f: i32 = d.lines[n - 2][x + 1];
            const cb: i32 = @intCast(@abs(c - b));
            const fb: i32 = @intCast(@abs(f - b));
            const eb: i32 = @intCast(@abs(e - b));
            // The neighbour that differs the most is left out.
            const sum = if (cb > fb and cb > eb) f + e else if (eb > cb and eb > fb) f + c else e + c;
            const guess = (sum + 2 * b) >> 2;
            const o = &d.lines[n][x + 1];
            if (switch (half.guessed) {
                .none => false,
                .all => true,
                .first => x % 4 == 0,
                .second => x % 4 == 2,
            }) {
                o.* = @intCast(guess);
            } else o.* = try d.sample(r, &d.contexts[k][0], guess, b - f, c - b, fb + cb);
        }

        inline fn oddPlace(d: *Self, r: *Msb, comptime l: Line, comptime k: usize, x: usize) Corrupt!void {
            const n = @backingInt(l);
            const up = &d.lines[n - 1];
            const now = &d.lines[n];
            const a: i32 = now[x];
            const g: i32 = now[x + 2];
            const b: i32 = up[x + 1];
            const c: i32 = up[x];
            const e: i32 = up[x + 2];
            // Above it a peak or a hollow: likely here too.
            const guess = if ((b > c and b > e) or (b < c and b < e)) (g + a + 2 * b) >> 2 else (a + g) >> 1;
            now[x + 1] = try d.sample(r, &d.contexts[k][1], guess, b - c, c - a, @intCast(@abs(b - c) + @abs(c - a)));
        }

        /// The next sample, guessed as `guess`, in the context of the slopes `p` and `q` around it;
        /// `spread` is how much they are together.
        inline fn sample(d: *Self, r: *Msb, contexts: *Contexts, guess: i32, p: i32, q: i32, spread: i32) Corrupt!u16 {
            if (!lossless) {
                // The finest step that suits such a slope, unless the row's is finer still.
                inline for (0..3) |i| if (d.scale.half > i and spread <= 5 + i) {
                    const context = 3 * nearLevel(p, i) + nearLevel(q, i);
                    return d.coded(r, &contexts.fine[i][@abs(context)], d.fine[i], context < 0, guess);
                };
            }
            const middle: usize = @intCast(d.top);
            const context = 9 * @as(i32, d.levels[@intCast(@as(isize, @intCast(middle)) + p)]) + d.levels[@intCast(@as(isize, @intCast(middle)) + q)];
            return d.coded(r, &contexts.main[@abs(context)], d.scale, context < 0, guess);
        }

        /// The level of a slope as small as these always are.
        inline fn nearLevel(v: i32, half: i32) i32 {
            return if (v > half) 1 else if (v < -half) -1 else 0;
        }

        inline fn coded(d: *Self, r: *Msb, context: *Context, scale: Scale, mirrored: bool, guess: i32) Corrupt!u16 {
            var zeros: u32 = 0;
            while (true) {
                const next = r.peek(32);
                if (next != 0) {
                    const n = @clz(next);
                    r.skip(@intCast(n + 1));
                    zeros += n;
                    break;
                }
                r.skip(32);
                zeros += 32;
                if (zeros > 128) return error.Corrupt;
            }
            const length = context.length();
            const code: u32 = if (zeros + scale.plain + 1 < d.zeros) (zeros << length) + r.read(length) else r.read(scale.plain) + 1;
            if (code >= scale.total) return error.Corrupt;
            // 0, -1, 1, -2, 2...
            const half: i32 = @intCast(code >> 1);
            const difference = if (code & 1 != 0) -1 - half else half;
            context.add(@abs(difference));
            const step = 2 * scale.half + 1;
            var v = if (mirrored) guess - difference * step else guess + difference * step;
            // Past an end it comes back in from the other.
            if (v < -scale.half) v += scale.total * step else if (v > scale.half + d.top) v -= scale.total * step;
            return @intCast(std.math.clamp(v, 0, d.top));
        }
    };
}

fn invalid(diag: ?*Diagnostic, reason: []const u8, value: ?u64) error{InvalidData} {
    Diagnostic.set(diag, .{ .reason = reason, .value = value });
    return error.InvalidData;
}

fn unsupported(diag: ?*Diagnostic, reason: []const u8, value: ?u64) error{Unsupported} {
    Diagnostic.set(diag, .{ .reason = reason, .value = value });
    return error.Unsupported;
}

test {
    _ = @import("tests/fuji_codec_test.zig");
}
