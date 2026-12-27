//! Runs the developing chain on one RAW file on the CPU and on the GPU, stage by stage, and says
//! where the two part ways: for each stage the largest difference (absolute and relative), how many
//! values differ by more than a series of thresholds, how many NaNs and infinities each side has,
//! and the worst positions with both values and the input the stage was given. Then the output
//! samples: what the CPU's float picture and the GPU's quantise to, and what the GPU's own
//! quantisation kernel makes of it.
//!
//! Usage: gpu-diff FILE [--device N] [--ev STOPS] [--region X,Y,W,H] [--worst N]
//!
//! `--region` cuts the developed picture down to a rectangle (in its own coordinates), to save
//! memory on a small machine: both sides develop the same cut. The file is read in this
//! process (no helper): it is a diagnostic, not the program.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const gpu = @import("bz_gpu");
const Writer = std.Io.Writer;

const thresholds = [_]f32{ 1e-6, 1e-5, 1e-4, 1e-3, 1e-2, 1e-1 };

/// How two arrays of floats differ (`lanes` per element: 1 for a mosaic, 4 for a picture).
const Comparison = struct {
    count: usize = 0,
    nan_a: usize = 0,
    nan_b: usize = 0,
    inf_a: usize = 0,
    inf_b: usize = 0,
    max_abs: f32 = 0,
    max_rel: f32 = 0,
    sum_abs: f64 = 0,
    /// How many values differ by more than `thresholds[i]`.
    beyond: [thresholds.len]usize = @splat(0),
    worst: [max_worst]Worst = undefined,
    worst_len: usize = 0,

    const max_worst = 16;
    const Worst = struct { index: usize, a: f32, b: f32, diff: f32 };

    /// A difference to place among the worst, if it is large enough.
    fn consider(c: *Comparison, limit: usize, w: Worst) void {
        const keep = @min(limit, max_worst);
        if (keep == 0) return;
        if (c.worst_len == keep and w.diff <= c.worst[keep - 1].diff) return;
        var at = c.worst_len;
        if (at == keep) at -= 1 else c.worst_len += 1;
        // Insertion, largest first.
        while (at > 0 and c.worst[at - 1].diff < w.diff) : (at -= 1) c.worst[at] = c.worst[at - 1];
        c.worst[at] = w;
    }
};

/// A finite difference, or infinity for a value finite on one side only: a NaN or an infinity
/// that differs is the largest difference there is.
fn difference(a: f32, b: f32) f32 {
    const fa = std.math.isFinite(a);
    const fb = std.math.isFinite(b);
    if (fa and fb) return @abs(a - b);
    if (!fa and !fb and (std.math.isNan(a) == std.math.isNan(b)) and (std.math.isNan(a) or std.math.sign(a) == std.math.sign(b))) return 0;
    return std.math.inf(f32);
}

fn compare(a: []const f32, b: []const f32, worst_limit: usize) Comparison {
    std.debug.assert(a.len == b.len);
    var c: Comparison = .{ .count = a.len };
    for (a, b, 0..) |x, y, i| {
        c.nan_a += @intFromBool(std.math.isNan(x));
        c.nan_b += @intFromBool(std.math.isNan(y));
        c.inf_a += @intFromBool(std.math.isInf(x));
        c.inf_b += @intFromBool(std.math.isInf(y));
        const d = difference(x, y);
        if (d == 0) continue;
        c.max_abs = @max(c.max_abs, d);
        if (std.math.isFinite(d)) {
            c.sum_abs += d;
            c.max_rel = @max(c.max_rel, d / @max(@max(@abs(x), @abs(y)), 1e-6));
        } else c.max_rel = std.math.inf(f32);
        for (thresholds, &c.beyond) |t, *n| n.* += @intFromBool(d > t);
        c.consider(worst_limit, .{ .index = i, .a = x, .b = y, .diff = d });
    }
    return c;
}

const Args = struct {
    file: []const u8,
    device: ?usize = null,
    ev: f32 = 0,
    region: ?[4]u32 = null,
    worst: usize = 8,
};

fn parseArgs(args: []const []const u8) ?Args {
    if (args.len < 2) return null;
    var a: Args = .{ .file = args[1] };
    var i: usize = 2;
    while (i < args.len) : (i += 1) {
        const opt = args[i];
        if (i + 1 >= args.len) return null;
        i += 1;
        const value = args[i];
        if (std.mem.eql(u8, opt, "--device")) {
            a.device = std.fmt.parseInt(usize, value, 10) catch return null;
        } else if (std.mem.eql(u8, opt, "--ev")) {
            a.ev = std.fmt.parseFloat(f32, value) catch return null;
        } else if (std.mem.eql(u8, opt, "--worst")) {
            a.worst = std.fmt.parseInt(usize, value, 10) catch return null;
        } else if (std.mem.eql(u8, opt, "--region")) {
            var it = std.mem.splitScalar(u8, value, ',');
            var r: [4]u32 = undefined;
            for (&r) |*v| v.* = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null;
            if (it.next() != null or r[2] == 0 or r[3] == 0) return null;
            a.region = r;
        } else return null;
    }
    return a;
}

const usage = "Usage: gpu-diff FILE [--device N] [--ev STOPS] [--region X,Y,W,H] [--worst N]\n";

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buf);
    const out = &stdout.interface;
    defer out.flush() catch {};
    const args = parseArgs(argv) orelse {
        try out.writeAll(usage);
        return 2;
    };

    const bytes = std.Io.Dir.cwd().readFileAlloc(io, args.file, gpa, .limited64(core.limits.max_file_size)) catch |err| {
        try out.print("{s}: cannot read ({t})\n", .{ args.file, err });
        return 1;
    };
    defer gpa.free(bytes);
    var diag: core.Diagnostic = .{ .reason = "" };
    var image = raw.load(gpa, io, .init(bytes), &diag) catch |err| {
        try out.print("{s}: cannot decode ({t}: {f})\n", .{ args.file, err, diag });
        return 1;
    };
    defer image.deinit(gpa);
    image.orientation = .normal; // positions are the sensor's, not the turned picture's
    if (args.region) |r| {
        if (r[0] + r[2] > image.crop.width or r[1] + r[3] > image.crop.height) {
            try out.print("the region is outside the {d} x {d} picture\n", .{ image.crop.width, image.crop.height });
            return 2;
        }
        image.crop = .{ .x = image.crop.x + r[0], .y = image.crop.y + r[1], .width = r[2], .height = r[3] };
    }
    return diff(gpa, io, out, image, args) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {
            try out.print("failed: {t}\n", .{err});
            return 1;
        },
    };
}

const Error = anyerror;

fn diff(gpa: std.mem.Allocator, io: std.Io, out: *Writer, image: raw.SensorImage, args: Args) Error!u8 {
    if (image.cfa) |cfa| {
        if (cfa.cell() == null) return error.NotBayer;
    } else if (!kernels.linear.holds(image)) return error.NotMosaic;
    const input = try kernels.input_color.derive(image.color, .rec2020, .cat16);

    var context = gpu.Context.init(gpa, .{ .validation = false, .device_index = args.device }) catch |err| {
        try out.print("no GPU to compare with: {t}\n", .{err});
        return 1;
    };
    defer context.deinit();
    var pipeline = try gpu.Pipeline.init(&context, io);
    defer pipeline.deinit();
    const w = image.crop.width;
    const h = image.crop.height;
    try out.print("{s}: {d} x {d} (the camera's crop at {d},{d}), device {s}, {d:.1} EV\n\n", .{ args.file, w, h, image.crop.x, image.crop.y, context.deviceName(), args.ev });
    try out.print("{s:<14} {s:>10} {s:>9} {s:>9} {s:>10} {s:>10}", .{ "stage", "values", "NaN c/g", "Inf c/g", "max abs", "max rel" });
    for (thresholds) |t| try out.print(" {s:>4}{e:.0}", .{ ">", t });
    try out.writeAll("\n");

    const opts: gpu.Pipeline.Options = .{ .ev = args.ev };
    // The CPU chain, stage by stage; only the last stage's data is kept for context.
    var first_bad: ?gpu.Pipeline.Stage = null;

    var previous_pixels: ?core.Image = null;
    defer if (previous_pixels) |*p| p.deinit(gpa);

    // Linear raw has no mosaic: its first stage is the picture.
    if (image.cfa != null) {
        var mosaic = try kernels.normalize(gpa, io, image, image.crop);
        defer mosaic.deinit(gpa);
        // normalize
        {
            var g = try pipeline.developUpTo(gpa, image, opts, .normalize);
            defer g.deinit(gpa);
            const c = compare(mosaic.samples, g.mosaic, args.worst);
            try report(out, "normalize", c);
            if (c.max_abs > 0 and first_bad == null) first_bad = .normalize;
            try worstOfMosaic(out, c, mosaic, w);
        }
        // white balance
        try input.multipliers.apply(io, &mosaic);
        {
            var g = try pipeline.developUpTo(gpa, image, opts, .white_balance);
            defer g.deinit(gpa);
            const c = compare(mosaic.samples, g.mosaic, args.worst);
            try report(out, "white balance", c);
            if (c.max_abs > 0 and first_bad == null) first_bad = .white_balance;
            try worstOfMosaic(out, c, mosaic, w);
        }
    }
    // The rest on the CPU as the engine makes it (hot pixels, highlights, CA, false colours,
    // fringe, lens: whatever the default making holds), not rebuilt here stage by stage.
    var based = try kernels.develop.base(gpa, io, image, .{}, opts.making());
    defer based.deinit(gpa);
    try stage(gpa, out, &pipeline, image, opts, .demosaic, "base", based, &previous_pixels, args.worst, &first_bad);
    var scene = try kernels.develop.scene(gpa, io, image, .{}, opts);
    defer scene.deinit(gpa);
    try stage(gpa, out, &pipeline, image, opts, .input_color, "scene", scene, &previous_pixels, args.worst, &first_bad);
    var rgb = try kernels.develop.develop(gpa, io, image, opts);
    defer rgb.deinit(gpa);
    var gpu_agx = try pipeline.develop(gpa, image, opts);
    defer gpu_agx.deinit(gpa);
    {
        const c = compare(floats(rgb), floats(gpu_agx), args.worst);
        try report(out, "picture", c);
        if (c.max_abs > 0 and first_bad == null) first_bad = .agx;
        try worstOfPicture(out, c, rgb.width, previous_pixels, rgb, gpu_agx);
    }
    try out.writeAll("\n");
    if (first_bad) |s| {
        try out.print("first stage with a difference: {t}\n\n", .{s});
    } else try out.writeAll("no stage differs at all\n\n");

    try samples(gpa, io, out, image, opts, &pipeline, rgb, gpu_agx, previous_pixels, args.worst);
    return 0;
}

fn floats(i: core.Image) []const f32 {
    return @as([*]const f32, @ptrCast(i.pixels.ptr))[0 .. i.pixels.len * 4];
}

/// One picture stage: the GPU run up to it against the CPU's `cpu`, then `cpu` becomes the
/// context (the input of the next stage) by being copied into `previous`.
fn stage(
    gpa: std.mem.Allocator,
    out: *Writer,
    pipeline: *gpu.Pipeline,
    image: raw.SensorImage,
    opts: gpu.Pipeline.Options,
    last: gpu.Pipeline.Stage,
    name: []const u8,
    cpu: core.Image,
    previous: *?core.Image,
    worst: usize,
    first_bad: *?gpu.Pipeline.Stage,
) !void {
    var g = try pipeline.developUpTo(gpa, image, opts, last);
    defer g.deinit(gpa);
    const c = compare(floats(cpu), floats(g.picture), worst);
    try report(out, name, c);
    if (c.max_abs > 0 and first_bad.* == null) first_bad.* = last;
    try worstOfPicture(out, c, cpu.width, previous.*, cpu, g.picture);
    // The next stage's context is this stage's CPU picture.
    if (previous.*) |*p| p.deinit(gpa);
    const copy = try core.Image.init(gpa, cpu.width, cpu.height);
    @memcpy(copy.pixels, cpu.pixels);
    previous.* = copy;
}

fn report(out: *Writer, name: []const u8, c: Comparison) !void {
    try out.print("{s:<14} {d:>10} {d:>4}/{d:<4} {d:>4}/{d:<4} {e:>10.2} {e:>10.2}", .{ name, c.count, c.nan_a, c.nan_b, c.inf_a, c.inf_b, c.max_abs, c.max_rel });
    for (c.beyond) |n| try out.print(" {d:>5}", .{n});
    try out.writeAll("\n");
}

fn worstOfMosaic(out: *Writer, c: Comparison, m: kernels.Mosaic, width: u32) !void {
    for (c.worst[0..c.worst_len]) |w| {
        const x = w.index % width;
        const y = w.index / width;
        try out.print("    at {d},{d} (colour {d}): cpu {e:.6} gpu {e:.6}\n", .{ x, y, m.cfa.at(@intCast(x), @intCast(y)), w.a, w.b });
    }
}

fn worstOfPicture(out: *Writer, c: Comparison, width: u32, input: ?core.Image, cpu: core.Image, gpu_pic: core.Image) !void {
    _ = gpu_pic;
    for (c.worst[0..c.worst_len]) |w| {
        const pixel = w.index / 4;
        const lane = w.index % 4;
        const x = pixel % width;
        const y = pixel / width;
        try out.print("    at {d},{d} lane {d}: cpu {e:.6} gpu {e:.6}", .{ x, y, lane, w.a, w.b });
        if (input) |p| {
            const q: [4]f32 = p.pixels[pixel];
            try out.print("   (input there: {e:.4} {e:.4} {e:.4})", .{ q[0], q[1], q[2] });
        }
        const r: [4]f32 = cpu.pixels[pixel];
        try out.print("   (cpu pixel {e:.4} {e:.4} {e:.4})\n", .{ r[0], r[1], r[2] });
    }
}

/// The output samples: the CPU's quantisation of both float pictures, and the GPU kernel's.
fn samples(
    gpa: std.mem.Allocator,
    io: std.Io,
    out: *Writer,
    image: raw.SensorImage,
    opts: gpu.Pipeline.Options,
    pipeline: *gpu.Pipeline,
    cpu_agx: core.Image,
    gpu_agx: core.Image,
    input: ?core.Image,
    worst: usize,
) !void {
    var a = try codec.Raster.quantize(gpa, io, cpu_agx, .@"8", .rgb, .normal);
    defer a.deinit(gpa);
    var b = try codec.Raster.quantize(gpa, io, gpu_agx, .@"8", .rgb, .normal);
    defer b.deinit(gpa);
    var k = try pipeline.render(gpa, image, opts, .@"8", .rgb);
    defer k.deinit(gpa);
    try out.writeAll("8-bit RGB samples (steps of 1/255)\n");
    try sampleReport(out, "cpu picture vs gpu picture, both quantised on the CPU", a.samples.@"8", b.samples.@"8", cpu_agx, gpu_agx, input, worst);
    try sampleReport(out, "gpu picture quantised on the CPU vs by the GPU's kernel", b.samples.@"8", k.samples.@"8", cpu_agx, gpu_agx, input, worst);
    try sampleReport(out, "cpu chain vs the GPU's whole render (picture and kernel)", a.samples.@"8", k.samples.@"8", cpu_agx, gpu_agx, input, worst);
}

fn sampleReport(out: *Writer, title: []const u8, a: []const u8, b: []const u8, cpu: core.Image, gpu_pic: core.Image, input: ?core.Image, worst: usize) !void {
    var by: [6]usize = @splat(0); // differing by 1, 2, 3 to 4, 5 to 8, 9 to 64, over 64
    var worst_pos: [8]usize = undefined;
    var worst_len: usize = 0;
    var worst_diff: [8]u8 = undefined;
    for (a, b, 0..) |x, y, i| {
        const d: u8 = if (x > y) x - y else y - x;
        if (d == 0) continue;
        const slot: usize = if (d == 1) 0 else if (d == 2) 1 else if (d <= 4) 2 else if (d <= 8) 3 else if (d <= 64) 4 else 5;
        by[slot] += 1;
        const keep = @min(worst, worst_pos.len);
        if (keep == 0 or (worst_len == keep and d <= worst_diff[keep - 1])) continue;
        var at = worst_len;
        if (at == keep) at -= 1 else worst_len += 1;
        while (at > 0 and worst_diff[at - 1] < d) : (at -= 1) {
            worst_diff[at] = worst_diff[at - 1];
            worst_pos[at] = worst_pos[at - 1];
        }
        worst_diff[at] = d;
        worst_pos[at] = i;
    }
    var total: usize = 0;
    for (by) |n| total += n;
    try out.print("  {s}\n    {d} of {d} samples differ ({d:.3} %): by 1: {d}, 2: {d}, 3-4: {d}, 5-8: {d}, 9-64: {d}, over 64: {d}\n", .{
        title, total, a.len, 100 * @as(f64, @floatFromInt(total)) / @as(f64, @floatFromInt(@max(a.len, 1))), by[0], by[1], by[2], by[3], by[4], by[5],
    });
    for (worst_pos[0..worst_len], worst_diff[0..worst_len]) |i, d| {
        const pixel = i / 3;
        const channel = i % 3;
        const x = pixel % cpu.width;
        const y = pixel / cpu.width;
        const c: [4]f32 = cpu.pixels[pixel];
        const g: [4]f32 = gpu_pic.pixels[pixel];
        try out.print("    at {d},{d} channel {d}: {d} against {d} (by {d}); float cpu {d:.6} gpu {d:.6}", .{ x, y, channel, a[i], b[i], d, c[channel], g[channel] });
        if (input) |p| {
            const q: [4]f32 = p.pixels[pixel];
            try out.print("; colour stage input {e:.4} {e:.4} {e:.4}", .{ q[0], q[1], q[2] });
        }
        try out.writeAll("\n");
    }
}

test "the comparison counts, ranks and flags what differs" {
    const a = [_]f32{ 1, 2, 3, std.math.nan(f32), 5, std.math.inf(f32), 7, 8 };
    const b = [_]f32{ 1, 2.0000005, 3.01, std.math.nan(f32), std.math.nan(f32), std.math.inf(f32), 7.5, 8 };
    const c = compare(&a, &b, 3);
    try std.testing.expectEqual(@as(usize, 8), c.count);
    try std.testing.expectEqual(@as(usize, 1), c.nan_a);
    try std.testing.expectEqual(@as(usize, 2), c.nan_b);
    try std.testing.expectEqual(@as(usize, 1), c.inf_a);
    try std.testing.expectEqual(@as(usize, 1), c.inf_b);
    // The NaN on one side only is the worst difference there is; then 0.5, then 0.01.
    try std.testing.expect(std.math.isInf(c.max_abs));
    try std.testing.expectEqual(@as(usize, 3), c.worst_len);
    try std.testing.expectEqual(@as(usize, 4), c.worst[0].index);
    try std.testing.expectEqual(@as(usize, 6), c.worst[1].index);
    try std.testing.expectEqual(@as(usize, 2), c.worst[2].index);
    // Beyond 1e-6: 3.01, the NaN, 7.5 (the 2.0000005 is under it): three; beyond 1e-1: two.
    try std.testing.expectEqual(@as(usize, 3), c.beyond[0]);
    try std.testing.expectEqual(@as(usize, 2), c.beyond[4 + 1]);
    // Equal NaNs and equal infinities are no difference; a sign flip is.
    try std.testing.expectEqual(@as(f32, 0), difference(std.math.nan(f32), std.math.nan(f32)));
    try std.testing.expectEqual(@as(f32, 0), difference(std.math.inf(f32), std.math.inf(f32)));
    try std.testing.expect(std.math.isInf(difference(std.math.inf(f32), -std.math.inf(f32))));
}

test "arguments" {
    const ok = parseArgs(&.{ "gpu-diff", "a.orf", "--device", "1", "--ev", "0.5", "--region", "10,20,30,40", "--worst", "4" }).?;
    try std.testing.expectEqualStrings("a.orf", ok.file);
    try std.testing.expectEqual(@as(?usize, 1), ok.device);
    try std.testing.expectEqual(@as(f32, 0.5), ok.ev);
    try std.testing.expectEqual([4]u32{ 10, 20, 30, 40 }, ok.region.?);
    try std.testing.expectEqual(@as(usize, 4), ok.worst);
    try std.testing.expect(parseArgs(&.{"gpu-diff"}) == null);
    try std.testing.expect(parseArgs(&.{ "gpu-diff", "a", "--region", "1,2,3" }) == null);
    try std.testing.expect(parseArgs(&.{ "gpu-diff", "a", "--region", "1,2,0,4" }) == null);
    try std.testing.expect(parseArgs(&.{ "gpu-diff", "a", "--bogus", "1" }) == null);
    try std.testing.expect(parseArgs(&.{ "gpu-diff", "a", "--device" }) == null);
}
