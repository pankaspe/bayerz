//! From a RAW file to a complete `SensorImage`: the format's decoder for the samples, the
//! file's own values for levels, areas, pattern and colour, the camera database for what the
//! file does not state. Every value is checked before the samples are allocated.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const Rect = core.Rect;
const ByteSource = @import("ByteSource.zig");
const Tiff = @import("Tiff.zig");
const Exif = @import("Exif.zig");
const Metadata = @import("Metadata.zig");
const identify = @import("identify.zig");
const png = @import("png.zig");
const webp = @import("webp.zig");
const SensorImage = @import("SensorImage.zig");
const CameraDb = @import("CameraDb.zig");
const orf = @import("orf.zig");
const rw2 = @import("rw2.zig");
const sony = @import("sony.zig");
const canon = @import("canon.zig");
const Cr3 = @import("Cr3.zig");
const crx = @import("crx.zig");
const Raf = @import("Raf.zig");
const fuji = @import("fuji.zig");
const nikon = @import("nikon.zig");
const pentax = @import("pentax.zig");
const samsung = @import("samsung.zig");
const dng = @import("dng.zig");
const dng_opcodes = @import("dng_opcodes.zig");

const T = Tiff.tag;
const Color = SensorImage.Color;
const Matrix = SensorImage.Matrix;

/// The reason given for a RAW format Bayerz has no decoder for.
pub const not_read_yet = "format not read yet (ORF, RW2, ARW, CR2, CR3, NEF, PEF, SRW, RAF and DNG are)";

/// Why a file could not be read.
pub const Error = error{
    /// Not a format, a layout or a camera Bayerz reads (yet).
    Unsupported,
    /// Damaged, or values that cannot be right.
    InvalidData,
    /// The task group was canceled.
    Canceled,
} || Allocator.Error;

/// Reads the RAW file in `src`. The caller owns the result (`deinit`).
pub fn load(gpa: Allocator, io: std.Io, src: ByteSource, diag: ?*Diagnostic) Error!SensorImage {
    return loadInto(gpa, gpa, io, src, diag);
}

/// `load`, with the samples allocated from `pixels`, the one allocation of that size (the
/// rest from `gpa`). Free with `deinitTables(gpa)` and `pixels.free(image.pixels)`.
pub fn loadInto(gpa: Allocator, pixels: Allocator, io: std.Io, src: ByteSource, diag: ?*Diagnostic) Error!SensorImage {
    const m = Metadata.read(src, diag) catch |err| switch (err) {
        error.NotTiff => {
            if (identify.identify(src) != null) return fail(error.Unsupported, diag, not_read_yet);
            if (src.startsWith("\xff\xd8\xff")) return fail(error.Unsupported, diag, "a finished JPEG, not a RAW file");
            if (src.startsWith(png.signature)) return fail(error.Unsupported, diag, "a finished PNG, not a RAW file");
            if (webp.known(src.slice(0, 12) catch "")) return fail(error.Unsupported, diag, "a finished WebP, not a RAW file");
            return error.Unsupported;
        },
        error.InvalidIfd => return error.InvalidData,
    };
    return fromMetadataInto(gpa, pixels, io, m, diag);
}

/// `load`, for a file whose metadata is already read.
pub fn fromMetadata(gpa: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    return fromMetadataInto(gpa, gpa, io, m, diag);
}

/// `loadInto`, for a file whose metadata is already read.
pub fn fromMetadataInto(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    var image = if (m.cr3) |c|
        try fromCr3(gpa, pixels, io, m, c, diag)
    else if (m.raf) |r|
        try fromFuji(gpa, pixels, io, m, r, diag)
    else if (m.ifd0.find(T.dng_version) != null)
        try fromDng(gpa, pixels, io, m, diag)
    else if (m.tiff.kind == .orf)
        try fromOrf(gpa, pixels, m, diag)
    else if (m.tiff.kind == .rw2)
        try fromRw2(gpa, pixels, io, m, diag)
    else if (sony.isArw(m))
        try fromSony(gpa, pixels, io, m, diag)
    else if (canon.isCr2(m))
        try fromCanon(gpa, pixels, io, m, diag)
    else if (nikon.isNef(m))
        try fromNikon(gpa, pixels, io, m, diag)
    else if (pentax.isPef(m))
        try fromPentax(gpa, pixels, io, m, diag)
    else if (samsung.isSrw(m))
        try fromSamsung(gpa, pixels, io, m, diag)
    else
        return fail(error.Unsupported, diag, not_read_yet);
    errdefer discard(&image, gpa, pixels);
    try image.validate(diag);
    return image;
}

fn discard(image: *SensorImage, gpa: Allocator, pixels: Allocator) void {
    pixels.free(image.pixels);
    image.deinitTables(gpa);
}

fn fromOrf(gpa: Allocator, pixels: Allocator, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const note = m.olympus_note orelse return fail(error.Unsupported, diag, "orf without an olympus maker note");
    const s = note.summary();
    const cfa = m.exif.cfa_pattern orelse return fail(error.Unsupported, diag, "orf without a colour filter pattern");
    if (!cfa.isBayer()) return fail(error.Unsupported, diag, "orf colour filter pattern not bayer");
    // The decoder yields 12 bits (14 when the camera says so); fewer when the camera says so.
    const bits: u5 = if (s.valid_bits) |b| (if (b >= 1 and b <= 14) @intCast(b) else 12) else 12;
    const black = if (bits == 14)
        s.black_levels_14bit orelse times4(s.black_levels orelse return fail(error.Unsupported, diag, "orf without black levels"))
    else
        s.black_levels orelse return fail(error.Unsupported, diag, "orf without black levels");
    const white: f32 = @floatFromInt((@as(u32, 1) << bits) - 1);
    for (black) |b| if (@as(f32, @floatFromInt(b)) >= white) {
        Diagnostic.set(diag, .{ .reason = "orf black level not below white", .value = b, .expected = @intFromFloat(white) });
        return error.InvalidData;
    };

    var image = try orf.decode(pixels, m, diag);
    errdefer discard(&image, gpa, pixels);
    image.cfa = cfa;
    // The camera lists the levels by colour (R, G on red rows, G on blue rows, B); the image
    // by pattern position.
    const levels = try gpa.alloc(f32, 4);
    for (0..2) |y| for (0..2) |x| {
        const red_row = cfa.at(0, @intCast(y)) == 0 or cfa.at(1, @intCast(y)) == 0;
        const index: usize = switch (cfa.at(@intCast(x), @intCast(y))) {
            0 => 0,
            1 => if (red_row) 1 else 2,
            else => 3,
        };
        levels[y * 2 + x] = @floatFromInt(black[index]);
    };
    image.black = .{ .rows = 2, .columns = 2, .levels = levels };
    image.white = @splat(white);
    image.active_area = .sized(image.width, image.height);
    image.crop = image.active_area;
    if (s.crop) |c| {
        const r: Rect = .{ .x = narrow(c.left), .y = narrow(c.top), .width = narrow(c.width), .height = narrow(c.height) };
        if (!r.isEmpty() and image.active_area.contains(r)) image.crop = r;
    }
    image.color.as_shot_neutral = neutralOf(s.wb_rb_levels);
    for (&image.color.white_presets, s.wb_presets) |*o, wb| {
        if (neutralOf(wb)) |n| o.* = .{ @floatCast(n[0]), @floatCast(n[2]) };
    }
    fromDatabase(&image.color, m.exif);
    if (cameraOf(m.exif)) |camera| {
        if (camera.white) |w| {
            // The file states only its bit depth: where the sensor clips is the model's, when
            // given at the file's scale (a 12-bit value means nothing to a 14-bit file).
            var above = true;
            for (levels) |l| above = above and w > l;
            if (above and w < white and w > white / 2) image.white = @splat(w);
        }
        if (camera.baseline_exposure) |b| image.color.baseline_exposure = b;
    }
    // Newer bodies state the default exposure.
    if (s.baseline_exposure) |b| image.color.baseline_exposure = b;
    image.orientation = orientationOf(m.exif);
    image.lens = s.lens();
    return image;
}

fn fromRw2(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const s = rw2.summary(m.ifd0);
    const cfa = s.cfa orelse return fail(error.Unsupported, diag, "rw2 without a colour filter pattern");
    const written = s.black orelse return fail(error.Unsupported, diag, "rw2 without black levels");
    const layout = s.layout() orelse {
        Diagnostic.set(diag, .{ .reason = rw2.unread_format, .value = s.raw_format });
        return error.Unsupported;
    };
    // Format 4 and older write the levels 15 below the sensor's own.
    const extra: u64 = if (s.data_size == null and s.raw_format.? <= 4) 15 else 0;
    const white: f32 = @floatFromInt((@as(u32, 1) << s.depth(layout)) - 1);
    var black: [3]f32 = undefined;
    for (&black, written) |*o, v| {
        o.* = @floatFromInt(v +| extra);
        if (o.* >= white) {
            Diagnostic.set(diag, .{ .reason = "rw2 black level not below white", .value = v, .expected = @intFromFloat(white) });
            return error.InvalidData;
        }
    }

    var image = try rw2.decode(pixels, io, m, diag);
    errdefer discard(&image, gpa, pixels);
    image.cfa = cfa;
    image.active_area = .sized(image.width, image.height);
    if (s.borders) |b| if (image.active_area.contains(b)) {
        image.active_area = b;
    };
    image.crop = image.active_area;
    if (s.crop) |c| if (image.active_area.contains(c)) {
        image.crop = c;
    };
    // Dead sites store 0, far below black: each becomes the mean of its colour around it.
    const a = image.active_area;
    try dng_opcodes.fixConstant(gpa, .{ .pixels = image.pixels, .stride = image.width, .channels = 1, .x = a.x, .y = a.y, .width = a.width, .height = a.height, .cfa = cfa }, 0);
    // Levels by pattern position from the active area's corner.
    const levels = try gpa.alloc(f32, 4);
    for (0..2) |y| for (0..2) |x| {
        const colour = cfa.at(a.x + @as(u32, @intCast(x)), a.y + @as(u32, @intCast(y)));
        levels[y * 2 + x] = black[colour];
    };
    image.black = .{ .rows = 2, .columns = 2, .levels = levels };
    image.white = @splat(white);
    if (s.wb) |wb| image.color.as_shot_neutral = .{ wb[1] / wb[0], 1, wb[1] / wb[2] };
    fromDatabase(&image.color, m.exif);
    if (cameraOf(m.exif)) |camera| {
        const low = camera.lowAt(m.exif.iso);
        if (if (low) |l| l.white else camera.white) |w| {
            var above = true;
            for (levels) |l| above = above and w > l;
            // A quarter or less would be the level of another depth.
            if (above and w < white and w > white / 4) image.white = @splat(w);
        }
        if (if (low) |l| l.baseline_exposure else camera.baseline_exposure) |b| image.color.baseline_exposure = b;
    }
    image.orientation = orientationOf(m.exif);
    image.lens = rw2.lens(m.ifd0, image.active_area, image.crop);
    return image;
}

fn fromSony(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const r = try sony.open(m, diag);
    const private = sony.private(m);
    const s = sony.levels(r, private);
    for (s.black) |b| if (b >= s.white) {
        Diagnostic.set(diag, .{ .reason = "arw black level not below white", .value = b, .expected = s.white });
        return error.InvalidData;
    };
    var image = try sony.decode(gpa, pixels, io, r, diag);
    errdefer discard(&image, gpa, pixels);
    const areas = sony.areas(m, r, private);
    image.active_area = areas.active;
    image.crop = areas.crop;
    const small = image.cfa == null;
    const levels = try gpa.alloc(f32, if (small) 3 else 4);
    image.black = if (small) .{ .levels = levels } else .{ .rows = 2, .columns = 2, .levels = levels };
    if (image.cfa) |cfa| {
        // Red, green on red rows, green on blue rows, blue: to pattern position from the active
        // area's corner.
        const c = cfa.shifted(areas.active.x, areas.active.y);
        for (levels, 0..) |*l, k| l.* = @floatFromInt(s.black[quadSite(c, k)]);
    } else for (levels, s.black[0..3]) |*l, b| {
        l.* = @floatFromInt(b);
    }
    image.white = @splat(@floatFromInt(s.white));
    if (s.wb) |wb| image.color.as_shot_neutral = .{ wb[1] / wb[0], 1, wb[1] / wb[2] };
    for (&image.color.white_presets, s.presets) |*o, preset| if (preset) |wb| {
        o.* = .{ @floatCast(wb[1] / wb[0]), @floatCast(wb[1] / wb[2]) };
    };
    fromDatabase(&image.color, m.exif);
    if (cameraOf(m.exif)) |camera| {
        if (camera.white) |w| if (!small) {
            // At the file's own depth: some models write 12 bits or 14.
            const white: f32 = @floatFromInt(s.white);
            var above = true;
            for (levels) |l| above = above and w > l;
            if (above and w < white and w > white / 2) image.white = @splat(w);
        };
        if (camera.baseline_exposure) |b| image.color.baseline_exposure = b;
        // The newer bodies say it in the file; the others go by their sensitivity.
        if (camera.pulled != null) {
            image.color.baseline_exposure -= camera.pulledStops(m.exif.iso);
        } else if (sony.brightnessStops(r)) |stops| image.color.baseline_exposure += stops;
    }
    image.orientation = orientationOf(m.exif);
    if (s.balance) |b| balanced(&image.color, b);
    if (r.ifd) |ifd| image.lens = sony.lens(ifd, areas.full, areas.crop);
    return image;
}

fn fromCanon(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const r = try canon.open(m, diag);
    const image = try canon.decode(gpa, pixels, io, r, diag);
    return canonFinished(gpa, pixels, image, m, r.jpeg.frame.precision, diag);
}

fn fromCr3(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, cr3: Cr3, diag: ?*Diagnostic) Error!SensorImage {
    const r = cr3.raw orelse return fail(error.Unsupported, diag, "cr3 without sensor data");
    const layout = try crx.Layout.parse(r.layout, diag);
    const data = cr3.file.slice(r.data.offset, r.data.length) catch return fail(error.InvalidData, diag, "sensor data outside the file");
    const image: SensorImage = .{
        .width = layout.width,
        .height = layout.height,
        .cfa = layout.cfa,
        .pixels = try pixels.alloc(u16, @as(usize, layout.width) * layout.height),
    };
    {
        errdefer pixels.free(image.pixels);
        try crx.decode(gpa, io, layout, data, image.pixels, diag);
    }
    return canonFinished(gpa, pixels, image, m, layout.bits, diag);
}

/// `decoded`, whose samples of `bits` bits come from `pixels`, with what Canon's note and the
/// database say of them. Frees them on an error.
fn canonFinished(gpa: Allocator, pixels: Allocator, decoded: SensorImage, m: Metadata, bits: u8, diag: ?*Diagnostic) Error!SensorImage {
    var image = decoded;
    errdefer discard(&image, gpa, pixels);
    const note = canon.note(m);
    const s = canon.levels(canon.colorNote(m));
    const areas = canon.areas(m, note, image.width, image.height);
    // A small raw counts 15 bits, its levels are said in the sensor's 14.
    const small = image.cfa == null;
    const top: f32 = @floatFromInt((@as(u32, 1) << @intCast(if (small) 14 else bits)) - 1);
    image.active_area = areas.active;
    image.crop = areas.crop;

    // By pattern position from the active area's corner. The note counts in 14 bits, also for the
    // body that writes 12 (1000D).
    const scale: f32 = if (s.fourteen_bits and bits == 12) 0.25 else 1;
    const c = if (image.cfa) |cfa| cfa.shifted(areas.active.x, areas.active.y) else SensorImage.Cfa.bayer("RGGB");
    var black: [4]f32 = @splat(0);
    if (s.black) |b| {
        for (&black, 0..) |*o, k| o.* = scale * @as(f32, @floatFromInt(b[quadSite(c, k)]));
    } else if (small) {
        // The oldest does not say it.
        black = @splat(1024);
    } else if (canon.maskedBlack(image, areas.active)) |b| black = b;
    const highest = std.mem.max(f32, &black);
    if (highest >= top) return fail(error.InvalidData, diag, "canon black level not below white");
    const levels = try gpa.alloc(f32, 4);
    @memcpy(levels, &black);
    image.black = .{ .rows = 2, .columns = 2, .levels = levels };

    // The lowest of what is known: the note's is wrong for a few bodies, at some sensitivities.
    var white = top;
    const camera = cameraOf(m.exif);
    for ([_]?f32{
        if (s.white) |w| scale * @as(f32, @floatFromInt(w)) else null,
        if (camera) |cam| canon.whiteOf(cam, m.exif.iso) else null,
    }) |maybe| if (maybe) |w| {
        if (w > highest and w > top / 2) white = @min(white, w);
    };
    image.white = @splat(white);

    if (s.wb) |wb| image.color.as_shot_neutral = .{ wb[1] / wb[0], 1, wb[1] / wb[2] };
    for (&image.color.white_presets, s.presets) |*o, preset| if (preset) |wb| {
        o.* = .{ @floatCast(wb[1] / wb[0]), @floatCast(wb[1] / wb[2]) };
    };
    fromDatabase(&image.color, m.exif);
    if (camera) |cam| if (cam.baseline_exposure) |b| {
        // The same grey is as bright whatever this shot's white.
        const mean = (black[0] + black[1] + black[2] + black[3]) / 4;
        var e = b;
        if (cam.white) |w| if (w > mean) {
            e += @log2(@as(f64, white - mean) / (w - mean));
        };
        if (mean < 1024) e += cam.low_black_exposure;
        if (canon.savedHighlights(note)) e += 1;
        image.color.baseline_exposure = e;
    };
    image.color.baseline_exposure -= canon.pulledStops(m.exif);
    if (small) {
        // Black is taken off already. The camera lifts what its sensor clipped above this white.
        gpa.free(levels);
        image.black = .{};
        const b = s.balance.?; // checked in open
        image.white = @splat((white - (black[0] + black[1] + black[2] + black[3]) / 4) * @as(f32, @floatCast(b[1])));
        balanced(&image.color, .{ b[0] / b[1], 1, b[2] / b[1] });
    }
    image.orientation = orientationOf(m.exif);
    image.lens = canon.lens(m, image.crop, small);
    return image;
}

/// Makes `color`, a sensor's, that of samples whose colours the camera multiplied by `by`.
fn balanced(color: *Color, by: [3]f64) void {
    color.analog_balance = by;
    if (color.as_shot_neutral) |*n| for (n, by) |*v, b| {
        v.* *= b;
    };
    for (&color.white_presets) |*preset| if (preset.*) |*p| {
        p.* = .{ @floatCast(p[0] * by[0]), @floatCast(p[1] * by[2]) };
    };
}

fn fromFuji(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, raf: Raf, diag: ?*Diagnostic) Error!SensorImage {
    const r = try fuji.open(raf, diag);
    const s = fuji.levels(raf, r);
    const areas = fuji.areas(raf, r);
    const camera = cameraOf(m.exif);
    const top: f32 = @floatFromInt((@as(u32, 1) << r.bits) - 1);
    // The database counts in the most bits the body writes.
    const scale: f32 = if (camera) |cam| (if (r.bits < 16 and (cam.white orelse 0) > 16383) 0.25 else 1) else 1;
    var white = top;
    if (camera) |cam| if (cam.white) |w| if (scale * w > top / 2) {
        white = @min(top, scale * w);
    };
    var image = try fuji.decode(gpa, pixels, io, r, diag);
    errdefer discard(&image, gpa, pixels);
    image.active_area = areas.active;
    image.crop = areas.crop;
    // By pattern position from the active area's corner.
    const levels = try gpa.alloc(f32, @as(usize, r.cfa.width) * r.cfa.height);
    image.black = .{ .rows = r.cfa.height, .columns = r.cfa.width, .levels = levels };
    for (levels, 0..) |*l, k| {
        const x = (k % r.cfa.width + areas.active.x) % r.cfa.width;
        const y = (k / r.cfa.width + areas.active.y) % r.cfa.height;
        l.* = @floatFromInt(s.black[y * r.cfa.width + x]);
    }
    if (std.mem.max(f32, levels) >= white) return fail(error.InvalidData, diag, "raf black level not below white");
    image.white = @splat(white);
    if (s.wb) |wb| image.color.as_shot_neutral = .{ wb[1] / wb[0], 1, wb[1] / wb[2] };
    fromDatabase(&image.color, m.exif);
    if (camera) |cam| if (cam.baseline_exposure) |b| {
        image.color.baseline_exposure = b + fuji.savedStops(raf, r);
    };
    image.orientation = orientationOf(m.exif);
    image.lens = fuji.lens(raf, areas.crop);
    return image;
}

fn fromNikon(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const note = nikon.note(m);
    const r = try nikon.open(m, note, diag);
    const s = nikon.levels(note, r);
    const areas = nikon.areas(note, r);
    const camera = cameraOf(m.exif);
    // The database counts in the bits of the body's best files: 14, or 12 where it has no others.
    const scale: f32 = if (camera) |cam| (if (r.bits == 12 and (cam.white orelse 0) > 4095) 0.25 else 1) else 1;
    var stated: [4]f32 = @splat(if (camera) |cam| scale * (cam.black orelse 0) else 0);
    if (s.black) |b| for (&stated, b) |*o, v| {
        o.* = @floatFromInt(v);
    };
    const top: f32 = @floatFromInt(s.white);
    const highest = std.mem.max(f32, &stated);
    if (highest >= top) return fail(error.InvalidData, diag, "nef black level not below white");
    var image = try nikon.decode(gpa, pixels, io, r, diag);
    errdefer discard(&image, gpa, pixels);
    image.active_area = areas.active;
    image.crop = areas.crop;
    if (r.cfa) |whole| {
        // By pattern position from the active area's corner.
        const c = whole.shifted(areas.active.x, areas.active.y);
        const levels = try gpa.alloc(f32, 4);
        for (levels, 0..) |*l, k| l.* = stated[quadSite(c, k)];
        image.black = .{ .rows = 2, .columns = 2, .levels = levels };
    }
    image.white = @splat(top);
    if (s.wb) |wb| image.color.as_shot_neutral = .{ wb[1] / wb[0], 1, wb[1] / wb[2] };
    fromDatabase(&image.color, m.exif);
    if (camera) |cam| {
        // Where the sensor clips, when that is below what the curve or the bits allow.
        if (cam.white) |w| if (r.cfa != null and scale * w > highest and scale * w > top / 2) {
            image.white = @splat(@min(top, scale * w));
        };
        if (cam.baseline_exposure) |b| image.color.baseline_exposure = b;
    }
    if (r.cfa == null) if (s.wb) |wb| balanced(&image.color, wb);
    if (note) |n| image.color.baseline_exposure -= nikon.pulledStops(n);
    image.orientation = orientationOf(m.exif);
    image.lens = nikon.lens(r, note, areas.crop);
    return image;
}

fn fromPentax(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const note = pentax.note(m);
    const r = try pentax.open(m, note, diag);
    const s = pentax.levels(note, r.cfa);
    const areas = pentax.areas(note, r);
    const image = try pentax.decode(gpa, pixels, io, r, diag);
    return finished(gpa, pixels, image, m, .{ .bits = r.bits, .black = s.black, .white = s.white, .wb = s.wb, .saved_highlights = s.saved_highlights, .active = areas.active, .crop = areas.crop }, diag);
}

fn fromSamsung(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const note = samsung.makerNote(m);
    const r = try samsung.open(m, diag);
    const s = samsung.levels(note);
    const areas = samsung.areas(note, r);
    var image = try samsung.decode(gpa, pixels, io, r, diag);
    image.lens = samsung.lens(note, areas.crop);
    // Written as signed numbers, black taken off: noise below it would be the brightest of whites.
    if (r.layout == .words) for (image.pixels) |*v| {
        if (v.* >> 15 != 0) v.* = 0;
    };
    return finished(gpa, pixels, image, m, .{ .bits = r.bits, .black = s.black, .wb = s.wb, .saved_highlights = s.saved_highlights, .active = areas.active, .crop = areas.crop }, diag);
}

/// What a file says of its samples, for `finished`; null where it says nothing.
const Stated = struct {
    bits: u4,
    /// Red, green on red rows, green on blue rows, blue.
    black: ?[4]u32,
    white: ?u32 = null,
    /// The multipliers of red, green and blue.
    wb: ?[3]f64,
    /// Taken a stop darker than asked, to save the highlights.
    saved_highlights: bool,
    active: Rect,
    crop: Rect,
};

/// `decoded`, whose samples come from `pixels`, with the levels, areas and colours `s` says, and
/// what only the database knows. Frees them on an error.
fn finished(gpa: Allocator, pixels: Allocator, decoded: SensorImage, m: Metadata, s: Stated, diag: ?*Diagnostic) Error!SensorImage {
    var image = decoded;
    errdefer discard(&image, gpa, pixels);
    image.active_area = s.active;
    image.crop = s.crop;
    const camera = cameraOf(m.exif);
    var black: [4]f32 = @splat(if (camera) |cam| cam.black orelse 0 else 0);
    if (s.black) |b| for (&black, b) |*o, v| {
        o.* = @floatFromInt(v);
    };
    const highest = std.mem.max(f32, &black);
    const top: f32 = @floatFromInt((@as(u32, 1) << s.bits) - 1);
    if (highest >= top) return fail(error.InvalidData, diag, "black level not below white");
    // The lowest of what is known.
    var white = top;
    if (s.white) |w| {
        const v: f32 = @floatFromInt(w);
        if (v > highest and v > top / 2) white = @min(white, v);
    }
    if (camera) |cam| if (cam.white) |w| {
        // Written for 14 bits, where a body has both.
        const v = if (w > top) @floor(w / 4) else w;
        if (v > highest) white = @min(white, v);
    };
    image.white = @splat(white);
    // By pattern position from the active area's corner.
    const levels = try gpa.alloc(f32, 4);
    for (levels, 0..) |*l, k| l.* = black[if (image.cfa) |c| quadSite(c.shifted(s.active.x, s.active.y), k) else k];
    image.black = .{ .rows = 2, .columns = 2, .levels = levels };
    if (s.wb) |wb| image.color.as_shot_neutral = .{ wb[1] / wb[0], 1, wb[1] / wb[2] };
    if (image.isGrey()) image.color = .grey else fromDatabase(&image.color, m.exif);
    if (camera) |cam| if (cam.baseline_exposure) |b| {
        image.color.baseline_exposure = b;
    };
    if (s.saved_highlights) image.color.baseline_exposure += 1;
    image.orientation = orientationOf(m.exif);
    return image;
}

/// The place, in a list of red, green on red rows, green on blue rows, blue, of position `k` (row
/// by row) of the pattern `c`.
fn quadSite(c: SensorImage.Cfa, k: usize) usize {
    const y: u32 = @intCast(k / 2);
    return switch (c.at(@intCast(k % 2), y)) {
        0 => 0,
        1 => if (c.at(0, y) == 0 or c.at(1, y) == 0) 1 else 2,
        else => 3,
    };
}

/// 12-bit levels at 14-bit scale.
fn times4(v: [4]u64) [4]u64 {
    var out: [4]u64 = undefined;
    for (&out, v) |*o, x| o.* = x *| 4;
    return out;
}

/// The neutral that Olympus red and blue multipliers (256 = green's) stand for.
fn neutralOf(wb: ?[2]u64) ?[3]f64 {
    const v = wb orelse return null;
    if (v[0] == 0 or v[1] == 0) return null;
    return .{ 256.0 / @as(f64, @floatFromInt(v[0])), 1, 256.0 / @as(f64, @floatFromInt(v[1])) };
}

fn fromDng(gpa: Allocator, pixels: Allocator, io: std.Io, m: Metadata, diag: ?*Diagnostic) Error!SensorImage {
    const r = try dng.open(m.tiff, diag);
    const a = r.active;
    for (0..r.samples) |c| {
        const b = r.black;
        for (0..b.rows) |y| for (0..b.columns) |x| {
            if (b.level(@intCast(y), @intCast(x), @intCast(c), r.samples) >= r.white[c]) {
                return fail(error.InvalidData, diag, "dng black level not below white");
            }
        };
    }

    var image = try dng.decodeInto(gpa, pixels, io, r, diag);
    errdefer discard(&image, gpa, pixels);
    image.cfa = r.cfa;
    for (&image.white, r.white) |*w, v| w.* = @floatCast(v);
    image.active_area = .{ .x = a.left, .y = a.top, .width = a.right - a.left, .height = a.bottom - a.top };
    // The crop may be fractional: rounded to whole sites, within the active area.
    const cx: u32 = @intFromFloat(@round(r.crop.x));
    const cy: u32 = @intFromFloat(@round(r.crop.y));
    image.crop = .{
        .x = a.left + cx,
        .y = a.top + cy,
        .width = @min(@as(u32, @intFromFloat(@round(r.crop.width))), image.active_area.width - cx),
        .height = @min(@as(u32, @intFromFloat(@round(r.crop.height))), image.active_area.height - cy),
    };
    image.black = try copyBlack(gpa, r);
    if (try clipLevel(gpa, io, image)) |level| {
        for (&image.white) |*w| w.* = @min(w.*, level);
    }
    if (r.opcodes[2]) |list| {
        const o = try dng_opcodes.optics(gpa, list, image.active_area, image.crop);
        image.lens = o.lens;
        image.shading = o.shading;
    }
    image.color = dngColor(m.ifd0);
    if (image.isGrey()) {
        const baseline = image.color.baseline_exposure;
        image.color = .grey;
        image.color.baseline_exposure = baseline;
    } else fromDatabase(&image.color, m.exif);
    image.orientation = orientationOf(m.exif);
    return image;
}

/// Sites at one level before it can be where the sensor clips.
const min_clipped = 100;
/// How many times those of the next level down, and all above it, they must be.
const clip_pile = 8;

/// The level where `image`'s samples pile up just under the white it states, when they do: some
/// cameras clip a little lower than they say, and the clipped sites would pass for light. Light
/// alone, or noise, never leaves one level many times fuller than the next.
fn clipLevel(gpa: Allocator, io: std.Io, image: SensorImage) Error!?f32 {
    const white = std.mem.min(f32, image.white[0..image.channels]);
    const lowest: u16 = @intFromFloat(@ceil(0.9 * white));
    if (@as(f32, @floatFromInt(lowest)) <= image.black.max()) return null;
    // One count a level from `lowest`, the last for the white and all above.
    const levels: usize = @as(usize, @intFromFloat(@ceil(white))) - lowest + 1;
    if (levels < 2) return null;
    // The picture alone: covered columns can hold anything.
    const a = image.crop;
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), a.height, 64);
    const ranges = std.math.divCeil(usize, a.height, grain) catch unreachable;
    const counts = try gpa.alloc(u32, levels * ranges);
    defer gpa.free(counts);
    @memset(counts, 0);
    const Job = struct {
        image: *const SensorImage,
        counts: []u32,
        levels: usize,
        lowest: u16,
        grain: usize,

        fn run(job: *const @This(), begin: usize, end: usize) void {
            const area = job.image.crop;
            const n = job.image.channels;
            const own = job.counts[begin / job.grain * job.levels ..][0..job.levels];
            for (begin..end) |y| {
                const row = job.image.pixels[((area.y + y) * job.image.width + area.x) * n ..][0 .. @as(usize, area.width) * n];
                // Most of a photo is darker: passed over a block at a time.
                const lanes = 32;
                var x: usize = 0;
                while (x < row.len) : (x += lanes) {
                    const block = row[x..@min(x + lanes, row.len)];
                    if (block.len == lanes) {
                        const v: @Vector(lanes, u16) = block[0..lanes].*;
                        if (!@reduce(.Or, v >= @as(@Vector(lanes, u16), @splat(job.lowest)))) continue;
                    }
                    for (block) |v| if (v >= job.lowest) {
                        own[@min(v - job.lowest, job.levels - 1)] += 1;
                    };
                }
            }
        }
    };
    const job: Job = .{ .image = &image, .counts = counts, .levels = levels, .lowest = lowest, .grain = grain };
    core.parallel.forRange(io, a.height, grain, &job, Job.run) catch return error.Canceled;
    const all = counts[0..levels];
    for (1..ranges) |r| for (all, counts[r * levels ..][0..levels]) |*o, c| {
        o.* += c;
    };
    const top = std.mem.findMax(u32, all[0 .. levels - 1]);
    const pile: u64 = all[top];
    if (pile < min_clipped) return null;
    var above: u64 = 0;
    for (all[top + 1 ..]) |c| above += c;
    // The next level the file uses: 8-bit files skip many.
    var k = top;
    const next: u64 = while (k > 0) {
        k -= 1;
        if (all[k] != 0) break all[k];
    } else 0;
    if (pile < clip_pile * above or pile < clip_pile * next) return null;
    return @floatFromInt(lowest + top);
}

/// The file's orientation tag; upright when it has none or a value outside 1 to 8.
fn orientationOf(e: Exif) core.Orientation {
    return core.Orientation.fromTag(e.orientation orelse return .normal) orelse .normal;
}

/// `v`, or 0 when it does not fit (an empty rectangle, then refused).
fn narrow(v: u64) u32 {
    return std.math.cast(u32, v) orelse 0;
}

fn copyBlack(gpa: Allocator, r: dng.Raw) Allocator.Error!SensorImage.Black {
    const b = r.black;
    var out: SensorImage.Black = .{ .rows = b.rows, .columns = b.columns };
    errdefer {
        gpa.free(out.levels);
        gpa.free(out.delta_h);
        gpa.free(out.delta_v);
    }
    if (b.levels != null) {
        out.levels = try gpa.alloc(f32, @as(usize, b.rows) * b.columns * r.samples);
        for (0..b.rows) |y| for (0..b.columns) |x| for (0..r.samples) |c| {
            out.levels[(y * b.columns + x) * r.samples + c] = @floatCast(b.level(@intCast(y), @intCast(x), @intCast(c), r.samples));
        };
    }
    if (b.delta_h) |d| out.delta_h = try copyReals(gpa, d);
    if (b.delta_v) |d| out.delta_v = try copyReals(gpa, d);
    return out;
}

fn copyReals(gpa: Allocator, v: Tiff.Reals) Allocator.Error![]f32 {
    const out = try gpa.alloc(f32, v.len());
    for (out, 0..) |*o, k| o.* = @floatCast(v.get(k));
    return out;
}

/// The colour tags of a DNG's IFD0, each dropped when implausible. Only cameras of three
/// colours have calibrations here.
pub fn dngColor(ifd0: Tiff.Ifd) Color {
    var c: Color = .{};
    var n: usize = 0;
    const sets = [2][4]u16{
        .{ T.color_matrix1, T.forward_matrix1, T.camera_calibration1, T.calibration_illuminant1 },
        .{ T.color_matrix2, T.forward_matrix2, T.camera_calibration2, T.calibration_illuminant2 },
    };
    for (sets) |set| {
        const cm = matrix(ifd0, set[0]) orelse continue;
        const illuminant = std.math.cast(u16, ifd0.int(set[3]) orelse 0) orelse 0;
        c.calibrations[n] = .{
            .illuminant = @fromBackingInt(@intCast(illuminant)),
            .color_matrix = cm,
            .forward_matrix = matrix(ifd0, set[1]),
            .camera_calibration = matrix(ifd0, set[2]),
        };
        n += 1;
    }
    if (n != 0) c.source = .file;
    if (positive(3, ifd0, T.analog_balance)) |v| c.analog_balance = v;
    c.as_shot_neutral = positive(3, ifd0, T.as_shot_neutral);
    if (positive(2, ifd0, T.as_shot_white_xy)) |xy| {
        if (xy[0] < 1 and xy[1] < 1) c.as_shot_white_xy = xy;
    }
    const baseline = (ifd0.real(T.baseline_exposure) orelse 0) + (ifd0.real(T.baseline_exposure_offset) orelse 0);
    if (std.math.isFinite(baseline) and @abs(baseline) <= Color.max_baseline_exposure) c.baseline_exposure = baseline;
    return c;
}

fn matrix(ifd: Tiff.Ifd, t: u16) ?Matrix {
    const v = ifd.reals(t, 9) orelse return null;
    if (v.len() != 9) return null;
    var m: Matrix = undefined;
    for (&m, 0..) |*x, k| x.* = v.get(k);
    return if (CameraDb.plausible(m)) m else null;
}

/// `n` values of `t`, each finite, above 0 and at most 100; null otherwise.
fn positive(comptime n: usize, ifd: Tiff.Ifd, t: u16) ?[n]f64 {
    const v = ifd.reals(t, n) orelse return null;
    if (v.len() != n) return null;
    var out: [n]f64 = undefined;
    for (&out, 0..) |*x, k| {
        x.* = v.get(k);
        if (!std.math.isFinite(x.*) or x.* <= 0 or x.* > 100) return null;
    }
    return out;
}

fn fromDatabase(color: *Color, exif: Exif) void {
    fillFrom(color, cameraOf(exif) orelse return);
}

fn cameraOf(exif: Exif) ?*const CameraDb.Camera {
    return CameraDb.find(exif.make orelse return null, exif.model orelse return null);
}

/// `camera`'s calibrations, when the file has none.
pub fn fillFrom(color: *Color, camera: *const CameraDb.Camera) void {
    if (color.source != .none or camera.calibrations.len == 0) return;
    for (camera.calibrations, 0..) |cal, k| color.calibrations[k] = cal;
    color.source = .database;
}

fn fail(err: anytype, diag: ?*Diagnostic, reason: []const u8) @TypeOf(err) {
    Diagnostic.set(diag, .{ .reason = reason });
    return err;
}

test {
    _ = @import("tests/load_test.zig");
}
