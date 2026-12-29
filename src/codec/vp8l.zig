//! Lossless WebP's bitstream (VP8L), made for photographs: 8-bit RGB with no alpha. Green is taken
//! from red and blue; each square of the picture gets the predictor and the correlation between
//! channels that leave the least; what is left goes out in Huffman codes, squares alike sharing
//! theirs, repeated runs as copies. The stages run by bands of rows on every CPU, and the bits are
//! the same whatever their number. No colour cache and no palette: they serve drawings.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const core = @import("bz_core");
const huffman = @import("huffman.zig");
const Raster = @import("Raster.zig");

/// The longest side written: what every WebP reader takes.
pub const max_side = 16383;

/// Squares with a predictor of their own: 16 pixels a side.
const predictor_bits = 4;
const predictor_side = 1 << predictor_bits;

const lengths_count = 24;
const greens = 256 + lengths_count;
const distances = 40;
/// Symbols counted for a square: green (or a copy's length), red, blue, a copy's distance. Alpha
/// is always 255, and takes no bits.
const symbols = greens + 256 + 256 + distances;
const red_at = greens;
const blue_at = red_at + 256;
const distance_at = blue_at + 256;

const Counts = [symbols]u32;

/// Squares sharing codes, at most: how many are counted apart.
const max_squares = 4096;
/// Sets of codes tried, at most.
const max_groups = 128;
/// Pixels a set of codes must serve to be worth trying.
const pixels_per_group = 1 << 14;

const max_copy = 4096;
const max_distance = (1 << 20) - 120;
/// Shortest copies taken, from the pixels around and from anywhere.
const min_near = 5;
const min_far = 9;

/// The bits of `raster` (8-bit grey or RGB, valid, no side over `max_side`): the data of a VP8L
/// chunk, owned by the caller. Allocation happens between the stages, never in them.
pub fn encode(gpa: Allocator, io: Io, raster: Raster, threads: ?usize) (Allocator.Error || Io.Cancelable)![]u8 {
    std.debug.assert(raster.width <= max_side and raster.height <= max_side);
    const cpus = @max(1, threads orelse core.parallel.cpuCount());
    var job: Job = .{ .raster = raster, .width = raster.width, .height = raster.height };
    const pixels = job.width * job.height;
    while (squaresOf(job.width, job.square_bits) * squaresOf(job.height, job.square_bits) > max_squares) job.square_bits += 1;
    job.columns = squaresOf(job.width, job.square_bits);
    job.tiles_x = squaresOf(job.width, predictor_bits);
    const tiles = job.tiles_x * squaresOf(job.height, predictor_bits);

    job.left = try gpa.alloc(u32, pixels);
    defer gpa.free(job.left);
    job.modes = try gpa.alloc(u32, tiles);
    defer gpa.free(job.modes);
    job.crossings = try gpa.alloc(u32, tiles);
    defer gpa.free(job.crossings);

    {
        const rows = squaresOf(job.height, predictor_bits);
        const workers = @min(cpus, rows);
        const stride = job.width + 2;
        const mem = try gpa.alloc(u32, workers * (predictor_side + 1) * stride);
        defer gpa.free(mem);
        job.rows = mem;
        job.next = .init(0);
        try core.parallel.forWorkers(io, workers, &job, Job.predict);
    }

    // Copies, and the symbols of each square.
    const bands = squaresOf(job.height, job.square_bits);
    job.bands = try gpa.alloc(Band, bands);
    defer gpa.free(job.bands);
    const band_pixels = (@as(usize, 1) << job.square_bits) * job.width;
    const room = band_pixels / 16 + 1;
    const copies = try gpa.alloc(Copy, room * bands);
    defer gpa.free(copies);
    for (job.bands, 0..) |*b, i| b.* = .{ .room = copies[i * room ..][0..room] };
    job.counts = try gpa.alloc(Counts, bands * job.columns);
    defer gpa.free(job.counts);
    const workers = @min(cpus, bands);
    {
        const seen = try gpa.alloc([hash_size]u32, workers);
        defer gpa.free(seen);
        job.seen = seen;
        job.next = .init(0);
        try core.parallel.forWorkers(io, workers, &job, Job.match);
    }

    var groups = try Groups.make(gpa, io, cpus, job.counts, pixels);
    defer groups.deinit(gpa);
    job.group_of = groups.of;
    const codes = try gpa.alloc(Codes, groups.count);
    defer gpa.free(codes);
    job.codes = codes;

    // What comes before the pixels.
    const head = try gpa.alloc(u8, 4096 + (2 * tiles + groups.of.len) * 8 + groups.count * 4096);
    defer gpa.free(head);
    var w: BitWriter = .init(head, 0);
    @memset(head, 0);
    w.put(0x2f, 8);
    w.put(raster.width - 1, 14);
    w.put(raster.height - 1, 14);
    w.put(0, 1); // no alpha
    w.put(0, 3); // version
    w.put(1 | 2 << 1, 3); // green taken from red and blue
    w.put(1 | 0 << 1, 3); // predictors
    w.put(predictor_bits - 2, 3);
    writeImage(&w, job.modes);
    w.put(1 | 1 << 1, 3); // channels predicted from one another
    w.put(predictor_bits - 2, 3);
    writeImage(&w, job.crossings);
    w.put(0, 1); // no more transforms
    w.put(0, 1); // no colour cache
    if (groups.count > 1) {
        w.put(1, 1);
        w.put(job.square_bits - 2, 3);
        const image = try gpa.alloc(u32, groups.of.len);
        defer gpa.free(image);
        for (image, groups.of) |*p, g| p.* = @as(u32, g) << 8;
        writeImage(&w, image);
    } else w.put(0, 1);
    for (codes, 0..) |*c, g| c.* = .write(&w, &groups.counts[g]);
    const head_bits = w.bits();
    w.finish();

    // Where each band's bits start; a byte two bands share starts at zero.
    var at = head_bits;
    for (job.bands, 0..) |*b, y| {
        b.start = at;
        at += b.extra;
        for (job.counts[y * job.columns ..][0..job.columns], groups.of[y * job.columns ..][0..job.columns]) |*c, g| at += codes[g].cost(c);
    }
    job.out = try gpa.alloc(u8, (at + 7) / 8);
    errdefer gpa.free(job.out);
    for (job.bands) |b| if (b.start / 8 < job.out.len) {
        job.out[b.start / 8] = 0;
    };
    job.out[job.out.len - 1] = 0;
    @memcpy(job.out[0 .. (head_bits + 7) / 8], head[0 .. (head_bits + 7) / 8]);
    job.next = .init(0);
    try core.parallel.forWorkers(io, workers, &job, Job.write);
    return job.out;
}

fn squaresOf(side: usize, bits: usize) usize {
    return (side + (@as(usize, 1) << @intCast(bits)) - 1) >> @intCast(bits);
}

/// `len` pixels at `at` that repeat those `distance` before.
const Copy = struct { at: u32, len: u32, distance: u32 };

/// A row of squares.
const Band = struct {
    room: []Copy,
    copies: usize = 0,
    /// Bits of its copies beside their symbols.
    extra: u64 = 0,
    /// Its first bit in the output.
    start: u64 = 0,
};

const hash_bits = 14;
const hash_size = 1 << hash_bits;

const Job = struct {
    raster: Raster,
    width: usize,
    height: usize,
    /// Squares sharing codes are `1 << square_bits` a side.
    square_bits: u5 = 5,
    columns: usize = 0,
    tiles_x: usize = 0,
    /// What prediction leaves of each pixel: `0x00RRGGBB`.
    left: []u32 = &.{},
    modes: []u32 = &.{},
    crossings: []u32 = &.{},
    rows: []u32 = &.{},
    bands: []Band = &.{},
    counts: []Counts = &.{},
    seen: [][hash_size]u32 = &.{},
    group_of: []const u16 = &.{},
    codes: []const Codes = &.{},
    out: []u8 = &.{},
    next: std.atomic.Value(usize) = .init(0),

    /// Row `y` as words, green taken from red and blue.
    fn load(job: *const Job, y: usize, out: []u32) void {
        const s = job.raster.samples.@"8";
        switch (job.raster.channels) {
            .rgb => for (out, 0..) |*o, x| {
                const p = s[(y * job.width + x) * 3 ..][0..3];
                o.* = @as(u32, p[0] -% p[1]) << 16 | @as(u32, p[1]) << 8 | (p[2] -% p[1]);
            },
            .grey => for (out, s[y * job.width ..][0..job.width]) |*o, g| {
                o.* = @as(u32, g) << 8;
            },
            .cmyk => unreachable,
        }
    }

    fn predict(job: *Job, worker: usize) void {
        const stride = job.width + 2;
        const mem = job.rows[worker * (predictor_side + 1) * stride ..][0 .. (predictor_side + 1) * stride];
        while (true) {
            const ty = job.next.fetchAdd(1, .monotonic);
            const y0 = ty * predictor_side;
            if (y0 >= job.height) return;
            const y1 = @min(y0 + predictor_side, job.height);
            // Row 0 of `mem` is the one above; a pixel of room on both sides of each.
            for (0..y1 - y0 + 1) |k| {
                const row = mem[k * stride ..][0..stride];
                row[0] = 0;
                if (y0 + k == 0) @memset(row, 0) else job.load(y0 + k - 1, row[1..][0..job.width]);
                // Right of a row's end comes the next row's first pixel.
                if (k > 0) mem[k * stride - 1] = row[1];
            }
            mem[(y1 - y0 + 1) * stride - 1] = 0;
            for (0..job.tiles_x) |tx| {
                const x0 = tx * predictor_side;
                const tile: Tile = .{ .mem = mem, .stride = stride, .x = x0, .width = @min(predictor_side, job.width - x0), .height = y1 - y0, .top = y0 == 0 };
                var best: Tile.Left = undefined;
                const mode = tile.choose(&best);
                const crossing = tile.cross(&best);
                job.modes[ty * job.tiles_x + tx] = @as(u32, mode) << 8;
                job.crossings[ty * job.tiles_x + tx] = crossing;
                for (0..tile.height) |y| @memcpy(job.left[(y0 + y) * job.width + x0 ..][0..tile.width], best[y * predictor_side ..][0..tile.width]);
            }
        }
    }

    /// Finds the copies of a band and counts the symbols of its squares.
    fn match(job: *Job, worker: usize) void {
        const seen = &job.seen[worker];
        while (true) {
            const i = job.next.fetchAdd(1, .monotonic);
            if (i >= job.bands.len) return;
            job.matchBand(&job.bands[i], i, seen);
        }
    }

    fn matchBand(job: *Job, b: *Band, index: usize, seen: *[hash_size]u32) void {
        const px = job.left;
        const begin = (index << job.square_bits) * job.width;
        const end = @min(begin + (@as(usize, 1) << job.square_bits) * job.width, px.len);
        const counts = job.counts[index * job.columns ..][0..job.columns];
        for (counts) |*c| c.* = @splat(0);
        @memset(seen, std.math.maxInt(u32));
        var i = begin;
        var column = begin % job.width;
        while (i < end) {
            const c = &counts[column >> job.square_bits];
            const copy: ?Copy = if (b.copies < b.room.len) find(px, i, end, job.width, seen) else null;
            if (copy) |m| {
                b.room[b.copies] = m;
                b.copies += 1;
                const len = prefix(m.len);
                const distance = prefix(distanceCode(m.distance, job.width));
                c[256 + @as(usize, len.symbol)] += 1;
                c[distance_at + @as(usize, distance.symbol)] += 1;
                b.extra += len.extra_bits + distance.extra_bits;
                i += m.len;
                column = (column + m.len) % job.width;
                continue;
            }
            const p = px[i];
            c[p >> 8 & 0xff] += 1;
            c[red_at + (p >> 16)] += 1;
            c[blue_at + (p & 0xff)] += 1;
            i += 1;
            column += 1;
            if (column == job.width) column = 0;
        }
    }

    /// The longest copy worth taking at `i`, not past `end`.
    fn find(px: []const u32, i: usize, end: usize, width: usize, seen: *[hash_size]u32) ?Copy {
        if (end - i < min_near) return null;
        const h = (px[i] *% 0x9e3779b1 ^ px[i + 1] *% 0x85ebca6b ^ px[i + 2] *% 0xc2b2ae35) >> (32 - hash_bits);
        const candidate = seen[h];
        seen[h] = @intCast(i);
        var best: Copy = .{ .at = @intCast(i), .len = 0, .distance = 0 };
        for ([_]usize{ 1, width }) |d| if (i >= d) {
            const len = same(px, i, d, end);
            if (len >= min_near and len > best.len) best = .{ .at = @intCast(i), .len = len, .distance = @intCast(d) };
        };
        if (candidate != std.math.maxInt(u32) and i - candidate <= max_distance) {
            const len = same(px, i, i - candidate, end);
            if (len >= min_far and len > best.len + 3) best = .{ .at = @intCast(i), .len = len, .distance = @intCast(i - candidate) };
        }
        return if (best.len > 0) best else null;
    }

    fn same(px: []const u32, i: usize, d: usize, end: usize) u32 {
        const most = @min(end - i, max_copy);
        var n: usize = 0;
        while (n < most and px[i + n] == px[i + n - d]) n += 1;
        return @intCast(n);
    }

    fn write(job: *Job, _: usize) void {
        while (true) {
            const i = job.next.fetchAdd(1, .monotonic);
            if (i >= job.bands.len) return;
            job.writeBand(&job.bands[i], i);
        }
    }

    fn writeBand(job: *Job, b: *const Band, index: usize) void {
        var w: BitWriter = .init(job.out, b.start);
        const groups = job.group_of[index * job.columns ..][0..job.columns];
        const begin = (index << job.square_bits) * job.width;
        const end = @min(begin + (@as(usize, 1) << job.square_bits) * job.width, job.left.len);
        var copy: usize = 0;
        var i = begin;
        while (i < end) {
            const column = i % job.width;
            const square = column >> job.square_bits;
            const c = &job.codes[groups[square]];
            const next: usize = if (copy < b.copies) b.room[copy].at else std.math.maxInt(usize);
            // Pixels, to the end of the square on this row or to the next copy: a copy takes the
            // codes of the square it starts in, so it is written only once there.
            if (i != next) {
                const stop = @min(i - column + @min((square + 1) << job.square_bits, job.width), next);
                for (job.left[i..stop]) |p| {
                    const g = c.table[p >> 8 & 0xff];
                    const r = c.table[red_at + (p >> 16)];
                    const bl = c.table[blue_at + (p & 0xff)];
                    w.put(@as(u64, g.bits) | @as(u64, r.bits) << g.len, g.len + r.len);
                    w.put(bl.bits, bl.len);
                }
                i = stop;
                continue;
            }
            const m = b.room[copy];
            copy += 1;
            const len = prefix(m.len);
            const distance = prefix(distanceCode(m.distance, job.width));
            const l = c.table[256 + @as(usize, len.symbol)];
            const d = c.table[distance_at + @as(usize, distance.symbol)];
            w.put(l.bits, l.len);
            w.put(len.extra, len.extra_bits);
            w.put(d.bits, d.len);
            w.put(distance.extra, distance.extra_bits);
            i += m.len;
        }
        std.debug.assert(copy == b.copies);
        std.debug.assert(w.bits() == if (index + 1 < job.bands.len) job.bands[index + 1].start else w.bits());
        w.finish();
    }
};

/// About what a sample left by prediction costs, in sixteenths of a bit: small ones little.
const leaving: [256]u16 = blk: {
    @setEvalBranchQuota(100_000);
    var t: [256]u16 = undefined;
    for (&t, 0..) |*c, i| {
        const m: f64 = @floatFromInt(@min(i, 256 - i));
        c.* = @intFromFloat(@round(32 * @log2(1.0 + m * m / 3.0)));
    }
    break :blk t;
};

/// A square of the picture with one predictor.
const Tile = struct {
    mem: []const u32,
    stride: usize,
    x: usize,
    width: usize,
    height: usize,
    /// On the picture's first row.
    top: bool,

    const Left = [predictor_side * predictor_side]u32;

    /// The predictor that leaves the least, and what it leaves.
    fn choose(t: *const Tile, best: *Left) u4 {
        var trying: Left = undefined;
        var least: u32 = std.math.maxInt(u32);
        var mode: u4 = 0;
        inline for (1..14) |m| {
            const c = t.apply(m, &trying);
            if (c < least) {
                least = c;
                mode = m;
                best.* = trying;
            }
        }
        return mode;
    }

    fn apply(t: *const Tile, comptime mode: u4, out: *Left) u32 {
        var cost: u32 = 0;
        for (0..t.height) |y| {
            const up = t.mem[y * t.stride + t.x ..];
            const row = t.mem[(y + 1) * t.stride + t.x ..];
            const o = out[y * predictor_side ..][0..predictor_side];
            var x: usize = 0;
            if (t.top and y == 0) {
                while (x < t.width) : (x += 1) o[x] = minus(row[x + 1], row[x]);
            } else {
                if (t.width == predictor_side) {
                    const W = @Vector(predictor_side, u32);
                    const p = predicted(mode, predictor_side, row[0..predictor_side].*, up[1..][0..predictor_side].*, up[0..predictor_side].*, up[2..][0..predictor_side].*);
                    const cur: W = row[1..][0..predictor_side].*;
                    o.* = @bitCast(@as(Bytes(predictor_side), @bitCast(cur)) -% p);
                    x = predictor_side;
                }
                while (x < t.width) : (x += 1) {
                    const p: [1]u32 = @bitCast(predicted(mode, 1, row[x..][0..1].*, up[x + 1 ..][0..1].*, up[x..][0..1].*, up[x + 2 ..][0..1].*));
                    o[x] = minus(row[x + 1], p[0]);
                }
                // The picture's first column has nothing on its left: always the one above.
                if (t.x == 0) o[0] = minus(row[1], up[1]);
            }
            for (o[0..t.width]) |v| cost += @as(u32, leaving[v & 0xff]) + leaving[v >> 8 & 0xff] + leaving[v >> 16];
        }
        return cost;
    }

    /// Takes from red and blue what green says of them, and from blue what red says, by the
    /// multipliers that leave the least; the element holding them.
    fn cross(t: *const Tile, left: *Left) u32 {
        const n = predictor_side * predictor_side;
        var r: [n]i8 = undefined;
        var g: [n]i8 = undefined;
        var b: [n]i8 = undefined;
        var count: usize = 0;
        for (0..t.height) |y| for (left[y * predictor_side ..][0..t.width]) |v| {
            r[count] = @bitCast(@as(u8, @truncate(v >> 16)));
            g[count] = @bitCast(@as(u8, @truncate(v >> 8)));
            b[count] = @bitCast(@as(u8, @truncate(v)));
            count += 1;
        };
        const green_red = multiplier(r[0..count], g[0..count]);
        const green_blue = multiplier(b[0..count], g[0..count]);
        for (b[0..count], g[0..count]) |*v, c| v.* -%= share(green_blue, c);
        // From red as it was: the reader gives red back before blue.
        const red_blue = multiplier(b[0..count], r[0..count]);
        for (b[0..count], r[0..count]) |*v, c| v.* -%= share(red_blue, c);
        for (r[0..count], g[0..count]) |*v, c| v.* -%= share(green_red, c);
        var k: usize = 0;
        for (0..t.height) |y| for (left[y * predictor_side ..][0..t.width]) |*v| {
            v.* = @as(u32, @as(u8, @bitCast(r[k]))) << 16 | (v.* & 0xff00) | @as(u8, @bitCast(b[k]));
            k += 1;
        };
        return @as(u32, @as(u8, @bitCast(red_blue))) << 16 | @as(u32, @as(u8, @bitCast(green_blue))) << 8 | @as(u8, @bitCast(green_red));
    }
};

/// What a multiplier takes off: `m · c / 32`.
inline fn share(m: i8, c: i8) i8 {
    return @truncate(@as(i16, m) * c >> 5);
}

/// The multiplier of `from` that leaves the least of `of`: the least squares' one, then around.
fn multiplier(of: []const i8, from: []const i8) i8 {
    var both: i32 = 0;
    var square: i32 = 0;
    for (of, from) |v, c| {
        both += @as(i32, v) * c;
        square += @as(i32, c) * c;
    }
    if (square == 0) return 0;
    // Zero costs less to say: another must earn it.
    var best: i32 = 0;
    var least = leftWith(of, from, 0) -| 64;
    const start = std.math.clamp(@divTrunc(both * 32, square), -96, 96);
    inline for (.{ 0, 4, 2, 1 }) |step| {
        const centre = if (step == 0) start else best;
        for ([_]i32{ centre - step, centre + step }) |m| {
            const c = leftWith(of, from, @intCast(m));
            if (c < least) {
                least = c;
                best = m;
            }
            if (step == 0) break;
        }
    }
    return @intCast(best);
}

fn leftWith(of: []const i8, from: []const i8, m: i8) u32 {
    var sum: u32 = 0;
    for (of, from) |v, c| sum += leaving[@as(u8, @bitCast(v -% share(m, c)))];
    return sum;
}

fn Bytes(comptime n: usize) type {
    return @Vector(n * 4, u8);
}

inline fn minus(a: u32, b: u32) u32 {
    return @bitCast(@as(@Vector(4, u8), @bitCast(a)) -% @as(@Vector(4, u8), @bitCast(b)));
}

inline fn mean(comptime n: usize, a: Bytes(n), b: Bytes(n)) Bytes(n) {
    return (a & b) + ((a ^ b) >> @splat(1));
}

/// The format's fourteen predictors (0, black, is never better), from the pixels on the left,
/// above, above on the left and above on the right.
inline fn predicted(comptime mode: u4, comptime n: usize, left: @Vector(n, u32), above: @Vector(n, u32), corner: @Vector(n, u32), right: @Vector(n, u32)) Bytes(n) {
    const l: Bytes(n) = @bitCast(left);
    const t: Bytes(n) = @bitCast(above);
    const tl: Bytes(n) = @bitCast(corner);
    const tr: Bytes(n) = @bitCast(right);
    const Wide = @Vector(n * 4, i16);
    return switch (mode) {
        1 => l,
        2 => t,
        3 => tr,
        4 => tl,
        5 => mean(n, mean(n, l, tr), t),
        6 => mean(n, l, tl),
        7 => mean(n, l, t),
        8 => mean(n, tl, t),
        9 => mean(n, t, tr),
        10 => mean(n, mean(n, l, tl), mean(n, t, tr)),
        11 => blk: {
            // The one of the two nearer to left + above - corner, over the three channels.
            const to_left = sums(n, @max(t, tl) - @min(t, tl));
            const to_above = sums(n, @max(l, tl) - @min(l, tl));
            break :blk @bitCast(@select(u32, to_left < to_above, left, above));
        },
        12 => clamped(n, @as(Wide, l) + @as(Wide, t) - @as(Wide, tl)),
        13 => blk: {
            const a: Wide = mean(n, l, t);
            const d = a - @as(Wide, tl);
            // Halved towards zero.
            break :blk clamped(n, a + ((d + @as(Wide, @intCast(@as(@Vector(n * 4, u16), @bitCast(d)) >> @splat(15)))) >> @splat(1)));
        },
        else => comptime unreachable,
    };
}

inline fn clamped(comptime n: usize, v: @Vector(n * 4, i16)) Bytes(n) {
    return @intCast(@max(@min(v, @as(@Vector(n * 4, i16), @splat(255))), @as(@Vector(n * 4, i16), @splat(0))));
}

inline fn sums(comptime n: usize, d: Bytes(n)) @Vector(n, u32) {
    const W = @Vector(n, u32);
    const v: W = @bitCast(d);
    const low: W = @splat(0xff);
    return (v & low) + (v >> @splat(8) & low) + (v >> @splat(16) & low);
}

/// A length or a distance as its symbol and the bits beside it.
const Prefix = struct { symbol: u6, extra_bits: u5, extra: u32 };

fn prefix(value: u32) Prefix {
    const v = value - 1;
    if (v < 4) return .{ .symbol = @intCast(v), .extra_bits = 0, .extra = 0 };
    const high: u5 = std.math.log2_int(u32, v);
    const bits = high - 1;
    return .{ .symbol = @intCast(2 * @as(u32, high) + (v >> bits & 1)), .extra_bits = bits, .extra = v & ((@as(u32, 1) << bits) - 1) };
}

/// The number a distance is written with: the pixels above and on the left have their own.
fn distanceCode(distance: u32, width: usize) u32 {
    return if (distance == width) 1 else if (distance == 1) 2 else distance + 120;
}

/// Which squares share codes.
const Groups = struct {
    count: usize,
    /// Each square's.
    of: []u16,
    counts: []Counts,

    fn deinit(g: *Groups, gpa: Allocator) void {
        gpa.free(g.of);
        gpa.free(g.counts);
    }

    /// Squares first grouped by how much their pixels cost, then each moved to the group whose
    /// codes suit it best, over and over; last, groups that cost less together are joined.
    fn make(gpa: Allocator, io: Io, cpus: usize, squares: []const Counts, pixels: usize) (Allocator.Error || Io.Cancelable)!Groups {
        const most = std.math.clamp(@min(pixels / pixels_per_group, squares.len / 2), 1, max_groups);
        const of = try gpa.alloc(u16, squares.len);
        errdefer gpa.free(of);
        const counts = try gpa.alloc(Counts, most);
        errdefer gpa.free(counts);
        const prices = try gpa.alloc([symbols]f32, most);
        defer gpa.free(prices);
        const order = try gpa.alloc(Priced, squares.len);
        defer gpa.free(order);
        for (order, squares, 0..) |*o, *c, i| {
            var n: u64 = 0;
            for (c[0..greens]) |v| n += v;
            o.* = .{ .price = @floatCast(entropy(c) / @as(f64, @floatFromInt(@max(n, 1)))), .square = @intCast(i) };
        }
        std.sort.pdq(Priced, order, {}, Priced.less);
        for (order, 0..) |o, k| of[o.square] = @intCast(k * most / order.len);
        var g: Groups = .{ .count = most, .of = of, .counts = counts };
        g.sum(squares);
        if (most == 1) return g;
        for (0..rounds) |_| {
            for (prices[0..g.count], g.counts[0..g.count]) |*p, *c| price(c, p);
            var move: Move = .{ .squares = squares, .prices = prices[0..g.count], .of = of };
            try core.parallel.forWorkers(io, @min(cpus, squares.len), &move, Move.run);
            g.sum(squares);
        }
        g.join(squares);
        return g;
    }

    const rounds = 3;

    /// Counts each group's symbols; groups left empty go.
    fn sum(g: *Groups, squares: []const Counts) void {
        var used: [max_groups]bool = @splat(false);
        for (g.of) |i| used[i] = true;
        var to: [max_groups]u16 = undefined;
        var n: u16 = 0;
        for (used, &to) |u, *t| {
            t.* = n;
            n += @intFromBool(u);
        }
        g.count = n;
        for (g.counts[0..n]) |*c| c.* = @splat(0);
        for (g.of, squares) |*i, *s| {
            i.* = to[i.*];
            for (&g.counts[i.*], s) |*a, b| a.* += b;
        }
    }

    fn join(g: *Groups, squares: []const Counts) void {
        var costs: [max_groups]f64 = undefined;
        var into: [max_groups]u16 = undefined;
        for (0..g.count) |i| {
            costs[i] = entropy(&g.counts[i]) + spelling(&g.counts[i]);
            into[i] = @intCast(i);
        }
        // Each joined to the one before it that saves the most, while any saves.
        var i: usize = g.count;
        while (i > 1) {
            i -= 1;
            var best: ?usize = null;
            var saved: f64 = 0;
            for (0..i) |k| {
                var both = g.counts[i];
                for (&both, &g.counts[k]) |*a, b| a.* += b;
                const s = costs[i] + costs[k] - entropy(&both) - spelling(&both);
                if (s > saved) {
                    saved = s;
                    best = k;
                }
            }
            const k = best orelse continue;
            for (&g.counts[k], &g.counts[i]) |*a, b| a.* += b;
            costs[k] = entropy(&g.counts[k]) + spelling(&g.counts[k]);
            into[i] = @intCast(k);
        }
        for (g.of) |*o| while (into[o.*] != o.*) {
            o.* = into[o.*];
        };
        g.sum(squares);
    }
};

const Priced = struct {
    price: f32,
    square: u32,

    fn less(_: void, a: Priced, b: Priced) bool {
        return if (a.price != b.price) a.price < b.price else a.square < b.square;
    }
};

/// Squares moved to the group that writes them in the fewest bits.
const Move = struct {
    squares: []const Counts,
    prices: []const [symbols]f32,
    of: []u16,
    next: std.atomic.Value(usize) = .init(0),

    fn run(m: *Move, _: usize) void {
        while (true) {
            const i = m.next.fetchAdd(1, .monotonic);
            if (i >= m.squares.len) return;
            var counts: @Vector(symbols, f32) = undefined;
            const c: @Vector(symbols, u32) = m.squares[i];
            counts = @floatFromInt(c);
            var least = std.math.inf(f32);
            for (m.prices, 0..) |p, g| {
                const bits = @reduce(.Add, counts * @as(@Vector(symbols, f32), p));
                if (bits < least) {
                    least = bits;
                    m.of[i] = @intCast(g);
                }
            }
        }
    }
};

/// The four alphabets among a square's symbols.
const alphabets = [_][2]usize{ .{ 0, greens }, .{ red_at, 256 }, .{ blue_at, 256 }, .{ distance_at, distances } };

/// The bits of these symbols in the best codes there could be.
fn entropy(c: *const Counts) f64 {
    var bits: f64 = 0;
    for (alphabets) |a| {
        var total: u64 = 0;
        for (c[a[0]..][0..a[1]]) |n| if (n > 0) {
            total += n;
            const f: f64 = @floatFromInt(n);
            bits -= f * @log2(f);
        };
        if (total > 0) {
            const f: f64 = @floatFromInt(total);
            bits += f * @log2(f);
        }
    }
    return bits;
}

/// About what saying the codes themselves costs.
fn spelling(c: *const Counts) f64 {
    var used: f64 = 0;
    for (c) |n| used += @floatFromInt(@intFromBool(n > 0));
    return 200 + 3.5 * used;
}

/// The bits each symbol would take in codes made for `c`; one not in it, many.
fn price(c: *const Counts, out: *[symbols]f32) void {
    for (alphabets) |a| {
        var total: f32 = 0;
        for (c[a[0]..][0..a[1]]) |n| total += @floatFromInt(n);
        const whole = @log2(total + 1);
        for (c[a[0]..][0..a[1]], out[a[0]..][0..a[1]]) |n, *o| o.* = whole - @log2(@as(f32, @floatFromInt(n)) + 0.1);
    }
}

const Code = struct { bits: u16 = 0, len: u6 = 0 };

/// A group's codes.
const Codes = struct {
    table: [symbols]Code,

    fn write(w: *BitWriter, counts: *const Counts) Codes {
        var c: Codes = undefined;
        writeCode(w, counts[0..greens], c.table[0..greens]);
        writeCode(w, counts[red_at..][0..256], c.table[red_at..][0..256]);
        writeCode(w, counts[blue_at..][0..256], c.table[blue_at..][0..256]);
        // Alpha: one symbol, no bits.
        writeCode(w, &.{1}, null);
        writeCode(w, counts[distance_at..][0..distances], c.table[distance_at..][0..distances]);
        return c;
    }

    fn cost(c: *const Codes, counts: *const Counts) u64 {
        var bits: u64 = 0;
        for (counts, &c.table) |n, code| bits += @as(u64, n) * code.len;
        return bits;
    }
};

/// Writes an image of the format's own (a value a square): literals, one set of codes.
fn writeImage(w: *BitWriter, image: []const u32) void {
    w.put(0, 1); // no colour cache
    var counts: [3][256]u32 = @splat(@splat(0));
    for (image) |p| for (&counts, [_]u5{ 8, 16, 0 }) |*c, at| {
        c[p >> at & 0xff] += 1;
    };
    var codes: [3][256]Code = undefined;
    var green: [greens]u32 = @splat(0);
    green[0..256].* = counts[0];
    var green_codes: [greens]Code = undefined;
    writeCode(w, &green, &green_codes);
    codes[0] = green_codes[0..256].*;
    writeCode(w, &counts[1], &codes[1]);
    writeCode(w, &counts[2], &codes[2]);
    writeCode(w, &.{1}, null); // alpha
    writeCode(w, &.{1}, null); // no copies
    for (image) |p| for (&codes, [_]u5{ 8, 16, 0 }) |*c, at| {
        const code = c[p >> at & 0xff];
        w.put(code.bits, code.len);
    };
}

/// The order the lengths of the lengths' own codes are written in.
const lengths_order = [19]u8{ 17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 };

/// Makes the code for symbols met `counts` times, writes it, and gives it as sent. A lone symbol
/// takes no bits.
fn writeCode(w: *BitWriter, counts: []const u32, out: ?[]Code) void {
    var used: [2]usize = .{ 0, 0 };
    var n: usize = 0;
    for (counts, 0..) |c, s| if (c > 0) {
        if (n < 2) used[n] = s;
        n += 1;
    };
    if (out) |o| @memset(o, .{});
    if (n <= 2 and used[0] < 256 and used[1] < 256) {
        w.put(1, 1);
        w.put(@intFromBool(n == 2), 1);
        const short = used[0] < 2;
        w.put(@intFromBool(!short), 1);
        w.put(used[0], if (short) 1 else 8);
        if (n == 2) {
            w.put(used[1], 8);
            for (used, 0..) |s, k| out.?[s] = .{ .bits = @intCast(k), .len = 1 };
        }
        return;
    }
    var lens: [greens]u8 = undefined;
    huffman.lengths(counts, 15, lens[0..counts.len]);
    w.put(0, 1);
    writeLengths(w, lens[0..counts.len]);
    if (n > 1) assign(lens[0..counts.len], out.?);
}

/// The canonical codes of `lens`, their bits in the order they are sent.
fn assign(lens: []const u8, out: []Code) void {
    var bits: [greens]u16 = undefined;
    huffman.codes(lens, bits[0..lens.len]);
    for (lens, bits[0..lens.len], out) |l, b, *o| o.* = if (l == 0) .{} else .{ .bits = huffman.reversed(b, l), .len = @intCast(l) };
}

/// Writes a code's lengths, runs of one length made short, in a code of their own.
fn writeLengths(w: *BitWriter, lens: []const u8) void {
    const Run = struct { symbol: u8, extra: u8 = 0 };
    var runs: [greens]Run = undefined;
    var n: usize = 0;
    var last: u8 = 8;
    var i: usize = 0;
    while (i < lens.len) {
        const l = lens[i];
        var same: usize = 1;
        while (i + same < lens.len and lens[i + same] == l) same += 1;
        i += same;
        if (l != 0 and l != last) {
            runs[n] = .{ .symbol = l };
            n += 1;
            same -= 1;
            last = l;
        }
        while (same > 0) {
            const take: usize = if (same < 3) 1 else if (l != 0) @min(same, 6) else @min(same, 138);
            runs[n] = if (take == 1) .{ .symbol = l } else if (l != 0) .{ .symbol = 16, .extra = @intCast(take - 3) } else if (take <= 10) .{ .symbol = 17, .extra = @intCast(take - 3) } else .{ .symbol = 18, .extra = @intCast(take - 11) };
            n += 1;
            same -= take;
        }
    }
    var counts: [19]u32 = @splat(0);
    for (runs[0..n]) |r| counts[r.symbol] += 1;
    var own: [19]u8 = undefined;
    huffman.lengths(&counts, 7, &own);
    var sent: usize = 19;
    while (sent > 4 and own[lengths_order[sent - 1]] == 0) sent -= 1;
    w.put(sent - 4, 4);
    for (lengths_order[0..sent]) |s| w.put(own[s], 3);
    w.put(0, 1); // every symbol's length follows
    var codes: [19]Code = undefined;
    assign(&own, &codes);
    var kinds: usize = 0;
    for (counts) |c| kinds += @intFromBool(c > 0);
    for (runs[0..n]) |r| {
        if (kinds > 1) w.put(codes[r.symbol].bits, codes[r.symbol].len);
        switch (r.symbol) {
            16 => w.put(r.extra, 2),
            17 => w.put(r.extra, 3),
            18 => w.put(r.extra, 7),
            else => {},
        }
    }
}

/// Bits from the least significant up, starting anywhere in `out`: the first and last bytes may be
/// another writer's too, and start at zero.
const BitWriter = struct {
    out: []u8,
    at: usize,
    held: u64 = 0,
    n: u6,
    shared: bool = true,

    fn init(out: []u8, bit: u64) BitWriter {
        return .{ .out = out, .at = @intCast(bit / 8), .n = @intCast(bit % 8) };
    }

    /// At most 32 bits at a time.
    inline fn put(w: *BitWriter, value: u64, count: u6) void {
        std.debug.assert(count <= 32 and value >> count == 0);
        w.held |= value << w.n;
        w.n += count;
        if (w.n < 32) return;
        const four = w.out[w.at..][0..4];
        if (w.shared) {
            w.shared = false;
            _ = @atomicRmw(u8, &four[0], .Or, @as(u8, @truncate(w.held)), .monotonic);
            std.mem.writeInt(u24, four[1..4], @truncate(w.held >> 8), .little);
        } else std.mem.writeInt(u32, four, @truncate(w.held), .little);
        w.held >>= 32;
        w.n -= 32;
        w.at += 4;
    }

    fn bits(w: *const BitWriter) u64 {
        return @as(u64, w.at) * 8 + w.n;
    }

    fn finish(w: *BitWriter) void {
        while (w.n > 0) {
            const byte: u8 = @truncate(w.held);
            // One it fills is its own, unless it is the first.
            if (w.n >= 8 and !w.shared) w.out[w.at] = byte else _ = @atomicRmw(u8, &w.out[w.at], .Or, byte, .monotonic);
            w.shared = false;
            w.held >>= 8;
            w.n -|= 8;
            w.at += 1;
        }
    }
};

test {
    _ = @import("tests/vp8l_test.zig");
}
