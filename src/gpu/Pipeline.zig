//! The whole developing chain on the device: normalise, white balance, demosaic, input colour,
//! AgX, and optionally the quantisation to output samples. The same stages as
//! `kernels.develop` on the CPU (which it is tested against), the picture staying on the
//! device from the raw samples to the result.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const Buffer = @import("Buffer.zig");
const Kernel = @import("Kernel.zig");
const Recording = @import("Recording.zig");

const Pipeline = @This();

pub const Error = Context.Error || kernels.develop.Error;

pub const Options = kernels.develop.Options;

/// The stages of the chain, in order; `developUpTo` stops after one.
pub const Stage = enum { normalize, white_balance, demosaic, input_color, agx };

/// What a stage leaves: the mosaic (one `f32` per site) up to white balance, then the picture.
pub const Output = union(enum) {
    mosaic: []f32,
    picture: core.Image,

    pub fn deinit(o: *Output, gpa: Allocator) void {
        switch (o.*) {
            .mosaic => |m| gpa.free(m),
            .picture => |*i| i.deinit(gpa),
        }
        o.* = undefined;
    }
};

fn reaches(last: Stage, stage: Stage) bool {
    return @backingInt(last) >= @backingInt(stage);
}

context: *Context,
normalize: Kernel,
white_balance: Kernel,
demosaic: Kernel,
input_color: Kernel,
agx: Kernel,
quantize: Kernel,

/// Makes the pipelines of every stage; they are used for any number of pictures.
pub fn init(c: *Context) Context.Error!Pipeline {
    const spirv = kernels.spirv;
    var normalize = try Kernel.init(c, spirv.normalize, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.prepare.Push) });
    errdefer normalize.deinit(c);
    var white_balance = try Kernel.init(c, spirv.white_balance, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.white_balance.Push) });
    errdefer white_balance.deinit(c);
    var demosaic = try Kernel.init(c, spirv.demosaic, .{ .buffers = 8, .push_bytes = @sizeOf(kernels.demosaic.Push) });
    errdefer demosaic.deinit(c);
    var input_color = try Kernel.init(c, spirv.input_color, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.input_color.Push) });
    errdefer input_color.deinit(c);
    var agx = try Kernel.init(c, spirv.agx, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.agx.Push) });
    errdefer agx.deinit(c);
    var quantize = try Kernel.init(c, spirv.quantize, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.quantize.Push) });
    errdefer quantize.deinit(c);
    return .{ .context = c, .normalize = normalize, .white_balance = white_balance, .demosaic = demosaic, .input_color = input_color, .agx = agx, .quantize = quantize };
}

pub fn deinit(p: *Pipeline) void {
    const c = p.context;
    p.normalize.deinit(c);
    p.white_balance.deinit(c);
    p.demosaic.deinit(c);
    p.input_color.deinit(c);
    p.agx.deinit(c);
    p.quantize.deinit(c);
    p.* = undefined;
}

/// What the device holds while a picture is developed.
const Work = struct {
    samples: Buffer,
    params: Buffer,
    mosaic: Buffer,
    planes: [6]Buffer,
    picture: Buffer,
    made: u8 = 0,

    fn deinit(w: *Work, c: *Context) void {
        w.picture.deinit(c);
        var i: usize = w.made;
        while (i > 0) : (i -= 1) w.planes[i - 1].deinit(c);
        w.mosaic.deinit(c);
        w.params.deinit(c);
        w.samples.deinit(c);
    }
};

/// Records the whole chain for `image` and runs it; the developed picture is in `work.picture`
/// when it returns (linear RGBA f32 turned to sRGB-encoded values, size `area`).
fn run(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options, last: Stage, work: *Work) Error!void {
    const c = p.context;
    const cfa = image.cfa orelse return error.NotMosaic;
    if (!cfa.isBayer()) return error.NotBayer;
    // Past this the kernels would index beyond their buffers; the caller develops it elsewhere.
    if (image.crop.area() > kernels.gpu_max_pixels) return error.TooLarge;
    const input = try kernels.input_color.derive(image.color, .rec2020, .cat16);
    const area = image.crop;
    const inputs = try kernels.prepare.gpuInputs(gpa, image, area);
    defer gpa.free(inputs.params);
    if (area.width < 2 or area.height < 2) return error.TooSmall;
    const n: u64 = area.area();
    const mosaic_cfa = cfa.shifted(area.x, area.y);

    const raw_bytes = std.mem.sliceAsBytes(image.pixels);
    work.samples = try Buffer.init(c, @max(std.mem.alignForward(usize, raw_bytes.len, 4), 4), .{ .storage_buffer = true }, .device);
    errdefer work.samples.deinit(c);
    work.params = try Buffer.init(c, inputs.params.len * 4, .{ .storage_buffer = true }, .device);
    errdefer work.params.deinit(c);
    work.mosaic = try Buffer.init(c, n * 4, .{ .storage_buffer = true }, .device);
    errdefer work.mosaic.deinit(c);
    work.made = 0;
    errdefer for (work.planes[0..work.made]) |*b| b.deinit(c);
    for (&work.planes) |*b| {
        b.* = try Buffer.init(c, n * 4, .{ .storage_buffer = true }, .device);
        work.made += 1;
    }
    work.picture = try Buffer.init(c, n * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
    errdefer work.picture.deinit(c);

    try c.upload(work.samples, 0, raw_bytes);
    try c.upload(work.params, 0, std.mem.sliceAsBytes(inputs.params));

    const pl = work.planes;
    try p.normalize.bind(c, 0, &.{ work.samples, work.mosaic, work.params });
    try p.white_balance.bind(c, 0, &.{work.mosaic});
    try p.demosaic.bind(c, 0, &.{ work.mosaic, pl[0], pl[1], pl[2], pl[3], pl[4], pl[5], work.picture });
    try p.input_color.bind(c, 0, &.{work.picture});
    try p.agx.bind(c, 0, &.{work.picture});

    const count: u32 = @intCast(n);
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    var r = try c.record();
    errdefer r.deinit();
    try r.dispatch(&p.normalize, 0, std.mem.asBytes(&inputs.push), groups);
    if (!reaches(last, .white_balance)) return r.submit();
    const balance: kernels.white_balance.Push = .{
        .factors = kernels.white_balance.bayerFactors(input.multipliers, mosaic_cfa),
        .width = area.width,
        .height = area.height,
    };
    try r.dispatch(&p.white_balance, 0, std.mem.asBytes(&balance), groups);
    if (!reaches(last, .demosaic)) return r.submit();
    const mosaic: kernels.Mosaic = .{ .width = area.width, .height = area.height, .samples = &.{}, .cfa = mosaic_cfa };
    for (0..kernels.demosaic.Push.passes) |pass| {
        const push = kernels.demosaic.Push.init(mosaic, @intCast(pass));
        try r.dispatch(&p.demosaic, 0, std.mem.asBytes(&push), groups);
    }
    if (!reaches(last, .input_color)) return r.submit();
    const colour = kernels.input_color.Push.init(input.withExposure(options.ev).kernel(), count);
    try r.dispatch(&p.input_color, 0, std.mem.asBytes(&colour), groups);
    if (!reaches(last, .agx)) return r.submit();
    const tone: kernels.agx.Push = .{ .count = count };
    try r.dispatch(&p.agx, 0, std.mem.asBytes(&tone), groups);
    try r.submit();
}

/// The picture developed to sRGB-encoded values in [0, 1], in a new image the caller frees.
pub fn develop(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options) Error!core.Image {
    const out = try p.developUpTo(gpa, image, options, .agx);
    return out.picture;
}

/// The chain run as far as `last`, and what that stage left (for finding which stage two
/// backends part ways at). Free with `Output.deinit`.
pub fn developUpTo(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options, last: Stage) Error!Output {
    var work: Work = undefined;
    try p.run(gpa, image, options, last, &work);
    defer work.deinit(p.context);
    const n: usize = @intCast(image.crop.area());
    if (!reaches(last, .demosaic)) {
        const mosaic = try gpa.alloc(f32, n);
        errdefer gpa.free(mosaic);
        try p.context.download(work.mosaic, 0, std.mem.sliceAsBytes(mosaic));
        return .{ .mosaic = mosaic };
    }
    var out = try core.Image.init(gpa, image.crop.width, image.crop.height);
    errdefer out.deinit(gpa);
    try p.context.download(work.picture, 0, std.mem.sliceAsBytes(out.pixels));
    return .{ .picture = out };
}

/// The picture developed, turned upright by the image's orientation and quantised on the
/// device: only the samples come back.
pub fn render(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options, depth: codec.Raster.Depth, channels: codec.Raster.Channels) Error!codec.Raster.Owned {
    var work: Work = undefined;
    try p.run(gpa, image, options, .agx, &work);
    defer work.deinit(p.context);
    const c = p.context;
    const bits: u32 = if (depth == .@"8") 8 else 16;
    const push = kernels.quantize.Push.init(image.crop.width, image.crop.height, image.orientation, bits, @intCast(channels.count()));
    var words = try Buffer.init(c, @as(u64, push.words()) * 4, .{ .storage_buffer = true }, .device);
    defer words.deinit(c);
    try p.quantize.bind(c, 0, &.{ work.picture, words });
    try p.quantize.dispatch(c, std.mem.asBytes(&push), .{ kernels.groupsFor(push.words()), 1, 1 });

    const size = image.orientation.size(image.crop.width, image.crop.height);
    const count = push.samples;
    var owned: codec.Raster.Owned = .{ .width = size[0], .height = size[1], .channels = channels, .samples = switch (depth) {
        .@"8" => .{ .@"8" = try gpa.alloc(u8, count) },
        .@"16" => .{ .@"16" = try gpa.alloc(u16, count) },
    } };
    errdefer owned.deinit(gpa);
    switch (owned.samples) {
        inline else => |s| try c.download(words, 0, std.mem.sliceAsBytes(s)),
    }
    return owned;
}
