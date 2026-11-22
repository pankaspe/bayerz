//! Measures demosaicing on real photographs. A file's sensor is made half-size by superpixels
//! (each 2 × 2 cell one RGB pixel), which gives an RGB image without a mosaic's aliasing to
//! stand for the truth; it is mosaiced again with the pattern's RGGB, demosaiced by `rcd` and
//! by `bilinear`, and each result is compared with the truth: PSNR of the sRGB-encoded values,
//! and the mean ΔE 2000 (the primaries read as sRGB: for ranking, not colorimetry). Values
//! are clipped to [0, 1] first. The scores are given over every pixel and over the "detail"
//! ones, where the truth changes by more than `detail_step` (sRGB-encoded) to a neighbour: a
//! smooth sky is easy for any method. The time of `rcd` on the whole sensor is reported too
//! (second run, into a kept image).
//!
//! Usage: demosaic-eval [--crop PREFIX] FILE...
//! `--crop` also writes, for each file, a crop of the whole sensor's centre (full size, white
//! balanced, camera to Rec.2020 to sRGB, brightened) as PREFIX-N-rcd.ppm, PREFIX-N-bilinear.ppm and PREFIX-N-rcd-agx.ppm (tone mapped), to look at.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");

/// Pixels left out along each edge, where the demosaicers have less to go on.
const margin = 8;

/// The change to a neighbour from which a pixel counts as detail.
const detail_step = 0.04;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buf);
    const out = &stdout.interface;
    defer out.flush() catch {};
    var first: usize = 1;
    var crop_prefix: ?[]const u8 = null;
    if (args.len > 2 and std.mem.eql(u8, args[1], "--crop")) {
        crop_prefix = args[2];
        first = 3;
    }
    if (args.len <= first) {
        try out.writeAll("Usage: demosaic-eval [--crop PREFIX] FILE...\n");
        return 2;
    }
    var sum: [2][2]Score = @splat(@splat(.{}));
    var counted: usize = 0;
    for (args[first..], 0..) |path, n| {
        const crop: ?[]const u8 = if (crop_prefix) |p| try std.fmt.allocPrint(init.arena.allocator(), "{s}-{d}", .{ p, n }) else null;
        const r = evaluate(gpa, io, path, crop) catch |err| {
            try out.print("{s}: {t}\n", .{ path, err });
            continue;
        };
        try out.print("{s}  ({d:.1} % of pixels are detail)\n", .{ std.fs.path.basename(path), r.detail_share * 100 });
        inline for (.{ "rcd     ", "bilinear" }, 0..) |name, m| {
            try out.print("  {s}  all {d:.2} dB ΔE {d:.3}   detail {d:.2} dB ΔE {d:.3}\n", .{ name, r.scores[m][0].psnr, r.scores[m][0].delta_e, r.scores[m][1].psnr, r.scores[m][1].delta_e });
        }
        try out.print("  rcd on the whole sensor: {d:.1} ms\n", .{r.rcd_ms});
        for (&sum, r.scores) |*row, v| for (row, v) |*s, x| {
            s.psnr += x.psnr;
            s.delta_e += x.delta_e;
        };
        counted += 1;
    }
    if (counted == 0) return 1;
    const n: f64 = @floatFromInt(counted);
    try out.print("\n{d} files, mean over all pixels / detail pixels:\n", .{counted});
    inline for (.{ "rcd     ", "bilinear" }, 0..) |name, m| {
        try out.print("  {s}  all {d:.2} dB ΔE {d:.3}   detail {d:.2} dB ΔE {d:.3}\n", .{ name, sum[m][0].psnr / n, sum[m][0].delta_e / n, sum[m][1].psnr / n, sum[m][1].delta_e / n });
    }
    return 0;
}

const Score = struct { psnr: f64 = 0, delta_e: f64 = 0 };

/// Per method: the score over all pixels, and over the detail ones.
const Result = struct { scores: [2][2]Score, detail_share: f64, rcd_ms: f64 };

fn evaluate(gpa: std.mem.Allocator, io: std.Io, path: []const u8, crop: ?[]const u8) !Result {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited64(core.limits.max_file_size));
    defer gpa.free(bytes);
    var image = try raw.load(gpa, io, .init(bytes), null);
    defer image.deinit(gpa);

    var mosaic = try kernels.normalize(gpa, io, image, image.active_area);
    defer mosaic.deinit(gpa);
    if (kernels.Multipliers.asShot(image.color)) |m| try m.apply(io, &mosaic);
    if (!mosaic.cfa.isBayer()) return error.NotBayer;

    const t0 = std.Io.Timestamp.now(io, .awake);
    var whole = try core.Image.init(gpa, mosaic.width, mosaic.height);
    defer whole.deinit(gpa);
    try kernels.demosaic.rcdInto(io, mosaic, whole);
    const t1 = std.Io.Timestamp.now(io, .awake);
    try kernels.demosaic.rcdInto(io, mosaic, whole);
    const rcd_ms = @as(f64, @floatFromInt(t1.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds)) / std.time.ns_per_ms;
    _ = t0;
    if (crop) |prefix| {
        var floor_whole = try kernels.demosaic.bilinear(gpa, io, mosaic);
        defer floor_whole.deinit(gpa);
        // Camera RGB to sRGB, when the file gives enough to tell: else the camera's own RGB.
        var to_srgb: ?core.Mat3 = null;
        var to_working: ?core.Mat3 = null;
        if (kernels.input_color.derive(image.color, .rec2020, .cat16)) |input| {
            const out_of_working = core.color.Primaries.srgb.xyzToRgb().?.mul(core.color.Primaries.rec2020.rgbToXyz().?);
            to_srgb = out_of_working.mul(input.matrix);
            to_working = input.matrix;
        } else |_| {}
        try writeCrop(gpa, io, whole, prefix, "rcd", to_srgb, false);
        try writeCrop(gpa, io, floor_whole, prefix, "bilinear", to_srgb, false);
        try writeCrop(gpa, io, whole, prefix, "rcd-agx", to_working, true);
    }

    // The truth, and the mosaic made from it.
    var truth = try core.Image.init(gpa, mosaic.width / 2, mosaic.height / 2);
    defer truth.deinit(gpa);
    try kernels.demosaic.superpixel(io, mosaic, truth);
    var small: kernels.Mosaic = .{
        .width = truth.width,
        .height = truth.height,
        .samples = try gpa.alloc(f32, truth.width * truth.height),
        .cfa = .bayer("RGGB"),
    };
    defer small.deinit(gpa);
    for (0..truth.height) |y| for (0..truth.width) |x| {
        const px: [4]f32 = truth.row(@intCast(y))[x];
        small.samples[y * truth.width + x] = px[small.cfa.at(@intCast(x), @intCast(y))];
    };

    var ours = try kernels.demosaic.rcd(gpa, io, small);
    defer ours.deinit(gpa);
    var floor = try kernels.demosaic.bilinear(gpa, io, small);
    defer floor.deinit(gpa);
    const a = score(truth, ours);
    const b = score(truth, floor);
    return .{ .scores = .{ a.scores, b.scores }, .detail_share = a.detail_share, .rcd_ms = rcd_ms };
}

fn clip(p: core.Pixel) core.Pixel {
    return core.simd.clamp(p, 0, 1);
}

const Scored = struct { scores: [2]Score, detail_share: f64 };

fn score(truth: core.Image, got: core.Image) Scored {
    const to_xyz = (core.color.Primaries.srgb.rgbToXyz() orelse unreachable);
    const white = core.color.xyzOf(core.color.illuminant.d65, 1);
    var squares: [2]f64 = @splat(0);
    var delta: [2]f64 = @splat(0);
    var count: [2]f64 = @splat(0);
    for (margin..truth.height - margin) |y| for (margin..truth.width - margin) |x| {
        const a = clip(truth.row(@intCast(y))[x]);
        const b = clip(got.row(@intCast(y))[x]);
        const ea: [4]f32 = core.transfer.srgbEncode(a);
        const eb: [4]f32 = core.transfer.srgbEncode(b);
        const la = core.color.xyzToLab(to_xyz.apply(.{ a[0], a[1], a[2] }), white);
        const lb = core.color.xyzToLab(to_xyz.apply(.{ b[0], b[1], b[2] }), white);
        const de = core.color.deltaE2000(la, lb);
        var step: f32 = 0;
        for ([_][2]isize{ .{ 1, 0 }, .{ 0, 1 } }) |o| {
            const n: [4]f32 = core.transfer.srgbEncode(clip(truth.row(@intCast(@as(isize, @intCast(y)) + o[1]))[@intCast(@as(isize, @intCast(x)) + o[0])]));
            for (0..3) |k| step = @max(step, @abs(n[k] - ea[k]));
        }
        const is_detail = step > detail_step;
        for (0..2) |set| {
            if (set == 1 and !is_detail) continue;
            for (0..3) |k| {
                const d = @as(f64, ea[k]) - eb[k];
                squares[set] += d * d;
            }
            delta[set] += de;
            count[set] += 1;
        }
    };
    var r: Scored = .{ .scores = undefined, .detail_share = count[1] / count[0] };
    for (&r.scores, 0..) |*s, set| {
        s.* = .{ .psnr = -10 * std.math.log10(@max(squares[set] / (count[set] * 3), 1e-20)), .delta_e = delta[set] / count[set] };
    }
    return r;
}

/// 400 × 300 of the image's centre as a binary PPM, sRGB-encoded (or AgX tone mapped, when
/// `matrix` takes it to Rec.2020) after a gain that puts the crop's mean at 0.18.
fn writeCrop(gpa: std.mem.Allocator, io: std.Io, img: core.Image, prefix: []const u8, name: []const u8, matrix: ?core.Mat3, tone_map: bool) !void {
    const w: u32 = @min(400, img.width);
    const h: u32 = @min(300, img.height);
    const x0 = (img.width - w) / 2;
    const y0 = (img.height - h) / 2;
    const kernel: ?core.Mat3.Kernel = if (matrix) |m| m.kernel() else null;
    var mean: f64 = 0;
    for (0..h) |y| for (0..w) |x| {
        var p: core.Pixel = img.row(@intCast(y0 + y))[x0 + x];
        if (kernel) |k| p = k.apply(p);
        const v: [4]f32 = p;
        mean += (v[0] + v[1] + v[2]) / 3;
    };
    const gain: f32 = @floatCast(0.18 / @max(mean / (@as(f64, w) * h), 1e-6));
    const path = try std.fmt.allocPrint(gpa, "{s}-{s}.ppm", .{ prefix, name });
    defer gpa.free(path);
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    try bytes.print(gpa, "P6\n{d} {d}\n255\n", .{ w, h });
    for (0..h) |y| for (0..w) |x| {
        var p: core.Pixel = img.row(@intCast(y0 + y))[x0 + x];
        if (kernel) |k| p = k.apply(p);
        const scaled = p * core.simd.splat(gain);
        const e: [4]f32 = if (tone_map) kernels.agx.toSrgb(scaled) else core.transfer.srgbEncode(clip(scaled));
        for (0..3) |k| try bytes.append(gpa, @intFromFloat(@round(e[k] * 255)));
    };
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = bytes.items });
}
