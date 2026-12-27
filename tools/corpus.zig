//! Corpus runner: walks a directory of real RAW files and runs Bayerz's reading code on each,
//! under a leak-checking allocator.
//!
//! Usage: corpus <dir> --helper PATH [--limit N] [--part K/N] [--fingerprints]
//! `--part 2/4` checks every fourth file, from the second: a long run in pieces.
//! `--fingerprints` prints, per decoded file, "path width height fnv1a64 time" of its
//! samples, to compare with a reference decoder.
//! Exit code: 0 all good, 1 a leak or an unexpected failure, 2 usage error.
//!
//! A TIFF-like file must yield a valid IFD; its whole tree (maker note included) is walked
//! and every entry read; an ORF must have a complete Olympus maker note, an embedded JPEG
//! preview, and load with its
//! pattern, levels, image area and white balance; a DNG must load, or be a layout reported
//! as not supported yet.
//! Every TIFF-like file is read a second time on demand (`raw.PagedFile`): the metadata and
//! the whole IFD tree must come out identical to the file read whole; the bytes the metadata
//! needed are reported.
//! Every decoded file is decoded once more through the isolation protocol, from the file, by
//! the sandboxed helper process (`bayerz-decode --serve`, path given by `--helper`) with the
//! payload in sealed shared memory: the image must come out identical, samples and every
//! value, and the helper must end cleanly (exit code 0: no leak, never killed).
//! Every TIFF-like file is also described by the helper (summary and structure, text and
//! JSON) and its preview found there: each document must be byte for byte the one written
//! here from the file read whole, and pass the checks Bayerz applies to what a helper sends.
//! Other containers (MRW, X3F, ...) are counted, not failed. Tree anomalies are notes: real
//! cameras write them.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const isolate = @import("bz_isolate");
const describe = @import("bz_describe");
const ImageHeader = isolate.protocol.Header;

const Stats = struct {
    files: u32 = 0,
    failed: u32 = 0,
    bytes: u64 = 0,
    /// Files read as a TIFF container.
    tiff: u32 = 0,
    /// IFDs visited in them.
    ifds: u32 = 0,
    /// Files whose IFD tree has anomalies.
    noted: u32 = 0,
    /// Files with an Olympus maker note read in full.
    olympus: u32 = 0,
    /// Files whose sensor data was decoded.
    decoded: u32 = 0,
    /// Decoded files with a colour calibration (from the file or the camera database).
    colour: u32 = 0,
    /// Files with an embedded JPEG preview.
    preview: u32 = 0,
    /// Bayer files normalised, and those that also give white balance multipliers.
    prepared: u32 = 0,
    balanced: u32 = 0,
    /// Input colour derived; of those, with forward matrices, and from a white point alone.
    input: u32 = 0,
    forward: u32 = 0,
    from_white: u32 = 0,
};

/// What `checkFile` found in one file.
const Check = struct {
    /// The container's header, or null when the file is not TIFF-like.
    kind: ?raw.Tiff.Kind = null,
    walk: raw.Tiff.WalkResult = .{},
    /// An Olympus maker note with every value Bayerz uses.
    olympus: bool = false,
    /// The decoded sensor's size and fingerprint, for the files Bayerz decodes.
    sensor: ?struct { width: u32, height: u32, fingerprint: u64, header: [isolate.wire.size(ImageHeader)]u8 } = null,
    /// Time to decode the sensor data, from bytes in memory.
    decode_ns: u64 = 0,
    /// The largest embedded JPEG's size, when there is one.
    preview: ?[2]u16 = null,
    /// Where the colour calibrations came from.
    color: raw.SensorImage.Color.Source = .none,
    /// Raw prepare ran (a Bayer file): its time, whether the file gives white balance
    /// multipliers, and the mean of the normalised samples.
    prepared: bool = false,
    prepare_ns: u64 = 0,
    demosaic_ns: u64 = 0,
    /// Input colour was derived: from the forward matrices, and from the white point (no neutral).
    input: ?struct { forward: bool, from_white: bool } = null,
    balanced: bool = false,
    mean: f64 = 0,
    /// A layout Bayerz does not decode yet (reason in `diag`).
    unsupported: bool = false,
    /// The first anomaly, when there is one.
    diag: core.Diagnostic = .{ .reason = "" },
};

/// What the corpus checks on one file. An Olympus file (ORF) must have a maker note with
/// every value Bayerz uses.
fn checkFile(gpa: std.mem.Allocator, io: std.Io, bytes: []const u8, olympus_file: bool) !Check {
    if (bytes.len == 0) return error.EmptyFile;
    var check: Check = .{};
    // A CR3 holds its TIFFs in boxes, a RAF in its JPEG: the first one, with the camera's fields, is walked.
    const t = if (raw.Cr3.isCr3(.init(bytes)) or raw.Raf.isRaf(.init(bytes))) (try raw.Metadata.read(.init(bytes), null)).tiff else raw.Tiff.open(.init(bytes), .{ .raw_magics = true }, null) catch return check;
    check.kind = t.kind;
    var reader: ReadEverything = .{};
    check.walk = t.walk(&reader, .{}, &check.diag);
    if (check.walk.visited == 0) return error.NoValidIfd;

    const m = try raw.Metadata.read(.init(bytes), null);
    if (m.maker_note_problem != null) return error.MakerNoteUnreadable;
    if (m.olympus_note) |note| {
        var d: core.Diagnostic = .{ .reason = "" };
        const r = note.tiff.walk(&reader, .{ .child_tags = &raw.olympus.child_tags }, &d);
        if (!r.clean() and check.walk.clean()) check.diag = d;
        check.walk.visited +|= r.visited;
        check.walk.revisits +|= r.revisits;
        check.walk.invalid +|= r.invalid;
        check.walk.cut +|= r.cut;
        const s = note.summary();
        // Every field Bayerz reads: old bodies and manual lenses leave some out.
        check.olympus = s.serial_number != null and s.lens_model != null and s.wb_rb_levels != null and
            s.black_levels != null and s.color_matrix != null and s.crop != null and s.preview != null;
        if (s.black_levels == null) return error.OlympusMakerNoteWithoutBlackLevels;
    } else if (olympus_file) return error.OrfWithoutMakerNote;
    if (raw.previews.find(m).largest()) |p| check.preview = .{ p.width, p.height };
    if (olympus_file and check.preview == null) return error.OrfWithoutPreview;
    const t0 = std.Io.Timestamp.now(io, .awake);
    const is_dng = m.ifd0.find(raw.Tiff.tag.dng_version) != null;
    const is_rw2 = m.tiff.kind == .rw2;
    const is_other = raw.sony.isArw(m) or raw.canon.isCr2(m) or m.cr3 != null or m.raf != null or raw.nikon.isNef(m) or raw.pentax.isPef(m) or raw.samsung.isSrw(m);
    if (!olympus_file and !is_dng and !is_rw2 and !is_other) return check;
    var image = raw.loader.fromMetadata(gpa, io, m, &check.diag) catch |err| switch (err) {
        // Formats not read yet: counted, not failed.
        error.Unsupported => if (is_dng or is_rw2 or is_other) {
            check.unsupported = true;
            return check;
        } else return err,
        else => return err,
    };
    defer image.deinit(gpa);
    check.decode_ns = @intCast(t0.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
    check.sensor = .{ .width = image.width, .height = image.height, .fingerprint = image.fingerprint(), .header = undefined };
    isolate.wire.encode(ImageHeader, .of(image), &check.sensor.?.header);
    if (olympus_file) {
        // Old bodies record no crop: then the whole sensor is the picture.
        const cropped = m.olympus_note.?.summary().crop != null;
        if (image.cfa == null or image.black.levels.len != 4 or image.crop.isEmpty() or
            (cropped and image.crop.area() == image.active_area.area()) or image.color.as_shot_neutral == null)
        {
            return error.OrfValuesIncomplete;
        }
    }
    check.color = image.color.source;
    if (image.cfa) |cfa| {
        if (cfa.cell() != null and image.channels == 1) try prepare(gpa, io, image, &check);
    } else if (kernels.linear.holds(image) and image.color.source != .none) try develop(gpa, io, image);
    return check;
}

/// The whole develop, with the default look and with modules: every value in [0, 1].
fn develop(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage) !void {
    // The same chain as `bayerz render` runs, on the camera's crop.
    var developed = try kernels.develop.develop(gpa, io, image, .{});
    defer developed.deinit(gpa);
    for (developed.pixels) |p| {
        const v: [4]f32 = p;
        for (v[0..3]) |x| if (!(x >= 0 and x <= 1)) return error.DevelopOutOfRange;
    }
    // And with the modules every photo may get: auto white, capture sharpening (everywhere,
    // no threshold), a masked warm light, a look.
    const stages = [_]kernels.develop.Stage{
        .{ .sharpen = .{ .settings = .{ .amount = 2, .radius = 1.5, .threshold = 0 } } },
        .{ .white_balance = .{ .white = .{ .preset = .tungsten }, .opacity = 0.7, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 0, 10, 60, 80 } } } },
        } } } },
    };
    var edited = try kernels.develop.develop(gpa, io, image, .{ .white = .auto, .ev = 0.5, .stages = &stages, .look = .{ .contrast = 1.6, .saturation = 1.5 } });
    defer edited.deinit(gpa);
    for (edited.pixels) |p| {
        const v: [4]f32 = p;
        for (v[0..3]) |x| if (!(x >= 0 and x <= 1)) return error.EditedOutOfRange;
    }
}

/// Raw prepare, white balance and demosaic on a decoded Bayer or X-Trans sensor: every value must come out finite.
fn prepare(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, check: *Check) !void {
    const t0 = std.Io.Timestamp.now(io, .awake);
    var mosaic = try kernels.normalize(gpa, io, image, image.active_area);
    defer mosaic.deinit(gpa);
    check.prepare_ns = @intCast(t0.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
    var sum: f64 = 0;
    for (mosaic.samples) |v| {
        if (!std.math.isFinite(v)) return error.PreparedNotFinite;
        sum += v;
    }
    check.mean = sum / @as(f64, @floatFromInt(mosaic.samples.len));
    if (kernels.Multipliers.asShot(image.color)) |m| {
        try m.apply(io, &mosaic);
        for (mosaic.samples) |v| if (!std.math.isFinite(v)) return error.BalancedNotFinite;
        check.balanced = true;
    }
    const t1 = std.Io.Timestamp.now(io, .awake);
    var rgb = if (mosaic.cfa.isBayer()) try kernels.demosaic.rcd(gpa, io, mosaic) else try kernels.xtrans.demosaic(gpa, io, mosaic);
    defer rgb.deinit(gpa);
    check.demosaic_ns = @intCast(t1.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
    for (rgb.pixels) |p| {
        const v: [4]f32 = p;
        for (v) |x| if (!std.math.isFinite(x)) return error.DemosaicNotFinite;
    }
    // Input colour: every file that has a calibration must give a matrix, and every value
    // developed with it must be finite.
    if (image.color.source != .none) {
        const input = try kernels.input_color.derive(image.color, .rec2020, .cat16);
        try kernels.input_color.apply(io, rgb, input.kernel());
        for (rgb.pixels) |p| {
            const v: [4]f32 = p;
            for (v) |x| if (!std.math.isFinite(x)) return error.InputColorNotFinite;
        }
        check.input = .{ .forward = input.forward, .from_white = image.color.as_shot_neutral == null };
        // The last stage: tone mapped to sRGB, every value in [0, 1].
        try kernels.agx.apply(io, rgb, .{}, null);
        for (rgb.pixels) |p| {
            const v: [4]f32 = p;
            for (v) |x| if (!(x >= 0 and x <= 1)) return error.AgxOutOfRange;
        }
        try develop(gpa, io, image);
    }
    check.prepared = true;
}

/// Reads the file again through a `raw.PagedFile`: metadata, then the whole IFD tree, both
/// identical to the whole-file reading of `bytes`. Returns the bytes the metadata needed.
fn checkPaged(gpa: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, name: []const u8, bytes: []const u8) !u64 {
    const file = try dir.openFile(io, name, .{});
    defer file.close(io);
    var paged: raw.PagedFile = try .init(gpa, io, file);
    defer paged.deinit(gpa);
    const src = paged.source();

    const whole = raw.Metadata.read(.init(bytes), null) catch return 0;
    const lazy = try raw.Metadata.read(src, null);
    const a = try metadataText(gpa, whole);
    defer gpa.free(a);
    const b = try metadataText(gpa, lazy);
    defer gpa.free(b);
    if (!std.mem.eql(u8, a, b)) return error.PagedMetadataDiffers;
    const needed = paged.bytes_read;

    var r1: ReadEverything = .{};
    var r2: ReadEverything = .{};
    const w1 = whole.tiff.walk(&r1, .{}, null);
    const w2 = lazy.tiff.walk(&r2, .{}, null);
    if (w1.visited != w2.visited or r1.sum != r2.sum) return error.PagedTreeDiffers;
    if (paged.read_failed) return error.PagedReadFailed;
    return needed;
}

/// Decodes the file again through `iso`: the image must be the one read directly. Returns the
/// time it took.
fn checkIsolated(gpa: std.mem.Allocator, io: std.Io, pool: *isolate.Pool, dir: std.Io.Dir, name: []const u8, fingerprint: u64, header: []const u8) !u64 {
    const file = try dir.openFile(io, name, .{});
    defer file.close(io);
    const t0 = std.Io.Timestamp.now(io, .awake);
    var d = try pool.decode(gpa, file, null);
    const ns: u64 = @intCast(t0.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
    defer d.deinit(gpa);
    var got: [isolate.wire.size(ImageHeader)]u8 = undefined;
    isolate.wire.encode(ImageHeader, .of(d.image), &got);
    if (!std.mem.eql(u8, header, &got)) return error.IsolatedValuesDiffer;
    if (d.image.fingerprint() != fingerprint) return error.IsolatedSamplesDiffer;
    return ns;
}

/// Describes the file through `pool` in every form, and finds its preview there: each must be
/// what this process writes from the file read whole.
fn checkDescribed(gpa: std.mem.Allocator, io: std.Io, pool: *isolate.Pool, dir: std.Io.Dir, name: []const u8, bytes: []const u8) !void {
    const m = raw.Metadata.read(.init(bytes), null) catch return;
    const file = try dir.openFile(io, name, .{});
    defer file.close(io);
    for ([_]isolate.Isolation.Describe{ .{}, .{ .json = true }, .{ .structure = true }, .{ .structure = true, .json = true } }) |o| {
        var want: std.Io.Writer.Allocating = .init(gpa);
        defer want.deinit();
        describe.write(&want.writer, .{ .structure = o.structure, .json = o.json }, bytes.len, m) catch return error.OutOfMemory;
        var doc = try pool.describe(gpa, file, o, null);
        defer doc.deinit(gpa);
        if (!std.mem.eql(u8, want.written(), doc.bytes)) return error.DescriptionDiffers;
    }
    const want = raw.previews.find(m).largest();
    const got = try pool.preview(gpa, file, null);
    if (!std.meta.eql(want, got)) return error.PreviewDiffers;
}

/// What `bayerz info` shows of a file, as text, to compare two readings of it.
fn metadataText(gpa: std.mem.Allocator, m: raw.Metadata) ![]u8 {
    const e = m.exif;
    const s: raw.olympus.Summary = if (m.olympus_note) |n| n.summary() else .{};
    return std.fmt.allocPrint(gpa, "{any}", .{.{
        e.make,                       e.model,         e.software,     e.date_time_original, e.exposure_time,
        e.f_number,                   e.iso,           e.focal_length, e.lens_model,         e.cfa_pattern,
        e.orientation,                s.serial_number, s.lens_model,   s.wb_rb_levels,       s.black_levels,
        s.valid_bits,                 s.color_matrix,  s.crop,         s.preview,            m.maker_note_problem != null,
        raw.previews.find(m).slice(),
    }});
}

/// Reads every entry of every IFD with every typed accessor.
const ReadEverything = struct {
    sum: f64 = 0,

    pub fn visit(r: *ReadEverything, ifd: raw.Tiff.Ifd, place: raw.Tiff.Place) void {
        _ = place;
        for (0..ifd.len()) |k| {
            const e = ifd.entry(@intCast(k));
            if (ifd.data(e, 1 << 24)) |d| r.sum += @floatFromInt(d.len);
            if (ifd.intsOf(e, 1 << 20)) |v| for (0..v.len()) |i| {
                r.sum += @floatFromInt(v.get(i));
            };
            if (ifd.realsOf(e, 1 << 20)) |v| for (0..v.len()) |i| {
                r.sum += v.get(i);
            };
        }
        std.mem.doNotOptimizeAway(r.sum);
    }
};

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var out_buf: [4096]u8 = undefined;
    var out_file: std.Io.File.Writer = .init(.stdout(), io, &out_buf);
    const out = &out_file.interface;
    defer out.flush() catch {};

    if (args.len < 2) return usage(out);
    var limit: u32 = std.math.maxInt(u32);
    var part: u32 = 0;
    var parts: u32 = 1;
    var fingerprints = false;
    var helper_path: ?[]const u8 = null;
    var a: usize = 2;
    while (a < args.len) : (a += 1) {
        if (std.mem.eql(u8, args[a], "--fingerprints")) {
            fingerprints = true;
        } else if (std.mem.eql(u8, args[a], "--helper") and a + 1 < args.len) {
            a += 1;
            helper_path = args[a];
        } else if (std.mem.eql(u8, args[a], "--limit") and a + 1 < args.len) {
            a += 1;
            limit = std.fmt.parseInt(u32, args[a], 10) catch return usage(out);
        } else if (std.mem.eql(u8, args[a], "--part") and a + 1 < args.len) {
            a += 1;
            const k, const n = std.mem.cutScalar(u8, args[a], '/') orelse return usage(out);
            part = (std.fmt.parseInt(u32, k, 10) catch return usage(out)) -% 1;
            parts = std.fmt.parseInt(u32, n, 10) catch return usage(out);
            if (part >= parts) return usage(out);
        } else return usage(out);
    }

    // The code under test always gets a leak-checking allocator, whatever the build mode.
    var debug_allocator: std.heap.DebugAllocator(.{}) = .init;
    const gpa = debug_allocator.allocator();

    var stats: [raw.file_extensions.len]Stats = @splat(.{});
    const start = std.Io.Timestamp.now(io, .awake);

    var dir = try std.Io.Dir.cwd().openDir(io, args[1], .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(init.gpa);
    defer walker.deinit();

    const max_timed = 1 << 16;
    var decode_times: std.ArrayList(u64) = .empty;
    defer decode_times.deinit(init.gpa);
    var prepare_times: std.ArrayList(u64) = .empty;
    defer prepare_times.deinit(init.gpa);
    var demosaic_times: std.ArrayList(u64) = .empty;
    defer demosaic_times.deinit(init.gpa);
    var paged_reads: std.ArrayList(u64) = .empty;
    defer paged_reads.deinit(init.gpa);
    var isolated_times: std.ArrayList(u64) = .empty;
    defer isolated_times.deinit(init.gpa);

    // The sandboxed helper, warm for the whole run (restarted if a file kills it).
    var pool: isolate.Pool = try .init(gpa, io, .{ .argv = &.{ helper_path orelse return usage(out), "--serve" }, .size = 1, .stderr = .inherit });
    var pool_open = true;
    defer if (pool_open) pool.deinit();

    var found: u32 = 0;
    var seen: u32 = 0;
    var unreadable_dirs: u32 = 0;
    while (true) {
        // An unreadable directory is reported and skipped; the walk goes on with the rest.
        const next = walker.next(io) catch |err| {
            unreadable_dirs += 1;
            try out.print("FAIL walk  (a directory under {s}): {t}\n", .{ args[1], err });
            continue;
        };
        const entry = next orelse break;
        if (seen == limit) break;
        if (entry.kind != .file or !raw.hasRawExtension(entry.basename)) continue;
        defer found += 1;
        if (found % parts != part) continue;
        seen += 1;

        const ext = std.Io.Dir.path.extension(entry.basename)[1..];
        const s = &stats[extensionIndex(ext)];
        s.files += 1;

        const bytes = entry.dir.readFileAlloc(io, entry.basename, gpa, .limited64(core.limits.max_file_size)) catch |err| {
            s.failed += 1;
            try out.print("FAIL read  {s}: {t}\n", .{ entry.path, err });
            continue;
        };
        defer gpa.free(bytes);
        s.bytes += bytes.len;

        const olympus_file = std.ascii.eqlIgnoreCase(ext, "orf") or std.ascii.eqlIgnoreCase(ext, "ori");
        const check = checkFile(gpa, io, bytes, olympus_file) catch |err| {
            s.failed += 1;
            try out.print("FAIL check {s}: {t}\n", .{ entry.path, err });
            continue;
        };
        if (check.kind != null) {
            checkDescribed(gpa, io, &pool, entry.dir, entry.basename, bytes) catch |err| {
                s.failed += 1;
                try out.print("FAIL described {s}: {t}\n", .{ entry.path, err });
                continue;
            };
            const paged = checkPaged(gpa, io, entry.dir, entry.basename, bytes) catch |err| {
                s.failed += 1;
                try out.print("FAIL paged {s}: {t}\n", .{ entry.path, err });
                continue;
            };
            if (paged_reads.items.len < max_timed) try paged_reads.append(init.gpa, paged);
            s.tiff += 1;
            s.ifds += check.walk.visited;
            if (check.olympus) s.olympus += 1;
            if (check.preview != null) s.preview += 1;
            if (check.prepared) {
                s.prepared += 1;
                if (check.balanced) s.balanced += 1;
                if (check.input) |i| {
                    s.input += 1;
                    if (i.forward) s.forward += 1;
                    if (i.from_white) s.from_white += 1;
                }
                if (prepare_times.items.len < max_timed) try prepare_times.append(init.gpa, check.prepare_ns);
                if (demosaic_times.items.len < max_timed) try demosaic_times.append(init.gpa, check.demosaic_ns);
                if (!(check.mean > 0.001 and check.mean < 0.9)) try out.print("NOTE prepare {s}: mean {d:.4}\n", .{ entry.path, check.mean });
            }
            if (check.sensor) |sensor| {
                s.decoded += 1;
                if (check.color != .none) s.colour += 1;
                if (decode_times.items.len < max_timed) try decode_times.append(init.gpa, check.decode_ns);
                if (fingerprints) try out.print("{s}/{s} {d} {d} {x:0>16} {d:.1}ms\n", .{ args[1], entry.path, sensor.width, sensor.height, sensor.fingerprint, ms(check.decode_ns) });
                const t = checkIsolated(gpa, io, &pool, entry.dir, entry.basename, sensor.fingerprint, &sensor.header) catch |err| {
                    s.failed += 1;
                    try out.print("FAIL isolated {s}: {t}\n", .{ entry.path, err });
                    continue;
                };
                if (isolated_times.items.len < max_timed) try isolated_times.append(init.gpa, t);
            }
        }
        if (check.unsupported) try out.print("NOTE unsupported {s}: {f}\n", .{ entry.path, check.diag });
        if (!check.walk.clean()) {
            s.noted += 1;
            try out.print("NOTE tree  {s}: {f}\n", .{ entry.path, check.diag });
        }
    }

    const elapsed_ns: u64 = @intCast(start.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
    var total: Stats = .{};
    try out.writeAll("\nformat  files  failed   tiff   ifds  noted olympus decoded colour preview        MiB\n");
    for (raw.file_extensions, stats) |ext, s| {
        if (s.files == 0) continue;
        try out.print("{s:<6} {d:>6} {d:>7} {d:>6} {d:>6} {d:>6} {d:>7} {d:>7} {d:>6} {d:>7} {d:>10.1}\n", .{ ext, s.files, s.failed, s.tiff, s.ifds, s.noted, s.olympus, s.decoded, s.colour, s.preview, mib(s.bytes) });
        total.files += s.files;
        total.failed += s.failed;
        total.bytes += s.bytes;
        total.tiff += s.tiff;
        total.ifds += s.ifds;
        total.noted += s.noted;
        total.olympus += s.olympus;
        total.decoded += s.decoded;
        total.colour += s.colour;
        total.preview += s.preview;
        total.prepared += s.prepared;
        total.balanced += s.balanced;
        total.input += s.input;
        total.forward += s.forward;
        total.from_white += s.from_white;
    }
    const seconds = @as(f64, @floatFromInt(elapsed_ns)) / std.time.ns_per_s;
    try out.print("total  {d:>6} {d:>7} {d:>6} {d:>6} {d:>6} {d:>7} {d:>7} {d:>6} {d:>7} {d:>10.1}   {d:.1} s, {d:.0} MiB/s\n", .{
        total.files, total.failed, total.tiff, total.ifds, total.noted, total.olympus, total.decoded, total.colour, total.preview, mib(total.bytes), seconds, mib(total.bytes) / @max(seconds, 1e-9),
    });

    if (decode_times.items.len != 0) {
        std.mem.sort(u64, decode_times.items, {}, std.sort.asc(u64));
        try out.print("load (decode + levels, areas, colour): median {d:.1} ms, fastest {d:.1} ms ({d} files, data in memory)\n", .{
            ms(decode_times.items[decode_times.items.len / 2]), ms(decode_times.items[0]), decode_times.items.len,
        });
    }
    try out.print("raw prepare: {d} files normalised, {d} with white balance multipliers\n", .{ total.prepared, total.balanced });
    try out.print("input colour: {d} files ({d} through forward matrices, {d} from a white point alone)\n", .{ total.input, total.forward, total.from_white });
    if (prepare_times.items.len != 0) {
        std.mem.sort(u64, prepare_times.items, {}, std.sort.asc(u64));
        try out.print("raw prepare time: median {d:.1} ms, fastest {d:.1} ms ({d} files)\n", .{
            ms(prepare_times.items[prepare_times.items.len / 2]), ms(prepare_times.items[0]), prepare_times.items.len,
        });
    }
    if (demosaic_times.items.len != 0) {
        std.mem.sort(u64, demosaic_times.items, {}, std.sort.asc(u64));
        try out.print("demosaic (into fresh memory): median {d:.1} ms, fastest {d:.1} ms ({d} files)\n", .{
            ms(demosaic_times.items[demosaic_times.items.len / 2]), ms(demosaic_times.items[0]), demosaic_times.items.len,
        });
    }
    if (paged_reads.items.len != 0) {
        std.mem.sort(u64, paged_reads.items, {}, std.sort.asc(u64));
        try out.print("metadata read on demand: median {d} KiB per file, most {d} KiB ({d} files)\n", .{
            paged_reads.items[paged_reads.items.len / 2] >> 10, paged_reads.items[paged_reads.items.len - 1] >> 10, paged_reads.items.len,
        });
    }
    if (isolated_times.items.len != 0) {
        std.mem.sort(u64, isolated_times.items, {}, std.sort.asc(u64));
        try out.print("load through the sandboxed helper (from the file): median {d:.1} ms, fastest {d:.1} ms ({d} files)\n", .{
            ms(isolated_times.items[isolated_times.items.len / 2]), ms(isolated_times.items[0]), isolated_times.items.len,
        });
    }
    if (unreadable_dirs != 0) try out.print("unreadable directories: {d}\n", .{unreadable_dirs});
    // The helper ends when its channel closes: exit code 0, or it leaked (70) or was killed.
    const helper_clean = pool.stop();
    if (!helper_clean) try out.writeAll("FAIL helper: did not end cleanly\n");
    // Its memory is checked with the rest, just below.
    pool.deinit();
    pool_open = false;
    const leaked = debug_allocator.deinit() == .leak;
    if (leaked) try out.writeAll("LEAK detected (details above)\n");
    const ok = !leaked and helper_clean and total.failed == 0 and unreadable_dirs == 0;
    try out.print("result: {s}\n", .{if (ok) "OK" else "FAIL"});
    return if (ok) 0 else 1;
}

fn extensionIndex(ext: []const u8) usize {
    for (raw.file_extensions, 0..) |known, i| {
        if (std.ascii.eqlIgnoreCase(ext, known)) return i;
    }
    unreachable; // callers filter with raw.hasRawExtension
}

fn ms(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / std.time.ns_per_ms;
}

fn mib(bytes: u64) f64 {
    return @as(f64, @floatFromInt(bytes)) / (1024 * 1024);
}

fn usage(out: *std.Io.Writer) !u8 {
    try out.writeAll("Usage: corpus <dir> --helper PATH [--limit N] [--part K/N] [--fingerprints]\n");
    return 2;
}
