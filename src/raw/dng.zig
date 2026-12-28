//! DNG sensor data: the main raw image (colour filter array or linear raw), uncompressed at 8
//! to 16 bits (packed MSB-first when not 8 or 16) or lossless JPEG, in strips or tiles, through
//! the linearization table. The levels, areas and CFA pattern are read as the file states
//! them; applying them is the development's job. Strips and tiles decode in parallel. The
//! opcodes of lists 1 and 2 are made on the samples here; list 3 is the lens correction's.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const Tiff = @import("Tiff.zig");
const SensorImage = @import("SensorImage.zig");
const ljpeg = @import("ljpeg.zig");
const opcodes = @import("dng_opcodes.zig");

const T = Tiff.tag;

/// Why a DNG's sensor data could not be read.
pub const Error = error{
    /// Not a DNG, or a DNG layout Bayerz does not read (yet).
    Unsupported,
    /// Missing or inconsistent fields, data outside the file, corrupt compressed data.
    InvalidData,
    /// The task group was canceled.
    Canceled,
} || Allocator.Error;

/// PhotometricInterpretation of a colour filter array image.
pub const photometric_cfa = 32803;
/// PhotometricInterpretation of a demosaiced (linear) raw image.
pub const photometric_linear_raw = 34892;

/// Most strips or tiles one image may have.
const max_chunks = 1 << 20;
/// Largest black-level repeat pattern side.
const max_black_repeat = 64;

/// The main raw image of a DNG, as the file describes it. Tables are views of the file.
pub const Raw = struct {
    tiff: Tiff,
    ifd: Tiff.Ifd,
    width: u32,
    height: u32,
    /// Values per pixel: 1 for a CFA, usually 3 for linear raw.
    samples: u8,
    bits: u5,
    compression: Compression,
    /// The colour filter pattern, from the raw area's corner; null for linear raw.
    cfa: ?SensorImage.Cfa,
    /// Stored value → linear value; null for none.
    linearization: ?Tiff.Ints,
    black: Black,
    /// Per sample.
    white: [4]f64,
    /// The photosites that saw light, in sensor pixels.
    active: Area,
    /// The crop the camera meant, within the active area.
    crop: Crop,
    chunks: Chunks,
    /// Opcode lists 1, 2 and 3, each whole and well-formed; null when missing or not.
    opcodes: [3]?[]const u8 = .{ null, null, null },
};

/// Largest opcode list read.
const max_opcode_bytes = 64 << 20;

pub const Compression = enum { none, lossless_jpeg };

/// A rectangle of sensor pixels: rows top..bottom, columns left..right (ends excluded).
pub const Area = struct { top: u32, left: u32, bottom: u32, right: u32 };

/// The default crop, relative to the active area (DNG allows fractions).
pub const Crop = struct { x: f64, y: f64, width: f64, height: f64 };

/// Black levels: a repeating pattern of rows × columns × samples, and optional deltas per
/// column and per row of the active area.
pub const Black = struct {
    rows: u8 = 1,
    columns: u8 = 1,
    /// `rows * columns * samples` values, or one value for all.
    levels: ?Tiff.Reals = null,
    delta_h: ?Tiff.Reals = null,
    delta_v: ?Tiff.Reals = null,

    /// The level at pattern position (`row`, `column`) for sample `s`; 0 when none.
    pub fn level(b: Black, row: u32, column: u32, s: u8, samples: u8) f64 {
        const l = b.levels orelse return 0;
        if (l.len() == 1) return l.get(0);
        return l.get(((row % b.rows) * b.columns + column % b.columns) * samples + s);
    }
};

/// Where the strips or tiles are.
pub const Chunks = struct {
    tiled: bool,
    /// Size of one chunk; a strip is `width` wide.
    width: u32,
    height: u32,
    across: u32,
    down: u32,
    offsets: Tiff.Ints,
    counts: Tiff.Ints,

    /// Number of strips or tiles.
    pub fn count(c: Chunks) usize {
        return @as(usize, c.across) * c.down;
    }

    /// Rows of image chunk `down` covers.
    fn rows(c: Chunks, image_height: u32, down: u32) u32 {
        return @min(c.height, image_height - down * c.height);
    }
};

/// Finds and checks the main raw image of the DNG `t`: everything is validated here, before
/// anything is allocated.
pub fn open(t: Tiff, diag: ?*Diagnostic) Error!Raw {
    const ifd0 = t.ifd(t.first_ifd, diag) catch return error.InvalidData;
    if (ifd0.find(T.dng_version) == null) return fail(error.Unsupported, diag, "not a dng", null);
    var finder: MainFinder = .{};
    _ = t.walk(&finder, .{ .child_tags = &.{T.sub_ifds} }, null);
    const ifd = finder.best orelse return fail(error.Unsupported, diag, "dng without a raw image", null);

    const width = ifd.int(T.image_width) orelse 0;
    const height = ifd.int(T.image_length) orelse 0;
    if (width == 0 or height == 0 or width > limits.max_dimension or height > limits.max_dimension or width * height > limits.max_pixels) {
        // Values may be 64-bit (LONG8): the product only for the reason, saturated.
        Diagnostic.set(diag, .{ .reason = "dng raw size out of limits", .offset = ifd.offset, .value = width *| height });
        return error.InvalidData;
    }
    const cfa = ifd.int(T.photometric) == photometric_cfa;
    const samples = ifd.int(T.samples_per_pixel) orelse 1;
    if (samples == 0 or samples > 4 or (cfa and samples != 1)) return fail(error.Unsupported, diag, "dng samples per pixel not read here", ifd.offset);
    if (width * height * samples > limits.max_samples) return fail(error.InvalidData, diag, "dng raw size out of limits", ifd.offset);

    const bits_list = ifd.ints(T.bits_per_sample, 4) orelse return fail(error.InvalidData, diag, "dng without bits per sample", ifd.offset);
    const bits = bits_list.get(0);
    for (0..bits_list.len()) |k| if (bits_list.get(k) != bits) return fail(error.Unsupported, diag, "dng samples of different depths", ifd.offset);
    if (bits < 1 or bits > 16) return fail(error.Unsupported, diag, "dng samples not 1 to 16 bits", ifd.offset);
    if (ifd.ints(T.sample_format, 4)) |formats| {
        for (0..formats.len()) |k| if (formats.get(k) != 1) return fail(error.Unsupported, diag, "dng samples not unsigned integers", ifd.offset);
    }
    const compression: Compression = switch (ifd.int(T.compression) orelse 1) {
        1 => .none,
        7 => .lossless_jpeg,
        else => return fail(error.Unsupported, diag, "dng compression not read here", ifd.offset),
    };
    if (samples > 1 and (ifd.int(T.planar_configuration) orelse 1) != 1) return fail(error.Unsupported, diag, "dng stored in planes", ifd.offset);

    var raw: Raw = .{
        .tiff = t,
        .ifd = ifd,
        .width = @intCast(width),
        .height = @intCast(height),
        .samples = @intCast(samples),
        .bits = @intCast(bits),
        .compression = compression,
        .cfa = if (cfa) try readCfa(ifd, diag) else null,
        .linearization = ifd.ints(T.linearization_table, 65536),
        .black = .{},
        .white = undefined,
        .active = .{ .top = 0, .left = 0, .bottom = @intCast(height), .right = @intCast(width) },
        .crop = undefined,
        .chunks = try readChunks(ifd, @intCast(width), @intCast(height), diag),
    };
    readAreas(ifd, &raw);
    // The file counts the pattern from the active area's corner, `SensorImage` from the raw area's.
    if (raw.cfa) |*c| c.* = c.shifted(c.width - raw.active.left % c.width, c.height - raw.active.top % c.height);
    readLevels(ifd, &raw);
    for (&raw.opcodes, [_]u16{ T.opcode_list1, T.opcode_list2, T.opcode_list3 }) |*o, list_tag| {
        // Lists belong to the raw IFD; some writers put them in IFD0.
        const bytes = ifd.bytes(list_tag, max_opcode_bytes) orelse ifd0.bytes(list_tag, max_opcode_bytes) orelse continue;
        if (opcodes.check(bytes)) o.* = bytes;
    }
    try checkPlausible(raw, diag);
    return raw;
}

/// Collects the full-resolution CFA or linear raw IFD with the most pixels.
/// Whether the sensor data of a DNG is a mosaic, from its fields alone.
pub fn holdsMosaic(t: Tiff) bool {
    var finder: MainFinder = .{};
    _ = t.walk(&finder, .{ .child_tags = &.{T.sub_ifds} }, null);
    const ifd = finder.best orelse return false;
    return ifd.int(T.photometric) == photometric_cfa;
}

const MainFinder = struct {
    best: ?Tiff.Ifd = null,
    best_area: u64 = 0,

    pub fn visit(f: *MainFinder, ifd: Tiff.Ifd, _: Tiff.Place) void {
        const photometric = ifd.int(T.photometric) orelse return;
        if ((ifd.int(T.new_subfile_type) orelse 0) != 0) return;
        if (photometric != photometric_cfa and photometric != photometric_linear_raw) return;
        const area = (ifd.int(T.image_width) orelse 0) *| (ifd.int(T.image_length) orelse 0);
        if (area > f.best_area) {
            f.best = ifd;
            f.best_area = area;
        }
    }
};

fn readCfa(ifd: Tiff.Ifd, diag: ?*Diagnostic) Error!SensorImage.Cfa {
    const dims = ifd.ints(T.cfa_repeat_pattern_dim, 2) orelse return fail(error.InvalidData, diag, "dng cfa without its pattern size", ifd.offset);
    if (dims.len() != 2) return fail(error.InvalidData, diag, "dng cfa without its pattern size", ifd.offset);
    const h = dims.get(0);
    const w = dims.get(1);
    const max = SensorImage.Cfa.max_sites;
    if (w == 0 or h == 0 or w > max or h > max or w * h > max) return fail(error.InvalidData, diag, "dng cfa pattern size out of limits", ifd.offset);
    const pattern = ifd.ints(T.cfa_pattern, w * h) orelse return fail(error.InvalidData, diag, "dng cfa without its pattern", ifd.offset);
    if (pattern.len() != w * h) return fail(error.InvalidData, diag, "dng cfa pattern of the wrong size", ifd.offset);
    const planes = ifd.ints(T.cfa_plane_color, 8);
    var c: SensorImage.Cfa = .{ .width = @intCast(w), .height = @intCast(h), .colors = @splat(0) };
    for (0..w * h) |k| {
        const index = pattern.get(k);
        const colour = if (planes) |p| (if (index < p.len()) p.get(index) else 7) else (if (index < 3) index else 7);
        if (colour > SensorImage.Cfa.max_color) return fail(error.InvalidData, diag, "dng cfa colour unknown", ifd.offset);
        c.colors[k] = @intCast(colour);
    }
    if ((ifd.int(T.cfa_layout) orelse 1) != 1) return fail(error.Unsupported, diag, "dng cfa not a rectangular grid", ifd.offset);
    return c;
}

fn readAreas(ifd: Tiff.Ifd, raw: *Raw) void {
    if (ifd.ints(T.active_area, 4)) |a| if (a.len() == 4) {
        const top = a.get(0);
        const left = a.get(1);
        const bottom = a.get(2);
        const right = a.get(3);
        if (top < bottom and left < right and bottom <= raw.height and right <= raw.width) {
            raw.active = .{ .top = @intCast(top), .left = @intCast(left), .bottom = @intCast(bottom), .right = @intCast(right) };
        }
    };
    const w: f64 = @floatFromInt(raw.active.right - raw.active.left);
    const h: f64 = @floatFromInt(raw.active.bottom - raw.active.top);
    raw.crop = .{ .x = 0, .y = 0, .width = w, .height = h };
    // Either tag may be missing: origin 0, 0 and the rest of the area (the DNG defaults).
    var ox: f64 = 0;
    var oy: f64 = 0;
    if (ifd.reals(T.default_crop_origin, 2)) |o| if (o.len() == 2) {
        ox = o.get(0);
        oy = o.get(1);
    };
    var sw = w - ox;
    var sh = h - oy;
    if (ifd.reals(T.default_crop_size, 2)) |s| if (s.len() == 2) {
        sw = s.get(0);
        sh = s.get(1);
    };
    if (ox >= 0 and oy >= 0 and sw >= 1 and sh >= 1 and ox + sw <= w and oy + sh <= h) {
        raw.crop = .{ .x = ox, .y = oy, .width = sw, .height = sh };
    }
}

fn allFinite(v: Tiff.Reals, min: f64, max: f64) bool {
    for (0..v.len()) |k| {
        const x = v.get(k);
        if (!std.math.isFinite(x) or x < min or x > max) return false;
    }
    return true;
}

fn readLevels(ifd: Tiff.Ifd, raw: *Raw) void {
    var b: Black = .{};
    if (ifd.ints(T.black_level_repeat_dim, 2)) |r| if (r.len() == 2) {
        if (r.get(0) >= 1 and r.get(1) >= 1 and r.get(0) <= max_black_repeat and r.get(1) <= max_black_repeat) {
            b.rows = @intCast(r.get(0));
            b.columns = @intCast(r.get(1));
        }
    };
    const count = @as(u64, b.rows) * b.columns * raw.samples;
    if (ifd.reals(T.black_level, count)) |l| {
        if ((l.len() == count or l.len() == 1) and allFinite(l, 0, 65535)) b.levels = l;
    }
    if (b.levels == null) {
        b.rows = 1;
        b.columns = 1;
    }
    const aw = raw.active.right - raw.active.left;
    const ah = raw.active.bottom - raw.active.top;
    if (ifd.reals(T.black_level_delta_h, aw)) |d| if (d.len() == aw and allFinite(d, -65535, 65535)) {
        b.delta_h = d;
    };
    if (ifd.reals(T.black_level_delta_v, ah)) |d| if (d.len() == ah and allFinite(d, -65535, 65535)) {
        b.delta_v = d;
    };
    raw.black = b;

    const full: f64 = @floatFromInt((@as(u32, 1) << raw.bits) - 1);
    const white = ifd.reals(T.white_level, raw.samples);
    for (0..4) |s| {
        var v = full;
        if (white) |w| v = w.get(@min(s, w.len() - 1));
        raw.white[s] = if (std.math.isFinite(v) and v > 0 and v <= 65535) v else full;
    }
}

fn readChunks(ifd: Tiff.Ifd, width: u32, height: u32, diag: ?*Diagnostic) Error!Chunks {
    var c: Chunks = undefined;
    if (ifd.find(T.tile_width) != null) {
        c.tiled = true;
        const w = ifd.int(T.tile_width) orelse 0;
        const h = ifd.int(T.tile_length) orelse 0;
        // Tiles may overhang the image, by less than a tile.
        if (w == 0 or h == 0 or w > std.mem.alignForward(u64, width, 16) or h > std.mem.alignForward(u64, height, 16)) {
            return fail(error.InvalidData, diag, "dng tiles do not fit the image", ifd.offset);
        }
        c.width = @intCast(w);
        c.height = @intCast(h);
        c.offsets = ifd.ints(T.tile_offsets, max_chunks) orelse return fail(error.InvalidData, diag, "dng without tile offsets", ifd.offset);
        c.counts = ifd.ints(T.tile_byte_counts, max_chunks) orelse return fail(error.InvalidData, diag, "dng without tile byte counts", ifd.offset);
    } else {
        c.tiled = false;
        c.width = width;
        c.height = @intCast(std.math.clamp(ifd.int(T.rows_per_strip) orelse height, 1, height));
        c.offsets = ifd.ints(T.strip_offsets, max_chunks) orelse return fail(error.InvalidData, diag, "dng without strip offsets", ifd.offset);
        c.counts = ifd.ints(T.strip_byte_counts, max_chunks) orelse return fail(error.InvalidData, diag, "dng without strip byte counts", ifd.offset);
    }
    c.across = std.math.divCeil(u32, width, c.width) catch unreachable;
    c.down = std.math.divCeil(u32, height, c.height) catch unreachable;
    if (c.count() > max_chunks or c.offsets.len() < c.count() or c.counts.len() < c.count()) {
        return fail(error.InvalidData, diag, "dng strips or tiles missing", ifd.offset);
    }
    return c;
}

/// Bytes of one row of a chunk, uncompressed.
fn rowBytes(raw: Raw) u64 {
    return std.math.divCeil(u64, @as(u64, raw.chunks.width) * raw.samples * raw.bits, 8) catch unreachable;
}

/// Every chunk is in the file and large enough for what it holds: uncompressed, all its rows;
/// lossless JPEG, a bit per sample at least. So a small file cannot ask for millions of
/// samples, and nothing is allocated for a file that cannot be decoded.
fn checkPlausible(raw: Raw, diag: ?*Diagnostic) Error!void {
    const c = raw.chunks;
    const row_samples = @as(u64, c.width) * raw.samples;
    for (0..c.down) |down| {
        const rows: u64 = if (c.tiled) c.height else c.rows(raw.height, @intCast(down));
        const needed = switch (raw.compression) {
            .none => rows * rowBytes(raw),
            .lossless_jpeg => (rows * row_samples + 7) / 8,
        };
        for (0..c.across) |across| {
            const k = down * c.across + across;
            const offset = c.offsets.get(k);
            const count = c.counts.get(k);
            if (count < needed) return fail(error.InvalidData, diag, "dng strip or tile too short", offset);
            _ = raw.tiff.src.slice(offset, count) catch return fail(error.InvalidData, diag, "dng strip or tile outside the file", offset);
        }
    }
}

/// Decodes the sensor data of `raw`, chunks in parallel through `io`. Every allocation is
/// made here, before the parallel work. The caller owns the result.
pub fn decode(gpa: Allocator, io: std.Io, raw: Raw, diag: ?*Diagnostic) Error!SensorImage {
    return decodeInto(gpa, gpa, io, raw, diag);
}

/// `decode`, with the samples from `pixels` (the rest from `gpa`).
pub fn decodeInto(gpa: Allocator, pixels: Allocator, io: std.Io, raw: Raw, diag: ?*Diagnostic) Error!SensorImage {
    const samples = @as(usize, raw.width) * raw.height * raw.samples;
    var image: SensorImage = .{ .width = raw.width, .height = raw.height, .channels = raw.samples, .pixels = undefined };
    image.pixels = try pixels.alloc(u16, samples);
    errdefer pixels.free(image.pixels);

    if (raw.compression == .none) {
        unpackRows(io, raw, image) catch return error.Canceled;
        try finish(gpa, io, raw, image);
        return image;
    }
    const chunks = raw.chunks.count();
    // Lossless JPEG tiles decode into a scratch tile, one per range of chunks.
    const tile_samples: usize = if (raw.compression == .lossless_jpeg and raw.chunks.tiled)
        @as(usize, raw.chunks.width) * raw.chunks.height * raw.samples
    else
        0;
    var grain = core.parallel.suggestGrain(core.parallel.cpuCount(), chunks, 1);
    // Tiles may overhang the image, so a few large tiles could ask for several images' worth
    // of scratch: fewer ranges then, so that all scratch together is at most the image (or
    // one tile, itself no larger than the image rounded up to 16).
    if (tile_samples != 0) {
        const most_ranges = @max(1, samples / tile_samples);
        grain = @max(grain, std.math.divCeil(usize, chunks, most_ranges) catch unreachable);
    }
    const scratch = try gpa.alloc(u16, tile_samples * (std.math.divCeil(usize, chunks, grain) catch unreachable));
    std.debug.assert(scratch.len <= @max(samples, tile_samples));
    defer gpa.free(scratch);

    const Job = struct {
        raw: *const Raw,
        image: *const SensorImage,
        scratch: []u16,
        tile_samples: usize,
        grain: usize,
        /// 1 + the first chunk that failed; 0 while none did.
        failed: std.atomic.Value(usize) = .init(0),

        fn run(job: *@This(), begin: usize, end: usize) void {
            const range = begin / job.grain;
            const buf = job.scratch[range * job.tile_samples ..][0..job.tile_samples];
            for (begin..end) |k| {
                decodeChunk(job.raw.*, job.image.*, k, buf, null) catch {
                    _ = job.failed.cmpxchgStrong(0, k + 1, .monotonic, .monotonic);
                    return;
                };
            }
        }
    };
    var job: Job = .{ .raw = &raw, .image = &image, .scratch = scratch, .tile_samples = tile_samples, .grain = grain };
    core.parallel.forRange(io, chunks, grain, &job, Job.run) catch return error.Canceled;
    const failed = job.failed.load(.monotonic);
    if (failed != 0) {
        // Decode that chunk again, alone, for the reason.
        try decodeChunk(raw, image, failed - 1, scratch[0..tile_samples], diag);
        return fail(error.InvalidData, diag, "dng chunk failed to decode", null);
    }
    try finish(gpa, io, raw, image);
    return image;
}

/// Rows of uncompressed data given to one task.
const rows_per_task = 64;

/// Uncompressed chunks row by row through `io`'s threads: a file of one strip uses every
/// core too.
fn unpackRows(io: std.Io, raw: Raw, image: SensorImage) std.Io.Cancelable!void {
    const Job = struct {
        raw: *const Raw,
        image: *const SensorImage,

        fn run(job: *const @This(), begin: usize, end: usize) void {
            const r = job.raw;
            const c = r.chunks;
            const s: usize = r.samples;
            const rb: usize = @intCast(rowBytes(r.*));
            for (begin..end) |y| for (0..c.across) |across| {
                const down = y / c.height;
                const k = down * c.across + across;
                const left = across * c.width;
                const visible = @min(c.width, r.width - left); // tiles may overhang
                const data = r.tiff.src.slice(c.offsets.get(k), c.counts.get(k)) catch unreachable; // checked in open
                const dst = job.image.pixels[(y * r.width + left) * s ..][0 .. visible * s];
                unpackRow(data[(y % c.height) * rb ..][0..rb], r.bits, r.tiff.endian, dst);
            };
        }
    };
    const job: Job = .{ .raw = &raw, .image = &image };
    try core.parallel.forRange(io, raw.height, rows_per_task, &job, Job.run);
}

/// After the samples: opcode list 1, the linearization table, list 2.
fn finish(gpa: Allocator, io: std.Io, raw: Raw, image: SensorImage) Error!void {
    if (raw.opcodes[0]) |list| try opcodes.applyRaw(gpa, io, list, .{
        .pixels = image.pixels,
        .stride = raw.width,
        .channels = raw.samples,
        .width = raw.width,
        .height = raw.height,
        .cfa = raw.cfa,
    });
    if (raw.linearization) |table| try linearize(gpa, io, image.pixels, table);
    if (raw.opcodes[1]) |list| {
        const a = raw.active;
        try opcodes.applyRaw(gpa, io, list, .{
            .pixels = image.pixels,
            .stride = raw.width,
            .channels = raw.samples,
            .x = a.left,
            .y = a.top,
            .width = a.right - a.left,
            .height = a.bottom - a.top,
            .cfa = raw.cfa,
            .levels = .{ .context = &raw, .black = blackAt, .white = raw.white },
        });
    }
}

/// The black of (`x`, `y`) of the active area, sample `c`, for list 2.
fn blackAt(context: *const anyopaque, x: u32, y: u32, c: u32) f64 {
    const raw: *const Raw = @ptrCast(@alignCast(context));
    const b = raw.black;
    var v = b.level(y, x, @intCast(c), raw.samples);
    if (b.delta_h) |d| v += d.get(x);
    if (b.delta_v) |d| v += d.get(y);
    return v;
}

/// Decodes chunk `k` into its place in `image`; `scratch` holds one tile when tiles are
/// lossless JPEG.
fn decodeChunk(raw: Raw, image: SensorImage, k: usize, scratch: []u16, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!void {
    const c = raw.chunks;
    const down: u32 = @intCast(k / c.across);
    const across: u32 = @intCast(k % c.across);
    const top = down * c.height;
    const left = across * c.width;
    const rows = c.rows(raw.height, down);
    const visible = @min(c.width, raw.width - left); // tiles may overhang
    const s: usize = raw.samples;
    const image_row = @as(usize, raw.width) * s;
    const data = raw.tiff.src.slice(c.offsets.get(k), c.counts.get(k)) catch unreachable; // checked in open

    switch (raw.compression) {
        .none => unreachable, // `unpackRows`
        .lossless_jpeg => {
            const dec = try ljpegOf(data, diag);
            // The JPEG's samples fill the chunk row by row; its lines may split them otherwise
            // (two components of half the width, for example), but not their number.
            const chunk_rows: usize = if (c.tiled) c.height else rows;
            const chunk_samples = chunk_rows * c.width * s;
            if (dec.frame.samples() != chunk_samples) return fail(error.InvalidData, diag, "lossless jpeg not the size of its chunk", c.offsets.get(k));
            if (!c.tiled) {
                // A strip: straight into the image.
                return dec.decode(image.pixels[top * image_row ..][0..chunk_samples], diag);
            }
            try dec.decode(scratch, diag);
            const chunk_row = @as(usize, c.width) * s;
            for (0..rows) |y| {
                @memcpy(image.pixels[(top + y) * image_row + left * s ..][0 .. visible * s], scratch[y * chunk_row ..][0 .. visible * s]);
            }
        },
    }
}

fn ljpegOf(data: []const u8, diag: ?*Diagnostic) error{ Unsupported, InvalidData }!ljpeg.Decoder {
    return ljpeg.Decoder.init(data, diag);
}

const native_endian = @import("builtin").cpu.arch.endian();

/// One row of `dst.len` values of `bits` each: 8 and 16 bits as bytes and words in the file's
/// byte order, other depths packed with the first bit highest.
fn unpackRow(src: []const u8, bits: u5, endian: std.builtin.Endian, dst: []u16) void {
    switch (bits) {
        8 => for (dst, src[0..dst.len]) |*d, b| {
            d.* = b;
        },
        16 => if (endian == native_endian) {
            @memcpy(std.mem.sliceAsBytes(dst), src[0 .. dst.len * 2]);
        } else for (dst, 0..) |*d, i| {
            d.* = std.mem.readInt(u16, src[i * 2 ..][0..2], endian);
        },
        12 => {
            // Two samples in three bytes.
            const pairs = dst.len / 2;
            for (0..pairs) |i| {
                const b = src[i * 3 ..][0..3];
                dst[i * 2] = @as(u16, b[0]) << 4 | b[1] >> 4;
                dst[i * 2 + 1] = @as(u16, b[1] & 0xF) << 8 | b[2];
            }
            if (dst.len % 2 == 1) dst[dst.len - 1] = @as(u16, src[pairs * 3]) << 4 | src[pairs * 3 + 1] >> 4;
        },
        else => {
            var acc: u32 = 0;
            var n: u5 = 0;
            var at: usize = 0;
            const mask = (@as(u32, 1) << bits) - 1;
            for (dst) |*d| {
                while (n < bits) {
                    acc = (acc << 8) | src[at];
                    at += 1;
                    n += 8;
                }
                n -= bits;
                d.* = @intCast((acc >> n) & mask);
            }
        },
    }
}

/// Stored values through the linearization table (values past its end take its last entry),
/// through `io`'s threads.
fn linearize(gpa: Allocator, io: std.Io, pixels: []u16, table: Tiff.Ints) Error!void {
    const lut = try gpa.alloc(u16, 65536);
    defer gpa.free(lut);
    const n = table.len();
    for (0..n) |i| lut[i] = @intCast(@min(table.get(i), 65535));
    for (n..65536) |i| lut[i] = lut[n - 1];
    const Job = struct {
        lut: []const u16,
        pixels: []u16,

        fn run(job: *const @This(), begin: usize, end: usize) void {
            for (job.pixels[begin..end]) |*p| p.* = job.lut[p.*];
        }
    };
    const job: Job = .{ .lut = lut, .pixels = pixels };
    core.parallel.forRange(io, pixels.len, 1 << 18, &job, Job.run) catch return error.Canceled;
}

fn fail(err: anytype, diag: ?*Diagnostic, reason: []const u8, offset: ?u64) @TypeOf(err) {
    Diagnostic.set(diag, .{ .reason = reason, .offset = offset });
    return err;
}

test {
    _ = @import("tests/dng_test.zig");
}
