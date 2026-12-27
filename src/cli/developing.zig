//! Developing for the commands: a RAW file decoded once (in the sandboxed helper), then developed
//! as many times as a command needs (`compare` develops two edits of one file) on the GPU when
//! it can and on the CPU otherwise, with what went wrong reported the same way everywhere.

const std = @import("std");
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const gpu = @import("bz_gpu");
const raw = @import("bz_raw");
const reading = @import("reading.zig");
const cli = @import("root.zig");

pub const Backend = enum { auto, gpu, cpu };

/// `--backend` and `--device`, as the commands that develop take them; the help's words.
pub const usage = "[--backend auto|gpu|cpu] [--device N]";
pub const description = "Device:\n  --backend says where the picture is developed: the GPU (Vulkan), the " ++
    "CPU, or auto (the default: the GPU if there is a suitable one, else the CPU, and the CPU " ++
    "when the GPU fails). The two give the same picture to within a step of 8 bits, not the same " ++
    "bytes. --device N picks the N-th device Vulkan lists instead of the best one.";

/// Reads `--backend` or `--device` at `args[k]` (its value next), for command `name`. Returns
/// null when `args[k]` is neither, else whether it was taken (and `k` moved past the value), or
/// the code of a usage failure it reported.
pub fn option(ctx: *const cli.Context, comptime name: []const u8, k: *usize, backend: *Backend, device: *?usize) cli.Error!?union(enum) { taken, failed: cli.ExitCode } {
    const arg = ctx.args[k.*];
    const is_backend = std.mem.eql(u8, arg, "--backend");
    if (!is_backend and !std.mem.eql(u8, arg, "--device")) return null;
    k.* += 1;
    if (k.* == ctx.args.len) return .{ .failed = try ctx.fail(.usage, name ++ ": {s} needs a value", .{arg}) };
    const value = ctx.args[k.*];
    if (is_backend) {
        backend.* = std.meta.stringToEnum(Backend, value) orelse
            return .{ .failed = try ctx.fail(.usage, name ++ ": --backend is auto, gpu or cpu, not '{f}'", .{cli.text(value)}) };
    } else {
        device.* = std.fmt.parseInt(usize, value, 10) catch
            return .{ .failed = try ctx.fail(.usage, name ++ ": --device is a number (0 is the first), not '{f}'", .{cli.text(value)}) };
    }
    return .taken;
}

/// What part of the picture a command develops, and how large: in the upright picture's pixels.
pub const Frame = struct {
    /// Empty: all of it.
    region: core.Rect = .{},
    /// The longest side of the result; 0, or more than the region's: the region's own size
    /// (never enlarged).
    long_side: u32 = 0,
    /// The size an export recipe gives the whole picture, in place of `long_side`.
    sized: ?@import("bz_export").Recipe = null,
};

/// The kernels' view (in the sensor's orientation) of `frame` of the picture `crop` keeps of
/// `image`; `error.OutOfBounds` when the region is not within it.
pub fn viewOf(image: raw.SensorImage, crop: kernels.crop.Crop, frame: Frame) error{OutOfBounds}!kernels.develop.View {
    const upright = kernels.develop.framedSize(image, crop);
    const r: core.Rect = if (frame.region.isEmpty()) .sized(upright[0], upright[1]) else frame.region;
    if (r.isEmpty() or r.right() > upright[0] or r.bottom() > upright[1]) return error.OutOfBounds;
    var size: [2]u32 = .{ r.width, r.height };
    const long = @max(r.width, r.height);
    if (frame.sized) |*recipe| if (frame.region.isEmpty()) {
        size = recipe.pixels(size);
        return kernels.develop.framedView(image, crop, r, size[0], size[1]);
    };
    if (frame.long_side != 0 and frame.long_side < long) {
        const f = @as(f64, @floatFromInt(frame.long_side)) / @as(f64, @floatFromInt(long));
        for (&size) |*s| s.* = @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(s.*)) * f))));
    }
    return kernels.develop.framedView(image, crop, r, size[0], size[1]);
}

/// `X,Y,W,H`, whole numbers, W and H not 0.
pub fn parseRect(text: []const u8) ?core.Rect {
    var it = std.mem.splitScalar(u8, text, ',');
    var v: [4]u32 = undefined;
    for (&v) |*x| x.* = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null;
    if (it.next() != null or v[2] == 0 or v[3] == 0) return null;
    return .{ .x = v[0], .y = v[1], .width = v[2], .height = v[3] };
}

const Gpu = struct {
    context: gpu.Context,
    pipeline: gpu.Pipeline,
};

pub const Session = struct {
    ctx: *const cli.Context,
    file: []const u8,
    decoded: reading.Decoded,
    backend: Backend,
    device: ?usize,
    /// Set up on the first develop that tries the GPU; on the heap, so the pipeline's pointer to
    /// its context stays put.
    gpu_state: ?*Gpu = null,
    /// Where the last picture was developed.
    used: Backend = .cpu,
    device_name: [256]u8 = undefined,
    device_len: usize = 0,
    /// Why the GPU was given up for the CPU, when it was.
    fallback: ?[]const u8 = null,
    /// What the file says about itself, as JSON, when asked at `open` and read.
    summary: ?[]u8 = null,
    /// When set, the phases of each develop are marked in it.
    phases: ?*core.Phases = null,
    /// The samples a picture is made of: RGB, or CMYK when the options name a CMYK device.
    channels: codec.Raster.Channels = .rgb,
    /// Keep the CPU's base for a next develop: for commands that develop more than once.
    keep: bool = false,
    /// The CPU's last base, kept for the next develop of the same view and highlight method (the
    /// GPU keeps its own).
    cpu_base: ?struct { view: kernels.develop.Resolved, made: kernels.develop.Making.Key, image: core.Image } = null,

    pub fn deinit(s: *Session) void {
        if (s.cpu_base) |*b| b.image.deinit(s.ctx.gpa);
        if (s.gpu_state) |g| {
            g.pipeline.deinit();
            g.context.deinit();
            s.ctx.gpa.destroy(g);
        }
        s.decoded.deinit(s.ctx.gpa);
        if (s.summary) |m| s.ctx.gpa.free(m);
        s.* = undefined;
    }

    /// A session for `decoded` (owned from here), read elsewhere.
    pub fn of(ctx: *const cli.Context, file: []const u8, decoded: reading.Decoded, backend: Backend, device: ?usize) Session {
        return .{ .ctx = ctx, .file = file, .decoded = decoded, .backend = backend, .device = device };
    }

    /// Points the session at another file (a batch develops many with one GPU set up): the
    /// previous file's samples and kept bases are freed; failures are reported through `ctx`.
    pub fn retarget(s: *Session, ctx: *const cli.Context, file: []const u8, decoded: reading.Decoded) void {
        s.decoded.deinit(s.ctx.gpa);
        if (s.cpu_base) |*b| b.image.deinit(s.ctx.gpa);
        s.cpu_base = null;
        if (s.gpu_state) |g| g.pipeline.forget();
        s.ctx = ctx;
        s.file = file;
        s.decoded = decoded;
    }

    /// The name of the device of the last GPU develop.
    pub fn deviceName(s: *const Session) []const u8 {
        return s.device_name[0..s.device_len];
    }

    /// The picture with `options`, upright, `channels` of `bits`; or the code of the failure reported.
    pub fn develop(s: *Session, options: kernels.develop.Options, bits: codec.Raster.Depth) cli.Error!Developed {
        const view = kernels.develop.wholeView(s.decoded.image, options.crop) catch |err| return .{ .failed = try failure(s.ctx, s.file, err) };
        return s.developView(view, options, bits);
    }

    /// `develop` of `view` (in the sensor's orientation: see `viewOf`). The first half of the
    /// chain is kept, so developing the same view again with other options costs only the second.
    pub fn developView(s: *Session, view: kernels.develop.View, options: kernels.develop.Options, bits: codec.Raster.Depth) cli.Error!Developed {
        const ctx = s.ctx;
        if (s.backend != .cpu and s.fallback == null) {
            if (s.onGpu(view, options, bits)) |p| {
                s.used = .gpu;
                return .{ .picture = p };
            } else |err| {
                if (err == error.OutOfMemory) return error.OutOfMemory;
                if (isImageProblem(err)) return .{ .failed = try failure(ctx, s.file, err) };
                if (s.backend == .gpu) return .{ .failed = try ctx.fail(.failure, "{f}: the GPU cannot develop it ({t})", .{ cli.text(s.file), err }) };
                s.fallback = @errorName(err);
                // No Vulkan, or no device that suits, is how many machines are: not worth a warning.
                if (!ctx.json and !isNoGpu(err)) try ctx.err.print("bayerz: warning: the GPU failed ({t}); developing on the CPU\n", .{err});
            }
        }
        s.used = .cpu;
        const image = s.decoded.image;
        if (!s.keep) {
            var developed = kernels.develop.developView(ctx.gpa, ctx.io, image, view, options) catch |err| return .{ .failed = try failure(ctx, s.file, err) };
            defer developed.deinit(ctx.gpa);
            s.mark("cpu: develop");
            const q = try s.quantized(developed, bits);
            s.mark("cpu: quantize");
            return q;
        }
        const r = view.resolve(image) catch |err| return .{ .failed = try failure(ctx, s.file, err) };
        if (s.cpu_base) |*b| if (!b.view.eql(r) or !b.made.eql(options.making().key())) {
            b.image.deinit(ctx.gpa);
            s.cpu_base = null;
        };
        if (s.cpu_base == null) {
            const b = kernels.develop.base(ctx.gpa, ctx.io, image, view, options.making()) catch |err| return .{ .failed = try failure(ctx, s.file, err) };
            s.cpu_base = .{ .view = r, .made = options.making().key(), .image = b };
        }
        var developed = kernels.develop.finish(ctx.gpa, ctx.io, image, s.cpu_base.?.image, r, options) catch |err| return .{ .failed = try failure(ctx, s.file, err) };
        defer developed.deinit(ctx.gpa);
        return s.quantized(developed, bits);
    }

    fn mark(s: *Session, name: []const u8) void {
        if (s.phases) |p| p.mark(name);
    }

    fn quantized(s: *Session, developed: core.Image, bits: codec.Raster.Depth) cli.Error!Developed {
        const ctx = s.ctx;
        const p = codec.Raster.quantize(ctx.gpa, ctx.io, developed, bits, s.channels, s.decoded.image.orientation) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot develop ({t})", .{ cli.text(s.file), err }) },
        };
        return .{ .picture = p };
    }

    fn onGpu(s: *Session, view: kernels.develop.View, options: kernels.develop.Options, bits: codec.Raster.Depth) gpu.Pipeline.Error!codec.Raster.Owned {
        const g = s.gpu_state orelse blk: {
            const g = try s.ctx.gpa.create(Gpu);
            errdefer s.ctx.gpa.destroy(g);
            g.context = try gpu.Context.init(s.ctx.gpa, .{ .device_index = s.device });
            errdefer g.context.deinit();
            s.mark("gpu: context (loader, device)");
            g.pipeline = try gpu.Pipeline.init(&g.context, s.ctx.io);
            s.mark("gpu: pipelines");
            const name = g.context.deviceName();
            s.device_len = @min(name.len, s.device_name.len);
            @memcpy(s.device_name[0..s.device_len], name[0..s.device_len]);
            s.gpu_state = g;
            break :blk g;
        };
        g.pipeline.phases = s.phases;
        return g.pipeline.renderView(s.ctx.gpa, s.decoded.image, view, options, bits, s.channels);
    }
};

pub const Developed = union(enum) {
    picture: codec.Raster.Owned,
    failed: cli.ExitCode,
};

pub const Opening = union(enum) {
    session: Session,
    failed: cli.ExitCode,
};

/// What `open` reads besides the picture.
pub const Also = struct {
    /// What the file says about itself (`Session.summary`).
    summary: bool = false,
};

/// Opens and decodes `file`.
pub fn open(ctx: *const cli.Context, file: []const u8, backend: Backend, device: ?usize) cli.Error!Opening {
    return openWith(ctx, file, backend, device, .{});
}

/// Opens and decodes `file`, and reads what `also` says.
pub fn openWith(ctx: *const cli.Context, file: []const u8, backend: Backend, device: ?usize, also: Also) cli.Error!Opening {
    const handle = std.Io.Dir.cwd().openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return .{ .failed = try ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(file), err }) },
    };
    defer handle.close(ctx.io);
    var why: reading.Report = .{};
    var summary: ?[]u8 = null;
    const decoded = (if (also.summary) reading.decodeDescribed(ctx, handle, &why, &summary) else reading.decode(ctx, handle, &why)) catch |err|
        return .{ .failed = try reading.fail(ctx, file, err, why.diagnostic) };
    return .{ .session = .{ .ctx = ctx, .file = file, .decoded = decoded, .backend = backend, .device = device, .summary = summary } };
}

/// Whether `err` says the picture cannot be developed (the same on any backend), not that the
/// GPU failed.
fn isImageProblem(err: anyerror) bool {
    const names = @typeInfo(kernels.develop.Error).error_set.error_names orelse return false;
    for (names) |n| {
        if (std.mem.eql(u8, n, @errorName(err))) return true;
    }
    return false;
}

/// Whether `err` is that this machine has no usable GPU (rather than a GPU that failed).
fn isNoGpu(err: anyerror) bool {
    return err == error.LoaderNotFound or err == error.NoDevice or err == error.IncompatibleDriver;
}

/// Reports why `file` cannot be developed.
pub fn failure(ctx: *const cli.Context, file: []const u8, err: anyerror) cli.Error!cli.ExitCode {
    return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.NotMosaic => ctx.fail(.unsupported, "{f}: linear raw of neither one nor three colours is not supported", .{cli.text(file)}),
        error.NotBayer => ctx.fail(.unsupported, "{f}: the colour filter pattern is neither Bayer nor X-Trans", .{cli.text(file)}),
        error.NoCalibration => ctx.fail(.unsupported, "{f}: no colour matrix for this camera", .{cli.text(file)}),
        error.NoWhitePoint, error.Singular => ctx.fail(.unsupported, "{f}: the colour data cannot be used ({t})", .{ cli.text(file), err }),
        error.OutOfBounds => ctx.fail(.usage, "{f}: the region is not within the picture", .{cli.text(file)}),
        else => ctx.fail(.failure, "{f}: cannot develop ({t})", .{ cli.text(file), err }),
    };
}

const testing = std.testing;

test "what the GPU cannot take is not what the file cannot be" {
    // A picture too large for the device falls back to the CPU; a file that cannot be developed does not.
    try testing.expect(!isImageProblem(error.TooLarge));
    try testing.expect(!isImageProblem(error.OutOfDeviceMemory));
    try testing.expect(!isImageProblem(error.DeviceLost));
    try testing.expect(isImageProblem(error.NoCalibration));
    try testing.expect(isImageProblem(error.NotBayer));
    try testing.expect(isImageProblem(error.InvalidData));
}

fn textured(gpa: std.mem.Allocator, orientation: core.Orientation) !raw.SensorImage {
    const w = 90;
    const h = 60;
    const pixels = try gpa.alloc(u16, w * h);
    var prng = std.Random.DefaultPrng.init(5);
    for (pixels, 0..) |*v, i| v.* = @as(u16, if ((i % w) / 7 % 2 == 0) 1500 else 300) + prng.random().uintLessThan(u16, 500);
    return .{
        .width = w,
        .height = h,
        .pixels = pixels,
        .cfa = .bayer("GRBG"),
        .white = @splat(4095),
        .active_area = .sized(w, h),
        .crop = .{ .x = 3, .y = 2, .width = 80, .height = 52 },
        .orientation = orientation,
        .color = .{
            .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 } }, null },
            .source = .file,
            .as_shot_neutral = .{ 0.6, 1, 0.8 },
        },
    };
}

test "a region of the upright picture is that region of the whole, for every orientation" {
    const gpa = testing.allocator;
    const region: core.Rect = .{ .x = 7, .y = 5, .width = 23, .height = 17 };
    for (std.enums.values(core.Orientation)) |o| {
        const image = try textured(gpa, o);
        defer gpa.free(image.pixels);
        var whole = try kernels.develop.develop(gpa, testing.io, image, .{});
        defer whole.deinit(gpa);
        var all = try codec.Raster.quantize(gpa, testing.io, whole, .@"8", .rgb, o);
        defer all.deinit(gpa);
        const view = try viewOf(image, .{}, .{ .region = region });
        var developed = try kernels.develop.developView(gpa, testing.io, image, view, .{});
        defer developed.deinit(gpa);
        var part = try codec.Raster.quantize(gpa, testing.io, developed, .@"8", .rgb, o);
        defer part.deinit(gpa);
        try testing.expectEqual(region.width, part.width);
        try testing.expectEqual(region.height, part.height);
        for (0..region.height) |y| {
            const want = all.samples.@"8"[((region.y + y) * all.width + region.x) * 3 ..][0 .. region.width * 3];
            try testing.expectEqualSlices(u8, want, part.samples.@"8"[y * region.width * 3 ..][0 .. region.width * 3]);
        }
    }
}

test "viewOf: the size follows the longest side, never enlarges, refuses what is outside" {
    const gpa = testing.allocator;
    const image = try textured(gpa, .rotate_90_cw);
    defer gpa.free(image.pixels);
    // Upright the picture is 52 × 80.
    const v = try viewOf(image, .{}, .{ .long_side = 40 });
    try testing.expectEqual(@as(u32, 40), v.width); // sensor: 80 wide
    try testing.expectEqual(@as(u32, 26), v.height);
    const same = try viewOf(image, .{}, .{ .long_side = 500 });
    try testing.expectEqual(@as(u32, 80), same.width);
    try testing.expectError(error.OutOfBounds, viewOf(image, .{}, .{ .region = .{ .x = 40, .y = 0, .width = 13, .height = 5 } }));
    try testing.expectEqual(null, parseRect("1,2,3,0"));
}
