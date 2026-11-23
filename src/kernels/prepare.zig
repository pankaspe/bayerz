//! Raw prepare: the sensor's integer samples become linear light in f32, 0 at the black level
//! and 1 at the white level, over the area that saw light. Nothing is clipped: a site below
//! black (noise) stays negative, one above white (a clipped highlight) stays above 1, because
//! later stages look for exactly those.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const SensorImage = raw.SensorImage;
const Cfa = SensorImage.Cfa;
const Rect = core.Rect;

/// A one-channel f32 image still behind its colour filter array.
pub const Mosaic = struct {
    width: u32,
    height: u32,
    /// `width * height` values, row by row. Owned.
    samples: []f32,
    /// The pattern as seen from this image's top-left corner.
    cfa: Cfa,

    pub fn deinit(m: *Mosaic, gpa: Allocator) void {
        gpa.free(m.samples);
        m.* = undefined;
    }

    pub fn row(m: Mosaic, y: u32) []f32 {
        const n: usize = m.width;
        return m.samples[y * n ..][0..n];
    }
};

pub const Error = error{
    /// The image breaks a promise of `SensorImage` (see `validate`), or a white level is not
    /// above its black level.
    InvalidData,
    /// Samples that are not behind a colour filter array (linear raw): not handled yet.
    NotMosaic,
    /// `area` is empty or outside the active area.
    OutOfBounds,
    Canceled,
} || Allocator.Error;

/// The samples of `image` within `area` (a part of its active area), normalised. The black
/// level pattern counts from the active area's corner, whatever `area` is.
pub fn normalize(gpa: Allocator, io: std.Io, image: SensorImage, area: Rect) Error!Mosaic {
    if (area.isEmpty() or area.area() > core.limits.max_pixels) return error.OutOfBounds;
    const samples = try gpa.alloc(f32, @intCast(area.area()));
    errdefer gpa.free(samples);
    const cfa = try normalizeInto(gpa, io, image, area, samples);
    return .{ .width = area.width, .height = area.height, .samples = samples, .cfa = cfa };
}

/// One normalised site: `v` is the raw sample as a float. Both the CPU's scalar path and the GPU
/// entry point use it.
pub inline fn site(v: f32, black: f32, scale: f32) f32 {
    return (v - black) * scale;
}

/// What the GPU entry point receives as push constants (one invocation per site of the area).
pub const Push = extern struct {
    /// The area's size.
    width: u32,
    height: u32,
    /// The width of the whole image the samples are in.
    stride: u32,
    /// Where the area starts in the image, and where the active area does.
    area_x: u32,
    area_y: u32,
    active_x: u32,
    active_y: u32,
    /// The black pattern: `rows` × `columns` levels.
    rows: u32,
    columns: u32,
    /// Offsets into the parameters of the deltas per column and per row, or `no_deltas`.
    delta_h: u32,
    delta_v: u32,
};

pub const no_deltas: u32 = std.math.maxInt(u32);

/// What the GPU needs to normalise `area` of `image`: the push constants, and the parameter
/// array they point into (levels, scales, then the column and row deltas), in `gpa`.
pub const GpuInputs = struct {
    push: Push,
    params: []f32,
};

pub fn gpuInputs(gpa: Allocator, image: SensorImage, area: Rect) Error!GpuInputs {
    try image.validate(null);
    if (image.cfa == null or image.channels != 1) return error.NotMosaic;
    if (area.isEmpty() or !image.active_area.contains(area)) return error.OutOfBounds;
    const have_levels = image.black.levels.len != 0;
    const levels: []const f32 = if (have_levels) image.black.levels else &[_]f32{0};
    const dh = image.black.delta_h;
    const dv = image.black.delta_v;
    const params = try gpa.alloc(f32, 2 * levels.len + dh.len + dv.len);
    errdefer gpa.free(params);
    @memcpy(params[0..levels.len], levels);
    for (params[levels.len..][0..levels.len], levels) |*s, level| {
        const span = image.white[0] - level;
        if (!(span > 0)) return error.InvalidData;
        s.* = 1 / span;
    }
    @memcpy(params[2 * levels.len ..][0..dh.len], dh);
    @memcpy(params[2 * levels.len + dh.len ..][0..dv.len], dv);
    return .{
        .push = .{
            .width = area.width,
            .height = area.height,
            .stride = image.width,
            .area_x = area.x,
            .area_y = area.y,
            .active_x = image.active_area.x,
            .active_y = image.active_area.y,
            .rows = if (have_levels) image.black.rows else 1,
            .columns = if (have_levels) image.black.columns else 1,
            .delta_h = if (dh.len != 0) @intCast(2 * levels.len) else no_deltas,
            .delta_v = if (dv.len != 0) @intCast(2 * levels.len + dh.len) else no_deltas,
        },
        .params = params,
    };
}

/// `normalize` into `out`, which must hold exactly `area.area()` values (a buffer kept from
/// one frame to the next costs no page faults). Returns the pattern as seen from `area`.
pub fn normalizeInto(gpa: Allocator, io: std.Io, image: SensorImage, area: Rect, out: []f32) Error!Cfa {
    try image.validate(null);
    const cfa = image.cfa orelse return error.NotMosaic;
    if (image.channels != 1) return error.NotMosaic;
    if (area.isEmpty() or !image.active_area.contains(area) or out.len != area.area()) return error.OutOfBounds;

    // One scale per site of the black pattern: 1 / (white - black).
    const have_levels = image.black.levels.len != 0;
    const levels: []const f32 = if (have_levels) image.black.levels else &[_]f32{0};
    const scale = try gpa.alloc(f32, levels.len);
    defer gpa.free(scale);
    for (scale, levels) |*s, level| {
        const span = image.white[0] - level;
        if (!(span > 0)) return error.InvalidData;
        s.* = 1 / span;
    }

    const ctx: Context = .{
        .image = &image,
        .area = area,
        .levels = levels,
        .scale = scale,
        .rows = if (have_levels) image.black.rows else 1,
        .columns = if (have_levels) image.black.columns else 1,
        .out = out,
    };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), area.height, 16);
    try core.parallel.forRange(io, area.height, grain, &ctx, band);
    return cfa.shifted(area.x, area.y);
}

const Context = struct {
    image: *const SensorImage,
    area: Rect,
    levels: []const f32,
    scale: []const f32,
    rows: usize,
    columns: usize,
    out: []f32,
};

fn band(c: *const Context, begin: usize, end: usize) void {
    // The black pattern's width decides the path: a width that divides the vector width keeps
    // its phase along a row, so a whole vector of levels serves every step.
    switch (c.columns) {
        1 => bandVectors(c, begin, end, 1),
        2 => bandVectors(c, begin, end, 2),
        4 => bandVectors(c, begin, end, 4),
        else => bandScalar(c, begin, end),
    }
}

/// Sites per step of the vector path.
const lanes = 16;

/// One row of the work: the source, the destination, and what the row adds to every black
/// level. Both paths take the same steps in the same order, so they give the same bits.
const Row = struct {
    src: []const u16,
    dst: []f32,
    /// The black pattern's row, as an offset into `levels` and `scale`.
    pattern: usize,
    /// The row delta.
    dv: f32,
    /// The active-area column of the first site.
    first: usize,
};

fn rowOf(c: *const Context, oy: usize) Row {
    const image = c.image;
    const y = c.area.y + oy;
    const ay: usize = y - image.active_area.y;
    const out_width: usize = c.area.width;
    return .{
        .src = image.pixels[y * @as(usize, image.width) + c.area.x ..][0..out_width],
        .dst = c.out[oy * out_width ..][0..out_width],
        .pattern = (ay % c.rows) * c.columns,
        .dv = if (image.black.delta_v.len != 0) image.black.delta_v[ay] else 0,
        .first = c.area.x - image.active_area.x,
    };
}

fn bandScalar(c: *const Context, begin: usize, end: usize) void {
    const delta_h = c.image.black.delta_h;
    for (begin..end) |oy| {
        const r = rowOf(c, oy);
        var phase: usize = r.first % c.columns;
        for (r.src, r.dst, 0..) |v, *o, i| {
            const at = r.pattern + phase;
            var black = c.levels[at] + r.dv;
            if (delta_h.len != 0) black += delta_h[r.first + i];
            o.* = site(@floatFromInt(v), black, c.scale[at]);
            phase += 1;
            if (phase == c.columns) phase = 0;
        }
    }
}

fn bandVectors(c: *const Context, begin: usize, end: usize, comptime columns: usize) void {
    const V = @Vector(lanes, f32);
    const delta_h = c.image.black.delta_h;
    for (begin..end) |oy| {
        const r = rowOf(c, oy);
        const phase = r.first % columns;
        var level: [lanes]f32 = undefined;
        var scale: [lanes]f32 = undefined;
        for (&level, &scale, 0..) |*l, *s, lane| {
            const at = r.pattern + (phase + lane) % columns;
            l.* = c.levels[at] + r.dv;
            s.* = c.scale[at];
        }
        const base: V = level;
        const factor: V = scale;
        var i: usize = 0;
        while (i + lanes <= r.src.len) : (i += lanes) {
            const v: V = @floatFromInt(@as(@Vector(lanes, u16), r.src[i..][0..lanes].*));
            const black = if (delta_h.len != 0) base + @as(V, delta_h[r.first + i ..][0..lanes].*) else base;
            r.dst[i..][0..lanes].* = (v - black) * factor;
        }
        while (i < r.src.len) : (i += 1) {
            const lane = i % lanes;
            var black = level[lane];
            if (delta_h.len != 0) black += delta_h[r.first + i];
            r.dst[i] = (@as(f32, @floatFromInt(r.src[i])) - black) * scale[lane];
        }
    }
}

test {
    _ = @import("tests/prepare_test.zig");
}
