//! Measures denoise on a series of the same frame at several ISOs, the lowest the reference.
//! For each file: the noise model read from it, then its part (`--region`, in the camera's
//! picture; the centre by default) normalised, balanced as the reference, brought to the
//! reference's light (a gain per colour, by least squares), denoised, and compared with the
//! reference's part: PSNR of sRGB-encoded values after the demosaic, before and after. With
//! `--synthetic` the reference itself, given the file's noise as its model says, is denoised
//! instead (the truth then known but for the reference's own little noise).
//!
//! Usage: denoise-eval [--region X,Y,W,H] [--strength S] [--set FIELD=VALUE] [--synthetic]
//!                     [--out PREFIX] REFERENCE FILE...
//! `--out` writes PREFIX-N-{noisy,denoised}.ppm and PREFIX-ref.ppm to look at.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const denoise = kernels.denoise;

/// Sites left out along each edge of the part.
const edge = 24;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buf);
    const out = &stdout.interface;
    defer out.flush() catch {};

    var region: ?core.Rect = null;
    var settings: denoise.Settings = .{};
    var synthetic = false;
    var hot: ?kernels.hot_pixels.Settings = null;
    var prefix: ?[]const u8 = null;
    var files: std.ArrayList([]const u8) = .empty;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--region") and i + 1 < args.len) {
            i += 1;
            var it = std.mem.splitScalar(u8, args[i], ',');
            var v: [4]u32 = undefined;
            for (&v) |*o| o.* = try std.fmt.parseInt(u32, it.next() orelse return error.BadRegion, 10);
            region = .{ .x = v[0], .y = v[1], .width = v[2], .height = v[3] };
        } else if (std.mem.eql(u8, a, "--strength") and i + 1 < args.len) {
            i += 1;
            settings.strength = try std.fmt.parseFloat(f32, args[i]);
        } else if (std.mem.eql(u8, a, "--out") and i + 1 < args.len) {
            i += 1;
            prefix = args[i];
        } else if (std.mem.eql(u8, a, "--set") and i + 1 < args.len) {
            i += 1;
            var it = std.mem.splitScalar(u8, args[i], '=');
            const key = it.next().?;
            const value = try std.fmt.parseFloat(f32, it.next() orelse return error.BadSetting);
            const info = @typeInfo(denoise.Settings).@"struct";
            inline for (info.field_names) |name| {
                if (std.mem.eql(u8, key, name)) @field(settings, name) = value;
            }
        } else if (std.mem.eql(u8, a, "--hot") and i + 1 < args.len) {
            i += 1;
            hot = .{ .threshold = try std.fmt.parseFloat(f32, args[i]) };
        } else if (std.mem.eql(u8, a, "--synthetic")) {
            synthetic = true;
        } else try files.append(arena, a);
    }
    if (files.items.len < 2) {
        try out.writeAll("Usage: denoise-eval [--region X,Y,W,H] [--strength S] [--set FIELD=VALUE] [--synthetic] [--hot THRESHOLD] [--out PREFIX] REFERENCE FILE...\n");
        return 2;
    }

    if (hot) |hs| {
        // How many hot sites each whole picture has.
        for (files.items) |path| {
            var image = try load(gpa, io, path);
            defer image.deinit(gpa);
            var m = try kernels.normalize(gpa, io, image, image.crop);
            defer m.deinit(gpa);
            const b = kernels.Multipliers.asShot(image.color) orelse return error.NoBalance;
            try b.apply(io, &m);
            const fixed = try kernels.hot_pixels.apply(gpa, io, &m, hs);
            try out.print("{s}: {d} hot sites ({d:.4} %)\n", .{ std.fs.path.basename(path), fixed, 100 * @as(f64, @floatFromInt(fixed)) / @as(f64, @floatFromInt(m.samples.len)) });
        }
        return 0;
    }
    var ref_image = try load(gpa, io, files.items[0]);
    defer ref_image.deinit(gpa);
    const crop = ref_image.crop;
    const part: core.Rect = region orelse .{ .x = crop.width / 2 - 512, .y = crop.height / 2 - 512, .width = 1024, .height = 1024 };
    const area: core.Rect = .{ .x = crop.x + part.x, .y = crop.y + part.y, .width = part.width, .height = part.height };
    const balance = kernels.Multipliers.asShot(ref_image.color) orelse return error.NoBalance;
    const input = try kernels.input_color.derive(ref_image.color, .rec2020, .cat16);
    const to_srgb = core.color.Primaries.srgb.xyzToRgb().?.mul(core.color.Primaries.rec2020.rgbToXyz().?).mul(input.matrix);

    var ref = try kernels.normalize(gpa, io, ref_image, area);
    defer ref.deinit(gpa);
    const ref_model = try denoise.readModel(gpa, io, ref_image);
    try printModel(out, files.items[0], ref_model);
    var ref_balanced = try copyOf(gpa, ref);
    defer ref_balanced.deinit(gpa);
    try balance.apply(io, &ref_balanced);
    var ref_rgb = try kernels.demosaic.rcd(gpa, io, ref_balanced);
    defer ref_rgb.deinit(gpa);
    const gain = exposureGain(ref_rgb, to_srgb);
    if (prefix) |p| try writePpm(gpa, io, ref_rgb, to_srgb, gain, try std.fmt.allocPrint(arena, "{s}-ref.ppm", .{p}));

    for (files.items[1..], 1..) |path, n| {
        var image = try load(gpa, io, path);
        defer image.deinit(gpa);
        const model = (try denoise.readModel(gpa, io, image)) orelse {
            try out.print("{s}: no noise model\n", .{path});
            continue;
        };
        try printModel(out, path, model);
        var noisy = if (synthetic) try withNoise(gpa, ref, model, @intCast(n)) else try kernels.normalize(gpa, io, image, area);
        defer noisy.deinit(gpa);
        // Brought to the reference's light, colour by colour; the model scaled alike.
        const g = if (synthetic) [3]f32{ 1, 1, 1 } else matchGains(ref, noisy);
        try out.print("  gains to the reference {d:.3} {d:.3} {d:.3}\n", .{ g[0], g[1], g[2] });
        const ga = (g[0] + g[1] + g[2]) / 3;
        const scaled: denoise.Model = .{ .a = model.a * ga, .b = model.b * ga * ga };
        for (noisy.samples, 0..) |*v, k| v.* *= g[noisy.cfa.at(@intCast(k % noisy.width), @intCast(k / noisy.width))];
        try balance.apply(io, &noisy);
        var before = try kernels.demosaic.rcd(gpa, io, noisy);
        defer before.deinit(gpa);
        const t0 = std.Io.Timestamp.now(io, .awake);
        try denoise.apply(gpa, io, &noisy, area.x, area.y, scaled, balance, settings, false);
        const ms = @as(f64, @floatFromInt(t0.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds)) / std.time.ns_per_ms;
        var after = try kernels.demosaic.rcd(gpa, io, noisy);
        defer after.deinit(gpa);
        const s0 = score(ref_rgb, before, to_srgb, gain);
        const s1 = score(ref_rgb, after, to_srgb, gain);
        try out.print("  PSNR {d:.2} → {d:.2} dB (luma {d:.2} → {d:.2}, chroma {d:.2} → {d:.2})  {d:.0} ms for {d} Mpx\n", .{ s0.all, s1.all, s0.luma, s1.luma, s0.chroma, s1.chroma, ms, @as(f64, @floatFromInt(part.area())) / 1e6 });
        if (prefix) |p| {
            try writePpm(gpa, io, before, to_srgb, gain, try std.fmt.allocPrint(arena, "{s}-{d}-noisy.ppm", .{ p, n }));
            try writePpm(gpa, io, after, to_srgb, gain, try std.fmt.allocPrint(arena, "{s}-{d}-denoised.ppm", .{ p, n }));
        }
    }
    return 0;
}

fn load(gpa: std.mem.Allocator, io: std.Io, path: []const u8) !raw.SensorImage {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited64(core.limits.max_file_size));
    defer gpa.free(bytes);
    return raw.load(gpa, io, .init(bytes), null);
}

fn printModel(out: *std.Io.Writer, path: []const u8, model: ?denoise.Model) !void {
    const m = model orelse return out.print("{s}: no noise model\n", .{std.fs.path.basename(path)});
    try out.print("{s}: a {e:.3} b {e:.3}  σ at 0.18 {d:.5}, at 0.01 {d:.5}\n", .{ std.fs.path.basename(path), m.a, m.b, m.sigma(0.18), m.sigma(0.01) });
}

fn copyOf(gpa: std.mem.Allocator, m: kernels.Mosaic) !kernels.Mosaic {
    return .{ .width = m.width, .height = m.height, .samples = try gpa.dupe(f32, m.samples), .cfa = m.cfa };
}

fn withNoise(gpa: std.mem.Allocator, ref: kernels.Mosaic, model: denoise.Model, seed: u64) !kernels.Mosaic {
    const m = try copyOf(gpa, ref);
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    for (m.samples) |*v| v.* += model.sigma(v.*) * r.floatNorm(f32);
    return m;
}

/// Per colour, the gain that brings `noisy` to `ref` by least squares (clipped sites left out).
fn matchGains(ref: kernels.Mosaic, noisy: kernels.Mosaic) [3]f32 {
    var num: [3]f64 = @splat(0);
    var den: [3]f64 = @splat(0);
    for (ref.samples, noisy.samples, 0..) |a, b, k| {
        if (a > 0.9 or b > 0.9) continue;
        const c = ref.cfa.at(@intCast(k % ref.width), @intCast(k / ref.width));
        num[c] += @as(f64, a) * b;
        den[c] += @as(f64, b) * b;
    }
    var g: [3]f32 = undefined;
    for (&g, num, den) |*o, x, y| o.* = @floatCast(x / y);
    return g;
}

/// What brings the reference's mean light to 0.18.
fn exposureGain(img: core.Image, m: core.Mat3) f32 {
    const k = m.kernel();
    var sum: f64 = 0;
    for (img.pixels) |p| {
        const v: [4]f32 = k.apply(p);
        sum += (v[0] + v[1] + v[2]) / 3;
    }
    return @floatCast(0.18 / @max(sum / @as(f64, @floatFromInt(img.pixels.len)), 1e-6));
}

fn encoded(p: core.Pixel, k: core.Mat3.Kernel, gain: f32) [4]f32 {
    return core.transfer.srgbEncode(core.simd.clamp(k.apply(p) * core.simd.splat(gain), 0, 1));
}

const Score = struct { all: f64, luma: f64, chroma: f64 };

fn psnr(squares: f64, n: f64) f64 {
    return -10 * std.math.log10(@max(squares / n, 1e-20));
}

fn score(ref: core.Image, got: core.Image, m: core.Mat3, gain: f32) Score {
    const k = m.kernel();
    var all: f64 = 0;
    var luma: f64 = 0;
    var chroma: f64 = 0;
    var n: f64 = 0;
    for (edge..ref.height - edge) |y| for (edge..ref.width - edge) |x| {
        const a = encoded(ref.row(@intCast(y))[x], k, gain);
        const b = encoded(got.row(@intCast(y))[x], k, gain);
        var d: [3]f64 = undefined;
        for (&d, 0..) |*o, c| o.* = @as(f64, a[c]) - b[c];
        all += d[0] * d[0] + d[1] * d[1] + d[2] * d[2];
        const l = (d[0] + d[1] + d[2]) / 3;
        luma += l * l;
        chroma += (d[0] - l) * (d[0] - l) + (d[2] - l) * (d[2] - l);
        n += 1;
    };
    return .{ .all = psnr(all, 3 * n), .luma = psnr(luma, n), .chroma = psnr(chroma, 2 * n) };
}

fn writePpm(gpa: std.mem.Allocator, io: std.Io, img: core.Image, m: core.Mat3, gain: f32, path: []const u8) !void {
    const k = m.kernel();
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    try bytes.print(gpa, "P6\n{d} {d}\n255\n", .{ img.width, img.height });
    for (img.pixels) |p| {
        const e = encoded(p, k, gain);
        for (0..3) |c| try bytes.append(gpa, @intFromFloat(@round(e[c] * 255)));
    }
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = bytes.items });
}
