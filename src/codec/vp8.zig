//! Lossy WebP's bitstream: one key frame of VP8, 8-bit colour with one chroma sample per 2 × 2
//! pixels. Each macroblock (16 × 16 pixels) takes the prediction and the quantized coefficients
//! that cost the least, error and bits weighed together, with the bits as the probabilities of
//! this picture count them: a survey of a few rows finds those first. Smooth macroblocks are
//! quantized finer than busy ones. Rows are coded on every CPU, each a little behind the one
//! above, and the bits are the same whatever their number.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const core = @import("bz_core");
const Raster = @import("Raster.zig");
const tables = @import("vp8_tables.zig");
const block = @import("vp8_block.zig");
const bits = @import("vp8_bits.zig");

/// The longest side a frame holds.
pub const max_side = 16383;

/// The most the modes may take, and the most a partition of coefficients may (but the last):
/// what the format has room to say.
const max_modes_bytes = (1 << 19) - 1;
const max_partition_bytes = (1 << 24) - 1;

pub const Options = struct {
    /// 1 to 100.
    quality: u8 = 90,
    threads: ?usize = null,
    /// For the tests: the picture as a decoder rebuilds it before its loop filter.
    rebuilt: ?*Planes = null,
    /// For the tests: the room there is, in bytes.
    modes_room: usize = max_modes_bytes,
    partition_room: usize = max_partition_bytes,
};

/// The bits of `raster` (8-bit grey or RGB, valid, no side over `max_side`): the data of a VP8
/// chunk, owned by the caller. Allocation happens between the stages, never in them.
pub fn encode(gpa: Allocator, io: Io, raster: Raster, options: Options) (Allocator.Error || Io.Cancelable)![]u8 {
    std.debug.assert(raster.width <= max_side and raster.height <= max_side);
    std.debug.assert(options.quality >= 1 and options.quality <= 100);
    const cpus = @max(1, options.threads orelse core.parallel.cpuCount());
    var source = try Planes.init(gpa, raster.width, raster.height);
    defer source.deinit(gpa);
    const columns = source.columns;
    const rows = source.rows;
    const macros = try gpa.alloc(Macro, columns * rows);
    defer gpa.free(macros);
    const reached = try gpa.alloc(std.atomic.Value(u32), rows);
    defer gpa.free(reached);
    var borders = try Borders.init(gpa, columns);
    defer borders.deinit(gpa);

    var job: Job = .{
        .raster = raster,
        .source = source,
        .macros = macros,
        .reached = reached,
        .borders = borders,
        .rebuilt = options.rebuilt,
    };
    try core.parallel.forRange(io, rows, core.parallel.suggestGrain(cpus, rows, 1), &job, Job.convert);

    var index = indexOf(options.quality);
    job.segments = .init(macros, index);
    job.costs.set(&tables.start);

    // The survey: a few rows, each as if its picture began there.
    const every = @max(1, rows / survey_rows);
    const surveyed = (rows + every - 1) / every;
    const workers = @min(cpus, surveyed);
    const surveys = try gpa.alloc(Survey, workers);
    defer gpa.free(surveys);
    var made: usize = 0;
    defer for (surveys[0..made]) |*s| s.borders.deinit(gpa);
    for (surveys) |*s| {
        s.* = .{ .borders = try .init(gpa, columns) };
        made += 1;
    }
    job.surveys = surveys;
    job.survey_every = every;
    while (true) {
        for (surveys) |*s| s.start();
        job.next = .init(0);
        try core.parallel.forWorkers(io, workers, &job, Job.survey);
        var counts: bits.Counts = .{};
        var modes: f64 = 0;
        for (surveys) |*s| {
            counts.add(&s.counts);
            modes += s.modes;
        }
        const expected = modes / 8 * @as(f64, @floatFromInt(rows)) / @as(f64, @floatFromInt(surveyed));
        if (expected > 0.94 * @as(f64, @floatFromInt(options.modes_room)) and !job.plain()) {
            job.fewerModes(1.5);
            continue;
        }
        var probabilities = tables.start;
        counts.fit(&probabilities);
        job.costs.set(&probabilities);
        break;
    }

    while (true) {
        for (reached) |*r| r.* = .init(0);
        job.borders.start();
        job.next = .init(0);
        try core.parallel.forWorkers(io, @min(cpus, rows), &job, Job.code);

        const partitions = partitionsFor(rows);
        var parts: [max_partitions]Part = @splat(.{});
        job.parts = parts[0..partitions];
        job.next = .init(0);
        try core.parallel.forWorkers(io, @min(cpus, partitions), &job, Job.count);
        var counts: bits.Counts = .{};
        for (job.parts) |*p| counts.add(&p.counts);
        job.probabilities = tables.start;
        counts.fit(&job.probabilities);

        const head: Head = .of(&job, index);
        var bound: bits.Bound = .{};
        head.write(&bound, &job);
        const modes = try gpa.alloc(u8, bound.bytes());
        defer gpa.free(modes);
        var w: bits.Writer = .{ .out = modes };
        head.write(&w, &job);
        const modes_len = w.finish();
        // Where the survey misjudged. At their least (4.5 bits a macroblock) they always fit.
        if (modes_len > options.modes_room and !job.plain()) {
            job.fewerModes(2);
            continue;
        }

        std.debug.assert(modes_len <= max_modes_bytes);

        var room: usize = 0;
        var too_long = false;
        for (job.parts, 0..) |*p, i| {
            const n = p.counts.bound(&job.probabilities);
            too_long = too_long or (i + 1 < partitions and n > options.partition_room);
            p.room = n;
            room += n;
        }
        if (too_long and index < 127) {
            index = @min(127, index + 8);
            job.segments.requantize(index);
            continue;
        }
        const tokens = try gpa.alloc(u8, room);
        defer gpa.free(tokens);
        var at: usize = 0;
        for (job.parts) |*p| {
            p.out = tokens[at..][0..p.room];
            at += p.room;
        }
        job.next = .init(0);
        try core.parallel.forWorkers(io, @min(cpus, partitions), &job, Job.write);

        const sizes = 3 * (partitions - 1);
        var total: usize = 10 + modes_len + sizes;
        for (job.parts) |p| total += p.len;
        const file = try gpa.alloc(u8, total);
        // A key frame, version 0, shown.
        std.mem.writeInt(u24, file[0..3], @intCast(1 << 4 | modes_len << 5), .little);
        file[3..6].* = .{ 0x9d, 0x01, 0x2a };
        std.mem.writeInt(u16, file[6..8], @intCast(raster.width), .little);
        std.mem.writeInt(u16, file[8..10], @intCast(raster.height), .little);
        @memcpy(file[10..][0..modes_len], modes[0..modes_len]);
        at = 10 + modes_len;
        for (job.parts[0 .. partitions - 1]) |p| {
            std.mem.writeInt(u24, file[at..][0..3], @intCast(p.len), .little);
            at += 3;
        }
        for (job.parts) |p| {
            @memcpy(file[at..][0..p.len], p.out[0..p.len]);
            at += p.len;
        }
        return file;
    }
}

/// Rows the survey looks at, about.
const survey_rows = 24;
const max_partitions = 8;

fn partitionsFor(rows: usize) usize {
    return if (rows >= 32) 8 else if (rows >= 16) 4 else if (rows >= 8) 2 else 1;
}

/// The quantizer's index for a quality: about the error `cwebp` leaves at the same number.
fn indexOf(quality: u8) u8 {
    const c = @as(f64, @floatFromInt(quality)) / 100;
    const linear = if (c < 0.75) c * (2.0 / 3.0) else 2 * c - 1;
    return @intFromFloat(@round(108 * (1 - std.math.cbrt(linear))));
}

// --- The picture.

/// Luma, and the two chroma at half its size, whole macroblocks (the last pixels repeated).
pub const Planes = struct {
    /// Macroblocks.
    columns: usize,
    rows: usize,
    y: []u8,
    u: []u8,
    v: []u8,

    pub fn init(gpa: Allocator, width: usize, height: usize) Allocator.Error!Planes {
        const columns = (width + 15) / 16;
        const rows = (height + 15) / 16;
        const n = columns * rows;
        const all = try gpa.alloc(u8, n * 384);
        return .{ .columns = columns, .rows = rows, .y = all[0 .. n * 256], .u = all[n * 256 ..][0 .. n * 64], .v = all[n * 320 ..][0 .. n * 64] };
    }

    pub fn deinit(p: *Planes, gpa: Allocator) void {
        gpa.free(p.y.ptr[0 .. p.columns * p.rows * 384]);
        p.* = undefined;
    }

    fn yStride(p: Planes) usize {
        return p.columns * 16;
    }

    fn chromaStride(p: Planes) usize {
        return p.columns * 8;
    }
};

/// The fixed point of the colour conversion (BT.601, 16 to 235).
const one = 1 << 16;

fn fixed(comptime x: f64) i32 {
    return @intFromFloat(@round(x * one));
}

const kr = 0.299;
const kb = 0.114;
const luma_of = [3]i32{ fixed(kr * 219.0 / 255.0), fixed((1 - kr - kb) * 219.0 / 255.0), fixed(kb * 219.0 / 255.0) };
const u_of = [3]i32{ fixed(-kr / (1 - kb) * 112.0 / 255.0), fixed(-(1 - kr - kb) / (1 - kb) * 112.0 / 255.0), fixed(112.0 / 255.0) };
const v_of = [3]i32{ fixed(112.0 / 255.0), fixed(-(1 - kr - kb) / (1 - kr) * 112.0 / 255.0), fixed(-kb / (1 - kr) * 112.0 / 255.0) };

// --- What is kept of a macroblock.

/// Its luma predicted whole, in one of four ways, or 4 × 4 by 4 × 4.
pub const Luma = enum(u8) {
    dc,
    vertical,
    horizontal,
    true_motion,
    blocks,

    /// The mode its 4 × 4 blocks count as for their neighbours.
    fn asBlock(l: Luma) block.Mode {
        return switch (l) {
            .dc => .dc,
            .vertical => .vertical,
            .horizontal => .horizontal,
            .true_motion => .true_motion,
            .blocks => unreachable,
        };
    }
};

const Macro = struct {
    /// The levels of 16 luma blocks, 4 of each chroma, and the block of the luma's means, each
    /// in the order they are written.
    levels: [25][16]i16,
    modes: [16]block.Mode,
    luma: Luma,
    chroma: Luma,
    segment: u8,
    /// No level but zeros.
    empty: bool,
    /// Which blocks hold something, along the bottom and along the right: what the blocks below
    /// and to the right are coded by.
    below: Edge,
    right: Edge,
    /// How busy it is, before the segments are made.
    activity: f32,
};

/// Blocks holding something along a side of a macroblock: 4 of luma, 2 and 2 of chroma, and the
/// means' (the last one there was).
pub const Edge = packed struct(u16) {
    luma: u4 = 0,
    u: u2 = 0,
    v: u2 = 0,
    means: u1 = 0,
    _: u7 = 0,
};

/// What is known of the row above, column by column.
const Borders = struct {
    y: []u8,
    u: []u8,
    v: []u8,
    modes: []block.Mode,
    edges: []Edge,

    fn init(gpa: Allocator, columns: usize) Allocator.Error!Borders {
        const y = try gpa.alloc(u8, columns * 16);
        errdefer gpa.free(y);
        const u = try gpa.alloc(u8, columns * 8);
        errdefer gpa.free(u);
        const v = try gpa.alloc(u8, columns * 8);
        errdefer gpa.free(v);
        const modes = try gpa.alloc(block.Mode, columns * 4);
        errdefer gpa.free(modes);
        return .{ .y = y, .u = u, .v = v, .modes = modes, .edges = try gpa.alloc(Edge, columns) };
    }

    fn deinit(b: *Borders, gpa: Allocator) void {
        gpa.free(b.y);
        gpa.free(b.u);
        gpa.free(b.v);
        gpa.free(b.modes);
        gpa.free(b.edges);
    }

    fn start(b: *Borders) void {
        @memset(b.y, 127);
        @memset(b.u, 127);
        @memset(b.v, 127);
        @memset(b.modes, .dc);
        @memset(b.edges, .{});
    }
};

// --- Segments: how fine each macroblock is quantized.

const Segments = struct {
    /// The quantizer's index of each, finest first.
    index: [4]u8 = undefined,
    /// Their distances from the picture's index, in halvings of the step.
    away: [4]f32 = undefined,
    quantizers: [4]Quantizer = undefined,
    /// The picture's index.
    base: u8 = 0,

    /// How much finer a quieter macroblock is quantized: its step falls by this power of its
    /// activity, by no more than `reach` halvings.
    const strength = 0.14;
    const reach = 1.5;

    fn init(macros: []Macro, base: u8) Segments {
        // One-dimensional k-means over the activities' histogram (halves of a doubling).
        const bins = 96;
        var histogram: [bins]f64 = @splat(0);
        for (macros) |*m| histogram[binOf(m.activity)] += 1;
        var mean: f64 = 0;
        for (histogram, 0..) |n, i| mean += n * @as(f64, @floatFromInt(i));
        mean /= @floatFromInt(macros.len);
        var centre: [4]f64 = undefined;
        // Quantiles to begin with.
        var seen: f64 = 0;
        var k: usize = 0;
        for (histogram, 0..) |n, i| {
            seen += n;
            while (k < 4 and seen >= @as(f64, @floatFromInt(macros.len)) * (@as(f64, @floatFromInt(k)) * 2 + 1) / 8) : (k += 1) centre[k] = @floatFromInt(i);
        }
        while (k < 4) : (k += 1) centre[k] = bins - 1;
        for (0..12) |_| {
            var sum: [4]f64 = @splat(0);
            var count: [4]f64 = @splat(0);
            for (histogram, 0..) |n, i| {
                const c = nearest(&centre, @floatFromInt(i));
                sum[c] += n * @as(f64, @floatFromInt(i));
                count[c] += n;
            }
            for (&centre, sum, count) |*c, s, n| if (n > 0) {
                c.* = s / n;
            };
        }
        var s: Segments = .{};
        for (&s.away, centre) |*a, c| a.* = @floatCast(std.math.clamp((c - mean) / bins_per_doubling * strength, -reach, reach));
        for (macros) |*m| m.segment = @intCast(nearest(&centre, @floatFromInt(binOf(m.activity))));
        s.requantize(base);
        return s;
    }

    const bins_per_doubling = 4.0;

    fn binOf(activity: f32) usize {
        return @min(95, @as(usize, @intFromFloat(@log2(1 + activity) * bins_per_doubling)));
    }

    fn nearest(centre: *const [4]f64, x: f64) usize {
        var best: usize = 0;
        for (1..4) |i| if (@abs(x - centre[i]) < @abs(x - centre[best])) {
            best = i;
        };
        return best;
    }

    fn requantize(s: *Segments, base: u8) void {
        s.base = base;
        const step: f32 = @floatFromInt(tables.ac_step[base]);
        for (&s.index, &s.quantizers, s.away) |*i, *q, a| {
            const want = step * @exp2(a);
            var best: usize = base;
            for (tables.ac_step, 0..) |v, n| {
                if (@abs(@as(f32, @floatFromInt(v)) - want) < @abs(@as(f32, @floatFromInt(tables.ac_step[best])) - want)) best = n;
            }
            i.* = @intCast(best);
            q.* = .of(i.*);
        }
    }

    fn differ(s: *const Segments) bool {
        for (s.index[1..]) |i| if (i != s.index[0]) return true;
        return false;
    }

    /// The loop filter's strength: enough to hide the steps between blocks.
    fn filter(s: *const Segments, k: usize) u6 {
        const step: f32 = @floatFromInt(tables.ac_step[s.index[k]]);
        return @intFromFloat(std.math.clamp(step * filter_share - filter_from, 0, 63));
    }

    fn strongest(s: *const Segments) u6 {
        var most: u6 = 0;
        for (0..4) |k| most = @max(most, s.filter(k));
        return most;
    }
};

// Fitted on photographs, day and night, against the error left at the same size and by eye.

/// The loop filter's level for a step.
const filter_share = 0.4;
const filter_from = 2;
/// Squared error (of pixels) a bit must save, in steps squared.
const lambda_share = 0.03;
/// What an error in chroma weighs beside one in luma: each sample colours four pixels.
const chroma_weight = 4;
/// Modes of a 4 × 4 block tried whole, of the ten.
const tries = 3;

/// The steps of a segment, first coefficient and others, and what a bit is worth in it.
const Quantizer = struct {
    luma: block.Steps,
    means: block.Steps,
    chroma: block.Steps,
    /// Squared error (of pixels) a bit must save.
    lambda: f32,

    fn of(index: u8) Quantizer {
        const dc = tables.dc_step[index];
        const ac = tables.ac_step[index];
        const step: f32 = @floatFromInt(ac);
        return .{
            .luma = .of(dc, ac),
            .means = .of(dc * 2, @max(8, @as(u32, ac) * 155 / 100)),
            .chroma = .of(@min(dc, 132), ac),
            .lambda = step * step * lambda_share,
        };
    }
};

// --- The work.

const Survey = struct {
    borders: Borders,
    counts: bits.Counts = .{},
    /// Bits the modes take.
    modes: f64 = 0,

    fn start(s: *Survey) void {
        s.counts = .{};
        s.modes = 0;
    }
};

const Part = struct {
    counts: bits.Counts = .{},
    room: usize = 0,
    out: []u8 = &.{},
    len: usize = 0,
};

/// What is known to the left, along a row.
const Left = struct {
    y: [16]u8 = @splat(129),
    u: [8]u8 = @splat(129),
    v: [8]u8 = @splat(129),
    /// The pixel above the left column.
    y_corner: u8,
    u_corner: u8,
    v_corner: u8,
    modes: [4]block.Mode = @splat(.dc),
    edge: Edge = .{},
};

pub const Job = struct {
    raster: Raster,
    source: Planes,
    macros: []Macro,
    /// Macroblocks done in each row.
    reached: []std.atomic.Value(u32),
    borders: Borders,
    segments: Segments = undefined,
    costs: bits.Costs = undefined,
    /// What a bit of the modes costs beside one of the coefficients: more than 1 when their room
    /// runs out.
    mode_weight: f32 = 1,
    surveys: []Survey = &.{},
    survey_every: usize = 1,
    parts: []Part = &.{},
    probabilities: tables.Probabilities = undefined,
    rebuilt: ?*Planes = null,
    next: std.atomic.Value(usize) = .init(0),

    /// The modes at their least: whole macroblocks of one kind.
    fn plain(job: *const Job) bool {
        return job.mode_weight > 200;
    }

    fn fewerModes(job: *Job, by: f32) void {
        job.mode_weight *= by;
        // Nor segments then, which take bits of their own.
        if (job.plain()) {
            job.segments.away = @splat(0);
            job.segments.requantize(job.segments.base);
        }
    }

    // Colour conversion, and how busy each macroblock is.

    fn convert(job: *Job, begin: usize, end: usize) void {
        for (begin..end) |row| {
            switch (job.raster.channels) {
                .grey => job.greyRow(row),
                else => job.colourRow(row),
            }
            const stride = job.source.yStride();
            for (0..job.source.columns) |x| {
                job.macros[row * job.source.columns + x].activity = activityOf(job.source.y[row * 16 * stride + x * 16 ..], stride);
            }
        }
    }

    fn colourRow(job: *Job, row: usize) void {
        const r = job.raster;
        const src = r.samples.@"8";
        const width: usize = r.width;
        const stride = job.source.yStride();
        const half = job.source.chromaStride();
        for (0..8) |pair| {
            const y0 = row * 16 + pair * 2;
            const top = src[@min(y0, r.height - 1) * width * 3 ..][0 .. width * 3];
            const bottom = src[@min(y0 + 1, r.height - 1) * width * 3 ..][0 .. width * 3];
            const out0 = job.source.y[y0 * stride ..][0..stride];
            const out1 = job.source.y[(y0 + 1) * stride ..][0..stride];
            const out_u = job.source.u[(row * 8 + pair) * half ..][0..half];
            const out_v = job.source.v[(row * 8 + pair) * half ..][0..half];
            var x: usize = 0;
            while (x < stride) : (x += 16) {
                const a = pixels16(top, width, x);
                const b = pixels16(bottom, width, x);
                out0[x..][0..16].* = lumaOf(a);
                out1[x..][0..16].* = lumaOf(b);
                var sum: [3]@Vector(8, i32) = undefined;
                for (&sum, a, b) |*s, p, q| {
                    const both = p + q;
                    s.* = @shuffle(i32, both, undefined, [8]i32{ 0, 2, 4, 6, 8, 10, 12, 14 }) + @shuffle(i32, both, undefined, [8]i32{ 1, 3, 5, 7, 9, 11, 13, 15 });
                }
                out_u[x / 2 ..][0..8].* = chromaOf(sum, u_of);
                out_v[x / 2 ..][0..8].* = chromaOf(sum, v_of);
            }
        }
    }

    fn greyRow(job: *Job, row: usize) void {
        const r = job.raster;
        const src = r.samples.@"8";
        const width: usize = r.width;
        const stride = job.source.yStride();
        const half = job.source.chromaStride();
        for (0..16) |i| {
            const line = src[@min(row * 16 + i, r.height - 1) * width ..][0..width];
            const out = job.source.y[(row * 16 + i) * stride ..][0..stride];
            for (out, 0..) |*o, x| o.* = @intCast((@as(i32, line[@min(x, width - 1)]) * fixed(219.0 / 255.0) + 16 * one + one / 2) >> 16);
        }
        @memset(job.source.u[row * 8 * half ..][0 .. 8 * half], 128);
        @memset(job.source.v[row * 8 * half ..][0 .. 8 * half], 128);
    }

    // The survey.

    fn survey(job: *Job, worker: usize) void {
        const s = &job.surveys[worker];
        while (true) {
            const row = job.next.fetchAdd(1, .monotonic) * job.survey_every;
            if (row >= job.source.rows) return;
            s.borders.start();
            if (row > 0) {
                const stride = job.source.yStride();
                const half = job.source.chromaStride();
                @memcpy(s.borders.y, job.source.y[(row * 16 - 1) * stride ..][0..stride]);
                @memcpy(s.borders.u, job.source.u[(row * 8 - 1) * half ..][0..half]);
                @memcpy(s.borders.v, job.source.v[(row * 8 - 1) * half ..][0..half]);
            }
            var left = firstLeft(row);
            for (0..job.source.columns) |x| {
                const m = &job.macros[row * job.source.columns + x];
                const above = s.borders.edges[x];
                const beside = left.edge;
                s.modes += job.macro(&s.borders, &left, x, row);
                if (!m.empty) putMacro(&s.counts, m, above, beside);
            }
        }
    }

    // The rows, each two macroblocks behind the one above.

    fn code(job: *Job, _: usize) void {
        const columns = job.source.columns;
        while (true) {
            // Whoever takes a row, the one above is taken by a thread already at work: it ends.
            const row = job.next.fetchAdd(1, .monotonic);
            if (row >= job.source.rows) return;
            var left = firstLeft(row);
            var ready: usize = if (row == 0) columns else 0;
            for (0..columns) |x| {
                const need = @min(x + 2, columns);
                var spins: u32 = 0;
                while (ready < need) : (spins +|= 1) {
                    ready = job.reached[row - 1].load(.acquire);
                    if (ready >= need) break;
                    if (spins < 200) std.atomic.spinLoopHint() else std.Thread.yield() catch {};
                }
                _ = job.macro(&job.borders, &left, x, row);
                job.reached[row].store(@intCast(x + 1), .release);
            }
        }
    }

    fn firstLeft(row: usize) Left {
        const corner: u8 = if (row == 0) 127 else 129;
        return .{ .y_corner = corner, .u_corner = corner, .v_corner = corner };
    }

    /// Chooses how the macroblock at (`x`, `row`) is written, and moves the borders on. Returns
    /// the bits its modes take.
    fn macro(job: *Job, borders: *Borders, left: *Left, x: usize, row: usize) f32 {
        const stride = job.source.yStride();
        const half = job.source.chromaStride();
        const m = &job.macros[row * job.source.columns + x];
        const q = &job.segments.quantizers[m.segment];
        const above = borders.edges[x];

        var y_source: [256]u8 = undefined;
        for (0..16) |i| y_source[i * 16 ..][0..16].* = job.source.y[(row * 16 + i) * stride + x * 16 ..][0..16].*;
        var chroma_source: [2][64]u8 = undefined;
        for (0..8) |i| {
            chroma_source[0][i * 8 ..][0..8].* = job.source.u[(row * 8 + i) * half + x * 8 ..][0..8].*;
            chroma_source[1][i * 8 ..][0..8].* = job.source.v[(row * 8 + i) * half + x * 8 ..][0..8].*;
        }

        // Luma whole.
        var whole: Whole = .{ .score = std.math.inf(f32) };
        const top_y = borders.y[x * 16 ..][0..16];
        const plain_modes = job.plain();
        for ([_]Luma{ .dc, .vertical, .horizontal, .true_motion }) |mode| {
            if (plain_modes and mode != .dc) break;
            // Nothing to copy from outside the picture.
            if (mode == .vertical and row == 0 or mode == .horizontal and x == 0) continue;
            var predicted: [256]u8 = undefined;
            predict(16, mode, top_y, &left.y, left.y_corner, x > 0, row > 0, &predicted);
            const tried = Whole.of(job, q, &y_source, &predicted, mode, above, left.edge, bits.lumaBits(mode) * job.mode_weight, whole.score);
            if (tried.score < whole.score) whole = tried;
        }

        // Luma by blocks.
        var around: [8]block.Mode = undefined;
        around[0..4].* = borders.modes[x * 4 ..][0..4].*;
        around[4..8].* = left.modes;
        var right_of: [4]u8 = undefined;
        if (row == 0) right_of = @splat(127) else if (x + 1 < job.source.columns) right_of = borders.y[x * 16 + 16 ..][0..4].* else right_of = @splat(top_y[15]);
        var parts: Blocks = undefined;
        const by_blocks = !plain_modes and parts.choose(job, q, &y_source, top_y, &right_of, left, above, left.edge, &around, whole.score);

        var below: Edge = above;
        var right: Edge = left.edge;
        var mode_bits: f32 = undefined;
        var y_new: *const [256]u8 = undefined;
        var filled: u16 = undefined;
        if (by_blocks) {
            m.luma = .blocks;
            m.modes = parts.modes;
            m.levels[0..16].* = parts.levels;
            m.levels[24] = @splat(0);
            y_new = &parts.rebuilt;
            filled = parts.filled;
            mode_bits = parts.mode_bits;
            borders.modes[x * 4 ..][0..4].* = parts.modes[12..16].*;
            for (0..4) |i| left.modes[i] = parts.modes[i * 4 + 3];
        } else {
            m.luma = whole.mode;
            m.levels[0..16].* = whole.levels;
            m.levels[24] = whole.means;
            y_new = &whole.rebuilt;
            filled = whole.filled;
            mode_bits = bits.lumaBits(whole.mode);
            m.modes = @splat(whole.mode.asBlock());
            borders.modes[x * 4 ..][0..4].* = @splat(whole.mode.asBlock());
            left.modes = @splat(whole.mode.asBlock());
            below.means = @intFromBool(whole.means_filled);
            right.means = below.means;
        }
        below.luma = @intCast(filled >> 12);
        right.luma = 0;
        for (0..4) |i| right.luma |= @as(u4, @intCast(filled >> @intCast(i * 4 + 3) & 1)) << @intCast(i);

        // Chroma.
        var chroma: Chroma = .{ .score = std.math.inf(f32) };
        const top_u = borders.u[x * 8 ..][0..8];
        const top_v = borders.v[x * 8 ..][0..8];
        for ([_]Luma{ .dc, .vertical, .horizontal, .true_motion }) |mode| {
            if (plain_modes and mode != .dc) break;
            if (mode == .vertical and row == 0 or mode == .horizontal and x == 0) continue;
            var predicted: [2][64]u8 = undefined;
            predict(8, mode, top_u, &left.u, left.u_corner, x > 0, row > 0, &predicted[0]);
            predict(8, mode, top_v, &left.v, left.v_corner, x > 0, row > 0, &predicted[1]);
            const tried = Chroma.of(job, q, &chroma_source, &predicted, mode, above, left.edge, bits.chromaBits(mode) * job.mode_weight, chroma.score);
            if (tried.score < chroma.score) chroma = tried;
        }
        m.chroma = chroma.mode;
        m.levels[16..24].* = chroma.levels;
        mode_bits += bits.chromaBits(chroma.mode);
        const f = chroma.filled;
        below.u = @intCast(f >> 2 & 3);
        below.v = @intCast(f >> 6 & 3);
        right.u = @intCast((f >> 1 & 1) | (f >> 3 & 1) << 1);
        right.v = @intCast((f >> 5 & 1) | (f >> 7 & 1) << 1);

        m.empty = filled == 0 and f == 0 and (by_blocks or !whole.means_filled);
        m.below = below;
        m.right = right;
        borders.edges[x] = below;
        left.edge = right;

        // The borders of the next macroblocks: the row above keeps nothing they still need.
        left.y_corner = top_y[15];
        left.u_corner = top_u[7];
        left.v_corner = top_v[7];
        top_y.* = y_new[240..256].*;
        for (0..16) |i| left.y[i] = y_new[i * 16 + 15];
        top_u.* = chroma.rebuilt[0][56..64].*;
        top_v.* = chroma.rebuilt[1][56..64].*;
        for (0..8) |i| {
            left.u[i] = chroma.rebuilt[0][i * 8 + 7];
            left.v[i] = chroma.rebuilt[1][i * 8 + 7];
        }
        if (job.rebuilt) |out| {
            for (0..16) |i| out.y[(row * 16 + i) * stride + x * 16 ..][0..16].* = y_new[i * 16 ..][0..16].*;
            for (0..8) |i| {
                out.u[(row * 8 + i) * half + x * 8 ..][0..8].* = chroma.rebuilt[0][i * 8 ..][0..8].*;
                out.v[(row * 8 + i) * half + x * 8 ..][0..8].* = chroma.rebuilt[1][i * 8 ..][0..8].*;
            }
        }
        // Whole or by blocks, the segment and the flag of an empty one: about 2 bits.
        return mode_bits + 2;
    }

    // The coefficients: counted, then written, each partition taking its rows in turn.

    fn count(job: *Job, _: usize) void {
        while (true) {
            const p = job.next.fetchAdd(1, .monotonic);
            if (p >= job.parts.len) return;
            job.putPart(&job.parts[p].counts, p);
        }
    }

    fn write(job: *Job, _: usize) void {
        while (true) {
            const p = job.next.fetchAdd(1, .monotonic);
            if (p >= job.parts.len) return;
            const part = &job.parts[p];
            var w: bits.Writer = .{ .out = part.out, .probabilities = &job.probabilities };
            job.putPart(&w, p);
            part.len = w.finish();
        }
    }

    fn putPart(job: *Job, sink: anytype, p: usize) void {
        const columns = job.source.columns;
        var row = p;
        while (row < job.source.rows) : (row += job.parts.len) {
            var left: Edge = .{};
            for (0..columns) |x| {
                const m = &job.macros[row * columns + x];
                const above: Edge = if (row > 0) job.macros[(row - 1) * columns + x].below else .{};
                if (!m.empty) putMacro(sink, m, above, left);
                left = m.right;
            }
        }
    }
};

/// The coefficients of a macroblock that has some.
fn putMacro(sink: anytype, m: *const Macro, above: Edge, left: Edge) void {
    var kind: bits.Kind = .whole;
    if (m.luma != .blocks) {
        _ = sink.block(.means, @as(u2, above.means) + left.means, &m.levels[24]);
        kind = .after_means;
    } else kind = .whole;
    var a: [4]u1 = @bitCast(above.luma);
    var l: [4]u1 = @bitCast(left.luma);
    for (0..16) |i| {
        const some = sink.block(kind, @as(u2, a[i % 4]) + l[i / 4], &m.levels[i]);
        a[i % 4] = @intFromBool(some);
        l[i / 4] = @intFromBool(some);
    }
    for ([2]u2{ above.u, above.v }, [2]u2{ left.u, left.v }, 0..) |up, side, c| {
        var ca: [2]u1 = @bitCast(up);
        var cl: [2]u1 = @bitCast(side);
        for (0..4) |i| {
            const some = sink.block(.chroma, @as(u2, ca[i % 2]) + cl[i / 2], &m.levels[16 + c * 4 + i]);
            ca[i % 2] = @intFromBool(some);
            cl[i / 2] = @intFromBool(some);
        }
    }
}

// --- One way to write a macroblock's luma, or its chroma.

const Whole = struct {
    score: f32,
    mode: Luma = .dc,
    levels: [16][16]i16 = undefined,
    means: [16]i16 = undefined,
    filled: u16 = 0,
    means_filled: bool = false,
    rebuilt: [256]u8 = undefined,

    fn of(job: *const Job, q: *const Quantizer, source: *const [256]u8, predicted: *const [256]u8, mode: Luma, above: Edge, left: Edge, mode_bits: f32, best: f32) Whole {
        var w: Whole = .{ .score = q.lambda * mode_bits, .mode = mode };
        var coefficients: [16]block.Coefficients = undefined;
        var means: [16]f32 = undefined;
        for (0..16) |i| {
            coefficients[i] = block.forward(block.difference(16, source, predicted, i));
            means[i] = coefficients[i][0];
        }
        const m = block.forwardMeans(means);
        var values: [25][16]i32 = undefined;
        // An error in a mean's coefficient is spread over the macroblock: a quarter of a block's.
        const coded = block.quantize(&job.costs, .means, @as(u2, above.means) + left.means, &m, &q.means, 1.0 / 16.0, q.lambda, &w.means, &values[24]);
        w.means_filled = coded.filled;
        w.score += coded.score;
        var a: [4]u1 = @bitCast(above.luma);
        var l: [4]u1 = @bitCast(left.luma);
        for (0..16) |i| {
            const c = block.quantize(&job.costs, .after_means, @as(u2, a[i % 4]) + l[i / 4], &coefficients[i], &q.luma, 1.0 / 4.0, q.lambda, &w.levels[i], &values[i]);
            a[i % 4] = @intFromBool(c.filled);
            l[i / 4] = @intFromBool(c.filled);
            w.filled |= @as(u16, @intFromBool(c.filled)) << @intCast(i);
            w.score += c.score;
            if (w.score >= best) return w;
        }
        const dc = block.inverseMeans(&values[24]);
        for (0..16) |i| {
            values[i][0] = dc[i];
            block.rebuild(16, predicted, &values[i], i, &w.rebuilt);
        }
        return w;
    }
};

const Blocks = struct {
    modes: [16]block.Mode,
    levels: [16][16]i16,
    filled: u16,
    mode_bits: f32,
    rebuilt: [256]u8,

    /// Whether 16 blocks each with its mode score less than `best`; if so, `b` is them.
    fn choose(b: *Blocks, job: *const Job, q: *const Quantizer, source: *const [256]u8, top: *const [16]u8, right_of: *const [4]u8, left: *const Left, above_edge: Edge, left_edge: Edge, around: *const [8]block.Mode, best: f32) bool {
        b.filled = 0;
        b.mode_bits = bits.lumaBits(.blocks);
        var score = q.lambda * b.mode_bits * job.mode_weight;
        // A difference of all pixels weighs as its square's root would.
        const guess_lambda = @sqrt(q.lambda) * job.mode_weight * 1.5;
        var a: [4]u1 = @bitCast(above_edge.luma);
        var l: [4]u1 = @bitCast(left_edge.luma);
        for (0..16) |i| {
            const bx = i % 4;
            const by = i / 4;
            // The pixels around it: up the left side, the corner, then along the top.
            var edge: [13]u8 = undefined;
            for (0..4) |k| edge[3 - k] = if (bx == 0) left.y[by * 4 + k] else b.rebuilt[(by * 4 + k) * 16 + bx * 4 - 1];
            edge[4] = if (by == 0) (if (bx == 0) left.y_corner else top[bx * 4 - 1]) else if (bx == 0) left.y[by * 4 - 1] else b.rebuilt[(by * 4 - 1) * 16 + bx * 4 - 1];
            const line: *const [16]u8 = if (by == 0) top else b.rebuilt[(by * 4 - 1) * 16 ..][0..16];
            edge[5..9].* = line[bx * 4 ..][0..4].*;
            edge[9..13].* = if (bx == 3) right_of.* else line[bx * 4 + 4 ..][0..4].*;

            const mode_bits = bits.blockBits(if (by == 0) around[bx] else b.modes[i - 4], if (bx == 0) around[4 + by] else b.modes[i - 1]);
            const pixels = block.at(16, source, i);
            const context = @as(u2, a[bx]) + l[by];
            var found: f32 = std.math.inf(f32);
            var predicted: [16]u8 = undefined;
            var values: [16]i32 = undefined;
            var some = false;
            // Only the likeliest are tried whole: the least difference, their bits weighed in.
            var guesses: [10]block.Prediction = undefined;
            block.predictAll(&edge, &guesses);
            var likely: [10]f32 = undefined;
            for (&likely, &guesses, mode_bits) |*o, *p, n| o.* = block.distance(pixels, p.*) + guess_lambda * n;
            for (0..tries) |_| {
                var least: usize = 0;
                for (likely[1..], 1..) |v, k| if (v < likely[least]) {
                    least = k;
                };
                likely[least] = std.math.inf(f32);
                const mode: block.Mode = @fromBackingInt(@as(u8, @intCast(least)));
                const mode_score = q.lambda * job.mode_weight * mode_bits[least];
                if (mode_score >= found) continue;
                const p = guesses[least];
                const coefficients = block.forward(@as(@Vector(16, i16), pixels) - @as(@Vector(16, i16), @as(@Vector(16, u8), p)));
                var levels: [16]i16 = undefined;
                var v: [16]i32 = undefined;
                const c = block.quantize(&job.costs, .whole, context, &coefficients, &q.luma, 1.0 / 4.0, q.lambda, &levels, &v);
                const s = c.score + mode_score;
                if (s < found) {
                    found = s;
                    predicted = p;
                    values = v;
                    some = c.filled;
                    b.modes[i] = mode;
                    b.levels[i] = levels;
                }
            }
            score += found;
            if (score >= best) return false;
            b.mode_bits += mode_bits[@backingInt(b.modes[i])];
            a[bx] = @intFromBool(some);
            l[by] = @intFromBool(some);
            b.filled |= @as(u16, @intFromBool(some)) << @intCast(i);
            const new = block.inverse(&predicted, &values);
            for (0..4) |k| b.rebuilt[(by * 4 + k) * 16 + bx * 4 ..][0..4].* = new[k * 4 ..][0..4].*;
        }
        return true;
    }
};

const Chroma = struct {
    score: f32,
    mode: Luma = .dc,
    levels: [8][16]i16 = undefined,
    filled: u8 = 0,
    rebuilt: [2][64]u8 = undefined,

    fn of(job: *const Job, q: *const Quantizer, source: *const [2][64]u8, predicted: *const [2][64]u8, mode: Luma, above: Edge, left: Edge, mode_bits: f32, best: f32) Chroma {
        var w: Chroma = .{ .score = q.lambda / chroma_weight * mode_bits, .mode = mode };
        var values: [8][16]i32 = undefined;
        for ([2]u2{ above.u, above.v }, [2]u2{ left.u, left.v }, 0..) |up, side, c| {
            var a: [2]u1 = @bitCast(up);
            var l: [2]u1 = @bitCast(side);
            for (0..4) |i| {
                const n = c * 4 + i;
                const coefficients = block.forward(block.difference(8, &source[c], &predicted[c], i));
                const coded = block.quantize(&job.costs, .chroma, @as(u2, a[i % 2]) + l[i / 2], &coefficients, &q.chroma, 1.0 / 4.0, q.lambda / chroma_weight, &w.levels[n], &values[n]);
                a[i % 2] = @intFromBool(coded.filled);
                l[i / 2] = @intFromBool(coded.filled);
                w.filled |= @as(u8, @intFromBool(coded.filled)) << @intCast(n);
                w.score += coded.score;
            }
            if (w.score >= best) return w;
        }
        for (0..8) |n| block.rebuild(8, &predicted[n / 4], &values[n], n % 4, &w.rebuilt[n / 4]);
        return w;
    }
};

/// The prediction of a whole `side` × `side` square.
fn predict(comptime side: usize, mode: Luma, top: *const [side]u8, left: *const [side]u8, corner: u8, has_left: bool, has_top: bool, out: *[side * side]u8) void {
    switch (mode) {
        .dc => {
            var sum: u32 = 0;
            if (has_top) for (top) |v| {
                sum += v;
            };
            if (has_left) for (left) |v| {
                sum += v;
            };
            const n = side * (@as(u32, @intFromBool(has_top)) + @intFromBool(has_left));
            @memset(out, if (n == 0) 128 else @intCast((sum + n / 2) / n));
        },
        .vertical => for (0..side) |y| {
            out[y * side ..][0..side].* = top.*;
        },
        .horizontal => for (0..side) |y| @memset(out[y * side ..][0..side], left[y]),
        .true_motion => {
            const V = @Vector(side, i16);
            const across = @as(V, @as(@Vector(side, u8), top.*)) - @as(V, @splat(corner));
            for (0..side) |y| {
                const v = @max(@as(V, @splat(0)), @min(@as(V, @splat(255)), across + @as(V, @splat(left[y]))));
                out[y * side ..][0..side].* = @as(@Vector(side, u8), @intCast(v));
            }
        },
        .blocks => unreachable,
    }
}

/// 16 pixels from `x` on, a vector for each channel, the last one repeated past the width.
fn pixels16(line: []const u8, width: usize, x: usize) [3]@Vector(16, i32) {
    var chunk: [48]u8 = undefined;
    if (x + 16 <= width) {
        chunk = line[x * 3 ..][0..48].*;
    } else for (0..16) |i| {
        chunk[i * 3 ..][0..3].* = line[@min(x + i, width - 1) * 3 ..][0..3].*;
    }
    const v: @Vector(48, u8) = chunk;
    var out: [3]@Vector(16, i32) = undefined;
    inline for (0..3) |c| {
        comptime var mask: [16]i32 = undefined;
        inline for (0..16) |i| mask[i] = i * 3 + c;
        out[c] = @as(@Vector(16, u8), @shuffle(u8, v, undefined, mask));
    }
    return out;
}

fn lumaOf(p: [3]@Vector(16, i32)) [16]u8 {
    const V = @Vector(16, i32);
    const sum = p[0] * @as(V, @splat(luma_of[0])) + p[1] * @as(V, @splat(luma_of[1])) + p[2] * @as(V, @splat(luma_of[2])) + @as(V, @splat(16 * one + one / 2));
    return @as(@Vector(16, u8), @intCast(sum >> @splat(16)));
}

/// From the sums of four pixels.
fn chromaOf(sum: [3]@Vector(8, i32), of: [3]i32) [8]u8 {
    const V = @Vector(8, i32);
    const v = sum[0] * @as(V, @splat(of[0])) + sum[1] * @as(V, @splat(of[1])) + sum[2] * @as(V, @splat(of[2])) + @as(V, @splat(4 * (128 * one + one / 2)));
    return @as(@Vector(8, u8), @intCast(v >> @splat(18)));
}

/// How busy a macroblock is: the variance of its quietest quarter, so that one with a smooth part
/// counts as smooth.
fn activityOf(luma: []const u8, stride: usize) f32 {
    var least: f32 = std.math.inf(f32);
    for (0..4) |k| {
        var sum: @Vector(8, u32) = @splat(0);
        var squares: @Vector(8, u32) = @splat(0);
        for (0..8) |i| {
            const v: @Vector(8, u32) = @as(@Vector(8, u8), luma[(k / 2 * 8 + i) * stride + k % 2 * 8 ..][0..8].*);
            sum += v;
            squares += v * v;
        }
        const s: f32 = @floatFromInt(@reduce(.Add, sum));
        const sq: f32 = @floatFromInt(@reduce(.Add, squares));
        least = @min(least, sq - s * s / 64);
    }
    return least / 64;
}

// --- What comes before the coefficients.

const Head = struct {
    index: u8,
    segmented: bool,
    segment_split: [3]u8,
    /// The probability that a macroblock is not empty; null when none is.
    full: ?u8,

    fn of(job: *const Job, index: u8) Head {
        var in: [4]u64 = @splat(0);
        var empty: u64 = 0;
        for (job.macros) |*m| {
            in[m.segment] += 1;
            empty += @intFromBool(m.empty);
        }
        return .{
            .index = index,
            .segmented = job.segments.differ(),
            .segment_split = .{ bits.probability(in[0] + in[1], in[2] + in[3]), bits.probability(in[0], in[1]), bits.probability(in[2], in[3]) },
            .full = if (empty == 0) null else bits.probability(job.macros.len - empty, empty),
        };
    }

    fn write(h: Head, w: anytype, job: *const Job) void {
        w.number(1, 0); // the only colour space
        w.number(1, 0); // values past the range are clipped by the reader
        w.flag(h.segmented);
        if (h.segmented) {
            w.flag(true); // which segment each macroblock is of
            w.flag(true); // what the segments are
            w.flag(true); // in values of their own
            for (job.segments.index) |i| {
                w.flag(true);
                w.number(7, i);
                w.flag(false);
            }
            for (0..4) |k| {
                w.flag(true);
                w.number(6, job.segments.filter(k));
                w.flag(false);
            }
            for (h.segment_split) |p| {
                w.flag(true);
                w.number(8, p);
            }
        }
        w.number(1, 0); // the normal loop filter
        // Not the first segment's: at 0 a reader filters nothing, whatever the segments say.
        w.number(6, job.segments.strongest());
        w.number(3, 0); // sharpness
        w.flag(false); // the filter the same for every mode
        w.number(2, std.math.log2_int(usize, job.parts.len));
        w.number(7, if (h.segmented) h.index else job.segments.index[0]);
        for (0..5) |_| w.flag(false); // no steps of their own for means and chroma
        w.flag(false); // probabilities for this frame only
        for (0..4) |t| for (0..8) |b| for (0..3) |c| for (0..11) |n| {
            const p = job.probabilities[t][b][c][n];
            const changed = p != tables.start[t][b][c][n];
            w.bit(tables.update[t][b][c][n], changed);
            if (changed) w.number(8, p);
        };
        w.flag(h.full != null);
        if (h.full) |p| w.number(8, p);

        const columns = job.source.columns;
        for (job.macros, 0..) |*m, i| {
            if (h.segmented) {
                w.bit(h.segment_split[0], m.segment >= 2);
                w.bit(h.segment_split[1 + @as(usize, m.segment / 2)], m.segment % 2 == 1);
            }
            if (h.full) |p| w.bit(p, m.empty);
            bits.putLuma(w, m.luma);
            if (m.luma == .blocks) for (0..16) |k| {
                const above: block.Mode = if (k >= 4) m.modes[k - 4] else if (i >= columns) job.macros[i - columns].modes[k + 12] else .dc;
                const left: block.Mode = if (k % 4 > 0) m.modes[k - 1] else if (i % columns > 0) job.macros[i - 1].modes[k + 3] else .dc;
                bits.putBlockMode(w, above, left, m.modes[k]);
            };
            bits.putChroma(w, m.chroma);
        }
    }
};

test {
    _ = @import("tests/vp8_test.zig");
}
