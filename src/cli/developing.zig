//! Developing for the commands: a RAW file decoded once (in the sandboxed helper), then developed
//! as many times as a command needs (`compare` develops two edits of one file) on the GPU when
//! it can and on the CPU otherwise, with what went wrong reported the same way everywhere.

const std = @import("std");
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const gpu = @import("bz_gpu");
const reading = @import("reading.zig");
const cli = @import("root.zig");

pub const Backend = enum { auto, gpu, cpu };

/// `--backend` and `--device`, as the commands that develop take them; the help's words.
pub const usage = "[--backend auto|gpu|cpu] [--device N]";
pub const description = "--backend says where the picture is developed: the GPU (Vulkan), the " ++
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

    pub fn deinit(s: *Session) void {
        if (s.gpu_state) |g| {
            g.pipeline.deinit();
            g.context.deinit();
            s.ctx.gpa.destroy(g);
        }
        s.decoded.deinit(s.ctx.gpa);
        s.* = undefined;
    }

    /// The name of the device of the last GPU develop.
    pub fn deviceName(s: *const Session) []const u8 {
        return s.device_name[0..s.device_len];
    }

    /// The picture with `options`, upright, RGB of `bits`; or the code of the failure reported.
    pub fn develop(s: *Session, options: kernels.develop.Options, bits: codec.Raster.Depth) cli.Error!Developed {
        const ctx = s.ctx;
        if (s.backend != .cpu and s.fallback == null) {
            if (s.onGpu(options, bits)) |p| {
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
        var developed = kernels.develop.develop(ctx.gpa, ctx.io, s.decoded.image, options) catch |err| return .{ .failed = try failure(ctx, s.file, err) };
        defer developed.deinit(ctx.gpa);
        const p = codec.Raster.quantize(ctx.gpa, ctx.io, developed, bits, .rgb, s.decoded.image.orientation) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot develop ({t})", .{ cli.text(s.file), err }) },
        };
        return .{ .picture = p };
    }

    fn onGpu(s: *Session, options: kernels.develop.Options, bits: codec.Raster.Depth) gpu.Pipeline.Error!codec.Raster.Owned {
        const g = s.gpu_state orelse blk: {
            const g = try s.ctx.gpa.create(Gpu);
            errdefer s.ctx.gpa.destroy(g);
            g.context = try gpu.Context.init(s.ctx.gpa, .{ .device_index = s.device });
            errdefer g.context.deinit();
            g.pipeline = try gpu.Pipeline.init(&g.context);
            const name = g.context.deviceName();
            s.device_len = @min(name.len, s.device_name.len);
            @memcpy(s.device_name[0..s.device_len], name[0..s.device_len]);
            s.gpu_state = g;
            break :blk g;
        };
        return g.pipeline.render(s.ctx.gpa, s.decoded.image, options, bits, .rgb);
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

/// Opens and decodes `file`.
pub fn open(ctx: *const cli.Context, file: []const u8, backend: Backend, device: ?usize) cli.Error!Opening {
    const handle = std.Io.Dir.cwd().openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return .{ .failed = try ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(file), err }) },
    };
    defer handle.close(ctx.io);
    var why: reading.Report = .{};
    const decoded = reading.decode(ctx, handle, &why) catch |err| return .{ .failed = try reading.fail(ctx, file, err, why.diagnostic) };
    return .{ .session = .{ .ctx = ctx, .file = file, .decoded = decoded, .backend = backend, .device = device } };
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
        error.NotMosaic => ctx.fail(.unsupported, "{f}: linear raw is not supported yet", .{cli.text(file)}),
        error.NotBayer => ctx.fail(.unsupported, "{f}: the colour filter pattern is not Bayer", .{cli.text(file)}),
        error.NoCalibration => ctx.fail(.unsupported, "{f}: no colour matrix for this camera", .{cli.text(file)}),
        error.NoWhitePoint, error.Singular => ctx.fail(.unsupported, "{f}: the colour data cannot be used ({t})", .{ cli.text(file), err }),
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
