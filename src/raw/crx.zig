//! Canon's CRX compression, the sensor data of a CR3. The photosites of each colour make a plane;
//! the planes are cut in tiles side by side, and each tile is compressed by itself: as its samples
//! (lossless), or as the subbands of a 5/3 wavelet, coarsened by a step (C-RAW). Samples and
//! coefficients are coded alike, line after line: differences from a prediction in adaptive Rice
//! codes, and lengths of runs where the neighbours are all equal.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Msb = @import("bit_reader.zig").Msb;
const Cfa = @import("SensorImage.zig").Cfa;

/// Why the sensor data could not be decoded.
pub const Error = error{ Unsupported, InvalidData, Canceled } || Allocator.Error;

const planes = 4;
const max_levels = 3;
const max_bands = 3 * max_levels + 1;
/// Narrower or lower tiles are not made; it also keeps every subband wider than a sample.
const min_tile = 22;

/// How the data is laid out, from the box that describes it (`CMP1`).
pub const Layout = struct {
    /// Steps by the place in the picture (2), or by the line of a subband (1).
    version: u2,
    /// Of the sensor.
    width: u32,
    height: u32,
    /// Of a tile; the last one is what is left.
    tile_width: u32,
    bits: u4,
    cfa: Cfa,
    /// Times the wavelet was applied; 0 is lossless.
    levels: u2,
    /// Size of the directory that starts the data.
    directory: u32,

    /// Reads the box's content.
    pub fn parse(box: []const u8, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!Layout {
        if (box.len < 32) return invalid(diag, "crx header too short", box.len);
        const version = std.mem.readInt(u16, box[4..6], .big);
        if (version != 0x100 and version != 0x200) return unsupported(diag, "crx version not known", version);
        const width = std.mem.readInt(u32, box[8..12], .big);
        const height = std.mem.readInt(u32, box[12..16], .big);
        const tile_width = std.mem.readInt(u32, box[16..20], .big);
        const tile_height = std.mem.readInt(u32, box[20..24], .big);
        if (width > limits.max_dimension or height > limits.max_dimension or @as(u64, width) * height > limits.max_pixels) return invalid(diag, "sensor size out of limits", width);
        if ((width | height | tile_width) & 1 != 0) return invalid(diag, "crx with an odd size", width);
        if (height / 2 < min_tile or tile_width / 2 < min_tile or tile_width > width) return invalid(diag, "crx tile size out of limits", tile_width);
        const left = width % tile_width;
        if (left != 0 and left / 2 < min_tile) return invalid(diag, "crx tile size out of limits", left);
        if (tile_height < height) return unsupported(diag, "crx with tiles one above another", tile_height);
        if (box[25] >> 4 != planes) return unsupported(diag, "crx without four planes", box[25] >> 4);
        // Another colour space (raw bursts), signed samples.
        if (box[26] >> 4 != 0) return unsupported(diag, "crx of a kind not read yet", box[26] >> 4);
        const bits = box[24];
        if (bits < 9 or bits > 14) return unsupported(diag, "crx bit depth not known", bits);
        const levels = box[26] & 0xF;
        if (levels > max_levels) return invalid(diag, "crx with too many wavelet levels", levels);
        return .{
            .version = @intCast(version >> 8),
            .width = width,
            .height = height,
            .tile_width = tile_width,
            .bits = @intCast(bits),
            .cfa = switch (box[25] & 0xF) {
                0 => .bayer("RGGB"),
                1 => .bayer("GRBG"),
                2 => .bayer("GBRG"),
                3 => .bayer("BGGR"),
                else => |v| return unsupported(diag, "crx colour filter pattern not known", v),
            },
            .levels = @intCast(levels),
            .directory = std.mem.readInt(u32, box[28..32], .big),
        };
    }

    fn tiles(l: Layout) usize {
        return std.math.divCeil(usize, l.width, l.tile_width) catch unreachable;
    }

    /// Where a plane's first sample is in its square of four photosites. The planes are red, green
    /// on red rows, green on blue rows, blue.
    fn site(l: Layout, plane: usize) [2]usize {
        const red: [2]usize = for (0..4) |k| {
            if (l.cfa.at(@intCast(k % 2), @intCast(k / 2)) == 0) break .{ k % 2, k / 2 };
        } else unreachable;
        return .{ red[0] ^ (plane & 1), red[1] ^ (plane >> 1) };
    }
};

/// Decodes `data`, all of a picture's, into `out` (the sensor's size), the planes of each tile
/// concurrently.
pub fn decode(gpa: Allocator, io: std.Io, layout: Layout, data: []const u8, out: []u16, diag: ?*Diagnostic) Error!void {
    std.debug.assert(out.len == @as(usize, layout.width) * layout.height);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const jobs = try open(arena.allocator(), layout, data, diag);
    var shared: Shared = .{ .layout = layout, .jobs = jobs, .out = out };
    try core.parallel.forRange(io, jobs.len, 1, &shared, Shared.run);
    if (shared.failed.load(.monotonic)) return invalid(diag, "corrupt crx data", null);
}

const Shared = struct {
    layout: Layout,
    jobs: []Plane,
    out: []u16,
    failed: std.atomic.Value(bool) = .init(false),

    fn run(s: *Shared, begin: usize, end: usize) void {
        for (s.jobs[begin..end]) |*p| p.decode(s.layout, s.out) catch s.failed.store(true, .monotonic);
    }
};

/// One plane of one tile, ready to decode.
const Plane = struct {
    /// Red, green, green, blue.
    index: usize,
    /// First column in the plane.
    left: usize,
    height: usize,
    bands: []Band,
    /// From the smallest; none when lossless.
    waves: []Wave,

    fn decode(p: *Plane, l: Layout, out: []u16) Corrupt!void {
        const at = l.site(p.index);
        const middle = @as(i32, 1) << (l.bits - 1);
        const top = (@as(i32, 1) << l.bits) - 1;
        for (0..p.height) |y| {
            const line = if (p.waves.len == 0) try p.bands[0].next() else try p.waves[p.waves.len - 1].next();
            const row = out[(2 * y + at[1]) * l.width ..][0..l.width][2 * p.left ..][0 .. 2 * line.len];
            for (line, 0..) |v, x| row[2 * x + at[0]] = @intCast(std.math.clamp(v +% middle, 0, top));
        }
    }
};

const Corrupt = error{Corrupt};

/// Whether a tile has another at its sides: its subbands then hold what the samples at the border
/// need from there.
const Sides = struct { left: bool, right: bool };

/// How many low and high coefficients `n` samples come from.
fn split(n: usize, sides: Sides) [2]usize {
    const left = @intFromBool(sides.left);
    const right = @intFromBool(sides.right);
    return .{ (n + 1) / 2 + (right & ~n & 1), n / 2 + right + left };
}

/// Reads the directory at the start of `data` and prepares every plane of every tile.
fn open(arena: Allocator, l: Layout, data: []const u8, diag: ?*Diagnostic) Error![]Plane {
    const damaged = "crx directory damaged";
    if (l.directory > data.len) return invalid(diag, "crx directory outside the data", l.directory);
    var d: Directory = .{ .rest = data[0..l.directory] };
    const body = data[l.directory..];
    const tiles = l.tiles();
    // A tile takes 12 bytes, a plane 12 and its subbands 12 each: the count is the file's before
    // it is an allocation.
    if (tiles * (12 + planes * 24) > l.directory) return invalid(diag, damaged, l.directory);
    const out = try arena.alloc(Plane, tiles * planes);
    const band_count = 3 * @as(usize, l.levels) + 1;
    var tile_at: usize = 0;
    for (0..tiles) |t| {
        const left = t * (l.tile_width / 2);
        const width = @min(l.tile_width / 2, l.width / 2 - left);
        const height = l.height / 2;
        const sides: Sides = .{ .left = t != 0, .right = t + 1 != tiles };
        const h = d.next(0xFF01) orelse return invalid(diag, damaged, null);
        if (h.number() != t) return invalid(diag, damaged, h.number());
        const tile = part(body, &tile_at, h.size) orelse return invalid(diag, "crx tile outside the data", h.size);
        var at: usize = 0;
        var steps: [max_levels]Steps = undefined;
        const by_place = h.rest.len == 12;
        if (by_place) {
            if (l.version != 2 or l.levels == 0) return unsupported(diag, "crx steps in an unknown place", l.version);
            const n = std.mem.readInt(u32, h.rest[4..8], .big);
            const table = part(tile, &at, n) orelse return invalid(diag, "crx steps outside the data", n);
            at += std.mem.readInt(u16, h.rest[8..10], .big);
            try readSteps(arena, table, width, height, steps[0..l.levels], diag);
        }

        for (0..planes) |p| {
            const ph = d.next(0xFF02) orelse return invalid(diag, damaged, null);
            if (ph.rest.len != 4 or ph.rest[0] >> 4 != p) return invalid(diag, damaged, p);
            const plane = part(tile, &at, ph.size) orelse return invalid(diag, "crx plane outside the data", ph.size);
            // The samples (or the smallest picture) as differences; else as they are.
            const predicted = ph.rest[0] & 8 != 0;
            if (ph.rest[0] & 6 != 0) return unsupported(diag, "crx with rounded samples", ph.rest[0]);
            const bands = try arena.alloc(Band, band_count);
            const waves = try arena.alloc(Wave, l.levels);
            var from: usize = 0;
            // The subbands' sizes, from the largest.
            var sizes: [max_bands][2]usize = undefined;
            var w: usize = width;
            var hgt: usize = height;
            for (0..l.levels) |k| {
                const deepest = k + 1 == l.levels;
                const level = l.levels - 1 - k;
                const x = split(w, sides);
                const y = split(hgt, .{ .left = false, .right = false });
                // The next level makes one more low column when that costs no coefficient.
                const low = if (sides.right and !deepest) x[0] | 1 else x[0];
                sizes[3 * level + 1] = .{ x[1], y[0] };
                sizes[3 * level + 2] = .{ low, y[1] };
                sizes[3 * level + 3] = .{ x[1], y[1] };
                waves[level] = try .init(arena, w, hgt, sides, bands, if (level == 0) null else &waves[level - 1], level);
                w = low;
                hgt = y[0];
            }
            sizes[0] = .{ w, hgt };

            for (bands, 0..) |*b, k| {
                const bh = d.next(0xFF03) orelse return invalid(diag, damaged, null);
                if (bh.rest[0] >> 4 != k) return invalid(diag, damaged, k);
                const coded = part(plane, &from, bh.size) orelse return invalid(diag, "crx subband outside the data", bh.size);
                var step: Step = .one;
                var unused: usize = undefined;
                if (bh.rest.len == 4) {
                    const v = std.mem.readInt(u32, bh.rest[0..4], .big);
                    unused = v & 0x7FFFF;
                    if (by_place) return unsupported(diag, "crx with two kinds of steps", k);
                    if (l.levels != 0) step = .{ .line = .{ .q = @intCast(v >> 19 & 0xFF), .moves = v >> 27 & 1 != 0 } };
                } else {
                    if (!by_place) return unsupported(diag, "crx subband without steps", k);
                    unused = std.mem.readInt(u16, bh.rest[8..10], .big);
                    const level = if (k == 0) 0 else (k - 1) / 3;
                    step = .{
                        .place = .{
                            .steps = steps[level],
                            .scale = std.mem.readInt(u16, bh.rest[2..4], .big),
                            .base = std.mem.readInt(u32, bh.rest[4..8], .big),
                            .shift = @intCast(level + max_levels - l.levels),
                            // High columns begin one before the tile.
                            .left = @intFromBool(sides.left and k != 0 and (k - 1) % 3 != 1),
                        },
                    };
                }
                if (unused > coded.len) return invalid(diag, damaged, unused);
                b.* = try .init(arena, coded[0 .. coded.len - unused], sizes[k][0], step, predicted and k == 0);
            }
            out[t * planes + p] = .{ .index = p, .left = left, .height = height, .bands = bands, .waves = waves };
        }
    }
    return out;
}

/// The next `n` bytes of `bytes`, from `at`, moved past them; null when there are fewer.
fn part(bytes: []const u8, at: *usize, n: usize) ?[]const u8 {
    if (at.* > bytes.len or n > bytes.len - at.*) return null;
    defer at.* += n;
    return bytes[at.*..][0..n];
}

/// The marks and sizes that start the data.
const Directory = struct {
    rest: []const u8,

    const Entry = struct {
        /// Of what it stands for.
        size: u32,
        /// After the size: 4 bytes, or 12.
        rest: []const u8,

        fn number(e: Entry) u16 {
            return std.mem.readInt(u16, e.rest[0..2], .big);
        }
    };

    /// The next entry, when its mark is `mark` or the one 0x10 above (the later writers').
    fn next(d: *Directory, mark: u16) ?Entry {
        if (d.rest.len < 12) return null;
        const m = std.mem.readInt(u16, d.rest[0..2], .big);
        const n = std.mem.readInt(u16, d.rest[2..4], .big);
        if ((m != mark and m != mark + 0x10) or (n != 8 and n != 16) or d.rest.len < @as(usize, n) + 4) return null;
        defer d.rest = d.rest[n + 4 ..];
        return .{ .size = std.mem.readInt(u32, d.rest[4..8], .big), .rest = d.rest[8 .. n + 4] };
    }
};

// --- Codes ---------------------------------------------------------------------------------

/// The next code: zeros counted, then `k` bits below them; `escape` zeros or more announce `wide`
/// plain bits instead.
inline fn code(r: *Msb, k: u5, comptime escape: u32, comptime wide: u6) u32 {
    _ = r.peek(32);
    const zeros: u32 = @clz(r.cache);
    const n = zeros + 1 + @as(u32, k);
    if (zeros < escape and n <= r.fill) {
        const below = r.cache << @intCast(zeros) << 1 >> 1 >> @intCast(@as(u6, 63) - k);
        r.skip(@intCast(n));
        return zeros << k | @as(u32, @intCast(below));
    }
    return rare(r, k, escape, wide);
}

noinline fn rare(r: *Msb, k: u5, escape: u32, wide: u6) u32 {
    var zeros: u32 = 0;
    // Past the end the reader gives zeros without end.
    while (r.read(1) == 0) {
        zeros += 1;
        if (zeros > 1 << 16 or r.overrun()) return 0;
    }
    if (zeros >= escape) return r.read(wide);
    return zeros << k | r.read(k);
}

inline fn signed(v: u32) i32 {
    return @as(i32, @bitCast(v >> 1)) ^ -@as(i32, @intCast(v & 1));
}

/// How many bits the next code has below its zeros, given the last one's `k` and value.
inline fn adapted(k: u5, v: u32) u5 {
    const less = @intFromBool(v < @as(u32, 1) << k >> 1);
    const q = v >> k;
    return @intCast(@as(u32, k) + @intFromBool(q > 2) + @intFromBool(q > 5) - less);
}

/// The middle one of `a`, `b` and `a` + `b` − `c`: left, above, above left.
inline fn median(a: i32, b: i32, c: i32) i32 {
    return std.math.clamp(a +% b -% c, @min(a, b), @max(a, b));
}

/// A code's value and twice the slope above, halved: what `k` adapts to within a line.
inline fn ahead(v: u32, b: i32, d: i32) u32 {
    return (v +% 2 *% @abs(d -% b)) >> 1;
}

/// How many bits follow a run's length, by the state the runs before it left.
const run_bits = [32]u5{ 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 9, 10, 11, 12, 13, 14, 15 };

/// The length of a run, at most `most`.
inline fn runLength(r: *Msb, state: *u5, most: usize) Corrupt!usize {
    if (r.read(1) == 0) return 0;
    var n: usize = 1;
    while (r.read(1) != 0) {
        n += @as(usize, 1) << run_bits[state.*];
        if (n > most) return most;
        if (state.* < 31) state.* += 1;
        if (n == most) return n;
    }
    if (n < most) {
        n += r.read(run_bits[state.*]);
        if (state.* > 0) state.* -= 1;
        if (n > most) return error.Corrupt;
    }
    return n;
}

// --- Subbands ------------------------------------------------------------------------------

/// What a subband's coefficients are multiplied by.
const Step = union(enum) {
    one,
    line: Quantizer,
    place: Places,
};

/// One step a line.
const Quantizer = struct {
    q: i32,
    /// Whether each line begins with a change of `q`.
    moves: bool,
    k: u5 = 0,

    fn next(z: *Quantizer, r: *Msb) Corrupt!u32 {
        if (z.moves) {
            const v = code(r, z.k, 23, 8);
            z.q += signed(v);
            z.k = adapted(z.k, v);
            if (z.k > 7 or @abs(z.q) > 1 << 12) return error.Corrupt;
        }
        return stepOf(z.q);
    }
};

/// Steps by the place in the picture.
const Places = struct {
    steps: Steps,
    base: u32,
    scale: u32,
    /// Columns that share a step, as a power of two.
    shift: u2,
    /// Columns before the tile's.
    left: u1,
};

/// Six steps double the size of one.
fn stepOf(q: i32) u32 {
    if (q < 0) return 0;
    const sixths = [6]u32{ 0x28, 0x2D, 0x33, 0x39, 0x40, 0x48 };
    const v = sixths[@intCast(@rem(q, 6))];
    const octave: u32 = @intCast(@divTrunc(q, 6));
    return if (octave < 6) v >> @intCast(6 - octave) else v << @intCast((octave - 6) & 31);
}

/// A grid of steps for one level, a row for each of the subbands' and a column for every eight
/// samples of the plane.
const Steps = struct {
    columns: usize,
    values: []const u32,
};

/// Decodes the grid of a tile and averages it for the levels, from the smallest.
fn readSteps(arena: Allocator, data: []const u8, width: usize, height: usize, out: []Steps, diag: ?*Diagnostic) Error!void {
    const columns = std.math.divCeil(usize, width, 8) catch unreachable;
    const rows = std.math.divCeil(usize, height, 2) catch unreachable;
    const q = try arena.alloc(i32, columns * rows);
    const lines = try arena.alloc(i32, 2 * (columns + 1));
    @memset(lines, 0);
    var up = lines[0 .. columns + 1];
    var now = lines[columns + 1 ..];
    var r: Msb = .init(data);
    var k: u5 = 0;
    for (0..rows) |y| {
        // The first column's left neighbour is the one above.
        now[0] = if (y == 0) 0 else up[1];
        for (0..columns) |x| {
            const guess = if (y == 0) now[x] else median(now[x], up[x + 1], up[x]);
            const v = code(&r, k, 23, 8);
            now[x + 1] = guess +% signed(v);
            k = @min(7, adapted(k, if (y == 0 or x + 1 == columns) v else ahead(v, up[x + 1], up[x + 2])));
            q[y * columns + x] = now[x + 1] +% 4;
        }
        if (r.overrun()) return invalid(diag, "corrupt crx steps", y);
        std.mem.swap([]i32, &up, &now);
    }
    for (out, 0..) |*o, level| {
        // How many of the grid's rows make one.
        const merged = @as(usize, 1) << @intCast(out.len - 1 - level);
        const n = std.math.divCeil(usize, rows, merged) catch unreachable;
        const values = try arena.alloc(u32, n * columns);
        for (0..n) |y| for (0..columns) |x| {
            var sum: i32 = 0;
            for (0..merged) |j| sum +%= q[@min(y * merged + j, rows - 1) * columns + x];
            values[y * columns + x] = stepOf(@divTrunc(sum, @as(i32, @intCast(merged))));
        };
        o.* = .{ .columns = columns, .values = values };
    }
}

/// A subband (or a lossless plane), decoded line by line.
const Band = struct {
    reader: Msb,
    width: usize,
    step: Step,
    /// Coded as differences from the neighbours; else as they are, most of them being 0.
    predicted: bool,
    y: usize = 0,
    k: u5 = 0,
    run: u5 = 0,
    /// The line above and this one, each after a sample of border.
    up: []i32,
    now: []i32,
    /// The last line's `k` at each column, when not predicted.
    ks: []u8,
    scaled: []i32,

    fn init(arena: Allocator, data: []const u8, width: usize, step: Step, predicted: bool) Allocator.Error!Band {
        const lines = try arena.alloc(i32, 3 * width + 2);
        @memset(lines, 0);
        const ks = try arena.alloc(u8, if (predicted) 0 else width);
        @memset(ks, 0);
        return .{
            .reader = .init(data),
            .width = width,
            .step = step,
            .predicted = predicted,
            .up = lines[0 .. width + 1],
            .now = lines[width + 1 ..][0 .. width + 1],
            .scaled = lines[2 * width + 2 ..],
            .ks = ks,
        };
    }

    /// The next line, good until the one after.
    fn next(b: *Band) Corrupt![]const i32 {
        // An empty subband is all 0.
        if (b.reader.data.len == 0) return b.scaled;
        const factor = switch (b.step) {
            .one => 1,
            .line => |*z| try z.next(&b.reader),
            .place => 0,
        };
        if (!b.predicted) try b.plainLine() else if (b.y == 0) try b.predictedLine(true) else try b.predictedLine(false);
        if (b.reader.overrun()) return error.Corrupt;
        const line = b.now[1..];
        std.mem.swap([]i32, &b.up, &b.now);
        defer b.y += 1;
        switch (b.step) {
            .one => return line,
            .line => {
                if (factor == 1) return line;
                for (b.scaled, line) |*o, v| o.* = v *% @as(i32, @bitCast(factor));
            },
            .place => |p| {
                const rows = p.steps.values.len / p.steps.columns;
                const steps = p.steps.values[@min(b.y, rows - 1) * p.steps.columns ..][0..p.steps.columns];
                var x: usize = 0;
                for (steps, 0..) |s, c| {
                    // The last step also serves what is past the tile.
                    const end = if (c + 1 == steps.len) b.width else @min(b.width, ((c + 1) << p.shift) + p.left);
                    const by = std.math.clamp(@as(i32, @bitCast(p.base +% (s *% p.scale >> 3))), 1, 0x168000);
                    for (b.scaled[x..end], line[x..end]) |*o, v| o.* = v *% by;
                    x = end;
                }
            },
        }
        return b.scaled;
    }

    fn predictedLine(b: *Band, comptime first: bool) Corrupt!void {
        const n = b.width;
        const up = b.up;
        const now = b.now;
        var r = b.reader;
        defer b.reader = r;
        var k = b.k;
        defer b.k = k;
        now[0] = if (first) 0 else up[1];
        var x: usize = 0;
        while (x < n) {
            const last = x + 1 == n;
            const a = now[x];
            var guess: i32 = undefined;
            if (first) {
                guess = a;
                if (a == 0 and !last) {
                    const run = try runLength(&r, &b.run, n - x);
                    @memset(now[x + 1 ..][0..run], 0);
                    x += run;
                    if (x == n) break;
                }
            } else {
                guess = median(a, up[x + 1], up[x]);
                if (!last and a == up[x + 1] and a == up[x + 2]) {
                    const run = try runLength(&r, &b.run, n - x);
                    @memset(now[x + 1 ..][0..run], a);
                    x += run;
                    if (x == n) break;
                    guess = up[x + 1];
                }
            }
            const v = code(&r, k, 41, 21);
            now[x + 1] = guess +% signed(v);
            k = @min(15, adapted(k, if (first or x + 1 == n) v else ahead(v, up[x + 1], up[x + 2])));
            x += 1;
        }
    }

    fn plainLine(b: *Band) Corrupt!void {
        const n = b.width;
        const up = b.up;
        const now = b.now;
        const ks = b.ks;
        var r = b.reader;
        defer b.reader = r;
        var k = b.k;
        defer b.k = k;
        now[0] = 0;
        var x: usize = 0;
        while (x < n) {
            // After a run the value is never 0: the code says one less.
            var more: u32 = 0;
            if (x + 1 != n and now[x] | up[x + 1] | up[x + 2] == 0) {
                const run = try runLength(&r, &b.run, n - x);
                @memset(now[x + 1 ..][0..run], 0);
                @memset(ks[x..][0..run], 0);
                x += run;
                if (x == n) break;
                more = 1;
            }
            const v = code(&r, k, 41, 21);
            now[x + 1] = signed(v +% more);
            k = adapted(k, v);
            // Above to the right it took longer codes: so may the next.
            k = if (x + 1 != n and ks[x + 1] > @as(u32, k) + 1) k + 1 else @min(15, k);
            ks[x] = k;
            x += 1;
        }
    }
};

// --- Wavelet -------------------------------------------------------------------------------

/// One level of the 5/3 wavelet undone, line by line: the picture from its half (the level below,
/// or the first subband) and the differences across, down and both.
const Wave = struct {
    width: usize,
    height: usize,
    sides: Sides,
    bands: []Band,
    below: ?*Wave,
    level: usize,
    y: usize = 0,
    /// Finished even lines: the last one, and the one after the odd line being made.
    even: []i32,
    after: []i32,
    odd: []i32,
    low: []i32,
    /// Lines of differences: the last one and the one after it.
    high: []i32,
    high_after: []i32,

    fn init(arena: Allocator, width: usize, height: usize, sides: Sides, bands: []Band, below: ?*Wave, level: usize) Allocator.Error!Wave {
        const b = try arena.alloc(i32, 6 * width);
        return .{
            .width = width,
            .height = height,
            .sides = sides,
            .bands = bands,
            .below = below,
            .level = level,
            .even = b[0..width],
            .after = b[width..][0..width],
            .odd = b[2 * width ..][0..width],
            .low = b[3 * width ..][0..width],
            .high = b[4 * width ..][0..width],
            .high_after = b[5 * width ..][0..width],
        };
    }

    /// The next line, good until the one after.
    fn next(w: *Wave) Corrupt![]const i32 {
        defer w.y += 1;
        if (w.y == 0) {
            try w.readLow();
            try w.readHigh(w.high);
            for (w.even, w.low, w.high) |*o, l, h| o.* = l -% ((h +% 1) >> 1);
            return w.even;
        }
        if (w.y % 2 == 0) {
            std.mem.swap([]i32, &w.even, &w.after);
            return w.even;
        }
        if (w.y + 1 == w.height) {
            for (w.odd, w.even, w.high) |*o, e, h| o.* = h +% e;
            return w.odd;
        }
        try w.readLow();
        const more = w.y + 2 < w.height;
        if (more) try w.readHigh(w.high_after);
        const beyond = if (more) w.high_after else w.high;
        for (w.odd, w.after, w.even, w.low, w.high, beyond) |*o, *a, e, l, h, j| {
            const v = l -% ((h +% j +% 2) >> 2);
            a.* = v;
            o.* = h +% ((e +% v) >> 1);
        }
        if (more) std.mem.swap([]i32, &w.high, &w.high_after);
        return w.odd;
    }

    fn readLow(w: *Wave) Corrupt!void {
        const low = if (w.below) |b| try b.next() else try w.bands[0].next();
        merge(w.low, low, try w.bands[3 * w.level + 1].next(), w.sides);
    }

    fn readHigh(w: *Wave, out: []i32) Corrupt!void {
        const low = try w.bands[3 * w.level + 2].next();
        merge(out, low, try w.bands[3 * w.level + 3].next(), w.sides);
    }
};

/// A line from its low and high halves.
fn merge(out: []i32, low: []const i32, coded: []const i32, sides: Sides) void {
    const high = coded[@intFromBool(sides.left)..];
    const pairs = out.len / 2;
    var h = high[0];
    var even = low[0] -% ((coded[0] +% h +% 2) >> 2);
    // Those with an even sample after them, and another difference after that.
    const whole = @min(pairs, high.len - 1, low.len - 1);
    for (0..whole, high[1..][0..whole], low[1..][0..whole]) |k, j, l| {
        const after = l -% ((h +% j +% 2) >> 2);
        out[2 * k] = even;
        out[2 * k + 1] = h +% ((even +% after) >> 1);
        even = after;
        h = j;
    }
    if (whole < pairs) {
        // The last pair of a line that ends here: mirrored.
        const after = if (out.len % 2 == 1) low[pairs] -% ((h +% 1) >> 1) else even;
        out[2 * pairs - 2] = even;
        out[2 * pairs - 1] = h +% ((even +% after) >> 1);
        even = after;
    }
    if (out.len % 2 == 1) out[out.len - 1] = even;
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
    _ = @import("tests/crx_test.zig");
}
